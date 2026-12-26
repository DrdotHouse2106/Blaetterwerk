import SwiftUI

struct SuchAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State private var text = ""
    @State private var treffer: [SuchReihe] = []

    var body: some View {
        List(treffer) { t in
            NavigationLink(value: t.alsReihe) {
                HStack(spacing: 12) {
                    ReihenCover(id: t.seriesId, format: t.format) { NetzBild(url: $0, breite: 60) }
                        .frame(width: 40, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    VStack(alignment: .leading) {
                        Text(t.alsReihe.titel)
                        if let l = t.libraryName { Text(l).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .overlay {
            if text.isEmpty {
                ContentUnavailableView {
                    Label("Reihen suchen", systemImage: "magnifyingglass")
                } description: {
                    Text("Oder entdecke neue Bücher für deine Wunschliste.")
                } actions: {
                    NavigationLink(value: BuchZiel.katalog("")) { Label("Bücher stöbern", systemImage: "books.vertical") }
                        .buttonStyle(.borderedProminent)
                }
            }
            else if treffer.isEmpty { ContentUnavailableView.search(text: text) }
        }
        .safeAreaInset(edge: .bottom) {
            // Nicht dabei? Im Buchkatalog weitersuchen
            if text.count >= 2 {
                NavigationLink(value: BuchZiel.katalog(text)) {
                    Label("„\(text)“ als Buch finden", systemImage: "book").lineLimit(1)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal).padding(.bottom, 8)
            }
        }
        .toolbar {
            NavigationLink(value: BuchZiel.wunschliste) { Label("Wunschliste", systemImage: "heart") }
        }
        .navigationTitle("Suche")
        .navigationDestination(for: Reihe.self) { ReihenAnsicht(reihe: $0) }
        .buchZiele()
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        .task(id: text) {
            guard text.count >= 2 else { treffer = []; return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            treffer = ((try? await zustand.client?.suche(text)) ?? []).filter { !zustand.istPrivat($0.libraryId) }
        }
    }
}
