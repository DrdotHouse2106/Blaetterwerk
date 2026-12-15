import SwiftUI
import UserNotifications

/// Mitteilungen über neue Ausgaben. Abonniert wird im Lesefinder; dort meldet sich das Gerät
/// mit seinem Kavita-Auth-Key an, der Lesefinder schickt dann Apple-Push an diese App.
@MainActor @Observable
final class Mitteilungen {
    static let shared = Mitteilungen()
    private let ablage = UserDefaults.standard

    var adresse: String { didSet { ablage.set(adresse, forKey: "lesefinder.adresse") } }
    private(set) var aktiv: Bool { didSet { ablage.set(aktiv, forKey: "mitteilungen.aktiv") } }
    private(set) var status = ""
    /// Lesefinder läuft im Heimnetz ohne TLS: ohne Angabe also http, nicht https wie bei Kavita.
    var lesefinder: URL? {
        let t = adresse.trimmingCharacters(in: .whitespacesAndNewlines)
        return KavitaClient.adresse(aus: t.contains("://") ? t : "http://" + t)
    }
    /// Von einer angetippten Mitteilung: dieses Kapitel öffnen (privat: erst entsperren).
    var offenesKapitel: Int?
    var offenPrivat = false
    private var token: String?

    private init() {
        adresse = ablage.string(forKey: "lesefinder.adresse") ?? ""
        aktiv = ablage.bool(forKey: "mitteilungen.aktiv")
    }

    /// Beim Start: Token neu holen (Apple empfiehlt das bei jedem Start).
    func start() {
        if aktiv { UIApplication.shared.registerForRemoteNotifications() }
    }

    func setzeAktiv(_ an: Bool) async {
        if an {
            guard lesefinder != nil else { status = String(localized: "Bitte zuerst die Adresse des Lesefinders eintragen."); return }
            let erlaubt = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            guard erlaubt else {
                status = String(localized: "Mitteilungen sind in den iOS-Einstellungen für Blätterwerk ausgeschaltet.")
                return
            }
            aktiv = true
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

    func anmelden() async {
        guard aktiv, let token, let c = Lesestandspeicher.shared.client,
              let basis = lesefinder else { return }
        var a = URLRequest(url: basis.appending(path: "blaetterwerk/geraet"))
        a.httpMethod = "POST"
        a.timeoutInterval = 15
        a.setValue("application/json", forHTTPHeaderField: "Content-Type")
        a.setValue(c.schluessel, forHTTPHeaderField: "x-api-key")
        // Private Bibliotheken mitschicken: dafür meldet der Lesefinder nur neutral, ohne Titel
        let privat = UserDefaults.standard.array(forKey: "privat") as? [Int] ?? []
        a.httpBody = try? JSONSerialization.data(withJSONObject: ["token": token, "privat": privat] as [String: Any])
        do {
            let (d, antwort) = try await URLSession.shared.data(for: a)
            let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            if code == 200 {
                status = String(localized: "Angemeldet als \(json?["benutzer"] as? String ?? "?") – neue Ausgaben abonnierter Reihen werden gemeldet.")
            } else {
                status = String(localized: "Lesefinder: \(json?["fehler"] as? String ?? "Fehler \(code)")")
            }
        } catch {
            status = String(localized: "Lesefinder unter \(basis.absoluteString) nicht erreichbar (\(error.localizedDescription)). Im Heimnetz erneut einschalten.")
        }
    }

    private func abmelden() async {
        guard let token, let c = Lesestandspeicher.shared.client, let basis = lesefinder else { return }
        var a = URLRequest(url: basis.appending(path: "blaetterwerk/geraet/abmelden"))
        a.httpMethod = "POST"
        a.timeoutInterval = 10
        a.setValue("application/json", forHTTPHeaderField: "Content-Type")
        a.setValue(c.schluessel, forHTTPHeaderField: "x-api-key")
        a.httpBody = try? JSONEncoder().encode(["token": token])
        _ = try? await URLSession.shared.data(for: a)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in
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
        await MainActor.run {
            Mitteilungen.shared.offenPrivat = privat
            Mitteilungen.shared.offenesKapitel = kapitel
        }
    }
}
