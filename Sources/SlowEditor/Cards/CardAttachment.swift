#if canImport(UIKit)
import UIKit

final class CardAttachment: NSTextAttachment, @unchecked Sendable {
    var cardType: String
    var display: CardDisplay
    var uploading: Bool
    var path: [Int] = []
    var source = ""
    var alt = ""
    var caption = ""
    var href = ""
    var cardWidth = "regular"
    var alignment = "center"
    var showsAlt = false
    var pixelWidth: CGFloat = 0
    var pixelHeight: CGFloat = 0
    var payload = LexicalNode(type: "paragraph", fields: [:], children: [])

    init(cardType: String, display: CardDisplay, uploading: Bool = false) {
        self.cardType = cardType
        self.display = display
        self.uploading = uploading
        super.init(data: nil, ofType: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewProvider(
        for parentView: UIView?,
        location: any NSTextLocation,
        textContainer: NSTextContainer?
    ) -> NSTextAttachmentViewProvider? {
        let provider = CardAttachmentProvider(
            textAttachment: self,
            parentView: parentView,
            textLayoutManager: textContainer?.textLayoutManager,
            location: location
        )
        provider.tracksTextAttachmentViewBounds = true
        return provider
    }
}

final class CardAttachmentProvider: NSTextAttachmentViewProvider {
    override func loadView() {
        nonisolated(unsafe) let provider = self
        MainActor.assumeIsolated {
            provider.installCardView()
        }
    }

    @MainActor
    private func installCardView() {
        let attachment = textAttachment as? CardAttachment
        let type = attachment?.cardType ?? "unknown"
        if type == "horizontalrule" {
            let root = CardSurface()
            root.axis = .vertical
            root.isLayoutMarginsRelativeArrangement = true
            root.layoutMargins = UIEdgeInsets(top: 12, left: 4, bottom: 12, right: 4)
            root.accessibilityIdentifier = "card-horizontalrule"
            let line = UIView()
            line.backgroundColor = .separator
            line.translatesAutoresizingMaskIntoConstraints = false
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            root.addArrangedSubview(line)
            view = root
            return
        }
        guard let attachment else {
            view = UIView()
            return
        }
        if type == "image" {
            view = ImageCardView(attachment: attachment)
        } else {
            view = RichCardView(attachment: attachment)
        }
    }

    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any],
        location: any NSTextLocation,
        textContainer: NSTextContainer?,
        proposedLineFragment: CGRect,
        position: CGPoint
    ) -> CGRect {
        nonisolated(unsafe) let provider = self
        let width = max(proposedLineFragment.width, 120)
        return MainActor.assumeIsolated {
            provider.cardFrame(width: width)
        }
    }

    @MainActor
    private func cardFrame(width: CGFloat) -> CGRect {
        let card = textAttachment as? CardAttachment
        let type = card?.cardType ?? ""
        if type == "image", let card {
            return CGRect(x: 0, y: 0, width: width, height: ImageCardMetrics.height(card: card, containerWidth: width))
        }
        if type == "horizontalrule" || type == "button" {
            let height = RichCardMetrics.height(type: type, node: card?.payload ?? .paragraph(), display: card?.display ?? CardDisplay(title: "", detail: "", accent: ""))
            return CGRect(x: 0, y: 0, width: width, height: height)
        }
        let height = RichCardMetrics.contentHeight(
            type: type,
            node: card?.payload ?? .paragraph(),
            display: card?.display ?? CardDisplay(title: "", detail: "", accent: ""),
            width: width
        ) + (type == "gallery" && card?.showsAlt == true ? 76 : 0)
        return CGRect(x: 0, y: 0, width: width, height: height)
    }
}

enum ImageCardMetrics {
    static let surface = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x1C / 255, green: 0x3A / 255, blue: 0x33 / 255, alpha: 1)
            : .secondarySystemBackground
    }

    static func fraction(_ cardWidth: String) -> CGFloat {
        switch cardWidth {
        case "full": return 1
        case "wide": return 0.88
        default: return 0.74
        }
    }

    static func photoSize(card: CardAttachment, containerWidth: CGFloat) -> CGSize {
        let inner = max(containerWidth - 28, 160)
        let width = inner * fraction(card.cardWidth)
        let ratio = card.pixelWidth > 1 && card.pixelHeight > 1 ? card.pixelHeight / card.pixelWidth : 0.62
        let height = min(max(width * ratio, 128), 280)
        return CGSize(width: width, height: height)
    }

    static func height(card: CardAttachment, containerWidth: CGFloat) -> CGFloat {
        if card.source.isEmpty { return 112 }
        let photo = photoSize(card: card, containerWidth: containerWidth).height
        let captionLine: CGFloat = CardEditing.plain(card.caption).isEmpty ? 0 : 36
        let linkLine: CGFloat = card.href.isEmpty ? 0 : 28
        let altLine: CGFloat = card.showsAlt ? 96 : 0
        return 16 + photo + captionLine + linkLine + 8 + 32 + altLine + 10
    }
}

final class ImageCardView: UIView, UIGestureRecognizerDelegate {
    private let attachment: CardAttachment
    private let photoHolder = AlignedPhotoView()
    private let altField = UITextField()
    private let altSave = UIButton(type: .system)
    private var photoHeight: NSLayoutConstraint?
    private var loadedSource: String?

    init(attachment: CardAttachment) {
        self.attachment = attachment
        super.init(frame: .zero)
        accessibilityIdentifier = "card-image"
        backgroundColor = ImageCardMetrics.surface
        layer.cornerRadius = 14
        clipsToBounds = true
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .fill
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
        ])
        if attachment.source.isEmpty {
            stack.addArrangedSubview(typeLabel(attachment.uploading ? "Uploading" : "Image"))
            stack.addArrangedSubview(emptyActions())
        } else {
            photoHolder.imageView.backgroundColor = UIColor.black.withAlphaComponent(0.12)
            photoHolder.imageView.layer.cornerRadius = 8
            photoHolder.imageView.clipsToBounds = true
            photoHolder.imageView.contentMode = .scaleAspectFill
            photoHolder.translatesAutoresizingMaskIntoConstraints = false
            let height = photoHolder.heightAnchor.constraint(equalToConstant: 180)
            height.isActive = true
            photoHeight = height
            stack.addArrangedSubview(photoHolder)
            let caption = CardEditing.plain(attachment.caption)
            if !caption.isEmpty {
                let label = UILabel()
                label.text = caption
                label.textAlignment = .center
                label.numberOfLines = 2
                label.font = .preferredFont(forTextStyle: .footnote)
                label.textColor = .secondaryLabel
                label.accessibilityIdentifier = "card-image-caption"
                stack.addArrangedSubview(label)
            }
            if !attachment.href.isEmpty {
                let link = UILabel()
                link.text = attachment.href
                link.textAlignment = .center
                link.font = .preferredFont(forTextStyle: .caption1)
                link.textColor = .secondaryLabel
                link.accessibilityIdentifier = "card-image-link"
                stack.addArrangedSubview(link)
            }
            stack.addArrangedSubview(hairline())
            stack.addArrangedSubview(filledActions())
            altField.placeholder = "Alt text"
            altField.text = attachment.alt
            altField.font = .preferredFont(forTextStyle: .footnote)
            altField.borderStyle = .roundedRect
            altField.autocapitalizationType = .sentences
            altField.accessibilityIdentifier = "card-image-alt-text"
            altField.isHidden = !attachment.showsAlt
            altSave.setTitle("Save", for: .normal)
            altSave.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
            altSave.contentHorizontalAlignment = .trailing
            altSave.accessibilityIdentifier = "card-image-alt-save"
            altSave.isHidden = !attachment.showsAlt
            altSave.addTarget(self, action: #selector(saveAlt), for: .touchUpInside)
            stack.addArrangedSubview(altField)
            stack.addArrangedSubview(altSave)
        }
        let press = UILongPressGestureRecognizer(target: self, action: #selector(dragImageCard(_:)))
        press.minimumPressDuration = 0.35
        press.delegate = self
        addGestureRecognizer(press)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func dragImageCard(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .ended, let editor else { return }
        let point = gesture.location(in: editor)
        guard let hit = editor.hitTest(point, with: nil) else { return }
        var view: UIView? = hit
        while let current = view {
            if let card = current as? ImageCardView, card !== self {
                editor.bridge?.mergeImageCards(source: attachment.path, onto: card.attachment.path)
                return
            }
            view = current.superview
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer.view is ImageCardView
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        tintColor = editor?.bridge?.theme.accentColor ?? tintColor
        loadPhoto()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !attachment.source.isEmpty, bounds.width > 1 else { return }
        let size = ImageCardMetrics.photoSize(card: attachment, containerWidth: bounds.width)
        photoHeight?.constant = size.height
        photoHolder.alignment = attachment.alignment
        photoHolder.fraction = ImageCardMetrics.fraction(attachment.cardWidth)
    }

    private func typeLabel(_ title: String) -> UILabel {
        let label = UILabel()
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .caption1)
        let spaced = NSMutableAttributedString(string: title.uppercased())
        spaced.addAttribute(.kern, value: 1.4, range: NSRange(location: 0, length: spaced.length))
        label.attributedText = spaced
        return label
    }

    private func emptyActions() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .equalSpacing
        row.alignment = .center
        row.layoutMargins = UIEdgeInsets(top: 2, left: 18, bottom: 2, right: 18)
        row.isLayoutMarginsRelativeArrangement = true
        row.heightAnchor.constraint(equalToConstant: 36).isActive = true
        row.addArrangedSubview(icon("photo.on.rectangle", id: "card-image-library", label: "Library", action: #selector(chooseLibrary)))
        row.addArrangedSubview(icon("camera", id: "card-image-camera", label: "Camera", action: #selector(chooseCamera)))
        row.addArrangedSubview(icon("doc.on.clipboard", id: "card-image-paste", label: "Paste", action: #selector(choosePaste)))
        let unsplash = icon("mountain.2", id: "card-image-unsplash", label: "Unsplash", action: nil)
        unsplash.isEnabled = false
        unsplash.alpha = 0.35
        row.addArrangedSubview(unsplash)
        return row
    }

    private func filledActions() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .equalSpacing
        row.alignment = .center
        row.heightAnchor.constraint(equalToConstant: 32).isActive = true
        row.addArrangedSubview(icon("trash", id: "card-image-delete", label: "Delete", action: #selector(deleteCard)))
        let change = icon("arrow.triangle.2.circlepath", id: "card-image-change", label: "Change", action: nil)
        change.menu = UIMenu(children: [
            UIAction(title: "Library", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in self?.pick("library") },
            UIAction(title: "Camera", image: UIImage(systemName: "camera")) { [weak self] _ in self?.pick("camera") },
            UIAction(title: "Paste", image: UIImage(systemName: "doc.on.clipboard")) { [weak self] _ in self?.pick("paste") },
        ])
        change.showsMenuAsPrimaryAction = true
        row.addArrangedSubview(change)
        let alignName = attachment.alignment == "left" ? "text.alignleft" : (attachment.alignment == "right" ? "text.alignright" : "text.aligncenter")
        row.addArrangedSubview(icon(alignName, id: "card-image-align", label: "Alignment", action: #selector(cycleAlignment)))
        row.addArrangedSubview(icon("arrow.up.left.and.arrow.down.right", id: "card-image-size", label: "Size", action: #selector(cycleSize)))
        row.addArrangedSubview(icon("textformat.alt", id: "card-image-alt", label: "Alt", action: #selector(toggleAlt)))
        row.addArrangedSubview(icon("text.below.photo", id: "card-image-edit", label: "Caption", action: #selector(editCard)))
        return row
    }

    private func icon(_ name: String, id: String, label: String, action: Selector?) -> UIButton {
        let button = UIButton(type: .system)
        let symbol = UIImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        button.setImage(UIImage(systemName: name, withConfiguration: symbol), for: .normal)
        button.setPreferredSymbolConfiguration(symbol, forImageIn: .normal)
        button.accessibilityIdentifier = id
        button.accessibilityLabel = label
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        if let action {
            button.addTarget(self, action: action, for: .touchUpInside)
        }
        return button
    }

    private func hairline() -> UIView {
        let line = UIView()
        line.backgroundColor = UIColor.separator.withAlphaComponent(0.45)
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    private var editor: EditorTextInput? {
        var current: UIView? = self
        while let view = current {
            if let input = view as? EditorTextInput { return input }
            current = view.superview
        }
        return nil
    }

    private func loadPhoto() {
        let source = attachment.source
        guard loadedSource != source, let url = URL(string: source), !source.isEmpty else { return }
        loadedSource = source
        Task { @MainActor [weak self] in
            guard let self, let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return }
            self.photoHolder.imageView.image = image
            guard self.attachment.pixelWidth < 1 else { return }
            self.attachment.pixelWidth = image.size.width
            self.attachment.pixelHeight = image.size.height
            self.invalidateCardLayout()
        }
    }

    @objc private func chooseLibrary() { pick("library") }
    @objc private func chooseCamera() { pick("camera") }
    @objc private func choosePaste() { pick("paste") }

    private func pick(_ source: String) {
        editor?.bridge?.pickImage(source, replacing: attachment.path)
    }

    @objc private func deleteCard() {
        editor?.bridge?.performCard("delete", at: attachment.path)
    }

    @objc private func cycleAlignment() {
        editor?.bridge?.performCard("align", at: attachment.path)
    }

    @objc private func cycleSize() {
        editor?.bridge?.performCard("width", at: attachment.path)
    }

    @objc private func editCard() {
        editor?.bridge?.performCard("edit", at: attachment.path)
    }

    @objc private func toggleAlt() {
        attachment.showsAlt.toggle()
        altField.isHidden = !attachment.showsAlt
        altSave.isHidden = !attachment.showsAlt
        invalidateCardLayout()
    }

    @objc private func saveAlt() {
        editor?.bridge?.applyCardFields(["alt": altField.text ?? ""], path: attachment.path)
    }

    private func invalidateCardLayout() {
        var current: UIView? = self
        while let view = current {
            if let textView = view as? UITextView, let manager = textView.textLayoutManager {
                manager.invalidateLayout(for: manager.documentRange)
                textView.layoutIfNeeded()
                return
            }
            current = view.superview
        }
    }
}

final class AlignedPhotoView: UIView {
    let imageView = UIImageView()
    var alignment = "center"
    var fraction: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width * fraction
        let x: CGFloat
        switch alignment {
        case "left": x = 0
        case "right": x = bounds.width - width
        default: x = (bounds.width - width) / 2
        }
        let ratio = imageView.image.map { $0.size.width > 1 ? $0.size.height / $0.size.width : 0.62 } ?? 0.62
        let height = min(bounds.height, width * ratio)
        imageView.frame = CGRect(x: x, y: (bounds.height - height) / 2, width: width, height: height)
    }
}

final class CardSurface: UIStackView {}

enum RichCardMetrics {
    static func height(type: String, node: LexicalNode, display: CardDisplay) -> CGFloat {
        switch type {
        case "horizontalrule":
            return 28
        case "gallery":
            let count = gallerySources(node).count
            if count == 0 { return 108 }
            let rows = (min(count, 9) + 2) / 3
            return 14 + CGFloat(rows) * 76 + 61
        case "bookmark", "embed":
            let caption = CardEditing.plain(node.fields["caption"]?.string ?? "")
            return (previewURL(node, display: display).isEmpty ? 132 : 252) + (caption.isEmpty ? 0 : 28)
        case "video":
            return 236
        case "audio":
            return previewURL(node, display: display).isEmpty ? 120 : 176
        case "header":
            return previewURL(node, display: display).isEmpty ? 156 : 220
        case "codeblock", "markdown", "html", "email", "email-cta":
            return 188
        case "callout":
            return 136
        case "toggle", "product", "signup":
            return 164
        case "call-to-action":
            return (node.fields["imageUrl"]?.string ?? "").isEmpty ? 164 : 248
        case "button", "file":
            return 124
        case "paywall", "transistor":
            return 88
        default:
            return 100
        }
    }

    static func gallerySources(_ node: LexicalNode) -> [String] {
        guard case .array(let images) = node.fields["images"] else { return [] }
        return images.compactMap { item in
            guard case .object(let fields) = item else { return nil }
            return fields["src"]?.string
        }.filter { !$0.isEmpty }
    }

    static func galleryImageAlt(_ node: LexicalNode, index: Int) -> String {
        guard case .array(let images) = node.fields["images"],
              images.indices.contains(index),
              case .object(let fields) = images[index] else { return "" }
        return fields["alt"]?.string ?? ""
    }

    static func previewURL(_ node: LexicalNode, display: CardDisplay) -> String {
        switch node.type {
        case "bookmark", "embed":
            if case .object(let metadata) = node.fields["metadata"] {
                let thumb = metadata["thumbnail"]?.string ?? metadata["thumbnail_url"]?.string ?? ""
                if !thumb.isEmpty { return thumb }
            }
            return display.accent
        case "video", "audio":
            if let custom = node.fields["customThumbnailSrc"]?.string, !custom.isEmpty {
                return custom
            }
            return node.fields["thumbnailSrc"]?.string ?? ""
        case "header":
            return node.fields["backgroundImageSrc"]?.string ?? ""
        default:
            return ""
        }
    }

    static func contentHeight(type: String, node: LexicalNode, display: CardDisplay, width: CGFloat) -> CGFloat {
        let textWidth = max(width - 28, 80)
        let headline = UIFont.preferredFont(forTextStyle: .headline)
        let callout = UIFont.preferredFont(forTextStyle: .callout)
        let footnote = UIFont.preferredFont(forTextStyle: .footnote)
        let mono = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        func text(_ value: String, _ font: UIFont, _ limit: Int) -> CGFloat {
            guard !value.isEmpty else { return 0 }
            let rect = (value as NSString).boundingRect(
                with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin],
                attributes: [.font: font],
                context: nil
            )
            return min(ceil(rect.height), ceil(font.lineHeight * CGFloat(limit))) + 2
        }
        var blocks: [CGFloat] = []
        switch type {
        case "gallery":
            let count = gallerySources(node).count
            if count == 0 {
                blocks.append(text("Gallery", footnote, 1))
            } else {
                let rows = (min(count, 9) + 2) / 3
                blocks.append(CGFloat(rows) * 72 + CGFloat(max(rows - 1, 0)) * 8)
                let alt = galleryImageAlt(node, index: 0)
                if !alt.isEmpty { blocks.append(text(alt, footnote, 1)) }
                if !display.accent.isEmpty { blocks.append(text(display.accent, footnote, 2)) }
            }
        case "bookmark", "embed":
            let url = node.fields["url"]?.string ?? ""
            if !previewURL(node, display: display).isEmpty { blocks.append(120) }
            blocks.append(text(display.title.isEmpty ? (url.isEmpty ? type.capitalized : url) : display.title, headline, 2))
            if !display.detail.isEmpty { blocks.append(text(display.detail, footnote, 2)) }
            if !url.isEmpty { blocks.append(text(url, footnote, 1)) }
            let caption = CardEditing.plain(node.fields["caption"]?.string ?? "")
            if !caption.isEmpty { blocks.append(text(caption, footnote, 2)) }
        case "video":
            blocks.append(120)
            let duration = node.fields["duration"]?.int ?? 0
            if duration > 0 { blocks.append(text(String(format: "%d:%02d", duration / 60, duration % 60), footnote, 1)) }
            let caption = CardEditing.plain(node.fields["caption"]?.string ?? "")
            if !caption.isEmpty { blocks.append(text(caption, footnote, 2)) }
        case "audio":
            let duration = node.fields["duration"]?.int ?? 0
            let column = text(display.title.isEmpty ? "Audio" : display.title, headline, 2)
                + (duration > 0 ? 2 + text(String(format: "%d:%02d", duration / 60, duration % 60), footnote, 1) : 0)
            blocks.append(previewURL(node, display: display).isEmpty ? column : max(56, column))
        case "callout":
            let body = text(display.detail.isEmpty ? "Callout" : display.detail, callout, 4)
            blocks.append(max(ceil(UIFont.preferredFont(forTextStyle: .title2).lineHeight), body))
        case "codeblock", "markdown", "html", "email", "email-cta":
            let heading = type == "codeblock" ? (display.title.isEmpty ? "Code" : display.title) : display.title
            if !heading.isEmpty { blocks.append(text(heading, footnote, 1)) }
            let body = type == "codeblock" ? display.detail : (display.detail.isEmpty ? display.title : display.detail)
            blocks.append(text(body.isEmpty ? "Empty" : body, mono, 6))
            if type == "email-cta", !display.accent.isEmpty { blocks.append(text(display.accent, footnote, 1)) }
        case "header":
            if !previewURL(node, display: display).isEmpty { blocks.append(96) }
            blocks.append(text(display.title, headline, 2))
            if !display.detail.isEmpty { blocks.append(text(display.detail, footnote, 2)) }
        case "file":
            blocks.append(text(display.title.isEmpty ? "File" : display.title, headline, 2))
            let name = node.fields["fileName"]?.string ?? display.accent
            if !name.isEmpty { blocks.append(text(name, footnote, 2)) }
        case "paywall":
            blocks.append(text("Public preview", footnote, 1))
        case "transistor":
            blocks.append(text(display.title.isEmpty ? "Transistor" : display.title, headline, 2))
        default:
            if type == "call-to-action", !(node.fields["imageUrl"]?.string ?? "").isEmpty {
                blocks.append(72)
            }
            if type == "product", !(node.fields["productImageSrc"]?.string ?? "").isEmpty {
                blocks.append(96)
            }
            if type == "product", node.fields["productRatingEnabled"] == .bool(true) {
                blocks.append(text("★★★★★", footnote, 1))
            }
            blocks.append(text(display.title.isEmpty ? type.capitalized : display.title, headline, 2))
            if !display.detail.isEmpty { blocks.append(text(display.detail, callout, 3)) }
            if type == "product", !(node.fields["productImageAlt"]?.string ?? "").isEmpty {
                blocks.append(text(node.fields["productImageAlt"]?.string ?? "", footnote, 1))
            }
            if ["signup", "product", "call-to-action"].contains(type), !display.accent.isEmpty {
                blocks.append(text(display.accent, footnote, 1))
            }
        }
        let content = blocks.reduce(0, +) + CGFloat(max(blocks.count - 1, 0)) * 8
        return 14 + content + 8 + 1 + 8 + 32 + 12
    }
}

final class RichCardView: UIView, UIGestureRecognizerDelegate {
    private let attachment: CardAttachment
    private let stack = UIStackView()
    private var photos: [(UIImageView, String)] = []
    private let galleryAltField = UITextField()
    private let galleryAltSave = UIButton(type: .system)
    private static let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0xFE / 255, green: 0x80 / 255, blue: 0x29 / 255, alpha: 1)
            : UIColor(red: 0xE1 / 255, green: 0x70 / 255, blue: 0x2F / 255, alpha: 1)
    }

    init(attachment: CardAttachment) {
        self.attachment = attachment
        super.init(frame: .zero)
        let type = attachment.cardType
        accessibilityIdentifier = "card-\(type)"
        tintColor = Self.accent
        let wash = type == "call-to-action" ? (attachment.payload.fields["backgroundColor"]?.string ?? "grey") : attachment.display.accent
        backgroundColor = Self.background(type: type, accent: wash)
        layer.cornerRadius = 14
        clipsToBounds = true
        stack.axis = .vertical
        stack.spacing = 8
        stack.alignment = .fill
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
        ])
        addPreview(to: stack)
        if !controls.isEmpty {
            stack.addArrangedSubview(hairline())
            stack.addArrangedSubview(controlRow())
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        tintColor = editor?.bridge?.theme.accentColor ?? Self.accent
        guard window != nil else { return }
        for (photo, source) in photos where photo.image == nil {
            guard let url = URL(string: source) else { continue }
            Task { @MainActor [weak photo] in
                guard let photo, let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return }
                guard photo.accessibilityValue == source else { return }
                photo.image = image
            }
        }
    }

    private var editor: EditorTextInput? {
        var current: UIView? = self
        while let view = current {
            if let input = view as? EditorTextInput { return input }
            current = view.superview
        }
        return nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var node: LexicalNode { attachment.payload }
    private var display: CardDisplay { attachment.display }
    private var type: String { attachment.cardType }

    private var controls: [(String, String, String)] {
        var items: [(String, String, String)] = []
        if CardToolbar.controls(for: type).canEdit {
            items.append(("pencil", "edit", "Edit"))
        }
        switch type {
        case "gallery":
            if RichCardMetrics.gallerySources(node).count < 9 {
                items.append(("plus", "add", "Add"))
            }
            if !RichCardMetrics.gallerySources(node).isEmpty {
                items.append(("textformat.alt", "alt", "Alt"))
            }
        case "callout":
            items.append(("paintpalette", "color", "Colour"))
        case "button":
            items.append(("text.aligncenter", "align", "Alignment"))
        case "call-to-action":
            items.append(("rectangle.split.2x1", "layout", "Layout"))
            items.append(("text.alignleft", "align", "Alignment"))
            items.append(("rectangle.and.hand.point.up.left", "showButton", "Button"))
            items.append(("megaphone", "sponsor", "Sponsor"))
            items.append(("link", "linkColor", "Link"))
            items.append(("minus", "dividers", "Dividers"))
            items.append(("paintpalette", "background", "Background"))
        case "audio":
            if (node.fields["src"]?.string ?? "").isEmpty {
                items.append(("waveform", "file", "File"))
            } else {
                items.append(("photo", "thumbnail", "Thumbnail"))
            }
        case "file":
            if (node.fields["src"]?.string ?? "").isEmpty {
                items.append(("doc", "file", "File"))
            }
        case "video":
            if (node.fields["src"]?.string ?? "").isEmpty {
                items.append(("film", "movie", "Library"))
            }
            let width = node.fields["cardWidth"]?.string ?? "regular"
            let widthLabel = width == "wide" ? "Wide" : width == "full" ? "Full" : "Regular"
            items.append(("arrow.left.and.right", "width", widthLabel))
            items.append(("photo", "poster", "Poster"))
            let looping = node.fields["loop"] == .bool(true)
            items.append((looping ? "repeat.circle.fill" : "repeat", "loop", "Loop"))
        case "product":
            items.append(("photo", "image", "Image"))
            let rated = node.fields["productRatingEnabled"] == .bool(true)
            items.append((rated ? "star.fill" : "star", "rating", "Rating"))
            let buttonOn = node.fields["productButtonEnabled"] == .bool(true)
            items.append((buttonOn ? "rectangle.and.hand.point.up.left.fill" : "rectangle.and.hand.point.up.left", "buy", "Button"))
        case "header":
            items.append(("circle.lefthalf.filled", "style", "Style"))
        case "embed":
            if !(node.fields["html"]?.string ?? "").isEmpty {
                items.append(("play.rectangle", "preview", "Preview"))
            }
        default:
            break
        }
        items.append(("trash", "delete", "Delete"))
        return items
    }

    private func addPreview(to stack: UIStackView) {
        switch type {
        case "gallery":
            addGallery(to: stack)
        case "bookmark", "embed":
            addLinkPreview(to: stack)
        case "video":
            addVideo(to: stack)
        case "audio":
            addAudio(to: stack)
        case "callout":
            addCallout(to: stack)
        case "button":
            addButton(to: stack)
        case "codeblock", "markdown", "html", "email", "email-cta":
            addSource(to: stack)
        case "header":
            addHeader(to: stack)
        case "file":
            addFile(to: stack)
        case "paywall":
            stack.addArrangedSubview(centered("Public preview"))
        case "transistor":
            stack.addArrangedSubview(titleLabel(display.title.isEmpty ? "Transistor" : display.title))
        default:
            addTextPreview(to: stack)
        }
    }

    private func addGallery(to stack: UIStackView) {
        let sources = RichCardMetrics.gallerySources(node)
        guard !sources.isEmpty else {
            stack.addArrangedSubview(centered("Gallery"))
            return
        }
        var row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fillEqually
        for (index, source) in sources.prefix(9).enumerated() {
            if index > 0, index.isMultiple(of: 3) {
                stack.addArrangedSubview(row)
                row = UIStackView()
                row.axis = .horizontal
                row.spacing = 6
                row.distribution = .fillEqually
            }
            let photo = photoView(source, radius: 6)
            photo.accessibilityIdentifier = "gallery-image-\(index)"
            photo.isUserInteractionEnabled = true
            photo.tag = index
            let press = UILongPressGestureRecognizer(target: self, action: #selector(dragGalleryImage(_:)))
            press.minimumPressDuration = 0.35
            press.delegate = self
            photo.addGestureRecognizer(press)
            photo.heightAnchor.constraint(equalToConstant: 72).isActive = true
            row.addArrangedSubview(photo)
        }
        let missing = (3 - (sources.prefix(9).count % 3)) % 3
        for _ in 0..<missing { row.addArrangedSubview(UIView()) }
        stack.addArrangedSubview(row)
        let alt = RichCardMetrics.galleryImageAlt(node, index: 0)
        if !alt.isEmpty {
            let label = detailLabel(alt, lines: 1)
            label.accessibilityIdentifier = "gallery-image-0-alt"
            stack.addArrangedSubview(label)
        }
        galleryAltField.placeholder = "Alt text"
        galleryAltField.text = alt
        galleryAltField.font = .preferredFont(forTextStyle: .footnote)
        galleryAltField.borderStyle = .roundedRect
        galleryAltField.autocapitalizationType = .sentences
        galleryAltField.accessibilityIdentifier = "card-gallery-alt-text"
        galleryAltField.isHidden = true
        galleryAltSave.setTitle("Save", for: .normal)
        galleryAltSave.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        galleryAltSave.contentHorizontalAlignment = .trailing
        galleryAltSave.accessibilityIdentifier = "card-gallery-alt-save"
        galleryAltSave.isHidden = true
        galleryAltSave.addTarget(self, action: #selector(saveGalleryAlt), for: .touchUpInside)
        stack.addArrangedSubview(galleryAltField)
        stack.addArrangedSubview(galleryAltSave)
        if !display.accent.isEmpty {
            stack.addArrangedSubview(detailLabel(display.accent, lines: 2))
        }
    }

    @objc private func dragGalleryImage(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .ended, let photo = gesture.view else { return }
        let row = photo.superview
        let location = gesture.location(in: row)
        let tiles = row?.subviews.filter { ($0.accessibilityIdentifier ?? "").hasPrefix("gallery-image-") } ?? []
        guard let target = tiles.first(where: { $0 !== photo && $0.frame.insetBy(dx: -12, dy: -12).contains(location) }) else { return }
        let from = photo.tag
        let to = target.tag
        guard from != to else { return }
        editor?.bridge?.moveGalleryImage(from: from, to: to, at: attachment.path)
    }

    @objc private func saveGalleryAlt() {
        editor?.bridge?.setGalleryImageAlt(galleryAltField.text ?? "", at: attachment.path)
    }

    private func invalidateCardLayout() {
        var current: UIView? = self
        while let view = current {
            if let textView = view as? UITextView, let manager = textView.textLayoutManager {
                manager.invalidateLayout(for: manager.documentRange)
                textView.layoutIfNeeded()
                return
            }
            current = view.superview
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        (gestureRecognizer.view?.accessibilityIdentifier ?? "").hasPrefix("gallery-image-")
    }

    private static func wholeSeconds(_ value: JSONValue?) -> Int {
        switch value {
        case .int(let seconds): return seconds
        case .double(let seconds): return Int(seconds)
        default: return 0
        }
    }

    private func addLinkPreview(to stack: UIStackView) {
        let url = node.fields["url"]?.string ?? ""
        let picture = RichCardMetrics.previewURL(node, display: display)
        if !picture.isEmpty {
            let photo = photoView(picture, radius: 8)
            photo.accessibilityIdentifier = type == "embed" ? "card-embed-image" : "card-\(type)-preview"
            photo.heightAnchor.constraint(equalToConstant: 120).isActive = true
            stack.addArrangedSubview(photo)
        }
        stack.addArrangedSubview(titleLabel(display.title.isEmpty ? (url.isEmpty ? type.capitalized : url) : display.title))
        if !display.detail.isEmpty {
            stack.addArrangedSubview(detailLabel(display.detail, lines: 2))
        }
        if !url.isEmpty {
            stack.addArrangedSubview(detailLabel(url, lines: 1))
        }
        let caption = CardEditing.plain(node.fields["caption"]?.string ?? "")
        if !caption.isEmpty {
            let label = UILabel()
            label.text = caption
            label.numberOfLines = 2
            label.font = .preferredFont(forTextStyle: .footnote)
            label.textColor = .secondaryLabel
            label.accessibilityIdentifier = "card-\(type)-caption"
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            stack.addArrangedSubview(label)
        }
    }

    private func addVideo(to stack: UIStackView) {
        let picture = RichCardMetrics.previewURL(node, display: display)
        let photo = picture.isEmpty ? UIImageView() : photoView(picture, radius: 8)
        photo.accessibilityIdentifier = "card-video-preview"
        photo.backgroundColor = UIColor.black.withAlphaComponent(0.12)
        photo.layer.cornerRadius = 8
        photo.clipsToBounds = true
        photo.contentMode = .scaleAspectFill
        let widthName = node.fields["cardWidth"]?.string ?? "regular"
        let fraction: CGFloat = widthName == "full" ? 1 : widthName == "wide" ? 0.88 : 0.74
        let holder = UIView()
        photo.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(photo)
        NSLayoutConstraint.activate([
            photo.topAnchor.constraint(equalTo: holder.topAnchor),
            photo.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            photo.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            photo.widthAnchor.constraint(equalTo: holder.widthAnchor, multiplier: fraction),
            photo.heightAnchor.constraint(equalToConstant: 120),
            holder.heightAnchor.constraint(equalToConstant: 120),
        ])
        let play = UIImageView(image: UIImage(systemName: "play.circle.fill"))
        play.tintColor = .white
        play.translatesAutoresizingMaskIntoConstraints = false
        photo.addSubview(play)
        NSLayoutConstraint.activate([
            play.centerXAnchor.constraint(equalTo: photo.centerXAnchor),
            play.centerYAnchor.constraint(equalTo: photo.centerYAnchor),
            play.widthAnchor.constraint(equalToConstant: 36),
            play.heightAnchor.constraint(equalToConstant: 36),
        ])
        stack.addArrangedSubview(holder)
        let duration = node.fields["duration"]?.int ?? 0
        if duration > 0 {
            stack.addArrangedSubview(detailLabel(String(format: "%d:%02d", duration / 60, duration % 60), lines: 1))
        }
        let caption = CardEditing.plain(node.fields["caption"]?.string ?? "")
        if !caption.isEmpty {
            let label = UILabel()
            label.text = caption
            label.numberOfLines = 2
            label.font = .preferredFont(forTextStyle: .footnote)
            label.textColor = .secondaryLabel
            label.accessibilityIdentifier = "card-video-caption"
            stack.addArrangedSubview(label)
        }
    }

    private func addAudio(to stack: UIStackView) {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        let picture = RichCardMetrics.previewURL(node, display: display)
        if !picture.isEmpty {
            let photo = photoView(picture, radius: 6)
            photo.accessibilityIdentifier = "card-audio-preview"
            photo.widthAnchor.constraint(equalToConstant: 56).isActive = true
            photo.heightAnchor.constraint(equalToConstant: 56).isActive = true
            row.addArrangedSubview(photo)
        }
        let text = UIStackView()
        text.axis = .vertical
        text.spacing = 2
        text.addArrangedSubview(titleLabel(display.title.isEmpty ? "Audio" : display.title))
        let duration = Self.wholeSeconds(node.fields["duration"])
        if duration > 0 {
            text.addArrangedSubview(detailLabel(String(format: "%d:%02d", duration / 60, duration % 60), lines: 1))
        }
        row.addArrangedSubview(text)
        stack.addArrangedSubview(row)
    }

    private func addCallout(to stack: UIStackView) {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 8
        let emoji = titleLabel(display.title.isEmpty ? "💡" : display.title)
        emoji.font = .preferredFont(forTextStyle: .title2)
        emoji.setContentHuggingPriority(.required, for: .horizontal)
        row.addArrangedSubview(emoji)
        row.addArrangedSubview(bodyLabel(display.detail.isEmpty ? "Callout" : display.detail, lines: 4))
        stack.addArrangedSubview(row)
    }

    private func addButton(to stack: UIStackView) {
        let chip = UILabel()
        chip.text = display.title.isEmpty ? "Button" : display.title
        chip.textAlignment = .center
        chip.textColor = .white
        chip.font = .preferredFont(forTextStyle: .callout)
        chip.backgroundColor = tintColor
        chip.layer.cornerRadius = 8
        chip.clipsToBounds = true
        chip.accessibilityIdentifier = "card-button-title"
        chip.translatesAutoresizingMaskIntoConstraints = false
        let host = UIView()
        host.addSubview(chip)
        let alignment = node.fields["alignment"]?.string ?? display.accent
        var pins = [
            chip.topAnchor.constraint(equalTo: host.topAnchor),
            chip.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            chip.heightAnchor.constraint(equalToConstant: 36),
            chip.widthAnchor.constraint(greaterThanOrEqualToConstant: 96),
        ]
        switch alignment {
        case "left":
            pins.append(chip.leadingAnchor.constraint(equalTo: host.leadingAnchor))
        case "right":
            pins.append(chip.trailingAnchor.constraint(equalTo: host.trailingAnchor))
        default:
            pins.append(chip.centerXAnchor.constraint(equalTo: host.centerXAnchor))
        }
        NSLayoutConstraint.activate(pins)
        stack.addArrangedSubview(host)
        if !display.detail.isEmpty {
            stack.addArrangedSubview(detailLabel(display.detail, lines: 1))
        }
    }

    private func addSource(to stack: UIStackView) {
        let heading = type == "codeblock" ? (display.title.isEmpty ? "Code" : display.title) : display.title
        if !heading.isEmpty {
            stack.addArrangedSubview(detailLabel(heading, lines: 1))
        }
        let body = type == "codeblock" ? display.detail : (display.detail.isEmpty ? display.title : display.detail)
        let label = bodyLabel(body.isEmpty ? "Empty" : body, lines: 6)
        label.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        label.accessibilityIdentifier = "card-\(type)-title"
        stack.addArrangedSubview(label)
        if type == "email-cta", !display.accent.isEmpty {
            stack.addArrangedSubview(detailLabel(display.accent, lines: 1))
        }
    }

    private func addHeader(to stack: UIStackView) {
        let picture = RichCardMetrics.previewURL(node, display: display)
        if !picture.isEmpty {
            let photo = photoView(picture, radius: 8)
            photo.accessibilityIdentifier = "card-header-preview"
            photo.heightAnchor.constraint(equalToConstant: 96).isActive = true
            stack.addArrangedSubview(photo)
        }
        stack.addArrangedSubview(titleLabel(display.title))
        if !display.detail.isEmpty {
            stack.addArrangedSubview(detailLabel(display.detail, lines: 2))
        }
    }

    private func addFile(to stack: UIStackView) {
        let name = node.fields["fileName"]?.string ?? display.accent
        stack.addArrangedSubview(titleLabel(display.title.isEmpty ? "File" : display.title))
        let caption = CardEditing.plain(node.fields["fileCaption"]?.string ?? "")
        if !caption.isEmpty {
            let label = detailLabel(caption, lines: 2)
            label.accessibilityIdentifier = "card-file-caption"
            stack.addArrangedSubview(label)
        }
        let bytes = node.fields["fileSize"]?.int ?? 0
        let meta = [name, bytes > 0 ? Self.bytes(bytes) : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        if !meta.isEmpty {
            stack.addArrangedSubview(detailLabel(meta, lines: 2))
        }
    }

    private func addTextPreview(to stack: UIStackView) {
        if type == "product", let source = node.fields["productImageSrc"]?.string, !source.isEmpty {
            let photo = photoView(source, radius: 8)
            photo.accessibilityIdentifier = "card-product-photo"
            photo.heightAnchor.constraint(equalToConstant: 96).isActive = true
            stack.addArrangedSubview(photo)
        }
        if type == "call-to-action", let source = node.fields["imageUrl"]?.string, !source.isEmpty {
            let photo = photoView(source, radius: 8)
            photo.accessibilityIdentifier = "card-call-to-action-image"
            photo.heightAnchor.constraint(equalToConstant: 72).isActive = true
            stack.addArrangedSubview(photo)
        }
        stack.addArrangedSubview(titleLabel(display.title.isEmpty ? type.capitalized : display.title))
        if !display.detail.isEmpty {
            let label = bodyLabel(display.detail, lines: 3)
            stack.addArrangedSubview(label)
        }
        if type == "product", node.fields["productRatingEnabled"] == .bool(true) {
            let filled = min(max(node.fields["productStarRating"]?.int ?? 0, 0), 5)
            let stars = String(repeating: "★", count: filled) + String(repeating: "☆", count: 5 - filled)
            let label = detailLabel(stars, lines: 1)
            label.accessibilityIdentifier = "card-product-stars"
            stack.addArrangedSubview(label)
        }
        if type == "product", let alt = node.fields["productImageAlt"]?.string, !alt.isEmpty {
            let label = detailLabel(alt, lines: 1)
            label.accessibilityIdentifier = "card-product-alt"
            stack.addArrangedSubview(label)
        }
        if ["signup", "product", "call-to-action"].contains(type), !display.accent.isEmpty {
            let label = detailLabel(display.accent, lines: 1)
            if type == "product" { label.accessibilityIdentifier = "card-product-button-label" }
            stack.addArrangedSubview(label)
        }
    }

    private func controlRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .equalSpacing
        row.alignment = .center
        row.heightAnchor.constraint(equalToConstant: 32).isActive = true
        for (symbol, action, label) in controls {
            let button = UIButton(type: .system)
            button.tintColor = Self.accent
            button.accessibilityIdentifier = action == "preview" && type == "embed" ? "card-embed-preview" : "card-\(type)-\(action)"
            button.accessibilityLabel = label
            button.tag = controls.firstIndex { $0.1 == action } ?? 0
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            if action == "edit" {
                button.setTitle("Edit", for: .normal)
                button.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
            } else {
                let configuration = UIImage.SymbolConfiguration(pointSize: 15, weight: .regular)
                button.setImage(UIImage(systemName: symbol, withConfiguration: configuration), for: .normal)
                button.widthAnchor.constraint(equalToConstant: 28).isActive = true
            }
            row.addArrangedSubview(button)
        }
        return row
    }

    @objc private func tapped(_ sender: UIButton) {
        let action = controls[sender.tag].1
        if action == "alt" {
            attachment.showsAlt.toggle()
            galleryAltField.isHidden = !attachment.showsAlt
            galleryAltSave.isHidden = !attachment.showsAlt
            invalidateCardLayout()
            return
        }
        var current: UIView? = self
        while let view = current {
            if let input = view as? EditorTextInput {
                input.bridge?.performCard(action, at: attachment.path)
                return
            }
            current = view.superview
        }
    }

    private func photoView(_ source: String, radius: CGFloat) -> UIImageView {
        let photo = UIImageView()
        photo.backgroundColor = UIColor.black.withAlphaComponent(0.08)
        photo.layer.cornerRadius = radius
        photo.clipsToBounds = true
        photo.contentMode = .scaleAspectFill
        photo.accessibilityValue = source
        photos.append((photo, source))
        return photo
    }

    private func titleLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .headline)
        label.numberOfLines = 2
        label.accessibilityIdentifier = "card-\(type)-title"
        return label
    }

    private func bodyLabel(_ text: String, lines: Int) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .callout)
        label.numberOfLines = lines
        return label
    }

    private func detailLabel(_ text: String, lines: Int) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        label.numberOfLines = lines
        return label
    }

    private func centered(_ text: String) -> UILabel {
        let label = titleLabel(text)
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .caption1)
        return label
    }

    private func hairline() -> UIView {
        let line = UIView()
        line.backgroundColor = UIColor.separator.withAlphaComponent(0.45)
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    private static func bytes(_ value: Int) -> String {
        if value < 1024 { return "\(value) B" }
        if value < 1024 * 1024 { return String(format: "%.0f KB", Double(value) / 1024) }
        return String(format: "%.1f MB", Double(value) / 1024 / 1024)
    }

    private static func background(type: String, accent: String) -> UIColor {
        let surface = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x1C / 255, green: 0x3A / 255, blue: 0x33 / 255, alpha: 1)
                : .secondarySystemBackground
        }
        if type == "call-to-action" {
            switch accent {
            case "none": return surface
            case "white": return .systemBackground
            case "grey": return .systemGray5
            case "green": return .systemGreen.withAlphaComponent(0.18)
            case "yellow": return .systemYellow.withAlphaComponent(0.25)
            case "red": return .systemRed.withAlphaComponent(0.16)
            case "pink": return .systemPink.withAlphaComponent(0.16)
            case "purple": return .systemPurple.withAlphaComponent(0.16)
            case "blue": return .systemBlue.withAlphaComponent(0.16)
            default: return surface
            }
        }
        guard type == "callout" else { return surface }
        switch accent {
        case "grey": return .systemGray5
        case "white": return .systemBackground
        case "green": return .systemGreen.withAlphaComponent(0.18)
        case "yellow": return .systemYellow.withAlphaComponent(0.25)
        case "red": return .systemRed.withAlphaComponent(0.16)
        case "pink": return .systemPink.withAlphaComponent(0.16)
        case "purple": return .systemPurple.withAlphaComponent(0.16)
        case "accent": return .systemOrange.withAlphaComponent(0.2)
        default: return .systemBlue.withAlphaComponent(0.16)
        }
    }
}

final class CardActionBar: UIView {
    var onAction: (String) -> Void = { _ in }

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 390, height: 44))
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 44),
        ])
        for (title, action) in [("Edit", "edit"), ("Width", "width"), ("Visibility", "visibility"), ("Up", "up"), ("Down", "down"), ("Snippet", "snippet"), ("Delete", "delete")] {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.accessibilityIdentifier = "card-\(action)"
            button.addAction(UIAction { [weak self] _ in self?.onAction(action) }, for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
        backgroundColor = .systemBackground
    }

    func apply(_ theme: EditorTheme) {
        backgroundColor = theme.canvasColor
        tintColor = theme.textColor
        for case let button as UIButton in subviews.first?.subviews ?? [] {
            button.tintColor = theme.textColor
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func apply(_ toolbar: CardToolbar) {
        setHidden("edit", !toolbar.canEdit)
        setHidden("width", !toolbar.canWidth)
        setHidden("visibility", !toolbar.canVisibility)
        setHidden("snippet", !toolbar.canSnippet)
    }

    private func setHidden(_ action: String, _ hidden: Bool) {
        (subviews.first?.subviews.first { $0.accessibilityIdentifier == "card-\(action)" })?.isHidden = hidden
    }
}
#endif
