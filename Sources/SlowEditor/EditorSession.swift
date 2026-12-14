import Foundation

public struct EditorPoint: Equatable, Sendable {
    public var path: [Int]
    public var offset: Int

    public init(path: [Int], offset: Int) {
        self.path = path
        self.offset = offset
    }
}

public enum BlockKind: Equatable, Sendable {
    case paragraph
    case heading(String)
    case quote
    case bulletList
    case numberedList
    case codeblock
}

public struct EditorChange: Equatable, Sendable {
    public var before: Range<Int>
    public var after: Range<Int>
    public var selection: Range<Int>

    public init(before: Range<Int>, after: Range<Int>, selection: Range<Int>) {
        self.before = before
        self.after = after
        self.selection = selection
    }
}

public struct EditorFragment: Equatable, Sendable {
    public var nodes: [LexicalNode]

    public init(nodes: [LexicalNode]) {
        self.nodes = nodes
    }
}

public struct EditorSession: Equatable, Sendable {
    public private(set) var document: LexicalDocument
    public private(set) var selection: Range<Int>
    public private(set) var pendingFormat: TextFormat
    private var pendingFormatSet = false
    private var exitLink = false
    private var codeCapture: [Int]?
    private var codeFence = false
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private var typing = false
    private var typed = false

    public init(document: LexicalDocument) {
        self.document = document
        let end = EditorProjection.project(document).text.count
        selection = end..<end
        pendingFormat = []
        pendingFormatSet = false
    }

    public var typingFormat: TextFormat? {
        pendingFormatSet ? pendingFormat : nil
    }

    public mutating func clearTypingFormat() {
        pendingFormat = []
        pendingFormatSet = false
    }

    public mutating func beginTyping() {
        typing = true
    }

    public mutating func endTyping() {
        typing = false
        typed = false
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(Snapshot(document: document, selection: selection))
        document = previous.document
        selection = previous.selection
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(document: document, selection: selection))
        document = next.document
        selection = next.selection
    }

    public mutating func moveCaret(to range: Range<Int>) {
        if range != selection {
            clearTypingFormat()
        }
        selection = range
    }

    @discardableResult
    public mutating func insertText(_ text: String, at point: EditorPoint, format: Int = 0) -> EditorChange {
        let offset = EditorProjection.project(document).offset(of: point)
        return insertText(text, at: offset, format: format)
    }

    @discardableResult
    public mutating func insertText(_ text: String, at offset: Int, format: Int = 0) -> EditorChange {
        replaceText(in: offset..<offset, with: text, format: format)
    }

    @discardableResult
    public mutating func replaceText(in range: Range<Int>, with text: String, format: Int = 0) -> EditorChange {
        let before = range
        if let path = codeCapture, document.node(at: path)?.type == "codeblock" {
            if text.contains("\n") {
                if !commitCodeFence() {
                    codeCapture = nil
                }
                let caret = min(range.lowerBound, EditorProjection.project(document).text.count)
                selection = caret..<caret
                return EditorChange(before: before, after: before, selection: selection)
            } else if !text.isEmpty, range.isEmpty {
                record()
                document.update(at: path) { node in
                    let current = node.fields["code"]?.string ?? ""
                    node.fields["code"] = .string(current + text)
                }
                let caret = min(range.lowerBound, EditorProjection.project(document).text.count)
                selection = caret..<caret
                return EditorChange(before: before, after: before, selection: selection)
            }
        }
        record()
        if !range.isEmpty {
            EditorRewrite.delete(&document, in: range)
        }
        let applied = format != 0 ? format : (pendingFormatSet ? pendingFormat.rawValue : formatAtCaret(range.lowerBound))
        let leavingLink = exitLink
        exitLink = false
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var caret = range.lowerBound
        if let first = lines.first, !first.isEmpty {
            EditorRewrite.insert(&document, text: first, at: caret, format: applied, exitLink: leavingLink)
            caret += first.count
        }
        for line in lines.dropFirst() {
            splitBlock(at: caret)
            caret += 1
            if !line.isEmpty {
                EditorRewrite.insert(&document, text: line, at: caret, format: applied)
                caret += line.count
            }
        }
        if !text.isEmpty {
            caret = applyInputRules(caret: caret)
        }
        let limit = EditorProjection.project(document).text.count
        caret = min(max(caret, 0), limit)
        selection = caret..<caret
        let afterCount = text.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: "\n").count
        return EditorChange(before: before, after: before.lowerBound..<(before.lowerBound + afterCount), selection: selection)
    }

    @discardableResult
    public mutating func insertPlainText(_ text: String, in range: Range<Int>) -> EditorChange {
        replaceText(in: range, with: text)
    }

    @discardableResult
    public mutating func insertFragment(_ fragment: EditorFragment, in range: Range<Int>) -> EditorChange {
        record()
        let before = range
        if !range.isEmpty {
            EditorRewrite.delete(&document, in: range)
        }
        let point = EditorProjection.project(document).point(at: range.lowerBound)
        let block = blockPath(containing: point.path)
        let index = block.first ?? document.root.children.count
        if document.node(at: block)?.inlineText().isEmpty == true {
            document.update(at: []) { root in
                let spot = min(index, root.children.count)
                if root.children.indices.contains(spot) {
                    root.children.remove(at: spot)
                }
                root.children.insert(contentsOf: fragment.nodes, at: min(spot, root.children.count))
            }
        } else {
            splitBlock(at: range.lowerBound)
            let spot = min(index + 1, document.root.children.count)
            document.update(at: []) { root in
                root.children.insert(contentsOf: fragment.nodes, at: min(spot, root.children.count))
            }
        }
        if document.root.children.isEmpty {
            document.root.children = [.paragraph()]
        }
        let caret = EditorProjection.project(document).text.count
        selection = caret..<caret
        return EditorChange(before: before, after: before.lowerBound..<caret, selection: selection)
    }

    @discardableResult
    public mutating func deleteBackward(at point: EditorPoint) -> EditorChange {
        let offset = EditorProjection.project(document).offset(of: point)
        return deleteBackward(at: offset)
    }

    @discardableResult
    public mutating func deleteBackward(at offset: Int) -> EditorChange {
        if !selection.isEmpty {
            return replaceText(in: selection, with: "")
        }
        let projection = EditorProjection.project(document)
        guard offset > 0 else {
            return backspaceAtBlockStart(offset: 0, projection: projection)
        }
        let text = projection.text
        let index = text.index(text.startIndex, offsetBy: min(offset, text.count))
        let previous = text.index(before: index)
        let previousOffset = text.distance(from: text.startIndex, to: previous)
        let character = text[previous]
        if character == "\n" {
            return backspaceAtBlockStart(offset: offset, projection: projection)
        }
        if character == "\u{FFFC}" {
            let card = previousOffset..<offset
            selection = card
            return EditorChange(before: card, after: card, selection: selection)
        }
        return replaceText(in: previousOffset..<offset, with: "")
    }

    private func formatAtCaret(_ offset: Int) -> Int {
        let projection = EditorProjection.project(document)
        let clamped = min(max(offset, 0), projection.text.count)
        var format = 0
        for run in projection.runs {
            guard case .text(_, let bits, _, _) = run.kind else { continue }
            let onEmpty = run.range.isEmpty && run.range.lowerBound == clamped
            if onEmpty || run.range.contains(clamped) || run.range.upperBound == clamped {
                format = bits
                if onEmpty || run.range.contains(clamped) { break }
            }
        }
        return format
    }

    @discardableResult
    public mutating func toggleFormat(_ format: TextFormat, in range: Range<Int>) -> EditorChange {
        if range.isEmpty {
            var base = pendingFormatSet ? pendingFormat : TextFormat(rawValue: formatAtCaret(range.lowerBound))
            if base.contains(format) {
                base.remove(format)
            } else {
                base.insert(format)
            }
            pendingFormat = base
            pendingFormatSet = true
            selection = range
            return EditorChange(before: range, after: range, selection: range)
        }
        record()
        let runs = EditorProjection.project(document).runs
        var covered = false
        var allSet = true
        for run in runs {
            guard case .text(_, let bits, _, _) = run.kind else { continue }
            guard !overlap(run.range, range).isEmpty else { continue }
            covered = true
            if bits & format.rawValue == 0 { allSet = false }
        }
        let enable = covered ? !allSet : true
        for run in runs.reversed() {
            guard case .text(_, let bits, _, let path) = run.kind else { continue }
            let overlap = overlap(run.range, range)
            guard !overlap.isEmpty, let node = document.node(at: path), node.isText else { continue }
            let value = node.plainText
            let localStart = overlap.lowerBound - run.range.lowerBound
            let localEnd = overlap.upperBound - run.range.lowerBound
            let midBits = enable ? (bits | format.rawValue) : (bits & ~format.rawValue)
            let left = String(value.prefix(localStart))
            let mid = String(value.dropFirst(localStart).prefix(max(localEnd - localStart, 0)))
            let right = String(value.dropFirst(localEnd))
            var pieces: [LexicalNode] = []
            if !left.isEmpty { pieces.append(.text(left, format: bits, type: node.type)) }
            if !mid.isEmpty { pieces.append(.text(mid, format: midBits, type: node.type)) }
            if !right.isEmpty { pieces.append(.text(right, format: bits, type: node.type)) }
            if !pieces.isEmpty {
                replace(at: path, with: pieces)
            }
        }
        selection = range
        return EditorChange(before: range, after: range, selection: range)
    }

    @discardableResult
    public mutating func setLink(_ url: String?, in range: Range<Int>, rel: String? = "noreferrer") -> EditorChange {
        if let url {
            let projection = EditorProjection.project(document)
            if let path = linkCovering(range, in: projection) {
                record()
                document.update(at: path) { node in
                    node.fields["url"] = .string(url)
                }
            } else {
                setLink(url, from: projection.point(at: range.lowerBound), to: projection.point(at: range.upperBound), rel: rel)
            }
        } else {
            record()
            unwrapLinks(in: range)
        }
        selection = range
        return EditorChange(before: range, after: range, selection: range)
    }

    public func link(at offset: Int) -> String? {
        let projection = EditorProjection.project(document)
        for run in projection.runs {
            if case .text(_, _, let link, _) = run.kind, run.range.contains(offset) || run.range.upperBound == offset {
                return link
            }
        }
        return nil
    }

    @discardableResult
    public mutating func insertLineBreak(at offset: Int) -> EditorChange {
        record()
        let point = EditorProjection.project(document).point(at: offset)
        guard let node = document.node(at: point.path), node.isText else {
            selection = offset..<offset
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
        }
        let value = node.plainText
        let cut = min(point.offset, value.count)
        let left = String(value.prefix(cut))
        let right = String(value.dropFirst(cut))
        var pieces: [LexicalNode] = []
        if !left.isEmpty { pieces.append(.text(left, format: node.formatBits, type: node.type)) }
        pieces.append(LexicalNode(type: "linebreak", fields: ["version": .int(1)], children: []))
        if !right.isEmpty { pieces.append(.text(right, format: node.formatBits, type: node.type)) }
        replace(at: point.path, with: pieces)
        let caret = offset + 1
        selection = caret..<caret
        return EditorChange(before: offset..<offset, after: offset..<(offset + 1), selection: selection)
    }

    @discardableResult
    public mutating func indent(at offset: Int) -> EditorChange {
        let point = EditorProjection.project(document).point(at: offset)
        let block = blockPath(containing: point.path)
        if document.node(at: block)?.type == "listitem" {
            indentListItem(at: block)
            renumberLists()
        }
        selection = offset..<offset
        return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
    }

    @discardableResult
    public mutating func outdent(at offset: Int) -> EditorChange {
        let point = EditorProjection.project(document).point(at: offset)
        let block = blockPath(containing: point.path)
        if document.node(at: block)?.type == "listitem" {
            outdentListItem(at: block)
            renumberLists()
        }
        selection = offset..<offset
        return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
    }

    @discardableResult
    public mutating func moveBlock(at offset: Int, by delta: Int) -> EditorChange {
        record()
        let point = EditorProjection.project(document).point(at: offset)
        let block = blockPath(containing: point.path)
        guard let index = block.first else {
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
        }
        let target = index + delta
        guard document.root.children.indices.contains(index), document.root.children.indices.contains(target) else {
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
        }
        document.update(at: []) { root in
            let node = root.children.remove(at: index)
            root.children.insert(node, at: target)
        }
        selection = offset..<offset
        return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
    }

    @discardableResult
    public mutating func deleteCard(at offset: Int) -> EditorChange {
        let projection = EditorProjection.project(document)
        guard let run = projection.runs.first(where: { run in
            if case .attachment = run.kind {
                return run.range.contains(offset) || run.range.lowerBound == offset
            }
            return false
        }) else {
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
        }
        return replaceText(in: run.range, with: "")
    }

    public mutating func splitBlock(at offset: Int) {
        let projection = EditorProjection.project(document)
        let point = projection.point(at: min(offset, projection.text.count))
        splitBlock(at: point, recordUndo: false)
    }

    public mutating func splitBlock(at point: EditorPoint) {
        splitBlock(at: point, recordUndo: true)
    }

    private mutating func splitBlock(at point: EditorPoint, recordUndo: Bool) {
        if recordUndo { record() }
        let block = blockPath(containing: point.path)
        if let item = document.node(at: block), item.type == "listitem", item.inlineText().isEmpty {
            liftListItem(block)
            return
        }
        guard let node = document.node(at: point.path) else { return }
        if node.isCard {
            insertSibling(after: point.path, node: .paragraph())
            return
        }
        let textPath = node.isText ? point.path : point.path + [max(node.children.count - 1, 0)]
        guard let textNode = document.node(at: textPath), textNode.isText else {
            let blockPath = node.isContainer ? point.path : Array(point.path.dropLast())
            insertSibling(after: blockPath, node: .paragraph())
            return
        }
        let text = textNode.plainText
        let cut = text.index(text.startIndex, offsetBy: min(point.offset, text.count))
        let left = String(text[..<cut])
        let right = String(text[cut...])
        let format = textNode.formatBits
        let textType = textNode.type
        document.update(at: textPath) { node in
            node.fields["text"] = .string(left)
        }
        let parentPath = Array(textPath.dropLast())
        guard let parent = document.node(at: parentPath), let textIndex = textPath.last else { return }
        let trailing = Array(parent.children.dropFirst(textIndex + 1))
        document.update(at: parentPath) { node in
            node.children = Array(node.children.prefix(textIndex + 1))
        }
        var rightChildren: [LexicalNode] = []
        if !right.isEmpty || trailing.isEmpty {
            rightChildren.append(.text(right, format: format, type: textType))
        }
        rightChildren.append(contentsOf: trailing)
        let sibling = sibling(after: parent, children: rightChildren)
        insertSibling(after: parentPath, node: sibling)
    }

    public mutating func setBlockType(_ kind: BlockKind, at path: [Int]) {
        record()
        guard let node = document.node(at: path) else { return }
        let inline = node.isContainer ? node.children : []
        let replacement: LexicalNode
        switch kind {
        case .paragraph:
            replacement = .paragraph(inline)
        case .heading(let tag):
            replacement = .element("extended-heading", children: inline, fields: ["tag": .string(tag)])
        case .quote:
            replacement = .element("extended-quote", children: inline)
        case .bulletList:
            replacement = list(inline: inline, numbered: false)
        case .numberedList:
            replacement = list(inline: inline, numbered: true)
        case .codeblock:
            replacement = LexicalNode(
                type: "codeblock",
                fields: [
                    "version": .int(1),
                    "code": .string(node.inlineText()),
                    "language": .string(""),
                    "caption": .string(""),
                ],
                children: []
            )
        }
        replace(at: path, with: [replacement])
    }

    public mutating func cycleQuote(at path: [Int]) {
        guard let node = document.node(at: path) else { return }
        switch node.type {
        case "quote", "extended-quote":
            record()
            document.update(at: path) { item in
                item.type = "aside"
            }
        case "aside":
            setBlockType(.paragraph, at: path)
        default:
            setBlockType(.quote, at: path)
        }
    }

    public mutating func toggleFormat(_ format: TextFormat, from start: EditorPoint, to end: EditorPoint) {
        let projection = EditorProjection.project(document)
        let lower = projection.offset(of: start)
        let upper = projection.offset(of: end)
        _ = toggleFormat(format, in: min(lower, upper)..<max(lower, upper))
    }

    public mutating func toggleWord(_ format: TextFormat, at point: EditorPoint) {
        guard let node = document.node(at: point.path), node.isText else { return }
        let text = node.plainText
        let cursor = min(point.offset, text.count)
        var start = cursor
        var end = cursor
        let scalars = Array(text)
        while start > 0, scalars[start - 1].isLetter || scalars[start - 1].isNumber {
            start -= 1
        }
        while end < scalars.count, scalars[end].isLetter || scalars[end].isNumber {
            end += 1
        }
        guard start < end else { return }
        toggleFormat(format, from: EditorPoint(path: point.path, offset: start), to: EditorPoint(path: point.path, offset: end))
    }

    public mutating func setLink(_ url: String?, from start: EditorPoint, to end: EditorPoint, rel: String? = "noreferrer") {
        record()
        guard start.path == end.path, let node = document.node(at: start.path), node.isText else { return }
        let text = node.plainText
        let lower = min(start.offset, end.offset)
        let upper = max(start.offset, end.offset)
        let left = String(text.prefix(lower))
        let middle = String(text.dropFirst(lower).prefix(upper - lower))
        let right = String(text.dropFirst(upper))
        var nodes: [LexicalNode] = []
        if !left.isEmpty { nodes.append(.text(left, format: node.formatBits, type: node.type)) }
        if let url, !middle.isEmpty {
            nodes.append(.element("link", children: [.text(middle, format: node.formatBits, type: node.type)], fields: [
                "url": .string(url),
                "rel": rel.map(JSONValue.string) ?? .null,
                "target": .null,
                "title": .null,
                "direction": .string("ltr"),
            ]))
        } else if !middle.isEmpty {
            nodes.append(.text(middle, format: node.formatBits, type: node.type))
        }
        if !right.isEmpty { nodes.append(.text(right, format: node.formatBits, type: node.type)) }
        replace(at: start.path, with: nodes)
    }

    @discardableResult
    public mutating func insertCard(_ node: LexicalNode, atOffset offset: Int) -> EditorChange {
        record()
        let point = EditorProjection.project(document).point(at: offset)
        let block = blockPath(containing: point.path)
        let index = block.first ?? document.root.children.count
        if document.node(at: block)?.type == "paragraph", document.node(at: block)?.inlineText().isEmpty == true {
            replace(at: block.isEmpty ? [0] : block, with: [node])
        } else if let blockIndex = block.first {
            insertSibling(after: [blockIndex], node: node)
        } else {
            document.update(at: []) { $0.children.append(node) }
        }
        let caret = EditorProjection.project(document).text.count
        selection = min(offset, caret)..<min(offset, caret)
        return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
    }

    public mutating func insertCard(_ node: LexicalNode, at index: Int) {
        record()
        document.update(at: []) { root in
            let spot = min(max(index, 0), root.children.count)
            root.children.insert(node, at: spot)
        }
    }

    public mutating func updateCard(at path: [Int], _ node: LexicalNode) {
        record()
        replace(at: path, with: [node])
    }

    public mutating func mergeImages(source: Int, onto target: Int) {
        record()
        let children = document.root.children
        guard children.indices.contains(source), children.indices.contains(target), source != target else { return }
        let dragged = children[source]
        let base = children[target]
        guard dragged.type == "image", base.type == "image" else { return }
        document.update(at: []) { root in
            root.children[target] = EditorSession.gallery(base: base, dragged: dragged)
            root.children.remove(at: source)
        }
    }

    private static func gallery(base: LexicalNode, dragged: LexicalNode) -> LexicalNode {
        func image(_ node: LexicalNode) -> JSONValue {
            let src = node.fields["src"]?.string ?? ""
            let name = src.split(separator: "/").last.map(String.init) ?? ""
            return .object([
                "src": .string(src),
                "alt": node.fields["alt"] ?? .string(""),
                "caption": .string(""),
                "fileName": .string(name),
                "width": .int(max(node.fields["width"]?.int ?? 1, 1)),
                "height": .int(max(node.fields["height"]?.int ?? 1, 1)),
                "row": .int(0),
            ])
        }
        var node = CardRegistry.node(for: "gallery") ?? LexicalNode(type: "gallery", fields: [:], children: [])
        node.fields["images"] = .array([image(base), image(dragged)])
        node.fields["caption"] = .string("")
        return node
    }

    public mutating func indentListItem(at path: [Int]) {
        record()
        guard let item = document.node(at: path), item.type == "listitem", let index = path.last, index > 0 else { return }
        let listPath = Array(path.dropLast())
        guard var list = document.node(at: listPath) else { return }
        var shell = list.children[index]
        let inline = shell.children.filter { $0.type != "list" }
        var lists = shell.children.filter { $0.type == "list" }
        let nestedItem = LexicalNode.element(
            "listitem",
            children: inline,
            fields: ["indent": .int(1), "value": .int(1)]
        )
        if lists.isEmpty {
            lists = [LexicalNode.element(
                "list",
                children: [nestedItem],
                fields: [
                    "listType": list.fields["listType"] ?? .string("bullet"),
                    "tag": list.fields["tag"] ?? .string("ul"),
                    "start": .int(1),
                ]
            )]
        } else {
            lists[0].children.insert(nestedItem, at: 0)
        }
        shell.children = lists
        list.children[index] = shell
        replace(at: listPath, with: [list])
    }

    public mutating func outdentListItem(at path: [Int]) {
        record()
        guard path.count >= 2, let item = document.node(at: path), item.type == "listitem" else { return }
        let listPath = Array(path.dropLast())
        guard document.node(at: listPath)?.type == "list", listPath.last != nil else { return }
        let parentItemPath = Array(listPath.dropLast())
        guard document.node(at: parentItemPath)?.type == "listitem" else { return }
        let grandListPath = Array(parentItemPath.dropLast())
        guard document.node(at: grandListPath)?.type == "list", let itemIndex = path.last else { return }
        document.update(at: listPath) { node in
            node.children.remove(at: itemIndex)
        }
        if document.node(at: listPath)?.children.isEmpty == true {
            document.update(at: parentItemPath) { node in
                node.children.removeAll { $0.type == "list" && $0.children.isEmpty }
            }
        }
        let parent = document.node(at: parentItemPath)
        let shellIsEmpty = parent?.inlineText().isEmpty == true
            && (parent?.children.allSatisfy { $0.type == "list" && $0.children.isEmpty } ?? false)
        let shellIndex = parentItemPath[parentItemPath.count - 1]
        document.update(at: grandListPath) { node in
            if shellIsEmpty, shellIndex < node.children.count {
                node.children.remove(at: shellIndex)
                node.children.insert(item, at: min(shellIndex, node.children.count))
            } else {
                node.children.insert(item, at: min(shellIndex + 1, node.children.count))
            }
        }
    }

    @discardableResult
    private mutating func insert(_ text: String, at point: EditorPoint, format: Int) -> [Int] {
        if let node = document.node(at: point.path), node.isText {
            return splice(text, format: format, into: point)
        }
        let path = point.path
        guard document.node(at: path)?.isContainer == true else { return point.path }
        let child = LexicalNode.text(text, format: format)
        let index = min(point.offset, document.node(at: path)?.children.count ?? 0)
        document.update(at: path) { $0.children.insert(child, at: index) }
        return path + [index]
    }

    private mutating func splice(_ text: String, format: Int, into point: EditorPoint) -> [Int] {
        guard let node = document.node(at: point.path), node.isText else { return point.path }
        let current = node.plainText
        let offset = min(point.offset, current.count)
        if node.formatBits == format || current.isEmpty {
            replaceText(at: point.path) { value in
                let index = value.index(value.startIndex, offsetBy: offset)
                value.insert(contentsOf: text, at: index)
            }
            if current.isEmpty { document.update(at: point.path) { $0.formatBits = format } }
            return point.path
        }
        let left = String(current.prefix(offset))
        let right = String(current.dropFirst(offset))
        var pieces: [LexicalNode] = []
        if !left.isEmpty { pieces.append(.text(left, format: node.formatBits, type: node.type)) }
        pieces.append(.text(text, format: format, type: node.type))
        if !right.isEmpty { pieces.append(.text(right, format: node.formatBits, type: node.type)) }
        replace(at: point.path, with: pieces)
        let inserted = (point.path.last ?? 0) + (left.isEmpty ? 0 : 1)
        return Array(point.path.dropLast()) + [inserted]
    }

    private mutating func applyInputRules(caret: Int) -> Int {
        let point = EditorProjection.project(document).point(at: min(caret, EditorProjection.project(document).text.count))
        let block = blockPath(containing: point.path)
        guard var node = document.node(at: block), node.type == "paragraph" else { return caret }
        let text = node.inlineText()
        if text == "```" || (text.hasPrefix("```") && !text.dropFirst(3).contains(" ") && !text.contains("\n")) {
            let language = String(text.dropFirst(3))
            replace(at: block, with: [codeBlock(language: language)])
            codeCapture = block
            codeFence = language.isEmpty
            return cardEnd(afterReplacing: block)
        }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            replace(at: block, with: [LexicalNode(type: "horizontalrule", fields: ["version": .int(1)], children: [])])
            return cardEnd(afterReplacing: block)
        }
        if let rule = InputRule.match(text) {
            stripPrefix(rule.prefixCount, from: &node)
            let converted: LexicalNode
            switch rule.kind {
            case .heading(let tag):
                converted = .element("extended-heading", children: node.children, fields: ["tag": .string(tag)])
            case .quote:
                converted = .element("extended-quote", children: node.children)
            case .bulletList:
                converted = list(inline: node.children, numbered: false)
            case .numberedList:
                converted = list(inline: node.children, numbered: true)
            case .paragraph, .codeblock:
                converted = node
            }
            replace(at: block, with: [converted])
            return endOfBlock(block)
        }
        return applyInlineRules(caret: caret)
    }

    private func cardEnd(afterReplacing path: [Int]) -> Int {
        let projection = EditorProjection.project(document)
        guard let index = path.first else { return projection.text.count }
        for run in projection.runs {
            if case .attachment(_, let runPath) = run.kind, runPath.first == index {
                return run.range.upperBound
            }
        }
        return projection.text.count
    }

    private func endOfBlock(_ path: [Int]) -> Int {
        let projection = EditorProjection.project(document)
        var end = 0
        for run in projection.runs {
            let runPath: [Int]
            switch run.kind {
            case .text(_, _, _, let path): runPath = path
            case .softBreak(let path): runPath = path
            case .attachment(_, let path): runPath = path
            case .blockBreak: continue
            }
            if runPath.starts(with: path) {
                end = run.range.upperBound
            }
        }
        return end
    }

    /// The return key commits a fence suffix such as `js` as the code card's language.
    /// Following letters stay in the card. Returns false once that suffix is already committed.
    public mutating func commitCodeFence() -> Bool {
        guard codeFence, let path = codeCapture, document.node(at: path)?.type == "codeblock" else { return false }
        record()
        document.update(at: path) { node in
            let current = node.fields["code"]?.string ?? ""
            if (node.fields["language"]?.string ?? "").isEmpty, Self.fenceLanguage(current) {
                node.fields["language"] = .string(current)
                node.fields["code"] = .string("")
            }
        }
        codeFence = false
        return true
    }

    private static func fenceLanguage(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 10 && value.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private func codeBlock(language: String) -> LexicalNode {
        LexicalNode(
            type: "codeblock",
            fields: ["version": .int(1), "code": .string(""), "language": .string(language), "caption": .string("")],
            children: []
        )
    }

    private mutating func applyInlineRules(caret: Int) -> Int {
        let projection = EditorProjection.project(document)
        let bounded = min(caret, projection.text.count)
        let point = projection.point(at: bounded)
        guard var node = document.node(at: point.path), node.isText else { return caret }
        var text = node.plainText
        var local = min(point.offset, text.count)
        if let adjusted = replaceDash(in: &text, caret: local) {
            local = adjusted
            node.fields["text"] = .string(text)
            document.update(at: point.path) { $0 = node }
        }
        guard var current = document.node(at: point.path), current.isText else { return local }
        text = current.plainText
        local = min(local, text.count)
        if let link = linkMatch(in: text, caret: local) {
            let before = String(text.prefix(link.range.lowerBound))
            let after = String(text.dropFirst(link.range.upperBound))
            var pieces: [LexicalNode] = []
            if !before.isEmpty { pieces.append(.text(before, format: current.formatBits, type: current.type)) }
            pieces.append(.element("link", children: [.text(link.label, format: current.formatBits, type: current.type)], fields: [
                "url": .string(link.url),
                "rel": .string("noreferrer"),
                "target": .string("_blank"),
                "title": .null,
            ]))
            if !after.isEmpty { pieces.append(.text(after, format: current.formatBits, type: current.type)) }
            replace(at: point.path, with: pieces)
            exitLink = true
            pendingFormat = TextFormat(rawValue: current.formatBits)
            pendingFormatSet = true
            return bounded - (link.range.count - link.label.count)
        }
        if let wrap = wrapMatch(in: text, caret: local) {
            let before = String(text.prefix(wrap.range.lowerBound))
            let after = String(text.dropFirst(wrap.range.upperBound))
            var pieces: [LexicalNode] = []
            if !before.isEmpty { pieces.append(.text(before, format: current.formatBits, type: current.type)) }
            pieces.append(.text(wrap.inside, format: current.formatBits | wrap.format.rawValue, type: current.type))
            if !after.isEmpty { pieces.append(.text(after, format: current.formatBits, type: current.type)) }
            replace(at: point.path, with: pieces)
            pendingFormat = TextFormat(rawValue: current.formatBits)
            pendingFormatSet = true
            return bounded - (wrap.marker.count * 2)
        }
        return caret
    }

    private func replaceDash(in text: inout String, caret: Int) -> Int? {
        let prefix = String(text.prefix(caret))
        if let range = prefix.range(of: #"---([^-])"#, options: .regularExpression) {
            let start = prefix.distance(from: prefix.startIndex, to: range.lowerBound)
            let following = prefix[prefix.index(range.lowerBound, offsetBy: 3)]
            text.replaceSubrange(text.index(text.startIndex, offsetBy: start)..<text.index(text.startIndex, offsetBy: start + 3), with: "—")
            return start + 1 + (caret > start + 3 ? 1 : 0) + (following == " " ? 0 : 0)
        }
        if let range = prefix.range(of: #"[^-]--(\s)"#, options: .regularExpression) {
            let start = prefix.distance(from: prefix.startIndex, to: range.lowerBound) + 1
            text.replaceSubrange(text.index(text.startIndex, offsetBy: start)..<text.index(text.startIndex, offsetBy: start + 2), with: "–")
            return caret - 1
        }
        return nil
    }

    private func linkMatch(in text: String, caret: Int) -> (range: Range<Int>, label: String, url: String)? {
        let prefix = String(text.prefix(caret))
        guard let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^)]+)\)$"#) else { return nil }
        let range = NSRange(prefix.startIndex..<prefix.endIndex, in: prefix)
        guard let match = regex.firstMatch(in: prefix, range: range),
              let whole = Range(match.range, in: prefix),
              let label = Range(match.range(at: 1), in: prefix),
              let url = Range(match.range(at: 2), in: prefix) else { return nil }
        let start = prefix.distance(from: prefix.startIndex, to: whole.lowerBound)
        return (start..<caret, String(prefix[label]), String(prefix[url]))
    }

    private func wrapMatch(in text: String, caret: Int) -> (range: Range<Int>, inside: String, format: TextFormat, marker: String)? {
        let prefix = String(text.prefix(caret))
        let markers: [(String, TextFormat)] = [
            ("***", TextFormat([.bold, .italic])), ("___", TextFormat([.bold, .italic])),
            ("**", .bold), ("__", .bold), ("~~", .strikethrough), ("==", .highlight),
            ("`", .code), ("^", .superscript), ("~", .`subscript`), ("*", .italic), ("_", .italic),
        ]
        for (marker, format) in markers where prefix.hasSuffix(marker) {
            let body = prefix.dropLast(marker.count)
            guard let open = body.range(of: marker, options: .backwards) else { continue }
            if let boundary = marker.first, marker.allSatisfy({ $0 == boundary }), body[..<open.lowerBound].last == boundary {
                continue
            }
            let inside = body[open.upperBound...]
            guard !inside.isEmpty, !inside.contains(marker), !inside.contains("\n") else { continue }
            let start = prefix.distance(from: prefix.startIndex, to: open.lowerBound)
            return (start..<caret, String(inside), format, marker)
        }
        return nil
    }

    private func blockPath(containing path: [Int]) -> [Int] {
        var current: [Int] = []
        var node = document.root
        var block = current
        for index in path {
            guard node.children.indices.contains(index) else { break }
            current.append(index)
            node = node.children[index]
            if node.type == "paragraph" || node.isHeading || node.isQuote || node.type == "aside" || node.type == "listitem" {
                block = current
            }
        }
        return block
    }

    private func stripPrefix(_ count: Int, from block: inout LexicalNode) {
        var remaining = count
        for index in block.children.indices {
            guard block.children[index].isText, remaining > 0 else { continue }
            var text = block.children[index].plainText
            let drop = min(remaining, text.count)
            text.removeFirst(drop)
            remaining -= drop
            block.children[index].fields["text"] = .string(text)
        }
        block.children.removeAll { $0.isText && $0.plainText.isEmpty }
    }

    private func list(inline: [LexicalNode], numbered: Bool) -> LexicalNode {
        let item = LexicalNode.element("listitem", children: inline, fields: ["value": .int(1)])
        return .element(
            "list",
            children: [item],
            fields: [
                "listType": .string(numbered ? "number" : "bullet"),
                "tag": .string(numbered ? "ol" : "ul"),
                "start": .int(1),
            ]
        )
    }

    private func sibling(after parent: LexicalNode, children: [LexicalNode]) -> LexicalNode {
        if parent.isHeading || parent.isQuote || parent.type == "aside" {
            return .paragraph(children)
        }
        if parent.type == "listitem" {
            return .element("listitem", children: children, fields: ["value": .int((parent.fields["value"]?.int ?? 1) + 1)])
        }
        return .paragraph(children)
    }

    private mutating func insertSibling(after path: [Int], node: LexicalNode) {
        guard let index = path.last else { return }
        let parent = Array(path.dropLast())
        document.update(at: parent) { container in
            container.children.insert(node, at: min(index + 1, container.children.count))
        }
    }

    private mutating func replace(at path: [Int], with nodes: [LexicalNode]) {
        guard let index = path.last else { return }
        let parent = Array(path.dropLast())
        document.update(at: parent) { container in
            guard container.children.indices.contains(index) else { return }
            container.children.remove(at: index)
            container.children.insert(contentsOf: nodes, at: index)
        }
    }

    private mutating func replaceText(at path: [Int], _ body: (inout String) -> Void) {
        document.update(at: path) { node in
            var text = node.plainText
            body(&text)
            node.fields["text"] = .string(text)
        }
    }

    private mutating func record() {
        if typing {
            if typed { return }
            typed = true
        }
        undoStack.append(Snapshot(document: document, selection: selection))
        redoStack.removeAll()
    }

    private mutating func backspaceAtBlockStart(offset: Int, projection: EditorProjection) -> EditorChange {
        let point = projection.point(at: offset)
        let block = blockPath(containing: point.path)
        guard let node = document.node(at: block) else {
            return replaceText(in: (offset - 1)..<offset, with: "")
        }
        switch node.type {
        case "heading", "extended-heading", "quote", "extended-quote", "aside":
            setBlockType(.paragraph, at: block)
            selection = offset..<offset
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
        case "listitem":
            let listParent = Array(block.dropLast(2))
            if document.node(at: listParent)?.type == "listitem" {
                outdentListItem(at: block)
            } else {
                record()
                liftListItem(block)
            }
            selection = offset..<offset
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: selection)
        case "paragraph":
            guard offset > 0 else {
                selection = 0..<0
                return EditorChange(before: 0..<0, after: 0..<0, selection: selection)
            }
            let parent = Array(block.dropLast())
            if let index = block.last, index > 0,
               let container = document.node(at: parent),
               container.children[index - 1].isCard {
                let cardPath = parent + [index - 1]
                if let run = projection.runs.first(where: { run in
                    if case .attachment(_, let path) = run.kind { return path == cardPath }
                    return false
                }) {
                    selection = run.range
                    return EditorChange(before: run.range, after: run.range, selection: selection)
                }
            }
            return replaceText(in: (offset - 1)..<offset, with: "")
        default:
            guard offset > 0 else {
                selection = 0..<0
                return EditorChange(before: 0..<0, after: 0..<0, selection: selection)
            }
            return replaceText(in: (offset - 1)..<offset, with: "")
        }
    }

    private func linkCovering(_ range: Range<Int>, in projection: EditorProjection) -> [Int]? {
        var path: [Int]?
        for run in projection.runs {
            guard case .text(_, _, .some, let runPath) = run.kind else { continue }
            let touches = range.isEmpty
                ? run.range.contains(range.lowerBound) || run.range.upperBound == range.lowerBound
                : run.range.overlaps(range)
            guard touches else { continue }
            let linkPath = Array(runPath.dropLast())
            if let path, path != linkPath { return nil }
            path = linkPath
        }
        return path
    }

    private mutating func unwrapLinks(in range: Range<Int>) {
        let projection = EditorProjection.project(document)
        var paths: [[Int]] = []
        for run in projection.runs {
            guard case .text(_, _, let link, let path) = run.kind, link != nil else { continue }
            guard !overlap(run.range, range).isEmpty else { continue }
            let linkPath = Array(path.dropLast())
            if !paths.contains(linkPath) {
                paths.append(linkPath)
            }
        }
        for path in paths.reversed() {
            guard let node = document.node(at: path), node.type == "link" else { continue }
            replace(at: path, with: node.children)
        }
    }

    private mutating func liftListItem(_ path: [Int]) {
        guard let item = document.node(at: path), item.type == "listitem", let index = path.last else { return }
        let listPath = Array(path.dropLast())
        guard let list = document.node(at: listPath), list.type == "list", let listIndex = listPath.last else { return }
        let paragraph = LexicalNode.paragraph(item.children.filter { $0.type != "list" })
        let parent = Array(listPath.dropLast())
        if list.children.count == 1 {
            replace(at: listPath, with: [paragraph])
            return
        }
        document.update(at: listPath) { node in
            if node.children.indices.contains(index) {
                node.children.remove(at: index)
            }
        }
        document.update(at: parent) { node in
            let spot = index == 0 ? listIndex : min(listIndex + 1, node.children.count)
            node.children.insert(paragraph, at: spot)
        }
    }

    private mutating func renumberLists() {
        func walk(_ node: inout LexicalNode) {
            if node.type == "list" {
                var number = node.fields["start"]?.int ?? 1
                for index in node.children.indices where node.children[index].type == "listitem" {
                    node.children[index].fields["value"] = .int(number)
                    number += 1
                }
            }
            for index in node.children.indices {
                walk(&node.children[index])
            }
        }
        walk(&document.root)
    }
}

private func overlap(_ lhs: Range<Int>, _ rhs: Range<Int>) -> Range<Int> {
    let lower = max(lhs.lowerBound, rhs.lowerBound)
    let upper = min(lhs.upperBound, rhs.upperBound)
    return lower < upper ? lower..<upper : 0..<0
}

private struct Snapshot: Equatable {
    var document: LexicalDocument
    var selection: Range<Int>
}

private struct InputRule {
    var prefixCount: Int
    var kind: BlockKind

    static func match(_ text: String) -> InputRule? {
        if text.hasPrefix("#") {
            var count = 0
            for character in text {
                if character == "#" { count += 1 } else { break }
            }
            guard count >= 1, count <= 6, text.dropFirst(count).hasPrefix(" ") else { return nil }
            return InputRule(prefixCount: count + 1, kind: .heading("h\(count)"))
        }
        if text.hasPrefix("> ") { return InputRule(prefixCount: 2, kind: .quote) }
        if text.hasPrefix("- ") || text.hasPrefix("* ") || text.hasPrefix("+ ") { return InputRule(prefixCount: 2, kind: .bulletList) }
        if text.hasPrefix("1. ") { return InputRule(prefixCount: 3, kind: .numberedList) }
        return nil
    }
}
