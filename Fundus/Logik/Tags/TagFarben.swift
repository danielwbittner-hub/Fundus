import Foundation
import CoreGraphics
import ImageIO

/// Dominante Farben eines Bildes als deutsche Farbnamen. 64×64-Verkleinerung in sRGB,
/// k-Means in OKLab (wahrnehmungsnah), Benennung über Helligkeit/Buntheit/Farbton (OKLCH).
/// Reine Logik (CoreGraphics/ImageIO, seit macOS 10.x), keine Verfügbarkeitsprüfung nötig.
enum TagFarben {

    struct Farbe: Equatable {
        let name: String     // rot, orange, gelb, grün, türkis, blau, violett, rosa, braun, schwarz, weiß, grau
        let anteil: Double   // 0…1 der deckenden Pixel
    }

    /// Bunte Namen; der Rest ist neutral (taugt als Tag nur, wenn das Bild fast nur daraus besteht).
    static let neutral: Set<String> = ["schwarz", "weiß", "grau"]

    // MARK: API

    /// Bis zu `maximal` Farben mit Anteil ≥ `mindestanteil`, größter Anteil zuerst.
    static func dominanteFarben(_ bild: CGImage, maximal: Int = 3, mindestanteil: Double = 0.08) -> [Farbe] {
        let punkte = pixel(bild)
        guard punkte.count >= 16 else { return [] }
        let k = min(6, punkte.count)
        var zentren = startzentren(punkte, k)
        var zuordnung = [Int](repeating: 0, count: punkte.count)
        for _ in 0..<12 {
            var geaendert = false
            for (i, p) in punkte.enumerated() {
                let n = naechster(p, zentren)
                if n != zuordnung[i] { zuordnung[i] = n; geaendert = true }
            }
            var summe = [(Double, Double, Double)](repeating: (0, 0, 0), count: k), anzahl = [Int](repeating: 0, count: k)
            for (i, p) in punkte.enumerated() {
                let z = zuordnung[i]
                summe[z] = (summe[z].0 + p.0, summe[z].1 + p.1, summe[z].2 + p.2); anzahl[z] += 1
            }
            for z in 0..<k where anzahl[z] > 0 {
                let n = Double(anzahl[z]); zentren[z] = (summe[z].0 / n, summe[z].1 / n, summe[z].2 / n)
            }
            if !geaendert { break }
        }
        var anteile: [String: Int] = [:]
        for z in zuordnung { anteile[name(zentren[z]), default: 0] += 1 }   // gleiche Namen zusammenfassen
        return anteile.map { Farbe(name: $0.key, anteil: Double($0.value) / Double(punkte.count)) }
            .filter { $0.anteil >= mindestanteil }
            .sorted { $0.anteil != $1.anteil ? $0.anteil > $1.anteil : $0.name < $1.name }
            .prefix(maximal).map { $0 }
    }

    /// Schnell und speicherschonend auch bei riesigen Dateien: ImageIO dekodiert direkt verkleinert.
    static func dominanteFarben(url: URL, maximal: Int = 3) -> [Farbe] {
        guard let quelle = CGImageSourceCreateWithURL(url as CFURL, nil),
              let bild = CGImageSourceCreateThumbnailAtIndex(quelle, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 128,
              ] as CFDictionary) else { return [] }
        return dominanteFarben(bild, maximal: maximal)
    }

    /// Benennung einer einzelnen sRGB-Farbe (0…255) – für Tests und Chips.
    static func farbname(r: Double, g: Double, b: Double) -> String { name(oklab(r, g, b)) }

    // MARK: Pixel & Farbraum

    private typealias Lab = (Double, Double, Double)

    /// 64×64 sRGB; Pixel mit Alpha < 0,5 (transparentes Logo-Umfeld) zählen nicht.
    private static func pixel(_ bild: CGImage) -> [Lab] {
        let n = 64
        var daten = [UInt8](repeating: 0, count: n * n * 4)
        let ok = daten.withUnsafeMutableBytes { roh -> Bool in
            guard let ctx = CGContext(data: roh.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(bild, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard ok else { return [] }
        var ergebnis: [Lab] = []
        ergebnis.reserveCapacity(n * n)
        for i in stride(from: 0, to: daten.count, by: 4) {
            let a = Double(daten[i + 3]); if a < 128 { continue }
            let f = 255 / a   // premultiplied → straight
            ergebnis.append(oklab(min(255, Double(daten[i]) * f), min(255, Double(daten[i + 1]) * f), min(255, Double(daten[i + 2]) * f)))
        }
        return ergebnis
    }

    private static func oklab(_ r8: Double, _ g8: Double, _ b8: Double) -> Lab {
        func lin(_ c: Double) -> Double { let v = c / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = lin(r8), g = lin(g8), b = lin(b8)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    private static func abstand(_ a: Lab, _ b: Lab) -> Double {
        let dl = a.0 - b.0, da = a.1 - b.1, db = a.2 - b.2
        return dl * dl + da * da + db * db
    }

    private static func naechster(_ p: Lab, _ zentren: [Lab]) -> Int {
        var best = 0, bestD = Double.infinity
        for (i, z) in zentren.enumerated() { let d = abstand(p, z); if d < bestD { bestD = d; best = i } }
        return best
    }

    /// Deterministisch (reproduzierbare Tests): erstes Zentrum = Pixel nächst dem Mittel,
    /// jedes weitere = das am weitesten von allen bisherigen entfernte Pixel.
    private static func startzentren(_ p: [Lab], _ k: Int) -> [Lab] {
        let n = Double(p.count)
        let mittel = (p.reduce(0) { $0 + $1.0 } / n, p.reduce(0) { $0 + $1.1 } / n, p.reduce(0) { $0 + $1.2 } / n)
        var zentren = [p.min { abstand($0, mittel) < abstand($1, mittel) }!]
        var d = p.map { abstand($0, zentren[0]) }
        while zentren.count < k {
            let i = d.indices.max { d[$0] < d[$1] }!
            zentren.append(p[i])
            for j in p.indices { d[j] = min(d[j], abstand(p[j], p[i])) }
        }
        return zentren
    }

    /// OKLCH-Regeln (Schwellen an CSS-Farbnamen-Swatches kalibriert, siehe Test): erst neutral,
    /// dann Farbton; Braun/Rosa/Oliv entstehen aus Helligkeit und Buntheit derselben Farbtonbereiche.
    private static func name(_ lab: Lab) -> String {
        let l = lab.0, c = hypot(lab.1, lab.2)
        let h = (atan2(lab.2, lab.1) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        if l < 0.20 || (l < 0.35 && c < 0.04) { return "schwarz" }
        if c < 0.045 { return l >= 0.92 ? "weiß" : "grau" }
        if l >= 0.90 && c < 0.07 { return "weiß" }                       // Creme, Pastell
        switch h {
        case 335..<360, 0..<15: return l >= 0.60 ? "rosa" : "rot"
        case 15..<35:           return l < 0.45 && c < 0.10 ? "braun" : "rot"
        case 35..<85:           return l < 0.66 || c < 0.14 ? "braun" : "orange"
        case 85..<120:          return l >= 0.75 ? "gelb" : (h < 100 ? "braun" : "grün")
        case 120..<170:         return "grün"
        case 170..<215:         return "türkis"
        case 215..<290:         return "blau"
        default:                return l >= 0.68 ? "rosa" : "violett"   // 290..<335: Magenta hell = rosa, dunkel = violett
        }
    }
}
