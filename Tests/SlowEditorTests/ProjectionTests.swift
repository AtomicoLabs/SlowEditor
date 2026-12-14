import XCTest
@testable import SlowEditor

final class ProjectionTests: XCTestCase {
    func testTextAndCardRangesStayStable() {
        var document = LexicalDocument()
        document.root.children = [
            .paragraph([.text("Hi")]),
            .image(src: "https://cdn.example/a.jpg"),
        ]
        let projection = EditorProjection.project(document)
        XCTAssertEqual(projection.text, "Hi\n\u{FFFC}")
        XCTAssertEqual(projection.runs.count, 3)
        guard case .text("Hi", 0, nil, [0, 0]) = projection.runs[0].kind else {
            return XCTFail("expected text run")
        }
        XCTAssertEqual(projection.runs[0].range, 0..<2)
        guard case .blockBreak = projection.runs[1].kind else {
            return XCTFail("expected break")
        }
        XCTAssertEqual(projection.runs[1].range, 2..<3)
        guard case .attachment("image", [1]) = projection.runs[2].kind else {
            return XCTFail("expected image")
        }
        XCTAssertEqual(projection.runs[2].range, 3..<4)
        XCTAssertEqual(projection.point(at: 0).path, [0, 0])
        XCTAssertEqual(projection.point(at: 2).offset, 2)
        XCTAssertEqual(projection.runs[0].style.kind, "paragraph")
    }

    func testHeadingLevelAndListOrdinal() {
        var document = LexicalDocument()
        document.root.children = [
            .element("heading", children: [.text("Title")], fields: ["tag": .string("h3")]),
            .element("list", children: [
                .element("listitem", children: [.text("One")], fields: ["value": .int(1)]),
                .element("listitem", children: [.text("Two")], fields: ["value": .int(2)]),
            ], fields: ["listType": .string("number"), "start": .int(1), "tag": .string("ol")]),
        ]
        let projection = EditorProjection.project(document)
        XCTAssertEqual(projection.runs[0].style.headingLevel, 3)
        let ordinals = projection.runs.compactMap { run -> Int? in
            if case .text = run.kind, run.style.kind == "list" { return run.style.ordinal }
            return nil
        }
        XCTAssertEqual(ordinals, [1, 2])
        XCTAssertEqual(projection.runs.first { $0.style.kind == "list" }?.style.depth, 1)
    }

    func testABreakKeepsTheStyleOfTheBlockItEnds() {
        var document = LexicalDocument()
        document.root.children = [
            .paragraph([.text("Hello")]),
            .element("quote", children: [.text("Said")]),
            .element("list", children: [
                .element("listitem", children: [.text("One")], fields: ["value": .int(1)]),
                .element("listitem", children: [.text("")], fields: ["value": .int(2)]),
            ], fields: ["listType": .string("bullet"), "tag": .string("ul"), "start": .int(1)]),
        ]
        let projection = EditorProjection.project(document)
        let breaks = projection.runs.filter {
            if case .blockBreak = $0.kind { return true }
            return false
        }
        XCTAssertEqual(breaks.map(\.style.kind), ["paragraph", "quote", "list"])
        XCTAssertEqual(breaks[2].style.ordinal, 1)
        XCTAssertEqual(projection.style(at: projection.text.count).kind, "list")
        XCTAssertEqual(projection.style(at: projection.text.count).ordinal, 2)
        XCTAssertEqual(BlockMetrics.textIndent(for: projection.style(at: projection.text.count)), 40)
    }

    func testReturnAfterATrailingCardOpensAParagraphBelowIt() {
        var document = LexicalDocument()
        document.root.children = [
            .paragraph([.text("Hi")]),
            .image(src: "https://cdn.example/a.jpg"),
            .element("bookmark", fields: ["url": .string("https://example.test")]),
        ]
        var session = EditorSession(document: document)
        let projection = EditorProjection.project(session.document)
        let end = projection.text.count
        XCTAssertEqual(projection.point(at: end).path, [2])
        session.splitBlock(at: projection.point(at: end))
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph", "image", "bookmark", "paragraph"])
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Hi")
        XCTAssertTrue(session.document.root.children[3].inlineText().isEmpty)
        let after = EditorProjection.project(session.document)
        let caret = after.offset(of: EditorPoint(path: [3], offset: 0))
        XCTAssertEqual(after.point(at: caret).path, [3])
        session.splitBlock(at: after.point(at: caret))
        XCTAssertEqual(session.document.root.children.map(\.type), ["paragraph", "image", "bookmark", "paragraph", "paragraph"])
        XCTAssertEqual(session.document.root.children[0].inlineText(), "Hi")
    }

    func testReturnOnAPostThatIsOnlyACardOpensAParagraphBelowIt() {
        var document = LexicalDocument()
        document.root.children = [.image(src: "https://cdn.example/a.jpg")]
        var session = EditorSession(document: document)
        let projection = EditorProjection.project(session.document)
        session.splitBlock(at: projection.point(at: projection.text.count))
        XCTAssertEqual(session.document.root.children.map(\.type), ["image", "paragraph"])
    }

    func testASecondReturnOnAnEmptyItemLeavesTheList() {
        var session = EditorSession(document: LexicalDocument())
        session.insertText("- One", at: EditorPoint(path: [0], offset: 0))
        session.splitBlock(at: EditorPoint(path: [0, 0, 0], offset: 3))
        session.splitBlock(at: EditorPoint(path: [0, 1, 0], offset: 0))
        XCTAssertEqual(session.document.root.children.map(\.type), ["list", "paragraph"])
        XCTAssertEqual(session.document.root.children[0].children.map { $0.inlineText() }, ["One"])
    }
}
