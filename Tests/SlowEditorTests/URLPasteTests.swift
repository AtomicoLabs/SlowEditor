import XCTest
@testable import SlowEditor

final class URLPasteTests: XCTestCase {
    func testEmptyPasteTriesEmbedThenBookmarkThenLink() async {
        struct Embedder: EditorEmbedding {
            var mode: String
            func oembed(url: String, type: String) async throws -> EditorEmbed {
                if mode == "none" { throw EditorError(message: "missing") }
                if type == "embed", mode == "embed" {
                    return EditorEmbed(url: url, kind: "video", html: "<iframe></iframe>", title: "Clip")
                }
                if type == "bookmark", mode == "bookmark" || mode == "embed" {
                    return EditorEmbed(url: url, kind: "bookmark", title: "Example")
                }
                throw EditorError(message: "missing")
            }
        }

        let embed = await URLPaste.resolve(url: "https://video.example/a", replacingSelection: false, using: Embedder(mode: "embed"))
        guard case .card(let embedNode) = embed else { return XCTFail("embed missing") }
        XCTAssertEqual(embedNode.type, "embed")
        XCTAssertEqual(embedNode.fields["html"]?.string, "<iframe></iframe>")

        let bookmark = await URLPaste.resolve(url: "https://example.com", replacingSelection: false, using: Embedder(mode: "bookmark"))
        guard case .card(let bookmarkNode) = bookmark else { return XCTFail("bookmark missing") }
        XCTAssertEqual(bookmarkNode.type, "bookmark")
        XCTAssertEqual(bookmarkNode.fields["url"]?.string, "https://example.com")

        let link = await URLPaste.resolve(url: "https://example.com/post", replacingSelection: false, using: Embedder(mode: "none"))
        XCTAssertEqual(link, .link("https://example.com/post"))

        let selected = await URLPaste.resolve(url: "https://example.com", replacingSelection: true, using: Embedder(mode: "embed"))
        XCTAssertEqual(selected, .link("https://example.com"))
    }

    func testSnippetsSaveListAndDelete() async throws {
        let store = MemorySnippets()
        let saved = try await store.save(name: "Sign-off", lexical: "{\"root\":{}}")
        let listed = try await store.list()
        XCTAssertEqual(listed.map(\.name), ["Sign-off"])
        try await store.delete(id: saved.id)
        let empty = try await store.list()
        XCTAssertTrue(empty.isEmpty)
    }
}
