import SwiftUI

struct BibliotheksAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    let bibliothek: Bibliothek

    @State private var reihen: [Reihe] = []
    @State private var suche = ""
    @AppStorage("sortierung") private var sortierung = Sortierfeld.name.rawValue
    @AppStorage("aufsteigend") private var aufsteigend = true
    @State private var lesefilter = Lesefilter.alle
    @State private var seite = 1
    @State private var ende = false
    @State private var laedt = false
    @State private var fehler: String?

    private let spalten = [GridItem(.adaptive(minimum: 105), spacing: 14)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: spalten, spacing: 18) {
                ForEach(reihen) { r in
                    NavigationLink(value: r) {
                        ReihenCover(id: r.id, format: r.format) {
                            CoverKachel(url: $0, titel: r.titel, fortschritt: r.fortschritt)
                        }
                    }
                    .buttonStyle(.plain)
                    .onAppear { if r.id == reihen.last?.id { Task { await nachladen() } } }
                }
            }
            .padding()
            if laedt { ProgressView().padding() }
            if let fehler { Text(fehler).foregroundStyle(.secondary).padding() }
            if !laedt && reihen.isEmpty && fehler == nil {
                ContentUnavailableView("Keine Reihen", systemImage: "books.vertical")
            }
        }
        .navigationTitle(bibliothek.name ?? "")
        .searchable(text: $suche, prompt: "In der Bibliothek suchen")
        .toolbar {
            Menu {
                Picker("Sortierung", selection: $sortierung) {
                    ForEach(Sortierfeld.allCases) { Text($0.titel).tag($0.rawValue) }
                }
                Toggle("Aufsteigend", isOn: $aufsteigend)
                Picker("Anzeigen", selection: $lesefilter) {
                    ForEach(Lesefilter.allCases) { Text($0.titel).tag($0) }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
        }
        .task(id: "\(suche)|\(sortierung)|\(aufsteigend)|\(lesefilter.rawValue)") {
            try? await Task.sleep(for: .milliseconds(suche.isEmpty ? 0 : 350))
            guard !Task.isCancelled else { return }
            reihen = []
            seite = 1
            ende = false
            await nachladen()
        }
        .refreshable {
            reihen = []; seite = 1; ende = false
            await nachladen()
        }
    }

    private func nachladen() async {
        guard let c = zustand.client, !laedt, !ende else { return }
        laedt = true
        defer { laedt = false }
        do {
            let neu = try await c.reihen(bibliothek: bibliothek.id, suche: suche,
                                         sortierung: Sortierfeld(rawValue: sortierung) ?? .name,
                                         aufsteigend: aufsteigend, lesefilter: lesefilter, seite: seite)
            reihen += neu.filter { n in !reihen.contains { $0.id == n.id } }
            ende = neu.count < 60
            seite += 1
            fehler = nil
        } catch {
            fehler = error.localizedDescription
        }
    }
}
