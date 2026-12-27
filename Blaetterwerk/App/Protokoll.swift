import SwiftUI

/// Was die App wann lädt und wie lange es dauert, zur Fehlersuche. Bleibt auf dem Gerät, solange der Nutzer
/// „Protokoll an meinen Server senden“ nicht einschaltet. Nie hinein: Adressen, Schlüssel, Titel, Suchtexte.
final class Protokoll: @unchecked Sendable {
    static let shared = Protokoll(datei: URL.applicationSupportDirectory.appending(path: "Protokoll.txt"))
    static let grenze = 4000
    static let sendenSchluessel = "protokoll.senden"

    let datei: URL
    private let schlange = DispatchQueue(label: "protokoll", qos: .utility)
    private var zeilen: [String]
    /// Die letzten `offen` Zeilen sind noch nicht gesendet.
    private var offen = 0
    private let zeit: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    init(datei: URL) {
        self.datei = datei
        zeilen = ((try? String(contentsOf: datei, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    static func notiere(_ text: String) { shared.schreibe(text) }

    /// Fehler ohne Beschreibungstext: Der könnte eine Adresse enthalten.
    static func kurz(_ fehler: Error) -> String {
        let n = fehler as NSError
        return "\(n.domain) \(n.code)"
    }

    static func ms(seit: Date) -> String { "\(Int(Date().timeIntervalSince(seit) * 1000)) ms" }

    func schreibe(_ text: String) {
        let jetzt = Date()
        schlange.async { [self] in
            let zeile = zeit.string(from: jetzt) + " " + text.replacingOccurrences(of: "\n", with: " ")
            zeilen.append(zeile)
            offen += 1
            if zeilen.count > Self.grenze {
                zeilen.removeFirst(Self.grenze / 4)
                offen = min(offen, zeilen.count)
                try? (zeilen.joined(separator: "\n") + "\n").write(to: datei, atomically: true, encoding: .utf8)
            } else if let h = try? FileHandle(forWritingTo: datei) {
                defer { try? h.close() }
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: Data((zeile + "\n").utf8))
            } else {
                try? FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? (zeilen.joined(separator: "\n") + "\n").write(to: datei, atomically: true, encoding: .utf8)
            }
        }
    }

    /// Die nächsten ungesendeten Zeilen, älteste zuerst.
    func ungesendet(hoechstens: Int = 500) -> [String] { schlange.sync { Array(zeilen.suffix(offen).prefix(hoechstens)) } }
    func gesendet(_ anzahl: Int) { schlange.sync { offen = max(0, offen - anzahl) } }

    func leeren() {
        schlange.sync {
            zeilen = []
            offen = 0
            try? FileManager.default.removeItem(at: datei)
        }
    }

    @MainActor private static var sendet = false

    /// Schickt Ungesendetes an den eigenen Dienst, wenn eingeschaltet. Ohne Verbindung bleibt es für das nächste Mal.
    @MainActor static func senden() async {
        guard UserDefaults.standard.bool(forKey: sendenSchluessel), Mitteilungen.shared.aktiv, !sendet else { return }
        sendet = true
        let frist = UIApplication.shared.beginBackgroundTask()
        defer { sendet = false; UIApplication.shared.endBackgroundTask(frist) }
        while case let z = shared.ungesendet(), !z.isEmpty {
            guard let (_, code) = try? await Mitteilungen.shared.anfrage("blaetterwerk/protokoll", inhalt: ["zeilen": z]), code == 200 else { return }
            shared.gesendet(z.count)
        }
    }

    @MainActor static func start() {
        let i = Bundle.main.infoDictionary
        var s = utsname()
        uname(&s)
        let geraet = withUnsafeBytes(of: &s.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        notiere("Start \(i?["CFBundleShortVersionString"] ?? "?") (\(i?["CFBundleVersion"] ?? "?")) iOS \(UIDevice.current.systemVersion) \(geraet)")
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            notiere("Speicher knapp")
        }
    }
}

struct ProtokollAbschnitt: View {
    @AppStorage(Protokoll.sendenSchluessel) private var senden = false
    @State private var geleert = false

    var body: some View {
        Section {
            if Mitteilungen.shared.aktiv {
                Toggle("Protokoll an meinen Server senden", isOn: $senden)
                    .onChange(of: senden) { _, an in if an { Task { await Protokoll.senden() } } }
            }
            ShareLink(item: Protokoll.shared.datei) { Label("Protokoll teilen", systemImage: "square.and.arrow.up") }
            Button(geleert ? "Protokoll geleert" : "Protokoll leeren", systemImage: "trash") { Protokoll.shared.leeren(); geleert = true }
                .disabled(geleert)
        } header: {
            Text("Fehlersuche")
        } footer: {
            Text("Die App merkt sich, was sie wann geladen hat, wie lange es dauerte und welche Fehler auftraten. Adressen, Schlüssel, Titel und Suchtexte stehen nicht darin.")
        }
    }
}
