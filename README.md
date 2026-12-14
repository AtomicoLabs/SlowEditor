# SlowEditor

[![CI](https://github.com/AtomicoLabs/SlowEditor/actions/workflows/ci.yml/badge.svg)](https://github.com/AtomicoLabs/SlowEditor/actions/workflows/ci.yml)

SlowEditor is a native editor for [Ghost](https://ghost.org) Koenig documents. It reads and writes the Lexical JSON Ghost stores on a post, and it is built to feel like Ghost's web editor: the same prose, the same Markdown shortcuts, and the same cards.

The package never talks to Ghost. The host app loads the `lexical` string, saves it back, and supplies whatever a card needs from the outside: image upload, link search, oEmbed, Unsplash, GIFs, and snippets. That split is what makes the editor reusable. Slowpost and SuperGhost are one host. Another app can be another host, and the document that comes out still opens in Ghost.

## What you can edit

Paragraphs, headings 1 through 6, quotes, asides, and bulleted or numbered lists, including nested items. Inline formatting covers bold, italic, strikethrough, underline, code, highlight, subscript, and superscript. Links can be applied to a selection, typed as Markdown (`[title](url)`), or started with `@` when the host can search the site.

The format bar offers insert, undo, redo, bold, italic, heading 2, heading 3, quote, lists, indent, link, strikethrough, code, and highlight. Typing uses the same shortcuts as Ghost:

| At the start of a line | Becomes |
|---|---|
| `#` through `######` | Heading 1–6 |
| `>` | Quote |
| `*`, `+`, or `-` | Bulleted list |
| `1.` | Numbered list |
| `---`, `***`, or `___` | Divider |
| `` ``` `` or `` ```swift `` | Code block, with an optional language |

Inline markers resolve as you type: `**bold**`, `__bold__`, `*italic*`, `_italic_`, `~~strike~~`, `` `code` ``, `==highlight==`, `~sub~`, and `^sup^`. `---` between words becomes an em dash, and `--` followed by a space becomes an en dash. A small set of emoji shortcodes (`:smile:`, `:heart:`, and a few others) expands to the character.

Undo and redo cover the editing session. Backspace at the start of a quote, aside, or list item returns it to a paragraph. A second return on an empty list item leaves the list.

## Cards

Cards are the Ghost blocks that are not running text. The registry knows image, divider, code, Markdown, HTML, callout, toggle, button, bookmark, embed, gallery, video, audio, file, header, signup, product, call to action, public preview, email, email call to action, and Transistor. Each card keeps the fields Ghost expects, including header version 2.

Images, video, audio, and files are uploaded through the host and then stored as a URL on the card. Pasting or dropping a URL into an empty paragraph asks the host for an embed, then a bookmark, then falls back to a link. Slash commands accept an image URL, a bookmark URL, a YouTube URL, or an X URL. Unsplash and GIF search open only when the host provides them.

A Markdown card stores Markdown source in one field. It is not a Markdown file for the whole post. The shortcuts above change the Lexical tree. They do not mean the document itself is Markdown.

## Documents

`LexicalDocument` is the file.

```swift
let document = try LexicalDocument(lexical: post.lexical)
let saved = try document.lexicalJSON()
```

`lexicalJSON()` writes the whole tree, including nodes this version does not know how to edit. Unknown nodes stay in the JSON and are locked in the editor, so a round trip does not drop a card Ghost added later.

HTML comes in through `LexicalDocument(html:)`. Paragraphs, headings, quotes, lists, code, images, rules, links, and the inline marks above become real nodes. Markup that does not map becomes an HTML card, with the original source kept on the card. `InlineHTML` converts a single run of text to HTML and back. There is no exporter that turns a whole document into a Markdown file or into the HTML of the published page. Ghost renders the public page from the same JSON.

## Use it

The editing view is iOS 18 and uses UIKit. The document model also builds on macOS 14, which is what the tests run on.

Add the package in Swift Package Manager:

```swift
.package(url: "https://github.com/AtomicoLabs/SlowEditor", from: "1.0.0")
```

Depend on the `SlowEditor` product, then put the view in a screen:

```swift
import SlowEditor

struct PostEditor: View {
    @State private var document: LexicalDocument
    var host: EditorHost

    var body: some View {
        SlowEditor(document: $document, host: host, theme: .standard) {
            Text("Title")
        }
    }
}
```

`EditorHost` is the seam. Leave a service nil and the editor simply does not offer it.

```swift
let host = EditorHost(
    links: linkSearch,       // EditorLinkSearching
    uploader: uploader,      // EditorAssetUploading
    embedder: embedder,      // EditorEmbedding
    unsplash: unsplash,      // UnsplashSearching
    gifs: gifs,              // EditorGIFSearching
    snippets: snippets,      // EditorSnippets
    siteTitle: site.title,
    siteDescription: site.description
)
```

`EditorTheme` sets the fonts and colors. `.standard` follows the system text styles. `selectText` scrolls a phrase into view when the editor opens, which is useful when returning to a passage.

Snippets are Lexical fragments the host stores. `MemorySnippets` is an in-memory stand-in for tests and previews. `ImageCardPlugin` and `UnsplashCardPlugin` insert an image card after the host uploads the bytes.

## Tests

```sh
swift test
```

The logic suite runs on macOS. UIKit tests are wrapped in `os(iOS)` and run when the package is built for iOS.

## License

MIT. See [LICENSE](LICENSE).
