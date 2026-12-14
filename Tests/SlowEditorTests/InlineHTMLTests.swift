import XCTest
@testable import SlowEditor

final class InlineHTMLTests: XCTestCase {
    func testEachTagRoundTrips() {
        let samples = [
            "<strong>bold</strong>",
            "<em>italic</em>",
            "<s>strike</s>",
            "<u>line</u>",
            "<code>code</code>",
            "<sub>sub</sub>",
            "<sup>sup</sup>",
            "<mark>mark</mark>",
            "<a href=\"https://example.com\">go</a>",
            "left<br>right",
            "<strong><em>both</em></strong>",
            "See <a href=\"https://example.com\"><strong>this</strong></a> &amp; that",
        ]
        for sample in samples {
            let nodes = InlineHTML.nodes(from: sample)
            let encoded = InlineHTML.html(from: nodes)
            XCTAssertEqual(InlineHTML.nodes(from: encoded), nodes, sample)
            XCTAssertEqual(encoded, sample, sample)
        }
    }

    func testFormatBitsMatchKoenig() {
        let nodes = InlineHTML.nodes(from: "<sub>a</sub><sup>b</sup><mark>c</mark>")
        XCTAssertEqual(nodes.map(\.formatBits), [
            TextFormat.`subscript`.rawValue,
            TextFormat.superscript.rawValue,
            TextFormat.highlight.rawValue,
        ])
    }
}
