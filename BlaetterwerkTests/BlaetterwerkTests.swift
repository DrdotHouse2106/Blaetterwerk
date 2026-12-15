import XCTest
@testable import Blaetterwerk

final class BlaetterwerkTests: XCTestCase {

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
        XCTAssertNil(Kapitel.ausgabenSchluessel(aus: "Sonderheft"))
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
}
