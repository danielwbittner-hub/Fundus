import SwiftUI
import AppKit

/// Statische Darstellung der ganzen Leinwand (ohne Bedien-Griffe) für den Export. Karten, Mappen, Zettel, Bereiche und
/// Verbindungen kommen aus denselben Bausteinen wie auf der Leinwand. Standard ist der helle Auftritt – er bleibt auf Papier und
/// im PDF lesbar; `schema` löst alle dynamischen Farben im gewünschten Erscheinungsbild auf. Hover und Auswahl entfallen,
/// `ImageRenderer` kennt kein Material: Beschriftungen sind deckend.
struct ExportLeinwand: View {
    @EnvironmentObject var app: AppModell
    let rect: CGRect
    var schema: ColorScheme = .light

    var body: some View {
        ZStack(alignment: .topLeading) {
            Design.leinwand
            // Bereiche ganz hinten
            ebene { ForEach(app.rahmenListe) { r in bereich(r).offset(x: r.x, y: r.y) } }
            // Verbindungen: Vektor, im Ursprung des Ausschnitts
            Canvas { ctx, _ in
                for v in app.verbindungen {
                    guard let g = app.linienGeometrie(v) else { continue }
                    VerbindungsZeichnung.zeichne(g, in: ctx, akzent: false) { CGPoint(x: $0.x - rect.minX, y: $0.y - rect.minY) }
                }
            }
            ebene {
                ForEach(app.ordnerListe) { o in OrdnerAnsicht(o: o).offset(x: o.x, y: o.y) }
                ForEach(app.eintraege.filter { !app.istVerborgen($0) }) { e in
                    KarteAnsicht(e: e)
                        .frame(width: e.breite, height: e.hoehe, alignment: .topLeading)
                        .offset(x: e.x, y: e.y)
                }
                ForEach(app.notizen.filter { !app.istVerborgenN($0) }) { n in
                    NotizAnsicht(n: n)
                        .frame(width: n.breite, height: n.hoehe, alignment: .topLeading)
                        .offset(x: n.x, y: n.y)
                }
                // Beschriftungen der Verbindungen (statisch, am Mittelpunkt)
                ForEach(app.verbindungen) { v in
                    if !v.label.isEmpty, let g = app.linienGeometrie(v) {
                        Color.clear.frame(width: 0, height: 0)
                            .overlay { VerbindungsBeschriftung(text: v.label, opak: true).fixedSize() }
                            .offset(x: g.mitte.x, y: g.mitte.y)
                    }
                }
            }
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, schema)
        .environment(\.leinwandStatisch, true)
    }

    /// Eine Schicht in Leinwand-Koordinaten, so verschoben, dass der Ausschnitt oben links beginnt.
    private func ebene<Inhalt: View>(@ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        ZStack(alignment: .topLeading) { inhalt() }
            .frame(width: 1, height: 1, alignment: .topLeading)
            .offset(x: -rect.minX, y: -rect.minY)
    }

    private func bereich(_ r: Rahmen) -> some View {
        let farbe = Design.objektFarbe(r.farbe)
        return BereichsFlaeche(farbe: farbe)
            .frame(width: r.breite, height: r.hoehe)
            .overlay(alignment: .topLeading) {
                BereichsTitel(farbe: farbe) {
                    Text(r.name).font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                }
                .padding(12)
            }
    }
}

/// Rendert die Export-Ansicht zu PNG- bzw. PDF-Daten (Standard: hell; siehe `ExportLeinwand`).
enum LeinwandExport {
    @MainActor static func bild(_ app: AppModell, rect: CGRect, skala: CGFloat, schema: ColorScheme = .light) -> Data? {
        let r = ImageRenderer(content: ExportLeinwand(rect: rect, schema: schema).environmentObject(app))
        r.scale = skala
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    @MainActor static func pdf(_ app: AppModell, rect: CGRect, schema: ColorScheme = .light) -> Data? {
        let r = ImageRenderer(content: ExportLeinwand(rect: rect, schema: schema).environmentObject(app))
        let daten = NSMutableData()
        r.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: daten as CFMutableData),
                  let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
        }
        return daten.isEmpty ? nil : (daten as Data)
    }
}
