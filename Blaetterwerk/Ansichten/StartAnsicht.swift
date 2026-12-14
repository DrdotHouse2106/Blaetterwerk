import SwiftUI

struct StartAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State private var weiter: [Reihe] = []
    @State private var neu: [Reihe] = []
    @State private var fehler: String?
    @State private var geladen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let fehler {
                    ContentUnavailableView {
                        Label("Server nicht erreichbar", systemImage: "wifi.slash")
                    } description: {
                        Text(fehler)
                    } actions: {
                        Button("Erneut versuchen") { Task { await laden() } }
                    }
                }
                if !weiter.isEmpty { Leiste(titel: "Weiterlesen", reihen: weiter) }
                if !neu.isEmpty { Leiste(titel: "Zuletzt hinzugefügt", reihen: neu) }

                if !zustand.bibliotheken.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Bibliotheken").font(.title2.bold()).padding(.horizontal).padding(.bottom, 8)
                        ForEach(zustand.bibliotheken) { b in
                            NavigationLink(value: b) {
                                HStack {
                                    Image(systemName: symbol(b.type)).frame(width: 28).foregroundStyle(.tint)
                                    Text(b.name ?? "?").foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal).padding(.vertical, 12)
                            }
                            Divider().padding(.leading, 56)
                        }
                    }
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("Blätterwerk")
        .navigationDestination(for: Bibliothek.self) { BibliotheksAnsicht(bibliothek: $0) }
        .navigationDestination(for: Reihe.self) { ReihenAnsicht(reihe: $0) }
        .refreshable { await laden() }
        .task { if !geladen { await laden() } }
    }

    private func laden() async {
        guard let c = zustand.client else { return }
        do {
            async let b = c.bibliotheken()
            async let w = c.weiterlesen()
            async let n = c.neuHinzugefuegt()
            zustand.bibliotheken = try await b.sorted { ($0.name ?? "") < ($1.name ?? "") }
            weiter = (try? await w) ?? []
            neu = (try? await n) ?? []
            fehler = nil
            geladen = true
        } catch {
            fehler = error.localizedDescription
        }
    }

    private func symbol(_ t: BibliotheksTyp?) -> String {
        switch t {
        case .buch, .lightNovel: return "book.closed"
        case .comic, .comicVine: return "book.pages"
        case .bild: return "photo.on.rectangle"
        default: return "text.book.closed"
        }
    }
}

/// Waagerechte Cover-Leiste.
struct Leiste: View {
    @Environment(AppZustand.self) private var zustand
    let titel: LocalizedStringKey
    let reihen: [Reihe]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titel).font(.title2.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(reihen) { r in
                        NavigationLink(value: r) {
                            CoverKachel(url: zustand.client?.coverURL(reihe: r.id), titel: r.titel, fortschritt: r.fortschritt)
                                .frame(width: 120)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}
