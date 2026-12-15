import SwiftUI

struct DownloadAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @Environment(Downloads.self) private var downloads
    var privat = false

    var body: some View {
        @Bindable var d = downloads
        let gruppen = Dictionary(grouping: downloads.liste.filter { zustand.istPrivat($0.info?.libraryId) == privat }, by: \.reiheName).sorted { $0.key < $1.key }
        List {
            Section {
                LabeledContent("Belegt", value: ByteCountFormatter.string(fromByteCount: downloads.gesamtBytes, countStyle: .file))
                Toggle("Gelesenes automatisch löschen", isOn: $d.gelesenesLoeschen)
                if Lesestandspeicher.shared.anzahlOffen > 0 {
                    LabeledContent("Noch nicht übertragen", value: "\(Lesestandspeicher.shared.anzahlOffen)")
                }
            } footer: {
                Text("Offline gelesener Fortschritt wird beim nächsten Kontakt zum Server nachgetragen.")
            }

            ForEach(gruppen, id: \.key) { gruppe in
                let eintraege = gruppe.value
                Section(gruppe.key) {
                    ForEach(eintraege) { e in
                        Button {
                            zustand.leseAuftrag = LeseAuftrag(kapitel: e.id, reihe: Reihe(id: e.reiheId, name: e.reiheName))
                        } label: {
                            LabeledContent(e.titel, value: ByteCountFormatter.string(fromByteCount: e.bytes, countStyle: .file))
                        }
                        .foregroundStyle(.primary)
                    }
                    .onDelete { idx in idx.forEach { downloads.loesche(eintraege[$0].id) } }
                }
            }
        }
        .overlay {
            if downloads.liste.isEmpty && downloads.laufend.isEmpty {
                ContentUnavailableView("Nichts offline", systemImage: "arrow.down.circle",
                                       description: Text("In einer Reihe lange auf ein Kapitel drücken oder oben rechts „Alles offline laden“ wählen."))
            }
        }
        .navigationTitle("Offline")
        .toolbar {
            if !downloads.liste.isEmpty {
                Menu {
                    Button("Alle löschen", systemImage: "trash", role: .destructive) { downloads.loescheAlles() }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }
}
