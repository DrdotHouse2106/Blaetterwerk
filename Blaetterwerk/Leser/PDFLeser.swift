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

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let dokument {
                    PDFAnsicht(dokument: dokument, quer: g.size.width > g.size.height,
                               rtl: LeserVorgaben.reihe(z.info?.seriesId ?? -1) == .rechtsNachLinks,
                               start: z.startSeite, ziel: $ziel, notizen: notizen, schreibmodus: notizen?.aktiv ?? false) { seite in
                        z.seiteGezeigt(seite, amEnde: seite >= dokument.pageCount - 1)
                    } tippen: {
                        z.leistenSichtbar.toggle()
                    }
                    .ignoresSafeArea()
                } else if let fehler {
                    ContentUnavailableView("PDF lässt sich nicht laden", systemImage: "doc.questionmark", description: Text(fehler))
                        .foregroundStyle(.white)
                } else {
                    ProgressView("PDF wird geladen …").tint(.white).foregroundStyle(.white)
                }
            }
        }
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
            await laden()
        }
    }

    private func laden() async {
        if let lokal = Downloads.shared.lokalesPDF(z.kapitel) {
            dokument = PDFDocument(url: lokal)
            return
        }
        guard let c = z.client else { fehler = String(localized: "Kein Server verbunden."); return }
        do {
            let (tmp, antwort) = try await KavitaClient.sitzung.download(from: c.pdfURL(kapitel: z.kapitel))
            guard let h = antwort as? HTTPURLResponse, (200..<300).contains(h.statusCode) else {
                throw KavitaFehler.http((antwort as? HTTPURLResponse)?.statusCode ?? 0, "PDF")
            }
            let ziel = FileManager.default.temporaryDirectory.appending(path: "kapitel-\(z.kapitel).pdf")
            try? FileManager.default.removeItem(at: ziel)
            try FileManager.default.moveItem(at: tmp, to: ziel)
            dokument = PDFDocument(url: ziel)
            if dokument == nil { fehler = String(localized: "Die Datei ist kein lesbares PDF.") }
        } catch {
            fehler = error.localizedDescription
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

private struct PDFAnsicht: UIViewRepresentable {
    let dokument: PDFDocument
    let quer: Bool
    let rtl: Bool
    let start: Int
    @Binding var ziel: PDFPage?
    let notizen: NotizSteuerung?
    let schreibmodus: Bool
    let seiteGeaendert: (Int) -> Void
    let tippen: () -> Void

    func makeCoordinator() -> Koordinator { Koordinator() }

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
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

    func updateUIView(_ v: PDFView, context: Context) {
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

        func verbinde(_ v: PDFView, seiteGeaendert: @escaping (Int) -> Void) {
            beobachter = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: v, queue: .main) { [weak v] _ in
                guard let v, let p = v.currentPage, let d = v.document else { return }
                seiteGeaendert(d.index(for: p))
            }
        }

        @objc func getippt() { tippen() }

        deinit { if let beobachter { NotificationCenter.default.removeObserver(beobachter) } }
    }
}
