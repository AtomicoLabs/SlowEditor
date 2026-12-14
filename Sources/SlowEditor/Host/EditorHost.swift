import Foundation

public struct EditorLink: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var url: String

    public init(id: String, title: String, url: String) {
        self.id = id
        self.title = title
        self.url = url
    }
}

public protocol EditorLinkSearching: Sendable {
    func search(query: String) async -> [EditorLink]
}

public struct EditorHost: Sendable {
    public var links: (any EditorLinkSearching)?
    public var uploader: (any EditorAssetUploading)?
    public var embedder: (any EditorEmbedding)?
    public var unsplash: (any UnsplashSearching)?
    public var gifs: (any EditorGIFSearching)?
    public var snippets: (any EditorSnippets)?
    public var siteTitle: String
    public var siteDescription: String

    public init(
        links: (any EditorLinkSearching)? = nil,
        uploader: (any EditorAssetUploading)? = nil,
        embedder: (any EditorEmbedding)? = nil,
        unsplash: (any UnsplashSearching)? = nil,
        gifs: (any EditorGIFSearching)? = nil,
        snippets: (any EditorSnippets)? = nil,
        siteTitle: String = "",
        siteDescription: String = ""
    ) {
        self.links = links
        self.uploader = uploader
        self.embedder = embedder
        self.unsplash = unsplash
        self.gifs = gifs
        self.snippets = snippets
        self.siteTitle = siteTitle
        self.siteDescription = siteDescription
    }
}
