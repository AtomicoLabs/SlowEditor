#if canImport(UIKit)
import UIKit

final class EditorLayoutDelegate: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        EditorLayoutFragment(textElement: textElement, range: textElement.elementRange)
    }
}

final class EditorLayoutFragment: NSTextLayoutFragment {
    private static let marker = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xCD / 255, green: 0xBB / 255, blue: 0xA8 / 255, alpha: 1)
            : .secondaryLabel
    }

    override var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds
        guard bounds.width > 0, bounds.height > 0 else { return bounds }
        return bounds.insetBy(dx: -BlockMetrics.gutter, dy: 0)
    }

    override func draw(at renderingOrigin: CGPoint, in context: CGContext) {
        super.draw(at: renderingOrigin, in: context)
        guard let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0,
              let token = visibleToken(in: paragraph) else { return }
        drawMarker(token, paragraph: paragraph, at: renderingOrigin, in: context)
    }

    private func visibleToken(in paragraph: NSTextParagraph) -> String? {
        let text = paragraph.attributedString.string as NSString
        var index = 0
        var token: String?
        while index < text.length {
            if let found = paragraph.attributedString.attribute(.slowBlock, at: index, effectiveRange: nil) as? String {
                token = found
                let character = text.character(at: index)
                if character != 10 && character != 0x2028 { return found }
            }
            index += 1
        }
        return token
    }

    private func drawMarker(_ token: String, paragraph: NSTextParagraph, at renderingOrigin: CGPoint, in context: CGContext) {
        let parts = token.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let kind = parts.first ?? ""
        guard kind == "quote" || kind == "list" else { return }
        let depth = Int(parts.count > 3 ? parts[3] : "") ?? 0
        let style = BlockStyle(
            kind: kind,
            listType: parts.count > 2 ? parts[2] : "",
            depth: depth,
            ordinal: Int(parts.count > 4 ? parts[4] : "") ?? 0
        )
        let font = paragraph.attributedString.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
            ?? UIFont.preferredFont(forTextStyle: .body)
        let textX = renderingOrigin.x + glyphEdge()
        let top = renderingOrigin.y + lineTop()
        let height = lineHeight(font)
        let shown = paragraph.attributedString.string.unicodeScalars.filter {
            !$0.properties.isWhitespace && $0 != "\n" && $0 != "\u{2028}"
        }
        let markerLabel = style.listType == "number" ? "\(max(style.ordinal, 1))." : "•"
        if String(String.UnicodeScalarView(shown)) == markerLabel { return }
        guard let placement = placement(textX: textX, top: top, height: height, style: style, font: font) else { return }
        let color = Self.marker.resolvedColor(with: .current)
        context.saveGState()
        context.resetClip()
        if kind == "quote" || kind == "aside" {
            context.setFillColor(color.cgColor)
            context.fill(placement.marker)
            context.restoreGState()
            return
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (placement.label as NSString).draw(at: placement.labelOrigin, withAttributes: attributes)
        context.restoreGState()
    }

    func placement(textX: CGFloat, top: CGFloat, height: CGFloat, style: BlockStyle, font: UIFont) -> (marker: CGRect, label: String, labelOrigin: CGPoint, textMinX: CGFloat)? {
        if style.kind == "quote" || style.kind == "aside" {
            return (CGRect(x: textX - 14, y: top, width: 2, height: height), "", .zero, textX)
        }
        guard style.kind == "list" else { return nil }
        let label = style.listType == "number" ? "\(max(style.ordinal, 1))." : "•"
        let size = (label as NSString).size(withAttributes: [.font: font])
        let origin = CGPoint(x: textX - 8 - size.width, y: top + (height - size.height) / 2)
        return (CGRect(origin: origin, size: size), label, origin, textX)
    }

    private func contentLine() -> NSTextLineFragment? {
        textLineFragments.first { $0.characterRange.length > 0 && $0.typographicBounds.height > 0 }
    }

    func glyphEdge() -> CGFloat {
        guard let line = contentLine() else { return 0 }
        let glyph = line.locationForCharacter(at: line.characterRange.location)
        let local = line.typographicBounds.minX + glyph.x
        guard local >= 0, local < layoutFragmentFrame.width else { return 0 }
        return local
    }

    private func lineTop() -> CGFloat {
        guard let line = contentLine() else { return topMargin }
        let local = line.typographicBounds.minY
        guard local >= -1, local < layoutFragmentFrame.height else { return topMargin }
        return local
    }

    private func lineHeight(_ font: UIFont) -> CGFloat {
        let lines = textLineFragments.filter { $0.characterRange.length > 0 && $0.typographicBounds.height > 0 }
        guard let first = lines.first, let last = lines.last else { return font.lineHeight }
        let height = last.typographicBounds.maxY - first.typographicBounds.minY
        guard height > 0, height <= layoutFragmentFrame.height + 1 else { return font.lineHeight }
        return height
    }
}
#endif
