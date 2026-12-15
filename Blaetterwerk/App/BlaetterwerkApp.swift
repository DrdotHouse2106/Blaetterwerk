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
                    if neu == .active { Task { await Lesestandspeicher.shared.nachtragen() } }
                }
        }
    }
}

struct Hauptansicht: View {
    @Environment(AppZustand.self) private var zustand

    var body: some View {
        @Bindable var z = zustand
        Group {
            if zustand.client == nil {
                NavigationStack { AnmeldeAnsicht() }
            } else {
                TabView {
                    NavigationStack { StartAnsicht() }
                        .tabItem { Label("Start", systemImage: "books.vertical") }
                    NavigationStack { SuchAnsicht() }
                        .tabItem { Label("Suche", systemImage: "magnifyingglass") }
                    NavigationStack { DownloadAnsicht() }
                        .tabItem { Label("Offline", systemImage: "arrow.down.circle") }
                    NavigationStack { EinstellungsAnsicht() }
                        .tabItem { Label("Einstellungen", systemImage: "gearshape") }
                }
                .id(zustand.aktiv?.id)
            }
        }
        .onChange(of: Mitteilungen.shared.offenesKapitel) { _, kapitel in
            // Angetippte Mitteilung: Ausgabe direkt öffnen
            guard let kapitel, zustand.client != nil else { return }
            Mitteilungen.shared.offenesKapitel = nil
            zustand.leseAuftrag = LeseAuftrag(kapitel: kapitel, reihe: nil)
        }
        .onChange(of: zustand.aktiv?.id) { _, _ in Task { await Mitteilungen.shared.anmelden() } }
        .fullScreenCover(item: $z.leseAuftrag) { auftrag in
            LeserAnsicht(auftrag: auftrag, client: zustand.client)
                .environment(zustand)
                .environment(Downloads.shared)
        }
    }
}
