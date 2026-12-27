import SwiftUI

/// Vollbild-Leser. Wählt je nach Inhalt den passenden Leser; Leisten erscheinen per Tippen.
struct LeserAnsicht: View {
    @Environment(AppZustand.self) private var app
    @Environment(\.dismiss) private var schliessen
    @Environment(\.scenePhase) private var phase
    @State private var z: LeserZustand
    /// Laden dauert spürbar: obere Leiste mit „Schließen“ von selbst zeigen (kurzes Laden soll nicht flackern)
    @State private var wartetLange = false

    private var wartet: Bool { z.fehler == nil && (!z.bereit || z.inhaltFehlt) }
    private var obenSichtbar: Bool { z.leistenSichtbar || (wartet && wartetLange) }

    init(auftrag: LeseAuftrag, client: KavitaClient?) {
        _z = State(initialValue: LeserZustand(client: client, auftrag: auftrag))
    }

    var body: some View {
        ZStack {
            Color(uiColor: z.modus == .epub ? .systemBackground : .black).ignoresSafeArea()
            if let f = z.fehler {
                ContentUnavailableView {
                    Label("Kapitel lässt sich nicht öffnen", systemImage: "exclamationmark.triangle")
                } description: { Text(f) } actions: {
                    Button("Schließen") { schliessen() }
                }
            } else if !z.bereit {
                ProgressView().tint(.white)
            } else {
                inhalt.id("\(z.kapitel)-\(z.modus.rawValue)")
            }
        }
        .overlay(alignment: .top) { if obenSichtbar { obereLeiste } }
        .overlay(alignment: .bottom) { if z.leistenSichtbar && z.bereit && z.modus != .pdf { untereLeiste } }
        // Der Leser liegt über der Hauptansicht: auch hier im App-Umschalter nichts Privates zeigen
        .overlay { if app.privatOffen && phase != .active { Rectangle().fill(.background).ignoresSafeArea() } }
        .animation(.easeInOut(duration: 0.2), value: obenSichtbar)
        .statusBarHidden(!obenSichtbar)
        .persistentSystemOverlays(obenSichtbar ? .automatic : .hidden)
        .task(id: wartet) {
            wartetLange = false
            guard wartet, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            wartetLange = true
        }
        .task { await z.laden(bibliotheken: app.bibliotheken) }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; z.abschliessen(); Protokoll.notiere("Leser zu"); Task { await Protokoll.senden() } }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }

    @ViewBuilder private var inhalt: some View {
        switch z.modus {
        case .webtoon: WebtoonLeser(z: z)
        case .rechtsNachLinks, .linksNachRechts: SeitenLeser(z: z)
        case .pdf: PDFLeser(z: z)
        case .epub: EPUBLeser(z: z)
        }
    }

    private var obereLeiste: some View {
        HStack(spacing: 12) {
            Button { schliessen() } label: {
                Image(systemName: "xmark").font(.headline).frame(width: 36, height: 36)
            }
            .accessibilityLabel("Schließen")
            VStack(alignment: .leading, spacing: 0) {
                Text(z.titel).font(.headline).lineLimit(1)
                if let i = z.info, let t = i.title, !t.isEmpty, t != z.titel {
                    Text(t).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if z.offline { Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green) }
            if app.privatOffen {
                // Schnell sperren: Leser zu, privater Bereich zu
                Button { app.privatSperren() } label: {
                    Image(systemName: "lock.fill").font(.headline).frame(width: 36, height: 36)
                }
            }
            if LeserModus.bildModi.contains(z.modus) {
                Menu {
                    Picker("Leser", selection: Binding(get: { z.modus }, set: { z.wechsleModus($0) })) {
                        ForEach(LeserModus.bildModi) { Text($0.titel).tag($0) }
                    }
                } label: {
                    Image(systemName: "book.pages").font(.headline).frame(width: 36, height: 36)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var untereLeiste: some View {
        VStack(spacing: 8) {
            if z.seiten > 1 {
                Slider(value: Binding(get: { Double(z.seite) }, set: { z.springe(zu: Int($0.rounded())) }),
                       in: 0...Double(max(z.seiten - 1, 1)), step: 1)
                    .environment(\.layoutDirection, z.modus == .rechtsNachLinks ? .rightToLeft : .leftToRight)
            }
            HStack {
                Text("Seite \(z.seite + 1) von \(z.seiten)").font(.caption.monospacedDigit())
                Spacer()
                if z.naechstes != nil {
                    Button("Nächstes Kapitel") { Task { await z.oeffneNaechstes(bibliotheken: app.bibliotheken) } }
                        .font(.caption.bold())
                }
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Ende eines Kapitels: Weiter zum nächsten oder schließen.
struct KapitelEnde: View {
    @Environment(AppZustand.self) private var app
    @Environment(\.dismiss) private var schliessen
    let z: LeserZustand
    var hell = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Ende des Kapitels").font(.headline)
            if z.naechstes != nil {
                Button("Nächstes Kapitel lesen") { Task { await z.oeffneNaechstes(bibliotheken: app.bibliotheken) } }
                    .buttonStyle(.borderedProminent)
            }
            Button("Schließen") { schliessen() }
        }
        .foregroundStyle(hell ? Color.primary : Color.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
        .task { await z.sucheNaechstes() }
    }
}
