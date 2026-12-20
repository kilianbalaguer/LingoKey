import Foundation

enum KeyKind: Equatable {
    case char(String)
    case shift, delete, space, enter, globe
    case page(KeyPage)
}

enum KeyPage { case letters, numbers, symbols }

/// Letter arrangement for the language being typed, like the system keyboards.
struct KeyLayout {
    let rows: [[String]]

    static func letters(for languageID: String) -> KeyLayout {
        switch languageID.prefix(2) {
        case "fr": return KeyLayout("azertyuiop", "qsdfghjklm", "wxcvbn'")
        case "de": return KeyLayout("qwertzuiop", "asdfghjkl", "yxcvbnm")
        default: return KeyLayout("qwertyuiop", "asdfghjkl", "zxcvbnm")
        }
    }

    static let numbers = KeyLayout("1234567890", "-/:;()€&@\"", ".,?!'")
    static let symbols = KeyLayout("[]{}#%^*+=", "_\\|~<>$£¥•", ".,?!'")

    private init(_ a: String, _ b: String, _ c: String) {
        rows = [a, b, c].map { $0.map { String($0) } }
    }

    static let alternates: [String: String] = [
        "a": "àâäáæãå", "c": "çćč", "e": "éèêëē", "i": "îïíì", "l": "ł", "n": "ñń",
        "o": "ôöóòœõø", "s": "ßśš", "u": "ùûüú", "y": "ÿý", "z": "žźż",
        "'": "’‘`", "\"": "«»„“”", "?": "¿", "!": "¡", ".": "…", "-": "–—", "€": "$£¥", "0": "°",
    ]

    /// Key positions, used to judge how likely one letter was hit instead of another.
    var positions: [Character: (x: Double, y: Double)] {
        var result: [Character: (x: Double, y: Double)] = [:]
        for (y, row) in rows.enumerated() {
            let inset = Double(10 - row.count) / 2
            for (x, key) in row.enumerated() { result[Character(key)] = (Double(x) + inset, Double(y)) }
        }
        return result
    }
}
