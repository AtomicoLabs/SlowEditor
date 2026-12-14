import Foundation

public struct EditorError: Error, Equatable, Sendable {
    public var message: String
}

public struct TextFormat: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let bold = TextFormat(rawValue: 1)
    public static let italic = TextFormat(rawValue: 2)
    public static let strikethrough = TextFormat(rawValue: 4)
    public static let underline = TextFormat(rawValue: 8)
    public static let code = TextFormat(rawValue: 16)
    public static let `subscript` = TextFormat(rawValue: 32)
    public static let superscript = TextFormat(rawValue: 64)
    public static let highlight = TextFormat(rawValue: 128)
}

public struct LexicalNode: Equatable, Sendable {
    public var type: String
    public var fields: [String: JSONValue]
    public var children: [LexicalNode]

    public init(type: String, fields: [String: JSONValue], children: [LexicalNode]) {
        self.type = type
        self.fields = fields
        self.children = children
    }

    public static let containers: Set<String> = [
        "root", "paragraph", "heading", "extended-heading", "quote", "extended-quote", "aside", "list", "listitem", "link",
    ]

    public static let known: Set<String> = containers.union([
        "extended-text", "text", "tk", "linebreak", "codeblock", "horizontalrule",
        "image", "gallery", "audio", "video", "file", "bookmark", "html", "markdown",
        "callout", "toggle", "button", "header", "product", "signup", "embed",
        "paywall", "email", "email-cta", "call-to-action", "transistor", "zwnj",
    ])

    public var isContainer: Bool { Self.containers.contains(type) }
    public var isText: Bool { type == "extended-text" || type == "text" || type == "tk" }
    public var isHeading: Bool { type == "heading" || type == "extended-heading" }
    public var isQuote: Bool { type == "quote" || type == "extended-quote" }
    public var isCard: Bool { !isContainer && !isText && type != "linebreak" }
    public var isLocked: Bool {
        if !Self.known.contains(type) { return true }
        return children.contains(where: \.isLocked)
    }

    public var plainText: String { fields["text"]?.string ?? "" }

    public var formatBits: Int {
        get { fields["format"]?.int ?? 0 }
        set { fields["format"] = .int(newValue) }
    }

    public var json: JSONValue {
        var stored = fields
        stored["type"] = .string(type)
        if isContainer {
            stored["children"] = .array(children.map(\.json))
        }
        return .object(stored)
    }

    static func parse(_ value: JSONValue) throws -> LexicalNode {
        guard case .object(var object) = value, case .string(let type) = object["type"] else {
            throw EditorError(message: "Missing node")
        }
        object.removeValue(forKey: "type")
        guard containers.contains(type) else {
            return LexicalNode(type: type, fields: object, children: [])
        }
        let rawChildren = object.removeValue(forKey: "children")
        let children: [LexicalNode]
        if case .array(let array) = rawChildren {
            children = try array.map(parse)
        } else {
            children = []
        }
        return LexicalNode(type: type, fields: object, children: children)
    }

    public static func text(_ text: String, format: Int = 0, type: String = "extended-text") -> LexicalNode {
        LexicalNode(
            type: type,
            fields: [
                "detail": .int(0),
                "format": .int(format),
                "mode": .string("normal"),
                "style": .string(""),
                "text": .string(text),
                "version": .int(1),
            ],
            children: []
        )
    }

    public static func element(_ type: String, children: [LexicalNode] = [], fields: [String: JSONValue] = [:]) -> LexicalNode {
        var stored: [String: JSONValue] = [
            "direction": .null,
            "format": .string(""),
            "indent": .int(0),
            "version": .int(1),
        ]
        for (key, value) in fields { stored[key] = value }
        return LexicalNode(type: type, fields: stored, children: children)
    }

    public static func paragraph(_ children: [LexicalNode] = []) -> LexicalNode {
        element("paragraph", children: children)
    }

    public static func image(src: String, caption: String = "") -> LexicalNode {
        LexicalNode(
            type: "image",
            fields: [
                "version": .int(1),
                "src": .string(src),
                "alt": .string(""),
                "title": .string(""),
                "caption": .string(caption),
                "cardWidth": .string("regular"),
                "href": .string(""),
                "width": .null,
                "height": .null,
            ],
            children: []
        )
    }

    func inlineText() -> String {
        if isText { return plainText }
        return children.map { $0.inlineText() }.joined()
    }
}

public struct LexicalDocument: Equatable, Sendable {
    public var root: LexicalNode

    public init() {
        root = .element("root", children: [.paragraph()])
    }

    public init(lexical: String) throws {
        let value = try JSONValue.parse(lexical)
        guard case .object(let object) = value, let rootValue = object["root"] else {
            throw EditorError(message: "Missing root")
        }
        root = try LexicalNode.parse(rootValue)
    }

    public init(html: String) {
        let blocks = HTMLImport.blocks(from: html)
        root = .element("root", children: blocks.isEmpty ? [.paragraph()] : blocks)
    }

    public func lexicalJSON() throws -> String {
        let data = try JSONValue.object(["root": root.json]).data()
        return String(decoding: data, as: UTF8.self)
    }

    public var containsLockedNodes: Bool { root.isLocked }

    public var wordCount: Int {
        words(in: root).split { $0.isWhitespace }.filter { !$0.isEmpty }.count
    }

    public func removingAdjacentPlaceholderImages() -> LexicalDocument {
        var copy = self
        copy.root = dropPlaceholderImages(copy.root)
        return copy
    }

    public var tkCount: Int {
        var count = 0
        func walk(_ node: LexicalNode) {
            if node.type == "tk" { count += 1 }
            node.children.forEach(walk)
        }
        walk(root)
        return count
    }

    private func words(in node: LexicalNode) -> String {
        if node.isText { return node.plainText + " " }
        if node.isCard {
            let fields = LexicalDocument.wordCountFields[node.type] ?? []
            return fields.map { field in
                let raw = node.fields[field]?.string ?? ""
                return raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            }.joined(separator: " ")
        }
        return node.children.map { words(in: $0) }.joined()
    }

    static let wordCountFields: [String: [String]] = [
        "image": ["caption"], "gallery": ["caption"], "audio": ["title", "caption"],
        "video": ["caption"], "file": ["fileTitle", "fileCaption"], "bookmark": ["caption"],
        "codeblock": ["code", "caption"], "html": ["html"], "markdown": ["markdown"],
        "callout": ["calloutText"], "toggle": ["heading", "content"], "button": ["buttonText"],
        "header": ["header", "subheader"], "product": ["productTitle", "productDescription"],
        "embed": ["caption"], "email": ["html"], "email-cta": ["html"],
        "call-to-action": ["html"], "signup": ["header", "subheader"],
    ]

    public var accessibilityMarkup: String {
        root.children.map { $0.markup(prefix: "") }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    func node(at path: [Int]) -> LexicalNode? {
        var current = root
        for index in path {
            guard current.children.indices.contains(index) else { return nil }
            current = current.children[index]
        }
        return current
    }

    mutating func update(at path: [Int], _ body: (inout LexicalNode) -> Void) {
        if path.isEmpty {
            body(&root)
            return
        }
        updateChild(&root, path: path, body)
    }

    private func updateChild(_ node: inout LexicalNode, path: [Int], _ body: (inout LexicalNode) -> Void) {
        guard let index = path.first, node.children.indices.contains(index) else { return }
        if path.count == 1 {
            body(&node.children[index])
            return
        }
        updateChild(&node.children[index], path: Array(path.dropFirst()), body)
    }
}

private func dropPlaceholderImages(_ node: LexicalNode) -> LexicalNode {
    var node = node
    node.children = node.children.map(dropPlaceholderImages)
    node.children = node.children.enumerated().filter { index, child in
        guard child.type == "image", (child.fields["src"]?.string ?? "").isEmpty else { return true }
        return !filledImage(beside: index, in: node.children)
    }.map(\.element)
    return node
}

private func filledImage(beside index: Int, in nodes: [LexicalNode]) -> Bool {
    for step in [-1, 1] {
        var cursor = index + step
        while nodes.indices.contains(cursor), isBlankParagraph(nodes[cursor]) {
            cursor += step
        }
        if nodes.indices.contains(cursor),
           nodes[cursor].type == "image",
           !(nodes[cursor].fields["src"]?.string ?? "").isEmpty {
            return true
        }
    }
    return false
}

private func isBlankParagraph(_ node: LexicalNode) -> Bool {
    node.type == "paragraph" && node.inlineText().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

private extension LexicalNode {
    func markup(prefix: String) -> String {
        if isHeading {
            let tag = fields["tag"]?.string ?? "h2"
            return prefix + tagPrefix(tag) + children.map { $0.markup(prefix: "") }.joined()
        }
        if isText {
            let text = plainText
            guard !text.isEmpty else { return "" }
            if formatBits & TextFormat.bold.rawValue != 0 {
                return "<b>\(text)</b>"
            }
            return text
        }
        if isCard {
            if type == "image", let src = fields["src"]?.string, !src.isEmpty {
                return prefix + "image " + src
            }
            return prefix + type
        }
        return prefix + children.map { $0.markup(prefix: "") }.joined()
    }

    func tagPrefix(_ tag: String) -> String {
        switch tag {
        case "h1": return "# "
        case "h3": return "### "
        case "h4": return "#### "
        case "h5": return "##### "
        case "h6": return "###### "
        default: return "## "
        }
    }
}
