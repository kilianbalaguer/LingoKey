import Foundation
import Translation

/// Translates sentence by sentence and remembers finished ones, so only new text costs work.
@MainActor
final class Translator {
    private var session: TranslationSession?
    private var cache: [String: String] = [:]

    func setLanguages() {
        session = nil
        cache = [:]
    }

    func translate(_ text: String, from source: Lang, to target: Lang) async throws -> String {
        var output = ""
        for (sentence, separator) in Self.split(text) {
            if sentence.isEmpty { output += separator; continue }
            if let known = cache[sentence] { output += known + separator; continue }
            let active = session ?? TranslationSession(installedSource: source.language, target: target.language)
            session = active
            do {
                let result = try await active.translate(sentence).targetText
                try Task.checkCancellation()
                if cache.count > 200 { cache = [:] }
                if active === session { cache[sentence] = result }
                output += result + separator
            } catch {
                if active === session { session = nil }
                throw error
            }
        }
        return output
    }

    static func split(_ text: String) -> [(sentence: String, separator: String)] {
        var parts: [(sentence: String, separator: String)] = []
        var sentence = "", separator = ""
        for c in text {
            if !separator.isEmpty && !c.isWhitespace {
                parts.append((sentence, separator))
                sentence = ""
                separator = ""
            }
            let ends = sentence.isEmpty || ".!?؟".contains(sentence.last ?? " ") || c.isNewline
            if c.isWhitespace && (ends || !separator.isEmpty) { separator.append(c) } else { sentence.append(c) }
        }
        if !sentence.isEmpty || !separator.isEmpty { parts.append((sentence, separator)) }
        return parts
    }
}
