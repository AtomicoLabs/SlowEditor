import Foundation

public struct EditorSnippet: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var lexical: String

    public init(id: String, name: String, lexical: String) {
        self.id = id
        self.name = name
        self.lexical = lexical
    }
}

public protocol EditorSnippets: Sendable {
    func list() async throws -> [EditorSnippet]
    func save(name: String, lexical: String) async throws -> EditorSnippet
    func delete(id: String) async throws
}

public struct EditorGIF: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var url: String
    public var preview: String

    public init(id: String, title: String, url: String, preview: String) {
        self.id = id
        self.title = title
        self.url = url
        self.preview = preview
    }
}

public protocol EditorGIFSearching: Sendable {
    func search(query: String) async throws -> [EditorGIF]
}

public final class MemorySnippets: EditorSnippets, @unchecked Sendable {
    private var items: [EditorSnippet] = []

    public init() {}

    public func list() async throws -> [EditorSnippet] { items }

    public func save(name: String, lexical: String) async throws -> EditorSnippet {
        let item = EditorSnippet(id: "snippet-\(items.count + 1)", name: name, lexical: lexical)
        items.append(item)
        return item
    }

    public func delete(id: String) async throws {
        items.removeAll { $0.id == id }
    }
}

public enum URLPaste {
    public enum Destination: Equatable {
        case card(LexicalNode)
        case link(String)
    }

    public static func resolve(url: String, replacingSelection: Bool, using embedder: (any EditorEmbedding)?) async -> Destination {
        guard !replacingSelection, let embedder else { return .link(url) }
        if let rich = try? await embedder.oembed(url: url, type: "embed"), !rich.html.isEmpty {
            return .card(CardEditing.embedCard(from: rich))
        }
        if let saved = try? await embedder.oembed(url: url, type: "bookmark"), !saved.url.isEmpty {
            return .card(CardEditing.bookmark(from: saved))
        }
        return .link(url)
    }
}
