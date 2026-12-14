import XCTest
@testable import SlowEditor

final class BasicCardTests: XCTestCase {
    func testBasicCardsHaveKoenigDefaults() {
        let callout = CardRegistry.node(for: "callout")
        XCTAssertEqual(callout?.fields["calloutEmoji"]?.string, "💡")
        XCTAssertEqual(callout?.fields["backgroundColor"]?.string, "blue")
        XCTAssertEqual(CardRegistry.node(for: "button")?.fields["alignment"]?.string, "center")
        XCTAssertTrue(CardRegistry.definition(for: "horizontalrule")?.editors.isEmpty == true)
        XCTAssertEqual(CardEditing.display(of: CardRegistry.node(for: "horizontalrule")!).accent, "divider")
        for type in ["image", "codeblock", "markdown", "html", "callout", "toggle", "button", "bookmark", "embed"] {
            let node = CardRegistry.node(for: type)!
            XCTAssertFalse(node.isLocked, type)
            XCTAssertFalse(CardEditing.display(of: node).title.isEmpty, type)
        }
    }

    func testEditingACaptionKeepsExtraKeys() {
        var image = CardEditing.imageNode(src: "https://cdn.example/a.jpg", alt: "Hill")
        image.fields["keep"] = .string("yes")
        let edited = CardEditing.applying(["caption": "<p>Sky</p>", "href": "https://example.com"], to: image)
        XCTAssertEqual(edited.fields["keep"]?.string, "yes")
        XCTAssertEqual(edited.fields["alt"]?.string, "Hill")
        XCTAssertEqual(edited.fields["caption"]?.string, "<p>Sky</p>")
        XCTAssertEqual(CardEditing.display(of: edited).detail, "Sky")
    }

    func testCalloutEditStoresColourAndText() {
        let node = CardRegistry.node(for: "callout")!
        let edited = CardEditing.applying([
            "calloutEmoji": "🔥",
            "calloutText": "<p>Watch</p>",
            "backgroundColor": "red",
        ], to: node)
        XCTAssertEqual(edited.fields["calloutEmoji"]?.string, "🔥")
        XCTAssertEqual(CardEditing.display(of: edited).detail, "Watch")
        XCTAssertEqual(CardEditing.display(of: edited).accent, "red")
        XCTAssertEqual(edited.fields["version"]?.int, 1)
    }

    func testCodeMarkdownAndHTMLRoundTripTheirFields() {
        let code = CardEditing.applying(["code": "print(1)", "language": "python", "caption": "<em>run</em>"], to: CardRegistry.node(for: "codeblock")!)
        XCTAssertEqual(code.fields["language"]?.string, "python")
        XCTAssertEqual(CardEditing.display(of: code).detail, "print(1)")
        let markdown = CardEditing.applying(["markdown": "# Hi"], to: CardRegistry.node(for: "markdown")!)
        XCTAssertEqual(CardEditing.display(of: markdown).detail, "# Hi")
        let html = CardEditing.applying(["html": "<div>Hi</div>"], to: CardRegistry.node(for: "html")!)
        XCTAssertEqual(html.fields["html"]?.string, "<div>Hi</div>")
    }

    func testToggleAndButtonEdits() {
        let toggle = CardEditing.applying(["heading": "<strong>More</strong>", "content": "<p>Inside</p>"], to: CardRegistry.node(for: "toggle")!)
        XCTAssertEqual(CardEditing.display(of: toggle).title, "More")
        XCTAssertEqual(CardEditing.display(of: toggle).detail, "Inside")
        XCTAssertNil(toggle.fields["children"])
        let button = CardEditing.applying(["buttonText": "Go", "buttonUrl": "https://example.com", "alignment": "left"], to: CardRegistry.node(for: "button")!)
        XCTAssertEqual(CardEditing.display(of: button).title, "Go")
        XCTAssertEqual(button.fields["alignment"]?.string, "left")
    }

    func testBookmarkAndEmbedFromOembed() {
        let bookmark = CardEditing.node(from: EditorEmbed(
            url: "https://example.com",
            kind: "bookmark",
            title: "Example",
            summary: "A site",
            thumbnail: "https://cdn.example/t.jpg",
            provider: "Example",
            author: "Ada"
        ))
        XCTAssertEqual(bookmark.type, "bookmark")
        guard case .object(let metadata) = bookmark.fields["metadata"] else {
            return XCTFail("metadata missing")
        }
        XCTAssertEqual(metadata["title"], .string("Example"))
        XCTAssertEqual(metadata["publisher"], .string("Example"))
        XCTAssertEqual(CardEditing.display(of: bookmark).title, "Example")

        let embed = CardEditing.node(from: EditorEmbed(
            url: "https://video.example/a",
            kind: "video",
            html: "<iframe src=\"https://video.example/a\"></iframe>",
            title: "Clip",
            provider: "Video"
        ))
        XCTAssertEqual(embed.type, "embed")
        XCTAssertEqual(embed.fields["html"]?.string?.contains("iframe"), true)
        XCTAssertEqual(embed.fields["embedType"]?.string, "video")
        XCTAssertEqual(CardEditing.display(of: embed).title, "Clip")
    }

    func testUploadedImageUsesTheReturnedURL() async throws {
        struct Upload: EditorAssetUploading {
            func upload(data: Data, filename: String, mimeType: String) async throws -> URL {
                URL(string: "https://cdn.example/\(filename)")!
            }
        }
        let node = try await CardEditing.uploadedImage(
            data: Data([1, 2, 3]),
            filename: "hill.jpg",
            mimeType: "image/jpeg",
            alt: "Hill",
            using: Upload()
        )
        XCTAssertEqual(node.fields["src"]?.string, "https://cdn.example/hill.jpg")
        XCTAssertEqual(node.fields["alt"]?.string, "Hill")
        XCTAssertEqual(node.fields["cardWidth"]?.string, "regular")
    }

    func testResolvedBookmarkUsesTheEmbedder() async throws {
        struct Embedder: EditorEmbedding {
            func oembed(url: String, type: String) async throws -> EditorEmbed {
                EditorEmbed(url: url, kind: "bookmark", title: "Example", summary: "A site")
            }
        }
        let node = try await CardEditing.resolved("https://example.com", using: Embedder())
        XCTAssertEqual(node.type, "bookmark")
        XCTAssertEqual(node.fields["url"]?.string, "https://example.com")
    }

    func testGalleryStopsAtNineAndVideoUploadStoresThumbnail() async throws {
        var gallery = CardEditing.galleryNode(sources: [])
        for index in 0..<12 {
            gallery = CardEditing.addingImage("https://cdn.example/\(index).jpg", to: gallery)
        }
        guard case .array(let images) = gallery.fields["images"] else { return XCTFail("images missing") }
        XCTAssertEqual(images.count, 9)
        XCTAssertEqual(CardEditing.display(of: gallery).detail.split(separator: "\n").count, 9)

        struct Upload: EditorAssetUploading {
            func upload(data: Data, filename: String, mimeType: String) async throws -> URL {
                URL(string: "https://cdn.example/\(filename)")!
            }
        }
        let video = try await CardEditing.uploadedVideo(
            data: Data(repeating: 1, count: 4),
            filename: "clip.mp4",
            mimeType: "video/mp4",
            thumbnail: Data([2]),
            duration: 12,
            loop: true,
            caption: "Clip",
            using: Upload()
        )
        XCTAssertEqual(video.fields["src"]?.string, "https://cdn.example/clip.mp4")
        XCTAssertEqual(video.fields["thumbnailSrc"]?.string, "https://cdn.example/thumb.jpg")
        XCTAssertEqual(video.fields["duration"]?.int, 12)
        XCTAssertEqual(video.fields["fileSize"]?.int, 4)
        XCTAssertEqual(video.fields["loop"], .bool(true))
        XCTAssertEqual(CardEditing.display(of: video).detail, "12s · 4")

        let audio = CardEditing.audioNode(src: "https://cdn.example/a.mp3", title: "Talk", duration: 30, bytes: 9)
        XCTAssertEqual(CardEditing.display(of: audio).title, "Talk")
        let file = CardEditing.fileNode(src: "https://cdn.example/a.pdf", fileName: "a.pdf", title: "Notes", bytes: 20)
        XCTAssertEqual(file.fields["fileName"]?.string, "a.pdf")
        XCTAssertEqual(CardEditing.display(of: file).title, "Notes")
        XCTAssertEqual(CardEditing.settingLoop(false, on: video).fields["loop"], .bool(false))
    }

    func testUploadingImageDisplaysProgress() {
        let node = CardEditing.imageNode(src: "")
        XCTAssertEqual(CardEditing.display(of: node, uploading: true).title, "Uploading")
        XCTAssertEqual(CardEditing.display(of: node).title, "Image")
    }
}
