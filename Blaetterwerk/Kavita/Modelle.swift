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
    var id: Int { seriesId }
    var alsReihe: Reihe { Reihe(id: seriesId, name: name, localizedName: localizedName, libraryId: libraryId, libraryName: libraryName) }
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
