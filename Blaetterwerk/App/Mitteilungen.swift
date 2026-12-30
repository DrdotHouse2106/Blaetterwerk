import SwiftUI
import UserNotifications
import CryptoKit

/// Mitteilungen über neue Ausgaben über einen eigenen Mitteilungsdienst (im Heimnetz). Das Gerät meldet sich dort
/// einmal mit seinem Kavita-Auth-Key an und bekommt ein Gerätegeheimnis; danach genügt das Geheimnis.
/// Der Kavita-Schlüssel geht nur beim Einschalten, bei neuer Adresse oder anderem Konto übers Netz.
@MainActor @Observable
final class Mitteilungen {
    static let shared = Mitteilungen()
    private let ablage = UserDefaults.standard

    var adresse: String { didSet { ablage.set(adresse, forKey: "lesefinder.adresse") } }
    private(set) var aktiv: Bool { didSet { ablage.set(aktiv, forKey: "mitteilungen.aktiv") } }
    private(set) var status = ""
    /// Der Dienst läuft im Heimnetz meist ohne TLS: ohne Angabe also http, nicht https wie bei Kavita.
    var dienst: URL? {
        let t = adresse.trimmingCharacters(in: .whitespacesAndNewlines)
        return KavitaClient.adresse(aus: t.contains("://") ? t : "http://" + t)
    }
    /// Von einer angetippten Mitteilung: dieses Kapitel öffnen (privat: erst entsperren).
    var offenesKapitel: Int?
    var offenPrivat = false
    var offenBibliothek: Int?
    private var token: String?
    /// Nächste Anmeldung darf den Kavita-Schlüssel senden (Einschalten durch den Nutzer).
    private var einschalten = false

    private init() {
        adresse = ablage.string(forKey: "lesefinder.adresse") ?? ""
        aktiv = ablage.bool(forKey: "mitteilungen.aktiv")
    }

    /// Gesetzt, sobald die Ausnahme für Installationen von vor 0.5 nicht mehr gilt (BW-4).
    nonisolated private static let uebernommenName = "mitteilungen.uebernommen"
    private static let geheimnisName = "mitteilungen.geheimnis"
    private var geheimnis: String? {
        get { Schluesselbund.lies(Self.geheimnisName) }
        set {
            if let newValue { Schluesselbund.speichere(newValue, fuer: Self.geheimnisName) } else { Schluesselbund.loesche(Self.geheimnisName) }
        }
    }

    /// Beim Start: Token neu holen (Apple empfiehlt das bei jedem Start).
    func start() {
        if aktiv { UIApplication.shared.registerForRemoteNotifications() }
    }

    func setzeAktiv(_ an: Bool) async {
        if an {
            guard dienst != nil else { status = String(localized: "Bitte zuerst die Adresse des Mitteilungsdienstes eintragen."); return }
            let erlaubt = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            guard erlaubt else {
                status = String(localized: "Mitteilungen sind in den iOS-Einstellungen für Blätterwerk ausgeschaltet.")
                return
            }
            aktiv = true
            einschalten = true
            status = String(localized: "Gerät wird angemeldet …")
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            await abmelden()
            aktiv = false
            status = ""
        }
    }

    func tokenErhalten(_ daten: Data) async {
        token = daten.map { String(format: "%02x", $0) }.joined()
        await anmelden()
    }

    func fehler(_ text: String) { status = text }

    /// Meldet das Gerät an, wenn sich etwas geändert hat. `schluesselErlaubt`: Der Nutzer hat gerade das Konto
    /// gewechselt oder die Adresse bestätigt, der Kavita-Schlüssel darf mit.
    func anmelden(schluesselErlaubt: Bool = false) async {
        guard aktiv, let token, let c = Lesestandspeicher.shared.client, let basis = dienst else { return }
        let privat = (ablage.array(forKey: "privat") as? [Int] ?? []).sorted()
        let konto = basis.absoluteString + "|" + c.basis.absoluteString + "|"
            + SHA256.hash(data: Data(c.schluessel.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let stand = "\(konto)|\(token)|\(privat)"
        let alterStand = ablage.string(forKey: "mitteilungen.stand")
        if stand == alterStand {
            ablage.set(true, forKey: Self.uebernommenName)
            status = String(localized: "Angemeldet als \(ablage.string(forKey: "mitteilungen.benutzer") ?? "?") – neue Ausgaben von Reihen, denen du folgst, werden gemeldet.")
            return
        }
        let geheimnis = self.geheimnis
        guard let mitSchluessel = Self.schluesselEntscheidung(
            geheimnisDa: geheimnis != nil,
            kontoGleich: ablage.string(forKey: "mitteilungen.konto") == konto,
            zugestimmt: schluesselErlaubt || einschalten,
            altinstallation: alterStand == nil && !ablage.bool(forKey: Self.uebernommenName)) else {
            status = String(localized: "Bitte „Neue Ausgaben melden“ aus- und wieder einschalten, um das Gerät neu anzumelden.")
            return
        }
        einschalten = false
        // Die Ausnahme für Altinstallationen gilt genau einmal, auch wenn diese Anmeldung scheitert
        if mitSchluessel { ablage.set(true, forKey: Self.uebernommenName) }
        var a = URLRequest(url: basis.appending(path: "blaetterwerk/geraet"))
        a.httpMethod = "POST"
        a.timeoutInterval = 15
        a.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if mitSchluessel { a.setValue(c.schluessel, forHTTPHeaderField: "x-api-key") }
        if let geheimnis { a.setValue(geheimnis, forHTTPHeaderField: "x-geraet") }
        // Private Bibliotheken mitschicken: dafür meldet der Dienst nur neutral, ohne Titel
        a.httpBody = try? JSONSerialization.data(withJSONObject: ["token": token, "privat": privat] as [String: Any])
        do {
            let (d, antwort) = try await URLSession.shared.data(for: a)
            let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            if code == 200 {
                if let neu = json?["geheimnis"] as? String { self.geheimnis = neu }
                let benutzer = json?["benutzer"] as? String ?? "?"
                ablage.set(stand, forKey: "mitteilungen.stand")
                ablage.set(konto, forKey: "mitteilungen.konto")
                ablage.set(benutzer, forKey: "mitteilungen.benutzer")
                status = String(localized: "Angemeldet als \(benutzer) – neue Ausgaben von Reihen, denen du folgst, werden gemeldet.")
            } else {
                if !mitSchluessel && code == 401 { vergessen() }
                status = String(localized: "Mitteilungsdienst: \(json?["fehler"] as? String ?? "Fehler \(code)")")
            }
        } catch {
            status = String(localized: "Mitteilungsdienst unter \(basis.absoluteString) nicht erreichbar (\(error.localizedDescription)). Im Heimnetz erneut einschalten.")
        }
    }

    /// Darf die Anmeldung den Kavita-Schlüssel senden? `true`: mit Schlüssel, `false`: nur mit Gerätegeheimnis,
    /// `nil`: Schlüssel wäre nötig, aber der Nutzer hat nicht zugestimmt (z. B. fremdes Netz mit gleicher Adresse,
    /// oder ein fremdes Gerät dort hat mit 401 das Geheimnis verwerfen lassen). Ohne Zustimmung geht der
    /// Schlüssel nur einmal raus: bei der ersten Anmeldung einer Installation von vor 0.5 (BW-4).
    nonisolated static func schluesselEntscheidung(geheimnisDa: Bool, kontoGleich: Bool, zugestimmt: Bool,
                                                   altinstallation: Bool) -> Bool? {
        let noetig = !geheimnisDa || !kontoGleich
        guard noetig else { return false }
        return zugestimmt || altinstallation ? true : nil
    }

    /// Wunschliste mit dem Dienst abgleichen, nur mit dem Gerätegeheimnis (nie mit dem Kavita-Schlüssel).
    /// Liefert den Stand der eigenen Wünsche.
    func sendeWuensche(hinzu: [[String: Any]], weg: [Int]) async throws -> [Int: String] {
        guard aktiv, let geheimnis, let basis = dienst else { throw URLError(.userAuthenticationRequired) }
        var a = URLRequest(url: basis.appending(path: "blaetterwerk/wuensche"))
        a.httpMethod = "POST"
        a.timeoutInterval = 15
        a.setValue("application/json", forHTTPHeaderField: "Content-Type")
        a.setValue(geheimnis, forHTTPHeaderField: "x-geraet")
        a.httpBody = try JSONSerialization.data(withJSONObject: ["hinzu": hinzu, "weg": weg] as [String: Any])
        let (d, antwort) = try await URLSession.shared.data(for: a)
        guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        struct Antwort: Decodable {
            struct Wunsch: Decodable { let id: Int; let status: String }
            let wuensche: [Wunsch]
        }
        let liste = try JSONDecoder().decode(Antwort.self, from: d).wuensche
        return Dictionary(liste.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
    }

    /// Weitere Anfragen an den Dienst, ebenfalls nur mit dem Gerätegeheimnis. Mit `inhalt` als POST. Liefert Antwort und Status.
    func anfrage(_ pfad: String, suche: String? = nil, inhalt: [String: Any]? = nil, frist: TimeInterval = 15) async throws -> (Data, Int) {
        guard aktiv, let geheimnis, let basis = dienst else { throw URLError(.userAuthenticationRequired) }
        var url = basis.appending(path: pfad)
        if let suche { url.append(queryItems: [URLQueryItem(name: "q", value: suche)]) }
        var a = URLRequest(url: url)
        a.timeoutInterval = frist
        a.cachePolicy = .reloadIgnoringLocalCacheData
        a.setValue(geheimnis, forHTTPHeaderField: "x-geraet")
        if let inhalt {
            a.httpMethod = "POST"
            a.setValue("application/json", forHTTPHeaderField: "Content-Type")
            a.httpBody = try JSONSerialization.data(withJSONObject: inhalt)
        }
        let (d, antwort) = try await URLSession.shared.data(for: a)
        return (d, (antwort as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Titelbild auf dem Dienst. Nur Pfade: So kann eine Antwort die App nicht zu fremden Adressen schicken.
    func bildAdresse(_ pfad: String) -> URL? {
        guard pfad.hasPrefix("/"), !pfad.hasPrefix("//") else { return nil }
        return dienst?.appending(path: String(pfad.dropFirst()))
    }

    private func vergessen() {
        geheimnis = nil
        Self.standVergessen(ablage)
    }

    /// Ohne den Merker gälte ein Gerät aus 0.5 nach einem 401 wieder als Altinstallation und schickte den Schlüssel.
    nonisolated static func standVergessen(_ ablage: UserDefaults) {
        ablage.set(true, forKey: uebernommenName)
        for k in ["mitteilungen.stand", "mitteilungen.konto", "mitteilungen.benutzer"] { ablage.removeObject(forKey: k) }
    }

    private func abmelden() async {
        defer { vergessen() }
        guard let token, let basis = dienst else { return }
        var a = URLRequest(url: basis.appending(path: "blaetterwerk/geraet/abmelden"))
        a.httpMethod = "POST"
        a.timeoutInterval = 10
        a.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let geheimnis {
            a.setValue(geheimnis, forHTTPHeaderField: "x-geraet")
        } else if let c = Lesestandspeicher.shared.client {
            a.setValue(c.schluessel, forHTTPHeaderField: "x-api-key")
        }
        a.httpBody = try? JSONEncoder().encode(["token": token])
        _ = try? await URLSession.shared.data(for: a)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in
            Protokoll.start()
            Mitteilungen.shared.start()
            Unterstuetzen.shared.start()
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in await Mitteilungen.shared.tokenErhalten(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        let text = error.localizedDescription
        Task { @MainActor in Mitteilungen.shared.fehler(text) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let kapitel = (info["kapitel"] as? NSNumber)?.intValue
        let privat = (info["privat"] as? Bool) ?? false
        let bibliothek = (info["bibliothek"] as? NSNumber)?.intValue
        await MainActor.run {
            Mitteilungen.shared.offenPrivat = privat
            Mitteilungen.shared.offenBibliothek = bibliothek
            Mitteilungen.shared.offenesKapitel = kapitel
        }
    }
}
