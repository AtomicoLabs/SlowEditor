import XCTest
@testable import SlowEditor

final class CountTests: XCTestCase {
    func testWordCountIncludesTextAndCardFields() {
        var document = LexicalDocument()
        document.root.children = [
            .paragraph([.text("hello world")]),
            LexicalNode(type: "image", fields: ["caption": .string("<b>one picture</b>")], children: []),
            LexicalNode(type: "tk", fields: ["text": .string("TK")], children: []),
        ]
        XCTAssertEqual(document.wordCount, 5)
        XCTAssertEqual(document.tkCount, 1)
    }
}
