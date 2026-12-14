#if canImport(UIKit)
import AVFoundation
import SwiftUI
import UIKit

enum EmojiShortcodes {
    static let all: [(id: String, native: String)] = [
        ("smile", "😄"),
        ("thumbsup", "👍"),
        ("heart", "❤️"),
        ("fire", "🔥"),
        ("tada", "🎉"),
        ("thinking", "🤔"),
        ("wave", "👋"),
        ("eyes", "👀"),
    ]

    static func matches(_ query: String) -> [(id: String, native: String)] {
        let needle = query.lowercased()
        guard !needle.isEmpty else { return [] }
        return all.filter { $0.id.contains(needle) }
    }

    static func exact(_ query: String) -> String? {
        all.first { $0.id == query.lowercased() }?.native
    }
}

public struct SlowEditor<Header: View>: View {
    @Binding private var document: LexicalDocument
    private var host: EditorHost
    private var plugins: [any EditorPlugin]
    private var theme: EditorTheme
    private var selectText: String?
    private var header: Header
    @State private var session: EditorSession
    @State private var slash = false
    @State private var slashQuery = ""
    @State private var link = false
    @State private var offset: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    @State private var bridge = EditorBridge()
    @State private var editingCard = false
    @State private var imageSource: ImagePick?
    @State private var pickingVideo = false
    @State private var preview: EmbedPreviewModel?
    @State private var loadedSnippets: [EditorSnippet] = []
    @State private var showUnsplash = false
    @State private var showGIFs = false
    @State private var emojiQuery = ""

    private var dropFixture: UIImage? {
        guard let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_PNG"],
              let data = Data(base64Encoded: encoded) else { return nil }
        return UIImage(data: data)
    }

    private var dropVideo: Data? {
        guard let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_MP4"],
              let data = Data(base64Encoded: encoded), !data.isEmpty else { return nil }
        return data
    }

    private var dropAudio: Data? {
        guard let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_MP3"],
              let data = Data(base64Encoded: encoded), !data.isEmpty else { return nil }
        return data
    }

    private var dropFile: Data? {
        guard let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_PDF"],
              let data = Data(base64Encoded: encoded), !data.isEmpty else { return nil }
        return data
    }

    public init(
        document: Binding<LexicalDocument>,
        host: EditorHost = EditorHost(),
        plugins: [any EditorPlugin] = [],
        theme: EditorTheme = .standard,
        selectText: String? = nil,
        @ViewBuilder header: () -> Header
    ) {
        _document = document
        self.host = host
        self.plugins = plugins
        self.theme = theme
        self.selectText = selectText
        self.header = header()
        _session = State(initialValue: EditorSession(document: document.wrappedValue))
    }

    public var body: some View {
        EditorTextView(
            session: $session,
            bridge: bridge,
            host: host,
            theme: theme,
            selectText: selectText,
            topInset: headerHeight,
            onSlash: { slash = true },
            onSlashQuery: { slashQuery = $0 },
            onCloseSlash: { slash = false },
            onLink: { link = true },
            onEditCard: { editingCard = true },
            onPickImage: { source in
                if source == "movie" {
                    pickingVideo = true
                    return
                }
                if source == "paste" {
                    guard let data = UIPasteboard.general.image?.jpegData(compressionQuality: 0.85) else {
                        bridge.cancelImageReplace()
                        return
                    }
                    bridge.beginImageUpload()
                    let uploader = host.uploader
                    Task {
                        let src = try? await uploader?.upload(data: data, filename: "pasted.jpg", mimeType: "image/jpeg").absoluteString
                        bridge.finishImageUpload(src: src)
                    }
                } else {
                    imageSource = ImagePick(rawValue: source)
                }
            },
            onPreview: { preview = EmbedPreviewModel(html: $0.html, title: $0.title) },
            onEmojiQuery: { emojiQuery = $0 },
            onEdit: { document = $0 },
            onScroll: { offset = $0 }
        )
        .onDrop(of: [.image], isTargeted: nil) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else { return }
                DispatchQueue.main.async {
                    UIPasteboard.general.image = image
                    bridge.pickImage("paste")
                }
            }
            return true
        }
        .onChange(of: slash) { _, open in
            guard open else { return }
            let snippets = host.snippets
            Task {
                loadedSnippets = (try? await snippets?.list()) ?? []
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                header
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: HeaderHeightKey.self, value: proxy.size.height)
                        }
                    }
                Spacer(minLength: 0)
            }
            .offset(y: -offset)
        }
        .onPreferenceChange(HeaderHeightKey.self) { headerHeight = $0 }
        .background {
            Text(session.document.accessibilityMarkup)
                .accessibilityIdentifier("editor-state")
                .frame(width: 1, height: 1)
                .opacity(0.01)
        }
        .overlay(alignment: .topTrailing) {
            if let image = dropFixture {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .accessibilityIdentifier("drop-source")
                    .onDrag { NSItemProvider(object: image) }
            } else if dropVideo != nil || dropAudio != nil || dropFile != nil {
                let preview = UIImage(systemName: dropFile != nil ? "doc" : "film") ?? UIImage()
                Image(uiImage: preview)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .accessibilityIdentifier("drop-source")
                    .onDrag { NSItemProvider(object: preview) }
            }
        }
        .onChange(of: session.document) { _, newValue in
            document = newValue
        }
        .onChange(of: document) { _, next in
            guard next != session.document else { return }
            session = EditorSession(document: next)
        }
        .sheet(isPresented: $link) {
            LinkSheet(host: host, url: bridge.linkDraft.url, text: bridge.linkDraft.text) { url, title in
                bridge.applyLink(url, title: title)
            }
        }
        .sheet(isPresented: $editingCard) {
            CardEditorSheet(node: bridge.selectedCardNode() ?? .paragraph()) { values in
                bridge.applyCardFields(values)
            }
        }
        .sheet(isPresented: $pickingVideo) {
            MovieSourcePicker { data, duration, width, height, thumbnail in
                let path = bridge.consumeVideoPath()
                let uploader = host.uploader
                Task {
                    guard let uploader,
                          let node = try? await CardEditing.uploadedVideo(data: data, filename: "clip.mp4", mimeType: "video/mp4", thumbnail: thumbnail, duration: duration, width: width, height: height, using: uploader) else { return }
                    if let path {
                        bridge.replaceCard(node, at: path)
                    } else {
                        bridge.insertCard(node)
                    }
                }
            }
        }
        .sheet(item: $imageSource) { source in
            ImageSourcePicker(source: source) { data in
                let poster = bridge.takePosterPath()
                let gallery = bridge.takeGalleryPath()
                if poster == nil, gallery == nil { bridge.beginImageUpload() }
                let uploader = host.uploader
                Task {
                    let image = UIImage(data: data)
                    let src = try? await uploader?.upload(data: data, filename: "photo.jpg", mimeType: "image/jpeg").absoluteString
                    if let poster {
                        bridge.setCustomThumbnail(src, at: poster)
                    } else if let gallery {
                        let width = Int(image?.size.width ?? 0)
                        let height = Int(image?.size.height ?? 0)
                        bridge.appendGalleryImage(src, at: gallery, width: width, height: height)
                    } else {
                        bridge.finishImageUpload(src: src)
                    }
                }
            }
        }
        .sheet(item: $preview) { item in
            EmbedPreview(html: item.html, title: item.title)
        }
        .sheet(isPresented: $slash, onDismiss: { bridge.stopSlash() }) {
            InsertMenu(query: slashQuery, snippets: loadedSnippets, showsUnsplash: host.unsplash != nil, showsGIFs: host.gifs != nil, siteTitle: host.siteTitle, siteDescription: host.siteDescription) { kind in
                apply(kind)
            } card: { node in
                bridge.insertCard(node)
                slash = false
                if node.type == "bookmark" || node.type == "embed" {
                    let url = node.fields["url"]?.string ?? ""
                    if url.isEmpty {
                        DispatchQueue.main.async {
                            bridge.focusCard(of: node.type)
                            editingCard = true
                        }
                    } else if node.type == "bookmark" {
                        bridge.fetchBookmark(url)
                    } else {
                        bridge.fetchEmbed(url)
                    }
                }
            } snippet: { snippet in
                bridge.insertLexical(snippet.lexical)
                slash = false
            } unsplash: {
                slash = false
                showUnsplash = true
            } gif: {
                slash = false
                showGIFs = true
            }
        }
        .sheet(isPresented: $showUnsplash) {
            if let search = host.unsplash {
                UnsplashPicker(search: search) { photo in
                    let uploader = host.uploader
                    Task {
                        guard let uploader, let bytes = try? await search.download(photo) else { return }
                        let filename = photo.id.isEmpty ? "unsplash.jpg" : "\(photo.id).jpg"
                        guard let src = try? await uploader.upload(data: bytes, filename: filename, mimeType: "image/jpeg").absoluteString else { return }
                        var node = CardEditing.imageNode(src: src, caption: "Photo by \(photo.photographer) on Unsplash")
                        node.fields["unsplashId"] = .string(photo.id)
                        bridge.insertCard(node)
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            let matches = EmojiShortcodes.matches(emojiQuery)
            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(matches, id: \.id) { item in
                        Button("\(item.native)  \(item.id)") {
                            bridge.acceptEmoji(item.native)
                            emojiQuery = ""
                        }
                        .accessibilityIdentifier("emoji-option-\(item.id)")
                    }
                }
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .padding(.top, headerHeight + 8)
                .padding(.leading, 16)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("emoji-menu")
            }
        }
        .sheet(isPresented: $showGIFs) {
            if let search = host.gifs {
                GIFPicker(search: search) { gif in
                    bridge.insertCard(CardEditing.imageNode(src: gif.url, alt: gif.title))
                }
            }
        }
    }

    private func apply(_ kind: BlockKind) {
        bridge.setBlock(kind)
        slash = false
    }
}

public extension SlowEditor where Header == EmptyView {
    init(document: Binding<LexicalDocument>, host: EditorHost = EditorHost(), theme: EditorTheme = .standard, selectText: String? = nil) {
        self.init(document: document, host: host, theme: theme, selectText: selectText, header: { EmptyView() })
    }

    init(document: Binding<LexicalDocument>, plugins: [any EditorPlugin] = [], theme: EditorTheme = .standard, selectText: String? = nil) {
        self.init(document: document, plugins: plugins, theme: theme, selectText: selectText, header: { EmptyView() })
    }
}

private struct HeaderHeightKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct PluginRow: Identifiable {
    var id: String
    var title: String
}

private struct InsertMenu: View {
    var query: String
    var snippets: [EditorSnippet] = []
    var showsUnsplash = false
    var showsGIFs = false
    var siteTitle = ""
    var siteDescription = ""
    var onBlock: (BlockKind) -> Void
    var card: (LexicalNode) -> Void
    var snippet: (EditorSnippet) -> Void = { _ in }
    var unsplash: () -> Void = {}
    var gif: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    private var filter: String { typed.isEmpty ? query : typed }

    var body: some View {
        NavigationStack {
            List {
                if matches("Heading") {
                    Button("Heading") { onBlock(.heading("h2")); dismiss() }
                        .accessibilityIdentifier("insert-heading")
                }
                if matches("Quote") { Button("Quote") { onBlock(.quote); dismiss() } }
                if matches("Bulleted") { Button("Bulleted list") { onBlock(.bulletList); dismiss() } }
                if matches("Numbered") { Button("Numbered list") { onBlock(.numberedList); dismiss() } }
                if showsUnsplash, matches("Unsplash") {
                    Button("Unsplash") { unsplash() }
                        .accessibilityIdentifier("insert-unsplash")
                }
                if showsGIFs, matches("GIF") {
                    Button("GIF") { gif() }
                        .accessibilityIdentifier("insert-gif")
                }
                if !snippets.isEmpty {
                    Section("Snippets") {
                        ForEach(snippets.filter { matches($0.name) }) { item in
                            Button(item.name) { snippet(item) }
                                .accessibilityIdentifier("insert-snippet-\(item.id)")
                        }
                    }
                }
                ForEach(sections, id: \.self) { section in
                    Section(section) {
                        if section == "Embeds", matches("YouTube"), let definition = CardRegistry.definition(for: "embed") {
                            Button("YouTube") {
                                card(inserted(definition))
                                dismiss()
                            }
                            .accessibilityIdentifier("insert-youtube")
                        }
                        if section == "Embeds", showsX, let definition = CardRegistry.definition(for: "embed") {
                            Button("X") {
                                card(inserted(definition))
                                dismiss()
                            }
                            .accessibilityIdentifier("insert-x")
                        }
                        ForEach(cards(in: section), id: \.type) { definition in
                            Button(definition.title) {
                                card(inserted(definition))
                                dismiss()
                            }
                            .accessibilityIdentifier("insert-\(definition.type)")
                        }
                    }
                }
            }
            .searchable(text: $typed, prompt: "Filter")
            .navigationTitle("Insert")
        }
    }

    private var sections: [String] {
        var names = Set(cards(in: nil).map(\.section))
        if matches("YouTube") || showsX { names.insert("Embeds") }
        return names.sorted()
    }

    private let slashAliases = [
        "horizontalrule": ["hr", "horizontal rule"],
        "paywall": ["paywall"],
        "call-to-action": ["cta", "call to action"],
    ]

    private func cards(in section: String?) -> [CardDefinition] {
        CardRegistry.cards.filter { card in
            (section == nil || card.section == section) && cardMatches(card)
        }
    }

    private func cardMatches(_ card: CardDefinition) -> Bool {
        if card.type == "image", EditorBridge.slashImageURL(filter) != nil { return true }
        if card.type == "bookmark", EditorBridge.slashBookmarkURL(filter) != nil { return true }
        if matches(card.title) { return true }
        guard !filter.isEmpty else { return false }
        return slashAliases[card.type, default: []].contains { $0.localizedCaseInsensitiveContains(filter) }
    }

    private func inserted(_ definition: CardDefinition) -> LexicalNode {
        var node = definition.node
        if definition.type == "image", let url = EditorBridge.slashImageURL(filter) {
            node.fields["src"] = .string(url)
        }
        if definition.type == "bookmark", let url = EditorBridge.slashBookmarkURL(filter) {
            node.fields["url"] = .string(url)
        }
        if definition.type == "embed", let url = EditorBridge.slashYouTubeURL(filter) ?? EditorBridge.slashXURL(filter) {
            node.fields["url"] = .string(url)
        }
        if definition.type == "signup" {
            let title = siteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty {
                node.fields["header"] = .string("Sign up for \(title)")
            }
            let description = siteDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            if !description.isEmpty {
                node.fields["subheader"] = .string(description)
            }
            node.fields["disclaimer"] = .string("No spam. Unsubscribe anytime.")
            node.fields["buttonText"] = .string("Subscribe")
            node.fields["layout"] = .string("wide")
            node.fields["alignment"] = .string("left")
        }
        return node
    }

    private var showsX: Bool {
        let value = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.isEmpty || value == "x" || value.hasPrefix("x ") || value.hasPrefix("/x") || value.contains("twitter") { return true }
        return EditorBridge.slashXURL(filter) != nil
    }

    private func matches(_ title: String) -> Bool {
        if title.caseInsensitiveCompare("YouTube") == .orderedSame, filter.lowercased().hasPrefix("youtube") { return true }
        return filter.isEmpty || title.localizedCaseInsensitiveContains(filter)
    }
}

struct EditorTextView: UIViewRepresentable {
    @Binding var session: EditorSession
    var bridge: EditorBridge
    var host: EditorHost
    var theme: EditorTheme
    var selectText: String?
    var topInset: CGFloat
    var onSlash: () -> Void
    var onSlashQuery: (String) -> Void
    var onCloseSlash: () -> Void = {}
    var onLink: () -> Void
    var onEditCard: () -> Void
    var onPickImage: (String) -> Void
    var onPreview: (EmbedPreviewModel) -> Void
    var onEmojiQuery: (String) -> Void
    var onEdit: (LexicalDocument) -> Void
    var onScroll: (CGFloat) -> Void

    func makeCoordinator() -> EditorBridge { bridge }

    private var bodyInset: CGFloat { topInset > 320 ? 12 : 12 + topInset }

    private func wire(_ bridge: EditorBridge) {
        let embedder = host.embedder
        bridge.onPasteURL = { url in
            Task {
                switch await URLPaste.resolve(url: url, replacingSelection: false, using: embedder) {
                case .card(let node):
                    bridge.insertCard(node)
                case .link(let url):
                    bridge.insertTextLink(url)
                }
            }
        }
    }

    func makeUIView(context: Context) -> UITextView {
        if UIPasteboard.general.image == nil,
           let encoded = ProcessInfo.processInfo.environment["SLOWPOST_PASTE_PNG"],
           let data = Data(base64Encoded: encoded),
           let image = UIImage(data: data) {
            UIPasteboard.general.image = image
        }
        let textView = EditorTextInput()
        textView.bridge = context.coordinator
        textView.delegate = context.coordinator
        textView.accessibilityIdentifier = "slow-editor"
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.smartInsertDeleteType = .no
        textView.backgroundColor = .clear
        textView.adjustsFontForContentSizeCategory = true
        textView.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: EditorTextInput, _: UITraitCollection) in
            view.bridge?.refreshAppearance()
        }
        textView.textContainerInset = UIEdgeInsets(top: bodyInset, left: 16, bottom: 24, right: 16)
        textView.addInteraction(UIDropInteraction(delegate: textView))
        textView.textDropDelegate = textView
        context.coordinator.textView = textView
        context.coordinator.theme = theme
        context.coordinator.host = host
        wire(context.coordinator)
        context.coordinator.bind(session: { session }, replace: { next in
            session = next
            onEdit(next.document)
        }, slash: onSlash, slashQuery: onSlashQuery, closeSlash: onCloseSlash, link: onLink, editCard: onEditCard, pickImage: onPickImage, preview: onPreview, emoji: onEmojiQuery, scroll: onScroll)
        context.coordinator.installBar(on: textView)
        context.coordinator.pendingSelection = selectText
        context.coordinator.renderFull(session)
        context.coordinator.applyPendingSelection()
        textView.textLayoutManager?.delegate = context.coordinator.layoutDelegate
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        textView.textContainerInset = UIEdgeInsets(top: bodyInset, left: 16, bottom: 24, right: 16)
        let previousFont = context.coordinator.theme.bodyFont
        context.coordinator.theme = theme
        if previousFont.fontName != theme.bodyFont.fontName || previousFont.pointSize != theme.bodyFont.pointSize {
            context.coordinator.refreshAppearance()
        }
        context.coordinator.host = host
        wire(context.coordinator)
        context.coordinator.bind(session: { session }, replace: { next in
            session = next
            onEdit(next.document)
        }, slash: onSlash, slashQuery: onSlashQuery, closeSlash: onCloseSlash, link: onLink, editCard: onEditCard, pickImage: onPickImage, preview: onPreview, emoji: onEmojiQuery, scroll: onScroll)
        context.coordinator.pendingSelection = selectText
        if context.coordinator.consumeLocalEdit() { return }
        context.coordinator.renderIfNeeded(session)
        context.coordinator.applyPendingSelection()
        textView.textLayoutManager?.delegate = context.coordinator.layoutDelegate
    }
}

final class EditorBridge: NSObject, UITextViewDelegate {
    weak var textView: UITextView?
    var theme = EditorTheme.standard {
        didSet { applyChrome() }
    }
    var sessionBox: () -> EditorSession = { EditorSession(document: LexicalDocument()) }
    var replaceSession: (EditorSession) -> Void = { _ in }
    var onSlash: () -> Void = {}
    var onSlashQuery: (String) -> Void = { _ in }
    var onCloseSlash: () -> Void = {}
    var host = EditorHost()
    var onLink: () -> Void = {}
    var onEditCard: () -> Void = {}
    var onPickImage: (String) -> Void = { _ in }
    var onPickAudio: () -> Void = { }
    var onPreview: (EmbedPreviewModel) -> Void = { _ in }
    var onEmojiQuery: (String) -> Void = { _ in }
    var onPasteURL: ((String) -> Void)?
    private var captureSlash = false
    private var uploading = false
    private var uploadPath: [Int]?
    private var galleryPath: [Int]?
    private var replacingImage: [Int]?
    private var videoPath: [Int]?
    private var audioPath: [Int]?
    private var posterPath: [Int]?
    private var slashQuery = ""
    var onScroll: (CGFloat) -> Void = { _ in }
    private let bar = FormatBar()
    private let cardBar = CardActionBar()
    let layoutDelegate = EditorLayoutDelegate()
    var lastRenderedCount = 0
    private var updating = false
    private var localEdit = false
    private var renderedDocument = LexicalDocument()
    private var idle: Timer?
    private var lastCaret = 0
    var pendingSelection: String?
    private var appliedSelection = false

    func applyPendingSelection() {
        guard !appliedSelection, let word = pendingSelection, !word.isEmpty, let textView else { return }
        let after = word.hasPrefix("after:")
        let needle = after ? String(word.dropFirst("after:".count)) : word
        let found = ((textView.text ?? "") as NSString).range(of: needle)
        guard found.location != NSNotFound else { return }
        let range = after ? NSRange(location: found.location + found.length, length: 0) : found
        textView.becomeFirstResponder()
        textView.selectedRange = range
        if textView.selectedRange == range {
            appliedSelection = true
            return
        }
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, !self.appliedSelection else { return }
            textView.becomeFirstResponder()
            textView.selectedRange = range
            if textView.selectedRange == range {
                self.appliedSelection = true
            }
        }
    }

    func bind(
        session: @escaping () -> EditorSession,
        replace: @escaping (EditorSession) -> Void,
        slash: @escaping () -> Void,
        slashQuery: @escaping (String) -> Void = { _ in },
        closeSlash: @escaping () -> Void = {},
        link: @escaping () -> Void,
        editCard: @escaping () -> Void = {},
        pickImage: @escaping (String) -> Void = { _ in },
        preview: @escaping (EmbedPreviewModel) -> Void = { _ in },
        emoji: @escaping (String) -> Void = { _ in },
        scroll: @escaping (CGFloat) -> Void
    ) {
        sessionBox = session
        replaceSession = { next in
            self.localEdit = true
            replace(next)
        }
        onSlash = slash
        onSlashQuery = slashQuery
        onCloseSlash = closeSlash
        onLink = link
        onEditCard = editCard
        onPickImage = pickImage
        onPreview = preview
        onEmojiQuery = emoji
        onScroll = scroll
    }

    func stopSlash() {
        captureSlash = false
        slashQuery = ""
    }

    static func slashImageURL(_ query: String) -> String? {
        var trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") { trimmed.removeFirst() }
        if trimmed.lowercased().hasPrefix("image ") {
            trimmed = String(trimmed.dropFirst("image ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else { return nil }
        return trimmed.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    static func slashBookmarkURL(_ query: String) -> String? {
        var trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") { trimmed.removeFirst() }
        guard trimmed.lowercased().hasPrefix("bookmark ") else { return nil }
        trimmed = String(trimmed.dropFirst("bookmark ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else { return nil }
        return trimmed.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    static func slashYouTubeURL(_ query: String) -> String? {
        var trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") { trimmed.removeFirst() }
        guard trimmed.lowercased().hasPrefix("youtube ") else { return nil }
        trimmed = String(trimmed.dropFirst("youtube ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else { return nil }
        return trimmed.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    static func slashXURL(_ query: String) -> String? {
        var trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") { trimmed.removeFirst() }
        let lower = trimmed.lowercased()
        let command = lower.hasPrefix("twitter ") ? "twitter " : (lower.hasPrefix("x ") ? "x " : nil)
        guard let command else { return nil }
        trimmed = String(trimmed.dropFirst(command.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else { return nil }
        return trimmed.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    func installBar(on textView: UITextView) {
        bar.onAction = { [weak self] action in self?.perform(action) }
        cardBar.onAction = { [weak self] action in self?.performCard(action) }
        applyChrome()
        textView.inputAccessoryView = bar
    }

    private func applyChrome() {
        bar.apply(theme)
        cardBar.apply(theme)
    }

    func refreshAppearance() {
        applyChrome()
        guard let textView else { return }
        let selection = textView.selectedRange
        renderFull(sessionBox())
        let length = (textView.text ?? "").utf16.count
        if selection.location != NSNotFound,
           selection.location <= length,
           selection.length <= length - selection.location {
            textView.selectedRange = selection
        }
    }

    func consumeLocalEdit() -> Bool {
        let value = localEdit
        localEdit = false
        return value
    }

    func boldWord() { toggle(.bold) }
    func italicWord() { toggle(.italic) }

    func perform(_ action: FormatAction) {
        switch action {
        case .undo:
            var session = sessionBox()
            session.undo()
            commit(session)
            renderFull(session)
        case .redo:
            var session = sessionBox()
            session.redo()
            commit(session)
            renderFull(session)
        case .bold: toggle(.bold)
        case .italic: toggle(.italic)
        case .h2: applyHeading(2)
        case .h3: applyHeading(3)
        case .heading: cycleHeading()
        case .quote: cycleQuote()
        case .bullet: setBlock(.bulletList)
        case .numbered: setBlock(.numberedList)
        case .outdent: indent(by: -1)
        case .indent: indent(by: 1)
        case .link: beginLink()
        case .strikethrough: toggle(.strikethrough)
        case .code: toggle(.code)
        case .highlight: toggle(.highlight)
        case .underline: toggle(.underline)
        case .insert: onSlash()
        case .keyboard: textView?.resignFirstResponder()
        }
        refreshBar()
    }

    func applyHeading(_ level: Int) {
        let offset = caretOffset(in: sessionBox())
        let point = EditorProjection.project(sessionBox().document).point(at: offset)
        let path = blockPath(in: sessionBox(), point: point)
        let node = sessionBox().document.node(at: path)
        let tag = "h\(level)"
        let active = node?.isHeading == true && node?.fields["tag"]?.string == tag
        mutate { next in
            next.setBlockType(active ? .paragraph : .heading(tag), at: path)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    func insertSoftBreak() {
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            session.insertLineBreak(at: offset)
        }
    }

    func beginLink() {
        var range = selectedRange()
        if range.isEmpty, !anchoredSelection.isEmpty {
            range = anchoredSelection
        }
        let projection = EditorProjection.project(sessionBox().document)
        if let hit = linkRun(overlapping: range, in: projection) {
            let shown = range.isEmpty ? hit.range : range
            linkRange = shown
            linkDraft = LinkDraft(url: hit.url, text: substring(projection.text, shown))
        } else {
            linkRange = range
            linkDraft = LinkDraft(url: "", text: substring(projection.text, range))
        }
        onLink()
    }

    func linkURL() -> String? {
        linkDraft.url.isEmpty ? nil : linkDraft.url
    }

    func applyLink(_ url: String?, title: String?) {
        if atBookmark {
            atBookmark = false
            guard let url else { return }
            var node = CardRegistry.node(for: "bookmark")!
            node.fields["url"] = .string(url)
            node.fields["caption"] = .string("")
            node.fields["metadata"] = .object([
                "icon": .string(""),
                "title": .string(""),
                "description": .string(""),
                "author": .string(""),
                "publisher": .string(""),
                "thumbnail": .string(""),
            ])
            node.fields["visibility"] = .object([
                "web": .object([
                    "nonMember": .bool(true),
                    "memberSegment": .string("status:free,status:-free"),
                ]),
                "email": .object([
                    "memberSegment": .string("status:free,status:-free"),
                ]),
            ])
            let offset = linkRange.lowerBound
            mutate { session in
                session.insertCard(node, atOffset: offset)
            }
            return
        }
        var range = linkRange
        if let url, let title, !title.isEmpty {
            let current = substring(EditorProjection.project(sessionBox().document).text, range)
            if current != title {
                mutate { session in
                    _ = session.replaceText(in: range, with: title)
                    let end = range.lowerBound + title.count
                    return session.setLink(url, in: range.lowerBound..<end, rel: range.isEmpty ? nil : "noreferrer")
                }
                return
            }
        }
        if url == nil, range.isEmpty {
            let projection = EditorProjection.project(sessionBox().document)
            if let run = projection.runs.first(where: { run in
                guard case .text(_, _, let link, _) = run.kind, link != nil else { return false }
                return run.range.contains(range.lowerBound) || run.range.upperBound == range.lowerBound
            }) {
                range = run.range
            }
        }
        mutate { session in
            if let url, range.isEmpty, let title, !title.isEmpty {
                _ = session.insertText(title, at: range.lowerBound)
                let end = range.lowerBound + title.count
                return session.setLink(url, in: range.lowerBound..<end)
            }
            return session.setLink(url, in: range)
        }
    }

    private var linkRange: Range<Int> = 0..<0
    private var atBookmark = false
    private var pendingEmoji: Range<Int>?
    private var anchoredSelection: Range<Int> = 0..<0
    var linkDraft = LinkDraft()

    private func linkRun(overlapping range: Range<Int>, in projection: EditorProjection) -> (url: String, range: Range<Int>)? {
        for run in projection.runs {
            guard case .text(_, _, let link?, _) = run.kind else { continue }
            let touches = range.isEmpty
                ? (run.range.contains(range.lowerBound) || run.range.upperBound == range.lowerBound)
                : run.range.overlaps(range) || run.range.contains(range.lowerBound)
            if touches { return (link, run.range) }
        }
        return nil
    }

    private func headingLabel(type: String?, tag: String?) -> String {
        guard type == "heading" || type == "extended-heading" else { return "P" }
        switch tag {
        case "h1": return "H1"
        case "h2": return "H2"
        case "h3": return "H3"
        case "h4": return "H4"
        case "h5": return "H5"
        case "h6": return "H6"
        default: return "P"
        }
    }

    private func cycleHeading() {
        let session = sessionBox()
        let offset = caretOffset(in: session)
        let point = EditorProjection.project(session.document).point(at: offset)
        let path = blockPath(in: session, point: point)
        let node = session.document.node(at: path)
        let next: BlockKind
        if node?.isHeading == true {
            switch node?.fields["tag"]?.string {
            case "h1": next = .heading("h2")
            case "h2": next = .heading("h3")
            case "h3": next = .heading("h4")
            default: next = .paragraph
            }
        } else {
            next = .heading("h1")
        }
        mutate { session in
            session.setBlockType(next, at: path)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    private func cycleQuote() {
        let session = sessionBox()
        let offset = caretOffset(in: session)
        let point = EditorProjection.project(session.document).point(at: offset)
        let path = blockPath(in: session, point: point)
        mutate { next in
            next.cycleQuote(at: path)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    private func indent(by delta: Int) {
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            delta > 0 ? session.indent(at: offset) : session.outdent(at: offset)
        }
    }

    private func selectedRange() -> Range<Int> {
        let text = EditorProjection.project(sessionBox().document).text
        let selected = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        let start = characterOffset(selected.location, in: text)
        let end = characterOffset(selected.location + selected.length, in: text)
        return start..<end
    }

    private func refreshBar() {
        let session = sessionBox()
        let offset = caretOffset(in: session)
        let projection = EditorProjection.project(session.document)
        var bits = session.typingFormat?.rawValue ?? 0
        var linked = false
        if session.typingFormat != nil {
            for run in projection.runs {
                guard case .text(_, _, let link, _) = run.kind else { continue }
                if run.range.contains(offset) || run.range.upperBound == offset {
                    linked = link != nil
                }
            }
        } else {
        for run in projection.runs {
            guard case .text(_, let format, let link, _) = run.kind else { continue }
            if run.range.contains(offset) || run.range.upperBound == offset {
                bits = format
                linked = link != nil
            }
        }
        }
        bar.setActive(.bold, bits & TextFormat.bold.rawValue != 0)
        bar.setActive(.italic, bits & TextFormat.italic.rawValue != 0)
        bar.setActive(.strikethrough, bits & TextFormat.strikethrough.rawValue != 0)
        bar.setActive(.code, bits & TextFormat.code.rawValue != 0)
        bar.setActive(.highlight, bits & TextFormat.highlight.rawValue != 0)
        bar.setActive(.link, linked)
        let selected = selectedRange()
        if !selected.isEmpty { anchoredSelection = selected }
        let point = projection.point(at: min(offset, projection.text.count))
        let block = blockPath(in: session, point: point)
        let node = session.document.node(at: block)
        let tag = node?.fields["tag"]?.string
        let heading = node?.isHeading == true
        bar.setActive(.h2, heading && tag == "h2")
        bar.setActive(.h3, heading && tag == "h3")
        bar.setHeading(headingLabel(type: node?.type, tag: tag))
        bar.setActive(.quote, node?.isQuote == true || node?.type == "aside")
        let list = node?.type == "listitem" ? session.document.node(at: Array(block.dropLast())) : nil
        bar.setActive(.bullet, list?.fields["listType"]?.string == "bullet")
        bar.setActive(.numbered, list?.fields["listType"]?.string == "number")
        if let attachment = attachment(at: offset, in: projection) {
            cardBar.apply(CardToolbar.controls(for: attachment.type))
            if textView?.inputAccessoryView !== cardBar {
                textView?.inputAccessoryView = cardBar
                textView?.reloadInputViews()
            }
        } else if textView?.inputAccessoryView !== bar {
            textView?.inputAccessoryView = bar
            textView?.reloadInputViews()
        }
    }

    func performCard(_ action: String, at path: [Int]) {
        let projection = EditorProjection.project(sessionBox().document)
        let offset = projection.offset(of: EditorPoint(path: path, offset: 0))
        switch action {
        case "delete":
            mutate { $0.deleteCard(at: offset) }
        case "width":
            cycleField("cardWidth", values: ["regular", "wide", "full"], path: path)
        case "align":
            let alignment = sessionBox().document.node(at: path)?.type == "call-to-action" ? ["center", "left"] : ["center", "left", "right"]
            cycleField("alignment", values: alignment, path: path)
        case "color":
            cycleField("backgroundColor", values: CardEditing.calloutColors, path: path)
        case "style":
            cycleField("style", values: ["dark", "light", "image"], path: path)
        case "poster", "thumbnail", "image":
            posterPath = path
            onPickImage("library")
        case "file":
            if sessionBox().document.node(at: path)?.type == "file" {
                if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_FILE_PDF"],
                   let data = Data(base64Encoded: encoded), !data.isEmpty {
                    receiveFile(data, replacing: path)
                }
                return
            }
            audioPath = path
            if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_AUDIO_MP3"],
               let data = Data(base64Encoded: encoded), !data.isEmpty {
                receiveAudio(data, replacing: path)
                return
            }
            onPickAudio()
        case "movie":
            videoPath = path
            onPickImage("movie")
        case "loop":
            mutate { session in
                guard let node = session.document.node(at: path) else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                let loop = node.fields["loop"] == .bool(true)
                session.updateCard(at: path, CardEditing.settingLoop(!loop, on: node))
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        case "rating":
            mutate { session in
                guard let node = session.document.node(at: path) else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                let on = node.fields["productRatingEnabled"] == .bool(true) && node.fields["productStarRating"]?.int == 3
                var updated = CardRegistry.editing(node, key: "productRatingEnabled", value: .bool(!on))
                if !on {
                    updated = CardRegistry.editing(updated, key: "productStarRating", value: .int(3))
                }
                session.updateCard(at: path, updated)
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        case "buy":
            mutate { session in
                guard let node = session.document.node(at: path) else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                let shown = node.fields["productButtonEnabled"] == .bool(true)
                session.updateCard(at: path, CardRegistry.editing(node, key: "productButtonEnabled", value: .bool(!shown)))
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        case "edit":
            selectCard(at: offset)
            onEditCard()
        case "layout":
            cycleField("layout", values: ["minimal", "immersive"], path: path)
        case "showButton":
            mutate { session in
                guard let node = session.document.node(at: path) else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                let shown = node.fields["showButton"] != .bool(false)
                session.updateCard(at: path, CardRegistry.editing(node, key: "showButton", value: .bool(!shown)))
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        case "sponsor":
            mutate { session in
                guard let node = session.document.node(at: path) else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                let shown = node.fields["hasSponsorLabel"] == .bool(true)
                var updated = CardRegistry.editing(node, key: "hasSponsorLabel", value: .bool(!shown))
                if !shown, (updated.fields["sponsorLabel"]?.string ?? "").isEmpty {
                    updated = CardRegistry.editing(updated, key: "sponsorLabel", value: .string("SPONSORED"))
                }
                session.updateCard(at: path, updated)
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        case "linkColor":
            cycleField("linkColor", values: ["text", "accent"], path: path)
        case "background":
            cycleField("backgroundColor", values: ["none", "white", "grey", "blue", "green", "yellow", "red", "pink", "purple"], path: path)
        case "dividers":
            mutate { session in
                guard let node = session.document.node(at: path) else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                let shown = node.fields["showDividers"] != .bool(false)
                session.updateCard(at: path, CardRegistry.editing(node, key: "showDividers", value: .bool(!shown)))
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        case "add":
            galleryPath = path
            onPickImage("library")
        case "preview":
            selectCard(at: offset)
            previewSelectedEmbed()
        default:
            performCard(action)
        }
    }

    func focusCard(of type: String) {
        let children = sessionBox().document.root.children
        guard let index = children.lastIndex(where: { $0.type == type }) else { return }
        let offset = EditorProjection.project(sessionBox().document).offset(of: EditorPoint(path: [index], offset: 0))
        selectCard(at: offset)
    }

    private func selectCard(at offset: Int) {
        guard let textView else { return }
        let text = EditorProjection.project(sessionBox().document).text
        let location = utf16Location(offset, in: text)
        updating = true
        textView.selectedRange = NSRange(location: min(location, text.utf16.count), length: 0)
        lastCaret = textView.selectedRange.location
        updating = false
    }

    func performCard(_ action: String) {
        let session = sessionBox()
        let offset = caretOffset(in: session)
        let projection = EditorProjection.project(session.document)
        guard let attachment = attachment(at: offset, in: projection) else { return }
        switch action {
        case "delete":
            mutate { $0.deleteCard(at: offset) }
        case "up":
            mutate { $0.moveBlock(at: offset, by: -1) }
        case "down":
            mutate { $0.moveBlock(at: offset, by: 1) }
        case "width":
            cycleField("cardWidth", values: ["regular", "wide", "full"], path: attachment.path)
        case "visibility":
            cycleField("visibility", values: ["public", "members", "paid"], path: attachment.path)
        case "edit":
            onEditCard()
        default:
            break
        }
    }

    func selectedCardNode() -> LexicalNode? {
        guard let selected = selectedCard() else { return nil }
        return selected.node
    }

    func applyCardFields(_ values: [String: String], path: [Int]? = nil) {
        let resolved = path ?? selectedCard()?.path
        guard let resolved, let node = sessionBox().document.node(at: resolved) else { return }
        let previousURL = node.fields["url"]?.string ?? ""
        let updated = CardEditing.applying(values, to: node)
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            session.updateCard(at: resolved, updated)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
        guard let url = values["url"], !url.isEmpty else { return }
        if node.type == "bookmark" {
            let title = metadataTitle(node)
            guard url != previousURL || title.isEmpty else { return }
            fetchBookmark(url, at: resolved)
        } else if node.type == "embed" {
            let html = node.fields["html"]?.string ?? ""
            guard url != previousURL || html.isEmpty else { return }
            fetchEmbed(url, at: resolved)
        }
    }

    func fetchEmbed(_ url: String, at path: [Int]? = nil) {
        let cardPath = path ?? sessionBox().document.root.children.lastIndex(where: { node in
            node.type == "embed" && node.fields["url"]?.string == url
        }).map { [$0] }
        guard let cardPath, let node = sessionBox().document.node(at: cardPath) else { return }
        let html = node.fields["html"]?.string ?? ""
        guard html.isEmpty else { return }
        let embedder = host.embedder
        Task {
            guard let embedder else { return }
            guard let embed = try? await embedder.oembed(url: url, type: "embed"), !embed.html.isEmpty else { return }
            DispatchQueue.main.async {
                self.fillEmbed(embed, at: cardPath, url: url)
            }
        }
    }

    func fetchBookmark(_ url: String, at path: [Int]? = nil) {
        let cardPath = path ?? sessionBox().document.root.children.lastIndex(where: { node in
            node.type == "bookmark" && node.fields["url"]?.string == url
        }).map { [$0] }
        guard let cardPath, let node = sessionBox().document.node(at: cardPath), metadataTitle(node).isEmpty else { return }
        let embedder = host.embedder
        Task {
            guard let embedder else { return }
            guard let embed = try? await embedder.oembed(url: url, type: "bookmark"), !embed.url.isEmpty else { return }
            DispatchQueue.main.async {
                self.fillBookmark(embed, at: cardPath, url: url)
            }
        }
    }

    private func metadataTitle(_ node: LexicalNode) -> String {
        guard case .object(let metadata) = node.fields["metadata"] else { return "" }
        return metadata["title"]?.string ?? ""
    }

    private func fillBookmark(_ embed: EditorEmbed, at path: [Int], url: String) {
        guard let current = sessionBox().document.node(at: path),
              current.type == "bookmark",
              current.fields["url"]?.string == url else { return }
        var filled = CardEditing.bookmark(from: embed, caption: current.fields["caption"]?.string ?? "")
        if let visibility = current.fields["visibility"] {
            filled.fields["visibility"] = visibility
        }
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            session.updateCard(at: path, filled)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    private func fillEmbed(_ embed: EditorEmbed, at path: [Int], url: String) {
        guard let current = sessionBox().document.node(at: path),
              current.type == "embed",
              current.fields["url"]?.string == url else { return }
        var pinned = embed
        pinned.url = url
        var filled = CardEditing.embedCard(from: pinned, caption: current.fields["caption"]?.string ?? "")
        if let visibility = current.fields["visibility"] {
            filled.fields["visibility"] = visibility
        }
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            session.updateCard(at: path, filled)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    func pickImage(_ source: String) {
        onPickImage(source)
    }

    func pickImage(_ source: String, replacing path: [Int]) {
        replacingImage = path
        onPickImage(source)
    }

    func cancelImageReplace() {
        replacingImage = nil
    }

    func takeGalleryPath() -> [Int]? {
        let path = galleryPath
        galleryPath = nil
        return path
    }

    func mergeImageCards(source: [Int], onto target: [Int]) {
        guard let sourceIndex = source.first, let targetIndex = target.first else { return }
        DispatchQueue.main.async {
            let offset = self.caretOffset(in: self.sessionBox())
            self.mutate { session in
                session.mergeImages(source: sourceIndex, onto: targetIndex)
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        }
    }

    func setGalleryImageAlt(_ alt: String, index: Int = 0, at path: [Int]) {
        DispatchQueue.main.async {
            let offset = self.caretOffset(in: self.sessionBox())
            self.mutate { session in
                let unchanged = EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                guard var node = session.document.node(at: path), node.type == "gallery",
                      case .array(var images) = node.fields["images"],
                      images.indices.contains(index),
                      case .object(var fields) = images[index] else { return unchanged }
                fields["alt"] = .string(alt)
                images[index] = .object(fields)
                node.fields["images"] = .array(images)
                session.updateCard(at: path, node)
                return unchanged
            }
        }
    }

    func moveGalleryImage(from: Int, to: Int, at path: [Int]) {
        DispatchQueue.main.async {
            let offset = self.caretOffset(in: self.sessionBox())
            self.mutate { session in
                let unchanged = EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                guard var node = session.document.node(at: path), node.type == "gallery",
                      case .array(var images) = node.fields["images"],
                      images.indices.contains(from), images.indices.contains(to), from != to else { return unchanged }
                let image = images.remove(at: from)
                images.insert(image, at: to)
                for index in images.indices {
                    if case .object(var fields) = images[index] {
                        fields["row"] = .int(index / 3)
                        images[index] = .object(fields)
                    }
                }
                node.fields["images"] = .array(images)
                session.updateCard(at: path, node)
                return unchanged
            }
        }
    }

    func appendGalleryImage(_ src: String?, at path: [Int], width: Int, height: Int) {
        guard let src, !src.isEmpty else { return }
        DispatchQueue.main.async {
            let offset = self.caretOffset(in: self.sessionBox())
            self.mutate { session in
                guard var node = session.document.node(at: path), node.type == "gallery" else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                var images: [JSONValue] = []
                if case .array(let existing) = node.fields["images"] { images = existing }
                guard images.count < 9 else {
                    return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
                }
                images.append(.object([
                    "src": .string(src),
                    "alt": .string(""),
                    "caption": .string(""),
                    "fileName": .string("photo.jpg"),
                    "width": .int(max(width, 1)),
                    "height": .int(max(height, 1)),
                    "row": .int(images.count / 3),
                ]))
                node.fields["images"] = .array(images)
                session.updateCard(at: path, node)
                return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
            }
        }
    }

    func beginImageUpload() {
        uploading = true
        if let path = replacingImage {
            replacingImage = nil
            uploadPath = path
            return
        }
        insertCard(CardEditing.imageNode(src: ""))
        uploadPath = placeholderPath()
    }

    func finishImageUpload(src: String?) {
        uploading = false
        guard let path = uploadPath else { return }
        uploadPath = nil
        if let src {
            applyCardFields(["src": src], path: path)
        }
    }

    func previewSelectedEmbed() {
        guard let node = selectedCardNode(), node.type == "embed" else { return }
        let metadata = node.fields["metadata"]
        let title: String
        if case .object(let fields) = metadata {
            title = fields["title"]?.string ?? "Embed"
        } else {
            title = "Embed"
        }
        onPreview(EmbedPreviewModel(html: node.fields["html"]?.string ?? "", title: title))
    }

    private func selectedCard() -> (type: String, path: [Int], node: LexicalNode)? {
        let session = sessionBox()
        let offset = caretOffset(in: session)
        let projection = EditorProjection.project(session.document)
        guard let attachment = attachment(at: offset, in: projection),
              let node = session.document.node(at: attachment.path) else { return nil }
        return (attachment.type, attachment.path, node)
    }

    private func placeholderPath() -> [Int]? {
        let children = sessionBox().document.root.children
        guard let index = children.lastIndex(where: { $0.type == "image" && ($0.fields["src"]?.string ?? "").isEmpty }) else { return nil }
        return [index]
    }

    private func cycleField(_ key: String, values: [String], path: [Int]) {
        mutate { session in
            let current = session.document.node(at: path)?.fields[key]?.string ?? values[0]
            let next = values[(values.firstIndex(of: current).map { $0 + 1 } ?? 0) % values.count]
            session.updateCard(at: path, CardRegistry.editing(session.document.node(at: path) ?? .paragraph(), key: key, value: .string(next)))
            let offset = caretOffset(in: session)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    private func attachment(at offset: Int, in projection: EditorProjection) -> (type: String, path: [Int])? {
        for run in projection.runs {
            if case .attachment(let type, let path) = run.kind, run.range.contains(offset) || run.range.lowerBound == offset {
                return (type, path)
            }
        }
        return nil
    }

    func heading() {
        let session = sessionBox()
        let offset = caretOffset(in: session)
        let point = EditorProjection.project(session.document).point(at: offset)
        let path = blockPath(in: session, point: point)
        mutate { next in
            next.setBlockType(.heading("h2"), at: path)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
        textView?.becomeFirstResponder()
    }

    func setBlock(_ kind: BlockKind) {
        let session = sessionBox()
        let offset = caretOffset(in: session)
        let point = EditorProjection.project(session.document).point(at: offset)
        let path = blockPath(in: session, point: point)
        mutate { next in
            next.setBlockType(kind, at: path)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    func insertLexical(_ lexical: String) {
        guard let pasted = try? LexicalDocument(lexical: lexical) else { return }
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            session.insertFragment(EditorFragment(nodes: pasted.root.children), in: offset..<offset)
        }
    }

    func linkSelection(_ url: String) {
        let storage = textView?.text ?? ""
        let range = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        let start = characterOffset(range.location, in: storage)
        let end = characterOffset(range.location + range.length, in: storage)
        mutate { session in
            session.setLink(url, in: start..<end)
        }
    }

    var isEmptyParagraph: Bool {
        paragraphIsEmpty(at: caretOffset(in: sessionBox()))
    }

    func receiveURL(_ url: String) {
        if let onPasteURL {
            onPasteURL(url)
        } else {
            insertTextLink(url)
        }
    }

    func insertTextLink(_ url: String) {
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            let change = session.replaceText(in: offset..<offset, with: url)
            session.setLink(url, in: offset..<(offset + url.count))
            return change
        }
    }

    func takePosterPath() -> [Int]? {
        let path = posterPath
        posterPath = nil
        return path
    }

    func setCustomThumbnail(_ src: String?, at path: [Int]) {
        guard let src, var node = sessionBox().document.node(at: path) else { return }
        if node.type == "audio" {
            node.fields["thumbnailSrc"] = .string(src)
        } else if node.type == "video" {
            node.fields["customThumbnailSrc"] = .string(src)
        } else if node.type == "product" {
            node.fields["productImageSrc"] = .string(src)
        } else {
            return
        }
        replaceCard(node, at: path)
    }

    func consumeVideoPath() -> [Int]? {
        let path = videoPath
        videoPath = nil
        return path
    }

    func receiveAudio(_ data: Data, replacing path: [Int]? = nil) {
        let uploader = host.uploader
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("parity-clip.mp3")
        try? data.write(to: url, options: .atomic)
        let asset = AVURLAsset(url: url)
        Task {
            let time = try? await asset.load(.duration)
            let raw = time.map { CMTimeGetSeconds($0) } ?? 0
            let seconds = raw.isFinite ? max(0, Int(raw.rounded())) : 0
            guard let uploader,
                  let node = try? await CardEditing.uploadedAudio(data: data, filename: "parity-clip.mp3", mimeType: "audio/mpeg", title: "Parity clip", duration: seconds, using: uploader) else { return }
            if let path {
                replaceCard(node, at: path)
            } else {
                insertCard(node)
            }
        }
    }

    func receiveFile(_ data: Data, replacing path: [Int]? = nil) {
        let uploader = host.uploader
        Task {
            guard let uploader,
                  let node = try? await CardEditing.uploadedFile(data: data, filename: "parity-letter.pdf", mimeType: "application/pdf", title: "parity-letter", using: uploader) else { return }
            if let path {
                replaceCard(node, at: path)
            } else {
                insertCard(node)
            }
        }
    }

    func receiveVideo(_ data: Data) {
        let uploader = host.uploader
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("parity-drop.mp4")
        try? data.write(to: url, options: .atomic)
        let asset = AVURLAsset(url: url)
        let raw = CMTimeGetSeconds(asset.duration)
        let seconds = raw.isFinite ? max(0, Int(raw.rounded())) : 0
        let track = asset.tracks(withMediaType: .video).first
        let oriented = track?.naturalSize.applying(track?.preferredTransform ?? .identity) ?? .zero
        let width = Int(abs(oriented.width).rounded())
        let height = Int(abs(oriented.height).rounded())
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let thumbnail = (try? generator.copyCGImage(at: CMTime(seconds: 0.1, preferredTimescale: 600), actualTime: nil)).flatMap {
            UIImage(cgImage: $0).jpegData(compressionQuality: 0.8)
        }
        Task {
            guard let uploader,
                  let node = try? await CardEditing.uploadedVideo(data: data, filename: "clip.mp4", mimeType: "video/mp4", thumbnail: thumbnail, duration: seconds, width: width, height: height, using: uploader) else { return }
            insertCard(node)
        }
    }

    func replaceCard(_ node: LexicalNode, at path: [Int]) {
        let offset = caretOffset(in: sessionBox())
        mutate { session in
            session.updateCard(at: path, node)
            return EditorChange(before: offset..<offset, after: offset..<offset, selection: offset..<offset)
        }
    }

    func insertCard(_ node: LexicalNode) {
        let offset = caretOffset(in: sessionBox())
        mutate { next in
            next.insertCard(node, atOffset: offset)
        }
    }

    func renderFull(_ session: EditorSession) {
        guard let textView else { return }
        let projection = EditorProjection.project(session.document)
        updating = true
        textView.attributedText = EditorRenderer.attributed(
            projection,
            document: session.document,
            uploadingPath: uploading ? uploadPath : nil,
            theme: theme
        )
        lastRenderedCount = projection.text.count
        renderedDocument = session.document
        textView.textLayoutManager?.delegate = layoutDelegate
        if let manager = textView.textLayoutManager {
            manager.invalidateLayout(for: manager.documentRange)
        }
        updating = false
    }

    func renderIfNeeded(_ session: EditorSession) {
        guard session.document != renderedDocument else { return }
        let current = textView?.text ?? ""
        let projection = EditorProjection.project(session.document)
        if current == projection.text {
            restyle(projection, around: caretOffset(in: session))
            renderedDocument = session.document
            return
        }
        patch(from: current, to: projection)
        renderedDocument = session.document
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        if updating { return }
        let location = textView.selectedRange.location
        if textView.selectedRange.length > 0 || abs(location - lastCaret) > 1 {
            finishTyping()
            var session = sessionBox()
            if session.typingFormat != nil {
                session.clearTypingFormat()
                commit(session)
            }
        }
        lastCaret = location
        applyTypingStyle(at: characterOffset(location, in: EditorProjection.project(sessionBox().document).text))
        refreshBar()
    }

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        let bold = UIAction(title: "Bold") { [weak self] _ in self?.perform(.bold) }
        let italic = UIAction(title: "Italic") { [weak self] _ in self?.perform(.italic) }
        let link = UIAction(title: "Link") { [weak self] _ in self?.perform(.link) }
        return UIMenu(children: [bold, italic, link] + suggestedActions)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll(scrollView.contentOffset.y)
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if updating || textView.markedTextRange != nil { return true }
        let storage = textView.text ?? ""
        let start = characterOffset(range.location, in: storage)
        let end = characterOffset(range.location + range.length, in: storage)
        if captureSlash, text == "\n" {
            let query = slashQuery
            captureSlash = false
            slashQuery = ""
            onSlashQuery("")
            onCloseSlash()
            if let url = Self.slashImageURL(query) {
                insertCard(CardEditing.imageNode(src: url))
            } else if let url = Self.slashBookmarkURL(query), var node = CardRegistry.node(for: "bookmark") {
                node.fields["url"] = .string(url)
                insertCard(node)
                fetchBookmark(url)
            }
            return false
        }
        if captureSlash, !text.isEmpty, text != "\n" {
            slashQuery += text
            onSlashQuery(slashQuery)
            return false
        }
        if text == "/", range.length == 0, paragraphIsEmpty(at: start) {
            captureSlash = true
            slashQuery = ""
            onSlashQuery("")
            onSlash()
            return false
        }
        if text == "@" {
            atBookmark = paragraphIsEmpty(at: start)
            beginLink()
            return false
        }
        if text == ":", let token = emojiToken(before: start), let native = EmojiShortcodes.exact(token.query) {
            mutate { session in
                session.replaceText(in: token.range, with: native)
            }
            pendingEmoji = nil
            onEmojiQuery("")
            return false
        }
        if let url = singleURL(text) {
            if range.length > 0 {
                linkSelection(url)
                return false
            }
            if paragraphIsEmpty(at: start) {
                receiveURL(url)
                return false
            }
        }
        if text == "\u{2028}", range.length == 0 {
            mutate { session in
                session.insertLineBreak(at: start)
            }
            return false
        }
        if text == "\n", range.length == 0 {
            mutate { session in
                if session.commitCodeFence() {
                    let caret = min(start, EditorProjection.project(session.document).text.count)
                    session.moveCaret(to: caret..<caret)
                    return EditorChange(before: start..<start, after: start..<start, selection: caret..<caret)
                }
                let point = EditorProjection.project(session.document).point(at: start)
                let card = session.document.node(at: point.path)?.isCard == true
                session.splitBlock(at: point)
                let after = EditorProjection.project(session.document)
                let caret: Int
                if card, let index = point.path.last {
                    let inserted = Array(point.path.dropLast()) + [index + 1]
                    caret = after.offset(of: EditorPoint(path: inserted, offset: 0))
                } else {
                    caret = min(start + 1, after.text.count)
                }
                session.moveCaret(to: caret..<caret)
                let lower = min(start, caret)
                let upper = max(start, caret)
                return EditorChange(before: start..<start, after: lower..<upper, selection: caret..<caret)
            }
            return false
        }
        if text.isEmpty, structuralDelete(in: storage, range: start..<end) {
            mutate { session in
                if start == end {
                    return session.deleteBackward(at: start)
                }
                return session.replaceText(in: start..<end, with: "")
            }
            return false
        }
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        if updating || textView.markedTextRange != nil { return }
        let storage = textView.text ?? ""
        var session = sessionBox()
        let before = EditorProjection.project(session.document).text
        guard storage != before else { return }
        let edit = diff(before, storage)
        session.beginTyping()
        let change = session.replaceText(in: edit.removed, with: edit.inserted)
        armIdle()
        commit(session)
        let after = EditorProjection.project(session.document).text
        if after != storage {
            patch(from: storage, to: EditorProjection.project(session.document))
            placeCaret(change.selection.lowerBound, in: after)
        } else {
            restyle(EditorProjection.project(session.document), around: change.selection.lowerBound)
        }
        refreshEmojiMenu()
    }

    func acceptEmoji(_ native: String) {
        let caret = caretOffset(in: sessionBox())
        let range = pendingEmoji ?? emojiToken(before: caret)?.range
        pendingEmoji = nil
        guard let range else { return }
        mutate { session in
            session.replaceText(in: range, with: native)
        }
        onEmojiQuery("")
    }

    private func refreshEmojiMenu() {
        let caret = caretOffset(in: sessionBox())
        if let token = emojiToken(before: caret) {
            pendingEmoji = token.range
            onEmojiQuery(token.query)
        } else {
            pendingEmoji = nil
            onEmojiQuery("")
        }
    }

    private func emojiToken(before offset: Int) -> (range: Range<Int>, query: String)? {
        let text = EditorProjection.project(sessionBox().document).text
        guard offset <= text.count else { return nil }
        let head = String(text.prefix(offset))
        guard let colon = head.lastIndex(of: ":") else { return nil }
        let query = String(head[head.index(after: colon)...])
        let allowed = query.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "+" || $0 == "-" }
        guard !query.isEmpty, allowed else { return nil }
        if colon > head.startIndex {
            let previous = head[head.index(before: colon)]
            if !previous.isWhitespace { return nil }
        }
        let from = head.distance(from: head.startIndex, to: colon)
        return (from..<offset, query)
    }

    private func toggle(_ format: TextFormat) {
        var session = sessionBox()
        let selected = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        let projection = EditorProjection.project(session.document)
        let start = characterOffset(selected.location, in: projection.text)
        let end = characterOffset(selected.location + selected.length, in: projection.text)
        session.toggleFormat(format, in: start..<end)
        commit(session)
        restyle(EditorProjection.project(session.document), around: start)
        textView?.becomeFirstResponder()
    }

    private func mutate(_ body: (inout EditorSession) -> EditorChange) {
        var session = sessionBox()
        let before = EditorProjection.project(session.document).text
        let change = body(&session)
        commit(session)
        let after = EditorProjection.project(session.document)
        if before == after.text {
            if after.text.contains("\u{FFFC}") {
                renderFull(session)
            } else {
                restyle(after, around: change.selection.lowerBound)
            }
        } else {
            patch(from: before, to: after)
        }
        placeCaret(change.selection.lowerBound, in: after.text)
        refreshBar()
    }

    private func commit(_ session: EditorSession) {
        renderedDocument = session.document
        replaceSession(session)
    }

    private func structuralDelete(in storage: String, range: Range<Int>) -> Bool {
        if range.isEmpty { return true }
        let slice = substring(storage, range)
        if slice.contains("\n") || slice.contains("\u{FFFC}") || slice.contains("\u{2028}") { return true }
        let session = sessionBox()
        let point = EditorProjection.project(session.document).point(at: range.lowerBound)
        let block = blockPath(in: session, point: point)
        let kind = session.document.node(at: block)?.type
        return range.lowerBound == 0 && (kind == "heading" || kind == "extended-heading" || kind == "quote" || kind == "extended-quote" || kind == "aside" || kind == "listitem")
    }

    func singleURL(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        let body: Substring
        if trimmed.hasPrefix("https://") {
            body = trimmed.dropFirst(8)
        } else if trimmed.hasPrefix("http://") {
            body = trimmed.dropFirst(7)
        } else {
            return nil
        }
        guard body.contains("."), !body.hasPrefix("."), !body.hasSuffix(".") else { return nil }
        return trimmed
    }

    private func paragraphIsEmpty(at offset: Int) -> Bool {
        let session = sessionBox()
        let point = EditorProjection.project(session.document).point(at: offset)
        let path = blockPath(in: session, point: point)
        return session.document.node(at: path)?.inlineText().isEmpty ?? false
    }

    private func caretOffset(in session: EditorSession) -> Int {
        let projection = EditorProjection.project(session.document)
        let selected = textView?.selectedRange.location ?? projection.text.utf16.count
        return characterOffset(selected, in: projection.text)
    }

    private func blockPath(in session: EditorSession, point: EditorPoint) -> [Int] {
        var path: [Int] = []
        var node = session.document.root
        var block: [Int] = [0]
        for index in point.path {
            guard node.children.indices.contains(index) else { break }
            path.append(index)
            node = node.children[index]
            if node.type == "paragraph" || node.isHeading || node.isQuote || node.type == "aside" || node.type == "listitem" {
                block = path
            }
        }
        if session.document.node(at: point.path)?.isContainer == true {
            return point.path
        }
        return block
    }

    private func restyle(_ projection: EditorProjection, around offset: Int) {
        guard let textView else { return }
        let block = EditorRenderer.blockRange(containing: offset, in: projection)
        updating = true
        textView.textStorage.beginEditing()
        for run in projection.runs where !run.range.isEmpty && !overlap(run.range, block).isEmpty {
            if case .attachment = run.kind { continue }
            let attributes = EditorRenderer.attributes(for: run, theme: theme)
            textView.textStorage.setAttributes(attributes, range: utf16Range(run.range, in: projection.text))
        }
        textView.textStorage.endEditing()
        lastRenderedCount = block.count
        textView.textLayoutManager?.delegate = layoutDelegate
        updating = false
    }

    private func patch(from storage: String, to projection: EditorProjection) {
        guard let textView else { return }
        let edit = diff(storage, projection.text)
        if storage.contains("\u{FFFC}") || edit.inserted.contains("\u{FFFC}") {
            renderFull(sessionBox())
            return
        }
        let block = EditorRenderer.blockRange(containing: edit.removed.lowerBound, in: projection)
        let styled = EditorRenderer.attributed(
            projection,
            document: sessionBox().document,
            uploadingPath: uploading ? uploadPath : nil,
            range: block,
            theme: theme
        )
        let storedBlock = storedBlockRange(edit: edit, block: block, storage: storage, projected: projection.text)
        let ns = utf16Range(storedBlock, in: storage)
        let length = (textView.textStorage.string as NSString).length
        guard ns.location >= 0, NSMaxRange(ns) <= length else {
            renderFull(sessionBox())
            return
        }
        updating = true
        textView.textStorage.beginEditing()
        textView.textStorage.replaceCharacters(in: ns, with: styled)
        textView.textStorage.endEditing()
        lastRenderedCount = (styled.string as NSString).length == 0 ? styled.length : styled.string.count
        textView.textLayoutManager?.delegate = layoutDelegate
        updating = false
    }

    private func storedBlockRange(edit: TextEdit, block: Range<Int>, storage: String, projected: String) -> Range<Int> {
        let delta = projected.count - storage.count
        let start = min(block.lowerBound, edit.removed.lowerBound)
        var end = block.upperBound - delta
        end = min(max(end, edit.removed.upperBound), storage.count)
        let lower = min(max(start, 0), storage.count)
        return lower..<max(lower, end)
    }

    private func placeCaret(_ offset: Int, in text: String) {
        guard let textView else { return }
        let location = utf16Location(offset, in: text)
        updating = true
        textView.selectedRange = NSRange(location: min(location, text.utf16.count), length: 0)
        lastCaret = textView.selectedRange.location
        updating = false
        applyTypingStyle(at: offset)
    }

    private func applyTypingStyle(at offset: Int) {
        guard let textView, textView.markedTextRange == nil else { return }
        let projection = EditorProjection.project(sessionBox().document)
        let clamped = min(max(offset, 0), projection.text.count)
        let session = sessionBox()
        var format = session.typingFormat?.rawValue ?? 0
        var link: String?
        if session.typingFormat == nil {
        for run in projection.runs {
            guard case .text(_, let bits, let runLink, _) = run.kind else { continue }
            let onEmpty = run.range.isEmpty && run.range.lowerBound == clamped
            if onEmpty || run.range.contains(clamped) || run.range.upperBound == clamped {
                format = bits
                link = runLink
                if onEmpty || run.range.contains(clamped) { break }
            }
        }
        }
        let sample = PresentedRun(
            kind: .text("", format: format, link: link, path: []),
            range: 0..<0,
            block: .paragraph,
            style: projection.style(at: clamped)
        )
        textView.typingAttributes = EditorRenderer.attributes(for: sample, theme: theme)
    }

    func caretIndent(utf16: Int) -> CGFloat {
        let projection = EditorProjection.project(sessionBox().document)
        let offset = characterOffset(utf16, in: projection.text)
        return BlockMetrics.textIndent(for: projection.style(at: offset))
    }

    private func finishTyping() {
        var session = sessionBox()
        session.endTyping()
        commit(session)
    }

    private func armIdle() {
        idle?.invalidate()
        idle = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            self?.finishTyping()
        }
    }

    private func diff(_ before: String, _ after: String) -> TextEdit {
        let old = Array(before)
        let new = Array(after)
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }
        let removed = prefix..<(old.count - suffix)
        let inserted = String(new[prefix..<(new.count - suffix)])
        return TextEdit(removed: removed, inserted: inserted)
    }

    private func substring(_ text: String, _ range: Range<Int>) -> String {
        let lower = min(max(range.lowerBound, 0), text.count)
        let upper = min(max(range.upperBound, lower), text.count)
        let start = text.index(text.startIndex, offsetBy: lower)
        let end = text.index(start, offsetBy: upper - lower)
        return String(text[start..<end])
    }

    private func characterOffset(_ utf16: Int, in text: String) -> Int {
        let bounded = min(max(utf16, 0), text.utf16.count)
        let index = text.utf16.index(text.utf16.startIndex, offsetBy: bounded)
        guard let stringIndex = String.Index(index, within: text) else { return text.count }
        return text.distance(from: text.startIndex, to: stringIndex)
    }

    private func utf16Location(_ offset: Int, in text: String) -> Int {
        let index = text.index(text.startIndex, offsetBy: min(max(offset, 0), text.count))
        let utf16 = index.samePosition(in: text.utf16) ?? text.utf16.endIndex
        return text.utf16.distance(from: text.utf16.startIndex, to: utf16)
    }

    private func utf16Range(_ range: Range<Int>, in text: String) -> NSRange {
        let lower = min(max(range.lowerBound, 0), text.count)
        let upper = min(max(range.upperBound, lower), text.count)
        let location = utf16Location(lower, in: text)
        let end = utf16Location(upper, in: text)
        return NSRange(location: location, length: max(end - location, 0))
    }

    private func overlap(_ lhs: Range<Int>, _ rhs: Range<Int>) -> Range<Int> {
        let lower = max(lhs.lowerBound, rhs.lowerBound)
        let upper = min(lhs.upperBound, rhs.upperBound)
        return lower < upper ? lower..<upper : 0..<0
    }
}

private struct TextEdit {
    var removed: Range<Int>
    var inserted: String
}

final class EditorTextInput: UITextView, UIDropInteractionDelegate, UITextDropDelegate {
    weak var bridge: EditorBridge?

    override var keyCommands: [UIKeyCommand]? {
        var commands = super.keyCommands ?? []
        commands += [
            command("b", .command, #selector(runBold)),
            command("i", .command, #selector(runItalic)),
            command("k", .command, #selector(runLink)),
            command("h", .command, #selector(runHighlight)),
            command("u", [.control, .alternate], #selector(runUnderline)),
            command("k", [.control, .shift], #selector(runCode)),
            command("q", .control, #selector(runQuote)),
            command("l", .control, #selector(runBullet)),
            command("z", .command, #selector(runUndo)),
            command("z", [.command, .shift], #selector(runRedo)),
            command("v", .command, #selector(runPaste)),
            command("\t", [], #selector(runIndent)),
            command("\t", .shift, #selector(runOutdent)),
            command("\r", .shift, #selector(runSoftBreak)),
            command("\n", .shift, #selector(runSoftBreak)),
        ]
        for number in 1...6 {
            commands.append(command("\(number)", [.control, .alternate], #selector(runHeading(_:))))
        }
        return commands
    }

    @objc func runBold() { bridge?.perform(.bold) }
    @objc func runItalic() { bridge?.perform(.italic) }
    @objc func runLink() { bridge?.perform(.link) }
    @objc func runHighlight() { bridge?.perform(.highlight) }
    @objc func runUnderline() { bridge?.perform(.underline) }
    @objc func runCode() { bridge?.perform(.code) }
    @objc func runQuote() { bridge?.perform(.quote) }
    @objc func runBullet() { bridge?.perform(.bullet) }
    @objc func runUndo() { bridge?.perform(.undo) }
    @objc func runRedo() { bridge?.perform(.redo) }
    @objc func runPaste() { paste(nil) }
    @objc func runIndent() { bridge?.perform(.indent) }
    @objc func runOutdent() { bridge?.perform(.outdent) }
    @objc func runSoftBreak() { bridge?.insertSoftBreak() }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let softBreak = presses.contains { press in
            guard let key = press.key else { return false }
            return key.keyCode == .keyboardReturn && key.modifierFlags.contains(.shift)
        }
        if softBreak {
            bridge?.insertSoftBreak()
            return
        }
        super.pressesBegan(presses, with: event)
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        let rect = super.caretRect(for: position)
        guard let bridge else { return rect }
        let indent = bridge.caretIndent(utf16: offset(from: beginningOfDocument, to: position))
        guard indent > 0 else { return rect }
        let minimum = textContainerInset.left + textContainer.lineFragmentPadding + indent
        guard rect.minX + 0.5 < minimum else { return rect }
        var moved = rect
        moved.origin.x = minimum
        return moved
    }

    override func insertText(_ text: String) {
        if let bridge, let url = bridge.singleURL(text) {
            if selectedRange.length > 0 {
                bridge.linkSelection(url)
                return
            }
            if bridge.isEmptyParagraph {
                bridge.receiveURL(url)
                return
            }
        }
        super.insertText(text)
    }

    func textDroppableView(_ textDroppableView: UIView & UITextDroppable, proposalForDrop drop: UITextDropRequest) -> UITextDropProposal {
        let types = drop.dropSession.items.first?.itemProvider.registeredTypeIdentifiers ?? []
        let movie = types.contains { $0 == "public.mpeg-4" || $0 == "public.movie" } || drop.dropSession.hasItemsConforming(toTypeIdentifiers: ["public.movie", "public.mpeg-4"])
        if drop.dropSession.canLoadObjects(ofClass: UIImage.self) || movie {
            return UITextDropProposal(operation: .copy)
        }
        return UITextDropProposal(operation: .cancel)
    }

    func textDroppableView(_ textDroppableView: UIView & UITextDroppable, willPerformDrop drop: UITextDropRequest) {
        if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_PDF"],
           let data = Data(base64Encoded: encoded), !data.isEmpty {
            bridge?.receiveFile(data)
            return
        }
        if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_MP3"],
           let data = Data(base64Encoded: encoded), !data.isEmpty {
            bridge?.receiveAudio(data)
            return
        }
        if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_MP4"],
           let data = Data(base64Encoded: encoded), !data.isEmpty {
            bridge?.receiveVideo(data)
            return
        }
        let types = drop.dropSession.items.first?.itemProvider.registeredTypeIdentifiers ?? []
        if types.contains(where: { $0 == "public.mpeg-4" || $0 == "public.movie" }) || drop.dropSession.hasItemsConforming(toTypeIdentifiers: ["public.movie", "public.mpeg-4"]) {
            guard let provider = drop.dropSession.items.first?.itemProvider else { return }
            provider.loadDataRepresentation(forTypeIdentifier: "public.mpeg-4") { data, _ in
                guard let data, !data.isEmpty else { return }
                DispatchQueue.main.async {
                    self.bridge?.receiveVideo(data)
                }
            }
            return
        }
        drop.dropSession.loadObjects(ofClass: UIImage.self) { [weak self] items in
            guard let image = items.first as? UIImage else { return }
            DispatchQueue.main.async {
                UIPasteboard.general.image = image
                self?.bridge?.pickImage("paste")
            }
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.canLoadObjects(ofClass: UIImage.self)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_PDF"],
           let data = Data(base64Encoded: encoded), !data.isEmpty {
            bridge?.receiveFile(data)
            return
        }
        if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_MP3"],
           let data = Data(base64Encoded: encoded), !data.isEmpty {
            bridge?.receiveAudio(data)
            return
        }
        if let encoded = ProcessInfo.processInfo.environment["SLOWPOST_DROP_MP4"],
           let data = Data(base64Encoded: encoded), !data.isEmpty {
            bridge?.receiveVideo(data)
            return
        }
        session.loadObjects(ofClass: UIImage.self) { [weak self] items in
            guard let image = items.first as? UIImage else { return }
            DispatchQueue.main.async {
                UIPasteboard.general.image = image
                self?.bridge?.pickImage("paste")
            }
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)),
           UIPasteboard.general.image != nil
            || ProcessInfo.processInfo.environment["SLOWPOST_PASTE_PNG"] != nil
            || ProcessInfo.processInfo.environment["SLOWPOST_PASTE_URL"] != nil {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        if let pasted = ProcessInfo.processInfo.environment["SLOWPOST_PASTE_URL"],
           let url = bridge?.singleURL(pasted) {
            bridge?.receiveURL(url)
            return
        }
        if UIPasteboard.general.image == nil,
           let encoded = ProcessInfo.processInfo.environment["SLOWPOST_PASTE_PNG"],
           let data = Data(base64Encoded: encoded),
           let image = UIImage(data: data) {
            UIPasteboard.general.image = image
        }
        if UIPasteboard.general.image != nil {
            bridge?.pickImage("paste")
            return
        }
        super.paste(sender)
    }
    @objc func runHeading(_ sender: UIKeyCommand) {
        bridge?.applyHeading(Int(sender.input ?? "2") ?? 2)
    }

    private func command(_ input: String, _ flags: UIKeyModifierFlags, _ action: Selector) -> UIKeyCommand {
        let command = UIKeyCommand(input: input, modifierFlags: flags, action: action)
        if input == "\r" || input == "\n" || (input == "v" && flags == .command) {
            command.wantsPriorityOverSystemBehavior = true
        }
        return command
    }
}

struct LinkDraft: Equatable {
    var url = ""
    var text = ""
}

private struct LinkSheet: View {
    var host: EditorHost
    var onApply: (String?, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var url: String
    @State private var text: String
    @State private var query = ""
    @State private var results: [EditorLink] = []

    init(host: EditorHost, url: String, text: String, onApply: @escaping (String?, String?) -> Void) {
        self.host = host
        self.onApply = onApply
        _url = State(initialValue: url)
        _text = State(initialValue: text)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Text", text: $text)
                    .accessibilityIdentifier("link-text")
                TextField("URL", text: $url)
                    .accessibilityIdentifier("link-url")
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                TextField("Search", text: $query)
                    .accessibilityIdentifier("link-search")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                ForEach(results) { result in
                    Button(result.title) {
                        onApply(result.url, text.isEmpty ? result.title : nil)
                        dismiss()
                    }
                    .accessibilityIdentifier("link-result-\(result.id)")
                }
            }
            .navigationTitle("Link")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Remove") {
                        onApply(nil, nil)
                        dismiss()
                    }
                    .accessibilityIdentifier("link-remove")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(url.isEmpty ? nil : url, text)
                        dismiss()
                    }
                    .accessibilityIdentifier("link-apply")
                }
            }
            .task(id: query) {
                results = await host.links?.search(query: query) ?? []
            }
        }
    }
}
#endif
