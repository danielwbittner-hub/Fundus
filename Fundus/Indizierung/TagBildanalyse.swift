import Foundation
import Vision
import ImageIO
import Accelerate

/// Bild-Labels (VNClassifyImageRequest) und Ähnlichkeit (VNGenerateImageFeaturePrintRequest).
/// Beide Requests und ihre Revision 2 gibt es ab macOS 14.0 = Deployment-Target → kein `#available`.
/// Die neue Swift-API (`ClassifyImageRequest` …) braucht macOS 15 und wird bewusst NICHT benutzt.
enum TagBildanalyse {

    /// Revision festnageln und mit dem Ergebnis speichern: Feature-Print-Distanzen sind nur
    /// innerhalb derselben Revision vergleichbar, und ein System-Update kann den Standard ändern.
    static let klassifikationsRevision = VNClassifyImageRequestRevision2
    static let featurePrintRevision = VNGenerateImageFeaturePrintRequestRevision2

    struct Vorschlag: Equatable {
        let tag: String      // deutsch, ein Token
        let score: Float     // Konfidenz des besten Labels, 0…1
        let label: String    // englischer Vision-Bezeichner (zum Nachvollziehen)
    }

    // MARK: Laden

    /// Dekodiert direkt verkleinert (ImageIO): das 6.016-px-HEIC kostet so ~60 statt ~140 ms (out/farben.txt) und
    /// kaum Speicher. In FUNDUS besser die vorhandene `.vorschau/<id>.png` nehmen.
    static func ladeBild(url: URL, maxKante: Int = 512) -> CGImage? {
        guard let quelle = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(quelle, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxKante,
        ] as CFDictionary)
    }

    // MARK: Klassifikation

    /// Alle Beobachtungen, absteigend nach Konfidenz. Wirft nie; leer bei Fehler.
    static func klassifiziere(_ bild: CGImage) -> [VNClassificationObservation] {
        let anfrage = VNClassifyImageRequest()
        anfrage.revision = klassifikationsRevision
        do { try VNImageRequestHandler(cgImage: bild, options: [:]).perform([anfrage]) }
        catch { return [] }
        return anfrage.results ?? []
    }

    /// Deutsche Tag-Vorschläge: nur Labels der kuratierten Tabelle ab `schwelle`; ein Vorfahr
    /// (z. B. „water“) entfällt, wenn ein Nachfahre („lake“) fast gleich sicher ist; gleiche
    /// deutsche Wörter (road/street → „Straße“) zählen einmal.
    static func vorschlaege(aus beobachtungen: [VNClassificationObservation], schwelle: Float = 0.5,
                            maximal: Int = 5, vorfahrToleranz: Float = 0.03) -> [Vorschlag] {
        var kandidaten: [String: Float] = [:]
        for o in beobachtungen where o.confidence >= schwelle && TagBildLabels.deutsch[o.identifier] != nil {
            kandidaten[o.identifier] = o.confidence
        }
        var verdraengt = Set<String>()
        for (label, wert) in kandidaten {
            var vorfahr = TagBildLabels.deutsch[label]?.eltern
            while let v = vorfahr {
                if let w = kandidaten[v], w - wert <= vorfahrToleranz { verdraengt.insert(v) }
                vorfahr = TagBildLabels.deutsch[v]?.eltern
            }
        }
        var besteJeTag: [String: Vorschlag] = [:]
        for (label, wert) in kandidaten where !verdraengt.contains(label) {
            let tag = TagBildLabels.deutsch[label]!.tag
            if (besteJeTag[tag]?.score ?? 0) < wert { besteJeTag[tag] = Vorschlag(tag: tag, score: wert, label: label) }
        }
        return besteJeTag.values.sorted { $0.score != $1.score ? $0.score > $1.score : $0.tag < $1.tag }
            .prefix(maximal).map { $0 }
    }

    // MARK: Ähnlichkeit

    /// Feature Print als Float-Vektor (zum Speichern als BLOB). Nil bei Fehler.
    static func featurePrint(_ bild: CGImage) -> [Float]? {
        let anfrage = VNGenerateImageFeaturePrintRequest()
        anfrage.revision = featurePrintRevision
        guard (try? VNImageRequestHandler(cgImage: bild, options: [:]).perform([anfrage])) != nil,
              let o = anfrage.results?.first, o.elementType == .float else { return nil }
        let v = vektor(blob: o.data)
        return v.isEmpty ? nil : v
    }

    // MARK: Speicherform (BLOB)

    /// Speicherabbild des Vektors (4 Byte je Wert) für die Datenbank: 768 × Float32 = 3.072 Byte bei Revision 2.
    static func blob(_ vektor: [Float]) -> Data { vektor.withUnsafeBytes { Data($0) } }

    /// Ausrichtungssicher (`Data`-Ausschnitte können beliebig versetzt im Speicher liegen); leer bei falscher Länge.
    static func vektor(blob d: Data) -> [Float] {
        guard !d.isEmpty, d.count % MemoryLayout<Float>.size == 0 else { return [] }
        let n = d.count / MemoryLayout<Float>.size
        return [Float](unsafeUninitializedCapacity: n) { buf, anzahl in
            _ = d.copyBytes(to: UnsafeMutableRawBufferPointer(buf)); anzahl = n
        }
    }

    /// Euklidischer Abstand – identisch mit `VNFeaturePrintObservation.computeDistance` (im Test belegt),
    /// aber ohne Observation-Objekte und damit direkt aus der Datenbank berechenbar. Kleiner = ähnlicher.
    static func distanz(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        var summe: Float = 0
        vDSP_distancesq(a, 1, b, 1, &summe, vDSP_Length(a.count))   // Summe der Abstandsquadrate; auch im Debug-Build schnell
        return summe.squareRoot()
    }
}
