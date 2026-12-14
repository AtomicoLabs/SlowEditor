import XCTest
@testable import SlowEditor

final class CardTests: XCTestCase {
    func testDefaultNodesStayUnlocked() throws {
        for card in CardRegistry.cards {
            let document = LexicalDocument()
            var root = document
            root.root.children = [card.node]
            XCTAssertFalse(root.containsLockedNodes, card.type)
            let encoded = try root.lexicalJSON()
            XCTAssertEqual(try LexicalDocument(lexical: encoded), root, card.type)
            XCTAssertNil(card.node.fields["children"])
        }
    }

    func testEditingAFieldKeepsExtraKeys() {
        var node = CardRegistry.node(for: "image")!
        node.fields["custom"] = .string("keep")
        let edited = CardRegistry.editing(node, key: "alt", value: .string("A hill"))
        XCTAssertEqual(edited.fields["alt"]?.string, "A hill")
        XCTAssertEqual(edited.fields["custom"]?.string, "keep")
        XCTAssertEqual(edited.fields["cardWidth"]?.string, "regular")
    }

    func testInlineFieldKeepsSurroundingHTML() {
        let html = InlineFieldEditor.html(from: "<strong>Hello</strong>", replacing: 5..<5, with: "!")
        XCTAssertEqual(html, "<strong>Hello!</strong>")
    }

    func testLockedCardsOnlyMoveAndDelete() {
        let toolbar = CardToolbar.controls(for: "nft")
        XCTAssertFalse(toolbar.canEdit)
        XCTAssertFalse(toolbar.canWidth)
        XCTAssertFalse(toolbar.canSnippet)
        let image = CardToolbar.controls(for: "image")
        XCTAssertTrue(image.canEdit)
        XCTAssertTrue(image.canWidth)
    }

    func testAnEmptyImageBesideAFilledOneIsRemovedOnce() {
        var document = LexicalDocument()
        document.root.children = [
            .paragraph([.text("Notes")]),
            CardEditing.imageNode(src: ""),
            .paragraph(),
            CardEditing.imageNode(src: "https://cdn.example/photo.jpg"),
        ]
        let cleaned = document.removingAdjacentPlaceholderImages()
        let images = cleaned.root.children.filter { $0.type == "image" }
        XCTAssertEqual(images.count, 1)
        XCTAssertEqual(images[0].fields["src"]?.string, "https://cdn.example/photo.jpg")
        var pending = LexicalDocument()
        pending.root.children = [CardEditing.imageNode(src: "")]
        XCTAssertEqual(pending.removingAdjacentPlaceholderImages().root.children.count, 1)
    }
}
