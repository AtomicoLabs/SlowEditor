import Foundation

public protocol EditorAssetUploading: Sendable {
    func upload(data: Data, filename: String, mimeType: String) async throws -> URL
}

public struct UnsplashPhoto: Equatable, Sendable {
    public var id: String
    public var photographer: String
    public var photographerURL: String
    public var unsplashURL: String
    public var downloadLocation: String

    public init(
        id: String,
        photographer: String,
        photographerURL: String,
        unsplashURL: String,
        downloadLocation: String
    ) {
        self.id = id
        self.photographer = photographer
        self.photographerURL = photographerURL
        self.unsplashURL = unsplashURL
        self.downloadLocation = downloadLocation
    }
}

public protocol UnsplashSearching: Sendable {
    func search(query: String) async throws -> [UnsplashPhoto]
    func download(_ photo: UnsplashPhoto) async throws -> Data
}

public protocol EditorPlugin: Identifiable, Sendable where ID == String {
    var title: String { get }
    var systemImage: String { get }
}

public struct ImageCardPlugin: EditorPlugin, Sendable {
    public var id: String { "image" }
    public var title: String { "Image" }
    public var systemImage: String { "photo" }
    public var uploader: any EditorAssetUploading

    public init(uploader: any EditorAssetUploading) {
        self.uploader = uploader
    }

    public func insert(
        data: Data,
        filename: String,
        mimeType: String,
        into document: inout LexicalDocument,
        at index: Int
    ) async throws {
        let url = try await uploader.upload(data: data, filename: filename, mimeType: mimeType)
        var session = EditorSession(document: document)
        session.insertCard(.image(src: url.absoluteString), at: index)
        document = session.document
    }
}

public struct UnsplashCardPlugin: EditorPlugin, Sendable {
    public var id: String { "unsplash" }
    public var title: String { "Unsplash" }
    public var systemImage: String { "sparkles" }
    public var searchClient: any UnsplashSearching
    public var uploader: any EditorAssetUploading

    public init(search: any UnsplashSearching, uploader: any EditorAssetUploading) {
        self.searchClient = search
        self.uploader = uploader
    }

    public func insert(
        _ photo: UnsplashPhoto,
        into document: inout LexicalDocument,
        at index: Int
    ) async throws {
        let bytes = try await searchClient.download(photo)
        let filename = photo.id.isEmpty ? "unsplash.jpg" : "\(photo.id).jpg"
        let url = try await uploader.upload(data: bytes, filename: filename, mimeType: "image/jpeg")
        let caption = "Photo by \(photo.photographer) (\(photo.photographerURL)) on Unsplash (\(photo.unsplashURL))"
        var node = LexicalNode.image(src: url.absoluteString, caption: caption)
        node.fields["unsplashId"] = .string(photo.id)
        var session = EditorSession(document: document)
        session.insertCard(node, at: index)
        document = session.document
    }
}
