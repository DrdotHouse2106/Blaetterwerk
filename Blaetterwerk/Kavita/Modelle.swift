import Foundation

// Ausschnitte der Kavita-DTOs (geprüft gegen Kavita v0.9.1.4). Nur benötigte Felder,
// alle optional bzw. mit Standardwert, damit neue Serverfelder nichts kaputt machen.

enum BibliotheksTyp: Int, Codable, CaseIterable {
    case manga = 0, comic = 1, buch = 2, bild = 3, lightNovel = 4, comicVine = 5
}

enum MangaFormat: Int, Codable {
    case bild = 0, archiv = 1, unbekannt = 2, epub = 3, pdf = 4
}

struct Benutzer: Codable {
    var id: Int?
    var username: String?
    var token: String?
    var refreshToken: String?
    var apiKey: String?
    var kavitaVersion: String?
}

struct Bibliothek: Codable, Identifiable, Hashable {
    var id: Int
    var name: String?
    var type: BibliotheksTyp?
}

struct Reihe: Codable, Identifiable, Hashable {
    var id: Int
    var name: String?
    var localizedName: String?
    var pages: Int?
    var pagesRead: Int?
    var format: MangaFormat?
    var libraryId: Int?
    var libraryName: String?

    var titel: String { (localizedName?.isEmpty == false ? localizedName : name) ?? "?" }
    var fortschritt: Double {
        guard let p = pages, p > 0 else { return 0 }
        return Double(pagesRead ?? 0) / Double(p)
    }
}

struct Kapitel: Codable, Identifiable, Hashable {
    var id: Int
    var range: String?
    var title: String?
    var titleName: String?
    var pages: Int?
    var pagesRead: Int?
    var isSpecial: Bool?
    var volumeId: Int?
    var format: MangaFormat?
    var files: [Datei]?

    struct Datei: Codable, Hashable { var filePath: String? }
    /// Dateiname ohne Endung (erste Datei), z. B. „… Vol. 03“.
    var dateiName: String? {
        files?.first?.filePath.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
    }

    var gelesen: Bool { (pages ?? 0) > 0 && (pagesRead ?? 0) >= (pages ?? 0) }
    var anzeigeName: String {
        if let t = titleName, !t.isEmpty { return t }
        if let t = title, !t.isEmpty { return t }
        return range ?? "\(id)"
    }
}

struct Band: Codable, Identifiable, Hashable {
    var id: Int
    var name: String?
    var minNumber: Double?
    var pages: Int?
    var pagesRead: Int?
    var chapters: [Kapitel]?
}

struct ReihenDetail: Codable {
    var specials: [Kapitel]?
    var chapters: [Kapitel]?
    var volumes: [Band]?
    var libraryType: BibliotheksTyp?

    /// Neueste Ausgabe, wenn die Reihe nur aus Heften mit Datum oder Nummer besteht (Zeitschrift, Zeitung).
    var neuesteAusgabe: Kapitel? {
        guard (volumes ?? []).isEmpty, (chapters ?? []).isEmpty else { return nil }
        return Kapitel.ausgabenSortiert(specials ?? []).first { $0.ausgabenSchluessel != nil }
    }
}

struct SeitenMass: Codable, Hashable {
    var width: Int
    var height: Int
    var pageNumber: Int
    var isWide: Bool?
}

struct KapitelInfo: Codable {
    var chapterNumber: String?
    var volumeNumber: String?
    var volumeId: Int
    var seriesName: String?
    var seriesFormat: MangaFormat?
    var seriesId: Int
    var libraryId: Int
    var libraryType: BibliotheksTyp?
    var chapterTitle: String?
    var title: String?
    var subtitle: String?
    var pages: Int
    var pageDimensions: [SeitenMass]?
}

struct BuchInfo: Codable {
    var bookTitle: String?
    var seriesId: Int
    var volumeId: Int
    var libraryId: Int
    var pages: Int
}

struct BuchKapitel: Codable, Identifiable, Hashable {
    var title: String?
    var page: Int
    var children: [BuchKapitel]?
    var id: String { "\(page)-\(title ?? "")" }
    var kinder: [BuchKapitel]? { (children?.isEmpty ?? true) ? nil : children }
}

struct Lesestand: Codable, Hashable {
    var volumeId: Int
    var chapterId: Int
    var pageNum: Int
    var seriesId: Int
    var libraryId: Int
    var bookScrollId: String?
    var lastModifiedUtc: String?
}

struct SuchErgebnis: Codable {
    var series: [SuchReihe]?
}

struct SuchReihe: Codable, Identifiable, Hashable {
    var seriesId: Int
    var name: String?
    var localizedName: String?
    var libraryId: Int?
    var libraryName: String?
    var format: MangaFormat?
    var id: Int { seriesId }
    var alsReihe: Reihe { Reihe(id: seriesId, name: name, localizedName: localizedName, format: format, libraryId: libraryId, libraryName: libraryName) }
}

// Filter für /api/Series/v2 (SeriesFilterV2Dto)
struct ReihenFilter: Codable {
    struct Aussage: Codable { var comparison: Int; var field: Int; var value: String }
    struct Sortierung: Codable { var sortField: Int; var isAscending: Bool }
    var statements: [Aussage]
    var combination: Int = 1
    var sortOptions: Sortierung
    var limitTo: Int = 0
}

enum Sortierfeld: Int, CaseIterable, Identifiable {
    case name = 1, hinzugefuegt = 2, neuesKapitel = 4, lesestand = 7
    var id: Int { rawValue }
    var titel: String {
        switch self {
        case .name: return String(localized: "Name")
        case .hinzugefuegt: return String(localized: "Hinzugefügt")
        case .neuesKapitel: return String(localized: "Neuestes Kapitel")
        case .lesestand: return String(localized: "Zuletzt gelesen")
        }
    }
}

enum Lesefilter: Int, CaseIterable, Identifiable {
    case alle, ungelesen, angefangen, gelesen
    var id: Int { rawValue }
    var titel: String {
        switch self {
        case .alle: return String(localized: "Alle")
        case .ungelesen: return String(localized: "Ungelesen")
        case .angefangen: return String(localized: "Angefangen")
        case .gelesen: return String(localized: "Gelesen")
        }
    }
}

// MARK: Ausgaben (Zeitungen, Zeitschriften, Magazine)

extension Kapitel {
    /// Sortierschlüssel aus dem Titel einer Ausgabe, z. B. „… 15.12.2026“, „… 03.2026“,
    /// „… 11-12.2026“ (Doppelheft) oder „… Nr. 7-2026“. Ergebnis: [Jahr, Monat/Nummer, Tag], sonst nil.
    var ausgabenSchluessel: [Int]? {
        for text in [titleName, title, range].compactMap({ $0 }) {
            if let s = Self.ausgabenSchluessel(aus: text) { return s }
        }
        return nil
    }

    static func ausgabenSchluessel(aus text: String) -> [Int]? {
        func zahlen(_ muster: String) -> [Int]? {
            guard let r = text.range(of: muster, options: .regularExpression) else { return nil }
            return text[r].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        if let z = zahlen(#"\d{1,2}\.\d{1,2}\.\d{4}\s*$"#), z.count == 3 { return [z[2], z[1], z[0]] }   // TT.MM.JJJJ
        if let z = zahlen(#"\d{1,2}-\d{1,2}\.\d{4}\s*$"#), z.count == 3 { return [z[2], z[0], 0] }      // MM-MM.JJJJ
        if let z = zahlen(#"\d{1,2}\.\d{4}\s*$"#), z.count == 2 { return [z[1], z[0], 0] }             // MM.JJJJ
        if let z = zahlen(#"Nr\.?\s*\d+-\d{4}\s*$"#), z.count == 2 { return [z[1], z[0], 0] }          // Nr. N-JJJJ
        if let z = zahlen(#"[\s-](0?[1-9]|1[0-2])-(19|20)\d{2}\s*$"#), z.count == 2 { return [z[1], z[0], 0] }   // …-MM-JJJJ
        // „72026“: Trennzeichen im Dateinamen verloren gegangen (7/2026)
        if let z = zahlen(#"\s(1[0-2]|[1-9])20\d{2}\s*$"#), z.count == 1 { return [z[0] % 10000, z[0] / 10000, 0] }
        return nil
    }

    /// Neueste Ausgabe zuerst; ohne Schlüssel nach Titel ans Ende.
    /// Anzeigenamen einer Liste. Sind Titel doppelt (bei EPUBs oft nur der Reihenname aus den Metadaten),
    /// zählt Range oder Dateiname.
    static func namen(_ liste: [Kapitel]) -> [Int: String] {
        let doppelt = Set(Dictionary(grouping: liste, by: \.anzeigeName).filter { $0.value.count > 1 }.keys)
        return Dictionary(liste.map { k -> (Int, String) in
            guard doppelt.contains(k.anzeigeName) else { return (k.id, k.anzeigeName) }
            if let r = k.range, !r.isEmpty, r != k.anzeigeName { return (k.id, r) }
            return (k.id, k.dateiName ?? k.anzeigeName)
        }, uniquingKeysWith: { a, _ in a })
    }

    /// Ausgaben (Datum/Nr. im Titel) neueste zuerst, sonst natürlich nach Namen („Vol. 2“ vor „Vol. 10“).
    static func sortiert(_ liste: [Kapitel]) -> [Kapitel] {
        if liste.contains(where: { $0.ausgabenSchluessel != nil }) { return ausgabenSortiert(liste) }
        let n = namen(liste)
        return liste.sorted { (n[$0.id] ?? "").localizedStandardCompare(n[$1.id] ?? "") == .orderedAscending }
    }

    static func ausgabenSortiert(_ liste: [Kapitel]) -> [Kapitel] {
        liste.sorted { a, b in
            switch (a.ausgabenSchluessel, b.ausgabenSchluessel) {
            case let (x?, y?): return x != y ? x.lexicographicallyPrecedes(y) == false : a.id > b.id
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.anzeigeName.localizedStandardCompare(b.anzeigeName) == .orderedAscending
            }
        }
    }
}
