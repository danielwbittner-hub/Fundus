import Foundation

/// Macht extrahierten Dokumenttext (PDF/OCR) für Sprachanalyse brauchbar:
/// Silbentrennung am Zeilenende auflösen, hart umbrochene Zeilen zusammenziehen,
/// Leerraum glätten. Überschriften und Absätze bleiben getrennte Zeilen.
enum TagTextaufbereitung {
    private static let satzende = CharacterSet(charactersIn: ".!?:;“”\"»«)")

    static func bereinige(_ roh: String, maxZeichen: Int = 30_000) -> String {
        var text = String(roh.prefix(maxZeichen))
        // „Bewer-\nbung“ → „Bewerbung“, „Social-\nMedia“ → „Social-Media“
        text = text.replacingOccurrences(of: "(\\p{L})-[ \\t]*\\n[ \\t]*(\\p{Ll})", with: "$1$2", options: .regularExpression)
        text = text.replacingOccurrences(of: "(\\p{L})-[ \\t]*\\n[ \\t]*(\\p{Lu})", with: "$1-$2", options: .regularExpression)

        let zeilen = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        // Spaltenbreite des Textes ≈ 90-%-Perzentil der Zeilenlängen
        let laengen = zeilen.map(\.count).sorted()
        let breite = laengen.isEmpty ? 0 : laengen[min(laengen.count - 1, Int(Double(laengen.count) * 0.9))]
        var ergebnis: [String] = []
        var aktuell = ""
        for z in zeilen {
            if z.isEmpty { if !aktuell.isEmpty { ergebnis.append(aktuell); aktuell = "" }; continue }
            if aktuell.isEmpty { aktuell = z; continue }
            // Vorzeile ohne Satzende und fast so lang wie die längsten Zeilen → harter Umbruch
            let endetOffen = aktuell.unicodeScalars.last.map { !satzende.contains($0) } ?? false
            if endetOffen && Double(aktuell.count) >= 0.6 * Double(breite) { aktuell += " " + z }
            else { ergebnis.append(aktuell); aktuell = z }
        }
        if !aktuell.isEmpty { ergebnis.append(aktuell) }
        return ergebnis.joined(separator: "\n")
            .replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
    }
}
