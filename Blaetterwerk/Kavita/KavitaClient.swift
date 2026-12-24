import Foundation

enum KavitaFehler: LocalizedError {
    case ungueltigeAdresse
    case anmeldungFehlgeschlagen
    case keinSchluessel
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .ungueltigeAdresse: return String(localized: "Die Server-Adresse ist ungültig.")
        case .anmeldungFehlgeschlagen: return String(localized: "Benutzername oder Passwort falsch.")
        case .keinSchluessel: return String(localized: "Der Server hat keinen Auth-Key geliefert.")
        case .http(let code, let text): return String(localized: "Serverfehler \(code): \(text)")
        }
    }
}

/// Spricht die normale Kavita-API an. Authentifiziert wird überall mit dem persönlichen
/// Auth-Key (Header `x-api-key`), den Kavita seit 0.9 für jeden Endpunkt akzeptiert.
struct KavitaClient: Sendable {
    let basis: URL
    let schluessel: String

    static let sitzung: URLSession = {
        let k = URLSessionConfiguration.default
        k.urlCache = URLCache(memoryCapacity: 64 << 20, diskCapacity: 512 << 20)
        k.httpMaximumConnectionsPerHost = 6
        k.timeoutIntervalForRequest = 30
        k.protocolClasses = [DemoServer.self] + (k.protocolClasses ?? [])
        return URLSession(configuration: k)
    }()

    static let dekodierer = JSONDecoder()

    // MARK: Anmeldung

    /// Normalisiert eine eingegebene Adresse („kavita.example.org“ → „https://kavita.example.org“).
    static func adresse(aus text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        guard let url = URL(string: t), url.host != nil else { return nil }
        return url
    }

    /// Meldet sich mit Benutzer/Passwort oder nur mit Auth-Key an und liefert den Auth-Key.
    static func anmelden(basis: URL, benutzer: String, passwort: String, schluessel: String) async throws -> (schluessel: String, benutzer: Benutzer) {
        var anfrage = URLRequest(url: basis.appending(path: "api/Account/login"))
        anfrage.httpMethod = "POST"
        anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let koerper: [String: String] = schluessel.isEmpty
            ? ["username": benutzer, "password": passwort]
            : ["apiKey": schluessel]
        anfrage.httpBody = try JSONEncoder().encode(koerper)
        let (daten, antwort) = try await sitzung.data(for: anfrage)
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 400 { throw KavitaFehler.anmeldungFehlgeschlagen }
        guard (200..<300).contains(code) else { throw KavitaFehler.http(code, String(decoding: daten.prefix(200), as: UTF8.self)) }
        let b = try dekodierer.decode(Benutzer.self, from: daten)
        let key = schluessel.isEmpty ? (b.apiKey ?? "") : schluessel
        guard !key.isEmpty else { throw KavitaFehler.keinSchluessel }
        return (key, b)
    }

    // MARK: Grundlagen

    func url(_ pfad: String, _ parameter: [String: Any] = [:]) -> URL {
        var k = URLComponents(url: basis.appending(path: pfad), resolvingAgainstBaseURL: false)!
        if !parameter.isEmpty {
            k.queryItems = parameter.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: "\($0.value)") }
        }
        return k.url!
    }

    /// URL mit Schlüssel als Parameter, für Bilder, PDF und Web-Ansicht.
    func urlMitSchluessel(_ pfad: String, _ parameter: [String: Any] = [:]) -> URL {
        var p = parameter
        p["apiKey"] = schluessel
        return url(pfad, p)
    }

    func anfrage(_ pfad: String, _ parameter: [String: Any] = [:], methode: String = "GET", koerper: Data? = nil) -> URLRequest {
        var a = URLRequest(url: url(pfad, parameter))
        a.httpMethod = methode
        a.setValue(schluessel, forHTTPHeaderField: "x-api-key")
        if let koerper {
            a.httpBody = koerper
            a.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return a
    }

    func daten(_ a: URLRequest) async throws -> Data {
        let (d, antwort) = try await Self.sitzung.data(for: a)
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw KavitaFehler.http(code, String(decoding: d.prefix(200), as: UTF8.self)) }
        return d
    }

    func hole<T: Decodable>(_ typ: T.Type, _ pfad: String, _ parameter: [String: Any] = [:]) async throws -> T {
        try await Self.dekodierer.decode(T.self, from: daten(anfrage(pfad, parameter)))
    }

    func sende<T: Decodable, K: Encodable>(_ typ: T.Type, _ pfad: String, _ parameter: [String: Any] = [:], _ koerper: K) async throws -> T {
        try await Self.dekodierer.decode(T.self, from: daten(anfrage(pfad, parameter, methode: "POST", koerper: JSONEncoder().encode(koerper))))
    }

    func sende<K: Encodable>(_ pfad: String, _ koerper: K) async throws {
        _ = try await daten(anfrage(pfad, methode: "POST", koerper: JSONEncoder().encode(koerper)))
    }

    // MARK: Inhalte

    func bibliotheken() async throws -> [Bibliothek] {
        try await hole([Bibliothek].self, "api/Library/libraries")
    }

    func weiterlesen() async throws -> [Reihe] {
        let d = try await daten(anfrage("api/Series/on-deck", ["PageNumber": 1, "PageSize": 60], methode: "POST"))
        return try Self.dekodierer.decode([Reihe].self, from: d)
    }

    func neuHinzugefuegt() async throws -> [Reihe] {
        let f = ReihenFilter(statements: [], sortOptions: .init(sortField: Sortierfeld.hinzugefuegt.rawValue, isAscending: false))
        return try await sende([Reihe].self, "api/Series/recently-added-v2", ["PageNumber": 1, "PageSize": 30], f)
    }

    func reihen(bibliothek: Int, suche: String, sortierung: Sortierfeld, aufsteigend: Bool, lesefilter: Lesefilter, seite: Int, groesse: Int = 60) async throws -> [Reihe] {
        var aussagen = [ReihenFilter.Aussage(comparison: 0, field: 19, value: "\(bibliothek)")]
        if !suche.isEmpty { aussagen.append(.init(comparison: 7, field: 1, value: suche)) }
        switch lesefilter {
        case .alle: break
        case .ungelesen: aussagen.append(.init(comparison: 0, field: 20, value: "0"))
        case .gelesen: aussagen.append(.init(comparison: 0, field: 20, value: "100"))
        case .angefangen:
            aussagen.append(.init(comparison: 1, field: 20, value: "0"))
            aussagen.append(.init(comparison: 3, field: 20, value: "100"))
        }
        let f = ReihenFilter(statements: aussagen, sortOptions: .init(sortField: sortierung.rawValue, isAscending: aufsteigend))
        return try await sende([Reihe].self, "api/Series/v2", ["PageNumber": seite, "PageSize": groesse], f)
    }

    /// Reihen aus mehreren Bibliotheken, z. B. für die Startseite (Sortierfeld 4 = neuestes Kapitel, 9 = Zufall).
    func stoebern(bibliotheken: [Int], sortierfeld: Int, anzahl: Int = 20) async throws -> [Reihe] {
        let wert = bibliotheken.map(String.init).joined(separator: ",")
        let f = ReihenFilter(statements: [.init(comparison: 5, field: 19, value: wert)],
                             sortOptions: .init(sortField: sortierfeld, isAscending: false))
        return try await sende([Reihe].self, "api/Series/v2", ["PageNumber": 1, "PageSize": anzahl], f)
    }

    func reihe(_ id: Int) async throws -> Reihe { try await hole(Reihe.self, "api/Series/\(id)") }

    func reihenDetail(_ id: Int) async throws -> ReihenDetail {
        try await hole(ReihenDetail.self, "api/Series/series-detail", ["seriesId": id])
    }

    func suche(_ text: String) async throws -> [SuchReihe] {
        try await hole(SuchErgebnis.self, "api/Search/search", ["queryString": text, "includeChapterAndFiles": false]).series ?? []
    }

    func weiterlesenKapitel(reihe: Int) async throws -> Kapitel {
        try await hole(Kapitel.self, "api/Reader/continue-point", ["seriesId": reihe])
    }

    // MARK: Lesen

    func kapitelInfo(_ kapitel: Int) async throws -> KapitelInfo {
        try await hole(KapitelInfo.self, "api/Reader/chapter-info", ["chapterId": kapitel, "includeDimensions": true, "extractPdf": true])
    }

    func seitenURL(kapitel: Int, seite: Int) -> URL {
        urlMitSchluessel("api/Reader/image", ["chapterId": kapitel, "page": seite, "extractPdf": true])
    }

    func pdfURL(kapitel: Int) -> URL { urlMitSchluessel("api/Reader/pdf", ["chapterId": kapitel]) }

    func coverURL(reihe: Int) -> URL { urlMitSchluessel("api/Image/series-cover", ["seriesId": reihe]) }
    func coverURL(kapitel: Int) -> URL { urlMitSchluessel("api/Image/chapter-cover", ["chapterId": kapitel]) }
    func coverURL(band: Int) -> URL { urlMitSchluessel("api/Image/volume-cover", ["volumeId": band]) }

    func naechstesKapitel(reihe: Int, band: Int, kapitel: Int) async throws -> Int? {
        let id = try await hole(Int.self, "api/Reader/next-chapter", ["seriesId": reihe, "volumeId": band, "currentChapterId": kapitel])
        return id > 0 ? id : nil
    }

    func lesestand(kapitel: Int) async throws -> Lesestand? {
        var a = anfrage("api/Reader/get-progress", ["chapterId": kapitel])
        a.timeoutInterval = 6   // offline nicht lange warten
        let d = try await daten(a)
        return d.isEmpty ? nil : try? Self.dekodierer.decode(Lesestand.self, from: d)
    }

    func speichere(_ stand: Lesestand) async throws { try await sende("api/Reader/progress", stand) }

    func markiereKapitel(reihe: Int, kapitel: Int, gelesen: Bool) async throws {
        if gelesen {
            try await sende("api/Reader/mark-chapter-read", ["seriesId": reihe, "chapterId": kapitel])
        } else {
            // Ungelesen: Lesestand auf Seite 0 setzen
            let info = try await kapitelInfo(kapitel)
            try await speichere(Lesestand(volumeId: info.volumeId, chapterId: kapitel, pageNum: 0, seriesId: reihe, libraryId: info.libraryId))
        }
    }

    func markiereReihe(_ reihe: Int, gelesen: Bool) async throws {
        try await sende(gelesen ? "api/Reader/mark-read" : "api/Reader/mark-unread", ["seriesId": reihe])
    }

    // MARK: Reihen folgen (Kavita-Liste „Möchte ich lesen“)

    func folgt(_ reihe: Int) async throws -> Bool { try await hole(Bool.self, "api/want-to-read", ["seriesId": reihe]) }

    func setzeFolgen(_ reihe: Int, _ an: Bool) async throws {
        try await sende(an ? "api/want-to-read/add-series" : "api/want-to-read/remove-series", ["seriesIds": [reihe]])
    }

    // MARK: Bücher (EPUB)

    func buchInfo(_ kapitel: Int) async throws -> BuchInfo { try await hole(BuchInfo.self, "api/Book/\(kapitel)/book-info") }
    func buchInhalt(_ kapitel: Int) async throws -> [BuchKapitel] { try await hole([BuchKapitel].self, "api/Book/\(kapitel)/chapters") }

    /// HTML einer Buchseite. Kavita schreibt Ressourcen als „//host/api/book/…“; das wird auf die
    /// eingegebene Server-Adresse umgebogen, damit es auch hinter einem Reverse-Proxy geht.
    func buchSeite(_ kapitel: Int, seite: Int) async throws -> String {
        var a = anfrage("api/Book/\(kapitel)/book-page", ["page": seite])
        a.setValue("text/plain, application/json", forHTTPHeaderField: "Accept")
        let d = try await daten(a)
        var html = (try? Self.dekodierer.decode(String.self, from: d)) ?? String(decoding: d, as: UTF8.self)
        let ziel = basis.absoluteString + "/api/book/"
        html = html.replacingOccurrences(of: #"(?:https?:)?//[^"'\s()]+?/api/book/"#, with: ziel, options: [.regularExpression, .caseInsensitive])
        return html
    }
}
