import UIKit

/// Autocorrect and word suggestions, on top of iOS's built-in spell checker.
@MainActor
final class Speller {
    struct Result {
        var word = ""
        var correction: String?
        var suggestions: [String] = []
    }

    private let checker = UITextChecker()
    private var language: String?
    private var isEnglish = true
    private var positions = KeyLayout.letters(for: "en").positions
    private var lexicon: [String: String] = [:]
    private var ignored = Set(UserDefaults.standard.stringArray(forKey: "ignoredWords") ?? [])
    private var last = Result()

    private static let english = [
        "i": "I", "im": "I'm", "ive": "I've", "dont": "don't", "cant": "can't", "didnt": "didn't",
        "doesnt": "doesn't", "isnt": "isn't", "wasnt": "wasn't", "wouldnt": "wouldn't",
        "couldnt": "couldn't", "shouldnt": "shouldn't", "havent": "haven't", "arent": "aren't",
        "youre": "you're", "theyre": "they're", "thats": "that's", "whats": "what's",
    ]

    func setLanguage(_ id: String) {
        let code = String(id.prefix(2))
        let available = UITextChecker.availableLanguages
        let preferred = ["en": "en_US", "fr": "fr_FR", "nl": "nl_NL", "es": "es_ES", "de": "de_DE"][code]
        language = available.first { $0 == preferred }
            ?? available.first { $0 == code || $0.hasPrefix(code + "_") || $0.hasPrefix(code + "-") }
        isEnglish = code == "en"
        positions = KeyLayout.letters(for: id).positions
        last = Result()
    }

    func setLexicon(_ entries: [UILexiconEntry]) {
        for entry in entries { lexicon[entry.userInput.lowercased()] = entry.documentText }
        last = Result()
    }

    func ignore(_ word: String) {
        ignored.insert(word.lowercased())
        UserDefaults.standard.set(Array(ignored.suffix(500)), forKey: "ignoredWords")
        last = Result()
    }

    func evaluate(_ word: String) -> Result {
        if word == last.word { return last }
        last = compute(word)
        return last
    }

    private func compute(_ word: String) -> Result {
        guard !word.isEmpty else { return Result() }
        let lower = word.lowercased()
        var result = Result(word: word, suggestions: [word])
        guard !ignored.contains(lower) else { return result }
        if isEnglish, let fixed = Self.english[lower], fixed != word {
            return corrected(word, fixed)
        }
        let isAcronym = word.count > 1 && word == word.uppercased()
        guard let language, !isAcronym else { return result }

        let range = NSRange(location: 0, length: (word as NSString).length)
        let misspelled = checker.rangeOfMisspelledWord(
            in: word, range: range, startingAt: 0, wrap: false, language: language).location != NSNotFound

        if let entry = lexicon[lower], entry != word, misspelled || entry.lowercased() != lower {
            return corrected(word, entry)
        }
        let completions = (checker.completions(forPartialWordRange: range, in: word, language: language) ?? [])
            .filter { $0.lowercased() != lower }
            .enumerated().sorted { ($0.element.count, $0.offset) < ($1.element.count, $1.offset) }
            .map { matchCase($0.element, word) }

        guard misspelled, word.count > 1 else {
            result.suggestions += completions.prefix(2)
            return result
        }
        let ranked = (checker.guesses(forWordRange: range, in: word, language: language) ?? [])
            .map { ($0, distance(lower, $0.lowercased())) }
            .enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }
            .map(\.element)
        let limit = word.count <= 3 ? 0.7 : word.count <= 5 ? 1.1 : 1.8
        if let best = ranked.first, best.1 <= limit {
            result.correction = matchCase(best.0, word)
        }
        var options = ranked.map { matchCase($0.0, word) }
        options.insert(contentsOf: completions.prefix(1), at: min(1, options.count))
        for option in options where !result.suggestions.contains(option) && result.suggestions.count < 3 {
            result.suggestions.append(option)
        }
        return result
    }

    private func corrected(_ word: String, _ fixed: String) -> Result {
        let text = matchCase(fixed, word)
        guard text != word else { return Result(word: word, suggestions: [word]) }
        return Result(word: word, correction: text, suggestions: [word, text])
    }

    private func matchCase(_ text: String, _ model: String) -> String {
        guard let first = model.first, first.isUppercase else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Edit distance where likely slips (neighbouring key, missing accent) cost less.
    func distance(_ a: String, _ b: String) -> Double {
        let a = Array(a), b = Array(b)
        if a.isEmpty || b.isEmpty { return Double(max(a.count, b.count)) }
        var d = Array(repeating: Array(repeating: 0.0, count: b.count + 1), count: a.count + 1)
        for i in 1...a.count { d[i][0] = Double(i) * 0.9 }
        for j in 1...b.count { d[0][j] = d[0][j - 1] + insertCost(b[j - 1]) }
        for i in 1...a.count {
            for j in 1...b.count {
                var best = min(d[i - 1][j] + 0.9, d[i][j - 1] + insertCost(b[j - 1]),
                               d[i - 1][j - 1] + substituteCost(a[i - 1], b[j - 1]))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1], a[i - 1] != a[i - 2] {
                    best = min(best, d[i - 2][j - 2] + 0.45)
                }
                d[i][j] = best
            }
        }
        return d[a.count][b.count]
    }

    private func insertCost(_ c: Character) -> Double {
        c == "'" || c == "’" ? 0.2 : c == " " ? 0.7 : 0.9
    }

    private func substituteCost(_ a: Character, _ b: Character) -> Double {
        if a == b { return 0 }
        let fold: (Character) -> String = { String($0).folding(options: .diacriticInsensitive, locale: nil) }
        if fold(a) == fold(b) { return 0.2 }
        guard let p = positions[a], let q = positions[b] else { return 1 }
        return hypot(p.x - q.x, p.y - q.y) <= 1.2 ? 0.5 : 1
    }
}
