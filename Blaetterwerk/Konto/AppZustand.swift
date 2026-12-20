import Foundation
import LocalAuthentication
import Observation

/// Ein Kavita-Zugang. Mehrere sind möglich; der Schlüssel liegt im Schlüsselbund, nicht hier.
struct Konto: Codable, Identifiable, Hashable {
    var id = UUID()
    var adresse: URL
    var benutzer: String
    var anzeige: String { adresse.host == DemoServer.host ? "Demo" : "\(benutzer) @ \(adresse.host ?? adresse.absoluteString)" }
}

@MainActor @Observable
final class AppZustand {
    private(set) var konten: [Konto] = []
    private(set) var aktiv: Konto?
    private(set) var client: KavitaClient?
    /// Zuletzt geladene Bibliotheken (für Lesemodus-Standard und Einstellungen).
    var bibliotheken: [Bibliothek] = []
    /// Private Bibliotheken: erscheinen nur im gesperrten Bereich „Privat“.
    var privat = Set(UserDefaults.standard.array(forKey: "privat") as? [Int] ?? []) {
        didSet {
            ablage.set(Array(privat), forKey: "privat")
            Task { await Mitteilungen.shared.anmelden() }
        }
    }
    /// Bereich „Privat“ entsperrt; sperrt sich, sobald die App in den Hintergrund geht.
    var privatOffen = false
    func istPrivat(_ bibliothek: Int?) -> Bool { privat.contains(bibliothek ?? -1) }
    /// Demo ohne Server (für Apples Prüfung und zum Ausprobieren), siehe DemoServer.
    var istDemo: Bool { aktiv?.adresse.host == DemoServer.host }

    /// Sofort sperren; schließt auch einen offenen Leser.
    func privatSperren() {
        leseAuftrag = nil
        privatOffen = false
    }

    /// Mit Face ID, Touch ID oder Gerätecode entsperren.
    func privatEntsperren() async throws {
        let k = LAContext()
        var fehler: NSError?
        guard k.canEvaluatePolicy(.deviceOwnerAuthentication, error: &fehler) else { throw fehler ?? CancellationError() }
        privatOffen = try await k.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Privaten Bereich öffnen"))
    }

    /// Geöffneter Leser (Vollbild).
    var leseAuftrag: LeseAuftrag?

    private let ablage = UserDefaults.standard

    init() {
        if let d = ablage.data(forKey: "konten"), let k = try? JSONDecoder().decode([Konto].self, from: d) { konten = k }
        let aktivId = ablage.string(forKey: "aktivesKonto")
        if let k = konten.first(where: { $0.id.uuidString == aktivId }) ?? konten.first { aktiviere(k) }
    }

    func anmelden(adresse text: String, benutzer: String, passwort: String, schluessel: String) async throws {
        guard let basis = KavitaClient.adresse(aus: text) else { throw KavitaFehler.ungueltigeAdresse }
        let ergebnis = try await KavitaClient.anmelden(basis: basis, benutzer: benutzer, passwort: passwort, schluessel: schluessel)
        let name = ergebnis.benutzer.username ?? benutzer
        var konto = konten.first { $0.adresse == basis && $0.benutzer == name } ?? Konto(adresse: basis, benutzer: name)
        konto.benutzer = name
        Schluesselbund.speichere(ergebnis.schluessel, fuer: konto.id.uuidString)
        konten.removeAll { $0.id == konto.id }
        konten.append(konto)
        sichern()
        aktiviere(konto)
    }

    func aktiviere(_ konto: Konto) {
        guard let key = Schluesselbund.lies(konto.id.uuidString) else { return }
        aktiv = konto
        bibliotheken = []
        client = KavitaClient(basis: konto.adresse, schluessel: key)
        ablage.set(konto.id.uuidString, forKey: "aktivesKonto")
        Lesestandspeicher.shared.client = client
        Task { await Lesestandspeicher.shared.nachtragen() }
    }

    func abmelden(_ konto: Konto) {
        Schluesselbund.loesche(konto.id.uuidString)
        konten.removeAll { $0.id == konto.id }
        sichern()
        if aktiv?.id == konto.id {
            aktiv = nil
            client = nil
            if let n = konten.first { aktiviere(n) }
        }
    }

    private func sichern() {
        ablage.set(try? JSONEncoder().encode(konten), forKey: "konten")
    }
}

struct LeseAuftrag: Identifiable, Hashable {
    var kapitel: Int
    var reihe: Reihe?
    var id: Int { kapitel }
}
