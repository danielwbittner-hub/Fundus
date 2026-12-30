import SwiftUI

// MARK: - Zeichnung

/// Zeichnung einer Verbindung – EINE Funktion für die Leinwand (Bildschirmkoordinaten, scharf bei jedem Zoom) und den Export.
/// Neutrale dünne Linie mit kleinem Startpunkt und einer Pfeilspitze, deren Spitze exakt auf der Kante des Zielobjekts liegt.
/// Die Linie endet am Fuß der Spitze und die Spitze zeigt in die Richtung der letzten Kurvenstücke (nicht in die der Tangente) –
/// so schließt sie auch an enge Kurven nahtlos an.
enum VerbindungsZeichnung {
    static let pfeilLaenge: CGFloat = 9
    static let pfeilHalbbreite: CGFloat = 4.5

    /// `umrechnen` bildet Leinwand- auf Zeichenkoordinaten ab (Leinwand: · zoom + schwenk, Export: − Ursprung des Ausschnitts).
    /// `akzent`: hervorgehoben (Hover auf der Beschriftung, Endpunkt ausgewählt).
    static func zeichne(_ g: LinienGeometrie, in ctx: GraphicsContext, akzent: Bool, umrechnen: (CGPoint) -> CGPoint) {
        let p0 = umrechnen(g.p0), c1 = umrechnen(g.c1), c2 = umrechnen(g.c2), p3 = umrechnen(g.p3)
        let farbe = akzent ? Design.akzent : Design.linie
        let breite: CGFloat = akzent ? 2 : 1.5

        // Die Kurve endet dort, wo die Pfeilspitze ansetzt (Luftlinie): Kurve an diesem Parameter teilen (de Casteljau).
        var t: CGFloat = 1
        while t > 0.02, abstand(bezier(t, p0, c1, c2, p3), p3) < pfeilLaenge * 0.8 { t -= 0.01 }
        let a = mischen(p0, c1, t), b = mischen(c1, c2, t), c = mischen(c2, p3, t)
        let d = mischen(a, b, t), e = mischen(b, c, t)
        let fuss = mischen(d, e, t)

        var linie = Path()
        linie.move(to: p0)
        linie.addCurve(to: fuss, control1: a, control2: d)
        ctx.stroke(linie, with: .color(farbe), style: StrokeStyle(lineWidth: breite, lineCap: .round))
        ctx.fill(Path(ellipseIn: CGRect(x: p0.x - 2.5, y: p0.y - 2.5, width: 5, height: 5)), with: .color(farbe))

        // Spitze: abgerundete Ecken ragen eine halbe Strichbreite über die Füllung – die Spitze selbst sitzt darum 0,5 pt vor der Kante.
        let laenge = max(abstand(fuss, p3), 0.001)
        let rx = (p3.x - fuss.x) / laenge, ry = (p3.y - fuss.y) / laenge
        let spitze = CGPoint(x: p3.x - rx * 0.5, y: p3.y - ry * 0.5)
        let basis = CGPoint(x: spitze.x - rx * pfeilLaenge, y: spitze.y - ry * pfeilLaenge)
        var pfeil = Path()
        pfeil.move(to: spitze)
        pfeil.addLine(to: CGPoint(x: basis.x - ry * pfeilHalbbreite, y: basis.y + rx * pfeilHalbbreite))
        pfeil.addLine(to: CGPoint(x: basis.x + ry * pfeilHalbbreite, y: basis.y - rx * pfeilHalbbreite))
        pfeil.closeSubpath()
        ctx.fill(pfeil, with: .color(farbe))
        ctx.stroke(pfeil, with: .color(farbe), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
    }

    private static func mischen(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
    private static func abstand(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    private static func bezier(_ t: CGFloat, _ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p3: CGPoint) -> CGPoint {
        let u = 1 - t
        let f0 = u * u * u, f1 = 3 * u * u * t, f2 = 3 * u * t * t, f3 = t * t * t
        return CGPoint(x: f0 * p0.x + f1 * c1.x + f2 * c2.x + f3 * p3.x, y: f0 * p0.y + f1 * c1.y + f2 * c2.y + f3 * p3.y)
    }
}

/// Alle Verbindungen in Bildschirm-Koordinaten (nicht im skalierten Container) – Linien und Pfeilspitzen bleiben bei jedem
/// Zoom scharf und gleich groß. Hervorgehobene Verbindungen (Beschriftung überfahren, ein Endpunkt ausgewählt) liegen obenauf.
struct VerbindungenCanvas: View {
    @EnvironmentObject var app: AppModell
    let hervorgehoben: Int?

    var body: some View {
        KameraLeser { ZugLeser(zug: app.zug) {
            let z = app.zoom, sx = app.schwenk.width, sy = app.schwenk.height   // außerhalb der Canvas-Closure (Regel: `KameraLeser`)
            let versatz = app.zug.versatz
            Canvas { ctx, _ in
                for akzent in [false, true] {
                    for v in app.verbindungen {
                        let an = v.id == hervorgehoben || app.istMarkiert(v.von) || app.istMarkiert(v.nach)
                        guard an == akzent, let g = app.linienGeometrie(v, versatz: versatz) else { continue }
                        VerbindungsZeichnung.zeichne(g, in: ctx, akzent: akzent) { CGPoint(x: $0.x * z + sx, y: $0.y * z + sy) }
                    }
                }
            }
            .allowsHitTesting(false)
        } }
    }
}

/// Andock-Hilfslinien in Bildschirmkoordinaten (scharf bei jedem Zoom), im Akzent.
struct HilfslinienCanvas: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        KameraLeser { zeichnung }
    }

    private var zeichnung: some View {
        let z = app.zoom, sx = app.schwenk.width, sy = app.schwenk.height   // außerhalb der Canvas-Closure (Regel: `KameraLeser`)
        return Canvas { ctx, _ in
            for l in app.hilfslinien {
                var p = Path()
                if l.vertikal {
                    let x = l.wert * z + sx
                    p.move(to: CGPoint(x: x, y: l.von * z + sy))
                    p.addLine(to: CGPoint(x: x, y: l.bis * z + sy))
                } else {
                    let y = l.wert * z + sy
                    p.move(to: CGPoint(x: l.von * z + sx, y: y))
                    p.addLine(to: CGPoint(x: l.bis * z + sx, y: y))
                }
                ctx.stroke(p, with: .color(Design.akzent.opacity(0.9)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Beschriftung und Steuerung

/// Beschriftung einer Verbindung: kleine Kapsel. In der App Material; der Export braucht `opak` (`ImageRenderer` kann kein Material).
struct VerbindungsBeschriftung: View {
    let text: String
    var opak = false

    var body: some View {
        Text(text)
            .font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.primaer).lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 3.5)
            .background { if opak { Kapsel().fill(Design.erhoeht) } else { Kapsel().fill(.regularMaterial) } }
            .overlay(Kapsel().strokeBorder(Design.kontur, lineWidth: 1))
    }
}

/// Mittelpunkt einer Verbindung: zeigt ihre Beschriftung (ohne Text nur einen kleinen Punkt) und bietet beim Überfahren Bearbeiten
/// und Entfernen; ein Doppelklick beschriftet. Beim Überfahren färbt sich die Linie in den Akzent (`aktiv` teilt die ID mit
/// `VerbindungenCanvas`). Die Steuerung behält bis zu einem Zoom von ⅔ ihre Bildschirmgröße. Ist die Linie auf dem Bildschirm zu
/// kurz für Kapsel und Pfeilspitze, bleibt nur der Punkt; die Kapsel erscheint beim Überfahren (der Export zeigt sie immer).
struct VerbindungPunkt: View, Equatable {
    @EnvironmentObject var app: AppModell
    let v: Verbindung
    /// Der Zoom kommt von außen (`LeinwandView`): Die Mitte der Linie hängt nicht vom Schwenk ab, beim Schwenken rechnet der Punkt nicht neu.
    let zoom: Double
    /// Die Beschriftung dieser Verbindung wird gerade überfahren (kommt von außen, damit der Vergleich ohne die Bindung auskommt).
    let hover: Bool
    @Binding var aktiv: Int?
    @State private var bearbeite = false
    @State private var entwurf = ""
    @FocusState private var fokus: Bool

    nonisolated static func == (a: VerbindungPunkt, b: VerbindungPunkt) -> Bool {
        a.v == b.v && a.zoom == b.zoom && a.hover == b.hover
    }

    var body: some View {
        // Nur Beschriftungen an gezogenen Objekten hören auf den Zug.
        ZugLeser(zug: app.zugBeteiligt.contains(v.von) || app.zugBeteiligt.contains(v.nach) ? app.zug : .ruhend) { anker }
    }

    @ViewBuilder private var anker: some View {
        if let g = app.linienGeometrie(v, versatz: app.zug.versatz) {
            // 0×0-Anker: Das Overlay zentriert die Steuerung auf ihm, danach erst wandert der Anker an den Mittelpunkt.
            Color.clear.frame(width: 0, height: 0)
                .overlay { steuerung(kurz: zuKurz(g)).fixedSize().scaleEffect(min(1 / zoom, 1.5)) }
                .offset(x: g.mitte.x, y: g.mitte.y)
        }
    }

    /// Kapsel (Breite geschätzt: ~5,8 pt je Zeichen plus Rand) und Pfeilspitze passen nicht mehr auf die Luftlinie.
    private func zuKurz(_ g: LinienGeometrie) -> Bool {
        let kapsel = (5.8 * CGFloat(v.label.count) + 18) * min(1, 1.5 * zoom)
        return hypot(g.p3.x - g.p0.x, g.p3.y - g.p0.y) * zoom < kapsel + 2 * VerbindungsZeichnung.pfeilLaenge + 4
    }

    @ViewBuilder private func steuerung(kurz: Bool) -> some View {
        if bearbeite {
            TextField("Beschriftung", text: $entwurf)
                .textFieldStyle(.plain).font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.primaer)
                .frame(width: 118).focused($fokus)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Kapsel().fill(Design.erhoeht))
                .overlay(Kapsel().strokeBorder(Design.akzent, lineWidth: 1.5))
                .onSubmit(sichern)
                .onKeyPress(.escape) { bearbeite = false; return .handled }
                .onChange(of: fokus) { _, f in if !f { sichern() } }
        } else {
            HStack(spacing: 6) {
                if !v.label.isEmpty && (hover || !kurz) { VerbindungsBeschriftung(text: v.label) }
                else if !hover { punkt }
                if hover { werkzeuge }
            }
            .padding(6)   // großzügige Trefferfläche um Punkt und Kapsel
            .contentShape(Rectangle())
            .onHover { aktiv = $0 ? v.id : (aktiv == v.id ? nil : aktiv) }
            .hoverAnimation(value: hover)
            .onTapGesture(count: 2) { starte() }
            .help(v.label.isEmpty ? "Doppelklick beschriftet · ✕ entfernt"
                  : (kurz ? "„\(v.label)“ · Doppelklick bearbeitet · ✕ entfernt" : "Doppelklick bearbeitet · ✕ entfernt"))
        }
    }

    private var punkt: some View {
        Circle().fill(Design.linie).frame(width: 8, height: 8)
            .overlay(Circle().strokeBorder(Design.leinwand, lineWidth: 1.5))
    }

    private var werkzeuge: some View {
        HStack(spacing: 2) {
            IconKnopf(symbol: v.label.isEmpty ? "text.badge.plus" : "pencil",
                      titel: v.label.isEmpty ? "Beschriften" : "Beschriftung bearbeiten", groesse: .klein, aktion: starte)
            IconKnopf(symbol: "xmark", titel: "Verbindung entfernen", groesse: .klein) { app.loescheVerbindung(v.id) }
        }
        .padding(2)
        .background(Kapsel().fill(.regularMaterial))
        .overlay(Kapsel().strokeBorder(Design.kontur, lineWidth: 1))
    }

    private func starte() {
        entwurf = v.label
        bearbeite = true
        DispatchQueue.main.async { fokus = true }
    }
    private func sichern() {
        app.setzeVerbindungLabel(v.id, entwurf)
        bearbeite = false
    }
}

extension LinienGeometrie {
    /// Start und Ziel docken mittig an den einander zugewandten Kanten an, die Kontrollpunkte sind senkrecht zur Kante herausgezogen
    /// (die Pfeilspitze trifft die Kante also immer rechtwinklig). Die Achse bestimmt die größere Lücke zwischen den Rechtecken – übereinander
    /// liegende Objekte verbinden sich oben/unten statt in einer Schleife seitlich. Der HTML-Betrachter rechnet dasselbe in `geometrie()`
    /// (`viewer-template.html`); der Selbsttest „Betrachter: Verbindungsgeometrie“ hält beide gleich.
    static func zwischen(_ ra: CGRect, _ rb: CGRect) -> LinienGeometrie {
        let lueckeX = max(ra.minX, rb.minX) - min(ra.maxX, rb.maxX)
        let lueckeY = max(ra.minY, rb.minY) - min(ra.maxY, rb.maxY)
        let waagerecht = (lueckeX > 0 || lueckeY > 0) ? lueckeX >= lueckeY : abs(rb.midX - ra.midX) >= abs(rb.midY - ra.midY)
        let p0: CGPoint, p3: CGPoint, c1: CGPoint, c2: CGPoint
        if waagerecht {
            let rechts = rb.midX >= ra.midX
            p0 = CGPoint(x: rechts ? ra.maxX : ra.minX, y: ra.midY)
            p3 = CGPoint(x: rechts ? rb.minX : rb.maxX, y: rb.midY)
            let zug = max(45, abs(p3.x - p0.x) * 0.45)
            c1 = CGPoint(x: p0.x + (rechts ? zug : -zug), y: p0.y)
            c2 = CGPoint(x: p3.x + (rechts ? -zug : zug), y: p3.y)
        } else {
            let unten = rb.midY >= ra.midY
            p0 = CGPoint(x: ra.midX, y: unten ? ra.maxY : ra.minY)
            p3 = CGPoint(x: rb.midX, y: unten ? rb.minY : rb.maxY)
            let zug = max(45, abs(p3.y - p0.y) * 0.45)
            c1 = CGPoint(x: p0.x, y: p0.y + (unten ? zug : -zug))
            c2 = CGPoint(x: p3.x, y: p3.y + (unten ? -zug : zug))
        }
        let mitte = CGPoint(x: (p0.x + 3 * c1.x + 3 * c2.x + p3.x) / 8,
                            y: (p0.y + 3 * c1.y + 3 * c2.y + p3.y) / 8)
        return LinienGeometrie(p0: p0, c1: c1, c2: c2, p3: p3, mitte: mitte)
    }
}
