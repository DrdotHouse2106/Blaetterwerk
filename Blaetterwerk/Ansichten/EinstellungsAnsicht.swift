import SwiftUI

struct EinstellungsAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State private var neuesKonto = false
    @State private var stand = 0

    var body: some View {
        Form {
            Section("Konten") {
                ForEach(zustand.konten) { k in
                    Button {
                        zustand.aktiviere(k)
                    } label: {
                        HStack {
                            Text(k.anzeige).foregroundStyle(.primary)
                            Spacer()
                            if k.id == zustand.aktiv?.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                    .swipeActions {
                        Button("Abmelden", role: .destructive) { zustand.abmelden(k) }
                    }
                }
                Button("Konto hinzufügen", systemImage: "plus") { neuesKonto = true }
            }

            Section {
                ForEach(zustand.bibliotheken) { b in
                    Picker(b.name ?? "?", selection: Binding(
                        get: { LeserVorgaben.bibliothek(b.id) ?? LeserModus.standard(bibliotheksTyp: b.type, bibliotheksName: b.name) },
                        set: { LeserVorgaben.setzeBibliothek(b.id, $0); stand += 1 })) {
                        ForEach(LeserModus.bildModi) { Text($0.titel).tag($0) }
                    }
                }
            } header: {
                Text("Leser je Bibliothek")
            } footer: {
                Text("Gilt für Bilder (CBZ, Bilder, Comics). PDF und EPUB öffnen immer im passenden Leser. Pro Reihe lässt sich der Leser zusätzlich im Menü der Reihe umstellen.")
            }
            .id(stand)

            Section("Über") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                LabeledContent("Build", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–")
            }
        }
        .navigationTitle("Einstellungen")
        .sheet(isPresented: $neuesKonto) {
            NavigationStack { AnmeldeAnsicht(alsBlatt: true) }
        }
    }
}
