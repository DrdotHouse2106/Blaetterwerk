import XCTest
import PDFKit
import SwiftUI
import WebKit
@testable import Blaetterwerk

final class BlaetterwerkTests: XCTestCase {

    func testSchluesselNurMitZustimmung() {
        let e = Mitteilungen.schluesselEntscheidung
        // Geheimnis da, gleiches Konto: nie der Schlüssel
        XCTAssertEqual(e(true, true, true, true), false)
        // Kein Geheimnis (z. B. nach 401 eines fremden Geräts) und keine Zustimmung: nicht senden
        XCTAssertNil(e(false, true, false, false))
        // Anderes Konto ohne Zustimmung: nicht senden
        XCTAssertNil(e(true, false, false, false))
        // Nutzer hat eingeschaltet oder das Konto gewechselt: senden
        XCTAssertEqual(e(false, true, true, false), true)
        // Einmalige Ausnahme für Installationen von vor 0.5
        XCTAssertEqual(e(false, true, false, true), true)
    }

    /// Gerät aus 0.5 (Stand, kein Merker): Nach einem 401 darf es nicht wieder als Altinstallation gelten.
    func testNach401KeineAltinstallation() throws {
        let name = "test.mitteilungen"
        let ablage = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { ablage.removePersistentDomain(forName: name) }
        ablage.set("alt", forKey: "mitteilungen.stand")
        Mitteilungen.standVergessen(ablage)
        XCTAssertNil(ablage.string(forKey: "mitteilungen.stand"))
        XCTAssertTrue(ablage.bool(forKey: "mitteilungen.uebernommen"))
    }

    func testAdresseWirdNormalisiert() {
        XCTAssertEqual(KavitaClient.adresse(aus: " kavita.example.org/ ")?.absoluteString, "https://kavita.example.org")
        XCTAssertEqual(KavitaClient.adresse(aus: "http://192.168.1.10:5000")?.absoluteString, "http://192.168.1.10:5000")
        XCTAssertNil(KavitaClient.adresse(aus: ""))
    }

    func testLesemodusStandard() {
        XCTAssertEqual(LeserModus.bestimme(format: .archiv, reihe: nil, bibliothek: nil, bibliotheksTyp: .manga, bibliotheksName: "Webtoons"), .webtoon)
        XCTAssertEqual(LeserModus.bestimme(format: .archiv, reihe: nil, bibliothek: nil, bibliotheksTyp: .manga, bibliotheksName: "Mangas"), .rechtsNachLinks)
        XCTAssertEqual(LeserModus.bestimme(format: .archiv, reihe: nil, bibliothek: nil, bibliotheksTyp: .comic, bibliotheksName: "X"), .linksNachRechts)
        XCTAssertEqual(LeserModus.bestimme(format: .epub, reihe: .webtoon, bibliothek: nil, bibliotheksTyp: .buch, bibliotheksName: nil), .epub)
        XCTAssertEqual(LeserModus.bestimme(format: .pdf, reihe: nil, bibliothek: nil, bibliotheksTyp: .buch, bibliotheksName: nil), .pdf)
        // Reihe schlägt Bibliothek
        XCTAssertEqual(LeserModus.bestimme(format: .archiv, reihe: .linksNachRechts, bibliothek: .webtoon, bibliotheksTyp: .manga, bibliotheksName: nil), .linksNachRechts)
    }

    func testDoppelseiten() {
        let einzeln = SeitenLeser.blaetter(seiten: 3, doppelt: false) { _ in false }
        XCTAssertEqual(einzeln, [[0], [1], [2]])
        let doppelt = SeitenLeser.blaetter(seiten: 6, doppelt: true) { _ in false }
        XCTAssertEqual(doppelt, [[0], [1, 2], [3, 4], [5]])
        let mitBreiter = SeitenLeser.blaetter(seiten: 5, doppelt: true) { $0 == 2 }
        XCTAssertEqual(mitBreiter, [[0], [1], [2], [3, 4]])
        XCTAssertEqual(SeitenLeser.blattIndex(fuer: 4, in: doppelt), 2)
    }

    func testDekodiertKavitaAntworten() throws {
        let json = #"[{"id":7,"name":"Test","type":0,"lastScanned":"2026-01-01T00:00:00","folders":[]}]"#
        let b = try JSONDecoder().decode([Bibliothek].self, from: Data(json.utf8))
        XCTAssertEqual(b.first?.type, .manga)
        let info = #"{"volumeId":1,"seriesId":2,"libraryId":3,"libraryType":2,"pages":10,"seriesFormat":3,"pageDimensions":[{"width":800,"height":1200,"pageNumber":0,"fileName":"a.jpg","isWide":false}]}"#
        let i = try JSONDecoder().decode(KapitelInfo.self, from: Data(info.utf8))
        XCTAssertEqual(i.seriesFormat, .epub)
        XCTAssertEqual(i.pageDimensions?.first?.height, 1200)
    }

    func testAusgabenSchluessel() {
        XCTAssertEqual(Kapitel.ausgabenSchluessel(aus: "Zeitung 15.12.2026"), [2026, 12, 15])
        XCTAssertEqual(Kapitel.ausgabenSchluessel(aus: "Heft 03.2026"), [2026, 3, 0])
        XCTAssertEqual(Kapitel.ausgabenSchluessel(aus: "Heft 11-12.2025"), [2025, 11, 0])
        XCTAssertEqual(Kapitel.ausgabenSchluessel(aus: "Magazin Nr. 7-2026"), [2026, 7, 0])
        XCTAssertEqual(Kapitel.ausgabenSchluessel(aus: "Ein-Heft-11-2011"), [2011, 11, 0])
        XCTAssertEqual(Kapitel.ausgabenSchluessel(aus: "Heft 72026"), [2026, 7, 0])
        XCTAssertEqual(Kapitel.ausgabenSchluessel(aus: "Heft 122026"), [2026, 12, 0])
        XCTAssertNil(Kapitel.ausgabenSchluessel(aus: "Sonderheft"))
        XCTAssertNil(Kapitel.ausgabenSchluessel(aus: "Jahrbuch 2026"))
    }

    func testAusgabenSortierung() {
        let k = ["A 01.12.2026", "A 15.12.2026", "Sonderheft", "A 30.11.2026"].enumerated().map {
            Kapitel(id: $0.offset, title: $0.element, isSpecial: true)
        }
        XCTAssertEqual(Kapitel.ausgabenSortiert(k).map(\.title), ["A 15.12.2026", "A 01.12.2026", "A 30.11.2026", "Sonderheft"])
    }

    func testDoppelteTitelUndBaende() {
        // Alle Titel gleich (EPUB-Metadaten), unterscheidbar nur über die Datei
        let k = [10, 2, 1].map { n in
            Kapitel(id: n, titleName: "Reihe", isSpecial: true, files: [.init(filePath: "/x/Reihe Vol. \(n).epub")])
        }
        let namen = Kapitel.namen(k)
        XCTAssertEqual(namen[2], "Reihe Vol. 2")
        XCTAssertEqual(Kapitel.sortiert(k).map(\.id), [1, 2, 10])
    }

    // MARK: Buchseiten-Sperre (BW-1)

    func testBuchSperreEigeneAdresse() {
        let b = URL(string: "https://kavita.example.org")!
        XCTAssertTrue(BuchSperre.eigen(URL(string: "https://kavita.example.org/api/book/1")!, basis: b))
        XCTAssertTrue(BuchSperre.eigen(b, basis: b))
        XCTAssertFalse(BuchSperre.eigen(URL(string: "https://kavita.example.org.boese.de/x")!, basis: b))
        XCTAssertFalse(BuchSperre.eigen(URL(string: "https://boese.de/?https://kavita.example.org")!, basis: b))
        XCTAssertFalse(BuchSperre.eigen(b, basis: nil))
    }

    @MainActor
    func testBuchSperreLaesstSichUebersetzen() async {
        for basis in ["https://kavita.example.org", "http://192.168.1.10:5000", "https://example.org/kavita", nil] {
            let regeln = await BuchSperre.regeln(basis: basis.flatMap(URL.init(string:)))
            XCTAssertNotNil(regeln, "Regeln für \(basis ?? "nil") lassen sich nicht übersetzen: \(BuchSperre.json(basis: basis.flatMap(URL.init(string:))))")
        }
    }

    // MARK: Demo-Server

    private var demo: KavitaClient { KavitaClient(basis: URL(string: DemoServer.adresse)!, schluessel: DemoServer.schluessel) }

    func testDemoAnmeldungUndBibliotheken() async throws {
        let a = try await KavitaClient.anmelden(basis: URL(string: DemoServer.adresse)!, benutzer: "", passwort: "", schluessel: DemoServer.schluessel)
        XCTAssertEqual(a.schluessel, DemoServer.schluessel)
        let b = try await demo.bibliotheken()
        XCTAssertEqual(b.count, 4)
        let alle = try await demo.stoebern(bibliotheken: b.map(\.id), sortierfeld: 9)
        XCTAssertEqual(alle.count, DemoServer.reihen.count)
        let comics = try await demo.reihen(bibliothek: 1, suche: "", sortierung: .name, aufsteigend: true, lesefilter: .alle, seite: 1)
        XCTAssertEqual(comics.map(\.id), [1])
        let wert1 = try await demo.neuHinzugefuegt().isEmpty
        XCTAssertFalse(wert1)
        let wert2 = try await demo.suche(String(DemoServer.reihen[2].name.prefix(5))).isEmpty
        XCTAssertFalse(wert2)
    }

    func testDemoInhalteLassenSichLesen() async throws {
        let c = demo
        for r in DemoServer.reihen {
            let d = try await c.reihenDetail(r.id)
            let kapitel = (d.volumes ?? []).flatMap { $0.chapters ?? [] } + (d.specials ?? [])
            XCTAssertFalse(kapitel.isEmpty, r.name)
            for k in kapitel {
                let info = try await c.kapitelInfo(k.id)
                XCTAssertEqual(info.seriesId, r.id)
                XCTAssertEqual(info.pageDimensions?.count, info.pages)
            }
            let bild = try await KavitaClient.sitzung.data(from: c.coverURL(reihe: r.id)).0
            XCTAssertNotNil(UIImage(data: bild))
        }
    }

    // Einzeln, damit ein Fehler im CI-Protokoll (nur Testname sichtbar) die Stelle zeigt
    func testDemoZeitschrift() async throws {
        let c = demo
        // Zeitschrift: nur Specials mit Datum → Ausgaben, neueste oben
        let heft = try await c.reihenDetail(4)
        XCTAssertTrue((heft.volumes ?? []).isEmpty)
        XCTAssertEqual(Kapitel.sortiert(heft.specials ?? []).first?.id, 402)
        let (pdf, _) = try await KavitaClient.sitzung.download(from: c.pdfURL(kapitel: 401))
        XCTAssertEqual(PDFDocument(url: pdf)?.pageCount, 4)
    }

    func testDemoSeitenUndBuch() async throws {
        let c = demo
        let seite = try await KavitaClient.sitzung.data(from: c.seitenURL(kapitel: 201, seite: 3)).0
        XCTAssertEqual(UIImage(data: seite)?.size.width, 800)
        let wert3 = try await c.buchSeite(301, seite: 1).contains("<p>")
        XCTAssertTrue(wert3)
        let wert4 = try await c.buchInhalt(301).count
        XCTAssertEqual(wert4, DemoServer.buchSeiten.count)
    }

    func testDemoNaechstesKapitel() async throws {
        let c = demo
        let wert5 = try await c.naechstesKapitel(reihe: 1, band: 10, kapitel: 101)
        XCTAssertEqual(wert5, 102)
        let wert6 = try await c.naechstesKapitel(reihe: 1, band: 10, kapitel: 102)
        XCTAssertNil(wert6)
    }

    @MainActor func testPDFLaedtNachSchliessenWeiter() async throws {
        let ziel = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: ziel) }
        let quelle = demo.pdfURL(kapitel: 401)
        let leser = Task { try await PDFLader.shared.lade(von: quelle, nach: ziel) }
        await Task.yield()
        leser.cancel()                                    // Leser geschlossen
        try? await leser.value
        XCTAssertNotNil(PDFDocument(url: ziel))
        XCTAssertNil(PDFLader.shared.anteil[ziel])
    }

    @MainActor func testPDFNichtKleinerAlsSeite() throws {
        let daten = DemoInhalt.pdf(try XCTUnwrap(DemoServer.kapitel.first { $0.id == 401 }))
        let v = BlattPDFView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        v.document = PDFDocument(data: daten)
        v.displayMode = .singlePage
        v.autoScales = true
        v.layoutIfNeeded()
        XCTAssertGreaterThan(v.scaleFactorForSizeToFit, 0)
        XCTAssertEqual(v.minScaleFactor, v.scaleFactorForSizeToFit, accuracy: 0.01)
        XCTAssertGreaterThan(v.maxScaleFactor, v.minScaleFactor)
        // Drehen: Grenze passt sich an
        v.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
        v.layoutIfNeeded()
        XCTAssertEqual(v.minScaleFactor, v.scaleFactorForSizeToFit, accuracy: 0.01)
    }

    /// Zeitungen haben oft einen Beschnittrahmen, der kleiner als die Seite ist. Gezoomt muss jede Ecke frei erreichbar sein.
    @MainActor func testPDFEckenErreichbar() async throws {
        let voll = CGRect(x: 0, y: 0, width: 825, height: 1189)
        let daten = UIGraphicsPDFRenderer(bounds: voll).pdfData { c in for _ in 0..<3 { c.beginPage(); "x".draw(at: .zero) } }
        let roh = try XCTUnwrap(PDFDocument(data: daten))
        for i in 0..<3 { roh.page(at: i)?.setBounds(CGRect(x: i % 2 == 0 ? 0 : 55, y: 56, width: 770, height: 1093), for: .cropBox) }
        let doc = try XCTUnwrap(roh.dataRepresentation().flatMap { PDFDocument(data: $0) })
        let szene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let fenster = UIWindow(windowScene: szene)
        fenster.rootViewController = UIHostingController(rootView: PDFAnsicht(dokument: doc, quer: false, rtl: false, start: 1,
            ziel: .constant(nil), seiteGeaendert: { _, _ in }, tippen: {}).ignoresSafeArea())
        fenster.makeKeyAndVisible()
        defer { fenster.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        func finde(_ v: UIView) -> BlattPDFView? { (v as? BlattPDFView) ?? v.subviews.lazy.compactMap { finde($0) }.first }
        let v = try XCTUnwrap(finde(fenster))
        for (faktor, finger) in [(2.5, false), (5.0, false), (3.0, true)] {
            if finger {
                BlattPDFView.rollbereiche(v).first { $0.maximumZoomScale > $0.minimumZoomScale && abs($0.convert($0.bounds, to: v).minX) < 1 }
                    .map { $0.setZoomScale($0.minimumZoomScale * faktor, animated: true) }
            } else {
                v.scaleFactor = v.minScaleFactor * faktor
            }
            try await Task.sleep(for: .milliseconds(700))
            let seite = try XCTUnwrap(v.currentPage)
            let s = try XCTUnwrap(BlattPDFView.rollbereiche(v).first {
                $0.maximumZoomScale > $0.minimumZoomScale && abs($0.convert($0.bounds, to: v).minX) < 1
            })
            let i = s.adjustedContentInset
            let werte = "Zoom \(faktor) Finger \(finger): Skala \(v.scaleFactor)/\(v.minScaleFactor), Inhalt \(s.contentSize), Rand \(i), Bereiche \(BlattPDFView.rollbereiche(v).map { "\(type(of: $0)) \($0.contentInset.right)" })"
            s.setContentOffset(CGPoint(x: s.contentSize.width + i.right - s.bounds.width, y: s.contentSize.height + i.bottom - s.bounds.height), animated: false)
            try await Task.sleep(for: .milliseconds(300))
            var r = v.convert(seite.bounds(for: v.displayBox), from: seite)
            XCTAssertLessThanOrEqual(r.maxX, v.bounds.maxX - 10, "rechts, danach Rand \(s.contentInset); \(werte)")
            XCTAssertLessThanOrEqual(r.maxY, v.bounds.maxY - v.safeAreaInsets.bottom - 10, "unten, danach Rand \(s.contentInset); \(werte)")
            s.setContentOffset(CGPoint(x: -s.adjustedContentInset.left, y: -s.adjustedContentInset.top), animated: false)
            try await Task.sleep(for: .milliseconds(300))
            r = v.convert(seite.bounds(for: v.displayBox), from: seite)
            XCTAssertGreaterThanOrEqual(r.minX, 10, "links, danach Rand \(s.contentInset); \(werte)")
            XCTAssertGreaterThanOrEqual(r.minY, v.safeAreaInsets.top + 10, "oben, danach Rand \(s.contentInset); \(werte)")
        }
        v.scaleFactor = v.minScaleFactor
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(BlattPDFView.rollbereiche(v).filter { $0.maximumZoomScale > $0.minimumZoomScale }.allSatisfy { $0.contentInset == .zero })
    }

    func testAusgetauschtesPDFWirdNeuGeladen() {
        XCTAssertTrue(PDFZwischenspeicher.aktuell(seiten: 116, server: 116))
        XCTAssertFalse(PDFZwischenspeicher.aktuell(seiten: 232, server: 116))
        XCTAssertTrue(PDFZwischenspeicher.aktuell(seiten: 116, server: nil))
    }

    func testCoverDerNeuestenAusgabe() async throws {
        let zeitschrift = try await demo.reihenDetail(4)
        XCTAssertEqual(zeitschrift.neuesteAusgabe?.id, 402)   // 12.2026, nicht 11.2026
        let comic = try await demo.reihenDetail(1)
        XCTAssertNil(comic.neuesteAusgabe)
    }

    // MARK: Büchersuche

    func testKatalogBuch() throws {
        let json = #"{"trackId":7,"trackName":"Ein Buch","artistName":"Eine Autorin","artworkUrl100":"https://example.org/a/100x100bb.jpg","releaseDate":"2024-10-23T07:00:00Z","description":"<b>Eins</b> &amp; zwei<br />drei"}"#
        let b = try JSONDecoder().decode(KatalogBuch.self, from: Data(json.utf8))
        XCTAssertEqual(b.jahr, "2024")
        XCTAssertEqual(b.text, "Eins & zwei\ndrei")
        XCTAssertEqual(b.cover?.lastPathComponent, "600x600bb.jpg")
    }

    func testKatalogTippfehler() {
        XCTAssertEqual(BuchKatalog.ohneEinWort("Peinkover Orks"), ["Peinkover", "Orks"])
        XCTAssertEqual(BuchKatalog.ohneEinWort("Orks"), [])
        XCTAssertEqual(BuchKatalog.adresse("a&b c", land: "DE")?.query(percentEncoded: true)?.contains("a%26b"), true)
    }

    func testBaendeSortieren() {
        let namen = ["Ritter (Light Novel) Vol. 3", "Ritter (Manga) Vol. 2", "Ritter (Light Novel) Vol. 10", "Ein Einzelband",
                     "Ritter (Manga) Vol. 1", "Ritter (Light Novel) Vol. 1"]
        let gruppen = BuchKatalog.gruppen(namen.enumerated().map { KatalogBuch(trackId: $0.offset, trackName: $0.element) })
        XCTAssertEqual(gruppen.map(\.titel), ["Ritter (Light Novel)", "Ritter (Manga)", "Ein Einzelband"])
        XCTAssertEqual(gruppen.map { $0.buecher.map(\.id) }, [[5, 0, 2], [4, 1], [3]])   // 1, 3, 10 statt 1, 10, 3
        var reihe = MangaReihe(id: 1, titel: "Ritter", verlag: "", baende: 0, status: "", sprache: "en", novel: false, cover: "", folgt: false, eigen: false)
        XCTAssertEqual(BuchKatalog.ohneDoppelte(gruppen, neben: [reihe]).map(\.titel), ["Ritter (Light Novel)", "Ein Einzelband"])
        reihe.sprache = "de"
        XCTAssertEqual(BuchKatalog.ohneDoppelte(gruppen, neben: [reihe]).count, 3)   // andere Sprache: beide zeigen
        XCTAssertEqual(BuchKatalog.band("Burg, Band 05")?.nummer, 5)
        XCTAssertEqual(BuchKatalog.band("Burg, Band 05")?.reihe, "burg")
        XCTAssertEqual(BuchKatalog.band("Burg 12")?.nummer, 12)
        XCTAssertEqual(BuchKatalog.band("Burg, Vol. 3 (light novel)")?.reihe, "burg (light novel)")
        XCTAssertNil(BuchKatalog.band("Ein Einzelband"))
    }

    func testProtokoll() throws {
        let datei = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/p.txt")
        defer { try? FileManager.default.removeItem(at: datei.deletingLastPathComponent()) }
        let p = Protokoll(datei: datei)
        p.schreibe("eins\nzwei")
        p.schreibe("drei")
        XCTAssertEqual(p.ungesendet().map { String($0.dropFirst(24)) }, ["eins zwei", "drei"])
        p.gesendet(1)
        XCTAssertEqual(p.ungesendet().count, 1)
        for i in 0..<Protokoll.grenze { p.schreibe("\(i)") }
        XCTAssertLessThanOrEqual(p.ungesendet(hoechstens: .max).count, Protokoll.grenze)
        XCTAssertEqual(Protokoll(datei: datei).ungesendet().count, 0)   // Altes nach Neustart nicht noch einmal senden
        let e = URLError(.timedOut, userInfo: [NSURLErrorFailingURLStringErrorKey: "http://geheim.example"])
        XCTAssertFalse(Protokoll.kurz(e).contains("geheim"))
        p.leeren()
        XCTAssertFalse(FileManager.default.fileExists(atPath: datei.path))
    }

    func testMangaAntwort() throws {
        let json = #"{"reihe":{"id":-5,"titel":"Ritter","verlag":"","baende":2,"status":"läuft","sprache":"en","novel":true,"cover":"/titelbild/a","folgt":true,"eigen":false},"baende":[{"nr":1,"datum":"","stand":"da"},{"nr":2,"datum":"2027-01-01","stand":"kommt"}]}"#
        let d = try JSONDecoder().decode(MangaKatalog.Detail.self, from: Data(json.utf8))
        XCTAssertEqual(d.reihe.id, -5)
        XCTAssertEqual(d.baende.map(\.stand), [.da, .kommt])
    }

    func testBuchCharts() throws {
        let eintrag = #"{"im:name":{"label":"Neues Buch"},"im:artist":{"label":"A. Autorin"},"im:price":{"label":"9,99 €"},"im:image":[{"label":"https://example.org/a.jpg/0x55bb.png"},{"label":"https://example.org/a.jpg/0x170bb.png"}],"summary":{"label":"Text"},"link":{"attributes":{"href":"https://books.apple.com/de/book/id6494989923"}},"id":{"label":"x","attributes":{"im:id":"6494989923"}},"im:releaseDate":{"label":"2026-12-20T00:00:00-07:00"}}"#
        let b = try XCTUnwrap(BuchCharts.lies(Data(#"{"feed":{"entry":[\#(eintrag)]}}"#.utf8)).first)
        XCTAssertEqual(b.id, 6494989923)
        XCTAssertEqual(b.artistName, "A. Autorin")
        XCTAssertEqual(b.jahr, "2026")
        XCTAssertEqual(b.cover?.absoluteString, "https://example.org/a.jpg/600x600bb.png")
        XCTAssertEqual(b.trackViewUrl?.host(), "books.apple.com")
        XCTAssertEqual(try BuchCharts.lies(Data(#"{"feed":{"entry":\#(eintrag)}}"#.utf8)).count, 1)   // nur ein Eintrag: keine Liste
        XCTAssertEqual(try BuchCharts.lies(Data(#"{"feed":{}}"#.utf8)).count, 0)
        XCTAssertEqual(BuchCharts.adresse(.krimi, land: "DE")?.absoluteString, "https://itunes.apple.com/de/rss/toppaidebooks/limit=100/genre=9032/json")
    }

    func testNeueBuecher() throws {
        let heute = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-26T12:00:00Z"))
        let tage = ["2026-11-20", "2026-12-24", "2027-01-05", "2026-08-01"]   // letzter Monat, vorgestern, Vorbestellung, alt
        var liste = tage.enumerated().map { KatalogBuch(trackId: $0.offset, trackName: "B", releaseDate: $0.element + "T00:00:00-07:00") }
        liste.append(KatalogBuch(trackId: 9, trackName: "ohne Datum"))
        XCTAssertEqual(BuchCharts.neue(liste, heute: heute).map(\.id), [1, 0])
    }

    func testWunschAenderungen() {
        let a = Wunschliste.aenderungen(liste: [1, 2], gesendet: [2, 3], senden: true)
        XCTAssertEqual(a.hinzu, [1])
        XCTAssertEqual(a.weg, [3])
        let aus = Wunschliste.aenderungen(liste: [1, 2], gesendet: [2, 3], senden: false)
        XCTAssertEqual(aus.hinzu, [])
        XCTAssertEqual(aus.weg, [2, 3])          // Ausschalten nimmt alles zurück
    }

    @MainActor func testWunschliste() throws {
        let name = "test.\(UUID().uuidString)"
        let ablage = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { ablage.removePersistentDomain(forName: name) }
        let b = KatalogBuch(trackId: 1, trackName: "Ein Buch")
        let liste = Wunschliste(ablage: ablage)
        liste.umschalten(b)
        XCTAssertTrue(Wunschliste(ablage: ablage).enthaelt(b))   // übersteht einen Neustart
        liste.umschalten(b)
        XCTAssertTrue(Wunschliste(ablage: ablage).buecher.isEmpty)
        let c = KatalogBuch(trackId: 2, trackName: "Noch eins")
        liste.umschalten(b)
        liste.setze([b, c], gemerkt: true)
        XCTAssertEqual(liste.buecher.map(\.id).sorted(), [1, 2])   // Vorhandenes nicht doppelt
        liste.setze([b, c], gemerkt: false)
        XCTAssertTrue(liste.buecher.isEmpty)
    }

    func testDemoFolgen() async throws {
        let c = demo
        try await c.setzeFolgen(4, true)
        let an = try await c.folgt(4)
        XCTAssertTrue(an)
        let andere = try await c.folgt(1)
        XCTAssertFalse(andere)
        try await c.setzeFolgen(4, false)
        let aus = try await c.folgt(4)
        XCTAssertFalse(aus)
    }

    func testDemoLesestand() async throws {
        let c = demo
        try await c.speichere(Lesestand(volumeId: 20, chapterId: 201, pageNum: 4, seriesId: 2, libraryId: 2))
        let wert7 = try await c.lesestand(kapitel: 201)?.pageNum
        XCTAssertEqual(wert7, 4)
        let wert8 = try await c.weiterlesen().contains { $0.id == 2 }
        XCTAssertTrue(wert8)
        try await c.markiereReihe(2, gelesen: true)
        let wert9 = try await c.lesestand(kapitel: 201)?.pageNum
        XCTAssertEqual(wert9, 10)
        try await c.markiereReihe(2, gelesen: false)
        let wert10 = try await c.weiterlesenKapitel(reihe: 2).id
        XCTAssertEqual(wert10, 201)
    }
}
