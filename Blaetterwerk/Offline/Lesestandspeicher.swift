import Foundation
import Network

/// Schreibt den Lesestand zu Kavita. Klappt das nicht (offline), wird er gemerkt und beim
/// nächsten Netzkontakt nachgetragen. Pro Kapitel zählt nur der neueste Stand.
@MainActor
final class Lesestandspeicher {
    static let shared = Lesestandspeicher()

    struct Eintrag: Codable {
        var server: String
        var stand: Lesestand
        var zeit: Date
    }

    var client: KavitaClient?
    private var offen: [String: Eintrag] = [:]
    private let datei = URL.applicationSupportDirectory.appending(path: "offener-lesestand.json")
    private let monitor = NWPathMonitor()

    private init() {
        if let d = try? Data(contentsOf: datei), let o = try? JSONDecoder().decode([String: Eintrag].self, from: d) { offen = o }
        monitor.pathUpdateHandler = { pfad in
            guard pfad.status == .satisfied else { return }
            Task { @MainActor in await Lesestandspeicher.shared.nachtragen() }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    private func schluessel(_ server: String, _ kapitel: Int) -> String { "\(server)#\(kapitel)" }

    /// Lokal gemerkter, noch nicht übertragener Stand (für den Start im Leser).
    func lokal(kapitel: Int) -> Lesestand? {
        guard let c = client else { return nil }
        return offen[schluessel(c.basis.absoluteString, kapitel)]?.stand
    }

    func speichere(_ stand: Lesestand) async {
        guard let c = client else { return }
        let k = schluessel(c.basis.absoluteString, stand.chapterId)
        do {
            try await c.speichere(stand)
            offen[k] = nil
        } catch {
            offen[k] = Eintrag(server: c.basis.absoluteString, stand: stand, zeit: .now)
        }
        sichern()
        Downloads.shared.lesestandGeaendert(stand)
    }

    func nachtragen() async {
        guard let c = client else { return }
        for (k, e) in offen where e.server == c.basis.absoluteString {
            do {
                try await c.speichere(e.stand)
                offen[k] = nil
            } catch {
                break
            }
        }
        sichern()
    }

    var anzahlOffen: Int { offen.count }

    private func sichern() {
        try? FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(offen).write(to: datei, options: .atomic)
    }
}
