import Foundation
import Observation
import CryptoKit

/// Ein vorab geladenes Kapitel (Folge, Band oder Buch).
struct OfflineKapitel: Codable, Identifiable, Hashable {
    enum Art: String, Codable { case bilder, pdf, epub }
    var id: Int            // Kapitel-ID
    var server: String
    var reiheId: Int
    var reiheName: String
    var titel: String
    var art: Art
    var seiten: Int
    var bytes: Int64
    var datum: Date
    var info: KapitelInfo?
}

extension KapitelInfo: Hashable {
    static func == (a: KapitelInfo, b: KapitelInfo) -> Bool { a.seriesId == b.seriesId && a.volumeId == b.volumeId && a.pages == b.pages }
    func hash(into h: inout Hasher) { h.combine(seriesId); h.combine(volumeId) }
}

@MainActor @Observable
final class Downloads {
    static let shared = Downloads()

    private(set) var eintraege: [Int: OfflineKapitel] = [:]
    private(set) var laufend: [Int: Double] = [:]
    var gelesenesLoeschen: Bool {
        didSet { UserDefaults.standard.set(gelesenesLoeschen, forKey: "gelesenesLoeschen") }
    }

    private let wurzel = URL.applicationSupportDirectory.appending(path: "Offline")
    private var aufgaben: [Int: Task<Void, Never>] = [:]

    private init() {
        gelesenesLoeschen = UserDefaults.standard.bool(forKey: "gelesenesLoeschen")
        einlesen()
    }

    private func ordner(_ kapitel: Int, server: String? = nil) -> URL {
        let s = server ?? Lesestandspeicher.shared.client?.basis.absoluteString ?? "-"
        let kurz = SHA256.hash(data: Data(s.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return wurzel.appending(path: kurz).appending(path: "\(kapitel)")
    }

    private func einlesen() {
        eintraege = [:]
        let fm = FileManager.default
        for server in (try? fm.contentsOfDirectory(at: wurzel, includingPropertiesForKeys: nil)) ?? [] {
            for k in (try? fm.contentsOfDirectory(at: server, includingPropertiesForKeys: nil)) ?? [] {
                if let d = try? Data(contentsOf: k.appending(path: "info.json")),
                   let e = try? JSONDecoder().decode(OfflineKapitel.self, from: d) {
                    eintraege[e.id] = e
                }
            }
        }
    }

    /// Nur Einträge des aktiven Servers.
    var liste: [OfflineKapitel] {
        let s = Lesestandspeicher.shared.client?.basis.absoluteString
        return eintraege.values.filter { s == nil || $0.server == s }.sorted { ($0.reiheName, $0.datum) < ($1.reiheName, $1.datum) }
    }

    var gesamtBytes: Int64 { eintraege.values.reduce(0) { $0 + $1.bytes } }

    func vorhanden(_ kapitel: Int) -> Bool { eintraege[kapitel] != nil }

    // MARK: Lokale Dateien für die Leser

    func lokaleSeite(_ kapitel: Int, _ seite: Int) -> URL? {
        guard let e = eintraege[kapitel], e.art == .bilder else { return nil }
        return ordner(kapitel, server: e.server).appending(path: "\(seite)")
    }

    func lokalesPDF(_ kapitel: Int) -> URL? {
        guard let e = eintraege[kapitel], e.art == .pdf else { return nil }
        return ordner(kapitel, server: e.server).appending(path: "buch.pdf")
    }

    func lokaleBuchSeite(_ kapitel: Int, _ seite: Int) -> URL? {
        guard let e = eintraege[kapitel], e.art == .epub else { return nil }
        return ordner(kapitel, server: e.server).appending(path: "seite-\(seite).html")
    }

    func lokalerInhalt(_ kapitel: Int) -> [BuchKapitel]? {
        guard let e = eintraege[kapitel] else { return nil }
        guard let d = try? Data(contentsOf: ordner(kapitel, server: e.server).appending(path: "inhalt.json")) else { return nil }
        return try? JSONDecoder().decode([BuchKapitel].self, from: d)
    }

    // MARK: Laden und Löschen

    func lade(_ kapitel: Kapitel, reihe: Reihe) {
        guard let c = Lesestandspeicher.shared.client, eintraege[kapitel.id] == nil, aufgaben[kapitel.id] == nil else { return }
        laufend[kapitel.id] = 0
        aufgaben[kapitel.id] = Task {
            do {
                try await herunterladen(kapitel, reihe: reihe, client: c)
            } catch {
                try? FileManager.default.removeItem(at: ordner(kapitel.id))
            }
            laufend[kapitel.id] = nil
            aufgaben[kapitel.id] = nil
        }
    }

    func abbrechen(_ kapitel: Int) {
        aufgaben[kapitel]?.cancel()
    }

    func loesche(_ kapitel: Int) {
        guard let e = eintraege[kapitel] else { return }
        try? FileManager.default.removeItem(at: ordner(kapitel, server: e.server))
        eintraege[kapitel] = nil
    }

    func loescheAlles() {
        try? FileManager.default.removeItem(at: wurzel)
        eintraege = [:]
    }

    func lesestandGeaendert(_ stand: Lesestand) {
        guard gelesenesLoeschen, let e = eintraege[stand.chapterId], stand.pageNum >= e.seiten else { return }
        loesche(stand.chapterId)
    }

    private func herunterladen(_ kapitel: Kapitel, reihe: Reihe, client c: KavitaClient) async throws {
        let ziel = ordner(kapitel.id, server: c.basis.absoluteString)
        let fm = FileManager.default
        try fm.createDirectory(at: ziel, withIntermediateDirectories: true)
        let info = try await c.kapitelInfo(kapitel.id)
        let format = kapitel.format ?? info.seriesFormat ?? .archiv
        var art = OfflineKapitel.Art.bilder
        var seiten = info.pages

        switch format {
        case .pdf:
            art = .pdf
            try await speichere(c.pdfURL(kapitel: kapitel.id), nach: ziel.appending(path: "buch.pdf"))
        case .epub:
            art = .epub
            let buch = try await c.buchInfo(kapitel.id)
            seiten = buch.pages
            if let inhalt = try? await c.buchInhalt(kapitel.id) {
                try JSONEncoder().encode(inhalt).write(to: ziel.appending(path: "inhalt.json"))
            }
            try fm.createDirectory(at: ziel.appending(path: "res"), withIntermediateDirectories: true)
            for s in 0..<seiten {
                try Task.checkCancellation()
                var html = try await c.buchSeite(kapitel.id, seite: s)
                html = try await ressourcenLokal(html, client: c, ziel: ziel)
                try Data(html.utf8).write(to: ziel.appending(path: "seite-\(s).html"))
                laufend[kapitel.id] = Double(s + 1) / Double(max(seiten, 1))
            }
        default:
            var fertig = 0
            let id = kapitel.id
            let eineSeite: @Sendable (Int) async throws -> Void = { s in
                try await self.speichere(c.seitenURL(kapitel: id, seite: s), nach: ziel.appending(path: "\(s)"))
            }
            try await withThrowingTaskGroup(of: Void.self) { gruppe in
                var naechste = 0
                while naechste < min(4, seiten) {
                    let s = naechste
                    gruppe.addTask { try await eineSeite(s) }
                    naechste += 1
                }
                while try await gruppe.next() != nil {
                    fertig += 1
                    laufend[id] = Double(fertig) / Double(max(seiten, 1))
                    if naechste < seiten {
                        let s = naechste
                        gruppe.addTask { try await eineSeite(s) }
                        naechste += 1
                    }
                }
            }
        }

        let e = OfflineKapitel(id: kapitel.id, server: c.basis.absoluteString, reiheId: reihe.id, reiheName: reihe.titel,
                               titel: kapitel.anzeigeName, art: art, seiten: seiten, bytes: Self.groesse(ziel), datum: .now, info: info)
        try JSONEncoder().encode(e).write(to: ziel.appending(path: "info.json"))
        eintraege[kapitel.id] = e
    }

    nonisolated private func speichere(_ url: URL, nach ziel: URL) async throws {
        try Task.checkCancellation()
        let (tmp, antwort) = try await KavitaClient.sitzung.download(from: url)
        guard let h = antwort as? HTTPURLResponse, (200..<300).contains(h.statusCode) else {
            throw KavitaFehler.http((antwort as? HTTPURLResponse)?.statusCode ?? 0, url.path)
        }
        try? FileManager.default.removeItem(at: ziel)
        try FileManager.default.moveItem(at: tmp, to: ziel)
    }

    /// Lädt Bilder/CSS einer Buchseite und ersetzt die Links durch lokale Dateien.
    private func ressourcenLokal(_ html: String, client c: KavitaClient, ziel: URL) async throws -> String {
        let muster = try NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: c.basis.absoluteString + "/api/book/") + #"[^"'\s)]+"#)
        var ergebnis = html
        let treffer = Set(muster.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { Range($0.range, in: html).map { String(html[$0]) } })
        for link in treffer {
            let echt = link.replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URL(string: echt) else { continue }
            let name = "res/" + SHA256.hash(data: Data(echt.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
            let datei = ziel.appending(path: name)
            if !FileManager.default.fileExists(atPath: datei.path) {
                try? await speichere(url, nach: datei)
            }
            ergebnis = ergebnis.replacingOccurrences(of: link, with: name)
        }
        return ergebnis
    }

    static func groesse(_ ordner: URL) -> Int64 {
        let e = FileManager.default.enumerator(at: ordner, includingPropertiesForKeys: [.fileSizeKey])
        var summe: Int64 = 0
        while let u = e?.nextObject() as? URL {
            summe += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return summe
    }
}
