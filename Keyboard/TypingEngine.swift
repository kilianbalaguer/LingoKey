import UIKit

/// Turns key presses into text: capitals, autocorrect, double-space period, undoing corrections.
@MainActor
final class TypingEngine {
    enum Shift { case off, on, locked }

    let speller = Speller()
    var onShift: (Shift) -> Void = { _ in }
    var onSuggestions: (Speller.Result) -> Void = { _ in }
    var onEdit: () -> Void = {}

    private(set) var shift: Shift = .on { didSet { if shift != oldValue { onShift(shift) } } }
    private let proxy: () -> UITextDocumentProxy
    private var shadow = ""
    private var lastEdit = Date.distantPast
    private var lastShiftTap = Date.distantPast
    private var lastSpace = Date.distantPast
    private var lastCorrection: (original: String, inserted: String)?
    private var autoSpaced = false
    private var settle: Task<Void, Never>?
    private var suggest: Task<Void, Never>?

    init(proxy: @escaping () -> UITextDocumentProxy) { self.proxy = proxy }

    /// Text before the cursor. The app reports it late, so just after an edit we trust our own copy.
    var context: String {
        if Date().timeIntervalSince(lastEdit) > 0.3 { shadow = proxy().documentContextBeforeInput ?? "" }
        return shadow
    }

    var currentWord: String {
        String(context.reversed().prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed())
    }

    private var autocorrects: Bool {
        let p = proxy()
        if p.autocorrectionType == UITextAutocorrectionType.no { return false }
        return ![UIKeyboardType.emailAddress, .URL, .webSearch].contains(p.keyboardType ?? .default)
    }

    // MARK: Keys

    func type(_ text: String) {
        let out = shift == .off ? text : text.uppercased()
        if let c = text.first, ".,!?;:)".contains(c) {
            if autoSpaced, context.hasSuffix(" ") { remove(1) }
            else { autocorrect(before: out) }
            insert(out)
        } else {
            lastCorrection = nil
            insert(out)
        }
        autoSpaced = false
        edited()
    }

    func space() {
        let text = context
        let now = Date()
        if now.timeIntervalSince(lastSpace) < 0.7, text.hasSuffix(" "), let c = text.dropLast().last,
           c.isLetter || c.isNumber {
            remove(1)
            insert(". ")
            lastSpace = .distantPast
            lastCorrection = nil
        } else {
            autocorrect(before: " ")
            insert(" ")
            lastSpace = now
        }
        autoSpaced = false
        edited()
    }

    func newline() {
        autocorrect(before: "\n")
        insert("\n")
        edited()
    }

    func delete() {
        if let fix = lastCorrection, context.hasSuffix(fix.inserted) {
            remove(fix.inserted.count)
            insert(fix.original)
            speller.ignore(fix.original)
        } else {
            remove(1)
        }
        lastCorrection = nil
        autoSpaced = false
        edited()
    }

    func deleteWord() {
        let text = context
        var count = text.reversed().prefix { $0.isWhitespace }.count
        count += text.dropLast(count).reversed().prefix { !$0.isWhitespace }.count
        remove(max(1, count))
        lastCorrection = nil
        edited()
    }

    func tapShift() {
        let now = Date()
        if now.timeIntervalSince(lastShiftTap) < 0.3 { shift = .locked }
        else { shift = shift == .off ? .on : .off }
        lastShiftTap = now
    }

    func choose(_ suggestion: String) {
        let word = currentWord
        if suggestion == word { speller.ignore(word) }
        remove(word.count)
        insert(suggestion + " ")
        lastCorrection = nil
        autoSpaced = true
        edited()
    }

    func moveCursor(_ offset: Int) {
        proxy().adjustTextPosition(byCharacterOffset: offset)
        lastEdit = .distantPast
        lastCorrection = nil
    }

    func replaceContext(_ old: String, with new: String) {
        remove(old.count)
        insert(new)
        lastCorrection = nil
        edited()
    }

    /// The app changed the text or the cursor moved.
    func externalChange() {
        guard Date().timeIntervalSince(lastEdit) > 0.3 else { return }
        refresh()
    }

    // MARK: Editing

    private func insert(_ text: String) {
        shadow = context + text
        lastEdit = Date()
        proxy().insertText(text)
    }

    private func remove(_ count: Int) {
        guard count > 0 else { return }
        shadow = String(context.dropLast(count))
        lastEdit = Date()
        for _ in 0..<count { proxy().deleteBackward() }
    }

    private func autocorrect(before terminator: String) {
        lastCorrection = nil
        guard autocorrects else { return }
        let word = currentWord
        guard let fixed = speller.evaluate(word).correction else { return }
        remove(word.count)
        insert(fixed)
        lastCorrection = (word, fixed + terminator)
    }

    private func edited() {
        refresh()
        onEdit()
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { refresh() }
        }
    }

    private func refresh() {
        if shift != .locked { shift = shouldCapitalize(context) ? .on : .off }
        suggest?.cancel()
        suggest = Task {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            onSuggestions(autocorrects ? speller.evaluate(currentWord) : Speller.Result())
        }
    }

    private func shouldCapitalize(_ text: String) -> Bool {
        let mode = proxy().autocapitalizationType ?? UITextAutocapitalizationType.sentences
        if mode == UITextAutocapitalizationType.none { return false }
        guard let last = text.last else { return true }
        if last.isNewline { return true }
        guard last.isWhitespace else { return false }
        if mode == .words { return true }
        guard let end = text.last(where: { !$0.isWhitespace }) else { return true }
        return ".!?".contains(end)
    }
}
