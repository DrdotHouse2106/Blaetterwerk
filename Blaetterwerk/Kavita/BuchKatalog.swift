import Foundation
import Observation

/// Ein Buch aus dem öffentlichen Katalog von Apple Books.
struct KatalogBuch: Codable, Identifiable, Hashable {
    var trackId: Int
    var trackName: String
    var artistName: String?
    var artworkUrl100: URL?
    var trackViewUrl: URL?
    var releaseDate: String?
    var formattedPrice: String?
    var description: String?

    var id: Int { trackId }
    var jahr: String? { releaseDate.map { String($0.prefix(4)) } }
    var cover: URL? {
        artworkUrl100.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "100x100bb", with: "600x600bb")) }
    }

    /// Beschreibung ohne HTML-Auszeichnung.
    var text: String {
        var t = (description ?? "").replacingOccurrences(of: #"<br\s*/?>|</p>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&#xa0;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Bände derselben Reihe aus dem Katalog, nach Bandnummer. Ein einzelnes Buch ist eine Gruppe mit einem Eintrag.
struct BuchGruppe: Identifiable, Hashable {
    /// Reihe in Kleinbuchstaben samt Fassung; bei einem Einzelbuch dessen Kennung
    var schluessel: String
    var titel: String
    var buecher: [KatalogBuch]
    var id: String { schluessel }
}

/// Büchersuche im öffentlichen Katalog von Apple Books (iTunes Search API, ohne Anmeldung).
enum BuchKatalog {
    struct Ergebnis { var buecher: [KatalogBuch]; var ungenau: Bool }
    private struct Antwort: Decodable { var results: [KatalogBuch] }

    static func suche(_ text: String) async throws -> Ergebnis {
        let genau = try await lade(text)
        if !genau.isEmpty { return Ergebnis(buecher: genau, ungenau: false) }
        // Apple verzeiht keine Tippfehler: je ein Wort weglassen („Peinkover Orks“ findet dann „Orks“)
        for kuerzer in ohneEinWort(text) {
            let treffer = try await lade(kuerzer)
            if !treffer.isEmpty { return Ergebnis(buecher: treffer, ungenau: true) }
        }
        return Ergebnis(buecher: [], ungenau: false)
    }

    /// „Reihe (Manga) Vol. 3“ → („reihe (manga)“, „Reihe (Manga)“, 3), „Reihe 12“ → („reihe“, „Reihe“, 12); ohne Bandnummer nil.
    static func band(_ titel: String) -> (reihe: String, name: String, nummer: Int)? {
        let muster = [#"(?i)^(.+?)[\s,:(–-]*\b(?:vol(?:ume)?|band|bd)\b[\s.]*0*(\d{1,3})\b(.*)$"#, #"^(.+?)[\s,:–-]+0*(\d{1,3})()$"#]
        for m in muster {
            guard let regex = try? NSRegularExpression(pattern: m),
                  let t = regex.firstMatch(in: titel, range: NSRange(titel.startIndex..., in: titel)),
                  let vorn = Range(t.range(at: 1), in: titel), let zahl = Range(t.range(at: 2), in: titel),
                  let hinten = Range(t.range(at: 3), in: titel), let nummer = Int(titel[zahl]) else { continue }
            // Manga und Light Novel derselben Reihe bleiben getrennt, auch bei „Reihe, Vol. 3 (light novel)“
            let rest = titel[hinten].lowercased()
            let art = rest.contains("light novel") ? " (Light Novel)" : rest.contains("manga") ? " (Manga)" : ""
            let name = titel[vorn].trimmingCharacters(in: .whitespaces) + art
            return (name.lowercased(), name, nummer)
        }
        return nil
    }

    /// Bände einer Reihe zusammen und in ihrer Reihenfolge. Die Reihen selbst bleiben nach Apples Relevanz geordnet.
    static func gruppen(_ buecher: [KatalogBuch]) -> [BuchGruppe] {
        var gruppen: [BuchGruppe] = []
        for b in buecher {
            let angabe = band(b.trackName)
            let schluessel = angabe?.reihe ?? "einzeln \(b.id)"
            if let i = gruppen.firstIndex(where: { $0.schluessel == schluessel }) {
                gruppen[i].buecher.append(b)
            } else {
                gruppen.append(BuchGruppe(schluessel: schluessel, titel: angabe?.name ?? b.trackName, buecher: [b]))
            }
        }
        return gruppen.map { g in
            var g = g
            g.buecher.sort { (band($0.trackName)?.nummer ?? 0) < (band($1.trackName)?.nummer ?? 0) }
            return g
        }
    }

    /// Gruppen ohne die Reihen, die der eigene Dienst schon in derselben Fassung zeigt (Apple führt „Vol.“-Bände englisch).
    static func ohneDoppelte(_ gruppen: [BuchGruppe], neben reihen: [MangaReihe]) -> [BuchGruppe] {
        let schon = Set(reihen.filter { $0.sprache == "en" }.map { $0.titel.lowercased() + ($0.novel ? " (light novel)" : " (manga)") })
        return gruppen.filter { !schon.contains($0.schluessel) }
    }

    /// Alle Fassungen mit einem Wort weniger, längste zuerst; höchstens vier, um den Dienst nicht zu überlasten.
    static func ohneEinWort(_ text: String) -> [String] {
        let w = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard w.count > 1 else { return [] }
        return Array(w.indices.map { i in w.enumerated().filter { $0.offset != i }.map(\.element).joined(separator: " ") }
            .filter { $0.count >= 3 }.sorted { $0.count > $1.count }.prefix(4))
    }

    static func adresse(_ text: String, land: String) -> URL? {
        var teile = URLComponents(string: "https://itunes.apple.com/search")
        teile?.queryItems = [URLQueryItem(name: "term", value: text), URLQueryItem(name: "media", value: "ebook"),
                             URLQueryItem(name: "country", value: land), URLQueryItem(name: "limit", value: "100")]
        return teile?.url
    }

    private static func lade(_ text: String) async throws -> [KatalogBuch] {
        guard let url = adresse(text, land: Locale.current.region?.identifier ?? "DE") else { return [] }
        let (daten, antwort) = try await URLSession.shared.data(from: url)
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw KavitaFehler.http(code, "Apple Books") }
        return try JSONDecoder().decode(Antwort.self, from: daten).results
    }
}

/// Stöbern ohne Suchbegriff: Bestseller von Apple Books, gesamt oder je Genre (öffentliche Chartlisten, ohne Anmeldung).
enum BuchCharts {
    enum Genre: Int, CaseIterable, Identifiable {
        case alle = 0, belletristik = 9031, krimi = 9032, fantasy = 9020, liebe = 9003, biografie = 9008, sachbuch = 9002,
             geschichte = 9015, gesundheit = 9025, kochen = 9028, jugend = 11165, kinder = 9010, comic = 9026

        var id: Int { rawValue }
        var name: String {
            switch self {
            case .alle: String(localized: "Alle Genres")
            case .belletristik: String(localized: "Belletristik")
            case .krimi: String(localized: "Krimis und Thriller")
            case .fantasy: String(localized: "Science-Fiction und Fantasy")
            case .liebe: String(localized: "Liebesromane")
            case .biografie: String(localized: "Biografien")
            case .sachbuch: String(localized: "Sachbücher")
            case .geschichte: String(localized: "Geschichte")
            case .gesundheit: String(localized: "Gesundheit und Körper")
            case .kochen: String(localized: "Kochen und Genuss")
            case .jugend: String(localized: "Jugendbücher")
            case .kinder: String(localized: "Kinderbücher")
            case .comic: String(localized: "Comics und Graphic Novels")
            }
        }
    }

    private struct Text: Decodable { var label: String }
    private struct Link: Decodable {
        struct Angaben: Decodable { var href: String? }
        var attributes: Angaben
    }
    private struct Kennung: Decodable {
        struct Angaben: Decodable {
            var id: String
            enum CodingKeys: String, CodingKey { case id = "im:id" }
        }
        var attributes: Angaben
    }
    private struct Eintrag: Decodable {
        var name: Text, id: Kennung
        var autor, preis, datum, summary: Text?
        var bilder: [Text]?
        var link: EinsOderViele<Link>?
        enum CodingKeys: String, CodingKey {
            case name = "im:name", autor = "im:artist", preis = "im:price", datum = "im:releaseDate", bilder = "im:image"
            case id, summary, link
        }

        var buch: KatalogBuch? {
            guard let nr = Int(id.attributes.id) else { return nil }
            // Adresse wie in der Suche, damit KatalogBuch.cover die große Fassung findet
            let bild = bilder?.last?.label.replacingOccurrences(of: #"/\d+x\d+bb\."#, with: "/100x100bb.", options: .regularExpression)
            return KatalogBuch(trackId: nr, trackName: name.label, artistName: autor?.label, artworkUrl100: bild.flatMap(URL.init(string:)),
                               trackViewUrl: link?.werte.compactMap(\.attributes.href).first.flatMap(URL.init(string:)),
                               releaseDate: datum?.label, formattedPrice: preis?.label, description: summary?.label)
        }
    }
    /// Apple liefert bei nur einem Eintrag das Objekt selbst statt einer Liste.
    private struct EinsOderViele<T: Decodable>: Decodable {
        var werte: [T]
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let liste = try? c.decode([T].self) { werte = liste } else { werte = [try c.decode(T.self)] }
        }
    }
    private struct Antwort: Decodable {
        struct Feed: Decodable { var entry: EinsOderViele<Eintrag>? }
        var feed: Feed
    }

    static func adresse(_ genre: Genre, land: String) -> URL? {
        let teil = genre == .alle ? "" : "/genre=\(genre.rawValue)"
        return URL(string: "https://itunes.apple.com/\(land.lowercased())/rss/toppaidebooks/limit=100\(teil)/json")
    }

    static func lies(_ daten: Data) throws -> [KatalogBuch] {
        try JSONDecoder().decode(Antwort.self, from: daten).feed.entry?.werte.compactMap(\.buch) ?? []
    }

    static func lade(_ genre: Genre) async throws -> [KatalogBuch] {
        guard let url = adresse(genre, land: Locale.current.region?.identifier ?? "DE") else { return [] }
        let (daten, antwort) = try await URLSession.shared.data(from: url)
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw KavitaFehler.http(code, "Apple Books") }
        return try lies(daten)
    }

    /// Eine Liste der Neuerscheinungen bietet Apple nicht an: Bücher der Charts aus den letzten 60 Tagen, neueste zuerst.
    static func neue(_ buecher: [KatalogBuch], heute: Date = .now) -> [KatalogBuch] {
        let tag = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let bis = heute.formatted(tag), ab = heute.addingTimeInterval(-60 * 86_400).formatted(tag)
        return buecher.filter { b in
            guard let d = b.releaseDate?.prefix(10) else { return false }
            return d >= ab && d <= bis
        }
        .sorted { ($0.releaseDate ?? "").prefix(10) > ($1.releaseDate ?? "").prefix(10) }
    }
}

/// Persönliche Merkliste für Bücher. Bleibt auf dem Gerät, außer der Nutzer schaltet das Senden an den eigenen Dienst ein.
@MainActor @Observable
final class Wunschliste {
    static let shared = Wunschliste()
    private(set) var buecher: [KatalogBuch]
    /// Wünsche an den eigenen Mitteilungsdienst senden (Einkaufsliste für alle auf dem Server)
    private(set) var senden: Bool
    /// Stand vom Dienst je Buch: „offen“, „da“ oder „abgelehnt“
    private(set) var stand: [Int: String]
    private(set) var hinweis: String?
    /// Beim Dienst bekannte Wünsche dieses Geräts
    private var gesendet: Set<Int>
    private var laeuft = false
    private let ablage: UserDefaults
    private static let schluessel = "wunschliste"

    init(ablage: UserDefaults = .standard) {
        self.ablage = ablage
        senden = ablage.bool(forKey: "wunschliste.senden")
        gesendet = Set(ablage.array(forKey: "wunschliste.gesendet") as? [Int] ?? [])
        stand = Dictionary((ablage.dictionary(forKey: "wunschliste.stand") as? [String: String] ?? [:])
            .compactMap { k, v in Int(k).map { ($0, v) } }, uniquingKeysWith: { a, _ in a })
        buecher = ablage.data(forKey: Self.schluessel).flatMap { try? JSONDecoder().decode([KatalogBuch].self, from: $0) } ?? []
    }

    func enthaelt(_ b: KatalogBuch) -> Bool { buecher.contains { $0.id == b.id } }

    func umschalten(_ b: KatalogBuch) {
        if enthaelt(b) { buecher.removeAll { $0.id == b.id } } else { buecher.insert(b, at: 0) }
        sichern()
    }

    /// Mehrere Bücher auf einmal merken oder entfernen (ganze Reihe).
    func setze(_ auswahl: [KatalogBuch], gemerkt: Bool) {
        let ids = Set(auswahl.map(\.id))
        if gemerkt { buecher.insert(contentsOf: auswahl.filter { !enthaelt($0) }, at: 0) } else { buecher.removeAll { ids.contains($0.id) } }
        sichern()
    }

    private func sichern() {
        ablage.set(try? JSONEncoder().encode(buecher), forKey: Self.schluessel)
        if self === Self.shared { Task { await abgleichen() } }
    }

    // MARK: Eigener Dienst

    func setzeSenden(_ an: Bool) async {
        senden = an
        ablage.set(an, forKey: "wunschliste.senden")
        hinweis = nil
        await abgleichen()
    }

    /// Was fehlt beim Dienst, was muss dort weg? Ausgeschaltet: alles zurücknehmen.
    nonisolated static func aenderungen(liste: [Int], gesendet: Set<Int>, senden: Bool) -> (hinzu: [Int], weg: [Int]) {
        let soll = senden ? liste : []
        return (soll.filter { !gesendet.contains($0) }, gesendet.subtracting(soll).sorted())
    }

    /// Schickt offene Änderungen und holt den Stand. Unterwegs scheitert das; beim nächsten Mal wird nachgeholt.
    func abgleichen() async {
        guard !laeuft, senden || !gesendet.isEmpty else { return }
        laeuft = true
        defer { laeuft = false }
        while true {
            let (hinzu, weg) = Self.aenderungen(liste: buecher.map(\.id), gesendet: gesendet, senden: senden)
            let neu: [[String: Any]] = hinzu.compactMap { id in buecher.first { $0.id == id } }.map { b in
                ["id": b.id, "titel": b.trackName, "autor": b.artistName ?? "", "jahr": b.jahr ?? "",
                 "cover": b.cover?.absoluteString ?? "", "link": b.trackViewUrl?.absoluteString ?? ""]
            }
            do {
                let antwort = try await Mitteilungen.shared.sendeWuensche(hinzu: neu, weg: weg)
                // Was der Dienst nicht (mehr) kennt, z. B. nach einem Kontowechsel, geht noch einmal raus
                gesendet = gesendet.subtracting(weg).intersection(antwort.keys).union(hinzu)
                stand = senden ? antwort : [:]
                hinweis = nil
                ablage.set(Array(gesendet), forKey: "wunschliste.gesendet")
                ablage.set(Dictionary(uniqueKeysWithValues: stand.map { ("\($0.key)", $0.value) }), forKey: "wunschliste.stand")
            } catch {
                hinweis = String(localized: "Noch nicht gesendet. Das wird nachgeholt, sobald dein Mitteilungsdienst erreichbar ist.")
                return
            }
            // Während des Sendens kann sich die Liste geändert haben
            let rest = Self.aenderungen(liste: buecher.map(\.id), gesendet: gesendet, senden: senden)
            if rest.hinzu.isEmpty && rest.weg.isEmpty { return }
        }
    }
}
