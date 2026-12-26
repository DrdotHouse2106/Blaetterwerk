import SwiftUI

/// Bände einer Buchreihe aus Apple Books: einzeln oder alle zusammen merken.
struct BuchGruppeAnsicht: View {
    let gruppe: BuchGruppe
    @State private var liste = Wunschliste.shared

    private var alle: Bool { gruppe.buecher.allSatisfy { liste.enthaelt($0) } }

    var body: some View {
        List {
            Section {
                Button { liste.setze(gruppe.buecher, gemerkt: !alle) } label: {
                    Label(alle ? "Alle von der Wunschliste nehmen" : "Alle Bände merken", systemImage: alle ? "heart.slash" : "heart")
                }
            }
            Section {
                ForEach(gruppe.buecher) { b in NavigationLink(value: BuchZiel.buch(b)) { BuchZeile(buch: b, herzKnopf: true) } }
            } footer: {
                Text("Katalog: Apple Books")
            }
        }
        .navigationTitle(gruppe.titel)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BuchGruppeZeile: View {
    let gruppe: BuchGruppe

    var body: some View {
        let gemerkt = gruppe.buecher.filter { Wunschliste.shared.enthaelt($0) }.count
        HStack(spacing: 12) {
            NetzBild(url: gruppe.buecher.first?.cover, breite: 60)
                .frame(width: 40, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(gruppe.titel).lineLimit(2)
                Text([gruppe.buecher.first?.artistName, String(localized: "\(gruppe.buecher.count) Bände")].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if gemerkt > 0 {
                Label("\(gemerkt)", systemImage: "heart.fill").font(.caption).foregroundStyle(.pink)
                    .accessibilityLabel(Text("\(gemerkt) auf der Wunschliste"))
            }
        }
    }
}

struct MangaZeile: View {
    let reihe: MangaReihe

    var body: some View {
        HStack(spacing: 12) {
            NetzBild(url: Mitteilungen.shared.bildAdresse(reihe.cover), breite: 60)
                .frame(width: 40, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(reihe.titel).lineLimit(2)
                Text(reihe.angaben).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if reihe.folgt { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Reihe wird gefolgt") }
        }
    }
}

/// Reihe aus dem Katalog des eigenen Dienstes: ganz folgen oder einzelne Bände anfordern.
struct MangaAnsicht: View {
    @State var reihe: MangaReihe
    @State private var baende: [MangaBand]?
    @State private var fehler: String?
    @State private var arbeitet = false
    @State private var ladend: Set<Int> = []

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    NetzBild(url: Mitteilungen.shared.bildAdresse(reihe.cover), breite: 140, fuellen: false).frame(width: 110, height: 165)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(reihe.titel).font(.headline)
                        Text(reihe.angaben).font(.subheadline).foregroundStyle(.secondary)
                        if !reihe.status.isEmpty { Text(reihe.status).font(.caption).foregroundStyle(.secondary) }
                        if reihe.folgt && !reihe.eigen {
                            Label("Dein Server folgt dieser Reihe schon", systemImage: "checkmark.circle.fill").font(.subheadline)
                        } else {
                            Button { Task { await folgen(!reihe.folgt) } } label: {
                                Label(reihe.folgt ? "Nicht mehr folgen" : "Reihe folgen", systemImage: reihe.folgt ? "minus.circle" : "plus.circle")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(arbeitet)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            } footer: {
                Text("Beim Folgen besorgt dein Server alle verfügbaren Bände und später jeden neuen. Darunter kannst du auch nur einzelne Bände anfordern.")
            }
            if let fehler {
                Section {
                    Text(fehler).foregroundStyle(.secondary)
                    if baende == nil { Button("Erneut versuchen") { Task { await laden() } } }
                }
            }
            if let baende {
                Section("Bände") {
                    ForEach(baende) { zeile($0) }
                    if baende.isEmpty { Text("Noch keine Bände gefunden. Du kannst der Reihe trotzdem folgen.").foregroundStyle(.secondary) }
                }
            } else if fehler == nil {
                ProgressView("Bände werden gesucht …").frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(reihe.titel)
        .navigationBarTitleDisplayMode(.inline)
        .task { if baende == nil { await laden() } }
        .refreshable { await laden() }
    }

    private func zeile(_ b: MangaBand) -> some View {
        HStack {
            Text("Band \(b.nr)")
            Spacer()
            switch b.stand {
            case .da: Label("In deiner Bibliothek", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
            case .geladen: Label("Angefordert", systemImage: "arrow.down.circle").font(.caption).foregroundStyle(.secondary)
            case .fehlt: Text("Nicht verfügbar").font(.caption).foregroundStyle(.secondary)
            case .kommt: Text("Noch nicht erschienen").font(.caption).foregroundStyle(.secondary)
            case .verfuegbar:
                if ladend.contains(b.nr) { ProgressView() } else {
                    Button("Anfordern") { Task { await anfordern(b.nr) } }.buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
    }

    private func laden() async {
        do {
            let d = try await MangaKatalog.detail(reihe.id)
            reihe = d.reihe
            baende = d.baende
            fehler = nil
        } catch {
            guard !Task.isCancelled else { return }
            fehler = error.localizedDescription
        }
    }

    private func folgen(_ an: Bool) async {
        arbeitet = true
        defer { arbeitet = false }
        do {
            try await MangaKatalog.folgen(reihe.id, an)
            reihe.folgt = an
            reihe.eigen = an
            fehler = nil
        } catch { fehler = error.localizedDescription }
    }

    private func anfordern(_ nr: Int) async {
        ladend.insert(nr)
        defer { ladend.remove(nr) }
        do {
            try await MangaKatalog.lade(reihe.id, band: nr)
            if let i = baende?.firstIndex(where: { $0.nr == nr }) { baende?[i].stand = .geladen }
            fehler = nil
        } catch { fehler = error.localizedDescription }
    }
}
