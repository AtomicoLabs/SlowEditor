import XCTest
@testable import SlowEditor

final class PluginTests: XCTestCase {
    func testImagePluginInsertsTheUploadedURL() async throws {
        let uploader = FakeUploader(url: URL(string: "https://cdn.example/a.jpg")!)
        let plugin = ImageCardPlugin(uploader: uploader)
        var document = LexicalDocument()
        try await plugin.insert(data: Data([1, 2, 3]), filename: "a.jpg", mimeType: "image/jpeg", into: &document, at: 1)
        XCTAssertEqual(uploader.uploads.first?.filename, "a.jpg")
        XCTAssertEqual(document.root.children[1].type, "image")
        XCTAssertEqual(document.root.children[1].fields["src"]?.string, "https://cdn.example/a.jpg")
    }

    func testUnsplashPluginDownloadsThenUploadsAndCaptions() async throws {
        let uploader = FakeUploader(url: URL(string: "https://cdn.example/unsplash.jpg")!)
        let search = FakeUnsplash()
        let plugin = UnsplashCardPlugin(search: search, uploader: uploader)
        let photo = UnsplashPhoto(
            id: "photo-1",
            photographer: "Ada",
            photographerURL: "https://unsplash.com/@ada",
            unsplashURL: "https://unsplash.com",
            downloadLocation: "https://api.unsplash.com/photos/photo-1/download"
        )
        var document = LexicalDocument()
        try await plugin.insert(photo, into: &document, at: 1)
        XCTAssertEqual(search.events, ["download"])
        XCTAssertEqual(uploader.uploads.first?.data, Data([9]))
        let caption = document.root.children[1].fields["caption"]?.string ?? ""
        XCTAssertTrue(caption.contains("Ada"))
        XCTAssertTrue(caption.contains("https://unsplash.com/@ada"))
        XCTAssertTrue(caption.contains("https://unsplash.com"))
        XCTAssertEqual(document.root.children[1].fields["src"]?.string, "https://cdn.example/unsplash.jpg")
    }
}

private final class FakeUploader: EditorAssetUploading, @unchecked Sendable {
    var url: URL
    var uploads: [(data: Data, filename: String, mimeType: String)] = []

    init(url: URL) { self.url = url }

    func upload(data: Data, filename: String, mimeType: String) async throws -> URL {
        uploads.append((data, filename, mimeType))
        return url
    }
}

private final class FakeUnsplash: UnsplashSearching, @unchecked Sendable {
    var events: [String] = []

    func search(query: String) async throws -> [UnsplashPhoto] { [] }

    func download(_ photo: UnsplashPhoto) async throws -> Data {
        events.append("download")
        return Data([9])
    }
}
