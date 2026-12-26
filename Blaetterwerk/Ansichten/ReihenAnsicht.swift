import SwiftUI

struct ReihenAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @Environment(Downloads.self) private var downloads
    let reihe: Reihe

    @State private var detail: ReihenDetail?
    @State private var fehler: String?
    @State private var modus: LeserModus?
    /// Reihe steht auf der Kavita-Liste „Möchte ich lesen“ (nil: noch nicht bekannt)
    @State private var folgt: Bool?

    private var alleKapitel: [Kapitel] {
        guard let d = detail else { return [] }
        let specials = nurAusgaben ? Kapitel.sortiert(d.specials ?? []) : (d.specials ?? [])
        return (d.volumes ?? []).flatMap { $0.chapters ?? [] } + loseKapitel + specials
    }

    /// Reihe mit frischem Lesestand aus den Kapiteln; die übergebene Reihe kann vom letzten Laden der Startseite stammen.
    private var stand: Reihe {
        var r = reihe
        let k = alleKapitel
        if !k.isEmpty {
            r.pages = k.reduce(0) { $0 + ($1.pages ?? 0) }
            r.pagesRead = k.reduce(0) { $0 + min($1.pagesRead ?? 0, $1.pages ?? 0) }
        }
        return r
    }

    /// Zeitschriften: Titelbild der neuesten Ausgabe (Kavita nimmt die älteste). PDF-Reihen warten kurz auf die Details.
    private var cover: URL? {
        guard let c = zustand.client else { return nil }
        if let k = detail?.neuesteAusgabe { return c.coverURL(kapitel: k.id) }
        return reihe.format == .pdf && detail == nil && fehler == nil ? nil : c.coverURL(reihe: reihe.id)
    }

    /// Kapitel ohne Band. Kavita listet unter „chapters“ auch Kapitel, die schon in einem Band stecken.
    private var loseKapitel: [Kapitel] {
        guard let d = detail else { return [] }
        let inBaenden = Set((d.volumes ?? []).flatMap { $0.chapters ?? [] }.map(\.id))
        return (d.chapters ?? []).filter { !inBaenden.contains($0.id) }
    }

    /// Reihe besteht nur aus Specials, z. B. eine Zeitung mit einer PDF je Ausgabe.
    private var nurAusgaben: Bool {
        guard let d = detail else { return false }
        return (d.volumes ?? []).isEmpty && (d.chapters ?? []).isEmpty && !(d.specials ?? []).isEmpty
    }

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    NetzBild(url: cover, breite: 140)
                        .frame(width: 110, height: 165)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 8) {
                        Text(reihe.titel).font(.headline)
                        if let l = reihe.libraryName { Text(l).font(.subheadline).foregroundStyle(.secondary) }
                        if let p = stand.pages, p > 0 {
                            ProgressView(value: min(stand.fortschritt, 1))
                            Text("\(stand.pagesRead ?? 0) von \(p) Seiten").font(.caption).foregroundStyle(.secondary)
                        }
                        Button {
                            Task { await weiterlesen() }
                        } label: {
                            Label((stand.pagesRead ?? 0) > 0 ? "Weiterlesen" : "Lesen", systemImage: "book")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .listRowBackground(Color.clear)
            }

            if let fehler { Section { Text(fehler).foregroundStyle(.red) } }

            if let d = detail {
                if let v = d.volumes, !v.isEmpty {
                    Section("Bände") {
                        ForEach(v) { band in
                            let kapitel = band.chapters ?? []
                            if kapitel.count == 1, let k = kapitel.first {
                                KapitelZeile(kapitel: k, titel: bandName(band), reihe: reihe)
                            } else {
                                DisclosureGroup(bandName(band)) {
                                    ForEach(kapitel) { KapitelZeile(kapitel: $0, titel: $0.anzeigeName, reihe: reihe) }
                                }
                            }
                        }
                    }
                }
                if !loseKapitel.isEmpty {
                    Section("Kapitel") {
                        ForEach(loseKapitel) { KapitelZeile(kapitel: $0, titel: kapitelName($0), reihe: reihe) }
                    }
                }
                if let s = d.specials, !s.isEmpty {
                    let namen = Kapitel.namen(s)
                    if nurAusgaben {
                        // Nur Einzeldateien: Zeitungen/Zeitschriften (Datum oder Nr. im Titel) neueste oben,
                        // sonst z. B. Light Novels als Bände in natürlicher Reihenfolge
                        let ausgaben = s.contains { $0.ausgabenSchluessel != nil }
                        Section(ausgaben ? "Ausgaben" : "Bände") {
                            ForEach(Kapitel.sortiert(s)) { KapitelZeile(kapitel: $0, titel: namen[$0.id] ?? $0.anzeigeName, reihe: reihe) }
                        }
                    } else {
                        Section("Specials") {
                            ForEach(s) { KapitelZeile(kapitel: $0, titel: namen[$0.id] ?? $0.anzeigeName, reihe: reihe) }
                        }
                    }
                }
            } else if fehler == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(reihe.titel)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let folgt {
                Button(folgt ? "Nicht mehr folgen" : "Reihe folgen", systemImage: folgt ? "bell.fill" : "bell") {
                    Task { await setzeFolgen(!folgt) }
                }
            }
            Menu {
                Picker("Leser", selection: Binding(get: { modus }, set: { modus = $0; LeserVorgaben.setzeReihe(reihe.id, $0) })) {
                    Text("Automatisch").tag(LeserModus?.none)
                    ForEach(LeserModus.bildModi) { Text($0.titel).tag(LeserModus?.some($0)) }
                }
                Divider()
                Button("Alles offline laden", systemImage: "arrow.down.circle") {
                    alleKapitel.forEach { downloads.lade($0, reihe: reihe) }
                }
                Button("Alles als gelesen markieren", systemImage: "checkmark.circle") { Task { await markiere(true) } }
                Button("Alles als ungelesen markieren", systemImage: "circle") { Task { await markiere(false) } }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .refreshable { await laden() }
        .task { modus = LeserVorgaben.reihe(reihe.id); await laden() }
        .onChange(of: zustand.leseAuftrag) { _, neu in if neu == nil { Task { await laden() } } }
    }

    private func bandName(_ b: Band) -> String {
        if let n = b.name, !n.isEmpty, Double(n) == nil { return n }
        return String(localized: "Band \(b.name ?? "\(Int(b.minNumber ?? 0))")")
    }

    private func kapitelName(_ k: Kapitel) -> String {
        if let t = k.titleName, !t.isEmpty { return t }
        return String(localized: "Kapitel \(k.range ?? "")")
    }

    private func laden() async {
        guard let c = zustand.client else { return }
        do {
            detail = try await c.reihenDetail(reihe.id)
            fehler = nil
        } catch {
            fehler = error.localizedDescription
        }
        folgt = (try? await c.folgt(reihe.id)) ?? folgt
    }

    private func setzeFolgen(_ an: Bool) async {
        guard let c = zustand.client else { return }
        folgt = an
        do {
            try await c.setzeFolgen(reihe.id, an)
        } catch {
            folgt = !an
            fehler = error.localizedDescription
        }
    }

    private func weiterlesen() async {
        if let k = try? await zustand.client?.weiterlesenKapitel(reihe: reihe.id) {
            zustand.leseAuftrag = LeseAuftrag(kapitel: k.id, reihe: reihe)
        } else if let k = alleKapitel.first(where: { !$0.gelesen }) ?? alleKapitel.first {
            zustand.leseAuftrag = LeseAuftrag(kapitel: k.id, reihe: reihe)
        }
    }

    private func markiere(_ gelesen: Bool) async {
        try? await zustand.client?.markiereReihe(reihe.id, gelesen: gelesen)
        await laden()
    }
}

struct KapitelZeile: View {
    @Environment(AppZustand.self) private var zustand
    @Environment(Downloads.self) private var downloads
    let kapitel: Kapitel
    let titel: String
    let reihe: Reihe
    @State private var gelesen: Bool?

    private var istGelesen: Bool { gelesen ?? kapitel.gelesen }

    var body: some View {
        Button {
            zustand.leseAuftrag = LeseAuftrag(kapitel: kapitel.id, reihe: reihe)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: istGelesen ? "checkmark.circle.fill" : ((kapitel.pagesRead ?? 0) > 0 ? "circle.lefthalf.filled" : "circle"))
                    .foregroundStyle(istGelesen ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                VStack(alignment: .leading, spacing: 2) {
                    Text(titel).foregroundStyle(istGelesen ? .secondary : .primary)
                    if let p = kapitel.pages, p > 0 {
                        Text("\(kapitel.pagesRead ?? 0)/\(p) Seiten").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let f = downloads.laufend[kapitel.id] {
                    ProgressView(value: f).frame(width: 40)
                } else if downloads.vorhanden(kapitel.id) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                }
            }
        }
        .contextMenu {
            Button(istGelesen ? "Als ungelesen markieren" : "Als gelesen markieren", systemImage: istGelesen ? "circle" : "checkmark.circle") {
                let neu = !istGelesen
                Task {
                    try? await zustand.client?.markiereKapitel(reihe: reihe.id, kapitel: kapitel.id, gelesen: neu)
                    gelesen = neu
                }
            }
            if downloads.vorhanden(kapitel.id) {
                Button("Offline-Kopie löschen", systemImage: "trash", role: .destructive) { downloads.loesche(kapitel.id) }
            } else if downloads.laufend[kapitel.id] != nil {
                Button("Laden abbrechen", systemImage: "xmark") { downloads.abbrechen(kapitel.id) }
            } else {
                Button("Offline laden", systemImage: "arrow.down.circle") { downloads.lade(kapitel, reihe: reihe) }
            }
        }
    }
}
