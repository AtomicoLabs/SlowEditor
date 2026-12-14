import XCTest
@testable import SlowEditor

final class CommandTests: XCTestCase {
    func testTypingSplitAndUndo() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hello", at: EditorPoint(path: [0], offset: 0))
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Hello")
        session.splitBlock(at: EditorPoint(path: [0, 0], offset: 2))
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["He", "llo"])
        session.undo()
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["Hello"])
    }

    func testReturnInAHeadingOpensAParagraph() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Title", at: EditorPoint(path: [0], offset: 0))
        session.setBlockType(.heading("h2"), at: [0])
        session.splitBlock(at: EditorPoint(path: [0, 0], offset: 5))
        XCTAssertEqual(session.document.root.children.map(\.type), ["extended-heading", "paragraph"])
    }

    func testReturnInAListOpensAnItem() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("One", at: EditorPoint(path: [0], offset: 0))
        session.setBlockType(.bulletList, at: [0])
        session.splitBlock(at: EditorPoint(path: [0, 0, 0], offset: 3))
        XCTAssertEqual(session.document.root.children[0].type, "list")
        XCTAssertEqual(session.document.root.children[0].children.map(\.type), ["listitem", "listitem"])
        XCTAssertEqual(session.document.root.children[0].children.map { $0.inlineText() }, ["One", ""])
    }

    func testMarkdownShortcuts() {
        var heading = EditorSession(document: LexicalDocument())
        heading.insertText("# Title", at: EditorPoint(path: [0], offset: 0))
        XCTAssertEqual(heading.document.root.children[0].type, "extended-heading")
        XCTAssertEqual(heading.document.root.children[0].fields["tag"]?.string, "h1")
        XCTAssertEqual(heading.document.root.children[0].inlineText(), "Title")

        var quote = EditorSession(document: LexicalDocument())
        quote.insertText("> Said", at: EditorPoint(path: [0], offset: 0))
        XCTAssertEqual(quote.document.root.children[0].type, "extended-quote")
        XCTAssertEqual(quote.document.root.children[0].inlineText(), "Said")

        var bullet = EditorSession(document: LexicalDocument())
        bullet.insertText("- Item", at: EditorPoint(path: [0], offset: 0))
        XCTAssertEqual(bullet.document.root.children[0].fields["listType"]?.string, "bullet")
        XCTAssertEqual(bullet.document.root.children[0].inlineText(), "Item")

        var numbered = EditorSession(document: LexicalDocument())
        numbered.insertText("1. Item", at: EditorPoint(path: [0], offset: 0))
        XCTAssertEqual(numbered.document.root.children[0].fields["listType"]?.string, "number")

        var fence = EditorSession(document: LexicalDocument())
        fence.insertText("```swift", at: EditorPoint(path: [0], offset: 0))
        XCTAssertEqual(fence.document.root.children[0].type, "codeblock")
        XCTAssertEqual(fence.document.root.children[0].fields["language"]?.string, "swift")
    }

    func testMarkdownLinkLeavesTheFollowingTextOutside() {
        var session = EditorSession(document: LexicalDocument())
        for character in "The [slow](https://example.com) fox" {
            session.insertText(String(character), at: session.selection.lowerBound)
        }
        let children = session.document.root.children[0].children
        XCTAssertEqual(children.map(\.type), ["extended-text", "link", "extended-text"])
        XCTAssertEqual(children[0].plainText, "The ")
        XCTAssertEqual(children[1].fields["url"]?.string, "https://example.com")
        XCTAssertEqual(children[1].inlineText(), "slow")
        XCTAssertEqual(children[2].plainText, " fox")
    }

    func testBoldTogglesOneBit() {
        var document = LexicalDocument()
        document.root.children[0].children = [.text("Hello", format: TextFormat.bold.rawValue | TextFormat.italic.rawValue)]
        var session = EditorSession(document: document)
        session.toggleFormat(.bold, from: EditorPoint(path: [0, 0], offset: 0), to: EditorPoint(path: [0, 0], offset: 5))
        XCTAssertEqual(session.document.root.children[0].children[0].formatBits, TextFormat.italic.rawValue)
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Hello")
    }

    func testTypingBurstIsOneUndoGroup() {
        var session = EditorSession(document: LexicalDocument())
        session.beginTyping()
        session.insertText("a", at: EditorPoint(path: [0], offset: 0))
        session.insertText("b", at: EditorPoint(path: [0, 0], offset: 1))
        session.endTyping()
        session.undo()
        XCTAssertEqual(session.document.root.children[0].inlineText(), "")
    }

    func testDeleteAcrossACardBoundary() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hi", at: EditorPoint(path: [0], offset: 0))
        session.insertCard(.image(src: "https://cdn.example/a.jpg"), at: 1)
        session.insertCard(.paragraph(), at: 2)
        session.insertText("There", at: EditorPoint(path: [2], offset: 0))
        session.deleteBackward(at: EditorPoint(path: [2, 0], offset: 0))
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph", "image", "paragraph"])
        session.deleteBackward(at: EditorPoint(path: [2, 0], offset: 0))
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph", "paragraph"])
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["Hi", "There"])
    }

    func testIndentAndLink() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("One", at: EditorPoint(path: [0], offset: 0))
        session.setBlockType(.bulletList, at: [0])
        session.splitBlock(at: EditorPoint(path: [0, 0, 0], offset: 3))
        session.insertText("Two", at: EditorPoint(path: [0, 1], offset: 0))
        session.indentListItem(at: [0, 1])
        let nested = session.document.root.children[0].children[1].children.last
        XCTAssertEqual(nested?.type, "list")
        XCTAssertEqual(nested?.inlineText(), "Two")
        session.setLink("https://example.com", from: EditorPoint(path: [0, 0, 0], offset: 0), to: EditorPoint(path: [0, 0, 0], offset: 3))
        XCTAssertEqual(session.document.root.children[0].children[0].children[0].type, "link")
        XCTAssertEqual(session.document.root.children[0].children[0].children[0].fields["url"]?.string, "https://example.com")
    }

    func testChangingALinkURL() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("The slow brown fox", at: 0)
        session.setLink("https://example.com", in: 4..<8)
        let first = session.document.root.children[0].children[1]
        XCTAssertEqual(first.type, "link")
        XCTAssertEqual(first.fields["url"]?.string, "https://example.com")
        session.setLink("https://example.com/next", in: 4..<8)
        let link = session.document.root.children[0].children.first { $0.type == "link" }
        XCTAssertEqual(link?.fields["url"]?.string, "https://example.com/next")
        XCTAssertEqual(session.document.root.children[0].inlineText(), "The slow brown fox")
        XCTAssertFalse(session.document.root.children[0].children.contains { $0.type == "link" && $0.children.contains { $0.type == "link" } })
    }

    func testDeleteBackwardRemovesOneGrapheme() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hi", at: EditorPoint(path: [0], offset: 0))
        session.deleteBackward(at: EditorPoint(path: [0, 0], offset: 2))
        XCTAssertEqual(session.document.root.children[0].inlineText(), "H")
    }

    func testBackspaceAtAHeadingStartBecomesAParagraph() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("# Title", at: EditorPoint(path: [0], offset: 0))
        session.deleteBackward(at: 0)
        XCTAssertEqual(session.document.root.children[0].type, "paragraph")
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Title")
    }

    func testBackspaceJoinsThePreviousParagraph() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hi\nThere", at: EditorPoint(path: [0], offset: 0))
        session.deleteBackward(at: 3)
        XCTAssertEqual(session.document.root.children.count, 1)
        XCTAssertEqual(session.document.root.children[0].inlineText(), "HiThere")
    }

    func testBoldAcrossThreeRunsAndTwoParagraphs() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("one two\nthree", at: EditorPoint(path: [0], offset: 0))
        session.toggleFormat(.bold, in: 4..<12)
        XCTAssertEqual(session.document.root.children[0].children.last?.formatBits, TextFormat.bold.rawValue)
        XCTAssertEqual(session.document.root.children[1].children[0].formatBits, TextFormat.bold.rawValue)
        session.toggleFormat(.bold, in: 4..<12)
        XCTAssertEqual(session.document.root.children[0].children.last?.formatBits, 0)
    }

    func testPendingFormatAppliesToTheNextCharacters() {
        var session = EditorSession(document: LexicalDocument())
        session.toggleFormat(.bold, in: 0..<0)
        session.insertText("Hi", at: 0)
        XCTAssertEqual(session.document.root.children[0].children[0].formatBits, TextFormat.bold.rawValue)
    }

    func testDeleteThroughACardJoinsTheParagraphs() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hello", at: EditorPoint(path: [0], offset: 0))
        session.splitBlock(at: EditorPoint(path: [0, 0], offset: 5))
        session.insertCard(.image(src: "https://cdn.example/a.jpg"), at: 1)
        session.insertText("There", at: EditorPoint(path: [2], offset: 0))
        session.replaceText(in: 3..<8, with: "")
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph"])
        XCTAssertEqual(session.document.root.children[0].inlineText(), "HelThere")
    }

    func testUndoAfterAJoinRestoresBothBlocksAndTheCaret() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hi\nThere", at: EditorPoint(path: [0], offset: 0))
        let before = session.selection
        session.deleteBackward(at: 3)
        session.undo()
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["Hi", "There"])
        XCTAssertEqual(session.selection, before)
    }

    func testMoveBlockSwapsRootChildren() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("One\nTwo", at: EditorPoint(path: [0], offset: 0))
        session.moveBlock(at: 0, by: 1)
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["Two", "One"])
    }

    func testInsertCardReplacesAnEmptyParagraph() {
        var session = EditorSession(document: LexicalDocument())
        session.insertCard(LexicalNode(type: "horizontalrule", fields: [:], children: []), atOffset: 0)
        XCTAssertEqual(session.document.root.children.map(\.type), ["horizontalrule"])
    }

    func testSplitOnAnEmptyListItemExitsTheList() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("- ", at: EditorPoint(path: [0], offset: 0))
        session.splitBlock(at: EditorPoint(path: [0, 0, 0], offset: 0))
        XCTAssertEqual(session.document.root.children[0].type, "paragraph")
    }

    func testIndentRenumbersOrderedItems() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("1. One", at: EditorPoint(path: [0], offset: 0))
        session.splitBlock(at: EditorPoint(path: [0, 0, 0], offset: 3))
        session.insertText("Two", at: EditorPoint(path: [0, 1], offset: 0))
        let offset = EditorProjection.project(session.document).offset(of: EditorPoint(path: [0, 1, 0], offset: 0))
        session.indent(at: offset)
        let nested = session.document.root.children[0].children[1].children.last
        XCTAssertEqual(nested?.type, "list")
        XCTAssertEqual(nested?.children.first?.fields["value"]?.int, 1)
    }
}
