import SwiftUI

/// Gesperrter Bereich für private Bibliotheken (z. B. Inhalte für Erwachsene).
struct PrivatAnsicht: View {
    @Environment(AppZustand.self) private var zustand
    @State private var zuordnen = false
    @State private var offline = false

    var body: some View {
        StartAnsicht(privat: true)
            .toolbar {
                Menu {
                    Button("Bibliotheken zuordnen", systemImage: "lock.rectangle.stack") { zuordnen = true }
                    Button("Offline", systemImage: "arrow.down.circle") { offline = true }
                    Button("Sperren", systemImage: "lock") { zustand.privatOffen = false }
                } label: { Image(systemName: "ellipsis.circle") }
            }
            .navigationDestination(isPresented: $offline) { DownloadAnsicht(privat: true) }
            .sheet(isPresented: $zuordnen) {
                let z = zustand
                NavigationStack {
                    Form {
                        Section {
                            ForEach(zustand.bibliotheken) { b in
                                Toggle(b.name ?? "?", isOn: Binding(
                                    get: { z.privat.contains(b.id) },
                                    set: { if $0 { z.privat.insert(b.id) } else { z.privat.remove(b.id) } }))
                            }
                        } footer: {
                            Text("Private Bibliotheken erscheinen nicht auf der Startseite, unter „Weiterlesen“, in der Suche und in der Offline-Liste, sondern nur hier.")
                        }
                    }
                    .navigationTitle("Privat")
                    .toolbar { Button("Fertig") { zuordnen = false } }
                }
            }
    }
}
