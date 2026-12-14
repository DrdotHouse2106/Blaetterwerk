import SwiftUI
import UIKit

/// Seitenweises Blättern (Manga rechts→links, Comic links→rechts). Im Querformat Doppelseiten.
/// Tippen links/rechts blättert, Tippen in der Mitte zeigt die Leisten, Doppeltippen zoomt.
struct SeitenLeser: View {
    let z: LeserZustand
    @AppStorage("doppelseiten") private var doppelseiten = true
    @State private var blatt: Int?

    private var rtl: Bool { z.modus == .rechtsNachLinks }

    var body: some View {
        GeometryReader { g in
            let quer = g.size.width > g.size.height
            let blaetter = Self.blaetter(seiten: z.seiten, doppelt: quer && doppelseiten, breit: z.istBreit)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(blaetter.indices, id: \.self) { i in
                        BlattAnsicht(seiten: blaetter[i], z: z, groesse: g.size, rtl: rtl) { punkt in
                            tippen(punkt, breite: g.size.width, anzahl: blaetter.count)
                        }
                        .frame(width: g.size.width, height: g.size.height)
                        .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $blatt)
            .scrollIndicators(.hidden)
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
            .onAppear { blatt = Self.blattIndex(fuer: z.startSeite, in: blaetter) }
            .onChange(of: quer) { _, _ in
                let neu = Self.blaetter(seiten: z.seiten, doppelt: quer && doppelseiten, breit: z.istBreit)
                blatt = Self.blattIndex(fuer: z.seite, in: neu)
            }
            .onChange(of: blatt) { _, neu in
                guard let neu, neu < blaetter.count else { return }
                let s = blaetter[neu].max() ?? 0
                z.seiteGezeigt(s, amEnde: neu == blaetter.count - 1)
                z.vorladen(ab: s + 1, anzahl: 4, breite: g.size.width * UIScreen.main.scale)
            }
            .onChange(of: z.sprung) { _, ziel in
                guard let ziel else { return }
                blatt = Self.blattIndex(fuer: ziel, in: blaetter)
                z.sprungErledigt()
            }
        }
        .ignoresSafeArea()
    }

    private func tippen(_ punkt: CGPoint, breite: CGFloat, anzahl: Int) {
        let drittel = breite / 3
        guard punkt.x < drittel || punkt.x > breite - drittel else {
            z.leistenSichtbar.toggle(); return
        }
        var vor = punkt.x > breite - drittel
        if rtl { vor.toggle() }
        let aktuell = blatt ?? 0
        let ziel = min(max(0, aktuell + (vor ? 1 : -1)), anzahl - 1)
        withAnimation(.easeInOut(duration: 0.25)) { blatt = ziel }
    }

    /// Fasst Seiten zu Blättern zusammen: Cover einzeln, danach Paare, breite Seiten einzeln.
    static func blaetter(seiten: Int, doppelt: Bool, breit: (Int) -> Bool) -> [[Int]] {
        guard doppelt else { return (0..<seiten).map { [$0] } }
        var ergebnis: [[Int]] = []
        var i = 0
        while i < seiten {
            if i == 0 || breit(i) || i + 1 >= seiten || breit(i + 1) {
                ergebnis.append([i]); i += 1
            } else {
                ergebnis.append([i, i + 1]); i += 2
            }
        }
        return ergebnis
    }

    static func blattIndex(fuer seite: Int, in blaetter: [[Int]]) -> Int {
        blaetter.firstIndex { $0.contains(seite) } ?? 0
    }
}

private struct BlattAnsicht: View {
    let seiten: [Int]
    let z: LeserZustand
    let groesse: CGSize
    let rtl: Bool
    let tippen: (CGPoint) -> Void

    var body: some View {
        let breite = groesse.width / CGFloat(seiten.count)
        ZoomBereich(tippen: tippen) {
            // In RTL liegt die erste Seite rechts – genau so liest man Manga-Doppelseiten.
            HStack(spacing: 0) {
                ForEach(seiten, id: \.self) { s in
                    NetzBild(url: z.seitenURL(s), breite: breite, fuellen: false)
                        .frame(width: breite, height: groesse.height,
                               alignment: seiten.count == 1 ? .center : (s == seiten.first ? .trailing : .leading))
                }
            }
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
            .frame(width: groesse.width, height: groesse.height)
            .background(Color.black)
        }
    }
}

/// UIScrollView mit Zoom (Pinch und Doppeltippen) um beliebige SwiftUI-Inhalte.
struct ZoomBereich<Inhalt: View>: UIViewRepresentable {
    var tippen: (CGPoint) -> Void
    @ViewBuilder var inhalt: () -> Inhalt

    func makeCoordinator() -> Koordinator { Koordinator(host: UIHostingController(rootView: inhalt())) }

    func makeUIView(context: Context) -> ZoomScrollView {
        let s = ZoomScrollView()
        s.delegate = context.coordinator
        s.minimumZoomScale = 1
        s.maximumZoomScale = 4
        s.showsHorizontalScrollIndicator = false
        s.showsVerticalScrollIndicator = false
        s.contentInsetAdjustmentBehavior = .never
        s.bouncesZoom = true
        s.backgroundColor = .black
        let v = context.coordinator.host.view!
        v.backgroundColor = .clear
        context.coordinator.host.safeAreaRegions = []
        s.innen = v
        s.addSubview(v)

        let doppel = UITapGestureRecognizer(target: context.coordinator, action: #selector(Koordinator.doppeltippen(_:)))
        doppel.numberOfTapsRequired = 2
        s.addGestureRecognizer(doppel)
        let einfach = UITapGestureRecognizer(target: context.coordinator, action: #selector(Koordinator.einfachtippen(_:)))
        einfach.require(toFail: doppel)
        s.addGestureRecognizer(einfach)
        return s
    }

    func updateUIView(_ s: ZoomScrollView, context: Context) {
        context.coordinator.host.rootView = inhalt()
        context.coordinator.tippen = tippen
        s.setNeedsLayout()
    }

    final class Koordinator: NSObject, UIScrollViewDelegate {
        let host: UIHostingController<Inhalt>
        var tippen: (CGPoint) -> Void = { _ in }
        init(host: UIHostingController<Inhalt>) { self.host = host }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { host.view }

        @objc func doppeltippen(_ g: UITapGestureRecognizer) {
            guard let s = g.view as? UIScrollView else { return }
            if s.zoomScale > 1 {
                s.setZoomScale(1, animated: true)
            } else {
                let p = g.location(in: host.view)
                let w = s.bounds.width / 2.5, h = s.bounds.height / 2.5
                s.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
            }
        }

        @objc func einfachtippen(_ g: UITapGestureRecognizer) {
            guard let s = g.view as? UIScrollView else { return }
            // Bei Zoom nur Leisten umschalten (Mitte), nicht blättern
            let p = g.location(in: s)
            if s.zoomScale > 1.01 {
                tippen(CGPoint(x: s.bounds.width / 2, y: p.y))
            } else {
                tippen(p)
            }
        }
    }
}

final class ZoomScrollView: UIScrollView {
    weak var innen: UIView?
    override func layoutSubviews() {
        super.layoutSubviews()
        if zoomScale <= 1.001, let innen, innen.frame.size != bounds.size {
            innen.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }
    }
}
