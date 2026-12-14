import Foundation

public struct CardField: Equatable, Sendable {
    public var key: String
    public var label: String
    public var html: Bool

    public init(key: String, label: String, html: Bool = false) {
        self.key = key
        self.label = label
        self.html = html
    }
}

public struct CardControls: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let edit = CardControls(rawValue: 1)
    public static let width = CardControls(rawValue: 2)
    public static let visibility = CardControls(rawValue: 4)
    public static let snippet = CardControls(rawValue: 8)
    public static let standard: CardControls = [.edit, .width, .visibility, .snippet]
}

public struct CardDefinition: Equatable, Sendable {
    public var type: String
    public var title: String
    public var section: String
    public var fields: [String: JSONValue]
    public var editors: [CardField]
    public var controls: CardControls

    public var node: LexicalNode {
        LexicalNode(type: type, fields: fields, children: [])
    }
}

public enum CardRegistry {
    public static let cards: [CardDefinition] = [
        card("image", "Image", "Primary", ["src": "", "caption": "", "title": "", "alt": "", "cardWidth": "regular", "href": ""], [.init(key: "alt", label: "Alt"), .init(key: "caption", label: "Caption", html: true), .init(key: "href", label: "Link")]),
        card("horizontalrule", "Divider", "Primary", [:], [], controls: [.width]),
        card("codeblock", "Code", "Primary", ["code": "", "language": "", "caption": ""], [.init(key: "code", label: "Code"), .init(key: "language", label: "Language"), .init(key: "caption", label: "Caption", html: true)]),
        card("markdown", "Markdown", "Primary", ["markdown": ""], [.init(key: "markdown", label: "Markdown")]),
        card("html", "HTML", "Primary", ["html": ""], [.init(key: "html", label: "HTML")]),
        card("callout", "Callout", "Primary", ["calloutEmoji": "💡", "calloutText": "", "backgroundColor": "blue"], [.init(key: "calloutEmoji", label: "Emoji"), .init(key: "calloutText", label: "Text", html: true)]),
        card("toggle", "Toggle", "Primary", ["heading": "", "content": ""], [.init(key: "heading", label: "Heading", html: true), .init(key: "content", label: "Content", html: true)]),
        card("button", "Button", "Primary", ["buttonText": "", "buttonUrl": "", "alignment": "center"], [.init(key: "buttonText", label: "Text"), .init(key: "buttonUrl", label: "URL")]),
        card("bookmark", "Bookmark", "Primary", ["url": "", "caption": "", "metadata": .object([:])], [.init(key: "url", label: "URL"), .init(key: "caption", label: "Caption", html: true)]),
        card("embed", "Embed", "Embeds", ["url": "", "embedType": "", "html": "", "caption": "", "metadata": .object([:])], [.init(key: "url", label: "URL"), .init(key: "caption", label: "Caption", html: true)]),
        card("gallery", "Gallery", "Primary", ["caption": "", "images": .array([])], [.init(key: "caption", label: "Caption", html: true)]),
        card("video", "Video", "Primary", ["src": "", "caption": "", "loop": .bool(false)], [.init(key: "caption", label: "Caption", html: true)]),
        card("audio", "Audio", "Primary", ["src": "", "title": "", "caption": ""], [.init(key: "title", label: "Title"), .init(key: "caption", label: "Caption", html: true)]),
        card("file", "File", "Primary", ["src": "", "fileName": "", "fileTitle": "", "fileCaption": ""], [.init(key: "fileTitle", label: "Title"), .init(key: "fileCaption", label: "Caption")]),
        card("header", "Header", "Primary", ["header": "", "subheader": "", "size": "medium", "style": "dark", "buttonEnabled": .bool(false), "buttonText": "", "buttonUrl": "", "backgroundImageSrc": ""], [.init(key: "buttonText", label: "Button"), .init(key: "buttonUrl", label: "Button URL"), .init(key: "header", label: "Header"), .init(key: "subheader", label: "Subheader")], version: 2),
        card("signup", "Signup", "Email", ["header": "", "subheader": "", "disclaimer": "", "buttonText": "Subscribe", "alignment": "left", "labels": .array([])], [.init(key: "header", label: "Header"), .init(key: "subheader", label: "Subheader"), .init(key: "disclaimer", label: "Disclaimer"), .init(key: "buttonText", label: "Button")]),
        card("product", "Product", "Primary", ["productTitle": "", "productDescription": "", "productUrl": "", "productButton": "", "productButtonEnabled": .bool(false), "productImageSrc": "", "productImageAlt": ""], [.init(key: "productTitle", label: "Title"), .init(key: "productDescription", label: "Description", html: true), .init(key: "productImageAlt", label: "Alt"), .init(key: "productButton", label: "Button"), .init(key: "productUrl", label: "URL")]),
        card("call-to-action", "Call to action", "Primary", ["layout": "minimal", "textValue": "", "showButton": .bool(true), "buttonText": "", "buttonUrl": "", "imageUrl": ""], [.init(key: "textValue", label: "Text"), .init(key: "buttonText", label: "Button"), .init(key: "buttonUrl", label: "Button URL"), .init(key: "imageUrl", label: "Image")]),
        card("paywall", "Public preview", "Email", [:], [], controls: []),
        card("email", "Email", "Email", ["html": ""], [.init(key: "html", label: "Content", html: true)]),
        card("email-cta", "Email call to action", "Email", ["html": "", "segment": "status:free", "showButton": .bool(false), "showDividers": .bool(true), "alignment": "left", "buttonText": "", "buttonUrl": ""], [.init(key: "html", label: "Content", html: true), .init(key: "buttonText", label: "Button")]),
        card("transistor", "Transistor", "Embeds", ["accentColor": "", "backgroundColor": ""], []),
    ]

    public static func definition(for type: String) -> CardDefinition? {
        cards.first { $0.type == type }
    }

    public static func node(for type: String) -> LexicalNode? {
        definition(for: type)?.node
    }

    public static func editing(_ node: LexicalNode, key: String, value: JSONValue) -> LexicalNode {
        var copy = node
        copy.fields[key] = value
        return copy
    }

    private static func card(
        _ type: String,
        _ title: String,
        _ section: String,
        _ fields: [String: JSONValue],
        _ editors: [CardField],
        controls: CardControls = .standard,
        version: Int = 1
    ) -> CardDefinition {
        var stored = fields
        stored["version"] = .int(version)
        return CardDefinition(type: type, title: title, section: section, fields: stored, editors: editors, controls: controls)
    }
}

public struct CardToolbar: Equatable, Sendable {
    public var canEdit: Bool
    public var canWidth: Bool
    public var canVisibility: Bool
    public var canSnippet: Bool

    public static func controls(for type: String) -> CardToolbar {
        guard let card = CardRegistry.definition(for: type) else {
            return CardToolbar(canEdit: false, canWidth: false, canVisibility: false, canSnippet: false)
        }
        return CardToolbar(
            canEdit: card.controls.contains(.edit),
            canWidth: card.controls.contains(.width),
            canVisibility: card.controls.contains(.visibility),
            canSnippet: card.controls.contains(.snippet)
        )
    }
}

extension JSONValue: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
}
