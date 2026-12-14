import XCTest
@testable import SlowEditor

final class PasteTests: XCTestCase {
    func testInsertPlainTextTurnsLinesIntoParagraphs() {
        var session = EditorSession(document: LexicalDocument())
        session.insertPlainText("One\nTwo", in: 0..<0)
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["One", "Two"])
    }

    func testInsertFragmentReplacesAnEmptyBlock() {
        var session = EditorSession(document: LexicalDocument())
        let fragment = EditorFragment(nodes: [
            .paragraph([.text("Pasted")]),
            .paragraph([.text("More")]),
        ])
        session.insertFragment(fragment, in: 0..<0)
        XCTAssertEqual(session.document.root.children.map { $0.inlineText() }, ["Pasted", "More"])
    }

    func testSetLinkAndRemoval() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hello", at: 0)
        session.setLink("https://example.com", in: 0..<5)
        XCTAssertEqual(session.link(at: 1), "https://example.com")
        session.setLink(nil, in: 0..<5)
        XCTAssertNil(session.link(at: 1))
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Hello")
    }

    func testInsertLineBreak() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hello", at: 0)
        session.insertLineBreak(at: 2)
        XCTAssertEqual(session.document.root.children.count, 1)
        XCTAssertTrue(session.document.root.children[0].children.contains { $0.type == "linebreak" })
        XCTAssertEqual(EditorProjection.project(session.document).text.contains("\u{2028}"), true)
    }

    func testDeleteCard() {
        var session = EditorSession(document: LexicalDocument())
        session.insertCard(LexicalNode(type: "horizontalrule", fields: [:], children: []), atOffset: 0)
        session.deleteCard(at: 0)
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph"])
    }

    func testInsertCardAfterTheCurrentBlock() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hello", at: 0)
        session.insertCard(LexicalNode(type: "horizontalrule", fields: [:], children: []), atOffset: 2)
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph", "horizontalrule"])
    }

    func testOutdentByOffset() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("- One", at: EditorPoint(path: [0], offset: 0))
        session.splitBlock(at: EditorPoint(path: [0, 0, 0], offset: 3))
        session.insertText("Two", at: EditorPoint(path: [0, 1], offset: 0))
        let offset = EditorProjection.project(session.document).offset(of: EditorPoint(path: [0, 1, 0], offset: 0))
        session.indent(at: offset)
        session.outdent(at: offset)
        XCTAssertEqual(session.document.root.children[0].children.map { $0.inlineText() }, ["One", "Two"])
    }

    func testRedoRestoresTheSelection() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("Hi", at: 0)
        let selection = session.selection
        session.undo()
        session.redo()
        XCTAssertEqual(session.selection, selection)
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Hi")
    }
}
