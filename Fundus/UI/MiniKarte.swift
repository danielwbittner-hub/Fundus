import SwiftUI

/// Mini-Karte unten rechts: Überblick über alle Objekte der Leinwand mit dem
/// aktuell sichtbaren Ausschnitt. Klick/Ziehen schwenkt die Kamera.
/// Die Größe ist fest (`Chrome.miniBreite × Chrome.miniHoehe`), damit sie nie mit Dock oder Toast kollidiert.
struct MiniKarte: View {
    @EnvironmentObject var app: AppModell

    /// Der aktuell sichtbare Ausschnitt in Leinwand-Koordinaten
    /// (Bildschirm → Leinwand: (Bildschirm − Schwenk) / Zoom).
    private var sichtRechteck: CGRect? {
        let g = app.leinwandGroesse
        let z = app.zoom
        guard g.width > 1, g.height > 1, z > 0 else { return nil }
        return CGRect(x: -app.schwenk.width / z, y: -app.schwenk.height / z,
                      width: g.width / z, height: g.height / z)
    }

    /// Bezugsrechteck der Mini-Karte: Objekte UND sichtbarer Ausschnitt zusammen,
    /// damit das Sichtfenster immer sichtbar und richtig eingeordnet bleibt
    /// (sonst ragt es beim Hineinzoomen aus dem Objekt-Rechteck heraus).
    private var bezug: CGRect? {
        switch (app.inhaltRechteck(), sichtRechteck) {
        case let (objekte?, sicht?): return objekte.union(sicht).insetBy(dx: -24, dy: -24)
        case let (objekte?, nil):    return objekte.insetBy(dx: -40, dy: -40)
        case let (nil, sicht?):      return sicht.insetBy(dx: -24, dy: -24)
        default:                     return nil
        }
    }

    var body: some View {
        KameraLeser { inhalt }   // der Bezug (Objekte plus Ausschnitt) folgt der Kamera
    }

    @ViewBuilder private var inhalt: some View {
        if app.inhaltRechteck() == nil {
            EmptyView()   // nichts zu überblicken: die Karte zeigte sonst nur ihr eigenes Sichtfenster in einem leeren Feld
        } else if app.zeigeMiniKarte, let bezug, bezug.width > 1, bezug.height > 1 {
            let s = min(Chrome.miniFeldBreite / bezug.width, Chrome.miniFeldHoehe / bezug.height)
            karte(inhalt: bezug, skala: s, breite: bezug.width * s, hoehe: bezug.height * s)
        } else {
            knopfNurEin
        }
    }

    private func karte(inhalt: CGRect, skala s: CGFloat, breite b: CGFloat, hoehe h: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            kopf
            ZStack {
                RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous).fill(Design.leinwand)
                ZStack(alignment: .topLeading) {
                    // Objekte: in EINEM Canvas gezeichnet (je Objekt eine Ansicht wäre bei Tausenden Karten bei jedem Schwenken zu teuer)
                    Canvas { ctx, _ in
                        func kachel(_ x: Double, _ y: Double, _ bw: Double, _ bh: Double, _ farbe: Color, rand: Bool = false) {
                            let r = CGRect(x: (x - inhalt.minX) * s, y: (y - inhalt.minY) * s, width: max(2, bw * s), height: max(2, bh * s))
                            let form = Path(roundedRect: r, cornerRadius: 1.5)
                            if rand { ctx.stroke(form, with: .color(farbe), lineWidth: 0.8) } else { ctx.fill(form, with: .color(farbe)) }
                        }
                        for r in app.rahmenListe { kachel(r.x, r.y, r.breite, r.hoehe, Design.objektFarbe(r.farbe).opacity(0.7), rand: true) }
                        for o in app.ordnerListe {
                            if let r = app.rechteck(.ordner(o.id)) {   // eingeklappt: die Kapsel, nicht die Mappenhöhe
                                kachel(r.minX, r.minY, r.width, r.height, Design.farbe(index: o.farbe, hex: o.farbhex).opacity(0.55))
                            }
                        }
                        for e in app.eintraege where !app.istVerborgen(e) { kachel(e.x, e.y, e.breite, e.hoehe, Design.text.tertiaer) }
                        for n in app.notizen where !app.istVerborgenN(n) { kachel(n.x, n.y, n.breite, n.hoehe, Design.text.sekundaer.opacity(0.55)) }
                    }
                    .allowsHitTesting(false)
                    // Sichtbarer Ausschnitt
                    sichtfenster(inhalt, s)
                }
                .frame(width: b, height: h, alignment: .topLeading)   // Ursprung oben links: die Ziehen-Rechnung unten setzt ihn voraus
                .clipShape(RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let p = CGPoint(x: inhalt.minX + g.location.x / s, y: inhalt.minY + g.location.y / s)
                            app.zentriereLeinwand(p)
                        }
                )
            }
            .frame(width: Chrome.miniFeldBreite, height: Chrome.miniFeldHoehe)
        }
        .frame(width: Chrome.miniFeldBreite)   // nicht gierig volle Breite ziehen (der Kopf hat einen Spacer)
        .padding(Chrome.miniPadding)
        .paneel(radius: Design.radius.karte)
        .chromeFlaeche("minikarte")
    }

    private var kopf: some View {
        HStack(spacing: 6) {
            Image(systemName: "map").font(.system(size: 11, weight: .semibold)).foregroundStyle(Design.text.sekundaer)
            Text("Übersicht").font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.text.sekundaer)
            Spacer(minLength: 8)
            IconKnopf(symbol: "arrow.down.right.and.arrow.up.left", titel: "Mini-Karte ausblenden", groesse: .klein) {
                app.zeigeMiniKarte = false
            }
        }
        .frame(height: Chrome.miniKopf)
    }

    /// Eingeklappt: nur ein kleiner Knopf zum Wiedereinblenden.
    private var knopfNurEin: some View {
        IconKnopf(symbol: "map", titel: "Mini-Karte einblenden") { app.zeigeMiniKarte = true }
            .padding(Design.abstand.xs)
            .paneel(radius: Design.radius.karte)
            .chromeFlaeche("minikarte")
    }

    /// Rechteck des aktuell sichtbaren Ausschnitts (Bildschirm → Leinwand → Mini): dünner Rahmen in Akzentfarbe.
    private func sichtfenster(_ inhalt: CGRect, _ s: CGFloat) -> some View {
        let groesse = app.leinwandGroesse
        let z = app.zoom
        let vx = (0 - app.schwenk.width) / z
        let vy = (0 - app.schwenk.height) / z
        let vw = groesse.width / z
        let vh = groesse.height / z
        return RoundedRectangle(cornerRadius: 2)
            .strokeBorder(Design.akzent, lineWidth: 1.5)
            .background(RoundedRectangle(cornerRadius: 2).fill(Design.akzentTint))
            .frame(width: max(6, vw * s), height: max(6, vh * s))
            .offset(x: (vx - inhalt.minX) * s, y: (vy - inhalt.minY) * s)
            .allowsHitTesting(false)
    }
}
