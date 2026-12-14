#if canImport(UIKit)
import UIKit

enum FormatAction: String {
    case undo, redo, bold, italic, h2, h3, heading, quote, bullet, numbered
    case outdent, indent, link, strikethrough, code, highlight, insert, keyboard
    case underline
}

final class FormatBar: UIView {
    var onAction: (FormatAction) -> Void = { _ in }
    private var buttons: [FormatAction: UIButton] = [:]
    private var theme = EditorTheme.standard

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 390, height: 44))
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsHorizontalScrollIndicator = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 44),
        ])
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: scroll.frameLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.frameLayoutGuide.bottomAnchor),
        ])
        let symbol = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        let items: [(FormatAction, String?, String?)] = [
            (.insert, "plus", nil),
            (.undo, "arrow.uturn.backward", nil), (.redo, "arrow.uturn.forward", nil),
            (.bold, "bold", nil), (.italic, "italic", nil), (.h2, nil, "H2"), (.h3, nil, "H3"),
            (.quote, "text.quote", nil), (.bullet, "list.bullet", nil), (.numbered, "list.number", nil),
            (.outdent, "decrease.indent", nil), (.indent, "increase.indent", nil),
            (.link, "link", nil), (.strikethrough, "strikethrough", nil),
            (.code, "chevron.left.forwardslash.chevron.right", nil),
            (.highlight, "highlighter", nil), (.keyboard, "keyboard.chevron.compact.down", nil),
        ]
        for (action, name, title) in items {
            let button = UIButton(type: .system)
            var config = UIButton.Configuration.plain()
            config.baseForegroundColor = theme.textColor
            config.contentInsets = .zero
            if let name {
                config.image = UIImage(systemName: name, withConfiguration: symbol)
                config.preferredSymbolConfigurationForImage = symbol
            }
            if let title {
                config.title = title
                config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                    var outgoing = incoming
                    outgoing.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
                    return outgoing
                }
            }
            button.configuration = config
            button.translatesAutoresizingMaskIntoConstraints = false
            button.accessibilityIdentifier = "format-\(action.rawValue)"
            button.addAction(UIAction { [weak self] _ in self?.onAction(action) }, for: .touchUpInside)
            button.widthAnchor.constraint(equalToConstant: title == nil ? 36 : 44).isActive = true
            stack.addArrangedSubview(button)
            buttons[action] = button
        }
        backgroundColor = theme.canvasColor
    }

    func apply(_ theme: EditorTheme) {
        self.theme = theme
        backgroundColor = theme.canvasColor
        for (action, button) in buttons {
            paint(button, active: button.isSelected, heading: action == .heading)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func setActive(_ action: FormatAction, _ active: Bool) {
        guard let button = buttons[action] else { return }
        button.isSelected = active
        paint(button, active: active, heading: action == .heading)
    }

    func setHeading(_ label: String) {
        guard let button = buttons[.heading] else { return }
        var config = button.configuration ?? .plain()
        config.title = label
        config.image = nil
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
            return outgoing
        }
        button.configuration = config
        paint(button, active: label != "P", heading: true)
    }

    private func paint(_ button: UIButton, active: Bool, heading: Bool) {
        var config = button.configuration ?? .plain()
        config.baseForegroundColor = active ? theme.accentColor : theme.textColor
        if heading {
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
                return outgoing
            }
        }
        button.configuration = config
        button.tintColor = config.baseForegroundColor
    }

    func press(_ action: FormatAction) {
        onAction(action)
    }
}
#endif
