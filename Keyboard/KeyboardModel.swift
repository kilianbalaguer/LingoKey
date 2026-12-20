import os
import SwiftUI
import Translation
import UIKit

@MainActor
final class KeyboardModel: ObservableObject {
    enum Picking { case source, target }

    @Published var source: Lang { didSet { UserDefaults.standard.set(source.id, forKey: "source"); languageChanged() } }
    @Published var target: Lang { didSet { UserDefaults.standard.set(target.id, forKey: "target"); languageChanged() } }
    @Published var languages: [Lang] = []
    @Published var picking: Picking?
    @Published var preview = ""
    @Published var info = "Type something"
    @Published var isError = false
    @Published var shift = true
    @Published var symbols = false
    @Published var showsGlobe = false
    @Published private(set) var undoState: (original: String, translated: String)?

    private weak var controller: UIInputViewController?
    private var session: TranslationSession?
    private var previewTask: Task<Void, Never>?
    private var previewedText = ""
    private var isReplacing = false

    init(controller: UIInputViewController) {
        self.controller = controller
        source = Lang(id: UserDefaults.standard.string(forKey: "source") ?? "en")
        target = Lang(id: UserDefaults.standard.string(forKey: "target") ?? "ar")
        Task { languages = await Lang.supported() }
    }

    private var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }
    private var context: String { proxy?.documentContextBeforeInput ?? "" }

    // MARK: Typing

    func type(_ text: String) {
        undoState = nil
        proxy?.insertText(shift && !symbols ? text.uppercased() : text)
        shift = false
        changedSoon()
    }

    func space() { undoState = nil; proxy?.insertText(" "); changedSoon() }
    func newline() { undoState = nil; proxy?.insertText("\n"); changedSoon() }
    func delete() { undoState = nil; proxy?.deleteBackward(); changedSoon() }
    func nextKeyboard() { controller?.advanceToNextInputMode() }

    private func changedSoon() {
        DispatchQueue.main.async { [weak self] in self?.contextChanged() }
    }

    // MARK: Languages

    func pick(_ lang: Lang) {
        if picking == .source {
            if lang == target { target = source }
            source = lang
        } else {
            if lang == source { source = target }
            target = lang
        }
        picking = nil
    }

    func swap() {
        let old = source
        source = target
        target = old
    }

    private func languageChanged() {
        session = nil
        previewedText = ""
        preview = ""
        contextChanged()
    }

    // MARK: Translating

    func contextChanged() {
        guard !isReplacing else { return }
        let text = context
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || ".!?\n".contains(trimmed.last ?? " ") && text.last?.isWhitespace == true {
            shift = true
        }
        if trimmed.isEmpty {
            previewTask?.cancel()
            previewedText = ""
            preview = ""
            isError = false
            info = "Type something"
            return
        }
        // After a replace, the field holds the translation: don't re-translate it.
        if let undoState, text == undoState.translated || undoState.translated.hasSuffix(text) { return }
        guard text != previewedText else { return }
        previewTask?.cancel()
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            _ = await translate(text)
        }
    }

    private func translate(_ text: String) async -> String? {
        guard source != target else { return nil }
        let started = Date()
        let active = session ?? TranslationSession(installedSource: source.language, target: target.language)
        session = active
        do {
            let result = try await active.translate(text).targetText
            guard !Task.isCancelled else { return nil }
            previewedText = text
            preview = result
            isError = false
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            let free = os_proc_available_memory() / 1_048_576
            info = "\(ms) ms · \(free) MB free"
            return result
        } catch {
            guard !Task.isCancelled else { return nil }
            session = nil
            previewedText = ""
            preview = ""
            isError = true
            let e = error as NSError
            info = "\(error.localizedDescription) [\(e.domain) \(e.code)]"
            return nil
        }
    }

    /// Replaces the text before the cursor with its translation.
    func translateAndReplace() {
        let original = context
        guard !isReplacing, undoState == nil,
              !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        previewTask?.cancel()
        Task {
            let ready = original == previewedText && !preview.isEmpty
            let translated: String?
            if ready { translated = preview } else { translated = await translate(original) }
            // Only replace if nothing changed while we waited.
            guard let translated, context == original else { return }
            replace(original, with: translated)
            undoState = (original, translated)
        }
    }

    func undo() {
        guard let state = undoState, !context.isEmpty, state.translated.hasSuffix(context) || context.hasSuffix(state.translated) else {
            undoState = nil
            return
        }
        replace(state.translated, with: state.original)
        undoState = nil
        changedSoon()
    }

    private func replace(_ old: String, with new: String) {
        isReplacing = true
        for _ in old { proxy?.deleteBackward() }
        proxy?.insertText(new)
        DispatchQueue.main.async { [weak self] in self?.isReplacing = false }
    }
}
