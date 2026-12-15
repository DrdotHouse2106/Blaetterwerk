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

            Section {
                ForEach(zustand.bibliotheken) { b in
                    Toggle(b.name ?? "?", isOn: Binding(get: { Startseite.zeigt(b.id) },
                                                         set: { Startseite.setze(b.id, $0); stand += 1 }))
                }
            } header: {
                Text("Startseite")
            } footer: {
                Text("Ausgeblendete Bibliotheken erscheinen nicht in den Leisten und Zufallsfunden der Startseite. Nach dem Ändern die Startseite herunterziehen.")
            }
            .id(stand)

            MitteilungsAbschnitt()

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

private struct MitteilungsAbschnitt: View {
    @Bindable private var m = Mitteilungen.shared

    var body: some View {
        Section {
            TextField("http://server:8787", text: $m.adresse)
                .keyboardType(.URL).textContentType(.URL)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Toggle("Neue Ausgaben melden", isOn: Binding(get: { m.aktiv }, set: { neu in Task { await m.setzeAktiv(neu) } }))
            if !m.status.isEmpty {
                Text(m.status).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Mitteilungen")
        } footer: {
            Text("Abonniert wird im Lesefinder. Erscheint dort eine neue Ausgabe einer abonnierten Reihe in Kavita, meldet Blätterwerk sie; Antippen öffnet die Ausgabe. Zum Einschalten muss der Lesefinder erreichbar sein, z. B. im Heimnetz.")
        }
    }
}
