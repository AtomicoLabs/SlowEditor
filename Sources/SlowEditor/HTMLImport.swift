import Foundation

enum HTMLImport {
    static func blocks(from html: String) -> [LexicalNode] {
        var parser = Parser(html)
        let nodes = parser.parseBlocks(stop: nil)
        return mergeHTML(nodes)
    }

    private static func mergeHTML(_ nodes: [LexicalNode]) -> [LexicalNode] {
        var merged: [LexicalNode] = []
        for node in nodes {
            if node.type == "html", let last = merged.last, last.type == "html" {
                let combined = (last.fields["html"]?.string ?? "") + (node.fields["html"]?.string ?? "")
                merged[merged.count - 1].fields["html"] = .string(combined)
            } else {
                merged.append(node)
            }
        }
        return merged
    }
}

private struct Parser {
    let characters: [Character]
    var index = 0

    init(_ html: String) { characters = Array(html) }

    mutating func parseBlocks(stop: String?) -> [LexicalNode] {
        var nodes: [LexicalNode] = []
        var loose = ""
        func flushLoose() {
            let text = decode(loose).trimmingCharacters(in: .whitespacesAndNewlines)
            loose = ""
            if !text.isEmpty {
                nodes.append(.paragraph([.text(text)]))
            }
        }
        while index < characters.count {
            if characters[index] == "<" {
                guard let tag = readTag() else { break }
                if tag.closing, tag.name == stop {
                    flushLoose()
                    return nodes
                }
                if tag.closing { continue }
                flushLoose()
                if let block = takeBlock(tag) {
                    nodes.append(block)
                } else {
                    let raw = takeUnknown(tag)
                    nodes.append(htmlCard(raw))
                }
            } else {
                loose.append(characters[index])
                index += 1
            }
        }
        flushLoose()
        return nodes
    }

    mutating func takeBlock(_ tag: Tag) -> LexicalNode? {
        switch tag.name {
        case "p":
            return .paragraph(parseInline(stop: "p"))
        case "h1", "h2", "h3", "h4", "h5", "h6":
            return .element("extended-heading", children: parseInline(stop: tag.name), fields: ["tag": .string(tag.name)])
        case "blockquote":
            return .element("extended-quote", children: parseInline(stop: "blockquote"))
        case "ul", "ol":
            return list(tag.name)
        case "pre":
            let code = parseRaw(stop: "pre")
            let stripped = code.replacingOccurrences(of: "<code>", with: "").replacingOccurrences(of: "</code>", with: "")
            return codeblock(decode(stripped))
        case "hr":
            return LexicalNode(type: "horizontalrule", fields: ["version": .int(1)], children: [])
        case "img":
            return .image(src: tag.attributes["src"] ?? "")
        case "div", "section", "article":
            return nil
        default:
            return nil
        }
    }

    mutating func list(_ name: String) -> LexicalNode {
        var items: [LexicalNode] = []
        while index < characters.count {
            skipSpace()
            guard characters[index] == "<", let tag = readTag() else { break }
            if tag.closing, tag.name == name { break }
            if tag.closing { continue }
            if tag.name == "li" {
                let children = parseInline(stop: "li")
                items.append(.element("listitem", children: children, fields: ["value": .int(items.count + 1)]))
            } else {
                _ = takeUnknown(tag)
            }
        }
        let numbered = name == "ol"
        return .element(
            "list",
            children: items,
            fields: [
                "listType": .string(numbered ? "number" : "bullet"),
                "tag": .string(name),
                "start": .int(1),
            ]
        )
    }

    mutating func parseInline(stop: String, format: Int = 0) -> [LexicalNode] {
        var nodes: [LexicalNode] = []
        var text = ""
        func flush() {
            if !text.isEmpty {
                nodes.append(.text(decode(text), format: format))
                text = ""
            }
        }
        while index < characters.count {
            if characters[index] == "<" {
                guard let tag = readTag() else { break }
                if tag.closing, tag.name == stop { break }
                if tag.closing { continue }
                flush()
                if tag.name == "br" {
                    nodes.append(LexicalNode(type: "linebreak", fields: ["version": .int(1)], children: []))
                } else if tag.name == "a" {
                    let linked = parseInline(stop: "a", format: format)
                    nodes.append(.element("link", children: linked, fields: [
                        "url": .string(tag.attributes["href"] ?? ""),
                        "rel": .string(tag.attributes["rel"] ?? "noreferrer"),
                        "target": .string(tag.attributes["target"] ?? "_blank"),
                        "title": .null,
                    ]))
                } else if let bit = formatBit(tag.name) {
                    nodes.append(contentsOf: parseInline(stop: tag.name, format: format | bit))
                } else if tag.name == "img" {
                    nodes.append(.image(src: tag.attributes["src"] ?? ""))
                } else {
                    text += takeUnknown(tag)
                }
            } else {
                text.append(characters[index])
                index += 1
            }
        }
        flush()
        return nodes
    }

    func formatBit(_ name: String) -> Int? {
        switch name {
        case "strong", "b": return TextFormat.bold.rawValue
        case "em", "i": return TextFormat.italic.rawValue
        case "s", "del", "strike": return TextFormat.strikethrough.rawValue
        case "u": return TextFormat.underline.rawValue
        case "code": return TextFormat.code.rawValue
        case "sub": return TextFormat.`subscript`.rawValue
        case "sup": return TextFormat.superscript.rawValue
        case "mark": return TextFormat.highlight.rawValue
        default: return nil
        }
    }

    mutating func parseRaw(stop: String) -> String {
        var raw = ""
        while index < characters.count {
            if characters[index] == "<" {
                let mark = index
                if let tag = readTag(), tag.closing, tag.name == stop { break }
                raw += String(characters[mark..<index])
            } else {
                raw.append(characters[index])
                index += 1
            }
        }
        return raw
    }

    mutating func takeUnknown(_ tag: Tag) -> String {
        if tag.selfClosing { return tag.source }
        let inner = parseRaw(stop: tag.name)
        return tag.source + inner + "</\(tag.name)>"
    }

    mutating func readTag() -> Tag? {
        guard index < characters.count, characters[index] == "<" else { return nil }
        let start = index
        index += 1
        if index < characters.count, characters[index] == "/" {
            index += 1
            let name = readName()
            skipUntil(">")
            if index < characters.count { index += 1 }
            return Tag(name: name, closing: true, selfClosing: false, attributes: [:], source: String(characters[start..<index]))
        }
        let name = readName()
        var attributes: [String: String] = [:]
        while index < characters.count, characters[index] != ">" && characters[index] != "/" {
            skipSpace()
            let key = readName()
            skipSpace()
            var value = ""
            if index < characters.count, characters[index] == "=" {
                index += 1
                skipSpace()
                value = readValue()
            }
            if !key.isEmpty { attributes[key.lowercased()] = decode(value) }
        }
        var selfClosing = false
        if index < characters.count, characters[index] == "/" {
            selfClosing = true
            index += 1
        }
        if index < characters.count, characters[index] == ">" { index += 1 }
        return Tag(
            name: name,
            closing: false,
            selfClosing: selfClosing || name == "hr" || name == "img" || name == "br",
            attributes: attributes,
            source: String(characters[start..<index])
        )
    }

    mutating func readName() -> String {
        var name = ""
        while index < characters.count, characters[index].isLetter || characters[index].isNumber || characters[index] == "-" {
            name.append(characters[index])
            index += 1
        }
        return name.lowercased()
    }

    mutating func readValue() -> String {
        guard index < characters.count else { return "" }
        let quote = characters[index]
        if quote == "\"" || quote == "'" {
            index += 1
            var value = ""
            while index < characters.count, characters[index] != quote {
                value.append(characters[index])
                index += 1
            }
            if index < characters.count { index += 1 }
            return value
        }
        var value = ""
        while index < characters.count, !characters[index].isWhitespace && characters[index] != ">" {
            value.append(characters[index])
            index += 1
        }
        return value
    }

    mutating func skipSpace() {
        while index < characters.count, characters[index].isWhitespace { index += 1 }
    }

    mutating func skipUntil(_ mark: Character) {
        while index < characters.count, characters[index] != mark { index += 1 }
    }

    func decode(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }

    func htmlCard(_ html: String) -> LexicalNode {
        LexicalNode(type: "html", fields: ["version": .int(1), "html": .string(html)], children: [])
    }

    func codeblock(_ code: String) -> LexicalNode {
        LexicalNode(
            type: "codeblock",
            fields: ["version": .int(1), "code": .string(code), "language": .string(""), "caption": .string("")],
            children: []
        )
    }
}

private struct Tag {
    var name: String
    var closing: Bool
    var selfClosing: Bool
    var attributes: [String: String]
    var source: String
}
