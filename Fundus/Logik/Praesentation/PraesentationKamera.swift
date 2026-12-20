import CoreGraphics
import Foundation

extension Praesentation {
    /// Zoomgrenzen der Leinwand (dieselben Zahlen wie `AppModell.einpassen`, `zoomStufe` und `zoomAnPunkt`).
    static let minZoom = 0.25
    static let maxZoom = 4.0
    /// Freier Rand beim Einpassen, als Anteil der kürzeren Viewport-Seite (an allen vier Seiten gleich: bei 900 pt Höhe 54 pt).
    static let standardRand = 0.06
    /// Dauer einer Kamerafahrt in Sekunden: nie kürzer als `minDauer` (außer gar keine Bewegung), nie länger als `maxDauer`.
    static let minDauer = 0.3
    static let maxDauer = 1.2

    /// Kamera der Leinwand, wie `AppModell` sie hält: Bildschirmpunkt = Leinwandpunkt · `zoom` + `schwenk` (im Koordinatensystem der
    /// Leinwand-Ansicht). `app.zoom` und `app.schwenk` lassen sich also unmittelbar daraus setzen und umgekehrt.
    struct Kamera: Equatable, Sendable {
        var zoom: Double
        var schwenk: CGSize

        /// Leinwandpunkt in der Mitte von `viewport`.
        func mitte(in viewport: CGRect) -> CGPoint {
            CGPoint(x: (viewport.midX - schwenk.width) / zoom, y: (viewport.midY - schwenk.height) / zoom)
        }

        /// Sichtbarer Ausschnitt in Leinwand-Koordinaten.
        func sichtbar(in viewport: CGRect) -> CGRect {
            CGRect(x: (viewport.minX - schwenk.width) / zoom, y: (viewport.minY - schwenk.height) / zoom,
                   width: viewport.width / zoom, height: viewport.height / zoom)
        }

        /// Kamera, die `rect` (Leinwand-Koordinaten) in `viewport` einpasst: größtmöglicher Zoom, bei dem das Rechteck mit dem Rand `rand`
        /// (Anteil der kürzeren Viewport-Seite, auf 0 … 0,45 begrenzt, nicht endlich = Standard) hineinpasst, begrenzt auf `minZoom` …
        /// `maxZoom`; das Rechteck liegt in der Mitte des Viewports. Passt es auch bei `minZoom` nicht, ragt es auf allen Seiten gleich
        /// weit hinaus (mittig, wie `AppModell.einpassen`). Beliebiges Seitenverhältnis. `viewport` = sichtbare Fläche in Koordinaten der
        /// Leinwand-Ansicht (Ursprung links oben; bleibt ein Teil verdeckt, nur den freien Teil angeben).
        /// nil wie bei `AppModell.einpassen`: Viewport höchstens 20 pt breit oder hoch, Rechteck höchstens 1 pt oder nicht endlich.
        static func einpassen(_ rect: CGRect, in viewport: CGRect, rand: Double = Praesentation.standardRand,
                              minZoom: Double = Praesentation.minZoom, maxZoom: Double = Praesentation.maxZoom) -> Kamera? {
            guard let r = Praesentation.brauchbar(rect), viewport.minX.isFinite, viewport.minY.isFinite,
                  viewport.width.isFinite, viewport.height.isFinite, viewport.width > 20, viewport.height > 20 else { return nil }
            let anteil = rand.isFinite ? min(max(rand, 0), 0.45) : Praesentation.standardRand
            let abstand = anteil * min(viewport.width, viewport.height)
            let z = min(max(min((viewport.width - 2 * abstand) / r.width, (viewport.height - 2 * abstand) / r.height), minZoom), maxZoom)
            return Kamera(zoom: z, schwenk: CGSize(width: viewport.midX - r.midX * z, height: viewport.midY - r.midY * z))
        }
    }

    /// Ease-in-out (Smoothstep 3x² − 2x³): 0 → 0, 1 → 1, ½ → ½, Steigung 0 an beiden Enden; außerhalb 0 … 1 geklemmt (NaN = 1).
    static func sanft(_ t: Double) -> Double {
        let x = t.isNaN ? 1 : min(max(t, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Weite einer Kamerafahrt: Weg der Viewport-Mitte in der Leinwand, bei dem mittleren Zoom (√(z₀·z₁)) in Bilddiagonalen, plus eine halbe
    /// Zoomstufe (Verdopplung) je Oktave. Symmetrisch; 0 bei gleichen Kameras oder unbrauchbaren Eingaben.
    static func distanz(von a: Kamera, nach b: Kamera, viewport: CGRect) -> Double {
        let diagonale = hypot(viewport.width, viewport.height)
        guard a.zoom > 0, b.zoom > 0, a.zoom.isFinite, b.zoom.isFinite, diagonale > 0, diagonale.isFinite else { return 0 }
        let c0 = a.mitte(in: viewport), c1 = b.mitte(in: viewport)
        let weg = hypot(c1.x - c0.x, c1.y - c0.y) * (a.zoom * b.zoom).squareRoot() / diagonale
        let d = weg + 0.5 * abs(log2(b.zoom / a.zoom))
        return d.isFinite ? d : 0
    }

    /// Dauer in Sekunden zu einer Weite: 0 unter 0,001 (etwa zwei Bildpunkte – nichts zu animieren), sonst `minDauer` + logarithmisch
    /// wachsend, höchstens `maxDauer`. Monoton in der Weite.
    static func dauer(distanz d: Double) -> Double {
        guard d > 0.001 else { return 0 }
        return min(minDauer + 0.55 * log(1 + 2 * d), maxDauer)
    }

    /// Kamerafahrt von einer Kamera zur anderen als reine Funktion des Zeitanteils: `kamera(bei: t)` mit t = verstrichene Zeit / `dauer`.
    ///
    /// Zoom logarithmisch (gleiche Zoomfaktoren in gleichen Zeiten), Easing `sanft`. Die Mitte des Viewports wandert auf der Geraden
    /// zwischen den Mitten beider Kameras, und zwar so, dass sich jeder Leinwandpunkt auf dem Bildschirm geradlinig bewegt (wie ein Zoom
    /// um einen festen Bildschirmpunkt; bei gleichem Zoom ist es das gleichmäßige Schwenken). Den Versatz einfach zu mischen ließe die
    /// Fahrt schwingen, die Mitte nur linear zu mischen verzerrte die Geschwindigkeit bei großen Zoomunterschieden.
    struct Uebergang: Equatable, Sendable {
        var von: Kamera
        var nach: Kamera
        var viewport: CGRect       // einmal beim Start festgehalten; ändert sich die Größe, einen neuen Übergang (oder Schnitt) beginnen
        var dauer: Double          // Sekunden; 0 = harter Schnitt

        /// `reduziert` (Systemeinstellung „Bewegung reduzieren“) = harter Schnitt: Dauer 0, `kamera(bei:)` liefert immer `nach`.
        init(von: Kamera, nach: Kamera, viewport: CGRect, reduziert: Bool = false) {
            self.von = von; self.nach = nach; self.viewport = viewport
            dauer = reduziert ? 0 : Praesentation.dauer(distanz: Praesentation.distanz(von: von, nach: nach, viewport: viewport))
        }

        /// Kamera zum Zeitanteil `t` (0 … 1). Kleiner als 0 oder 0: genau `von`; 1 und mehr, NaN: genau `nach`. Bei Dauer 0 immer `nach`.
        func kamera(bei t: Double) -> Kamera {
            guard dauer > 0, von.zoom > 0, nach.zoom > 0, von.zoom.isFinite, nach.zoom.isFinite else { return nach }
            if !(t < 1) { return nach }
            if t <= 0 { return von }
            let e = Praesentation.sanft(t)
            let l = log(nach.zoom / von.zoom)
            let zoom = von.zoom * exp(l * e)
            // Anteil des Mittenwegs: linear in 1/Zoom (siehe oben); bei gleichem Zoom (l → 0) einfach e.
            let h = abs(l) < 1e-9 ? e : expm1(-l * e) / expm1(-l)
            let c0 = von.mitte(in: viewport), c1 = nach.mitte(in: viewport)
            let c = CGPoint(x: c0.x + (c1.x - c0.x) * h, y: c0.y + (c1.y - c0.y) * h)
            return Kamera(zoom: zoom, schwenk: CGSize(width: viewport.midX - c.x * zoom, height: viewport.midY - c.y * zoom))
        }

        /// Wie `kamera(bei:)`, mit verstrichenen Sekunden seit dem Start.
        func kamera(nachSekunden s: Double) -> Kamera { dauer > 0 ? kamera(bei: s / dauer) : nach }
    }
}
