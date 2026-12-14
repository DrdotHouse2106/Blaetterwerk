import SwiftUI

/// Vertikaler Endlos-Leser: Bilder ohne Rand und ohne Lücke untereinander, Vorladen der nächsten Bilder.
struct WebtoonLeser: View {
    let z: LeserZustand
    @State private var position: Int?

    var body: some View {
        GeometryReader { g in
            let breite = g.size.width
            let pixel = breite * UIScreen.main.scale
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(0..<z.seiten, id: \.self) { i in
                        WebtoonBild(url: z.seitenURL(i), breite: breite, hoehe: hoehe(i, breite))
                            .id(i)
                    }
                    KapitelEnde(z: z)
                        .id(z.seiten)
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $position, anchor: .top)
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
            .onTapGesture { z.leistenSichtbar.toggle() }
            .onAppear {
                position = z.startSeite
                z.vorladen(ab: z.startSeite, anzahl: 8, breite: pixel)
            }
            .onChange(of: position) { _, neu in
                guard let neu else { return }
                if neu >= z.seiten {
                    z.seiteGezeigt(z.seiten - 1, amEnde: true)
                } else {
                    z.seiteGezeigt(neu)
                    z.vorladen(ab: neu + 1, anzahl: 8, breite: pixel)
                }
            }
            .onChange(of: z.sprung) { _, ziel in
                guard let ziel else { return }
                position = ziel
                z.sprungErledigt()
            }
        }
    }

    /// Höhe auf ganze Bildschirmpixel gerundet, damit keine Haarlinien zwischen den Bildern entstehen.
    private func hoehe(_ i: Int, _ breite: CGFloat) -> CGFloat {
        let s = UIScreen.main.scale
        return (breite * z.verhaeltnis(i) * s).rounded() / s
    }
}

private struct WebtoonBild: View {
    let url: URL?
    let breite: CGFloat
    let hoehe: CGFloat
    @State private var bild: UIImage?

    /// Fehlen die Maße vom Server, gilt nach dem Laden das echte Seitenverhältnis.
    private var echteHoehe: CGFloat {
        guard let b = bild, b.size.width > 0 else { return hoehe }
        let s = UIScreen.main.scale
        return (breite * b.size.height / b.size.width * s).rounded() / s
    }

    var body: some View {
        ZStack {
            if let bild {
                Image(uiImage: bild).resizable().interpolation(.high)
            } else {
                Color.black.overlay { ProgressView().tint(.gray) }
            }
        }
        .frame(width: breite, height: echteHoehe)
        .clipped()
        .task(id: url) {
            guard let url else { return }
            let px = breite * UIScreen.main.scale
            if let b = BildLader.shared.zwischengespeichert(url, breite: px) { bild = b; return }
            bild = await BildLader.shared.bild(url, breite: px)
        }
    }
}
