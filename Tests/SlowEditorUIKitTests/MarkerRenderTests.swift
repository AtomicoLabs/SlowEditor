#if os(iOS)
import UIKit
import XCTest
@testable import SlowEditor

final class MarkerRenderTests: XCTestCase {
    func testMarkersSitBesideTheText() throws {
        let theme = EditorTheme.standard
        var document = LexicalDocument()
        document.root.children = [
            .paragraph([.text("Notes")]),
            .element("quote", children: [.text("Hello")]),
            .element("list", children: [
                .element("listitem", children: [.text("Hola")], fields: ["value": .int(1)]),
                .element("listitem", children: [.text("Como")], fields: ["value": .int(2)]),
            ], fields: ["listType": .string("bullet"), "tag": .string("ul"), "start": .int(1)]),
            .element("list", children: [
                .element("listitem", children: [.text("Uno")], fields: ["value": .int(1)]),
                .element("listitem", children: [.text("Dos")], fields: ["value": .int(2)]),
            ], fields: ["listType": .string("number"), "tag": .string("ol"), "start": .int(1)]),
        ]
        let projection = EditorProjection.project(document)
        let textView = UITextView(frame: CGRect(x: 0, y: 0, width: 320, height: 420), textContainer: nil)
        textView.backgroundColor = .white
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        let layoutDelegate = EditorLayoutDelegate()
        textView.textLayoutManager?.delegate = layoutDelegate
        textView.attributedText = EditorRenderer.attributed(projection, theme: theme)
        textView.textLayoutManager?.delegate = layoutDelegate
        if let manager = textView.textLayoutManager {
            manager.invalidateLayout(for: manager.documentRange)
        }
        let window = UIWindow(frame: textView.frame)
        window.windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window.addSubview(textView)
        window.makeKeyAndVisible()
        textView.layoutIfNeeded()
        guard let manager = textView.textLayoutManager else {
            return XCTFail("missing text layout manager")
        }
        manager.ensureLayout(for: manager.documentRange)

        var described: [String] = []
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            described.append(String(describing: type(of: fragment)))
            return true
        }
        XCTAssertFalse(described.isEmpty, described.joined(separator: ", "))

        let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 420)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 420))
            let inset = textView.textContainerInset
            manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
                let frame = fragment.layoutFragmentFrame
                fragment.draw(at: CGPoint(x: frame.minX + inset.left, y: frame.minY + inset.top), in: ctx.cgContext)
                return true
            }
        }
        let url = URL(fileURLWithPath: "/tmp/editor-markers.png")
        try image.pngData()?.write(to: url)

        var checked = 0
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            guard let editor = fragment as? EditorLayoutFragment,
                  let paragraph = editor.textElement as? NSTextParagraph,
                  paragraph.attributedString.length > 0,
                  let token = paragraph.attributedString.attribute(.slowBlock, at: 0, effectiveRange: nil) as? String,
                  token.hasPrefix("quote") || token.hasPrefix("list") else { return true }
            let frame = fragment.layoutFragmentFrame
            let textX = frame.minX + textView.textContainerInset.left + editor.glyphEdge()
            let word = paragraph.attributedString.string.trimmingCharacters(in: .newlines)
            let range = (textView.text as NSString).range(of: word)
            guard range.location != NSNotFound,
                  let position = textView.position(from: textView.beginningOfDocument, offset: range.location) else { return true }
            let caret = textView.caretRect(for: position)
            let markerX = textX - 8
            XCTAssertLessThan(markerX, caret.minX - 4, "\(word) marker \(markerX) text \(textX) glyph \(editor.glyphEdge()) frame \(frame.minX) caret \(caret.minX)")
            XCTAssertGreaterThan(markerX, 4, "\(word) marker \(markerX) is clipped")
            checked += 1
            return true
        }
        XCTAssertGreaterThanOrEqual(checked, 5, described.joined(separator: ", "))
    }
}
#endif
