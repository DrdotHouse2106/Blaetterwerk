import SwiftUI

@main
struct BlaetterwerkApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var zustand = AppZustand()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Hauptansicht()
                .environment(zustand)
                .environment(Downloads.shared)
                .onChange(of: phase) { _, neu in
                    // Privates nicht offen liegen lassen, auch keinen geöffneten Leser
                    if neu == .background && zustand.privatOffen { zustand.privatSperren() }
                    if neu == .background { Task { await Protokoll.senden() } }
                    if neu == .active { Task { await Lesestandspeicher.shared.nachtragen() } }
                }
        }
    }
}

struct Hauptansicht: View {
    @Environment(AppZustand.self) private var zustand
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0

    var body: some View {
        @Bindable var z = zustand
        Group {
            if zustand.client == nil {
                NavigationStack { AnmeldeAnsicht() }
            } else {
                TabView(selection: $tab) {
                    NavigationStack { StartAnsicht() }
                        .tabItem { Label("Start", systemImage: "books.vertical") }.tag(0)
                    NavigationStack { SuchAnsicht() }
                        .tabItem { Label("Suche", systemImage: "magnifyingglass") }.tag(1)
                    NavigationStack { DownloadAnsicht() }
                        .tabItem { Label("Offline", systemImage: "arrow.down.circle") }.tag(2)
                    NavigationStack { EinstellungsAnsicht() }
                        .tabItem { Label("Einstellungen", systemImage: "gearshape") }.tag(3)
                    if zustand.privatOffen {
                        NavigationStack { PrivatAnsicht() }
                            .tabItem { Label("Privat", systemImage: "lock.open") }.tag(4)
                    }
                }
                // Im App-Umschalter nichts Privates zeigen
                .overlay { if zustand.privatOffen && phase != .active { Rectangle().fill(.background).ignoresSafeArea() } }
                .onChange(of: zustand.privatOffen) { _, offen in tab = offen ? 4 : (tab == 4 ? 0 : tab) }
                .id(zustand.aktiv?.id)
            }
        }
        .onChange(of: Mitteilungen.shared.offenesKapitel) { _, kapitel in
            // Angetippte Mitteilung: Ausgabe direkt öffnen
            guard let kapitel, zustand.client != nil else { return }
            Mitteilungen.shared.offenesKapitel = nil
            // Privat entscheidet die eigene Liste, nicht nur die Mitteilung (die Liste im Dienst kann veraltet sein)
            let bibliothek = Mitteilungen.shared.offenBibliothek
            let privatLaut = Mitteilungen.shared.offenPrivat
            Task {
                var privat = privatLaut || zustand.istPrivat(bibliothek)
                if bibliothek == nil, !privat, let info = try? await zustand.client?.kapitelInfo(kapitel) {
                    privat = zustand.istPrivat(info.libraryId)
                }
                if privat && !zustand.privatOffen {
                    guard (try? await zustand.privatEntsperren()) != nil, zustand.privatOffen else { return }
                }
                zustand.leseAuftrag = LeseAuftrag(kapitel: kapitel, reihe: nil)
            }
        }
        .onChange(of: zustand.aktiv?.id) { _, _ in Task { await Mitteilungen.shared.anmelden(schluesselErlaubt: true) } }
        .fullScreenCover(item: $z.leseAuftrag) { auftrag in
            LeserAnsicht(auftrag: auftrag, client: zustand.client)
                .environment(zustand)
                .environment(Downloads.shared)
        }
    }
}
