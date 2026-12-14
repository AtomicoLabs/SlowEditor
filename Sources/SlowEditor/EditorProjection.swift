import CoreGraphics
import Foundation

public enum BlockMetrics {
    public static let step: CGFloat = 18
    public static let gutter: CGFloat = 22

    public static func textIndent(for style: BlockStyle) -> CGFloat {
        let marker: CGFloat = (style.kind == "list" || style.kind == "quote") ? gutter : 0
        return CGFloat(max(style.depth, 0)) * step + marker
    }
}

public enum PresentedBlock: Equatable, Sendable {
    case paragraph
    case heading
    case quote
    case list
    case card
}

public struct BlockStyle: Equatable, Sendable {
    public var kind: String
    public var headingLevel: Int
    public var listType: String
    public var depth: Int
    public var ordinal: Int

    public init(kind: String, headingLevel: Int = 0, listType: String = "", depth: Int = 0, ordinal: Int = 0) {
        self.kind = kind
        self.headingLevel = headingLevel
        self.listType = listType
        self.depth = depth
        self.ordinal = ordinal
    }

    public static let paragraph = BlockStyle(kind: "paragraph")

    public var token: String {
        "\(kind)|\(headingLevel)|\(listType)|\(depth)|\(ordinal)"
    }
}

public struct PresentedRun: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text(String, format: Int, link: String?, path: [Int])
        case attachment(type: String, path: [Int])
        case softBreak(path: [Int])
        case blockBreak
    }

    public var kind: Kind
    public var range: Range<Int>
    public var block: PresentedBlock
    public var style: BlockStyle
}

public struct EditorProjection: Equatable, Sendable {
    public var text: String
    public var runs: [PresentedRun]

    public static func project(_ document: LexicalDocument) -> EditorProjection {
        var builder = Builder()
        builder.walk(document.root.children, path: [], separate: true, style: .paragraph)
        return EditorProjection(text: builder.text, runs: builder.runs)
    }

    public func point(at offset: Int) -> EditorPoint {
        if text.isEmpty {
            if case .text(_, _, _, let path) = runs.first?.kind {
                return EditorPoint(path: path, offset: 0)
            }
            return EditorPoint(path: [0], offset: 0)
        }
        let clamped = min(max(offset, 0), text.count)
        var nearest = EditorPoint(path: [0], offset: 0)
        for run in runs {
            switch run.kind {
            case .text(_, _, _, let path):
                if clamped >= run.range.lowerBound && clamped <= run.range.upperBound {
                    return EditorPoint(path: path, offset: clamped - run.range.lowerBound)
                }
                if run.range.upperBound <= clamped {
                    nearest = EditorPoint(path: path, offset: run.range.count)
                }
            case .attachment(_, let path):
                if run.range.contains(clamped) || clamped == run.range.upperBound {
                    nearest = EditorPoint(path: path, offset: 0)
                }
            case .softBreak(let path):
                if run.range.contains(clamped) {
                    return EditorPoint(path: path, offset: 0)
                }
            case .blockBreak:
                continue
            }
        }
        return nearest
    }

    func offset(of point: EditorPoint) -> Int {
        for run in runs {
            switch run.kind {
            case .text(_, _, _, let path), .softBreak(let path):
                if path == point.path {
                    return run.range.lowerBound + min(point.offset, run.range.count)
                }
            case .attachment(_, let path):
                if path == point.path {
                    return run.range.lowerBound + min(point.offset, 1)
                }
            case .blockBreak:
                continue
            }
        }
        return text.count
    }

    public func style(at offset: Int) -> BlockStyle {
        let clamped = min(max(offset, 0), text.count)
        var ended = BlockStyle.paragraph
        for run in runs {
            if run.range.isEmpty {
                if run.range.lowerBound == clamped, case .text = run.kind {
                    return run.style
                }
                continue
            }
            if run.range.contains(clamped) {
                return run.style
            }
            if run.range.upperBound <= clamped {
                ended = run.style
            }
        }
        return ended
    }
}

private struct Builder {
    var text = ""
    var runs: [PresentedRun] = []
    private var link: String?

    mutating func walk(_ nodes: [LexicalNode], path: [Int], separate: Bool, style: BlockStyle) {
        var ordinal = 0
        var previous: BlockStyle?
        for (index, node) in nodes.enumerated() {
            let childPath = path + [index]
            let childStyle = styled(node, inherited: style, ordinal: &ordinal)
            if separate, index > 0, node.type != "link" {
                appendBreak(previous ?? childStyle)
            } else if node.type == "list", !text.isEmpty {
                appendBreak(previous ?? childStyle)
            }
            previous = childStyle
            if node.type == "link" {
                let saved = link
                link = node.fields["url"]?.string
                walk(node.children, path: childPath, separate: false, style: childStyle)
                link = saved
            } else if node.isText {
                var textStyle = childStyle
                if node.type == "tk" { textStyle.kind = "tk" }
                appendText(node, path: childPath, style: textStyle)
            } else if node.isCard {
                appendAttachment(node, path: childPath, style: BlockStyle(kind: "card"))
            } else if node.type == "linebreak" {
                appendSoftBreak(path: childPath, style: childStyle)
            } else if node.children.isEmpty {
                appendAnchor(path: childPath, style: childStyle)
            } else {
                let splitsChildren = node.type == "list" || node.type == "root" || node.type == "toggle"
                walk(node.children, path: childPath, separate: splitsChildren, style: childStyle)
            }
            if node.type == "listitem", node.inlineText().isEmpty, !node.children.contains(where: { $0.type == "list" }) {
                appendPlaceholder(path: childPath, style: childStyle)
            }
        }
    }

    func styled(_ node: LexicalNode, inherited: BlockStyle, ordinal: inout Int) -> BlockStyle {
        var style = inherited
        switch node.type {
        case "heading", "extended-heading":
            style.kind = "heading"
            let tag = node.fields["tag"]?.string ?? "h2"
            style.headingLevel = Int(tag.dropFirst()) ?? 2
        case "quote", "extended-quote":
            style.kind = "quote"
        case "aside":
            style.kind = "aside"
        case "list":
            style.kind = "list"
            style.listType = node.fields["listType"]?.string ?? "bullet"
            style.depth = inherited.depth + 1
            style.ordinal = 0
        case "listitem":
            ordinal += 1
            style.kind = "list"
            style.ordinal = ordinal
        case "paragraph":
            if inherited.kind != "list" {
                style.kind = "paragraph"
                style.ordinal = 0
            }
        default:
            break
        }
        return style
    }

    mutating func appendText(_ node: LexicalNode, path: [Int], style: BlockStyle) {
        let value = node.plainText
        let start = text.count
        text += value
        runs.append(PresentedRun(
            kind: .text(value, format: node.formatBits, link: link, path: path),
            range: start..<(start + value.count),
            block: presented(style),
            style: style
        ))
    }

    mutating func appendPlaceholder(path: [Int], style: BlockStyle) {
        let value = style.listType == "number" ? "\(max(style.ordinal, 1))." : "•"
        let start = text.count
        text += value
        runs.append(PresentedRun(
            kind: .text(value, format: 0, link: nil, path: path),
            range: start..<(start + value.count),
            block: presented(style),
            style: style
        ))
    }

    mutating func appendAnchor(path: [Int], style: BlockStyle) {
        let start = text.count
        runs.append(PresentedRun(
            kind: .text("", format: 0, link: link, path: path),
            range: start..<start,
            block: presented(style),
            style: style
        ))
    }

    mutating func appendAttachment(_ node: LexicalNode, path: [Int], style: BlockStyle) {
        let start = text.count
        text += "\u{FFFC}"
        runs.append(PresentedRun(
            kind: .attachment(type: node.type, path: path),
            range: start..<(start + 1),
            block: .card,
            style: style
        ))
    }

    mutating func appendSoftBreak(path: [Int], style: BlockStyle) {
        let start = text.count
        text += "\u{2028}"
        runs.append(PresentedRun(
            kind: .softBreak(path: path),
            range: start..<(start + 1),
            block: presented(style),
            style: style
        ))
    }

    mutating func appendBreak(_ style: BlockStyle) {
        let start = text.count
        text += "\n"
        runs.append(PresentedRun(kind: .blockBreak, range: start..<(start + 1), block: presented(style), style: style))
    }

    func presented(_ style: BlockStyle) -> PresentedBlock {
        switch style.kind {
        case "heading": return .heading
        case "quote", "aside": return .quote
        case "list": return .list
        case "card": return .card
        default: return .paragraph
        }
    }
}
