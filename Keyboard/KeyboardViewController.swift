import AudioToolbox
import UIKit

final class KeyboardViewController: UIInputViewController {
    private let bar = TopBar()
    private let keys = KeysView()
    private let picker = UITableView(frame: .zero, style: .plain)
    private lazy var engine = TypingEngine { [unowned self] in self.textDocumentProxy }
    private let translator = Translator()

    private var source = Lang(id: UserDefaults.standard.string(forKey: "source") ?? "en")
    private var target = Lang(id: UserDefaults.standard.string(forKey: "target") ?? "ar")
    private var languages: [Lang] = []
    private var pickingSource = false

    private var debounce: Task<Void, Never>?
    private var previewBusy = false
    private var previewAgain = false
    private var undoState: (original: String, translated: String)? { didSet { bar.setAction(undo: undoState != nil) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        picker.dataSource = self
        picker.delegate = self
        picker.isHidden = true
        picker.backgroundColor = .clear
        for subview in [keys, bar, picker] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        view.bringSubviewToFront(keys) // Letter popups may overlap the suggestions.
        view.bringSubviewToFront(picker)
        let height = view.heightAnchor.constraint(equalToConstant: 294)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            height,
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 78),
            keys.topAnchor.constraint(equalTo: bar.bottomAnchor),
            keys.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keys.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keys.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            picker.topAnchor.constraint(equalTo: keys.topAnchor),
            picker.leadingAnchor.constraint(equalTo: keys.leadingAnchor),
            picker.trailingAnchor.constraint(equalTo: keys.trailingAnchor),
            picker.bottomAnchor.constraint(equalTo: keys.bottomAnchor),
        ])

        keys.delegate = self
        engine.onShift = { [weak self] in self?.keys.shift = $0 }
        engine.onSuggestions = { [weak self] in self?.bar.setSuggestions($0) }
        engine.onEdit = { [weak self] in self?.schedulePreview() }
        bar.onSuggestion = { [weak self] in self?.undoState = nil; self?.engine.choose($0) }
        bar.sourceButton.addAction(UIAction { [weak self] _ in self?.togglePicker(source: true) }, for: .touchUpInside)
        bar.targetButton.addAction(UIAction { [weak self] _ in self?.togglePicker(source: false) }, for: .touchUpInside)
        bar.swapButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.setLanguages(self.target, self.source)
        }, for: .touchUpInside)
        bar.actionButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.undoState == nil { self.translateNow() } else { self.undo() }
        }, for: .touchUpInside)
        requestSupplementaryLexicon { [weak self] lexicon in
            let entries = lexicon.entries
            DispatchQueue.main.async { self?.engine.speller.setLexicon(entries) }
        }
        applyLanguages()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        keys.showsGlobe = needsInputModeSwitchKey
        engine.externalChange()
        schedulePreview()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Without this, iOS holds back touches near the screen edges and Q, A and P feel slow.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        keys.cancelAll()
        debounce?.cancel()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        engine.externalChange()
        if let undoState, !matches(engine.context, undoState.translated) { self.undoState = nil }
        schedulePreview()
    }

    // MARK: Languages

    private func setLanguages(_ newSource: Lang, _ newTarget: Lang) {
        source = newSource
        target = newTarget
        UserDefaults.standard.set(source.id, forKey: "source")
        UserDefaults.standard.set(target.id, forKey: "target")
        applyLanguages()
    }

    private func applyLanguages() {
        undoState = nil
        translator.setLanguages()
        engine.speller.setLanguage(source.id)
        keys.layout = KeyLayout.letters(for: source.id)
        keys.spaceTitle = source.name
        bar.setLanguages(source, target)
        schedulePreview()
    }

    private func togglePicker(source: Bool) {
        if !picker.isHidden, pickingSource == source { closePicker(); return }
        pickingSource = source
        picker.isHidden = false
        keys.isHidden = true
        picker.reloadData()
        guard languages.isEmpty else { return }
        Task {
            languages = await Lang.supported()
            picker.reloadData()
        }
    }

    private func closePicker() {
        picker.isHidden = true
        keys.isHidden = false
    }

    // MARK: Translation

    private var allowsLivePreview: Bool {
        let info = ProcessInfo.processInfo
        return !info.isLowPowerModeEnabled && info.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }

    /// Waits for a pause in typing before translating, so fast typing costs nothing.
    private func schedulePreview() {
        debounce?.cancel()
        guard undoState == nil else { return }
        debounce = Task {
            try? await Task.sleep(for: .milliseconds(650))
            if !Task.isCancelled { await updatePreview() }
        }
    }

    private func updatePreview() async {
        guard !previewBusy else { previewAgain = true; return }
        previewBusy = true
        defer { previewBusy = false }
        repeat {
            previewAgain = false
            guard undoState == nil else { return }
            let text = engine.context.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { bar.setPreview("Type to translate", hint: true); return }
            guard allowsLivePreview else { bar.setPreview("Live preview paused to cool down", hint: true); return }
            do {
                let result = try await translator.translate(text, from: source, to: target)
                if undoState == nil, !previewAgain { bar.setPreview(result, rtl: target.isRTL) }
            } catch is CancellationError {
            } catch { show(error) }
        } while previewAgain
    }

    private func translateNow() {
        let original = engine.context
        let body = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        debounce?.cancel()
        Task {
            do {
                let result = try await translator.translate(body, from: source, to: target)
                // Leave the text alone if it changed while we waited.
                guard engine.context == original, undoState == nil else { return }
                engine.replaceContext(original, with: result)
                undoState = (original, result)
                bar.setPreview(original, rtl: source.isRTL, hint: true)
            } catch { show(error) }
        }
    }

    private func undo() {
        guard let state = undoState else { return }
        undoState = nil
        guard matches(engine.context, state.translated) else { return }
        engine.replaceContext(state.translated, with: state.original)
    }

    private func matches(_ context: String, _ text: String) -> Bool {
        !context.isEmpty && (text.hasSuffix(context) || context.hasSuffix(text))
    }

    private func show(_ error: Error) {
        let e = error as NSError
        bar.setPreview("\(error.localizedDescription) [\(e.code)]", error: true)
    }
}

extension KeyboardViewController: KeysViewDelegate {
    func keyPressed(_ kind: KeyKind) {
        if kind != .shift, undoState != nil { undoState = nil }
        switch kind {
        case .char(let c): engine.type(c)
        case .space: engine.space()
        case .enter: engine.newline()
        case .delete: engine.delete()
        case .shift: engine.tapShift()
        case .globe: advanceToNextInputMode()
        case .page: break
        }
    }

    func deleteHeld(words: Bool) { if words { engine.deleteWord() } else { engine.delete() } }
    func cursorMoved(by offset: Int) { engine.moveCursor(offset) }

    func keyTouchedDown(_ kind: KeyKind) {
        guard hasFullAccess else { return } // iOS only allows key sounds with Full Access.
        switch kind {
        case .char: AudioServicesPlaySystemSound(1104)
        case .delete: AudioServicesPlaySystemSound(1155)
        default: AudioServicesPlaySystemSound(1156)
        }
    }
}

extension KeyboardViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { languages.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "language")
            ?? UITableViewCell(style: .default, reuseIdentifier: "language")
        let lang = languages[indexPath.row]
        cell.backgroundColor = .clear
        cell.textLabel?.text = lang.name
        cell.accessoryType = lang == (pickingSource ? source : target) ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let lang = languages[indexPath.row]
        if pickingSource { setLanguages(lang, lang == target ? source : target) }
        else { setLanguages(lang == source ? target : source, lang) }
        closePicker()
    }
}
