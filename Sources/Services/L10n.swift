import Foundation

enum AppLanguage: String, Codable, CaseIterable {
    case system = "system"
    case english = "en"
    case spanish = "es"
    case french = "fr"
    case portuguese = "pt"
    case german = "de"
    case italian = "it"
    case japanese = "ja"
    case korean = "ko"

    var displayName: String {
        switch self {
        case .system: return L10n.t("Automatic (System)", "Automático (Sistema)")
        case .english: return "English"
        case .spanish: return "Español"
        case .french: return "Français"
        case .portuguese: return "Português"
        case .german: return "Deutsch"
        case .italian: return "Italiano"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        }
    }
}

/// Multi-language localization helper (iOS 12+) supporting English, Spanish, French, Portuguese, German, Italian, Japanese & Korean.
enum L10n {
    private static let supportedCodes = ["en", "es", "fr", "pt", "de", "it", "ja", "ko"]

    private static let table: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "L10nStrings", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]] else {
            return [:]
        }
        return parsed
    }()

    static var activeCode: String {
        let selected = LibraryStore.shared.appLanguage
        if selected != .system {
            return selected.rawValue
        }
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        for code in supportedCodes {
            if preferred.hasPrefix(code) {
                return code
            }
        }
        return "en"
    }

    static var isSpanish: Bool {
        return activeCode == "es"
    }

    static func t(_ en: String, _ es: String) -> String {
        let code = activeCode
        if code == "en" { return en }
        if code == "es" { return es }
        return table[code]?[en] ?? en
    }
}
