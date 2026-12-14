import Foundation

enum EditorRewrite {
    static func delete(_ document: inout LexicalDocument, in range: Range<Int>) {
        guard !range.isEmpty else { return }
        var rewriter = Rewriter()
        rewriter.delete(in: &document.root.children, path: [], separate: true, range: range, isRoot: true)
    }

    @discardableResult
    static func insert(_ document: inout LexicalDocument, text: String, at offset: Int, format: Int, exitLink: Bool = false) -> Bool {
        guard !text.isEmpty else { return false }
        var rewriter = Rewriter()
        return rewriter.insert(in: &document.root.children, path: [], separate: true, at: offset, text: text, format: format, isRoot: true, exitLink: exitLink)
    }
}

private struct Rewriter {
    var cursor = 0

    mutating func delete(in nodes: inout [LexicalNode], path: [Int], separate: Bool, range: Range<Int>, isRoot: Bool) {
        var rebuilt: [LexicalNode] = []
        var pendingJoin = false
        for index in nodes.indices {
            if separate, index > 0, nodes[index].type != "link" {
                let breakAt = cursor
                cursor += 1
                if range.contains(breakAt) {
                    pendingJoin = true
                }
            } else if nodes[index].type == "list", cursor > 0 {
                let breakAt = cursor
                cursor += 1
                if range.contains(breakAt) {
                    pendingJoin = true
                }
            }
            var child = nodes[index]
            let remove = deleteNode(&child, path: path + [index], range: range)
            if remove { continue }
            if pendingJoin, let last = rebuilt.indices.last, absorb(into: &rebuilt[last], child) {
                pendingJoin = false
                continue
            }
            pendingJoin = false
            rebuilt.append(child)
        }
        nodes = rebuilt
        if isRoot, nodes.isEmpty {
            nodes = [.paragraph()]
        }
    }

    mutating func deleteNode(_ node: inout LexicalNode, path: [Int], range: Range<Int>) -> Bool {
        if node.isText {
            let start = cursor
            let value = node.plainText
            cursor += value.count
            let overlap = range.clamped(to: start..<(start + value.count))
            guard !overlap.isEmpty else { return false }
            var text = value
            let lower = overlap.lowerBound - start
            let upper = overlap.upperBound - start
            let startIndex = text.index(text.startIndex, offsetBy: lower)
            let endIndex = text.index(text.startIndex, offsetBy: upper)
            text.removeSubrange(startIndex..<endIndex)
            if text.isEmpty { return true }
            node.fields["text"] = .string(text)
            return false
        }
        if node.type == "linebreak" || node.isCard {
            let start = cursor
            cursor += 1
            return range.contains(start)
        }
        if node.isContainer {
            delete(in: &node.children, path: path, separate: separates(node), range: range, isRoot: false)
            if node.children.isEmpty, node.type != "paragraph", node.type != "heading", node.type != "extended-heading", !node.isQuote, node.type != "aside", node.type != "listitem" {
                return node.type == "link"
            }
            return false
        }
        let start = cursor
        cursor += 1
        return range.contains(start)
    }

    mutating func insert(
        in nodes: inout [LexicalNode],
        path: [Int],
        separate: Bool,
        at target: Int,
        text: String,
        format: Int,
        isRoot: Bool,
        exitLink: Bool = false
    ) -> Bool {
        if nodes.isEmpty, isRoot, cursor == target {
            nodes = [.paragraph([.text(text, format: format)])]
            return true
        }
        var index = 0
        while index < nodes.count {
            if separate, index > 0, nodes[index].type != "link" {
                if cursor == target {
                    return insertAtEnd(of: &nodes[index - 1], text: text, format: format)
                }
                cursor += 1
            } else if nodes[index].type == "list", cursor > 0 {
                if cursor == target {
                    return insertAtEnd(of: &nodes[index - 1], text: text, format: format)
                }
                cursor += 1
            }
            if exitLink, nodes[index].type == "link" {
                let end = cursor + nodes[index].inlineText().count
                if target == end {
                    nodes.insert(.text(text, format: format), at: index + 1)
                    return true
                }
            }
            switch insertNode(&nodes[index], path: path + [index], at: target, text: text, format: format, exitLink: exitLink) {
            case .miss:
                index += 1
            case .done:
                return true
            case .replace(let pieces):
                nodes.remove(at: index)
                nodes.insert(contentsOf: pieces, at: index)
                return true
            }
        }
        if cursor == target {
            if let last = nodes.indices.last, insertAtEnd(of: &nodes[last], text: text, format: format) {
                return true
            }
            nodes.append(.paragraph([.text(text, format: format)]))
            return true
        }
        return false
    }

    mutating func insertNode(_ node: inout LexicalNode, path: [Int], at target: Int, text: String, format: Int, exitLink: Bool = false) -> InsertStep {
        if node.isText {
            let start = cursor
            let count = node.plainText.count
            cursor += count
            guard target >= start, target <= start + count else { return .miss }
            let pieces = split(node, insert: text, format: format, at: target - start)
            if pieces.count == 1, let only = pieces.first {
                node = only
                return .done
            }
            return .replace(pieces)
        }
        if node.type == "linebreak" || node.isCard {
            cursor += 1
            return .miss
        }
        if node.isContainer {
            if node.children.isEmpty, cursor == target {
                node.children = [.text(text, format: format)]
                return .done
            }
            let done = insert(in: &node.children, path: path, separate: separates(node), at: target, text: text, format: format, isRoot: false, exitLink: exitLink)
            return done ? .done : .miss
        }
        cursor += 1
        return .miss
    }

    func insertAtEnd(of node: inout LexicalNode, text: String, format: Int) -> Bool {
        guard node.isContainer else { return false }
        if var last = node.children.last, last.isText, (last.formatBits == format || last.plainText.isEmpty) {
            let pieces = split(last, insert: text, format: format, at: last.plainText.count)
            node.children.removeLast()
            node.children.append(contentsOf: pieces)
            return true
        }
        node.children.append(.text(text, format: format))
        return true
    }

    func split(_ node: LexicalNode, insert text: String, format: Int, at offset: Int) -> [LexicalNode] {
        let current = node.plainText
        let bounded = min(max(offset, 0), current.count)
        if node.formatBits == format || current.isEmpty {
            var updated = node
            let index = current.index(current.startIndex, offsetBy: bounded)
            var value = current
            value.insert(contentsOf: text, at: index)
            updated.fields["text"] = .string(value)
            if current.isEmpty { updated.formatBits = format }
            return [updated]
        }
        let left = String(current.prefix(bounded))
        let right = String(current.dropFirst(bounded))
        var pieces: [LexicalNode] = []
        if !left.isEmpty { pieces.append(.text(left, format: node.formatBits, type: node.type)) }
        pieces.append(.text(text, format: format, type: node.type))
        if !right.isEmpty { pieces.append(.text(right, format: node.formatBits, type: node.type)) }
        return pieces
    }

    func separates(_ node: LexicalNode) -> Bool {
        node.type == "list" || node.type == "root"
    }

    func canJoin(_ first: LexicalNode, _ second: LexicalNode) -> Bool {
        let blocks: Set<String> = ["paragraph", "heading", "extended-heading", "quote", "extended-quote", "aside", "listitem"]
        return blocks.contains(first.type) && blocks.contains(second.type)
    }

    func absorb(into first: inout LexicalNode, _ second: LexicalNode) -> Bool {
        guard canJoin(first, second) else { return false }
        first.children.append(contentsOf: second.children)
        var merged: [LexicalNode] = []
        for child in first.children {
            if let last = merged.last, last.isText, child.isText, last.formatBits == child.formatBits, last.type == child.type {
                var text = last
                text.fields["text"] = .string(last.plainText + child.plainText)
                merged[merged.count - 1] = text
            } else {
                merged.append(child)
            }
        }
        first.children = merged
        return true
    }
}

private enum InsertStep {
    case miss
    case done
    case replace([LexicalNode])
}

private extension Range where Bound == Int {
    func clamped(to limits: Range<Int>) -> Range<Int> {
        let lower = Swift.max(lowerBound, limits.lowerBound)
        let upper = Swift.min(upperBound, limits.upperBound)
        return lower < upper ? lower..<upper : lower..<lower
    }
}
