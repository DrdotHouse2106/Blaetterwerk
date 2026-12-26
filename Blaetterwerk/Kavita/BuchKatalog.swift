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
                             URLQueryItem(name: "country", value: land), URLQueryItem(name: "limit", value: "40")]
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

    func entferne(_ stellen: IndexSet) {
        buecher = buecher.enumerated().filter { !stellen.contains($0.offset) }.map(\.element)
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
