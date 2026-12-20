#if DEBUG
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Zeichenhilfen für die Beispieldateien der Demo-Bibliothek (PDF, Bitmaps).
/// Text wird als echter Text gezeichnet – PDFKit kann ihn später auslesen (Volltextsuche).
enum DemoZeichnen {
    struct Fehler: Error { let text: String }

    static func hex(_ h: String) -> NSColor {
        let w = UInt32(h.dropFirst(), radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat((w >> 16) & 255) / 255, green: CGFloat((w >> 8) & 255) / 255,
                       blue: CGFloat(w & 255) / 255, alpha: 1)
    }

    // Markenfarben der fiktiven Marke „Fernblick"
    static let waldgruen = hex("#1F4D3A"), kupfer = hex("#C0713A"), sand = hex("#EBDDC2")
    static let nachtblau = hex("#1B2A41"), beere = hex("#7A2E4A"), senf = hex("#E0A431"), nebel = hex("#C9D3D1")

    /// Gleiche Zahlenfolge bei jedem Lauf (Blätter, Streuung) – nichts ist zufällig.
    struct Folge {
        var s: UInt64
        mutating func naechste() -> Double {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return Double((s >> 33) & 0xFFFFFF) / Double(0x1000000)
        }
    }

    // MARK: Kontexte

    private static let farbraum = CGColorSpace(name: CGColorSpace.sRGB)!

    /// AppKit-Text in einen CGContext zeichnen (PDF oder Bitmap, Ursprung unten links).
    static func mitKontext(_ ctx: CGContext, _ zeichne: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        zeichne()
        NSGraphicsContext.restoreGraphicsState()
    }

    static func pdf(_ url: URL, groesse: CGSize, titel: String, zeichne: (CGContext, CGSize) -> Void) throws {
        var box = CGRect(origin: .zero, size: groesse)
        let info = [kCGPDFContextTitle: titel, kCGPDFContextAuthor: "Atelier Kranich (Demo)"] as CFDictionary
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, info) else { throw Fehler(text: "PDF \(url.lastPathComponent)") }
        ctx.beginPDFPage(nil)
        mitKontext(ctx) { zeichne(ctx, groesse) }
        ctx.endPDFPage()
        ctx.closePDF()
    }

    static func bild(_ url: URL, _ breite: Int, _ hoehe: Int, typ: UTType = .png,
                     zeichne: (CGContext, CGSize) -> Void) throws {
        guard let ctx = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: farbraum, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw Fehler(text: "Bitmap \(url.lastPathComponent)") }
        mitKontext(ctx) { zeichne(ctx, CGSize(width: breite, height: hoehe)) }
        guard let cg = ctx.makeImage(),
              let ziel = CGImageDestinationCreateWithURL(url as CFURL, typ.identifier as CFString, 1, nil) else {
            throw Fehler(text: "Bild \(url.lastPathComponent)")
        }
        CGImageDestinationAddImage(ziel, cg, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        guard CGImageDestinationFinalize(ziel) else { throw Fehler(text: "Schreiben \(url.lastPathComponent)") }
    }

    // MARK: Text

    private static func attributiert(_ s: String, _ groesse: CGFloat, _ farbe: NSColor, fett: Bool, serif: Bool,
                                     ausrichtung: NSTextAlignment, zeilenabstand: CGFloat) -> NSAttributedString {
        let name = serif ? (fett ? "Georgia-Bold" : "Georgia") : (fett ? "HelveticaNeue-Bold" : "HelveticaNeue")
        let schrift = NSFont(name: name, size: groesse) ?? NSFont.systemFont(ofSize: groesse, weight: fett ? .bold : .regular)
        let absatz = NSMutableParagraphStyle()
        absatz.alignment = ausrichtung
        absatz.lineSpacing = zeilenabstand
        return NSAttributedString(string: s, attributes: [.font: schrift, .foregroundColor: farbe, .paragraphStyle: absatz])
    }

    static func text(_ s: String, _ r: CGRect, groesse: CGFloat, farbe: NSColor = .black, fett: Bool = false,
                     serif: Bool = false, ausrichtung: NSTextAlignment = .left, zeilenabstand: CGFloat = 2) {
        attributiert(s, groesse, farbe, fett: fett, serif: serif, ausrichtung: ausrichtung, zeilenabstand: zeilenabstand)
            .draw(with: r, options: [.usesLineFragmentOrigin], context: nil)
    }

    static func texthoehe(_ s: String, breite: CGFloat, groesse: CGFloat, fett: Bool = false, zeilenabstand: CGFloat = 2) -> CGFloat {
        let a = attributiert(s, groesse, .black, fett: fett, serif: false, ausrichtung: .left, zeilenabstand: zeilenabstand)
        return ceil(a.boundingRect(with: CGSize(width: breite, height: 100_000), options: [.usesLineFragmentOrigin]).height)
    }

    // MARK: Formen

    static func fuelle(_ ctx: CGContext, _ r: CGRect, _ farbe: NSColor, rundung: CGFloat = 0) {
        ctx.setFillColor(farbe.cgColor)
        if rundung > 0 { ctx.addPath(CGPath(roundedRect: r, cornerWidth: rundung, cornerHeight: rundung, transform: nil)); ctx.fillPath() }
        else { ctx.fill(r) }
    }

    static func kreis(_ ctx: CGContext, _ mitte: CGPoint, _ radius: CGFloat, _ farbe: NSColor) {
        ctx.setFillColor(farbe.cgColor)
        ctx.fillEllipse(in: CGRect(x: mitte.x - radius, y: mitte.y - radius, width: 2 * radius, height: 2 * radius))
    }

    static func verlauf(_ ctx: CGContext, _ r: CGRect, von: NSColor, bis: NSColor) {
        guard let g = CGGradient(colorsSpace: farbraum, colors: [von.cgColor, bis.cgColor] as CFArray, locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
        ctx.restoreGState()
    }

    /// Sanfte Hügelkette von links nach rechts (füllt bis zum unteren Rand).
    static func huegel(_ ctx: CGContext, breite: CGFloat, basis: CGFloat, hub: CGFloat, welle: CGFloat, phase: CGFloat, _ farbe: NSColor) {
        ctx.setFillColor(farbe.cgColor)
        ctx.move(to: CGPoint(x: 0, y: 0))
        stride(from: CGFloat(0), through: breite, by: 8).forEach { x in
            ctx.addLine(to: CGPoint(x: x, y: basis + hub * sin(x / welle + phase)))
        }
        ctx.addLine(to: CGPoint(x: breite, y: 0))
        ctx.fillPath()
    }

    static func blatt(_ ctx: CGContext, _ mitte: CGPoint, laenge: CGFloat, winkel: CGFloat, _ farbe: NSColor) {
        ctx.saveGState()
        ctx.translateBy(x: mitte.x, y: mitte.y)
        ctx.rotate(by: winkel)
        ctx.setFillColor(farbe.cgColor)
        ctx.fillEllipse(in: CGRect(x: -laenge / 2, y: -laenge / 4, width: laenge, height: laenge / 2))
        ctx.setStrokeColor(farbe.blended(withFraction: 0.35, of: .black)?.cgColor ?? farbe.cgColor)
        ctx.setLineWidth(max(1, laenge / 40))
        ctx.move(to: CGPoint(x: -laenge / 2, y: 0))
        ctx.addLine(to: CGPoint(x: laenge / 2, y: 0))
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func blaetter(_ ctx: CGContext, _ groesse: CGSize, anzahl: Int, farben: [NSColor], laenge: ClosedRange<CGFloat>, saat: UInt64) {
        var f = Folge(s: saat)
        for _ in 0..<anzahl {
            let p = CGPoint(x: f.naechste() * groesse.width, y: f.naechste() * groesse.height)
            let l = laenge.lowerBound + CGFloat(f.naechste()) * (laenge.upperBound - laenge.lowerBound)
            blatt(ctx, p, laenge: l, winkel: CGFloat(f.naechste()) * .pi, farben[Int(f.naechste() * Double(farben.count)) % farben.count])
        }
    }
}
#endif
