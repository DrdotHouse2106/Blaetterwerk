import SwiftUI

/// Welche Bibliotheken auf der Startseite erscheinen (Standard: alle).
enum Startseite {
    static func zeigt(_ id: Int) -> Bool { !UserDefaults.standard.bool(forKey: "start.aus.\(id)") }
    static func setze(_ id: Int, _ an: Bool) { UserDefaults.standard.set(!an, forKey: "start.aus.\(id)") }
}

struct StartAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State private var weiter: [Reihe] = []
    @State private var neu: [Reihe] = []
    @State private var zufall: [Reihe] = []
    @State private var jeBibliothek: [Int: [Reihe]] = [:]
    @State private var fehler: String?
    @State private var geladen = false

    private var sichtbar: [Bibliothek] { zustand.bibliotheken.filter { Startseite.zeigt($0.id) } }
    private func gefiltert(_ r: [Reihe]) -> [Reihe] { r.filter { Startseite.zeigt($0.libraryId ?? -1) } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if let fehler {
                    ContentUnavailableView {
                        Label("Server nicht erreichbar", systemImage: "wifi.slash")
                    } description: {
                        Text(fehler)
                    } actions: {
                        Button("Erneut versuchen") { Task { await laden() } }
                    }
                }
                if !weiter.isEmpty { Leiste(titel: Text("Weiterlesen"), reihen: weiter, breite: 150) }
                if !gefiltert(neu).isEmpty { Leiste(titel: Text("Zuletzt hinzugefügt"), reihen: gefiltert(neu)) }
                if !zufall.isEmpty {
                    Leiste(titel: Text("Zufallsfunde"), reihen: zufall) {
                        Button("Neu mischen", systemImage: "shuffle") { Task { await mischen() } }.labelStyle(.iconOnly)
                    }
                }
                ForEach(sichtbar) { b in
                    if let r = jeBibliothek[b.id], !r.isEmpty {
                        Leiste(titel: Text(b.name ?? "?"), reihen: r) {
                            NavigationLink("Alle", value: b)
                        }
                    }
                }
                bibliotheksListe
            }
            .padding(.vertical)
        }
        .navigationTitle("Blätterwerk")
        .navigationDestination(for: Bibliothek.self) { BibliotheksAnsicht(bibliothek: $0) }
        .navigationDestination(for: Reihe.self) { ReihenAnsicht(reihe: $0) }
        .refreshable { await laden() }
        .task { if !geladen { await laden() } }
    }

    @ViewBuilder private var bibliotheksListe: some View {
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
            return
        }
        await mischen()
        var liste: [Int: [Reihe]] = [:]
        await withTaskGroup(of: (Int, [Reihe]).self) { g in
            for b in sichtbar { g.addTask { (b.id, (try? await c.stoebern(bibliotheken: [b.id], sortierfeld: 4)) ?? []) } }
            for await (id, r) in g { liste[id] = r }
        }
        jeBibliothek = liste
    }

    private func mischen() async {
        guard let c = zustand.client, !sichtbar.isEmpty else { zufall = []; return }
        zufall = (try? await c.stoebern(bibliotheken: sichtbar.map(\.id), sortierfeld: 9)) ?? []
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

/// Waagerechte Cover-Leiste mit optionalem Knopf rechts neben dem Titel.
struct Leiste<Extra: View>: View {
    @Environment(AppZustand.self) private var zustand
    let titel: Text
    let reihen: [Reihe]
    var breite: CGFloat = 120
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                titel.font(.title2.bold()).lineLimit(1)
                Spacer()
                extra()
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(reihen) { r in
                        NavigationLink(value: r) {
                            CoverKachel(url: zustand.client?.coverURL(reihe: r.id), titel: r.titel, fortschritt: r.fortschritt)
                                .frame(width: breite)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

extension Leiste where Extra == EmptyView {
    init(titel: Text, reihen: [Reihe], breite: CGFloat = 120) {
        self.init(titel: titel, reihen: reihen, breite: breite) { EmptyView() }
    }
}
