#if canImport(UIKit)
import CoreText
import UIKit

extension NSAttributedString.Key {
    static let slowBlock = NSAttributedString.Key("sloweditor.block")
}

enum EditorRenderer {
    static func attributed(
        _ projection: EditorProjection,
        document: LexicalDocument? = nil,
        uploadingPath: [Int]? = nil,
        range: Range<Int>? = nil,
        theme: EditorTheme
    ) -> NSAttributedString {
        let styled = NSMutableAttributedString()
        for run in projection.runs where !run.range.isEmpty {
            if let range, overlap(run.range, range).isEmpty { continue }
            if case .attachment(let type, let path) = run.kind {
                let node = document?.node(at: path) ?? LexicalNode(type: type, fields: [:], children: [])
                let busy = uploadingPath == path && type == "image"
                let attachment = CardAttachment(
                    cardType: type,
                    display: CardEditing.display(of: node, uploading: busy),
                    uploading: busy
                )
                attachment.path = path
                attachment.payload = node
                if type == "image" {
                    attachment.source = node.fields["src"]?.string ?? ""
                    attachment.alt = node.fields["alt"]?.string ?? ""
                    attachment.caption = node.fields["caption"]?.string ?? ""
                    attachment.href = node.fields["href"]?.string ?? ""
                    attachment.cardWidth = node.fields["cardWidth"]?.string ?? "regular"
                    attachment.alignment = node.fields["alignment"]?.string ?? "center"
                    attachment.pixelWidth = CGFloat(node.fields["width"]?.int ?? 0)
                    attachment.pixelHeight = CGFloat(node.fields["height"]?.int ?? 0)
                }
                let piece = NSMutableAttributedString(attachment: attachment)
                piece.addAttributes(attributes(for: run, theme: theme), range: NSRange(location: 0, length: piece.length))
                styled.append(piece)
                continue
            }
            let piece = String(projection.text[index(run.range.lowerBound, in: projection.text)..<index(run.range.upperBound, in: projection.text)])
            styled.append(NSAttributedString(string: piece, attributes: attributes(for: run, theme: theme)))
        }
        return styled
    }

    static func attributes(for run: PresentedRun, theme: EditorTheme) -> [NSAttributedString.Key: Any] {
        var font = theme.bodyFont
        var color = theme.textColor
        switch run.style.kind {
        case "heading":
            font = theme.headingFont(level: run.style.headingLevel)
        case "quote", "aside":
            if theme.headingFont(level: 1).fontName == "Fraunces-Web" {
                font = theme.headingFont(level: 1).withSize(theme.bodyFont.pointSize).withItalic
            } else {
                font = font.withItalic
            }
            color = theme.secondaryColor
        case "tk":
            color = theme.accentColor
        case "card":
            font = UIFont.preferredFont(forTextStyle: .callout)
            color = theme.secondaryColor
        default:
            break
        }
        var format = 0
        var link: String?
        if case .text(_, let bits, let runLink, _) = run.kind {
            format = bits
            link = runLink
        }
        var fauxBold = false
        if format & TextFormat.bold.rawValue != 0 {
            let next = font.withBold
            fauxBold = next.fontName == font.fontName && next.axisWeight <= font.axisWeight + 0.02
            font = next
        }
        if format & TextFormat.italic.rawValue != 0 { font = font.withItalic }
        if format & TextFormat.code.rawValue != 0 { font = theme.monoFont }
        if format & (TextFormat.`subscript`.rawValue | TextFormat.superscript.rawValue) != 0 {
            font = font.withSize(font.pointSize * 0.75)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        if run.style.kind == "list" {
            paragraph.minimumLineHeight = font.lineHeight
        }
        let indent = BlockMetrics.textIndent(for: run.style)
        paragraph.firstLineHeadIndent = indent
        paragraph.headIndent = indent
        if run.style.kind == "aside" {
            paragraph.alignment = .center
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: link == nil ? color : theme.accentColor,
            .paragraphStyle: paragraph,
            .slowBlock: run.style.token,
        ]
        if fauxBold {
            attributes[.strokeWidth] = -2.5
        }
        if format & TextFormat.underline.rawValue != 0 || link != nil {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if format & TextFormat.strikethrough.rawValue != 0 {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if format & TextFormat.highlight.rawValue != 0 || run.style.kind == "tk" {
            attributes[.backgroundColor] = theme.highlightColor
        }
        if format & TextFormat.superscript.rawValue != 0 {
            attributes[.baselineOffset] = font.pointSize * 0.4
        }
        if format & TextFormat.`subscript`.rawValue != 0 {
            attributes[.baselineOffset] = -font.pointSize * 0.2
        }
        return attributes
    }

    static func blockRange(containing offset: Int, in projection: EditorProjection) -> Range<Int> {
        guard !projection.text.isEmpty else { return 0..<0 }
        let clamped = min(max(offset, 0), projection.text.count - 1)
        var root: Int?
        var previous: Int?
        for run in projection.runs {
            let index = rootIndex(of: run) ?? previous
            if run.range.contains(clamped) || (run.range.upperBound == clamped && clamped < projection.text.count) {
                root = index
                break
            }
            if index != nil { previous = index }
        }
        guard let root else { return 0..<projection.text.count }
        var lower = projection.text.count
        var upper = 0
        var current: Int?
        for run in projection.runs {
            if let index = rootIndex(of: run) {
                current = index
            }
            guard current == root, !run.range.isEmpty else { continue }
            lower = min(lower, run.range.lowerBound)
            upper = max(upper, run.range.upperBound)
        }
        guard lower < upper else { return clamped..<min(clamped + 1, projection.text.count) }
        return lower..<upper
    }

    private static func rootIndex(of run: PresentedRun) -> Int? {
        switch run.kind {
        case .text(_, _, _, let path), .attachment(_, let path), .softBreak(let path):
            return path.first
        case .blockBreak:
            return nil
        }
    }

    private static func index(_ offset: Int, in text: String) -> String.Index {
        text.index(text.startIndex, offsetBy: min(max(offset, 0), text.count))
    }

    private static func overlap(_ lhs: Range<Int>, _ rhs: Range<Int>) -> Range<Int> {
        let lower = max(lhs.lowerBound, rhs.lowerBound)
        let upper = min(lhs.upperBound, rhs.upperBound)
        return lower < upper ? lower..<upper : 0..<0
    }
}

extension UIFont {
    var withBold: UIFont { withTrait(.traitBold) }
    var withItalic: UIFont { withTrait(.traitItalic) }

    func withTrait(_ trait: UIFontDescriptor.SymbolicTraits) -> UIFont {
        var traits = fontDescriptor.symbolicTraits
        traits.insert(trait)
        if let descriptor = fontDescriptor.withSymbolicTraits(traits) {
            let resolved = UIFont(descriptor: descriptor, size: pointSize)
            if resolved.fontName != fontName { return resolved }
        }
        if trait.contains(.traitItalic), fontName == "Fraunces-Web", let italic = UIFont(name: "Fraunces-WebItalic", size: pointSize) {
            return italic.withAxes(variationAxes)
        }
        if trait.contains(.traitItalic) {
            let shear = CGAffineTransform(a: 1, b: 0, c: 0.21, d: 1, tx: 0, ty: 0)
            let slanted = fontDescriptor.addingAttributes([.matrix: shear])
            return UIFont(descriptor: slanted, size: pointSize)
        }
        guard trait.contains(.traitBold) else { return self }
        let heavier = withAxis(0x77676874, value: 700)
        if heavier.axisWeight > axisWeight + 0.05 { return heavier }
        for suffix in ["SemiBold", "Bold"] {
            let name = fontName
                .replacingOccurrences(of: "Regular", with: suffix)
                .replacingOccurrences(of: "Medium", with: suffix)
            if name != fontName, let face = UIFont(name: name, size: pointSize) {
                return face
            }
        }
        return self
    }

    var axisWeight: CGFloat {
        let traits = fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        return traits?[.weight] as? CGFloat ?? 0
    }

    var variationAxes: [Int: Double] {
        let key = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        guard let raw = fontDescriptor.object(forKey: key) as? [AnyHashable: Any] else { return [:] }
        var axes: [Int: Double] = [:]
        for (tag, value) in raw {
            let number = tag as? NSNumber
            let amount = value as? NSNumber
            if let number, let amount {
                axes[number.intValue] = amount.doubleValue
            }
        }
        return axes
    }

    func withAxes(_ axes: [Int: Double]) -> UIFont {
        guard !axes.isEmpty else { return self }
        var variations: [NSNumber: NSNumber] = [:]
        for (tag, value) in axes {
            variations[NSNumber(value: tag)] = NSNumber(value: value)
        }
        let key = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        let descriptor = fontDescriptor.addingAttributes([key: variations])
        return UIFont(descriptor: descriptor, size: pointSize)
    }

    func withAxis(_ tag: Int, value: Double) -> UIFont {
        var axes = variationAxes
        axes[tag] = value
        return withAxes(axes)
    }
}
#endif
