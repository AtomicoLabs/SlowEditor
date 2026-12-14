import Foundation

public struct EditorEmbed: Equatable, Sendable {
    public var url: String
    public var kind: String
    public var html: String
    public var title: String
    public var summary: String
    public var thumbnail: String
    public var provider: String
    public var author: String
    public var icon: String

    public init(
        url: String,
        kind: String,
        html: String = "",
        title: String = "",
        summary: String = "",
        thumbnail: String = "",
        provider: String = "",
        author: String = "",
        icon: String = ""
    ) {
        self.url = url
        self.kind = kind
        self.html = html
        self.title = title
        self.summary = summary
        self.thumbnail = thumbnail
        self.provider = provider
        self.author = author
        self.icon = icon
    }
}

public protocol EditorEmbedding: Sendable {
    func oembed(url: String, type: String) async throws -> EditorEmbed
}

public struct CardDisplay: Equatable, Sendable {
    public var title: String
    public var detail: String
    public var accent: String

    public init(title: String, detail: String, accent: String) {
        self.title = title
        self.detail = detail
        self.accent = accent
    }
}

public enum CardEditing {
    public static let calloutColors = ["grey", "white", "blue", "green", "yellow", "red", "pink", "purple", "accent"]

    public static func display(of node: LexicalNode, uploading: Bool = false) -> CardDisplay {
        if node.isLocked {
            return CardDisplay(title: "Locked \(node.type)", detail: "", accent: "")
        }
        if uploading, node.type == "image" {
            return CardDisplay(title: "Uploading", detail: "", accent: node.fields["cardWidth"]?.string ?? "regular")
        }
        switch node.type {
        case "image":
            let alt = node.fields["alt"]?.string ?? ""
            let src = node.fields["src"]?.string ?? ""
            let title = alt.isEmpty ? (src.isEmpty ? "Image" : src) : alt
            return CardDisplay(title: title, detail: plain(node.fields["caption"]?.string ?? ""), accent: node.fields["cardWidth"]?.string ?? "regular")
        case "horizontalrule":
            return CardDisplay(title: "", detail: "", accent: "divider")
        case "codeblock":
            let language = node.fields["language"]?.string ?? ""
            return CardDisplay(title: language.isEmpty ? "Code" : language, detail: node.fields["code"]?.string ?? "", accent: "")
        case "markdown":
            return CardDisplay(title: "Markdown", detail: node.fields["markdown"]?.string ?? "", accent: "")
        case "html":
            return CardDisplay(title: "HTML", detail: node.fields["html"]?.string ?? "", accent: "")
        case "callout":
            return CardDisplay(
                title: node.fields["calloutEmoji"]?.string ?? "💡",
                detail: plain(node.fields["calloutText"]?.string ?? ""),
                accent: node.fields["backgroundColor"]?.string ?? "blue"
            )
        case "toggle":
            let heading = plain(node.fields["heading"]?.string ?? "")
            return CardDisplay(title: heading.isEmpty ? "Toggle" : heading, detail: plain(node.fields["content"]?.string ?? ""), accent: "")
        case "button":
            let text = node.fields["buttonText"]?.string ?? ""
            return CardDisplay(title: text.isEmpty ? "Button" : text, detail: node.fields["buttonUrl"]?.string ?? "", accent: node.fields["alignment"]?.string ?? "center")
        case "gallery":
            let sources = imageSources(node.fields["images"])
            return CardDisplay(title: "Gallery", detail: sources.joined(separator: "\n"), accent: plain(node.fields["caption"]?.string ?? ""))
        case "video":
            return CardDisplay(title: "Video", detail: "\(node.fields["duration"]?.int ?? 0)s · \(node.fields["fileSize"]?.int ?? 0)", accent: node.fields["thumbnailSrc"]?.string ?? "")
        case "audio":
            let title = node.fields["title"]?.string ?? ""
            return CardDisplay(title: title.isEmpty ? "Audio" : title, detail: "\(node.fields["duration"]?.int ?? 0)s", accent: node.fields["thumbnailSrc"]?.string ?? "")
        case "header":
            let heading = plain(node.fields["header"]?.string ?? "")
            let subheading = plain(node.fields["subheader"]?.string ?? "")
            let version = node.fields["version"]?.int.map(String.init) ?? ""
            let title = heading.isEmpty ? ["Header", version].filter { !$0.isEmpty }.joined(separator: " ") : heading
            let layout = node.fields["layout"]?.string ?? ""
            let alignment = node.fields["alignment"]?.string ?? ""
            let background = node.fields["backgroundColor"]?.string ?? ""
            let image = (node.fields["backgroundImageSrc"]?.string ?? "").isEmpty ? "" : "image"
            let size = node.fields["backgroundSize"]?.string ?? ""
            let swapped = node.fields["swapped"] == .bool(true) ? "swapped" : ""
            let button = node.fields["buttonEnabled"] == .bool(true)
                ? [node.fields["buttonText"]?.string ?? "", node.fields["buttonUrl"]?.string ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                : ""
            return CardDisplay(
                title: title,
                detail: [subheading, layout, alignment, background, size, swapped, image, button].filter { !$0.isEmpty }.joined(separator: " "),
                accent: [version, node.fields["style"]?.string ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            )
        case "signup":
            let header = plain(node.fields["header"]?.string ?? "")
            let subheader = plain(node.fields["subheader"]?.string ?? "")
            let labels = array(node.fields["labels"]).compactMap(\.string).joined(separator: ", ")
            let button = node.fields["buttonText"]?.string ?? ""
            let disclaimer = plain(node.fields["disclaimer"]?.string ?? "")
            let layout = node.fields["layout"]?.string ?? ""
            let alignment = node.fields["alignment"]?.string ?? ""
            let background = node.fields["backgroundColor"]?.string ?? ""
            let image = (node.fields["backgroundImageSrc"]?.string ?? "").isEmpty ? "" : "image"
            let size = node.fields["backgroundSize"]?.string ?? ""
            let success = node.fields["successMessage"]?.string ?? ""
            let swapped = node.fields["swapped"] == .bool(true) ? "swapped" : ""
            return CardDisplay(
                title: header.isEmpty ? "Signup" : header,
                detail: [subheader, labels].filter { !$0.isEmpty }.joined(separator: " "),
                accent: [swapped, success, size, button, disclaimer, layout, alignment, background, image].filter { !$0.isEmpty }.joined(separator: " ")
            )
        case "product":
            let title = plain(node.fields["productTitle"]?.string ?? "")
            let button = node.fields["productButtonEnabled"] == .bool(true) ? (node.fields["productButton"]?.string ?? node.fields["productButtonText"]?.string ?? "") : ""
            return CardDisplay(title: title.isEmpty ? "Product" : title, detail: plain(node.fields["productDescription"]?.string ?? ""), accent: button)
        case "call-to-action":
            let shown = node.fields["showButton"] != .bool(false)
            let button = shown ? [node.fields["buttonText"]?.string ?? "", node.fields["buttonUrl"]?.string ?? ""].filter { !$0.isEmpty }.joined(separator: " ") : ""
            let sponsor = node.fields["hasSponsorLabel"] == .bool(true) ? CardEditing.plain(node.fields["sponsorLabel"]?.string ?? "") : ""
            let dividers = node.fields["showDividers"] == .bool(false) ? "no dividers" : ""
            let background = node.fields["backgroundColor"]?.string ?? ""
            return CardDisplay(title: plain(node.fields["textValue"]?.string ?? "").isEmpty ? "Call to action" : plain(node.fields["textValue"]?.string ?? ""), detail: button, accent: [sponsor, node.fields["layout"]?.string ?? "", node.fields["alignment"]?.string ?? "", node.fields["linkColor"]?.string ?? "", dividers, background].filter { !$0.isEmpty }.joined(separator: " "))
        case "paywall":
            return CardDisplay(title: "Public preview", detail: "", accent: "")
        case "email":
            return CardDisplay(title: "Email", detail: plain(node.fields["html"]?.string ?? ""), accent: "")
        case "email-cta":
            return CardDisplay(title: "Email call to action", detail: plain(node.fields["html"]?.string ?? ""), accent: node.fields["segment"]?.string ?? "")
        case "transistor":
            return CardDisplay(title: "Transistor", detail: "", accent: node.fields["accentColor"]?.string ?? "")
        case "file":
            let name = node.fields["fileTitle"]?.string ?? ""
            let fileName = node.fields["fileName"]?.string ?? ""
            return CardDisplay(title: name.isEmpty ? (fileName.isEmpty ? "File" : fileName) : name, detail: "\(node.fields["fileSize"]?.int ?? 0)", accent: fileName)
        case "bookmark":
            let metadata = object(node.fields["metadata"])
            let title = metadata["title"]?.string ?? ""
            let url = node.fields["url"]?.string ?? ""
            return CardDisplay(title: title.isEmpty ? (url.isEmpty ? "Bookmark" : url) : title, detail: metadata["description"]?.string ?? "", accent: metadata["thumbnail"]?.string ?? "")
        case "embed":
            let metadata = object(node.fields["metadata"])
            let title = metadata["title"]?.string ?? ""
            let provider = metadata["publisher"]?.string ?? metadata["provider_name"]?.string ?? ""
            let thumb = metadata["thumbnail"]?.string ?? metadata["thumbnail_url"]?.string ?? ""
            return CardDisplay(
                title: title.isEmpty ? (provider.isEmpty ? "Embed" : provider) : title,
                detail: node.fields["embedType"]?.string ?? "",
                accent: thumb
            )
        default:
            return CardDisplay(title: CardRegistry.definition(for: node.type)?.title ?? node.type, detail: "", accent: "")
        }
    }

    public static func applying(_ values: [String: String], to node: LexicalNode) -> LexicalNode {
        var copy = node
        for (key, value) in values where accepts(key, on: node) {
            if key == "labels" {
                let labels = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                copy.fields[key] = .array(labels.map { JSONValue.string($0) })
            } else if key == "swapped" || key == "buttonEnabled" {
                copy.fields[key] = .bool(value == "true")
            } else {
                copy.fields[key] = .string(value)
            }
        }
        return copy
    }

    public static func imageNode(src: String, alt: String = "", caption: String = "", href: String = "") -> LexicalNode {
        var node = CardRegistry.node(for: "image") ?? LexicalNode.image(src: src)
        node.fields["src"] = .string(src)
        node.fields["alt"] = .string(alt)
        node.fields["caption"] = .string(caption)
        node.fields["href"] = .string(href)
        return node
    }

    public static func bookmark(from embed: EditorEmbed, caption: String = "") -> LexicalNode {
        var node = CardRegistry.node(for: "bookmark")!
        node.fields["url"] = .string(embed.url)
        node.fields["caption"] = .string(caption)
        node.fields["metadata"] = metadata(from: embed)
        return node
    }

    public static func embedCard(from embed: EditorEmbed, caption: String = "") -> LexicalNode {
        var node = CardRegistry.node(for: "embed")!
        node.fields["url"] = .string(embed.url)
        node.fields["embedType"] = .string(embed.kind)
        node.fields["html"] = .string(embed.html)
        node.fields["caption"] = .string(caption)
        node.fields["metadata"] = metadata(from: embed)
        return node
    }

    public static func node(from embed: EditorEmbed, caption: String = "") -> LexicalNode {
        let rich = !embed.html.isEmpty || embed.kind == "video" || embed.kind == "rich" || embed.kind == "photo"
        if embed.kind == "bookmark" || !rich {
            return bookmark(from: embed, caption: caption)
        }
        return embedCard(from: embed, caption: caption)
    }

    public static let galleryLimit = 9

    public static func galleryNode(sources: [String], caption: String = "") -> LexicalNode {
        var node = CardRegistry.node(for: "gallery")!
        node.fields["caption"] = .string(caption)
        node.fields["images"] = .array(sources.prefix(galleryLimit).map { .object(["src": .string($0)]) })
        return node
    }

    public static func addingImage(_ src: String, to node: LexicalNode) -> LexicalNode {
        var copy = node
        var images = array(copy.fields["images"])
        guard images.count < galleryLimit else { return copy }
        images.append(.object(["src": .string(src)]))
        copy.fields["images"] = .array(images)
        return copy
    }

    public static func videoNode(
        src: String,
        thumbnail: String = "",
        duration: Int = 0,
        bytes: Int = 0,
        fileName: String = "",
        mimeType: String = "",
        width: Int = 0,
        height: Int = 0,
        loop: Bool = false,
        caption: String = ""
    ) -> LexicalNode {
        var node = CardRegistry.node(for: "video")!
        node.fields["src"] = .string(src)
        node.fields["caption"] = .string(caption)
        node.fields["loop"] = .bool(loop)
        node.fields["thumbnailSrc"] = .string(thumbnail)
        node.fields["duration"] = .int(duration)
        node.fields["fileSize"] = .int(bytes)
        node.fields["fileName"] = .string(fileName)
        node.fields["mimeType"] = .string(mimeType)
        if width > 0 { node.fields["width"] = .int(width) }
        if height > 0 { node.fields["height"] = .int(height) }
        return node
    }

    public static func audioNode(src: String, title: String = "", thumbnail: String = "", duration: Int = 0, bytes: Int = 0, caption: String = "") -> LexicalNode {
        var node = CardRegistry.node(for: "audio")!
        node.fields["src"] = .string(src)
        node.fields["title"] = .string(title)
        node.fields["caption"] = .string(caption)
        node.fields["thumbnailSrc"] = .string(thumbnail)
        node.fields["duration"] = .int(duration)
        node.fields["fileSize"] = .int(bytes)
        return node
    }

    public static func fileNode(src: String, fileName: String, title: String = "", bytes: Int = 0, caption: String = "") -> LexicalNode {
        var node = CardRegistry.node(for: "file")!
        node.fields["src"] = .string(src)
        node.fields["fileName"] = .string(fileName)
        node.fields["fileTitle"] = .string(title)
        node.fields["fileSize"] = .int(bytes)
        node.fields["fileCaption"] = .string(caption)
        return node
    }

    public static func signup(labels: [String], on node: LexicalNode) -> LexicalNode {
        var copy = node
        copy.fields["labels"] = .array(labels.map { .string($0) })
        return copy
    }

    public static func settingLoop(_ loop: Bool, on node: LexicalNode) -> LexicalNode {
        var copy = node
        copy.fields["loop"] = .bool(loop)
        return copy
    }

    public static func uploadedVideo(
        data: Data,
        filename: String,
        mimeType: String,
        thumbnail: Data? = nil,
        duration: Int = 0,
        width: Int = 0,
        height: Int = 0,
        loop: Bool = false,
        caption: String = "",
        using uploader: any EditorAssetUploading
    ) async throws -> LexicalNode {
        let url = try await uploader.upload(data: data, filename: filename, mimeType: mimeType)
        var thumb = ""
        if let thumbnail {
            thumb = try await uploader.upload(data: thumbnail, filename: "thumb.jpg", mimeType: "image/jpeg").absoluteString
        }
        return videoNode(src: url.absoluteString, thumbnail: thumb, duration: duration, bytes: data.count, fileName: filename, mimeType: mimeType, width: width, height: height, loop: loop, caption: caption)
    }

    public static func uploadedAudio(
        data: Data,
        filename: String,
        mimeType: String,
        title: String,
        duration: Int,
        using uploader: any EditorAssetUploading
    ) async throws -> LexicalNode {
        let url = try await uploader.upload(data: data, filename: filename, mimeType: mimeType)
        return audioNode(src: url.absoluteString, title: title, duration: duration, bytes: data.count)
    }

    public static func uploadedFile(
        data: Data,
        filename: String,
        mimeType: String,
        title: String,
        using uploader: any EditorAssetUploading
    ) async throws -> LexicalNode {
        let url = try await uploader.upload(data: data, filename: filename, mimeType: mimeType)
        return fileNode(src: url.absoluteString, fileName: filename, title: title, bytes: data.count)
    }

    public static func uploadedImage(
        data: Data,
        filename: String,
        mimeType: String,
        alt: String = "",
        caption: String = "",
        href: String = "",
        using uploader: any EditorAssetUploading
    ) async throws -> LexicalNode {
        let url = try await uploader.upload(data: data, filename: filename, mimeType: mimeType)
        return imageNode(src: url.absoluteString, alt: alt, caption: caption, href: href)
    }

    public static func resolved(_ url: String, using embedder: any EditorEmbedding) async throws -> LexicalNode {
        node(from: try await embedder.oembed(url: url, type: "embed"))
    }

    public static func plain(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func accepts(_ key: String, on node: LexicalNode) -> Bool {
        if CardRegistry.definition(for: node.type)?.editors.contains(where: { $0.key == key }) == true { return true }
        switch node.type {
        case "image":
            return ["src", "alt", "caption", "href", "cardWidth", "alignment", "title"].contains(key)
        case "callout":
            return key == "backgroundColor" || key == "calloutEmoji" || key == "calloutText"
        case "button":
            return key == "alignment"
        case "call-to-action":
            return key == "layout"
        case "signup":
            return ["layout", "alignment", "backgroundColor", "backgroundImageSrc", "backgroundSize", "successMessage", "swapped", "labels"].contains(key)
        case "embed":
            return ["url", "embedType", "html", "caption"].contains(key)
        case "header":
            return ["style", "size", "backgroundImageSrc", "layout", "alignment", "backgroundColor", "backgroundSize", "swapped", "buttonEnabled"].contains(key)
        case "transistor":
            return key == "accentColor" || key == "backgroundColor"
        default:
            return false
        }
    }

    private static func metadata(from embed: EditorEmbed) -> JSONValue {
        .object([
            "title": .string(embed.title),
            "description": .string(embed.summary),
            "thumbnail": .string(embed.thumbnail),
            "thumbnail_url": .string(embed.thumbnail),
            "author": .string(embed.author),
            "author_name": .string(embed.author),
            "publisher": .string(embed.provider),
            "provider_name": .string(embed.provider),
            "icon": .string(embed.icon),
        ])
    }

    private static func imageSources(_ value: JSONValue?) -> [String] {
        array(value).compactMap { item in
            if case .object(let fields) = item { return fields["src"]?.string }
            return nil
        }
    }

    private static func array(_ value: JSONValue?) -> [JSONValue] {
        if case .array(let values) = value { return values }
        return []
    }

    private static func object(_ value: JSONValue?) -> [String: JSONValue] {
        if case .object(let fields) = value { return fields }
        return [:]
    }
}
