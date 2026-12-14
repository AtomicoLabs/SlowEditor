import Foundation

public enum InlineHTML {
    public static func nodes(from html: String) -> [LexicalNode] {
        var parser = InlineParser(html)
        return parser.parse(stop: nil, format: 0)
    }

    public static func html(from nodes: [LexicalNode]) -> String {
        nodes.map(render).joined()
    }

    private static let wraps: [(TextFormat, String)] = [
        (.bold, "strong"),
        (.italic, "em"),
        (.strikethrough, "s"),
        (.underline, "u"),
        (.code, "code"),
        (.`subscript`, "sub"),
        (.superscript, "sup"),
        (.highlight, "mark"),
    ]

    private static func render(_ node: LexicalNode) -> String {
        if node.type == "linebreak" { return "<br>" }
        if node.type == "link" {
            let href = escape(node.fields["url"]?.string ?? "")
            return "<a href=\"\(href)\">\(html(from: node.children))</a>"
        }
        guard node.isText, !node.plainText.isEmpty else {
            return html(from: node.children)
        }
        var html = escape(node.plainText)
        for (format, tag) in wraps.reversed() where node.formatBits & format.rawValue != 0 {
            html = "<\(tag)>\(html)</\(tag)>"
        }
        return html
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

private struct InlineParser {
    let characters: [Character]
    var index = 0

    init(_ html: String) { characters = Array(html) }

    mutating func parse(stop: String?, format: Int) -> [LexicalNode] {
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
                if tag.closing, tag.name == stop {
                    flush()
                    return nodes
                }
                if tag.closing { continue }
                flush()
                if tag.name == "br" {
                    nodes.append(LexicalNode(type: "linebreak", fields: ["version": .int(1)], children: []))
                } else if tag.name == "a" {
                    let linked = parse(stop: "a", format: format)
                    nodes.append(.element("link", children: linked, fields: [
                        "url": .string(tag.attributes["href"] ?? ""),
                        "rel": .string("noreferrer"),
                        "target": .string("_blank"),
                        "title": .null,
                    ]))
                } else if let bit = formatBit(tag.name) {
                    nodes.append(contentsOf: parse(stop: tag.name, format: format | bit))
                } else if tag.selfClosing {
                    continue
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

    mutating func takeUnknown(_ tag: Tag) -> String {
        if tag.selfClosing { return tag.source }
        var raw = ""
        while index < characters.count {
            if characters[index] == "<" {
                let mark = index
                if let next = readTag(), next.closing, next.name == tag.name { break }
                raw += String(characters[mark..<index])
            } else {
                raw.append(characters[index])
                index += 1
            }
        }
        return tag.source + raw + "</\(tag.name)>"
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
        let void = name == "br" || name == "hr" || name == "img"
        return Tag(
            name: name,
            closing: false,
            selfClosing: selfClosing || void,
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
}

private struct Tag {
    var name: String
    var closing: Bool
    var selfClosing: Bool
    var attributes: [String: String]
    var source: String
}
