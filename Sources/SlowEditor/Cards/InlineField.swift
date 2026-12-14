import Foundation

public enum InlineFieldEditor {
    public static func html(from source: String, replacing range: Range<Int>, with text: String) -> String {
        var document = LexicalDocument()
        document.root.children = [.paragraph(InlineHTML.nodes(from: source))]
        var session = EditorSession(document: document)
        let point = EditorProjection.project(document).point(at: range.lowerBound)
        let format = document.node(at: point.path)?.formatBits ?? 0
        _ = session.replaceText(in: range, with: text, format: format)
        return InlineHTML.html(from: session.document.root.children[0].children)
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit

public struct InlineField: View {
    @Binding private var html: String

    public init(html: Binding<String>) {
        _html = html
    }

    public var body: some View {
        InlineFieldBox(html: $html)
            .frame(minHeight: 36)
    }
}

private struct InlineFieldBox: UIViewRepresentable {
    @Binding var html: String

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.font = .preferredFont(forTextStyle: .body)
        textView.isScrollEnabled = false
        textView.text = EditorProjection.project(context.coordinator.document).text
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        let projected = EditorProjection.project(context.coordinator.document).text
        if textView.text != projected, textView.markedTextRange == nil {
            textView.text = projected
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(html: $html) }

    final class Coordinator: NSObject, UITextViewDelegate {
        @Binding var html: String
        var document: LexicalDocument

        init(html: Binding<String>) {
            _html = html
            document = LexicalDocument()
            document.root.children = [.paragraph(InlineHTML.nodes(from: html.wrappedValue))]
        }

        func textViewDidChange(_ textView: UITextView) {
            let storage = textView.text ?? ""
            let before = EditorProjection.project(document).text
            guard storage != before else { return }
            let old = Array(before)
            let new = Array(storage)
            var prefix = 0
            while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
            var suffix = 0
            while suffix < old.count - prefix, suffix < new.count - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
                suffix += 1
            }
            html = InlineFieldEditor.html(from: html, replacing: prefix..<(old.count - suffix), with: String(new[prefix..<(new.count - suffix)]))
            document.root.children = [.paragraph(InlineHTML.nodes(from: html))]
        }
    }
}
#endif
