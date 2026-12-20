// Zeichnet das FUNDUS-App-Icon mit CoreGraphics – alle Größen des AppIcon-Sets (icon_16 … icon_1024.png).
//
//   swift docs/appicon/zeichne-icon.swift <Ausgabeordner>
//
// Das Icon hat keine Vektorquelle; dieses Skript IST die Quelle. Die Silhouette (macOS-Squircle, 840 px im 1024er Raster)
// kommt als Alpha-Kanal aus `silhouette.png` neben dem Skript, damit Form und Größe im Dock unverändert bleiben.
// Jede Größe wird einzeln gezeichnet (keine verkleinerte 1024er-Fassung); unter 64 px entfallen die feinen Details.
// Entwurf: ruhiges Indigo (Akzent der App), Blattstapel aus Papier mit weichen Schatten, Lupe in Bernstein, zwei Verbindungspunkte.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else { print("Aufruf: swift zeichne-icon.swift <Ausgabeordner>"); exit(2) }
let ausgabe = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let skriptOrdner = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func farbe(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: srgb, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}
func verlauf(_ stufen: [(UInt32, CGFloat)], alpha: CGFloat = 1) -> CGGradient {
    CGGradient(colorsSpace: srgb, colors: stufen.map { farbe($0.0, alpha) } as CFArray, locations: stufen.map { $0.1 })!
}
func leereFlaeche(_ n: Int) -> CGContext {
    let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    return c
}

guard let quelle = CGImageSourceCreateWithURL(skriptOrdner.appendingPathComponent("silhouette.png") as CFURL, nil),
      let silhouette = CGImageSourceCreateImageAtIndex(quelle, 0, nil) else { print("silhouette.png fehlt"); exit(2) }

/// Alpha der Silhouette in der Zielgröße (0…255 je Pixel, Zeile 0 = oben).
func silhouetteAlpha(_ n: Int) -> [UInt8] {
    let c = leereFlaeche(n)
    c.draw(silhouette, in: CGRect(x: 0, y: 0, width: n, height: n))
    let p = c.data!.assumingMemoryBound(to: UInt8.self), zeile = c.bytesPerRow
    return (0..<n * n).map { p[($0 / n) * zeile + ($0 % n) * 4 + 3] }
}

// MARK: - Zeichnung im 1024er Raster (y nach unten, wie im Entwurf)

struct Zeichner {
    let c: CGContext
    let s: CGFloat          // Pixel je Entwurfseinheit
    let fein: Bool          // Details (Verbindungen, Textzeilen) ab 64 px

    func y(_ v: CGFloat) -> CGFloat { 1024 - v }
    func rechteck(_ x: CGFloat, _ yOben: CGFloat, _ b: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y(yOben + h), width: b, height: h) }
    func rund(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }
    func schatten(dy: CGFloat, unschaerfe: CGFloat, _ f: CGColor) {
        c.setShadow(offset: CGSize(width: 0, height: -dy * s), blur: unschaerfe * s, color: f)
    }
    func ohneSchatten() { c.setShadow(offset: .zero, blur: 0, color: nil) }

    /// Blatt Papier um seine Mitte gedreht (Grad, sichtbar im Uhrzeigersinn positiv), mit weichem Schatten und feinem Verlauf.
    func blatt(mitte: CGPoint, breite: CGFloat, hoehe: CGFloat, radius: CGFloat, grad: CGFloat, oben: UInt32, unten: UInt32,
               schattenStaerke: CGFloat, inhalt: (() -> Void)? = nil) {
        c.saveGState()
        c.translateBy(x: mitte.x, y: y(mitte.y))
        c.rotate(by: -grad * .pi / 180)
        let r = CGRect(x: -breite / 2, y: -hoehe / 2, width: breite, height: hoehe)
        schatten(dy: 12, unschaerfe: 26, farbe(0x14165A, schattenStaerke))
        c.setFillColor(farbe(unten))
        c.addPath(rund(r, radius)); c.fillPath()
        ohneSchatten()
        c.addPath(rund(r, radius)); c.clip()
        c.drawLinearGradient(verlauf([(oben, 0), (unten, 1)]), start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
        if let inhalt {
            c.translateBy(x: -mitte.x, y: -y(mitte.y))   // Inhalt in Entwurfskoordinaten, aber mit dem Blatt gedreht
            inhalt()
        }
        c.restoreGState()
    }

    func zeichne() {
        c.scaleBy(x: s, y: s)

        // Grund: Indigo (Akzent der App) mit weichem Licht oben links und etwas Tiefe unten
        c.drawLinearGradient(verlauf([(0x6165EC, 0), (0x4347CD, 0.52), (0x2B2E88, 1)]),
                             start: CGPoint(x: 260, y: y(92)), end: CGPoint(x: 760, y: y(932)), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        let licht = CGGradient(colorsSpace: srgb, colors: [farbe(0xFFFFFF, 0.15), farbe(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(licht, startCenter: CGPoint(x: 330, y: y(210)), startRadius: 0, endCenter: CGPoint(x: 330, y: y(210)), endRadius: 640,
                             options: [])

        // Gesamtbild leicht nach links oben gerückt, damit Blätter und Lupe optisch mittig sitzen
        c.saveGState()
        c.translateBy(x: -26, y: 14)

        if fein {   // Verbindungen hinter den Blättern
            c.setLineCap(.round); c.setLineWidth(7)
            c.setStrokeColor(farbe(0xFFFFFF, 0.34))
            c.move(to: CGPoint(x: 820, y: y(250))); c.addLine(to: CGPoint(x: 690, y: y(352))); c.strokePath()
            c.move(to: CGPoint(x: 262, y: y(778))); c.addLine(to: CGPoint(x: 372, y: y(660))); c.strokePath()
            c.setFillColor(farbe(0xFFFFFF, 0.78))
            for p in [CGPoint(x: 820, y: 250), CGPoint(x: 262, y: 778)] {
                c.fillEllipse(in: CGRect(x: p.x - 15, y: y(p.y) - 15, width: 30, height: 30))
            }
        }

        let vorne = CGPoint(x: 500, y: 452)
        blatt(mitte: CGPoint(x: vorne.x - 34, y: vorne.y + 8), breite: 316, hoehe: 408, radius: 40, grad: -9,
              oben: 0xC9CCFF, unten: 0xB4B8F8, schattenStaerke: 0.30)
        blatt(mitte: CGPoint(x: vorne.x + 36, y: vorne.y - 8), breite: 316, hoehe: 408, radius: 40, grad: 6.5,
              oben: 0xE6E7FF, unten: 0xD2D5FB, schattenStaerke: 0.30)
        blatt(mitte: vorne, breite: 316, hoehe: 408, radius: 40, grad: 0, oben: 0xFFFFFF, unten: 0xF0F1FB, schattenStaerke: 0.40) {
            let links: CGFloat = 500 - 158 + 36
            c.setFillColor(farbe(0x5459E6))
            c.addPath(rund(rechteck(links, 452 - 204 + 40, 150, 28), 14)); c.fillPath()
            c.setFillColor(farbe(0xD3D6F1))
            let zeilen: [(CGFloat, CGFloat)] = fein ? [(0, 244), (36, 244), (72, 168)] : [(0, 244), (40, 244)]
            for (versatz, breite) in zeilen {
                c.addPath(rund(rechteck(links, 452 - 204 + 100 + versatz, breite, 17), 8.5)); c.fillPath()
            }
        }

        // Lupe: Griff zuerst, dann Ring und Glas
        let lupe = CGPoint(x: 646, y: 640)
        let radius: CGFloat = 100, ring: CGFloat = 30
        let bernstein = verlauf([(0xFFD983, 0), (0xF7B340, 0.55), (0xEA9526, 1)])
        c.saveGState()
        schatten(dy: 12, unschaerfe: 24, farbe(0x14165A, 0.42))
        c.setLineCap(.round); c.setLineWidth(40)
        c.setStrokeColor(farbe(0xF1A435))
        let von = CGPoint(x: lupe.x + radius * 0.7071, y: y(lupe.y + radius * 0.7071))
        let bis = CGPoint(x: lupe.x + (radius + 92) * 0.7071, y: y(lupe.y + (radius + 92) * 0.7071))
        c.move(to: von); c.addLine(to: bis); c.strokePath()
        c.restoreGState()
        c.saveGState()
        c.setLineCap(.round); c.setLineWidth(40)
        c.move(to: von); c.addLine(to: bis); c.replacePathWithStrokedPath(); c.clip()
        let mitteGriff = CGPoint(x: (von.x + bis.x) / 2, y: (von.y + bis.y) / 2)
        c.drawLinearGradient(bernstein, start: CGPoint(x: mitteGriff.x - 20 * 0.7071, y: mitteGriff.y + 20 * 0.7071),
                             end: CGPoint(x: mitteGriff.x + 20 * 0.7071, y: mitteGriff.y - 20 * 0.7071), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()

        // Glas (bläulich getönt, die Blattzeilen scheinen durch) und Ring
        let mitteCG = CGPoint(x: lupe.x, y: y(lupe.y))
        c.saveGState()
        schatten(dy: 10, unschaerfe: 22, farbe(0x14165A, 0.38))
        c.setFillColor(farbe(0xF4F4FF))
        c.fillEllipse(in: CGRect(x: mitteCG.x - radius, y: mitteCG.y - radius, width: radius * 2, height: radius * 2))
        c.restoreGState()
        c.saveGState()
        c.addEllipse(in: CGRect(x: mitteCG.x - radius + ring / 2, y: mitteCG.y - radius + ring / 2, width: (radius - ring / 2) * 2, height: (radius - ring / 2) * 2))
        c.clip()
        c.drawLinearGradient(verlauf([(0xE4E6FF, 0), (0xC4C8FA, 1)]), start: CGPoint(x: mitteCG.x - 40, y: mitteCG.y + radius), end: CGPoint(x: mitteCG.x + 40, y: mitteCG.y - radius), options: [])
        c.restoreGState()
        c.saveGState()
        c.setLineWidth(ring)
        c.addArc(center: mitteCG, radius: radius - ring / 2, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        c.replacePathWithStrokedPath(); c.clip()
        c.drawLinearGradient(bernstein, start: CGPoint(x: mitteCG.x - radius, y: mitteCG.y + radius), end: CGPoint(x: mitteCG.x + radius, y: mitteCG.y - radius), options: [])
        c.restoreGState()
        // Lichtreflex im Glas
        c.saveGState()
        c.setLineCap(.round); c.setLineWidth(10); c.setStrokeColor(farbe(0xFFFFFF, 0.85))
        c.addArc(center: mitteCG, radius: radius - ring - 16, startAngle: .pi * 0.62, endAngle: .pi * 0.92, clockwise: false)
        c.strokePath()
        c.restoreGState()

        c.restoreGState()
    }
}

// MARK: - Zusammensetzen je Größe

func zeichneIcon(_ n: Int) -> CGImage {
    let inneres = leereFlaeche(n)
    Zeichner(c: inneres, s: CGFloat(n) / 1024, fein: n >= 64).zeichne()

    // Silhouette anwenden und feine Lichtkante oben/Schattenkante unten setzen (ab 64 px)
    let a = silhouetteAlpha(n)
    let p = inneres.data!.assumingMemoryBound(to: UInt8.self), zeile = inneres.bytesPerRow
    let kante = n >= 64 ? max(1, Int((2 * CGFloat(n) / 1024).rounded())) : 0
    for yy in 0..<n {
        for xx in 0..<n {
            let m = Int(a[yy * n + xx])
            let o = yy * zeile + xx * 4
            var r = Int(p[o]), g = Int(p[o + 1]), b = Int(p[o + 2])
            if kante > 0, m > 0 {
                let unter = yy + kante < n ? Int(a[(yy + kante) * n + xx]) : 0
                let ueber = yy - kante >= 0 ? Int(a[(yy - kante) * n + xx]) : 0
                let licht = max(0, m - ueber) * 46 / 255          // Rand oben: darüber ist nichts mehr
                let dunkel = max(0, m - unter) * 40 / 255         // Rand unten: darunter ist nichts mehr
                r = min(255, r + (255 - r) * licht / 255) * (255 - dunkel) / 255
                g = min(255, g + (255 - g) * licht / 255) * (255 - dunkel) / 255
                b = min(255, b + (255 - b) * licht / 255) * (255 - dunkel) / 255
            }
            p[o] = UInt8(r * m / 255); p[o + 1] = UInt8(g * m / 255); p[o + 2] = UInt8(b * m / 255); p[o + 3] = UInt8(m)
        }
    }
    let masked = inneres.makeImage()!

    // Schatten unter dem Icon (im freien Rand des 1024er Rasters)
    let endgueltig = leereFlaeche(n)
    let s = CGFloat(n) / 1024
    endgueltig.setShadow(offset: CGSize(width: 0, height: -8 * s), blur: 18 * s, color: farbe(0x0A0B30, 0.34))
    endgueltig.draw(masked, in: CGRect(x: 0, y: 0, width: n, height: n))
    return endgueltig.makeImage()!
}

try? FileManager.default.createDirectory(at: ausgabe, withIntermediateDirectories: true)
for n in [16, 32, 64, 128, 256, 512, 1024] {
    let ziel = ausgabe.appendingPathComponent("icon_\(n).png")
    guard let d = CGImageDestinationCreateWithURL(ziel as CFURL, UTType.png.identifier as CFString, 1, nil) else { print("Schreibfehler \(ziel.path)"); exit(1) }
    CGImageDestinationAddImage(d, zeichneIcon(n), nil)
    guard CGImageDestinationFinalize(d) else { print("Schreibfehler \(ziel.path)"); exit(1) }
    print("icon_\(n).png")
}
