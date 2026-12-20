import Foundation

enum AppLanguage: String, Codable, CaseIterable {
    case system = "system"
    case english = "en"
    case spanish = "es"

    var displayName: String {
        switch self {
        case .system: return L10n.isSpanish ? "Automático (Sistema)" : "Automatic (System)"
        case .english: return "English"
        case .spanish: return "Español"
        }
    }
}

/// Lightweight bilingual localization helper supporting English and Spanish simultaneously (iOS 12+).
enum L10n {
    static var isSpanish: Bool {
        switch LibraryStore.shared.appLanguage {
        case .spanish:
            return true
        case .english:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("es")
        }
    }

    static func t(_ en: String, _ es: String) -> String {
        return isSpanish ? es : en
    }
}
