import SwiftUI

@main
struct BlaetterwerkApp: App {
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
        .fullScreenCover(item: $z.leseAuftrag) { auftrag in
            LeserAnsicht(auftrag: auftrag, client: zustand.client)
                .environment(zustand)
                .environment(Downloads.shared)
        }
    }
}
