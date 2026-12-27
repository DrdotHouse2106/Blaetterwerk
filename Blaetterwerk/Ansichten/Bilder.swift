import SwiftUI
import ImageIO

/// Lädt Bilder (Netz oder Datei), verkleinert sie beim Dekodieren auf die Zielbreite
/// und hält sie im Speicher. Wichtig für lange Webtoon-Folgen.
final class BildLader: @unchecked Sendable {
    static let shared = BildLader()
    private let cache = NSCache<NSString, UIImage>()
    private var laufend: [String: Task<UIImage?, Never>] = [:]
    private let sperre = NSLock()

    private init() { cache.totalCostLimit = 300 << 20 }

    func zwischengespeichert(_ url: URL, breite: CGFloat) -> UIImage? {
        cache.object(forKey: schluessel(url, breite) as NSString)
    }

    private func schluessel(_ url: URL, _ breite: CGFloat) -> String { "\(Int(breite))|\(url.absoluteString)" }

    func bild(_ url: URL, breite: CGFloat) async -> UIImage? {
        let k = schluessel(url, breite)
        if let b = cache.object(forKey: k as NSString) { return b }
        let aufgabe: Task<UIImage?, Never> = sperre.withLock {
            if let t = laufend[k] { return t }
            let neu = Task.detached(priority: .userInitiated) { [weak self] () -> UIImage? in
                guard let self else { return nil }
                let beginn = Date()
                let daten: Data?
                if url.isFileURL {
                    daten = try? Data(contentsOf: url)
                } else {
                    do { daten = try await KavitaClient.sitzung.data(from: url).0 } catch {
                        daten = nil
                        Protokoll.notiere("Bild fehlt nach \(Protokoll.ms(seit: beginn)), \(Protokoll.kurz(error))")
                    }
                }
                let geladen = Date()
                guard let daten else { return nil }
                guard let b = Self.verkleinert(daten, breite: breite) else { Protokoll.notiere("Bild unlesbar, \(daten.count) Byte"); return nil }
                if Date().timeIntervalSince(beginn) > 1 {
                    Protokoll.notiere("Bild langsam: \(daten.count / 1024) KB in \(Int(geladen.timeIntervalSince(beginn) * 1000)) ms geladen, in \(Protokoll.ms(seit: geladen)) entpackt")
                }
                self.cache.setObject(b, forKey: k as NSString, cost: Int(b.size.width * b.size.height * b.scale * b.scale * 4))
                return b
            }
            laufend[k] = neu
            return neu
        }
        let b = await aufgabe.value
        sperre.withLock { laufend[k] = nil }
        return b
    }

    /// Lädt im Hintergrund vor, ohne auf das Ergebnis zu warten.
    func vorladen(_ urls: [URL], breite: CGFloat) {
        for u in urls where zwischengespeichert(u, breite: breite) == nil {
            Task.detached(priority: .utility) { _ = await self.bild(u, breite: breite) }
        }
    }

    static func verkleinert(_ daten: Data, breite: CGFloat) -> UIImage? {
        guard let quelle = CGImageSourceCreateWithData(daten as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let eig = CGImageSourceCopyPropertiesAtIndex(quelle, 0, nil) as? [CFString: Any]
        let w = (eig?[kCGImagePropertyPixelWidth] as? CGFloat) ?? breite
        let h = (eig?[kCGImagePropertyPixelHeight] as? CGFloat) ?? breite
        // Längste Kante so wählen, dass die Breite der Zielbreite entspricht (nie vergrößern)
        let faktor = min(1, breite / max(w, 1))
        let maxKante = max(w, h) * faktor
        let opt: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxKante)
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(quelle, 0, opt as CFDictionary) else { return UIImage(data: daten) }
        return UIImage(cgImage: cg)
    }
}

/// Zeigt ein Bild aus dem `BildLader`.
struct NetzBild: View {
    let url: URL?
    var breite: CGFloat = 400
    var fuellen = true
    @State private var bild: UIImage?

    var body: some View {
        ZStack {
            if let bild {
                Image(uiImage: bild).resizable().aspectRatio(contentMode: fuellen ? .fill : .fit)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .task(id: url) {
            guard let url else { return }
            let pixel = breite * UIScreen.main.scale
            bild = BildLader.shared.zwischengespeichert(url, breite: pixel)
            if bild == nil { bild = await BildLader.shared.bild(url, breite: pixel) }
        }
    }
}

/// Liefert das Titelbild einer Reihe. Bei Zeitschriften und Zeitungen ist das die neueste Ausgabe;
/// Kavita zeigt sonst immer die älteste.
struct ReihenCover<Inhalt: View>: View {
    @Environment(AppZustand.self) private var zustand
    let id: Int
    let format: MangaFormat?
    @ViewBuilder let inhalt: (URL?) -> Inhalt
    @State private var ausgabe: URL?

    var body: some View {
        inhalt(format == .pdf ? ausgabe : zustand.client?.coverURL(reihe: id))
            .task(id: id) {
                guard format == .pdf, let c = zustand.client else { return }
                ausgabe = await AusgabenCover.shared.url(reihe: id, client: c)
            }
    }
}

/// Merkt sich je Reihe für zehn Minuten die neueste Ausgabe, damit Scrollen keine neuen Anfragen auslöst.
@MainActor
final class AusgabenCover {
    static let shared = AusgabenCover()
    private var gemerkt: [String: (zeit: Date, url: URL)] = [:]

    func url(reihe: Int, client c: KavitaClient) async -> URL {
        let standard = c.coverURL(reihe: reihe)
        let schluessel = standard.absoluteString
        if let g = gemerkt[schluessel], g.zeit.timeIntervalSinceNow > -600 { return g.url }
        guard let d = try? await c.reihenDetail(reihe) else { return standard }
        let url = d.neuesteAusgabe.map { c.coverURL(kapitel: $0.id) } ?? standard
        gemerkt[schluessel] = (.now, url)
        return url
    }
}

/// Cover im Raster (Seitenverhältnis 2:3) mit Titel und Fortschrittsbalken.
struct CoverKachel: View {
    let url: URL?
    let titel: String
    var fortschritt: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NetzBild(url: url, breite: 220)
                .aspectRatio(2/3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .bottom) {
                    if fortschritt > 0 && fortschritt < 1 {
                        GeometryReader { g in
                            Capsule().fill(.tint).frame(width: g.size.width * fortschritt, height: 3)
                        }
                        .frame(height: 3)
                        .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if fortschritt >= 1 {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, .tint).padding(6)
                    }
                }
            Text(titel).font(.caption).lineLimit(2).foregroundStyle(.primary)
        }
    }
}
