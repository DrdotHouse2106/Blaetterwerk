import SwiftUI
import Observation

/// Gemeinsamer Zustand aller Leser: Kapitel, aktuelle Seite, Lesestand speichern, nächstes Kapitel.
@MainActor @Observable
final class LeserZustand {
    let client: KavitaClient?
    private(set) var kapitel: Int
    var reihe: Reihe?
    private(set) var info: KapitelInfo?
    private(set) var modus: LeserModus = .linksNachRechts
    private(set) var seiten = 0
    private(set) var startSeite = 0
    private(set) var fehler: String?
    private(set) var bereit = false
    var seite = 0
    var leistenSichtbar = false
    /// Der Leser zeigt noch keinen Inhalt (lädt oder Fehler). Tippen geht dann nicht, die obere Leiste muss von selbst kommen.
    var inhaltFehlt = false
    /// Sprungziel (Schieberegler, Inhaltsverzeichnis); die Leser reagieren darauf.
    private(set) var sprung: Int?
    private(set) var naechstes: Int?
    private var gespeichert = -1
    private var ausstehend: Int?
    private var masse: [Int: SeitenMass] = [:]
    private var speicherAufgabe: Task<Void, Never>?

    init(client: KavitaClient?, auftrag: LeseAuftrag) {
        self.client = client
        self.kapitel = auftrag.kapitel
        self.reihe = auftrag.reihe
    }

    var titel: String {
        guard let i = info else { return reihe?.titel ?? "" }
        if let t = i.subtitle, !t.isEmpty { return t }
        return i.seriesName ?? reihe?.titel ?? ""
    }

    var offline: Bool { Downloads.shared.vorhanden(kapitel) }

    func laden(bibliotheken: [Bibliothek], modusVorgabe: LeserModus? = nil) async {
        let beginn = Date()
        bereit = false
        fehler = nil
        inhaltFehlt = false
        naechstes = nil
        let lokal = Downloads.shared.eintraege[kapitel]
        if let l = lokal?.info {
            info = l
        } else if let c = client {
            do { info = try await c.kapitelInfo(kapitel) } catch {
                Protokoll.notiere("Kapitel \(kapitel): Angaben fehlen nach \(Protokoll.ms(seit: beginn)), \(Protokoll.kurz(error))")
                fehler = error.localizedDescription; return
            }
        } else {
            fehler = String(localized: "Kein Server verbunden."); return
        }
        guard let info else { return }
        masse = Dictionary((info.pageDimensions ?? []).map { ($0.pageNumber, $0) }, uniquingKeysWith: { a, _ in a })
        let bib = bibliotheken.first { $0.id == info.libraryId }
        let format: MangaFormat?
        switch lokal?.art {
        case .pdf: format = .pdf
        case .epub: format = .epub
        case .bilder: format = .archiv
        case nil: format = info.seriesFormat
        }
        modus = modusVorgabe ?? LeserModus.bestimme(format: format, reihe: LeserVorgaben.reihe(info.seriesId),
                                                    bibliothek: LeserVorgaben.bibliothek(info.libraryId),
                                                    bibliotheksTyp: info.libraryType ?? bib?.type, bibliotheksName: bib?.name)
        seiten = info.pages
        if modus == .epub, let c = client, lokal == nil, let b = try? await c.buchInfo(kapitel) { seiten = b.pages }
        if let l = lokal, modus == .epub { seiten = l.seiten }

        // Lesestand: zuerst lokal gemerkter (offline), sonst vom Server
        var stand = Lesestandspeicher.shared.lokal(kapitel: kapitel)
        if stand == nil, let c = client { stand = try? await c.lesestand(kapitel: kapitel) }
        let s = stand?.pageNum ?? 0
        startSeite = (s >= seiten) ? 0 : max(0, s)   // fertig gelesen → von vorn
        seite = startSeite
        gespeichert = s
        bereit = true
        Protokoll.notiere("Kapitel \(kapitel): Leser \(modus.rawValue), \(seiten) Seiten, ab \(startSeite + 1), \(lokal == nil ? "Server" : "offline"), Angaben nach \(Protokoll.ms(seit: beginn))")
    }

    /// Wird von den Lesern bei jedem Seitenwechsel gemeldet.
    func seiteGezeigt(_ s: Int, amEnde: Bool = false) {
        seite = s
        let wert = amEnde || s >= seiten - 1 ? seiten : s
        guard wert != gespeichert, info != nil else { return }
        ausstehend = wert
        speicherAufgabe?.cancel()
        speicherAufgabe = Task {
            try? await Task.sleep(for: .milliseconds(wert == seiten ? 0 : 800))
            guard !Task.isCancelled else { return }
            await speichern(wert)
        }
    }

    /// Beim Schließen des Lesers den noch wartenden Lesestand sofort sichern.
    func abschliessen() {
        guard let w = ausstehend else { return }
        speicherAufgabe?.cancel()
        Task { await speichern(w) }
    }

    private func speichern(_ wert: Int) async {
        guard let info else { return }
        ausstehend = nil
        gespeichert = wert
        await Lesestandspeicher.shared.speichere(Lesestand(volumeId: info.volumeId, chapterId: kapitel, pageNum: wert,
                                                           seriesId: info.seriesId, libraryId: info.libraryId))
        if wert == seiten { await sucheNaechstes() }
    }

    func springe(zu s: Int) {
        let ziel = min(max(0, s), max(seiten - 1, 0))
        seite = ziel
        sprung = ziel
    }

    func sprungErledigt() { sprung = nil }

    func sucheNaechstes() async {
        guard naechstes == nil, let c = client, let info else { return }
        naechstes = try? await c.naechstesKapitel(reihe: info.seriesId, band: info.volumeId, kapitel: kapitel)
    }

    func oeffneNaechstes(bibliotheken: [Bibliothek]) async {
        guard let n = naechstes else { return }
        kapitel = n
        await laden(bibliotheken: bibliotheken)
    }

    func wechsleModus(_ m: LeserModus) {
        guard let info else { return }
        LeserVorgaben.setzeReihe(info.seriesId, m)
        modus = m
        startSeite = seite
    }

    // MARK: Quellen

    func seitenURL(_ s: Int) -> URL? {
        if let u = Downloads.shared.lokaleSeite(kapitel, s) { return u }
        return client?.seitenURL(kapitel: kapitel, seite: s)
    }

    func verhaeltnis(_ s: Int) -> CGFloat {
        guard let d = masse[s], d.width > 0 else { return 1.5 }
        return CGFloat(d.height) / CGFloat(d.width)
    }

    func istBreit(_ s: Int) -> Bool {
        guard let d = masse[s] else { return false }
        return d.isWide ?? (d.width > d.height)
    }

    func vorladen(ab s: Int, anzahl: Int = 6, breite: CGFloat) {
        let urls = (s..<min(seiten, s + anzahl)).compactMap { seitenURL($0) }
        BildLader.shared.vorladen(urls, breite: breite)
    }
}
