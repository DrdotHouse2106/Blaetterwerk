import UIKit

/// Beispiel-Server ohne Netz: beantwortet die Kavita-Aufrufe der App für die Adresse `host` selbst.
/// Für Apples Prüfung und zum Ausprobieren ohne eigenen Server. Alle Inhalte (Bilder, PDF, Text)
/// entstehen hier im Code; es gibt keine fremden Werke und keine Netzzugriffe.
final class DemoServer: URLProtocol {
    static let host = "demo.blaetterwerk.invalid"
    static let adresse = "https://" + host
    static let schluessel = "demo"

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let (code, typ, daten) = Self.antwort(url: url, methode: request.httpMethod ?? "GET", koerper: Self.koerper(request))
        let r = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": typ])!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: daten)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func koerper(_ a: URLRequest) -> [String: Any] {
        var d = a.httpBody ?? Data()
        if d.isEmpty, let s = a.httpBodyStream {
            s.open()
            var puffer = [UInt8](repeating: 0, count: 4096)
            while s.hasBytesAvailable {
                let n = s.read(&puffer, maxLength: puffer.count)
                if n <= 0 { break }
                d.append(puffer, count: n)
            }
            s.close()
        }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }

    // MARK: Inhalt

    static let englisch = Bundle.main.preferredLocalizations.first == "en"
    static func t(_ de: String, _ en: String) -> String { englisch ? en : de }

    struct DReihe { let id: Int; let name: String; let bibliothek: Int; let format: MangaFormat; let farbton: CGFloat }
    struct DKapitel { let id: Int; let reihe: Int; let band: Int; let titel: String; let seiten: Int; let special: Bool }

    static let bibliotheken: [(id: Int, name: String, typ: BibliotheksTyp)] = [
        (1, t("Comics", "Comics"), .comic), (2, "Manga", .manga),
        (3, t("Bücher", "Books"), .buch), (4, t("Zeitschriften", "Magazines"), .buch)
    ]

    static let reihen = [
        DReihe(id: 1, name: t("Die Laternenreise", "The Lantern Journey"), bibliothek: 1, format: .archiv, farbton: 0.08),
        DReihe(id: 2, name: t("Wolkenwal", "Cloud Whale"), bibliothek: 2, format: .archiv, farbton: 0.55),
        DReihe(id: 3, name: t("Der Leuchtturmwärter", "The Lighthouse Keeper"), bibliothek: 3, format: .epub, farbton: 0.62),
        DReihe(id: 4, name: t("Werkstatt-Blatt", "Workshop Sheet"), bibliothek: 4, format: .pdf, farbton: 0.33)
    ]

    static let kapitel = [
        DKapitel(id: 101, reihe: 1, band: 10, titel: t("Aufbruch", "Departure"), seiten: 8, special: false),
        DKapitel(id: 102, reihe: 1, band: 10, titel: t("Der Turm", "The Tower"), seiten: 8, special: false),
        DKapitel(id: 201, reihe: 2, band: 20, titel: t("Über den Wolken", "Above the Clouds"), seiten: 10, special: false),
        DKapitel(id: 301, reihe: 3, band: 30, titel: t("Der Leuchtturmwärter", "The Lighthouse Keeper"), seiten: buchSeiten.count, special: false),
        DKapitel(id: 401, reihe: 4, band: 40, titel: t("Werkstatt-Blatt", "Workshop Sheet") + " 11.2026", seiten: 4, special: true),
        DKapitel(id: 402, reihe: 4, band: 40, titel: t("Werkstatt-Blatt", "Workshop Sheet") + " 12.2026", seiten: 4, special: true)
    ]

    // MARK: Lesestand (lokal auf dem Gerät)

    private static let standSchluessel = "demo.lesestand"
    static func gelesen(_ k: Int) -> Int {
        let d = UserDefaults.standard.dictionary(forKey: standSchluessel) as? [String: Int] ?? ["101": 3]
        return d["\(k)"] ?? 0
    }
    static func setze(_ k: Int, _ seite: Int) {
        var d = UserDefaults.standard.dictionary(forKey: standSchluessel) as? [String: Int] ?? ["101": 3]
        d["\(k)"] = seite
        UserDefaults.standard.set(d, forKey: standSchluessel)
    }

    private static let folgenSchluessel = "demo.folgen"
    static var gefolgt: [Int] {
        get { UserDefaults.standard.array(forKey: folgenSchluessel) as? [Int] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: folgenSchluessel) }
    }

    // MARK: JSON wie Kavita

    static func reiheJSON(_ r: DReihe) -> [String: Any] {
        let k = kapitel.filter { $0.reihe == r.id }
        return ["id": r.id, "name": r.name, "pages": k.reduce(0) { $0 + $1.seiten },
                "pagesRead": k.reduce(0) { $0 + min(gelesen($1.id), $1.seiten) },
                "format": r.format.rawValue, "libraryId": r.bibliothek,
                "libraryName": bibliotheken.first { $0.id == r.bibliothek }?.name ?? ""]
    }

    static func kapitelJSON(_ k: DKapitel) -> [String: Any] {
        ["id": k.id, "range": k.special ? k.titel : "\(k.id % 100)", "title": k.titel, "titleName": k.titel,
         "pages": k.seiten, "pagesRead": min(gelesen(k.id), k.seiten), "isSpecial": k.special, "volumeId": k.band,
         "format": reihen.first { $0.id == k.reihe }!.format.rawValue]
    }

    static func detailJSON(_ r: DReihe) -> [String: Any] {
        let k = kapitel.filter { $0.reihe == r.id }
        let baende = k.contains { $0.special } ? [] : [["id": r.id * 10, "name": "1", "minNumber": 1,
                                                        "chapters": k.map(kapitelJSON)] as [String: Any]]
        return ["volumes": baende, "chapters": [Any](), "specials": k.filter(\.special).map(kapitelJSON),
                "libraryType": bibliotheken.first { $0.id == r.bibliothek }!.typ.rawValue]
    }

    static func infoJSON(_ k: DKapitel) -> [String: Any] {
        let r = reihen.first { $0.id == k.reihe }!
        let groesse = r.format == .pdf ? (595, 842) : (800, 1200)
        return ["chapterNumber": "\(k.id % 100)", "volumeNumber": "1", "volumeId": k.band, "seriesName": r.name,
                "seriesFormat": r.format.rawValue, "seriesId": r.id, "libraryId": r.bibliothek,
                "libraryType": bibliotheken.first { $0.id == r.bibliothek }!.typ.rawValue,
                "title": k.titel, "pages": k.seiten,
                "pageDimensions": (0..<k.seiten).map { ["width": groesse.0, "height": groesse.1, "pageNumber": $0, "isWide": false] as [String: Any] }]
    }

    static func standJSON(_ k: DKapitel) -> [String: Any] {
        ["volumeId": k.band, "chapterId": k.id, "pageNum": gelesen(k.id), "seriesId": k.reihe,
         "libraryId": reihen.first { $0.id == k.reihe }!.bibliothek]
    }

    // MARK: Anfragen

    static func antwort(url: URL, methode: String, koerper: [String: Any]) -> (Int, String, Data) {
        let p = url.path.lowercased()
        let q = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") },
                           uniquingKeysWith: { a, _ in a })
        func zahl(_ name: String) -> Int { Int(q[name.lowercased()] ?? "") ?? Int("\(koerper[name] ?? "")") ?? -1 }
        func json(_ wert: Any) -> (Int, String, Data) {
            (200, "application/json", (try? JSONSerialization.data(withJSONObject: wert, options: .fragmentsAllowed)) ?? Data())
        }
        let k = kapitel.first { $0.id == zahl("chapterId") }
        let r = reihen.first { $0.id == zahl("seriesId") }

        switch p {
        case "/api/account/login":
            return json(["username": "Demo", "apiKey": schluessel])
        case "/api/library/libraries":
            return json(bibliotheken.map { ["id": $0.id, "name": $0.name, "type": $0.typ.rawValue] as [String: Any] })
        case "/api/series/on-deck":
            return json(reihen.filter { r in let j = reiheJSON(r); return (j["pagesRead"] as! Int) > 0 && (j["pagesRead"] as! Int) < (j["pages"] as! Int) }.map(reiheJSON))
        case "/api/series/recently-added-v2":
            return json(reihen.reversed().map(reiheJSON))
        case "/api/series/v2":
            return json(gefiltert(koerper).map(reiheJSON))
        case "/api/series/series-detail":
            guard let r else { break }
            return json(detailJSON(r))
        case "/api/search/search":
            let text = (q["querystring"] ?? "").lowercased()
            return json(["series": reihen.filter { $0.name.lowercased().contains(text) }.map {
                ["seriesId": $0.id, "name": $0.name, "libraryId": $0.bibliothek] as [String: Any] }] as [String: Any])
        case "/api/reader/continue-point":
            guard let r else { break }
            let liste = kapitel.filter { $0.reihe == r.id }
            return json(kapitelJSON(liste.first { gelesen($0.id) < $0.seiten } ?? liste[0]))
        case "/api/reader/chapter-info":
            guard let k else { break }
            return json(infoJSON(k))
        case "/api/reader/next-chapter":
            guard let k = kapitel.first(where: { $0.id == zahl("currentChapterId") }) else { break }
            let liste = kapitel.filter { $0.reihe == k.reihe }
            let i = liste.firstIndex { $0.id == k.id }! + 1
            return json(i < liste.count ? liste[i].id : -1)
        case "/api/reader/get-progress":
            guard let k else { break }
            return json(standJSON(k))
        case "/api/reader/progress":
            guard let k else { break }
            setze(k.id, max(0, zahl("pageNum")))
            return json([String: Any]())
        case "/api/reader/mark-chapter-read":
            guard let k else { break }
            setze(k.id, k.seiten)
            return json([String: Any]())
        case "/api/reader/mark-read", "/api/reader/mark-unread":
            guard let r else { break }
            for k in kapitel where k.reihe == r.id { setze(k.id, p.hasSuffix("unread") ? 0 : k.seiten) }
            return json([String: Any]())
        case "/api/want-to-read":
            guard let r else { break }
            return json(gefolgt.contains(r.id))
        case "/api/want-to-read/add-series", "/api/want-to-read/remove-series":
            let ids = koerper["seriesIds"] as? [Int] ?? []
            gefolgt = gefolgt.filter { !ids.contains($0) } + (p.hasSuffix("add-series") ? ids : [])
            return json([String: Any]())
        case "/api/reader/image":
            guard let k else { break }
            return (200, "image/jpeg", DemoInhalt.seite(k, max(0, zahl("page"))))
        case "/api/reader/pdf":
            guard let k else { break }
            return (200, "application/pdf", DemoInhalt.pdf(k))
        case "/api/image/series-cover":
            guard let r else { break }
            return (200, "image/jpeg", DemoInhalt.cover(r))
        case "/api/image/chapter-cover", "/api/image/volume-cover":
            let id = k?.reihe ?? zahl("volumeId") / 10
            guard let r = reihen.first(where: { $0.id == id }) else { break }
            return (200, "image/jpeg", DemoInhalt.cover(r))
        default:
            // /api/book/{kapitel}/book-info | chapters | book-page
            let teile = p.split(separator: "/")
            guard teile.count == 4, teile[1] == "book", let id = Int(teile[2]), let k = kapitel.first(where: { $0.id == id }) else { break }
            switch teile[3] {
            case "book-info":
                return json(["bookTitle": k.titel, "seriesId": k.reihe, "volumeId": k.band, "libraryId": 3, "pages": buchSeiten.count] as [String: Any])
            case "chapters":
                return json(buchSeiten.enumerated().map { ["title": $0.element.titel, "page": $0.offset, "children": [Any]()] as [String: Any] })
            case "book-page":
                let s = buchSeiten[min(max(0, zahl("page")), buchSeiten.count - 1)]
                return json("<h2>\(s.titel)</h2>" + s.text.map { "<p>\($0)</p>" }.joined())
            default: break
            }
        }
        return (404, "text/plain", Data("Nicht gefunden".utf8))
    }

    /// Filter aus /api/Series/v2: Bibliothek (Feld 19), Name (1), Lesestand (20); Sortierung 9 = Zufall.
    static func gefiltert(_ koerper: [String: Any]) -> [DReihe] {
        var liste = reihen
        for a in koerper["statements"] as? [[String: Any]] ?? [] {
            let feld = a["field"] as? Int, vergleich = a["comparison"] as? Int, wert = a["value"] as? String ?? ""
            switch feld ?? -1 {
            case 19:
                let ids = Set(wert.split(separator: ",").compactMap { Int($0) })
                liste = liste.filter { ids.contains($0.bibliothek) }
            case 1:
                liste = liste.filter { $0.name.localizedCaseInsensitiveContains(wert) }
            case 20:
                liste = liste.filter { r in
                    let j = reiheJSON(r), seiten = j["pages"] as! Int, gelesen = j["pagesRead"] as! Int
                    let prozent = seiten > 0 ? gelesen * 100 / seiten : 0
                    switch vergleich ?? -1 {
                    case 0: return prozent == (Int(wert) ?? 0)
                    case 1: return prozent > (Int(wert) ?? 0)
                    case 3: return prozent < (Int(wert) ?? 100)
                    default: return true
                    }
                }
            default: break
            }
        }
        let sortierung = (koerper["sortOptions"] as? [String: Any])?["sortField"] as? Int
        return sortierung == 9 ? liste.shuffled() : liste
    }

    // MARK: Buchtext (eigener Text)

    static let buchSeiten: [(titel: String, text: [String])] = englisch ? [
        ("1. The Lamp", ["On the last rock before the open sea stood a small lighthouse, and in it lived Ole, who had kept its lamp burning for thirty years.",
                         "Every evening he climbed the hundred and twelve steps, polished the glass and lit the wick. Every morning he wrote one line in the logbook: weather, wind, ships."]),
        ("2. The Storm", ["One autumn night the wind rose so suddenly that the gulls fled inland. The waves climbed the rocks and knocked against the door like heavy fists.",
                          "Ole did not sleep. He sat beside the lamp, trimmed the wick every hour and listened to the glass humming in the gale."]),
        ("3. The Ship", ["Towards morning he saw a light far out, low on the water, rising and falling. A fishing boat had lost its way and was drifting towards the reef.",
                         "Ole turned the great lens by hand so that the beam swept slowly across the boat, again and again, until it found the narrow channel."]),
        ("4. The Logbook", ["When the sea was calm again, the fishermen rowed over with bread, smoked fish and a bottle of something strong.",
                            "That evening Ole wrote a longer line than usual. Then he climbed the hundred and twelve steps and lit the lamp, as always."])
    ] : [
        ("1. Die Lampe", ["Auf dem letzten Felsen vor dem offenen Meer stand ein kleiner Leuchtturm, und darin wohnte Ole, der seit dreißig Jahren seine Lampe brennen ließ.",
                          "Jeden Abend stieg er die hundertzwölf Stufen hinauf, putzte das Glas und zündete den Docht an. Jeden Morgen schrieb er eine Zeile ins Logbuch: Wetter, Wind, Schiffe."]),
        ("2. Der Sturm", ["In einer Herbstnacht kam der Wind so plötzlich, dass die Möwen landeinwärts flohen. Die Wellen kletterten die Felsen hinauf und schlugen gegen die Tür wie schwere Fäuste.",
                          "Ole schlief nicht. Er saß neben der Lampe, kürzte jede Stunde den Docht und hörte, wie das Glas im Sturm summte."]),
        ("3. Das Schiff", ["Gegen Morgen sah er weit draußen ein Licht, tief über dem Wasser, das stieg und fiel. Ein Fischerboot hatte die Richtung verloren und trieb auf das Riff zu.",
                           "Ole drehte die große Linse von Hand, sodass der Strahl langsam über das Boot strich, wieder und wieder, bis es die schmale Durchfahrt fand."]),
        ("4. Das Logbuch", ["Als das Meer wieder ruhig war, ruderten die Fischer herüber, mit Brot, Räucherfisch und einer Flasche von etwas Starkem.",
                            "An diesem Abend schrieb Ole eine längere Zeile als sonst. Dann stieg er die hundertzwölf Stufen hinauf und zündete die Lampe an, wie immer."])
    ]
}

/// Erzeugt Bilder und PDFs für den Demo-Server.
enum DemoInhalt {
    private static let zeilen = [
        DemoServer.t("Mira nimmt die alte Laterne vom Haken.", "Mira takes the old lantern off its hook."),
        DemoServer.t("„Der Turm braucht wieder Licht.“", "“The tower needs light again.”"),
        DemoServer.t("Der Weg führt über drei Hügel.", "The path crosses three hills."),
        DemoServer.t("Am Bach wartet ein Fuchs.", "A fox waits by the stream."),
        DemoServer.t("„Kommst du mit?“ – „Vielleicht.“", "“Coming along?” – “Maybe.”"),
        DemoServer.t("Die Sonne sinkt hinter den Wald.", "The sun sinks behind the forest."),
        DemoServer.t("Über den Wolken zieht ein Wal.", "A whale drifts above the clouds."),
        DemoServer.t("Er singt so tief, dass die Luft zittert.", "He sings so deep the air trembles."),
        DemoServer.t("Endlich: der Turm am Horizont.", "At last: the tower on the horizon."),
        DemoServer.t("Hundert Stufen, dann ist es still.", "A hundred steps, then silence."),
        DemoServer.t("Die Laterne leuchtet über das Tal.", "The lantern shines across the valley."),
        DemoServer.t("Ende – fürs Erste.", "The end – for now.")
    ]

    private static func zeichne(_ groesse: CGSize, _ malen: (CGContext) -> Void) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: groesse, format: format).jpegData(withCompressionQuality: 0.8) { malen($0.cgContext) }
    }

    private static func text(_ s: String, _ rahmen: CGRect, groesse: CGFloat, farbe: UIColor = .black, fett: Bool = false, mitte: Bool = false) {
        let absatz = NSMutableParagraphStyle()
        absatz.alignment = mitte ? .center : .left
        (s as NSString).draw(in: rahmen, withAttributes: [.font: UIFont.systemFont(ofSize: groesse, weight: fett ? .bold : .regular),
                                                          .foregroundColor: farbe, .paragraphStyle: absatz])
    }

    /// Comic-/Manga-Seite: drei Felder mit Himmel, Hügel, Kreis und einer Zeile Text.
    static func seite(_ k: DemoServer.DKapitel, _ nr: Int) -> Data {
        let farbton = DemoServer.reihen.first { $0.id == k.reihe }?.farbton ?? 0
        return zeichne(CGSize(width: 800, height: 1200)) { c in
            UIColor(hue: farbton, saturation: 0.12, brightness: 0.97, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 800, height: 1200))
            for i in 0..<3 {
                let r = CGRect(x: 40, y: 40 + CGFloat(i) * 380, width: 720, height: 350)
                let n = (k.id % 100) * 31 + nr * 3 + i
                let feld = UIBezierPath(roundedRect: r, cornerRadius: 14)
                UIColor(hue: farbton, saturation: 0.25, brightness: 1, alpha: 1).setFill()
                feld.fill()
                c.saveGState()
                feld.addClip()
                UIColor(hue: farbton + 0.3, saturation: 0.35, brightness: 0.75, alpha: 1).setFill()
                UIBezierPath(ovalIn: CGRect(x: r.minX - 120 + CGFloat(n % 4) * 90, y: r.maxY - 150, width: 700, height: 300)).fill()
                UIColor(hue: farbton + 0.1, saturation: 0.7, brightness: 0.95, alpha: 1).setFill()
                UIBezierPath(ovalIn: CGRect(x: r.minX + 60 + CGFloat(n % 5) * 110, y: r.minY + 40, width: 90, height: 90)).fill()
                c.restoreGState()
                UIColor.black.setStroke()
                feld.lineWidth = 6
                feld.stroke()
                let blase = CGRect(x: r.minX + 30, y: r.minY + 150, width: r.width - 60, height: 70)
                UIColor.white.setFill()
                UIBezierPath(roundedRect: blase, cornerRadius: 30).fill()
                text(zeilen[n % zeilen.count], blase.insetBy(dx: 20, dy: 16), groesse: 28, fett: true, mitte: true)
            }
            text("\(nr + 1)", CGRect(x: 0, y: 1162, width: 800, height: 30), groesse: 22, farbe: .darkGray, mitte: true)
        }
    }

    static func cover(_ r: DemoServer.DReihe) -> Data {
        zeichne(CGSize(width: 400, height: 600)) { c in
            UIColor(hue: r.farbton, saturation: 0.55, brightness: 0.6, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
            UIColor(hue: r.farbton + 0.08, saturation: 0.5, brightness: 0.9, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 60, y: 260, width: 280, height: 280)).fill()
            text(r.name, CGRect(x: 30, y: 60, width: 340, height: 160), groesse: 44, farbe: .white, fett: true, mitte: true)
            text("Blätterwerk Demo", CGRect(x: 30, y: 550, width: 340, height: 30), groesse: 18, farbe: .white, mitte: true)
        }
    }

    /// Zeitschrift als PDF: Kopfleiste mit Ausgabe, Überschrift, zwei Spalten Text.
    static func pdf(_ k: DemoServer.DKapitel) -> Data {
        let seite = CGRect(x: 0, y: 0, width: 595, height: 842)
        let themen = [
            DemoServer.t("Holz richtig lagern", "Storing wood properly"), DemoServer.t("Schärfen in fünf Minuten", "Sharpening in five minutes"),
            DemoServer.t("Ordnung an der Werkbank", "A tidy workbench"), DemoServer.t("Leserfragen", "Reader questions")
        ]
        let absatz = DemoServer.t(
            "Gutes Werkzeug ist nur die halbe Arbeit. Wer sich vor dem ersten Schnitt einen Moment Zeit nimmt, misst zweimal, markiert sauber und legt alles bereit, spart später Zeit und Material. Dieser Beitrag ist ein Beispieltext für die Demo von Blätterwerk.",
            "Good tools are only half the job. Taking a moment before the first cut to measure twice, mark cleanly and lay everything out saves time and material later. This article is sample text for the Blätterwerk demo.")
        return UIGraphicsPDFRenderer(bounds: seite).pdfData { c in
            for n in 0..<k.seiten {
                c.beginPage()
                UIColor(hue: 0.33, saturation: 0.5, brightness: 0.45, alpha: 1).setFill()
                c.fill(CGRect(x: 0, y: 0, width: 595, height: 90))
                text(k.titel, CGRect(x: 36, y: 28, width: 523, height: 40), groesse: 26, farbe: .white, fett: true)
                text(themen[n % themen.count], CGRect(x: 36, y: 120, width: 523, height: 40), groesse: 24, fett: true)
                for spalte in 0..<2 {
                    text(Array(repeating: absatz, count: 3).joined(separator: "\n\n"),
                         CGRect(x: 36 + CGFloat(spalte) * 270, y: 180, width: 253, height: 600), groesse: 11)
                }
                text("\(n + 1)", CGRect(x: 0, y: 800, width: 595, height: 20), groesse: 10, farbe: .gray, mitte: true)
            }
        }
    }
}
