import CryptoKit
import SwiftUI
import PDFKit

/// PDF mit PDFKit: Zoom, Blättern, Doppelseite im Querformat, Inhaltsverzeichnis (falls vorhanden).
struct PDFLeser: View {
    let z: LeserZustand
    @State private var dokument: PDFDocument?
    @State private var fehler: String?
    @State private var inhaltZeigen = false
    @State private var ziel: PDFPage?
    @State private var notizen: NotizSteuerung?
    @State private var datei: URL?

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let dokument {
                    PDFAnsicht(dokument: dokument, quer: g.size.width > g.size.height,
                               rtl: LeserVorgaben.reihe(z.info?.seriesId ?? -1) == .rechtsNachLinks,
                               start: z.startSeite, ziel: $ziel, notizen: notizen, schreibmodus: notizen?.aktiv ?? false) { seite, doppelt in
                        // Bei Doppelseiten meldet PDFKit die linke Seite; die rechte zählt mit.
                        z.seiteGezeigt(seite, amEnde: seite + (doppelt ? 1 : 0) >= dokument.pageCount - 1)
                    } tippen: {
                        z.leistenSichtbar.toggle()
                    }
                    .ignoresSafeArea()
                } else if let fehler {
                    ContentUnavailableView("PDF lässt sich nicht laden", systemImage: "doc.questionmark", description: Text(fehler))
                        .foregroundStyle(.white)
                } else {
                    ladeAnzeige
                }
            }
        }
        .onChange(of: dokument == nil, initial: true) { _, fehlt in z.inhaltFehlt = fehlt }
        .overlay(alignment: .bottom) {
            if let n = notizen, n.aktiv {
                NotizLeiste(n: n).padding(.bottom, 24)
            } else if z.leistenSichtbar, dokument != nil {
                HStack(spacing: 12) {
                    if let n = notizen {
                        Button { n.werkzeug = .stift; z.leistenSichtbar = false } label: {
                            Label("Ausfüllen", systemImage: "pencil.tip").padding(12).background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                    if dokument?.outlineRoot != nil {
                        Button { inhaltZeigen = true } label: {
                            Label("Inhalt", systemImage: "list.bullet").padding(12).background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .alert("Eintragen", isPresented: Binding(get: { notizen?.textZiel != nil }, set: { if !$0 { notizen?.textZiel = nil } })) {
            if let n = notizen {
                TextField("Buchstabe oder Zahl", text: Binding(get: { n.textEingabe }, set: { n.textEingabe = $0 }))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Übernehmen") { n.textUebernehmen() }
                Button("Abbrechen", role: .cancel) { n.textZiel = nil }
            }
        } message: {
            Text("Leer lassen und übernehmen löscht den Eintrag.")
        }
        .sheet(isPresented: $inhaltZeigen) {
            if let root = dokument?.outlineRoot {
                NavigationStack {
                    List(PDFGliederung.eintraege(root), children: \.kinder) { e in
                        Button(e.titel) { ziel = e.seite; inhaltZeigen = false }
                    }
                    .navigationTitle("Inhalt")
                    .navigationBarTitleDisplayMode(.inline)
                }
                .presentationDetents([.medium, .large])
            }
        }
        .task {
            notizen = NotizSteuerung(server: z.client?.basis.absoluteString ?? "-", kapitel: z.kapitel)
            let beginn = Date()
            await laden()
            Protokoll.notiere("PDF \(z.kapitel): \(dokument.map { "\($0.pageCount) Seiten, offen" } ?? "nicht offen") nach \(Protokoll.ms(seit: beginn))")
        }
    }

    private var ladeAnzeige: some View {
        VStack(spacing: 12) {
            if let a = datei.flatMap({ PDFLader.shared.anteil[$0] }), a > 0 {
                ProgressView(value: min(a, 1)) { Text("PDF wird geladen …") } currentValueLabel: {
                    Text(min(a, 1), format: .percent.precision(.fractionLength(0))).foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: 240)
            } else {
                ProgressView("PDF wird geladen …")
            }
            if datei != nil {
                Text("Du kannst zurückgehen, das PDF lädt weiter.").font(.caption).opacity(0.7)
            }
        }
        .tint(.white).foregroundStyle(.white)
    }

    private func laden() async {
        if let lokal = Downloads.shared.lokalesPDF(z.kapitel) {
            dokument = PDFDocument(url: lokal)
            if dokument == nil { fehler = String(localized: "Die Datei ist kein lesbares PDF.") }
            return
        }
        guard let c = z.client else { fehler = String(localized: "Kein Server verbunden."); return }
        let ziel = PDFZwischenspeicher.datei(server: c.basis.absoluteString, kapitel: z.kapitel)
        // Andere Seitenzahl als auf dem Server: Die Datei wurde dort ausgetauscht, neu laden
        let gemerkt = PDFDocument(url: ziel)
        if let d = gemerkt, PDFZwischenspeicher.aktuell(seiten: d.pageCount, server: z.info?.pages) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: ziel.path)
            dokument = d
            return
        }
        do {
            datei = ziel
            try await PDFLader.shared.lade(von: c.pdfURL(kapitel: z.kapitel), nach: ziel)
            guard !Task.isCancelled else { return }   // Leser inzwischen geschlossen
            dokument = PDFDocument(url: ziel)
            if dokument == nil { fehler = String(localized: "Die Datei ist kein lesbares PDF.") }
        } catch {
            if let gemerkt { dokument = gemerkt } else { fehler = error.localizedDescription }
        }
    }
}

/// Lädt PDFs unabhängig vom Leser: Schließt man ihn, lädt die Datei weiter und ist beim nächsten Öffnen da.
@MainActor @Observable
final class PDFLader {
    static let shared = PDFLader()

    /// Fortschritt 0…1 je Zieldatei; fehlt, solange die Größe nicht bekannt ist.
    private(set) var anteil: [URL: Double] = [:]
    private var laufend: [URL: Task<Void, Error>] = [:]

    func lade(von quelle: URL, nach ziel: URL) async throws {
        if let t = laufend[ziel] { return try await t.value }
        let t = Task {
            defer { laufend[ziel] = nil; anteil[ziel] = nil }
            let melder = Fortschritt { wert in Task { @MainActor in PDFLader.shared.melde(ziel, wert) } }
            let beginn = Date()
            let tmp: URL, antwort: URLResponse
            do { (tmp, antwort) = try await KavitaClient.sitzung.download(from: quelle, delegate: melder) } catch {
                Protokoll.notiere("PDF nicht geladen nach \(Protokoll.ms(seit: beginn)), \(Protokoll.kurz(error))")
                throw error
            }
            let groesse = (try? tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            Protokoll.notiere("PDF geladen: HTTP \((antwort as? HTTPURLResponse)?.statusCode ?? 0), \(groesse / 1024) KB in \(Protokoll.ms(seit: beginn))")
            guard let h = antwort as? HTTPURLResponse, (200..<300).contains(h.statusCode) else {
                throw KavitaFehler.http((antwort as? HTTPURLResponse)?.statusCode ?? 0, "PDF")
            }
            try? FileManager.default.removeItem(at: ziel)
            try FileManager.default.moveItem(at: tmp, to: ziel)
            PDFZwischenspeicher.aufraeumen()
        }
        laufend[ziel] = t
        try await t.value
    }

    private func melde(_ ziel: URL, _ wert: Double) {
        guard laufend[ziel] != nil, wert - (anteil[ziel] ?? 0) >= 0.01 else { return }
        anteil[ziel] = wert
    }

    private final class Fortschritt: NSObject, URLSessionTaskDelegate {
        private let melden: @Sendable (Double) -> Void
        private var beobachter: NSKeyValueObservation?

        init(melden: @escaping @Sendable (Double) -> Void) { self.melden = melden }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            let melden = melden
            beobachter = task.progress.observe(\.fractionCompleted) { p, _ in melden(p.fractionCompleted) }
        }
    }
}

/// Geöffnete PDFs bleiben im Cache-Ordner liegen (älteste fliegen ab 2 GB raus); iOS darf ihn bei Platzmangel leeren.
enum PDFZwischenspeicher {
    static let wurzel = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "PDF")
    static let grenze: Int64 = 2 << 30

    static func datei(server: String, kapitel: Int) -> URL {
        let kurz = SHA256.hash(data: Data(server.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        let ordner = wurzel.appending(path: kurz)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        return ordner.appending(path: "\(kapitel).pdf")
    }

    static func aktuell(seiten: Int, server: Int?) -> Bool {
        guard let server, server > 0 else { return true }
        return seiten == server
    }

    static func aufraeumen() {
        let schluessel: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let e = FileManager.default.enumerator(at: wurzel, includingPropertiesForKeys: schluessel) else { return }
        var dateien = e.compactMap { $0 as? URL }.compactMap { u -> (URL, Int64, Date)? in
            guard let w = try? u.resourceValues(forKeys: Set(schluessel)), let g = w.fileSize else { return nil }
            return (u, Int64(g), w.contentModificationDate ?? .distantPast)
        }.sorted { $0.2 < $1.2 }
        var summe = dateien.reduce(0) { $0 + $1.1 }
        while summe > grenze, dateien.count > 1 {
            let (u, g, _) = dateien.removeFirst()
            try? FileManager.default.removeItem(at: u)
            summe -= g
        }
    }
}

struct PDFGliederung: Identifiable {
    let id = UUID()
    let titel: String
    let seite: PDFPage?
    let kinder: [PDFGliederung]?

    static func eintraege(_ knoten: PDFOutline) -> [PDFGliederung] {
        (0..<knoten.numberOfChildren).compactMap { i in
            guard let k = knoten.child(at: i) else { return nil }
            let unter = eintraege(k)
            return PDFGliederung(titel: k.label ?? "–", seite: k.destination?.page, kinder: unter.isEmpty ? nil : unter)
        }
    }
}

/// PDFView, die sich nicht kleiner als Seitengröße zoomen lässt.
final class BlattPDFView: PDFView {
    private var gemessen = CGSize.zero
    private var spaeter: Task<Void, Never>?
    /// Beobachtete Rollbereiche: PDFKit meldet nicht jeden Zoom, ihre Inhaltsgröße ändert sich aber immer.
    private var groessen: [ObjectIdentifier: NSKeyValueObservation] = [:]

    override var scaleFactor: CGFloat {
        didSet { if scaleFactor != oldValue { raenderNachZoom() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        raender()
        guard bounds.size != gemessen, bounds.width > 0, bounds.height > 0 else { return }
        gemessen = bounds.size
        zoomGrenzen()
    }

    /// Kleinster Zoom = ganze Seite (bzw. Doppelseite). Nach Drehen und Moduswechsel neu bestimmen.
    func zoomGrenzen() {
        let passend = scaleFactorForSizeToFit
        guard passend > 0, passend.isFinite else { return }
        let warAngepasst = autoScales || scaleFactor <= minScaleFactor * 1.01
        minScaleFactor = min(minScaleFactor, passend)     // nie über dem Höchstwert, während dieser sich ändert
        maxScaleFactor = passend * 6
        minScaleFactor = passend
        if warAngepasst || scaleFactor < passend { autoScales = true }
        raender()
    }

    /// Gezoomt endet PDFKit genau am Seitenrand oder davor. Ecken lägen unter Displayrundung und Home-Strich und
    /// sprängen beim Loslassen zurück. Deshalb lässt sich die Seite etwas über den Rand hinaus schieben.
    func raender() {
        guard let seite = currentPage else { return }
        let bereiche = Self.rollbereiche(self).filter { $0.maximumZoomScale > $0.minimumZoomScale }
        let da = Set(bereiche.map { ObjectIdentifier($0) })
        groessen = groessen.filter { da.contains($0.key) }
        for s in bereiche where groessen[ObjectIdentifier(s)] == nil {
            groessen[ObjectIdentifier(s)] = s.observe(\.contentSize, options: [.old, .new]) { [weak self] _, wert in
                guard wert.oldValue != wert.newValue else { return }
                DispatchQueue.main.async { self?.raenderNachZoom() }
            }
        }
        for s in bereiche {
            var rand = UIEdgeInsets.zero
            if scaleFactor > minScaleFactor * 1.02 {
                let inhalt = CGRect(origin: .zero, size: s.contentSize)
                // Nur im gerade sichtbaren Bereich liegt die aktuelle Seite; ragt sie über den Inhalt hinaus, kommt das dazu
                let sichtbar = s.convert(s.bounds, to: self).intersection(bounds).width > bounds.width / 2
                let blatt = sichtbar && displayMode == .singlePage
                    ? s.convert(convert(seite.bounds(for: displayBox), from: seite), from: self) : inhalt
                if inhalt.height > s.bounds.height {
                    rand.top = max(0, -blatt.minY) + safeAreaInsets.top + 16
                    rand.bottom = max(0, blatt.maxY - inhalt.maxY) + safeAreaInsets.bottom + 16
                }
                if inhalt.width > s.bounds.width {
                    rand.left = max(0, -blatt.minX) + safeAreaInsets.left + 16
                    rand.right = max(0, blatt.maxX - inhalt.maxX) + safeAreaInsets.right + 16
                }
                if s.contentInsetAdjustmentBehavior != .never { s.contentInsetAdjustmentBehavior = .never }
            }
            let alt = s.contentInset
            if abs(alt.top - rand.top) + abs(alt.bottom - rand.bottom) + abs(alt.left - rand.left) + abs(alt.right - rand.right) > 1 {
                s.contentInset = rand
            }
        }
    }

    /// PDFKit meldet den neuen Zoom, bevor der Inhalt seine neue Größe hat, und setzt die Ränder teils zurück:
    /// sofort und noch einmal danach anpassen.
    func raenderNachZoom() {
        raender()
        spaeter?.cancel()
        spaeter = Task { @MainActor [weak self] in
            for pause in [50, 350] {
                guard (try? await Task.sleep(for: .milliseconds(pause))) != nil else { return }
                self?.raender()
            }
        }
    }

    static func rollbereiche(_ v: UIView) -> [UIScrollView] {
        v.subviews.flatMap { u in ((u as? UIScrollView).map { [$0] } ?? []) + rollbereiche(u) }
    }
}

struct PDFAnsicht: UIViewRepresentable {
    let dokument: PDFDocument
    let quer: Bool
    let rtl: Bool
    let start: Int
    @Binding var ziel: PDFPage?
    let notizen: NotizSteuerung?
    let schreibmodus: Bool
    let seiteGeaendert: (Int, Bool) -> Void
    let tippen: () -> Void

    func makeCoordinator() -> Koordinator { Koordinator() }

    func makeUIView(context: Context) -> BlattPDFView {
        let v = BlattPDFView()
        v.backgroundColor = .black
        v.displayDirection = .horizontal
        v.displaysPageBreaks = false
        v.displaysAsBook = true
        v.displaysRTL = rtl
        v.document = dokument
        v.usePageViewController(true, withViewOptions: [UIPageViewController.OptionsKey.interPageSpacing: 0])
        v.autoScales = true
        if let p = dokument.page(at: min(start, dokument.pageCount - 1)) { v.go(to: p) }
        context.coordinator.verbinde(v, seiteGeaendert: seiteGeaendert)
        let t = UITapGestureRecognizer(target: context.coordinator, action: #selector(Koordinator.getippt))
        t.cancelsTouchesInView = false
        v.addGestureRecognizer(t)
        let flaeche = ZeichenFlaeche(frame: v.bounds)
        flaeche.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        flaeche.isHidden = true
        v.addSubview(flaeche)
        context.coordinator.flaeche = flaeche
        return v
    }

    func updateUIView(_ v: BlattPDFView, context: Context) {
        context.coordinator.tippen = tippen
        if let n = notizen {
            n.verbinde(v)
            let f = context.coordinator.flaeche
            f?.steuerung = n
            f?.isHidden = !schreibmodus
            if let f { v.bringSubviewToFront(f) }
            // Im Schreibmodus keine Gesten des PDF (Tippen, Markieren) auslösen
            v.gestureRecognizers?.forEach { $0.isEnabled = !schreibmodus }
        }
        let modus: PDFDisplayMode = quer ? .twoUp : .singlePage
        if v.displayMode != modus {
            let aktuell = v.currentPage
            v.usePageViewController(!quer)
            v.displayMode = modus
            v.autoScales = true
            v.zoomGrenzen()
            if let aktuell { v.go(to: aktuell) }
        }
        if let ziel {
            v.go(to: ziel)
            DispatchQueue.main.async { self.ziel = nil }
        }
    }

    final class Koordinator: NSObject {
        var tippen: () -> Void = {}
        weak var flaeche: ZeichenFlaeche?
        private var beobachter: NSObjectProtocol?
        private var skalierung: NSObjectProtocol?
        private let wache = SchaerfeWache()

        func verbinde(_ v: PDFView, seiteGeaendert: @escaping (Int, Bool) -> Void) {
            beobachter = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: v, queue: .main) { [weak v, weak self] _ in
                guard let v, let p = v.currentPage, let d = v.document else { return }
                Protokoll.notiere("PDF Seite \(d.index(for: p) + 1)")
                seiteGeaendert(d.index(for: p), v.displayMode == .twoUp)
                (v as? BlattPDFView)?.raenderNachZoom()
                self?.wache.beobachte(v, "Seite \(d.index(for: p) + 1)")
            }
            skalierung = NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: v, queue: .main) { [weak v, weak self] _ in
                guard let v else { return }
                (v as? BlattPDFView)?.raenderNachZoom()
                self?.wache.beobachte(v, "Zoom")
            }
        }

        @objc func getippt() { tippen() }

        deinit { [beobachter, skalierung].compactMap { $0 }.forEach { NotificationCenter.default.removeObserver($0) } }
    }
}

/// Misst fürs Protokoll, wann PDFKit nach Zoom oder Blättern fertig gezeichnet hat: Es zeigt zuerst ein grobes Bild
/// und tauscht es später gegen das scharfe. Verglichen wird ein kleines Bild der Ansicht, bis es sich nicht mehr ändert.
final class SchaerfeWache {
    private var aufgabe: Task<Void, Never>?

    func beobachte(_ v: PDFView, _ anlass: String) {
        aufgabe?.cancel()
        aufgabe = Task { @MainActor [weak v] in
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            let beginn = Date()
            var letztes: Data?, stand = "", geaendert = 0
            for pause in [0, 500, 500, 1000, 2000, 4000, 8000, 14000] {
                guard (try? await Task.sleep(for: .milliseconds(pause))) != nil, let v, v.window != nil, !v.isHidden else { return }
                let lage = Self.lage(v)
                // Verschoben: Der Vergleich gilt nicht mehr
                if !stand.isEmpty, lage != stand { return }
                stand = lage
                let bild = Self.bild(v)
                if let letztes, bild != letztes { geaendert = Int(Date().timeIntervalSince(beginn) * 1000) + 300 }
                letztes = bild
            }
            Protokoll.notiere("PDF \(anlass): \(stand), Bild zuletzt geändert nach \(geaendert) ms, Wärme \(ProcessInfo.processInfo.thermalState.rawValue), Stromsparen \(ProcessInfo.processInfo.isLowPowerModeEnabled)")
        }
    }

    @MainActor private static func lage(_ v: PDFView) -> String {
        guard let p = v.currentPage else { return "–" }
        let r = v.convert(p.bounds(for: v.displayBox), from: p).integral, b = v.bounds
        return String(format: "Zoom %.2f, Seite %.0f,%.0f %.0fx%.0f in %.0fx%.0f", v.scaleFactor / max(v.minScaleFactor, 0.001),
                      r.minX, r.minY, r.width, r.height, b.width, b.height)
    }

    @MainActor private static func bild(_ v: UIView) -> Data? {
        let mitte = CGRect(x: v.bounds.midX - 100, y: v.bounds.midY - 100, width: 200, height: 200)
        return UIGraphicsImageRenderer(bounds: mitte).image { _ in v.drawHierarchy(in: v.bounds, afterScreenUpdates: false) }.pngData()
    }
}
