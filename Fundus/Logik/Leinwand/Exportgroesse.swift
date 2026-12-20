import CoreGraphics

/// Größenbremse des PNG-Exports und des Drucks: Ein Bild über ca. 64 Megapixel (256 MB Pixelspeicher, dazu die TIFF-Zwischenstufe) oder
/// mit einer Kante über 16 384 px scheitert in `ImageRenderer` ohne Fehlermeldung oder braucht mehrere GB. Dann sinkt die Skala,
/// bis das Bild passt; unter `kleinsteSkala` lohnt ein PNG nicht mehr (die Meldung verweist auf PDF). Reine Rechnung, vom Selbsttest geprüft.
enum Exportgroesse {
    static let hoechstKante = 16_384.0
    static let hoechstPixel = 64_000_000.0
    static let kleinsteSkala = 0.25

    enum Ergebnis: Equatable {
        case voll(Double)                       // der Wunsch passt
        case gekuerzt(skala: Double)            // kleinere Skala als gewünscht
        case zuGross                            // selbst bei `kleinsteSkala` zu groß

        /// Die zu rendernde Skala; nil = nicht rendern.
        var skala: Double? {
            switch self {
            case .voll(let s), .gekuerzt(let s): return s
            case .zuGross: return nil
            }
        }
    }

    static func skala(fuer groesse: CGSize, wunsch: Double = 2) -> Ergebnis {
        let w = max(Double(groesse.width), 1), h = max(Double(groesse.height), 1)
        let passend = min(wunsch, hoechstKante / max(w, h), (hoechstPixel / (w * h)).squareRoot())
        if passend >= wunsch { return .voll(wunsch) }
        return passend >= kleinsteSkala ? .gekuerzt(skala: passend) : .zuGross
    }

    /// Satz für die Rückmeldung, wenn gekürzt wurde (leer = nichts zu sagen).
    static func hinweis(_ e: Ergebnis, wunsch: Double = 2) -> String {
        guard case .gekuerzt(let s) = e else { return "" }
        return "Zu groß für die volle Auflösung – mit \(Int((s / wunsch * 100).rounded())) % exportiert."
    }
}
