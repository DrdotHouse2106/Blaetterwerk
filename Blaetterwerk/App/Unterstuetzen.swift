import StoreKit
import SwiftUI

/// Freiwilliges „Danke“ per In-App-Kauf (StoreKit 2). Schaltet nichts frei, es gibt nur ein Herz.
@MainActor @Observable
final class Unterstuetzen {
    static let shared = Unterstuetzen()
    static let einmalig = ["de.drdothouse.Blaetterwerk.danke.klein",
                           "de.drdothouse.Blaetterwerk.danke.mittel",
                           "de.drdothouse.Blaetterwerk.danke.gross"]
    static let abo = "de.drdothouse.Blaetterwerk.unterstuetzer.monat"

    private let ablage = UserDefaults.standard
    private(set) var produkte: [Product] = []
    private(set) var aboAktiv = false
    private(set) var meldung: String?
    private var updates: Task<Void, Never>?

    /// Schon einmal Danke gesagt (Einmalkäufe lassen sich nicht wiederherstellen, daher lokal gemerkt).
    private(set) var dankeGesagt: Bool { didSet { ablage.set(dankeGesagt, forKey: "danke.gesagt") } }
    /// Banner erst ab diesem Zeitpunkt (erstmals eine Woche nach dem ersten Start).
    private var bannerAb: Date { didSet { ablage.set(bannerAb, forKey: "danke.bannerAb") } }

    var unterstuetzer: Bool { aboAktiv || dankeGesagt }
    var bannerZeigen: Bool { !unterstuetzer && !produkte.isEmpty && Date() > bannerAb }
    var einmalProdukte: [Product] { produkte.filter { $0.type == .consumable }.sorted { $0.price < $1.price } }
    var aboProdukt: Product? { produkte.first { $0.id == Self.abo } }

    private init() {
        dankeGesagt = ablage.bool(forKey: "danke.gesagt")
        bannerAb = ablage.object(forKey: "danke.bannerAb") as? Date ?? Date().addingTimeInterval(7 * 86_400)
        if ablage.object(forKey: "danke.bannerAb") == nil { ablage.set(bannerAb, forKey: "danke.bannerAb") }
    }

    func start() {
        updates = Task {
            for await r in StoreKit.Transaction.updates { await verarbeite(r) }
        }
        Task {
            produkte = (try? await Product.products(for: Self.einmalig + [Self.abo])) ?? []
            await aboPruefen()
        }
    }

    /// Banner geschlossen: ein halbes Jahr Ruhe.
    func bannerSchliessen() { bannerAb = Date().addingTimeInterval(180 * 86_400) }

    func kaufen(_ p: Product) async {
        meldung = nil
        do {
            switch try await p.purchase() {
            case .success(let r): await verarbeite(r)
            case .pending: meldung = String(localized: "Der Kauf wartet noch auf eine Freigabe.")
            default: break
            }
        } catch {
            meldung = error.localizedDescription
        }
    }

    func wiederherstellen() async {
        try? await AppStore.sync()
        await aboPruefen()
    }

    private func verarbeite(_ r: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let t) = r else { return }
        if t.revocationDate == nil {
            dankeGesagt = true
            bannerAb = .distantFuture
            meldung = String(localized: "Danke! Das hilft sehr.")
        }
        await t.finish()
        await aboPruefen()
    }

    private func aboPruefen() async {
        var aktiv = false
        for await r in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = r, t.productID == Self.abo, t.revocationDate == nil { aktiv = true }
        }
        aboAktiv = aktiv
    }
}

/// Abschnitt „Entwicklung unterstützen“ für Einstellungen und Banner-Blatt.
struct UnterstuetzenAbschnitt: View {
    @Bindable private var u = Unterstuetzen.shared
    @State private var aboVerwalten = false

    var body: some View {
        Section {
            if u.unterstuetzer {
                Label("Danke für deine Unterstützung!", systemImage: "heart.fill").foregroundStyle(.pink)
            }
            if u.produkte.isEmpty {
                Text("Im Moment nicht verfügbar.").foregroundStyle(.secondary)
            }
            ForEach(u.einmalProdukte) { p in
                Button { Task { await u.kaufen(p) } } label: {
                    LabeledContent(p.displayName, value: p.displayPrice)
                }
                .foregroundStyle(.primary)
            }
            if let p = u.aboProdukt {
                Button { Task { await u.kaufen(p) } } label: {
                    LabeledContent(p.displayName, value: u.aboAktiv ? String(localized: "Aktiv") : String(localized: "\(p.displayPrice)/Monat"))
                }
                .foregroundStyle(.primary)
                .disabled(u.aboAktiv)
                Button("Abos verwalten") { aboVerwalten = true }
            }
            Button("Käufe wiederherstellen") { Task { await u.wiederherstellen() } }
            if let m = u.meldung { Text(m).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Entwicklung unterstützen")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Freiwillig und ohne Gegenleistung: Es wird nichts freigeschaltet. Das monatliche Danke verlängert sich automatisch, bis du es kündigst – jederzeit unter „Abos verwalten“, spätestens 24 Stunden vor Ablauf.")
                HStack(spacing: 12) {
                    Link("Nutzungsbedingungen", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link("Datenschutz", destination: URL(string: "https://github.com/DrdotHouse2106/Blaetterwerk/blob/main/DATENSCHUTZ.md")!)
                }
            }
        }
        .manageSubscriptionsSheet(isPresented: $aboVerwalten)
    }
}

/// Dezentes Banner auf der Startseite; schließbar, danach lange Ruhe.
struct UnterstuetzenBanner: View {
    @State private var offen = false

    var body: some View {
        if Unterstuetzen.shared.bannerZeigen {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "heart").foregroundStyle(.pink)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Gefällt dir Blätterwerk?").font(.subheadline.bold())
                    Text("Mit einem kleinen Danke unterstützt du die Entwicklung.").font(.caption).foregroundStyle(.secondary)
                    Button("Ansehen") { offen = true }.font(.caption.bold())
                }
                Spacer()
                Button { Unterstuetzen.shared.bannerSchliessen() } label: {
                    Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityLabel("Schließen")
            }
            .padding(12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal)
            .sheet(isPresented: $offen) {
                NavigationStack {
                    Form { UnterstuetzenAbschnitt() }
                        .navigationTitle("Danke")
                        .toolbar { Button("Fertig") { offen = false } }
                }
            }
        }
    }
}
