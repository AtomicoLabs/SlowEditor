import XCTest
@testable import SlowEditor

final class CodecTests: XCTestCase {
    func testKnownNodesRoundTrip() throws {
        for fixture in fixtures {
            let document = try LexicalDocument(lexical: fixture)
            let encoded = try document.lexicalJSON()
            let again = try LexicalDocument(lexical: encoded)
            XCTAssertEqual(document, again)
            XCTAssertEqual(try JSONValue.parse(fixture), try JSONValue.parse(encoded))
            let second = try again.lexicalJSON()
            XCTAssertEqual(try JSONValue.parse(encoded), try JSONValue.parse(second))
        }
    }

    func testUnknownNodeStaysLockedAndRoundTrips() throws {
        let fixture = root([
            node("nft", ["version": 1, "token": "abc", "children": [["type": "mystery", "value": true]]])
        ])
        let document = try LexicalDocument(lexical: fixture)
        XCTAssertTrue(document.containsLockedNodes)
        let encoded = try document.lexicalJSON()
        XCTAssertEqual(try JSONValue.parse(fixture), try JSONValue.parse(encoded))
    }

    func testExtraKeysSurviveOnKnownNodes() throws {
        let fixture = root([
            node("paragraph", [
                "version": 1,
                "direction": NSNull(),
                "format": "",
                "indent": 0,
                "visibility": "members",
                "cardWidth": "wide",
                "children": [text("Keep")],
            ])
        ])
        let document = try LexicalDocument(lexical: fixture)
        XCTAssertFalse(document.containsLockedNodes)
        XCTAssertEqual(try JSONValue.parse(fixture), try JSONValue.parse(try document.lexicalJSON()))
    }

    func testHTMLImportKeepsUnknownMarkupAsOneCard() {
        let document = LexicalDocument(html: "<p>Hello <strong>bold</strong></p><h2>Title</h2><custom-widget></custom-widget>")
        XCTAssertEqual(document.root.children.map(\.type), ["paragraph", "extended-heading", "html"])
        XCTAssertEqual(document.root.children[0].children.map(\.plainText), ["Hello ", "bold"])
        XCTAssertEqual(document.root.children[0].children[1].formatBits, TextFormat.bold.rawValue)
        XCTAssertEqual(document.root.children[1].fields["tag"]?.string, "h2")
        XCTAssertEqual(document.root.children[1].inlineText(), "Title")
        XCTAssertEqual(document.root.children[2].fields["html"]?.string, "<custom-widget></custom-widget>")
    }

    func testToggleRoundTripsWithoutChildren() throws {
        let fixture = root([node("toggle", ["version": 1, "heading": "More", "content": "<p>Inside</p>"])])
        let document = try LexicalDocument(lexical: fixture)
        XCTAssertFalse(document.containsLockedNodes)
        XCTAssertTrue(document.root.children[0].children.isEmpty)
        let encoded = try JSONValue.parse(document.lexicalJSON())
        guard case .object(let root) = encoded,
              case .object(let rootNode) = root["root"],
              case .array(let children) = rootNode["children"],
              case .object(let toggle) = children[0] else {
            return XCTFail("toggle missing")
        }
        XCTAssertNil(toggle["children"])
        XCTAssertEqual(toggle["content"]?.string, "<p>Inside</p>")
        XCTAssertEqual(try JSONValue.parse(fixture), encoded)
    }

    func testBookmarkKeepsNestedMetadataAndSignupKeepsLabels() throws {
        let bookmark = root([node("bookmark", [
            "version": 1,
            "url": "https://example.com",
            "caption": "",
            "metadata": ["title": "Example", "description": "A site", "thumbnail": "https://cdn.example/t.jpg"],
        ])])
        let parsedBookmark = try LexicalDocument(lexical: bookmark)
        XCTAssertEqual(try JSONValue.parse(bookmark), try JSONValue.parse(parsedBookmark.lexicalJSON()))

        let signup = root([node("signup", ["version": 1, "header": "Join", "labels": ["vip", "news"]])])
        let parsedSignup = try LexicalDocument(lexical: signup)
        XCTAssertFalse(parsedSignup.containsLockedNodes)
        XCTAssertEqual(try JSONValue.parse(signup), try JSONValue.parse(parsedSignup.lexicalJSON()))
    }

    func testAddedKoenigNodesAreKnown() throws {
        let types = ["aside", "paywall", "email", "email-cta", "call-to-action", "transistor", "zwnj", "tk", "toggle"]
        for type in types {
            XCTAssertTrue(LexicalNode.known.contains(type), type)
        }
        XCTAssertFalse(LexicalNode.containers.contains("toggle"))
        XCTAssertTrue(LexicalNode.containers.contains("aside"))
        XCTAssertEqual(TextFormat.`subscript`.rawValue, 32)
        XCTAssertEqual(TextFormat.superscript.rawValue, 64)
        XCTAssertEqual(TextFormat.highlight.rawValue, 128)
    }

    func testEmptyDocumentIsOneParagraph() throws {
        let document = LexicalDocument()
        XCTAssertEqual(document.root.children.map(\.type), ["paragraph"])
        let parsed = try LexicalDocument(lexical: document.lexicalJSON())
        XCTAssertEqual(parsed, document)
    }

    private var fixtures: [String] {
        [
            root([node("paragraph", ["version": 1, "children": [text("Hello", format: 1)]])]),
            root([node("heading", ["version": 1, "tag": "h1", "children": [text("Top")]])]),
            root([node("heading", ["version": 1, "tag": "h3", "children": [text("Section")]])]),
            root([node("heading", ["version": 1, "tag": "h6", "children": [text("Small")]])]),
            root([node("aside", ["version": 1, "children": [text("Note")]])]),
            root([node("quote", ["version": 1, "children": [text("Said")]])]),
            root([node("list", [
                "version": 1, "listType": "bullet", "tag": "ul", "start": 1,
                "children": [node("listitem", ["version": 1, "value": 1, "children": [text("One")]])],
            ])]),
            root([node("list", [
                "version": 1, "listType": "number", "tag": "ol", "start": 1,
                "children": [node("listitem", ["version": 1, "value": 1, "children": [text("One")]])],
            ])]),
            root([node("link", [
                "version": 1, "url": "https://example.com", "rel": "noreferrer", "target": "_blank", "title": NSNull(),
                "children": [text("Go")],
            ])]),
            root([node("codeblock", ["version": 1, "code": "print(1)", "language": "python", "caption": ""])]),
            root([node("horizontalrule", ["version": 1])]),
            root([node("image", ["version": 1, "src": "https://cdn.example/a.jpg", "caption": "A", "cardWidth": "full"])]),
            root([node("gallery", ["version": 1, "caption": "", "images": [["src": "https://cdn.example/a.jpg"]]])]),
            root([node("audio", ["version": 1, "src": "https://cdn.example/a.mp3", "title": "Talk"])]),
            root([node("video", ["version": 1, "src": "https://cdn.example/a.mp4", "caption": "", "loop": false])]),
            root([node("file", ["version": 1, "src": "https://cdn.example/a.pdf", "fileName": "a.pdf", "fileTitle": "File"])]),
            root([node("bookmark", ["version": 1, "url": "https://example.com", "caption": "", "metadata": ["title": "Example"]])]),
            root([node("html", ["version": 1, "html": "<div>Hi</div>"])]),
            root([node("markdown", ["version": 1, "markdown": "# Hi"])]),
            root([node("callout", ["version": 1, "calloutEmoji": "!", "calloutText": "Note", "backgroundColor": "blue"])]),
            root([node("toggle", ["version": 1, "heading": "More", "content": "<p>Inside</p>"])]),
            root([node("button", ["version": 1, "buttonText": "Go", "buttonUrl": "https://example.com", "alignment": "center"])]),
            root([node("header", ["version": 1, "header": "Hello", "subheader": "There", "size": "small"])]),
            root([node("product", ["version": 1, "productTitle": "Book", "productUrl": "https://example.com", "productButtonText": "Buy"])]),
            root([node("signup", ["version": 1, "header": "Join", "buttonText": "Subscribe", "alignment": "left", "labels": ["vip", "news"]])]),
            root([node("embed", ["version": 1, "url": "https://www.youtube.com/watch?v=abc", "embedType": "video", "caption": "", "html": "", "metadata": ["title": "Clip"]])]),
            root([node("paywall", ["version": 1])]),
            root([node("email", ["version": 1, "html": "<p>Members</p>"])]),
            root([node("email-cta", ["version": 1, "html": "<p>Join</p>", "segment": "status:free", "showButton": false, "showDividers": true, "alignment": "left", "buttonText": "", "buttonUrl": ""])]),
            root([node("call-to-action", ["version": 1, "layout": "minimal", "textValue": "Read", "showButton": true, "buttonText": "Learn more", "buttonUrl": "https://example.com"])]),
            root([node("transistor", ["version": 1, "accentColor": "", "backgroundColor": ""])]),
            root([node("zwnj", ["version": 1])]),
            root([node("tk", ["type": "tk", "text": "TK", "format": 0, "detail": 0, "mode": "normal", "style": "", "version": 1])]),
        ]
    }

    private func root(_ children: [Any]) -> String {
        json(["root": node("root", ["version": 1, "direction": NSNull(), "format": "", "indent": 0, "children": children])])
    }

    private func text(_ value: String, format: Int = 0) -> [String: Any] {
        ["type": "extended-text", "text": value, "format": format, "detail": 0, "mode": "normal", "style": "", "version": 1]
    }

    private func node(_ type: String, _ fields: [String: Any]) -> [String: Any] {
        var object = fields
        object["type"] = type
        return object
    }

    private func json(_ object: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object)
        return String(decoding: data, as: UTF8.self)
    }
}
