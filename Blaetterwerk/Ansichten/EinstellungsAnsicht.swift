import SwiftUI

struct EinstellungsAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State private var neuesKonto = false
    @State private var privatFehler: String?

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
                NavigationLink { LeserJeBibliothek() } label: { Label("Leser je Bibliothek", systemImage: "book.pages") }
            }

            Section {
                Button("Privaten Bereich öffnen", systemImage: "lock") {
                    Task {
                        do { try await zustand.privatEntsperren() } catch { privatFehler = error.localizedDescription }
                    }
                }
            } footer: {
                Text(privatFehler ?? "Mit Face ID oder Gerätecode. Erscheint als eigener Tab und sperrt sich, sobald die App in den Hintergrund geht.")
            }

            if !zustand.istDemo { MitteilungsAbschnitt() }

            UnterstuetzenAbschnitt()

            ProtokollAbschnitt()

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
                .onSubmit { Task { await m.anmelden(schluesselErlaubt: true) } }
            Toggle("Neue Ausgaben melden", isOn: Binding(get: { m.aktiv }, set: { neu in Task { await m.setzeAktiv(neu) } }))
            if !m.status.isEmpty {
                Text(m.status).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Mitteilungen")
        } footer: {
            Text("Optional, für einen eigenen Mitteilungsdienst im Heimnetz. Gemeldet werden neue Ausgaben von Reihen, denen du folgst: Glocke in der Reihe antippen oder in Kavita auf „Möchte ich lesen“ setzen. Zum Einschalten muss der Dienst erreichbar sein.")
        }
    }
}

/// Unterseite der Einstellungen: Standard-Leser je Bibliothek (private stehen hier nicht).
private struct LeserJeBibliothek: View {
    @Environment(AppZustand.self) private var zustand
    @State private var stand = 0

    var body: some View {
        Form {
            Section {
                ForEach(zustand.bibliotheken.filter { !zustand.istPrivat($0.id) }) { b in
                    Picker(b.name ?? "?", selection: Binding(
                        get: { LeserVorgaben.bibliothek(b.id) ?? LeserModus.standard(bibliotheksTyp: b.type, bibliotheksName: b.name) },
                        set: { LeserVorgaben.setzeBibliothek(b.id, $0); stand += 1 })) {
                        ForEach(LeserModus.bildModi) { Text($0.titel).tag($0) }
                    }
                }
            } footer: {
                Text("Gilt für Bilder (CBZ, Bilder, Comics). PDF und EPUB öffnen immer im passenden Leser. Pro Reihe lässt sich der Leser zusätzlich im Menü der Reihe umstellen.")
            }
            .id(stand)
        }
        .navigationTitle("Leser je Bibliothek")
    }
}
