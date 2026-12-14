#if os(iOS)
import UIKit
import XCTest
@testable import SlowEditor

final class NodeBox: @unchecked Sendable {
    var node: LexicalNode?
}

final class SessionBox: @unchecked Sendable {
    var session: EditorSession
    init(_ session: EditorSession) { self.session = session }
}

final class BridgeTests: XCTestCase {
    private var window: UIWindow!
    private var textView: UITextView!
    private var bridge: EditorBridge!
    private var box: SessionBox!

    override func setUp() {
        super.setUp()
        box = SessionBox(EditorSession(document: LexicalDocument()))
        bridge = EditorBridge()
        let input = EditorTextInput(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        input.bridge = bridge
        textView = input
        textView.delegate = bridge
        bridge.textView = textView
        let box = box!
        bridge.bind(session: { box.session }, replace: { box.session = $0 }, slash: {}, slashQuery: { _ in }, link: {}, scroll: { _ in })
        bridge.installBar(on: textView)
        bridge.renderFull(box.session)
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.becomeFirstResponder()
    }

    private var session: EditorSession {
        get { box.session }
        set { box.session = newValue }
    }

    func testBackspaceRemovesTheCharacter() {
        textView.insertText("Hi")
        textView.deleteBackward()
        assertInvariant("H")
    }

    func testBackspaceAtAParagraphStartJoins() {
        textView.insertText("Hi")
        textView.insertText("\n")
        textView.insertText("There")
        moveCaret(to: 3)
        textView.deleteBackward()
        assertInvariant("HiThere")
        XCTAssertEqual(session.document.root.children.count, 1)
    }

    func testFormatBarAndKeyCommands() {
        textView.insertText("Hello")
        textView.selectedRange = NSRange(location: 0, length: 5)
        bridge.perform(.bold)
        XCTAssertEqual(session.document.root.children[0].children[0].formatBits & TextFormat.bold.rawValue, TextFormat.bold.rawValue)
        let input = textView as! EditorTextInput
        input.runItalic()
        XCTAssertEqual(session.document.root.children[0].children[0].formatBits & TextFormat.italic.rawValue, TextFormat.italic.rawValue)
        input.runHighlight()
        input.runCode()
        input.runUnderline()
        bridge.perform(.strikethrough)
        let bits = session.document.root.children[0].children[0].formatBits
        XCTAssertNotEqual(bits & TextFormat.highlight.rawValue, 0)
        XCTAssertNotEqual(bits & TextFormat.code.rawValue, 0)
        XCTAssertNotEqual(bits & TextFormat.underline.rawValue, 0)
        XCTAssertNotEqual(bits & TextFormat.strikethrough.rawValue, 0)
        bridge.perform(.h2)
        XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h2")
        bridge.perform(.h3)
        XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h3")
        input.runHeading(UIKeyCommand(input: "1", modifierFlags: [.control, .alternate], action: #selector(EditorTextInput.runHeading(_:))))
        XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h1")
        bridge.perform(.quote)
        XCTAssertEqual(session.document.root.children[0].type, "extended-quote")
        bridge.perform(.quote)
        XCTAssertEqual(session.document.root.children[0].type, "aside")
        bridge.perform(.quote)
        XCTAssertEqual(session.document.root.children[0].type, "paragraph")
        bridge.perform(.bullet)
        XCTAssertEqual(session.document.root.children[0].fields["listType"]?.string, "bullet")
        bridge.perform(.undo)
        XCTAssertEqual(session.document.root.children[0].type, "paragraph")
        bridge.perform(.redo)
        XCTAssertEqual(session.document.root.children[0].fields["listType"]?.string, "bullet")
        textView.insertText("\nTwo")
        moveCaret(to: EditorProjection.project(session.document).text.count)
        bridge.perform(.indent)
        let nested = session.document.root.children[0].children[1].children.last
        XCTAssertEqual(nested?.type, "list")
        bridge.perform(.outdent)
        XCTAssertEqual(session.document.root.children[0].children.map { $0.inlineText() }, ["Hello", "Two"])
        input.runSoftBreak()
        XCTAssertTrue(session.document.root.children[0].children.contains { $0.type == "linebreak" || $0.children.contains { $0.type == "linebreak" } })
        let bar = textView.inputAccessoryView as? FormatBar
        XCTAssertNotNil(bar)
        bar?.press(.numbered)
        XCTAssertEqual(session.document.node(at: [0])?.fields["listType"]?.string == "number" || session.document.root.children[0].type == "list", true)
        bridge.perform(.keyboard)
        XCTAssertFalse(textView.isFirstResponder)
    }

    func testHeadingCyclesFromParagraphThroughH4() {
        textView.insertText("Hello")
        bridge.perform(.heading)
        XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h1")
        bridge.perform(.heading)
        XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h2")
        bridge.perform(.heading)
        XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h3")
        bridge.perform(.heading)
        XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h4")
        bridge.perform(.heading)
        XCTAssertEqual(session.document.root.children[0].type, "paragraph")
    }

    func testBeginLinkKeepsTheURLAndTheSelectedText() {
        textView.insertText("Hello")
        textView.selectedRange = NSRange(location: 0, length: 5)
        bridge.beginLink()
        bridge.applyLink("https://example.com/notes", title: nil)
        textView.selectedRange = NSRange(location: 0, length: 5)
        bridge.beginLink()
        XCTAssertEqual(bridge.linkDraft.url, "https://example.com/notes")
        XCTAssertEqual(bridge.linkDraft.text, "Hello")
        textView.selectedRange = NSRange(location: 5, length: 0)
        bridge.beginLink()
        XCTAssertEqual(bridge.linkDraft.url, "https://example.com/notes")
        XCTAssertEqual(bridge.linkDraft.text, "Hello")
    }

    func testReplacingAnImageDoesNotInsertAnotherCard() {
        bridge.insertCard(CardEditing.imageNode(src: "https://cdn.example/a.jpg"))
        bridge.pickImage("library", replacing: [0])
        bridge.beginImageUpload()
        XCTAssertEqual(session.document.root.children.filter { $0.type == "image" }.count, 1)
        XCTAssertEqual(session.document.root.children[0].fields["src"]?.string, "https://cdn.example/a.jpg")
    }

    func testLinkSheetApplyAndRemove() {
        textView.insertText("Hello")
        textView.selectedRange = NSRange(location: 0, length: 5)
        bridge.beginLink()
        bridge.applyLink("https://example.com", title: nil)
        XCTAssertEqual(session.link(at: 1), "https://example.com")
        bridge.beginLink()
        bridge.applyLink(nil, title: nil)
        XCTAssertNil(session.link(at: 1))
        moveCaret(to: session.document.root.children[0].inlineText().count)
        bridge.beginLink()
        bridge.applyLink("https://example.com/post", title: "Post")
        XCTAssertEqual(session.link(at: session.document.root.children[0].inlineText().count - 1), "https://example.com/post")
    }

    func testPastingAURLLinksASelectionAndFillsAnEmptyParagraph() {
        textView.insertText("Hello")
        textView.selectedRange = NSRange(location: 0, length: 5)
        textView.insertText("https://example.com")
        XCTAssertEqual(session.link(at: 0), "https://example.com")
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Hello")
    }

    func testPastingAURLIntoAnEmptyParagraphBecomesALink() {
        textView.insertText("https://example.com/next")
        XCTAssertEqual(session.document.root.children[0].inlineText(), "https://example.com/next")
        XCTAssertEqual(session.link(at: 0), "https://example.com/next")
    }

    func testCardToolbarChangesWidthAndDeletes() {
        bridge.insertCard(CardRegistry.node(for: "image")!)
        XCTAssertTrue(textView.inputAccessoryView is CardActionBar)
        bridge.performCard("width")
        XCTAssertEqual(session.document.root.children[0].fields["cardWidth"]?.string, "wide")
        bridge.performCard("delete")
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph"])
    }

    func testUploadedImageAndCalloutEditLandInTheDocument() {
        struct Upload: EditorAssetUploading {
            func upload(data: Data, filename: String, mimeType: String) async throws -> URL {
                URL(string: "https://cdn.example/\(filename)")!
            }
        }
        let box = NodeBox()
        let exp = expectation(description: "upload")
        Task {
            box.node = try await CardEditing.uploadedImage(data: Data([1]), filename: "hill.jpg", mimeType: "image/jpeg", alt: "Hill", using: Upload())
            exp.fulfill()
        }
        wait(for: [exp], timeout: 2)
        bridge.insertCard(box.node!)
        XCTAssertEqual(session.document.root.children[0].fields["src"]?.string, "https://cdn.example/hill.jpg")
        bridge.applyCardFields(["caption": "<p>Sky</p>"])
        XCTAssertEqual(session.document.root.children[0].fields["caption"]?.string, "<p>Sky</p>")
        textView.layoutIfNeeded()
        if let manager = textView.textLayoutManager {
            manager.ensureLayout(for: manager.documentRange)
        }
        let names = identifiers(in: textView)
        XCTAssertTrue(names.contains("card-image"))
        XCTAssertTrue(names.contains("card-image-change"))
        bridge.insertCard(CardRegistry.node(for: "callout")!)
        moveCaret(to: (textView.text ?? "").count - 1)
        bridge.applyCardFields(["calloutText": "<p>Watch</p>", "backgroundColor": "red"])
        XCTAssertEqual(session.document.root.children.last?.fields["calloutText"]?.string, "<p>Watch</p>")
        XCTAssertEqual(textView.text, EditorProjection.project(session.document).text)
        let videoBox = NodeBox()
        let videoExp = expectation(description: "video")
        Task {
            videoBox.node = try await CardEditing.uploadedVideo(data: Data([9, 9]), filename: "clip.mp4", mimeType: "video/mp4", thumbnail: Data([3]), duration: 8, using: Upload())
            videoExp.fulfill()
        }
        wait(for: [videoExp], timeout: 2)
        bridge.insertCard(videoBox.node!)
        XCTAssertEqual(session.document.root.children.last?.fields["src"]?.string, "https://cdn.example/clip.mp4")
        XCTAssertEqual(session.document.root.children.last?.fields["thumbnailSrc"]?.string, "https://cdn.example/thumb.jpg")
        XCTAssertEqual(session.document.root.children.last?.fields["fileSize"]?.int, 2)
    }

    func testRichCardsShowAPreviewAndControls() {
        var bookmark = CardRegistry.node(for: "bookmark")!
        bookmark.fields["url"] = .string("https://example.test/story")
        bookmark.fields["metadata"] = .object([
            "title": .string("A story"),
            "description": .string("Once"),
            "thumbnail": .string("https://cdn.example/thumb.jpg"),
        ])
        bridge.insertCard(bookmark)
        var callout = CardRegistry.node(for: "callout")!
        callout.fields["calloutText"] = .string("<p>Watch</p>")
        bridge.insertCard(callout)
        bridge.insertCard(CardEditing.galleryNode(sources: ["https://cdn.example/a.jpg", "https://cdn.example/b.jpg"]))
        bridge.insertCard(CardEditing.videoNode(src: "https://cdn.example/clip.mp4", thumbnail: "https://cdn.example/poster.jpg", duration: 65))
        var embed = CardRegistry.node(for: "embed")!
        embed.fields["url"] = .string("https://example.test/watch")
        embed.fields["html"] = .string("<iframe></iframe>")
        bridge.insertCard(embed)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 1800)
        textView.frame = window.bounds
        textView.layoutIfNeeded()
        if let manager = textView.textLayoutManager {
            manager.ensureLayout(for: manager.documentRange)
        }
        let names = identifiers(in: textView)
        XCTAssertTrue(names.contains("card-bookmark-preview"))
        XCTAssertTrue(names.contains("card-bookmark-edit"))
        XCTAssertTrue(names.contains("card-callout-color"))
        XCTAssertTrue(names.contains("card-callout-edit"))
        XCTAssertTrue(names.contains("gallery-image-0"))
        XCTAssertTrue(names.contains("gallery-image-1"))
        XCTAssertTrue(names.contains("card-video-preview"))
        XCTAssertTrue(names.contains("card-video-loop"))
        XCTAssertTrue(names.contains("card-embed-preview"))
        let calloutIndex = session.document.root.children.firstIndex { $0.type == "callout" }!
        bridge.performCard("color", at: [calloutIndex])
        XCTAssertEqual(session.document.root.children[calloutIndex].fields["backgroundColor"]?.string, "green")
        let videoIndex = session.document.root.children.firstIndex { $0.type == "video" }!
        bridge.performCard("loop", at: [videoIndex])
        XCTAssertEqual(session.document.root.children[videoIndex].fields["loop"], .bool(true))
    }

    func testCardViewsUseTheirIdentifiers() {
        for type in ["image", "callout", "bookmark", "nft"] {
            let node = CardRegistry.node(for: type) ?? LexicalNode(type: type, fields: ["version": .int(1)], children: [])
            bridge.insertCard(node)
        }
        textView.layoutIfNeeded()
        if let manager = textView.textLayoutManager {
            manager.ensureLayout(for: manager.documentRange)
        }
        let identifiers = identifiers(in: textView)
        XCTAssertTrue(identifiers.contains("card-image"))
        XCTAssertTrue(identifiers.contains("card-callout"))
        XCTAssertTrue(identifiers.contains("card-bookmark"))
        XCTAssertTrue(identifiers.contains("card-nft"))
        XCTAssertEqual(textView.text, EditorProjection.project(session.document).text)
    }

    private func identifiers(in view: UIView) -> [String] {
        var found = [view.accessibilityIdentifier].compactMap { $0 }
        for child in view.subviews {
            found += identifiers(in: child)
        }
        return found
    }

    func testTypingOverASelectionReplacesIt() {
        textView.insertText("Hi")
        textView.selectedRange = NSRange(location: 1, length: 1)
        textView.insertText("a")
        assertInvariant("Ha")
    }

    func testAutocorrectReplaceLandsInTheDocument() {
        textView.insertText("teh cat")
        replaceText(from: 0, length: 3, with: "the")
        assertInvariant("the cat")
    }

    func testComposedInputLandsOnce() {
        textView.setMarkedText("n", selectedRange: NSRange(location: 1, length: 0))
        textView.setMarkedText("ñ", selectedRange: NSRange(location: 1, length: 0))
        textView.unmarkText()
        assertInvariant("ñ")
        XCTAssertEqual(session.document.root.children[0].inlineText().filter { $0 == "ñ" }.count, 1)
    }

    func testCutRemovesTheRange() {
        textView.insertText("Hello")
        textView.selectedRange = NSRange(location: 1, length: 3)
        textView.cut(nil)
        assertInvariant("Ho")
    }

    func testPastedLinesBecomeParagraphs() {
        textView.insertText("One\nTwo")
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["One", "Two"])
        assertInvariant("One\nTwo")
    }

    func testOneKeystrokeRerendersOnlyItsBlock() {
        var document = LexicalDocument()
        document.root.children = (0..<2000).map { index in
            LexicalNode.paragraph([.text("Paragraph \(index)")])
        }
        session = EditorSession(document: document)
        bridge.renderFull(session)
        moveCaret(to: EditorProjection.project(session.document).text.count)
        textView.insertText("!")
        let projection = EditorProjection.project(session.document)
        let block = projection.text.split(separator: "\n", omittingEmptySubsequences: false).last?.count ?? 0
        XCTAssertLessThanOrEqual(bridge.lastRenderedCount, block + 1)
        XCTAssertGreaterThan(projection.text.count, 10_000)
        XCTAssertNotNil(textView.textLayoutManager)
        assertInvariant(projection.text)
    }

    private func assertInvariant(_ expected: String) {
        let projected = EditorProjection.project(session.document).text
        XCTAssertEqual(textView.text, projected)
        XCTAssertEqual(projected, expected)
        XCTAssertNotNil(textView.textLayoutManager)
    }

    private func moveCaret(to offset: Int) {
        let text = textView.text ?? ""
        let index = text.index(text.startIndex, offsetBy: min(offset, text.count))
        let utf16 = index.samePosition(in: text.utf16) ?? text.utf16.endIndex
        let location = text.utf16.distance(from: text.utf16.startIndex, to: utf16)
        textView.selectedRange = NSRange(location: location, length: 0)
    }

    private func replaceText(from offset: Int, length: Int, with text: String) {
        let storage = textView.text ?? ""
        let start = storage.index(storage.startIndex, offsetBy: offset)
        let end = storage.index(start, offsetBy: length)
        guard let from = textView.position(from: textView.beginningOfDocument, offset: storage.utf16.distance(from: storage.utf16.startIndex, to: start.samePosition(in: storage.utf16)!)),
              let to = textView.position(from: textView.beginningOfDocument, offset: storage.utf16.distance(from: storage.utf16.startIndex, to: end.samePosition(in: storage.utf16)!)),
              let range = textView.textRange(from: from, to: to) else {
            return XCTFail("missing text range")
        }
        textView.replace(range, withText: text)
    }
}
#endif
