import SwiftUI

enum BuchZiel: Hashable { case katalog(String), wunschliste, buch(KatalogBuch), gruppe(BuchGruppe), manga(MangaReihe) }

extension View {
    func buchZiele() -> some View {
        navigationDestination(for: BuchZiel.self) { ziel in
            switch ziel {
            case .katalog(let text): KatalogAnsicht(text: text)
            case .wunschliste: WunschlisteAnsicht()
            case .buch(let b): BuchAnsicht(buch: b)
            case .gruppe(let g): BuchGruppeAnsicht(gruppe: g)
            case .manga(let m): MangaAnsicht(reihe: m)
            }
        }
    }
}

/// Büchersuche außerhalb der eigenen Bibliothek.
struct KatalogAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State var text: String
    @State private var ergebnis: BuchKatalog.Ergebnis?
    @State private var reihen: [MangaReihe] = []
    @State private var dienstFehlt = false
    @State private var fehler: String?
    @State private var laedt = false

    private var begriff: String { text.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Group {
            if begriff.count < 2 { StoeberListe() } else { suchliste }
        }
        .navigationTitle("Bücher finden")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Titel oder Autor")
        .task(id: begriff) {
            guard begriff.count >= 2 else { ergebnis = nil; reihen = []; fehler = nil; laedt = false; return }
            laedt = true
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let text = begriff
            let ausDienst = Task { await sucheReihen(text) }   // gleichzeitig mit Apple Books
            do {
                let e = try await BuchKatalog.suche(begriff)
                guard !Task.isCancelled else { return }
                ergebnis = e
                fehler = nil
            } catch {
                guard !Task.isCancelled else { return }
                ergebnis = nil
                fehler = error.localizedDescription
            }
            let gefunden = await ausDienst.value
            guard !Task.isCancelled else { return }
            reihen = gefunden ?? []
            dienstFehlt = gefunden == nil
            laedt = false
        }
    }

    /// Reihen aus dem Katalog des eigenen Dienstes; nil, wenn er nicht antwortet. Ohne eingerichteten Dienst leer.
    private func sucheReihen(_ text: String) async -> [MangaReihe]? {
        guard Mitteilungen.shared.aktiv, !zustand.istDemo else { return [] }
        return try? await MangaKatalog.suche(text)
    }

    private var suchliste: some View {
        List {
            if !reihen.isEmpty {
                Section("Manga und Light Novels") {
                    ForEach(reihen) { r in NavigationLink(value: BuchZiel.manga(r)) { MangaZeile(reihe: r) } }
                }
            } else if dienstFehlt, !laedt {
                Text("Dein Mitteilungsdienst ist gerade nicht erreichbar. Manga-Reihen fehlen deshalb.").font(.footnote).foregroundStyle(.secondary)
            }
            if let e = ergebnis, !e.buecher.isEmpty {
                Section {
                    ForEach(BuchKatalog.ohneDoppelte(BuchKatalog.gruppen(e.buecher), neben: reihen)) { gruppenZeile($0) }
                } header: {
                    if e.ungenau { Text("Keine genauen Treffer. Ähnliche Bücher:").textCase(nil) } else { Text("Bücher") }
                } footer: {
                    Text("Katalog: Apple Books")
                }
            }
        }
        .overlay {
            if laedt && ergebnis == nil { ProgressView() }
            else if let fehler, reihen.isEmpty { ContentUnavailableView("Suche nicht möglich", systemImage: "wifi.slash", description: Text(fehler)) }
            else if !laedt, reihen.isEmpty, let e = ergebnis, e.buecher.isEmpty { ContentUnavailableView.search(text: begriff) }
        }
    }
}

/// Reihe als eine Zeile, Einzelbuch direkt mit Herz.
@MainActor @ViewBuilder
private func gruppenZeile(_ g: BuchGruppe, markiert: Bool = true) -> some View {
    if g.buecher.count > 1 {
        NavigationLink(value: BuchZiel.gruppe(g)) { BuchGruppeZeile(gruppe: g) }
    } else if let b = g.buecher.first {
        NavigationLink(value: BuchZiel.buch(b)) { BuchZeile(buch: b, markiert: markiert, herzKnopf: markiert) }
    }
}

/// Bestseller und neue Bücher zum Stöbern, solange nichts gesucht wird. Das Herz merkt direkt aus der Liste.
private struct StoeberListe: View {
    @State private var genre = BuchCharts.Genre.alle
    @State private var nurNeue = false
    @State private var charts: [BuchCharts.Genre: [KatalogBuch]] = [:]
    @State private var fehler: String?
    @State private var versuch = 0

    private struct Auftrag: Equatable { var genre: BuchCharts.Genre; var versuch: Int }
    private var buecher: [KatalogBuch]? { charts[genre].map { nurNeue ? BuchCharts.neue($0) : $0 } }

    var body: some View {
        List {
            Section {
                Picker("Auswahl", selection: $nurNeue) {
                    Text("Bestseller").tag(false)
                    Text("Neu").tag(true)
                }
                .pickerStyle(.segmented)
                Picker("Genre", selection: $genre) {
                    ForEach(BuchCharts.Genre.allCases) { Text($0.name).tag($0) }
                }
            }
            if let buecher, !buecher.isEmpty {
                Section {
                    ForEach(buecher) { b in NavigationLink(value: BuchZiel.buch(b)) { BuchZeile(buch: b, herzKnopf: true) } }
                } footer: {
                    Text(nurNeue ? "Bücher aus den Bestsellern von Apple Books, erschienen in den letzten 60 Tagen" : "Bestseller von Apple Books")
                }
            } else if buecher != nil {
                Text("Hier gibt es gerade nichts Neues.").foregroundStyle(.secondary)
            } else if let fehler {
                Section {
                    Text(fehler).foregroundStyle(.secondary)
                    Button("Erneut versuchen") { versuch += 1 }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task(id: Auftrag(genre: genre, versuch: versuch)) {
            fehler = nil
            guard charts[genre] == nil else { return }
            do {
                let liste = try await BuchCharts.lade(genre)
                charts[genre] = liste
            } catch {
                guard !Task.isCancelled else { return }
                fehler = error.localizedDescription
            }
        }
    }
}

struct WunschlisteAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State private var liste = Wunschliste.shared
    @State private var gefolgt: [MangaReihe] = []

    private var gruppen: [BuchGruppe] { BuchKatalog.gruppen(liste.buecher) }

    var body: some View {
        List {
            if !gefolgt.isEmpty {
                Section("Reihen, denen du folgst") {
                    ForEach(gefolgt) { r in NavigationLink(value: BuchZiel.manga(r)) { MangaZeile(reihe: r) } }
                }
            }
            ForEach(gruppen) { gruppenZeile($0, markiert: false) }
                .onDelete { stellen in
                    let alle = gruppen
                    liste.setze(stellen.flatMap { alle[$0].buecher }, gemerkt: false)
                }
            if !liste.buecher.isEmpty, Mitteilungen.shared.aktiv, !zustand.istDemo {
                Section {
                    Toggle("An meinen Server senden", isOn: Binding(get: { liste.senden }, set: { an in Task { await liste.setzeSenden(an) } }))
                } footer: {
                    Text(liste.hinweis ?? String(localized: "Deine Wünsche erscheinen beim Betreiber deines Mitteilungsdienstes mit deinem Benutzernamen. Er entscheidet, was gekauft wird."))
                }
            }
        }
        .task {
            await liste.abgleichen()
            guard Mitteilungen.shared.aktiv, !zustand.istDemo else { return }
            if let r = try? await MangaKatalog.suche("") { gefolgt = r }
        }
        .overlay {
            if liste.buecher.isEmpty, gefolgt.isEmpty {
                ContentUnavailableView("Noch keine Wünsche", systemImage: "heart",
                                       description: Text("Suche ein Buch und merke es mit dem Herz vor."))
                .allowsHitTesting(false)
            }
        }
        .toolbar {
            NavigationLink(value: BuchZiel.katalog("")) { Label("Bücher stöbern", systemImage: "plus") }
        }
        .navigationTitle("Wunschliste")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BuchZeile: View {
    let buch: KatalogBuch
    var markiert = true
    var herzKnopf = false

    var body: some View {
        HStack(spacing: 12) {
            NetzBild(url: buch.cover, breite: 60)
                .frame(width: 40, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(buch.trackName).lineLimit(2)
                Text([buch.artistName, buch.jahr].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if !markiert {
                    switch Wunschliste.shared.stand[buch.id] {
                    case "da": Label("In deiner Bibliothek", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                    case "abgelehnt": Label("Abgelehnt", systemImage: "xmark.circle").font(.caption).foregroundStyle(.secondary)
                    case "offen": Label("Gesendet", systemImage: "paperplane").font(.caption).foregroundStyle(.secondary)
                    default: EmptyView()
                    }
                }
            }
            Spacer(minLength: 0)
            if herzKnopf {
                let gemerkt = Wunschliste.shared.enthaelt(buch)
                Button { Wunschliste.shared.umschalten(buch) } label: {
                    Image(systemName: gemerkt ? "heart.fill" : "heart").font(.title3).foregroundStyle(.pink)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(gemerkt ? Text("Von der Wunschliste nehmen") : Text("Auf die Wunschliste"))
            } else if markiert, Wunschliste.shared.enthaelt(buch) {
                Image(systemName: "heart.fill").foregroundStyle(.pink).accessibilityLabel("Auf der Wunschliste")
            }
        }
    }
}

private struct BuchAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    let buch: KatalogBuch
    @State private var liste = Wunschliste.shared
    @State private var vorhanden: [SuchReihe] = []

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    NetzBild(url: buch.cover, breite: 140, fuellen: false).frame(width: 110, height: 165)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(buch.trackName).font(.headline)
                        if let a = buch.artistName { Text(a).font(.subheadline).foregroundStyle(.secondary) }
                        if let j = buch.jahr { Text(j).font(.caption).foregroundStyle(.secondary) }
                        Button { liste.umschalten(buch) } label: {
                            Label(liste.enthaelt(buch) ? "Von der Wunschliste nehmen" : "Auf die Wunschliste",
                                  systemImage: liste.enthaelt(buch) ? "heart.fill" : "heart")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .listRowBackground(Color.clear)
            }
            if !vorhanden.isEmpty {
                Section("Ähnlich in deiner Bibliothek") {
                    ForEach(vorhanden) { t in NavigationLink(value: t.alsReihe) { Text(t.alsReihe.titel) } }
                }
            }
            if let u = buch.trackViewUrl {
                Section {
                    Link(destination: u) {
                        LabeledContent { Text(buch.formattedPrice ?? "") } label: { Label("In Apple Books ansehen", systemImage: "cart") }
                    }
                }
            }
            if !buch.text.isEmpty { Section("Beschreibung") { Text(buch.text) } }
        }
        .navigationTitle(buch.trackName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Untertitel stören die Suche: nur der Teil vor „:“, „(“ oder „ - “
            let kurz = buch.trackName.components(separatedBy: CharacterSet(charactersIn: ":(")).first?
                .components(separatedBy: " - ").first?.trimmingCharacters(in: .whitespaces) ?? ""
            guard kurz.count >= 2 else { return }
            vorhanden = Array(((try? await zustand.client?.suche(kurz)) ?? []).filter { !zustand.istPrivat($0.libraryId) }.prefix(5))
        }
    }
}
