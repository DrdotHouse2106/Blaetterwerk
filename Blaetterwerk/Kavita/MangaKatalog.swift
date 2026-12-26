import Foundation

/// Manga- oder Light-Novel-Reihe aus dem Katalog des eigenen Dienstes.
struct MangaReihe: Codable, Identifiable, Hashable {
    var id: Int
    var titel: String
    var verlag: String
    var baende: Int
    var status: String
    var sprache: String
    var novel: Bool
    /// Pfad des Titelbilds auf dem Dienst; die App lädt es nur von dort
    var cover: String
    var folgt: Bool
    /// Von diesem Konto gefolgt: Nur dann lässt es sich hier beenden
    var eigen: Bool

    var art: String { novel ? String(localized: "Light Novel") : String(localized: "Manga") }
    var angaben: String {
        [art, sprache == "en" ? String(localized: "Englisch") : String(localized: "Deutsch"),
         baende > 0 ? String(localized: "\(baende) Bände") : "", verlag].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct MangaBand: Codable, Identifiable, Hashable {
    enum Stand: String, Codable { case da, geladen, verfuegbar, fehlt, kommt }
    var nr: Int
    var datum: String
    var stand: Stand
    var id: Int { nr }
}

@MainActor
enum MangaKatalog {
    struct Fehler: LocalizedError { var errorDescription: String? }
    struct Detail: Decodable { var reihe: MangaReihe; var baende: [MangaBand] }
    private struct Liste: Decodable { var reihen: [MangaReihe] }
    private struct Meldung: Decodable { var fehler: String }

    /// Reihen zum Suchtext; leerer Text: Reihen, denen dieses Konto folgt. Ein Dienst ohne Katalog liefert keine.
    static func suche(_ text: String) async throws -> [MangaReihe] {
        let (daten, code) = try await Mitteilungen.shared.anfrage("blaetterwerk/manga", suche: text)
        if code == 404 { return [] }
        return try pruefe(daten, code, als: Liste.self).reihen
    }

    static func detail(_ id: Int) async throws -> Detail {
        let (daten, code) = try await Mitteilungen.shared.anfrage("blaetterwerk/manga/\(id)", frist: 75)
        return try pruefe(daten, code, als: Detail.self)
    }

    static func folgen(_ id: Int, _ an: Bool) async throws { try await sende(id, ["folgen": an]) }
    static func lade(_ id: Int, band: Int) async throws { try await sende(id, ["band": band]) }

    private static func sende(_ id: Int, _ inhalt: [String: Any]) async throws {
        let (daten, code) = try await Mitteilungen.shared.anfrage("blaetterwerk/manga/\(id)", inhalt: inhalt, frist: 75)
        struct Ok: Decodable { var ok: Bool }
        _ = try pruefe(daten, code, als: Ok.self)
    }

    private static func pruefe<T: Decodable>(_ daten: Data, _ code: Int, als typ: T.Type) throws -> T {
        guard code == 200 else {
            let text = (try? JSONDecoder().decode(Meldung.self, from: daten))?.fehler
            throw Fehler(errorDescription: text ?? String(localized: "Mitteilungsdienst: Fehler \(code)"))
        }
        return try JSONDecoder().decode(typ, from: daten)
    }
}
