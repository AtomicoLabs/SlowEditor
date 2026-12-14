import XCTest
@testable import SlowEditor

final class InputRuleTests: XCTestCase {
    private func type(_ text: String) -> EditorSession {
        var session = EditorSession(document: LexicalDocument())
        session.insertText(text, at: EditorPoint(path: [0], offset: 0))
        return session
    }

    func testHeadingLevelsOneThroughSix() {
        for count in 1...6 {
            let session = type(String(repeating: "#", count: count) + " Title")
            XCTAssertEqual(session.document.root.children[0].fields["tag"]?.string, "h\(count)")
            XCTAssertEqual(session.document.root.children[0].inlineText(), "Title")
        }
    }

    func testQuoteBulletPlusAndNumberedLists() {
        XCTAssertEqual(type("> Said").document.root.children[0].type, "extended-quote")
        XCTAssertEqual(type("* Item").document.root.children[0].fields["listType"]?.string, "bullet")
        XCTAssertEqual(type("+ Item").document.root.children[0].fields["listType"]?.string, "bullet")
        XCTAssertEqual(type("1. Item").document.root.children[0].fields["listType"]?.string, "number")
    }

    func testDividerMarkers() {
        for marker in ["---", "***", "___"] {
            XCTAssertEqual(type(marker).document.root.children[0].type, "horizontalrule", marker)
        }
    }

    func testCodeFenceWithAndWithoutLanguage() {
        XCTAssertEqual(type("```").document.root.children[0].fields["language"]?.string, "")
        XCTAssertEqual(type("```swift").document.root.children[0].fields["language"]?.string, "swift")
    }

    func testCodeFenceLanguageThenTheCode() {
        var session = EditorSession(document: LexicalDocument())
        for character in "```js" {
            session.insertText(String(character), at: session.selection.lowerBound)
        }
        session.insertText("\n", at: session.selection.lowerBound)
        session.insertText("slow", at: session.selection.lowerBound)
        let card = session.document.root.children[0]
        XCTAssertEqual(card.type, "codeblock")
        XCTAssertEqual(card.fields["language"]?.string, "js")
        XCTAssertEqual(card.fields["code"]?.string, "slow")
    }

    func testInlineMarkers() {
        let cases: [(String, TextFormat, String)] = [
            ("**bold**", .bold, "bold"),
            ("__bold__", .bold, "bold"),
            ("*italic*", .italic, "italic"),
            ("_italic_", .italic, "italic"),
            ("~~gone~~", .strikethrough, "gone"),
            ("`code`", .code, "code"),
            ("==mark==", .highlight, "mark"),
            ("~sub~", .`subscript`, "sub"),
            ("^sup^", .superscript, "sup"),
        ]
        for (input, format, expected) in cases {
            let session = type(input)
            let node = session.document.root.children[0].children[0]
            XCTAssertEqual(node.plainText, expected, input)
            XCTAssertEqual(node.formatBits, format.rawValue, input)
        }
    }

    func testMarkdownLink() {
        let session = type("See [this](https://example.com)")
        let link = session.document.root.children[0].children[1]
        XCTAssertEqual(link.type, "link")
        XCTAssertEqual(link.fields["url"]?.string, "https://example.com")
        XCTAssertEqual(link.inlineText(), "this")
    }

    func testEmAndEnDash() {
        let em = type("a---b")
        XCTAssertEqual(em.document.root.children[0].inlineText(), "a—b")
        let en = type("a-- b")
        XCTAssertEqual(en.document.root.children[0].inlineText(), "a– b")
    }

    func testBackspaceTurnsQuoteAsideAndListItemIntoAParagraph() {
        var quote = type("> Said")
        quote.deleteBackward(at: 0)
        XCTAssertEqual(quote.document.root.children[0].type, "paragraph")

        var document = LexicalDocument()
        document.root.children = [.element("aside", children: [.text("Note")])]
        var aside = EditorSession(document: document)
        aside.deleteBackward(at: 0)
        XCTAssertEqual(aside.document.root.children[0].type, "paragraph")

        var list = type("- Item")
        list.deleteBackward(at: 0)
        XCTAssertEqual(list.document.root.children[0].type, "paragraph")
    }

    func testBackspaceOnANestedItemOutdentsFirst() {
        var session = type("- One")
        session.splitBlock(at: EditorPoint(path: [0, 0, 0], offset: 3))
        session.insertText("Two", at: EditorPoint(path: [0, 1], offset: 0))
        session.indent(at: EditorProjection.project(session.document).offset(of: EditorPoint(path: [0, 1, 0], offset: 0)))
        let before = session.document.root.children[0].children[1].children.last?.type
        XCTAssertEqual(before, "list")
        let start = EditorProjection.project(session.document).runs.first { run in
            if case .text(let value, _, _, _) = run.kind { return value == "Two" }
            return false
        }?.range.lowerBound ?? 0
        session.deleteBackward(at: start)
        XCTAssertEqual(session.document.root.children[0].children.count, 2)
    }
}
