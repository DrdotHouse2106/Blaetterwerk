import SwiftUI
import WebKit

enum BuchThema: String, CaseIterable, Identifiable {
    case hell, sepia, dunkel
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .hell: return String(localized: "Hell")
        case .sepia: return String(localized: "Sepia")
        case .dunkel: return String(localized: "Dunkel")
        }
    }
    var hintergrund: String { ["hell": "#ffffff", "sepia": "#f4ecd8", "dunkel": "#121212"][rawValue]! }
    var text: String { ["hell": "#1c1c1e", "sepia": "#5b4636", "dunkel": "#d6d6d6"][rawValue]! }
    var farbe: Color { Color(hex: hintergrund) }
}

enum BuchSchrift: String, CaseIterable, Identifiable {
    case original, system, serif, rund
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .original: return String(localized: "Wie im Buch")
        case .system: return "San Francisco"
        case .serif: return "New York"
        case .rund: return "Avenir Next"
        }
    }
    var css: String? {
        switch self {
        case .original: return nil
        case .system: return "-apple-system, system-ui"
        case .serif: return "ui-serif, 'New York', Georgia, serif"
        case .rund: return "'Avenir Next', sans-serif"
        }
    }
}

/// EPUB über die Kavita-Buch-API: jede Buchseite als HTML, Schrift/Größe/Zeilenabstand/Thema einstellbar.
struct EPUBLeser: View {
    let z: LeserZustand
    @AppStorage("buch.thema") private var thema = BuchThema.hell
    @AppStorage("buch.schrift") private var schrift = BuchSchrift.original
    @AppStorage("buch.groesse") private var groesse = 100.0
    @AppStorage("buch.zeilen") private var zeilen = 1.5
    @State private var seite = 0
    @State private var html: String?
    @State private var fehler: String?
    @State private var inhalt: [BuchKapitel] = []
    @State private var inhaltZeigen = false
    @State private var stilZeigen = false

    var body: some View {
        ZStack {
            thema.farbe.ignoresSafeArea()
            if let html {
                BuchWebAnsicht(html: html, stil: stil, basis: basis, lokal: Downloads.shared.lokaleBuchSeite(z.kapitel, seite),
                               tippen: { z.leistenSichtbar.toggle() },
                               wischen: { blaettern($0) })
                    .ignoresSafeArea(edges: .bottom)
            } else if let fehler {
                ContentUnavailableView("Seite lässt sich nicht laden", systemImage: "book.closed", description: Text(fehler))
            } else {
                ProgressView()
            }
        }
        .onChange(of: html == nil, initial: true) { _, fehlt in z.inhaltFehlt = fehlt }
        .overlay(alignment: .bottom) {
            if z.leistenSichtbar {
                HStack(spacing: 24) {
                    Button { blaettern(-1) } label: { Image(systemName: "chevron.left") }.disabled(seite == 0)
                    if !inhalt.isEmpty {
                        Button { inhaltZeigen = true } label: { Image(systemName: "list.bullet") }
                    }
                    Button { stilZeigen = true } label: { Image(systemName: "textformat.size") }
                    Button { blaettern(1) } label: { Image(systemName: "chevron.right") }.disabled(seite >= z.seiten - 1)
                }
                .font(.title3)
                .padding(.horizontal, 24).padding(.vertical, 12)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 90)
            }
        }
        .sheet(isPresented: $inhaltZeigen) {
            NavigationStack {
                List(inhalt, children: \.kinder) { k in
                    Button(k.title ?? "–") { z.springe(zu: k.page); inhaltZeigen = false }
                }
                .navigationTitle("Inhalt")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $stilZeigen) {
            Form {
                Picker("Thema", selection: $thema) { ForEach(BuchThema.allCases) { Text($0.titel).tag($0) } }
                    .pickerStyle(.segmented)
                Picker("Schrift", selection: $schrift) { ForEach(BuchSchrift.allCases) { Text($0.titel).tag($0) } }
                LabeledContent("Größe \(Int(groesse)) %") { Slider(value: $groesse, in: 70...220, step: 10) }
                LabeledContent("Zeilenabstand \(zeilen, format: .number.precision(.fractionLength(1)))") { Slider(value: $zeilen, in: 1.0...2.4, step: 0.1) }
            }
            .presentationDetents([.height(320)])
        }
        .task {
            seite = z.startSeite
            if let lokal = Downloads.shared.lokalerInhalt(z.kapitel) {
                inhalt = lokal
            } else {
                inhalt = (try? await z.client?.buchInhalt(z.kapitel)) ?? []
            }
            await lade()
        }
        .onChange(of: z.sprung) { _, ziel in
            guard let ziel else { return }
            seite = ziel
            z.sprungErledigt()
            Task { await lade() }
        }
    }

    private var basis: URL? { z.client?.basis }

    private var stil: String {
        var css = """
        html,body{background:\(thema.hintergrund) !important;color:\(thema.text) !important;}
        body{margin:0;padding:max(env(safe-area-inset-top),16px) 22px 120px;font-size:\(Int(groesse))%;line-height:\(zeilen);-webkit-text-size-adjust:none;overflow-wrap:break-word;}
        body *{line-height:inherit !important;color:inherit !important;background-color:transparent !important;max-width:100%;}
        img,svg,video{max-width:100% !important;height:auto !important;}
        """
        if let f = schrift.css { css += "body,body *{font-family:\(f) !important;}" }
        return css
    }

    private func blaettern(_ richtung: Int) {
        let neu = seite + richtung
        guard neu >= 0, neu < z.seiten else { return }
        seite = neu
        Task { await lade() }
    }

    private func lade() async {
        z.seiteGezeigt(seite, amEnde: seite >= z.seiten - 1)
        if let lokal = Downloads.shared.lokaleBuchSeite(z.kapitel, seite) {
            html = (try? String(contentsOf: lokal, encoding: .utf8)) ?? ""
            return
        }
        guard let c = z.client else { fehler = String(localized: "Kein Server verbunden."); return }
        do {
            html = try await c.buchSeite(z.kapitel, seite: seite)
            fehler = nil
        } catch {
            fehler = error.localizedDescription
        }
    }
}

private struct BuchWebAnsicht: UIViewRepresentable {
    let html: String
    let stil: String
    let basis: URL?
    let lokal: URL?
    let tippen: () -> Void
    let wischen: (Int) -> Void

    func makeCoordinator() -> Koordinator { Koordinator() }

    func makeUIView(context: Context) -> WKWebView {
        // Kein JavaScript aus dem Buch: Die Seite läuft mit der Herkunft des Kavita-Servers und käme sonst an den Auth-Key.
        let konfiguration = WKWebViewConfiguration()
        konfiguration.defaultWebpagePreferences.allowsContentJavaScript = false
        let w = WKWebView(frame: .zero, configuration: konfiguration)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.scrollView.backgroundColor = .clear
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.navigationDelegate = context.coordinator
        let k = context.coordinator
        let t = UITapGestureRecognizer(target: k, action: #selector(Koordinator.getippt))
        t.delegate = k
        w.addGestureRecognizer(t)
        for (richtung, schritt) in [(UISwipeGestureRecognizer.Direction.left, 1), (.right, -1)] {
            let s = UISwipeGestureRecognizer(target: k, action: schritt > 0 ? #selector(Koordinator.vor) : #selector(Koordinator.zurueck))
            s.direction = richtung
            s.delegate = k
            w.addGestureRecognizer(s)
        }
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {
        let k = context.coordinator
        k.tippen = tippen
        k.wischen = wischen
        k.basis = basis
        let dokument = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>\(stil)</style></head><body>\(html)</body></html>
        """
        guard dokument != k.geladen else { return }
        let gleicheSeite = k.geladenesHTML == html
        k.geladen = dokument
        k.geladenesHTML = html
        k.scrollMerken = gleicheSeite ? w.scrollView.contentOffset.y / max(w.scrollView.contentSize.height, 1) : 0
        let server = basis, datei = lokal
        k.mitSperre(w, basis: server) {
            if let datei {
                let anzeige = datei.deletingLastPathComponent().appending(path: "anzeige.html")
                try? Data(dokument.utf8).write(to: anzeige)
                w.loadFileURL(anzeige, allowingReadAccessTo: datei.deletingLastPathComponent())
            } else {
                w.loadHTMLString(dokument, baseURL: server)
            }
        }
    }

    final class Koordinator: NSObject, WKNavigationDelegate, UIGestureRecognizerDelegate {
        var tippen: () -> Void = {}
        var wischen: (Int) -> Void = { _ in }
        var geladen = ""
        var geladenesHTML = ""
        var scrollMerken: CGFloat = 0
        var basis: URL?
        private var sperre: String?
        private var auftrag = 0

        /// Lädt erst, wenn die Sperre für fremde Adressen steht. Ohne sie könnte CSS aus dem Buch
        /// Adressen der Seite (mit Auth-Key) Zeichen für Zeichen an einen fremden Server melden.
        @MainActor func mitSperre(_ w: WKWebView, basis: URL?, _ laden: @escaping @MainActor () -> Void) {
            auftrag += 1
            let nummer = auftrag, kennung = basis?.absoluteString ?? ""
            if sperre == kennung { laden(); return }
            Task { @MainActor in
                guard let regeln = await BuchSperre.regeln(basis: basis), nummer == auftrag else { return }
                w.configuration.userContentController.removeAllContentRuleLists()
                w.configuration.userContentController.add(regeln)
                sperre = kennung
                laden()
            }
        }

        @objc func getippt() { tippen() }
        @objc func vor() { wischen(1) }
        @objc func zurueck() { wischen(-1) }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }

        func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) {
            // Nach Stiländerung an derselben Stelle bleiben
            let y = scrollMerken * w.scrollView.contentSize.height
            w.scrollView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        }

        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Nur das eigene Laden der Seite zulassen: keine Links, keine Weiterleitung (meta refresh), keine Rahmen
            guard a.navigationType == .other, a.targetFrame?.isMainFrame == true, let url = a.request.url else { return .cancel }
            return url.isFileURL || url.absoluteString == "about:blank" || BuchSperre.eigen(url, basis: basis) ? .allow : .cancel
        }
    }
}

/// Inhaltssperre für Buchseiten: Nur der eigene Server, lokale Dateien und eingebettete Daten.
enum BuchSperre {
    static func eigen(_ url: URL, basis: URL?) -> Bool {
        guard let b = basis?.absoluteString else { return false }
        let u = url.absoluteString
        return u == b || u.hasPrefix(b + "/")
    }

    static func json(basis: URL?) -> String {
        var erlaubt = ["^file:", "^about:", "^data:"]
        if let b = basis?.absoluteString {
            let e = NSRegularExpression.escapedPattern(for: b)
            erlaubt += ["^" + e + "/", "^" + e + "$"]
        }
        let regeln: [[String: Any]] = [["trigger": ["url-filter": ".*"], "action": ["type": "block"]]]
            + erlaubt.map { ["trigger": ["url-filter": $0], "action": ["type": "ignore-previous-rules"]] }
        return String(decoding: (try? JSONSerialization.data(withJSONObject: regeln)) ?? Data(), as: UTF8.self)
    }

    @MainActor static func regeln(basis: URL?) async -> WKContentRuleList? {
        try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "buch-sperre", encodedContentRuleList: json(basis: basis))
    }
}

extension Color {
    init(hex: String) {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}
