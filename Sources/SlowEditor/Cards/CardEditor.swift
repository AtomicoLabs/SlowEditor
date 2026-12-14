#if canImport(UIKit)
import AVFoundation
import SwiftUI
import UIKit
import WebKit

struct EmbedPreviewModel: Identifiable, Equatable {
    var html: String
    var title: String
    var id: String { title + html }
}

enum ImagePick: String, Identifiable {
    case library
    case camera
    var id: String { rawValue }
}

struct CardEditorSheet: View {
    var node: LexicalNode
    var onSave: ([String: String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String: String] = [:]

    var body: some View {
        NavigationStack {
            Form {
                if node.type == "header" {
                    Button(values["buttonEnabled"] == "true" ? "Button on" : "Button") {
                        values["buttonEnabled"] = values["buttonEnabled"] == "true" ? "false" : "true"
                    }
                    .accessibilityIdentifier("card-button")
                }
                ForEach(editors, id: \.key) { field in
                    fieldRow(field)
                }
                if node.type == "header" {
                    TextField("Background image", text: binding("backgroundImageSrc"))
                        .accessibilityIdentifier("card-field-backgroundImageSrc")
                    TextField("Background", text: binding("backgroundColor"))
                        .accessibilityIdentifier("card-field-backgroundColor")
                    Section("Image fit") {
                        ForEach(["contain", "cover"], id: \.self) { size in
                            Button(size) { values["backgroundSize"] = size }
                                .accessibilityIdentifier("card-size-\(size)")
                        }
                    }
                    Button(values["swapped"] == "true" ? "Swapped" : "Swap") {
                        values["swapped"] = values["swapped"] == "true" ? "false" : "true"
                    }
                    .accessibilityIdentifier("card-swap")
                    Section("Layout") {
                        ForEach(["regular", "wide", "full", "split"], id: \.self) { layout in
                            Button(layout) { values["layout"] = layout }
                                .accessibilityIdentifier("card-layout-\(layout)")
                        }
                    }
                    Section("Alignment") {
                        ForEach(["left", "center"], id: \.self) { alignment in
                            Button(alignment) { values["alignment"] = alignment }
                                .accessibilityIdentifier("card-align-\(alignment)")
                        }
                    }
                }
                if node.type == "callout" {
                    Picker("Colour", selection: binding("backgroundColor")) {
                        ForEach(CardEditing.calloutColors, id: \.self) { color in
                            Text(color).tag(color)
                        }
                    }
                    .accessibilityIdentifier("card-field-backgroundColor")
                }
                if node.type == "button" {
                    Picker("Alignment", selection: binding("alignment")) {
                        Text("Left").tag("left")
                        Text("Center").tag("center")
                        Text("Right").tag("right")
                    }
                }
                if node.type == "call-to-action" {
                    Picker("Layout", selection: binding("layout")) {
                        Text("Minimal").tag("minimal")
                        Text("Full").tag("immersive")
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("card-layout")
                }
                if node.type == "signup" {
                    Button(values["swapped"] == "true" ? "Swapped" : "Swap") {
                        values["swapped"] = values["swapped"] == "true" ? "false" : "true"
                    }
                    .accessibilityIdentifier("card-swap")
                    Section("Image fit") {
                        ForEach(["contain", "cover"], id: \.self) { size in
                            Button(size) { values["backgroundSize"] = size }
                                .accessibilityIdentifier("card-size-\(size)")
                        }
                    }
                    TextField("Success", text: binding("successMessage"))
                        .accessibilityIdentifier("card-field-successMessage")
                    TextField("Label", text: binding("labels"))
                        .accessibilityIdentifier("card-field-labels")
                    TextField("Background image", text: binding("backgroundImageSrc"))
                        .accessibilityIdentifier("card-field-backgroundImageSrc")
                    TextField("Background", text: binding("backgroundColor"))
                        .accessibilityIdentifier("card-field-backgroundColor")
                    Section("Layout") {
                        ForEach(["regular", "wide", "full", "split"], id: \.self) { layout in
                            Button(layout) { values["layout"] = layout }
                                .accessibilityIdentifier("card-layout-\(layout)")
                        }
                    }
                    Section("Alignment") {
                        ForEach(["left", "center"], id: \.self) { alignment in
                            Button(alignment) { values["alignment"] = alignment }
                                .accessibilityIdentifier("card-align-\(alignment)")
                        }
                    }
                }
                if node.type == "embed", !(values["html"] ?? node.fields["html"]?.string ?? "").isEmpty {
                    NavigationLink("Preview") {
                        EmbedPreview(html: values["html"] ?? node.fields["html"]?.string ?? "", title: previewTitle)
                    }
                    .accessibilityIdentifier("embed-preview")
                }
            }
            .navigationTitle(CardRegistry.definition(for: node.type)?.title ?? "Card")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(values)
                        dismiss()
                    }
                    .accessibilityIdentifier("card-edit-done")
                }
            }
            .onAppear {
                if values.isEmpty { values = seed }
            }
        }
    }

    private var editors: [CardField] {
        CardRegistry.definition(for: node.type)?.editors ?? []
    }

    private var seed: [String: String] {
        var stored: [String: String] = [:]
        for field in editors {
            stored[field.key] = node.fields[field.key]?.string ?? ""
        }
        if node.type == "callout" {
            stored["backgroundColor"] = node.fields["backgroundColor"]?.string ?? "blue"
        }
        if node.type == "button" {
            stored["alignment"] = node.fields["alignment"]?.string ?? "center"
        }
        if node.type == "call-to-action" {
            stored["layout"] = node.fields["layout"]?.string ?? "minimal"
        }
        if node.type == "header" {
            stored["layout"] = node.fields["layout"]?.string ?? "full"
            stored["alignment"] = node.fields["alignment"]?.string ?? "center"
            stored["backgroundColor"] = node.fields["backgroundColor"]?.string ?? ""
            stored["backgroundImageSrc"] = node.fields["backgroundImageSrc"]?.string ?? ""
            stored["backgroundSize"] = node.fields["backgroundSize"]?.string ?? "cover"
            stored["swapped"] = node.fields["swapped"] == .bool(true) ? "true" : "false"
            stored["buttonEnabled"] = node.fields["buttonEnabled"] == .bool(true) ? "true" : "false"
        }
        if node.type == "signup" {
            stored["layout"] = node.fields["layout"]?.string ?? "wide"
            stored["alignment"] = node.fields["alignment"]?.string ?? "left"
            stored["backgroundColor"] = node.fields["backgroundColor"]?.string ?? ""
            stored["backgroundImageSrc"] = node.fields["backgroundImageSrc"]?.string ?? ""
            stored["backgroundSize"] = node.fields["backgroundSize"]?.string ?? "cover"
            if case .array(let labels) = node.fields["labels"] {
                stored["labels"] = labels.compactMap(\.string).joined(separator: ", ")
            } else {
                stored["labels"] = ""
            }
            stored["successMessage"] = node.fields["successMessage"]?.string ?? ""
            stored["swapped"] = node.fields["swapped"] == .bool(true) ? "true" : "false"
        }
        return stored
    }

    private var previewTitle: String {
        if case .object(let metadata) = node.fields["metadata"] {
            return metadata["title"]?.string ?? "Embed"
        }
        return "Embed"
    }

    @ViewBuilder
    private func fieldRow(_ field: CardField) -> some View {
        if field.html {
            InlineField(html: binding(field.key))
                .accessibilityIdentifier("card-field-\(field.key)")
        } else if field.key == "code" || field.key == "markdown" || field.key == "html" {
            TextEditor(text: binding(field.key))
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 120)
                .accessibilityIdentifier("card-field-\(field.key)")
        } else {
            TextField(field.label, text: binding(field.key))
                .accessibilityIdentifier("card-field-\(field.key)")
        }
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }
}

struct EmbedPreview: View {
    var html: String
    var title: String

    var body: some View {
        EmbedWebView(html: html)
            .accessibilityIdentifier("embed-preview-web")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct EmbedWebView: UIViewRepresentable {
    var html: String

    func makeUIView(context: Context) -> WKWebView { WKWebView() }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.loadHTMLString(html, baseURL: nil)
    }
}

struct UnsplashPicker: View {
    var search: any UnsplashSearching
    var onPick: (UnsplashPhoto) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var photos: [UnsplashPhoto] = []

    var body: some View {
        NavigationStack {
            List(photos, id: \.id) { photo in
                Button(photo.photographer) {
                    onPick(photo)
                    dismiss()
                }
                .accessibilityIdentifier("unsplash-\(photo.id)")
            }
            .searchable(text: $query)
            .navigationTitle("Unsplash")
            .task(id: query) { photos = (try? await search.search(query: query)) ?? [] }
        }
    }
}

struct GIFPicker: View {
    var search: any EditorGIFSearching
    var onPick: (EditorGIF) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var gifs: [EditorGIF] = []

    var body: some View {
        NavigationStack {
            List(gifs) { gif in
                Button(gif.title) {
                    onPick(gif)
                    dismiss()
                }
                .accessibilityIdentifier("gif-\(gif.id)")
            }
            .searchable(text: $query)
            .navigationTitle("GIF")
            .task(id: query) { gifs = (try? await search.search(query: query)) ?? [] }
        }
    }
}

struct ImageSourcePicker: UIViewControllerRepresentable {
    var source: ImagePick
    var onData: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(onData: onData, dismiss: dismiss) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        let kind: UIImagePickerController.SourceType = source == .camera ? .camera : .photoLibrary
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(kind) ? kind : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onData: (Data) -> Void
        var dismiss: DismissAction

        init(onData: @escaping (Data) -> Void, dismiss: DismissAction) {
            self.onData = onData
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.85) {
                onData(data)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}

struct MovieSourcePicker: UIViewControllerRepresentable {
    var onVideo: (Data, Int, Int, Int, Data?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(onVideo: onVideo, dismiss: dismiss) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.movie"]
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onVideo: (Data, Int, Int, Int, Data?) -> Void
        var dismiss: DismissAction

        init(onVideo: @escaping (Data, Int, Int, Int, Data?) -> Void, dismiss: DismissAction) {
            self.onVideo = onVideo
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL, let data = try? Data(contentsOf: url), !data.isEmpty {
                let asset = AVURLAsset(url: url)
                let raw = CMTimeGetSeconds(asset.duration)
                let seconds = raw.isFinite ? max(0, Int(raw.rounded())) : 0
                let track = asset.tracks(withMediaType: .video).first
                let oriented = track?.naturalSize.applying(track?.preferredTransform ?? .identity) ?? .zero
                let width = Int(abs(oriented.width).rounded())
                let height = Int(abs(oriented.height).rounded())
                onVideo(data, seconds, width, height, Self.poster(for: asset))
            }
            dismiss()
        }

        private static func poster(for asset: AVURLAsset) -> Data? {
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            guard let image = try? generator.copyCGImage(at: CMTime(seconds: 0.1, preferredTimescale: 600), actualTime: nil) else { return nil }
            return UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}
#endif
