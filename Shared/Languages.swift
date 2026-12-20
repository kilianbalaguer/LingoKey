import Foundation
import Translation

struct Lang: Identifiable, Hashable {
    let id: String
    var language: Locale.Language { Locale.Language(identifier: id) }
    var name: String { Locale.current.localizedString(forIdentifier: id) ?? id }
    var isRTL: Bool { language.characterDirection == .rightToLeft }

    /// Every language Apple's translator offers on this iOS version.
    static func supported() async -> [Lang] {
        let all = await LanguageAvailability().supportedLanguages
        return Set(all.map(\.minimalIdentifier)).map { Lang(id: $0) }
            .sorted { $0.name < $1.name }
    }
}
