import SwiftUI

struct AnmeldeAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @Environment(\.dismiss) private var schliessen
    var alsBlatt = false

    @State private var adresse = ""
    @State private var benutzer = ""
    @State private var passwort = ""
    @State private var schluessel = ""
    @State private var mitSchluessel = false
    @State private var laeuft = false
    @State private var fehler: String?

    var body: some View {
        Form {
            Section {
                TextField("https://kavita.example.org", text: $adresse)
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Text("Server")
            } footer: {
                Text("Adresse des Kavita-Servers, von außen oder im Heimnetz (z. B. http://192.168.1.10:5000).")
            }

            Picker("Anmeldung", selection: $mitSchluessel) {
                Text("Benutzer").tag(false)
                Text("Auth-Key").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)

            Section {
                if mitSchluessel {
                    SecureField("Auth-Key", text: $schluessel)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } else {
                    TextField("Benutzername", text: $benutzer)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Passwort", text: $passwort).textContentType(.password)
                }
            } footer: {
                Text(mitSchluessel
                     ? "Den Auth-Key findest du in Kavita unter Einstellungen → Auth Keys."
                     : "Das Passwort wird nicht gespeichert. Die App merkt sich nur deinen Auth-Key im Schlüsselbund.")
            }

            if let fehler {
                Section { Text(fehler).foregroundStyle(.red) }
            }

            Section {
                Button {
                    Task { await anmelden() }
                } label: {
                    HStack {
                        Text("Anmelden")
                        if laeuft { Spacer(); ProgressView() }
                    }
                }
                .disabled(laeuft || adresse.isEmpty || (mitSchluessel ? schluessel.isEmpty : benutzer.isEmpty || passwort.isEmpty))
            }

            Section {
                Button("Ohne Server ausprobieren", systemImage: "sparkles") { Task { await anmelden(demo: true) } }
                    .disabled(laeuft)
            } footer: {
                Text("Startet eine Demo mit Beispielinhalten, die nur auf dem Gerät liegen. Den eigenen Kavita-Server kannst du später unter Einstellungen hinzufügen.")
            }
        }
        .navigationTitle("Blätterwerk")
    }

    private func anmelden(demo: Bool = false) async {
        laeuft = true
        fehler = nil
        defer { laeuft = false }
        do {
            if demo {
                try await zustand.anmelden(adresse: DemoServer.adresse, benutzer: "", passwort: "", schluessel: DemoServer.schluessel)
            } else {
                try await zustand.anmelden(adresse: adresse, benutzer: benutzer, passwort: passwort,
                                           schluessel: mitSchluessel ? schluessel : "")
            }
            passwort = ""
            if alsBlatt { schliessen() }
        } catch {
            fehler = error.localizedDescription
        }
    }
}
