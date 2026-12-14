import Foundation

enum LeserModus: String, CaseIterable, Identifiable, Codable {
    case webtoon, rechtsNachLinks, linksNachRechts, pdf, epub
    var id: String { rawValue }

    var titel: String {
        switch self {
        case .webtoon: return String(localized: "Webtoon (vertikal)")
        case .rechtsNachLinks: return String(localized: "Manga (rechts → links)")
        case .linksNachRechts: return String(localized: "Comic (links → rechts)")
        case .pdf: return String(localized: "PDF")
        case .epub: return String(localized: "Buch (EPUB)")
        }
    }

    /// Modi, zwischen denen man bei Bilder-Inhalten wählen kann.
    static let bildModi: [LeserModus] = [.webtoon, .rechtsNachLinks, .linksNachRechts]

    /// Standard je Bibliothek: Webtoon-Bibliotheken (Name enthält „Webtoon“) vertikal,
    /// Manga rechts→links, alles andere links→rechts.
    static func standard(bibliotheksTyp: BibliotheksTyp?, bibliotheksName: String?) -> LeserModus {
        if bibliotheksName?.localizedCaseInsensitiveContains("webtoon") == true { return .webtoon }
        return bibliotheksTyp == .manga ? .rechtsNachLinks : .linksNachRechts
    }

    /// Ergebnis: Format schlägt alles (EPUB/PDF), dann Reihe, dann Bibliothek, dann Standard.
    static func bestimme(format: MangaFormat?, reihe: LeserModus?, bibliothek: LeserModus?,
                         bibliotheksTyp: BibliotheksTyp?, bibliotheksName: String?) -> LeserModus {
        if format == .epub { return .epub }
        if format == .pdf { return .pdf }
        if let r = reihe, bildModi.contains(r) { return r }
        if let b = bibliothek, bildModi.contains(b) { return b }
        return standard(bibliotheksTyp: bibliotheksTyp, bibliotheksName: bibliotheksName)
    }
}

/// Einstellungen pro Bibliothek und pro Reihe (lokal auf dem Gerät).
enum LeserVorgaben {
    private static let ablage = UserDefaults.standard

    static func bibliothek(_ id: Int) -> LeserModus? {
        ablage.string(forKey: "modus.bibliothek.\(id)").flatMap(LeserModus.init(rawValue:))
    }
    static func setzeBibliothek(_ id: Int, _ m: LeserModus?) { ablage.set(m?.rawValue, forKey: "modus.bibliothek.\(id)") }

    static func reihe(_ id: Int) -> LeserModus? {
        ablage.string(forKey: "modus.reihe.\(id)").flatMap(LeserModus.init(rawValue:))
    }
    static func setzeReihe(_ id: Int, _ m: LeserModus?) { ablage.set(m?.rawValue, forKey: "modus.reihe.\(id)") }
}
