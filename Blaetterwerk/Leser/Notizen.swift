import SwiftUI
import PDFKit
import CryptoKit

/// Eine Eintragung im PDF (z. B. Kreuzworträtsel, Sudoku). Koordinaten in Seitenpunkten.
struct Notiz: Codable, Identifiable {
    enum Art: String, Codable { case strich, text }
    var id = UUID()
    var art: Art
    var seite: Int
    var punkte: [CGPoint] = []
    var text = ""
    var mitte: CGPoint = .zero
    var groesse: CGFloat = 14
    var breite: CGFloat = 1.5
    var farbe: String

    /// Rechteck eines Textes auf der Seite.
    var textRahmen: CGRect {
        let w = max(groesse * 1.4, groesse * 0.75 * CGFloat(text.count) + groesse * 0.6)
        let h = groesse * 1.45
        return CGRect(x: mitte.x - w / 2, y: mitte.y - h / 2, width: w, height: h)
    }
}

/// Schreiben, Radieren und Tippen auf PDF-Seiten. Gespeichert wird lokal je Heft.
@MainActor @Observable
final class NotizSteuerung {
    enum Werkzeug { case aus, stift, radierer, text }
    struct TextZiel: Identifiable { var id = UUID(); var seite: Int; var mitte: CGPoint; var notiz: UUID?; var groesse: CGFloat }

    static let farben = ["#1c1c1e", "#1f5bd6", "#d12f2f"]

    var werkzeug: Werkzeug = .aus
    var farbe = farben[0]
    var textZiel: TextZiel?
    var textEingabe = ""
    private(set) var notizen: [Notiz] = []

    @ObservationIgnored weak var pdf: PDFView?
    @ObservationIgnored private var annotationen: [UUID: PDFAnnotation] = [:]
    @ObservationIgnored private let datei: URL

    init(server: String, kapitel: Int) {
        let name = SHA256.hash(data: Data("\(server)#\(kapitel)".utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        datei = URL.applicationSupportDirectory.appending(path: "Notizen").appending(path: "\(name).json")
        if let d = try? Data(contentsOf: datei), let n = try? JSONDecoder().decode([Notiz].self, from: d) { notizen = n }
    }

    var aktiv: Bool { werkzeug != .aus }

    func verbinde(_ v: PDFView) {
        guard pdf !== v else { return }
        pdf = v
        annotationen = [:]
        notizen.forEach(zeige)
    }

    // MARK: Bearbeiten

    /// Fertiger Strich in Ansichtskoordinaten des PDFView.
    func strich(_ ansicht: [CGPoint]) {
        guard let v = pdf, let erster = ansicht.first, let seite = v.page(for: erster, nearest: true),
              let doc = v.document else { return }
        let punkte = ansicht.map { v.convert($0, to: seite) }
        hinzufuegen(Notiz(art: .strich, seite: doc.index(for: seite), punkte: punkte,
                          breite: 2.2 / max(v.scaleFactor, 0.01), farbe: farbe))
    }

    func radieren(_ ansicht: CGPoint) {
        guard let v = pdf, let seite = v.page(for: ansicht, nearest: true), let doc = v.document else { return }
        let p = v.convert(ansicht, to: seite)
        let nr = doc.index(for: seite)
        let radius = 14 / max(v.scaleFactor, 0.01)
        let treffer = notizen.filter { n in
            guard n.seite == nr else { return false }
            switch n.art {
            case .text: return n.textRahmen.insetBy(dx: -radius / 2, dy: -radius / 2).contains(p)
            case .strich: return n.punkte.contains { hypot($0.x - p.x, $0.y - p.y) < radius }
            }
        }
        treffer.forEach { entferne($0.id) }
        if !treffer.isEmpty { sichern() }
    }

    /// Tippen im Modus Tastatur: vorhandenen Text bearbeiten oder neuen anlegen.
    func getippt(_ ansicht: CGPoint) {
        guard let v = pdf, let seite = v.page(for: ansicht, nearest: true), let doc = v.document else { return }
        let p = v.convert(ansicht, to: seite)
        let nr = doc.index(for: seite)
        if let n = notizen.last(where: { $0.art == .text && $0.seite == nr && $0.textRahmen.contains(p) }) {
            textEingabe = n.text
            textZiel = TextZiel(seite: nr, mitte: n.mitte, notiz: n.id, groesse: n.groesse)
        } else {
            textEingabe = ""
            textZiel = TextZiel(seite: nr, mitte: p, notiz: nil, groesse: 20 / max(v.scaleFactor, 0.01))
        }
    }

    func textUebernehmen() {
        guard let z = textZiel else { return }
        textZiel = nil
        let text = textEingabe.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = z.notiz { entferne(id) }
        if !text.isEmpty {
            hinzufuegen(Notiz(art: .text, seite: z.seite, text: text, mitte: z.mitte, groesse: z.groesse, farbe: farbe))
        } else {
            sichern()
        }
    }

    func rueckgaengig() {
        guard let letzte = notizen.last else { return }
        entferne(letzte.id)
        sichern()
    }

    private func hinzufuegen(_ n: Notiz) {
        notizen.append(n)
        zeige(n)
        sichern()
    }

    private func entferne(_ id: UUID) {
        if let a = annotationen.removeValue(forKey: id) { a.page?.removeAnnotation(a) }
        notizen.removeAll { $0.id == id }
    }

    // MARK: Anzeige und Speicher

    private func zeige(_ n: Notiz) {
        guard let seite = pdf?.document?.page(at: n.seite) else { return }
        let a: PDFAnnotation
        let rand = PDFBorder()
        switch n.art {
        case .strich:
            let b = seite.bounds(for: .mediaBox)
            a = PDFAnnotation(bounds: b, forType: .ink, withProperties: nil)
            let pfad = UIBezierPath()
            for (i, p) in n.punkte.enumerated() {
                let q = CGPoint(x: p.x - b.minX, y: p.y - b.minY)
                if i == 0 { pfad.move(to: q) } else { pfad.addLine(to: q) }
            }
            if n.punkte.count == 1 { pfad.addLine(to: CGPoint(x: n.punkte[0].x - b.minX + 0.1, y: n.punkte[0].y - b.minY)) }
            pfad.lineCapStyle = .round
            pfad.lineJoinStyle = .round
            rand.lineWidth = n.breite
            a.add(pfad)
            a.color = UIColor(Color(hex: n.farbe))
        case .text:
            a = PDFAnnotation(bounds: n.textRahmen, forType: .freeText, withProperties: nil)
            a.contents = n.text
            a.font = UIFont.systemFont(ofSize: n.groesse, weight: .medium)
            a.fontColor = UIColor(Color(hex: n.farbe))
            a.color = .clear
            a.alignment = .center
            rand.lineWidth = 0
        }
        a.border = rand
        a.shouldDisplay = true
        seite.addAnnotation(a)
        annotationen[n.id] = a
    }

    private func sichern() {
        try? FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(notizen).write(to: datei, options: .atomic)
    }
}

/// Durchsichtige Fläche über dem PDF. Fängt im Schreibmodus alle Berührungen ab.
final class ZeichenFlaeche: UIView {
    weak var steuerung: NotizSteuerung?
    private var punkte: [CGPoint] = []
    private var start: CGPoint = .zero
    private let spur = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false
        spur.fillColor = nil
        spur.lineCap = .round
        spur.lineJoin = .round
        spur.lineWidth = 2.2
        layer.addSublayer(spur)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let p = t.first?.location(in: self), let s = steuerung else { return }
        start = p
        punkte = [p]
        spur.strokeColor = UIColor(Color(hex: s.farbe)).cgColor
        if s.werkzeug == .radierer { s.radieren(umgerechnet(p)) }
    }

    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let touch = t.first, let s = steuerung else { return }
        let neu = (e?.coalescedTouches(for: touch) ?? [touch]).map { $0.location(in: self) }
        switch s.werkzeug {
        case .stift:
            punkte += neu
            let pfad = UIBezierPath()
            pfad.move(to: punkte[0])
            punkte.dropFirst().forEach { pfad.addLine(to: $0) }
            spur.path = pfad.cgPath
        case .radierer:
            neu.forEach { s.radieren(umgerechnet($0)) }
        default: break
        }
    }

    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) {
        guard let s = steuerung, let p = t.first?.location(in: self) else { return }
        switch s.werkzeug {
        case .stift: s.strich(punkte.map(umgerechnet))
        case .text: if hypot(p.x - start.x, p.y - start.y) < 12 { s.getippt(umgerechnet(p)) }
        default: break
        }
        punkte = []
        spur.path = nil
    }

    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) {
        punkte = []
        spur.path = nil
    }

    private func umgerechnet(_ p: CGPoint) -> CGPoint {
        guard let pdf = steuerung?.pdf else { return p }
        return convert(p, to: pdf)
    }
}

/// Werkzeugleiste unten im PDF-Leser.
struct NotizLeiste: View {
    @Bindable var n: NotizSteuerung

    var body: some View {
        HStack(spacing: 18) {
            knopf("pencil.tip", .stift, "Stift")
            knopf("eraser", .radierer, "Radierer")
            knopf("keyboard", .text, "Tastatur")
            Divider().frame(height: 24)
            ForEach(NotizSteuerung.farben, id: \.self) { f in
                Circle().fill(Color(hex: f)).frame(width: 22, height: 22)
                    .overlay(Circle().stroke(.white, lineWidth: n.farbe == f ? 2.5 : 0))
                    .onTapGesture { n.farbe = f }
            }
            Divider().frame(height: 24)
            Button { n.rueckgaengig() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(n.notizen.isEmpty)
                .accessibilityLabel("Rückgängig")
            Button { n.werkzeug = .aus } label: { Image(systemName: "checkmark.circle.fill") }
                .accessibilityLabel("Fertig")
        }
        .font(.title3)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
    }

    private func knopf(_ symbol: String, _ w: NotizSteuerung.Werkzeug, _ name: LocalizedStringKey) -> some View {
        Button { n.werkzeug = w } label: {
            Image(systemName: symbol)
                .padding(6)
                .background(n.werkzeug == w ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: Circle())
        }
        .accessibilityLabel(Text(name))
    }
}
