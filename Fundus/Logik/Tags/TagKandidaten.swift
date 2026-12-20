import Foundation

/// Gemeinsames Format aller Vorschlagsquellen (Text, Bild, Farbe, ähnliche Karten) und die Regeln, die gelten, bevor etwas gespeichert
/// oder angezeigt wird. Rein, ohne Datenbank und ohne Oberfläche → selbsttestbar. (Paket 4, Werkzeuge/logik/p4-tags.md)
enum TagKandidaten {

    struct Kandidat: Equatable, Sendable {
        let tag: String      // genau EIN Token
        let score: Double    // 0…1, quellenübergreifend vergleichbar skaliert (nur zum Ordnen, nie anzeigen)
        let quelle: String   // "text" | "bild" | "farbe" | "aehnlich"
    }

    /// Macht aus einem Rohbegriff genau ein Tag: Trenner von `Eintrag.zerlegeTags` (Leerraum, Komma, „#“)
    /// werden zu „-“, Randzeichen entfernt, 2…40 Zeichen, mindestens ein Buchstabe. Nil = unbrauchbar.
    static func token(_ roh: String) -> String? {
        // Weiche Trennstriche und Nullbreiten-Zeichen (Kategorie „Format“, typisch aus PDF-Text) entfernen, nicht trennen.
        let ohneFormat = String(String.UnicodeScalarView(roh.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        let trenner = CharacterSet(charactersIn: ",#").union(.whitespacesAndNewlines).union(.controlCharacters)
        let teile = ohneFormat.components(separatedBy: trenner).filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
        let t = teile.joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-.;:!?\"„“”'’()[]"))
        guard (2...40).contains(t.count), t.contains(where: \.isLetter) else { return nil }
        return t
    }

    /// Normalisiert, entfernt bereits vergebene und abgelehnte Tags (Groß-/Kleinschreibung egal), behält je Tag
    /// den besten Score und liefert absteigend sortiert höchstens `maximal` Vorschläge.
    static func bereinige(_ kandidaten: [Kandidat], vorhanden: [String], abgelehnt: Set<String> = [],
                          maximal: Int = 12) -> [Kandidat] {
        let tabu = Set(vorhanden.map { $0.lowercased() }).union(abgelehnt.map { $0.lowercased() })
        var bester: [String: Kandidat] = [:]
        for k in kandidaten {
            guard let t = token(k.tag), !tabu.contains(t.lowercased()) else { continue }
            if (bester[t.lowercased()]?.score ?? -1) < k.score { bester[t.lowercased()] = Kandidat(tag: t, score: k.score, quelle: k.quelle) }
        }
        return bester.values.sorted { $0.score != $1.score ? $0.score > $1.score : $0.tag < $1.tag }
            .prefix(maximal).map { $0 }
    }

    // MARK: Adapter der Quellen

    static func aus(schluesselwoerter: [TagSchluesselwoerter.Treffer]) -> [Kandidat] {
        schluesselwoerter.map { Kandidat(tag: $0.wort, score: $0.score, quelle: "text") }
    }

    static func aus(bild: [TagBildanalyse.Vorschlag]) -> [Kandidat] {
        bild.map { Kandidat(tag: $0.tag, score: Double($0.score), quelle: "bild") }
    }

    /// Farben nur als Zusatz: bunte ab 12 % Flächenanteil (höchstens zwei); Schwarz/Weiß/Grau nur, wenn nichts
    /// Buntes da ist und die Fläche zu mindestens 70 % so aussieht (Logos auf Weiß wären sonst immer „weiß“).
    static func aus(farben: [TagFarben.Farbe]) -> [Kandidat] {
        let bunt = farben.filter { !TagFarben.neutral.contains($0.name) && $0.anteil >= 0.12 }.prefix(2)
        if !bunt.isEmpty { return bunt.map { Kandidat(tag: $0.name, score: $0.anteil * 0.6, quelle: "farbe") } }
        if let n = farben.first, TagFarben.neutral.contains(n.name), n.anteil >= 0.7 {
            return [Kandidat(tag: n.name, score: n.anteil * 0.6, quelle: "farbe")]
        }
        return []
    }
}
