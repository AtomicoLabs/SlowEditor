#if canImport(UIKit)
import UIKit

public struct EditorTheme: Sendable {
    public var bodyFont: UIFont
    public var headingFonts: [UIFont]
    public var monoFont: UIFont
    public var textColor: UIColor
    public var secondaryColor: UIColor
    public var accentColor: UIColor
    public var highlightColor: UIColor
    public var canvasColor: UIColor

    public init(
        bodyFont: UIFont,
        headingFonts: [UIFont],
        monoFont: UIFont,
        textColor: UIColor,
        secondaryColor: UIColor,
        accentColor: UIColor,
        highlightColor: UIColor,
        canvasColor: UIColor = .systemBackground
    ) {
        self.bodyFont = bodyFont
        self.headingFonts = headingFonts
        self.monoFont = monoFont
        self.textColor = textColor
        self.secondaryColor = secondaryColor
        self.accentColor = accentColor
        self.highlightColor = highlightColor
        self.canvasColor = canvasColor
    }

    public static var standard: EditorTheme {
        let body = UIFont.preferredFont(forTextStyle: .body)
        let headings = [
            UIFont.preferredFont(forTextStyle: .largeTitle),
            UIFont.preferredFont(forTextStyle: .title1),
            UIFont.preferredFont(forTextStyle: .title2),
            UIFont.preferredFont(forTextStyle: .title3),
            UIFont.preferredFont(forTextStyle: .headline),
            UIFont.preferredFont(forTextStyle: .body),
        ]
        return EditorTheme(
            bodyFont: body,
            headingFonts: headings,
            monoFont: .monospacedSystemFont(ofSize: body.pointSize, weight: .regular),
            textColor: .label,
            secondaryColor: .secondaryLabel,
            accentColor: .systemBlue,
            highlightColor: .systemYellow.withAlphaComponent(0.35)
        )
    }

    func headingFont(level: Int) -> UIFont {
        let index = min(max(level, 1), 6) - 1
        guard headingFonts.indices.contains(index) else { return bodyFont }
        return headingFonts[index]
    }
}
#endif
