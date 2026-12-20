import UIKit

/// Languages, live translation and the Translate button, with word suggestions underneath.
@MainActor
final class TopBar: UIView {
    let sourceButton = UIButton(type: .system)
    let swapButton = UIButton(type: .system)
    let targetButton = UIButton(type: .system)
    let actionButton = UIButton(type: .system)
    let preview = UILabel()
    var onSuggestion: (String) -> Void = { _ in }

    private let suggestionRow = UIStackView()
    private var suggestionButtons: [UIButton] = []
    private var words: [String] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        for button in [sourceButton, swapButton, targetButton] {
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        swapButton.setImage(UIImage(systemName: "arrow.left.arrow.right",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 12)), for: .normal)
        swapButton.accessibilityLabel = "Swap languages"
        actionButton.setContentHuggingPriority(.required, for: .horizontal)
        actionButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        preview.numberOfLines = 2
        preview.font = .systemFont(ofSize: 14)
        preview.adjustsFontSizeToFitWidth = true
        preview.minimumScaleFactor = 0.8
        preview.lineBreakMode = .byTruncatingHead
        preview.setContentHuggingPriority(.defaultLow, for: .horizontal)
        preview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let top = UIStackView(arrangedSubviews: [sourceButton, swapButton, targetButton, preview, actionButton])
        top.spacing = 8
        top.alignment = .center
        suggestionRow.distribution = .fillEqually
        for i in 0..<3 {
            let button = UIButton(type: .system)
            button.titleLabel?.font = .systemFont(ofSize: 16)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.tintColor = .label
            button.addAction(UIAction { [weak self] _ in
                guard let self, i < self.words.count else { return }
                self.onSuggestion(self.words[i])
            }, for: .touchUpInside)
            suggestionButtons.append(button)
            suggestionRow.addArrangedSubview(button)
        }
        for stack in [top, suggestionRow] {
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
        }
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            top.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            top.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            top.heightAnchor.constraint(equalToConstant: 38),
            suggestionRow.topAnchor.constraint(equalTo: top.bottomAnchor),
            suggestionRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            suggestionRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            suggestionRow.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAction(undo: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func setLanguages(_ source: Lang, _ target: Lang) {
        for (button, lang) in [(sourceButton, source), (targetButton, target)] {
            button.setTitle(lang.id.uppercased(), for: .normal)
            button.accessibilityLabel = lang.name
        }
    }

    func setAction(undo: Bool) {
        var config = undo ? UIButton.Configuration.gray() : UIButton.Configuration.filled()
        config.title = undo ? "Undo" : "Translate"
        config.cornerStyle = .capsule
        config.buttonSize = .small
        actionButton.configuration = config
    }

    func setPreview(_ text: String, rtl: Bool = false, hint: Bool = false, error: Bool = false) {
        preview.text = text
        preview.textAlignment = rtl ? .right : .left
        preview.textColor = error ? .systemRed : hint ? .secondaryLabel : .label
    }

    func setSuggestions(_ result: Speller.Result) {
        words = result.suggestions
        for (i, button) in suggestionButtons.enumerated() {
            let word = i < words.count ? words[i] : ""
            let isCorrection = !word.isEmpty && word == result.correction
            let title = i == 0 && result.correction != nil ? "“\(word)”" : word
            UIView.performWithoutAnimation {
                button.setTitle(title, for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: 16, weight: isCorrection ? .semibold : .regular)
                button.isEnabled = !word.isEmpty
                button.layoutIfNeeded()
            }
        }
    }
}
