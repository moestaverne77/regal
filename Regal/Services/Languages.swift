import Foundation

/// Sprachen als ISO-639-1-Codes („de“, „en“ …). Die Liste kommt aus dem System, die Namen erscheinen in der Sprache der App.
/// Gespeichert wird nur der Code, damit die Zuordnung eindeutig bleibt, egal wie ein Anbieter die Sprache schreibt.
enum Languages {
    struct Entry: Identifiable, Hashable {
        let code: String
        let name: String
        var id: String { code }
    }

    static let common = ["de", "en", "fr", "es", "it", "nl", "pt", "pl", "ru", "sv", "da", "no", "fi", "cs", "tr", "ja", "zh", "la", "el"]

    static let all: [Entry] = {
        let codes = Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter { $0.count == 2 }
        return Set(codes).compactMap { c in
            Locale.current.localizedString(forLanguageCode: c).map { Entry(code: c, name: $0) }
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }()

    static let frequent: [Entry] = common.compactMap { c in all.first { $0.code == c } }

    /// Anzeigename zu einem Code, leer wenn keine Sprache gesetzt ist.
    static func name(_ code: String) -> String {
        guard !code.isEmpty else { return "" }
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    /// Dreibuchstabige Codes der Bibliotheken (ISO 639-2/B und /T) auf den zweibuchstabigen abbilden.
    private static let alpha3: [String: String] = [
        "ger": "de", "deu": "de", "eng": "en", "fre": "fr", "fra": "fr", "spa": "es", "ita": "it", "dut": "nl", "nld": "nl",
        "por": "pt", "pol": "pl", "rus": "ru", "swe": "sv", "dan": "da", "nor": "no", "nob": "no", "fin": "fi", "cze": "cs", "ces": "cs",
        "tur": "tr", "jpn": "ja", "chi": "zh", "zho": "zh", "lat": "la", "gre": "el", "ell": "el", "ara": "ar", "heb": "he",
        "hun": "hu", "ice": "is", "isl": "is", "rum": "ro", "ron": "ro", "slo": "sk", "slk": "sk", "per": "fa", "fas": "fa",
        "hrv": "hr", "srp": "sr", "ukr": "uk", "bul": "bg", "kor": "ko", "hin": "hi", "slv": "sl", "cat": "ca", "lit": "lt",
        "lav": "lv", "est": "et", "alb": "sq", "sqi": "sq", "arm": "hy", "hye": "hy", "baq": "eu", "eus": "eu", "wel": "cy", "cym": "cy",
        "gle": "ga", "tha": "th", "vie": "vi", "ind": "id", "mac": "mk", "mkd": "mk", "bos": "bs", "yid": "yi", "epo": "eo",
    ]

    /// Macht aus „ger“, „DE“, „de-DE“ oder „Deutsch“ den Code „de“. Unbekanntes ergibt einen leeren Text.
    static func normalize(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return "" }
        let base = s.split(whereSeparator: { "-_".contains($0) }).first.map(String.init) ?? s
        if base.count == 2, all.contains(where: { $0.code == base }) { return base }
        if let c = alpha3[base] { return c }
        if base.count == 3, let c = Locale.LanguageCode(base).identifier(.alpha2) { return c }
        return all.first { $0.name.lowercased() == s }?.code
            ?? ["de": "deutsch", "en": "english", "fr": "français"].first { $0.value == s }?.key ?? ""
    }
}
