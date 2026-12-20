import Foundation
import CoreGraphics
import CryptoKit

/// Eine Karte der Warteschlange der Analyse.
struct TagAuftrag: Sendable, Equatable {
    let id: Int
    let name: String
    let vorschau: String?      // Dateiname der Vorschau in `.vorschau/` (nil = noch keine)
}

/// Was nach dem Indizieren einer Karte berechnet wird – rein (ohne Datenbank, ohne Oberfläche), damit testbar. Die Facade
/// `Tagassistent` schreibt das Ergebnis über die Ablage und vermerkt den Analysestand. (Paket 4, Werkzeuge/logik/p4-tags.md)
enum TagAnalyse {

    struct Ergebnis: Sendable {
        /// je Quelle ("text", "bild", "farbe"); eine leere Liste heißt „analysiert, nichts gefunden“ und löscht alte Vorschläge dieser Quelle
        var vorschlaege: [String: [TagKandidaten.Kandidat]] = [:]
        var beschreibung: (text: String, quelle: String)?
        var vektor: [Float]?
    }

    /// Version hochzählen = alle Karten werden still im Hintergrund neu analysiert.
    static let signaturText = "text-v1"
    static let signaturBild = "bild-v1-vision\(TagBildanalyse.klassifikationsRevision)"
    static let signaturKI = "ki-v1"
    static let vektorRevision = TagBildanalyse.featurePrintRevision
    /// So viel vom Volltext (ohne Tag-Präfix) sieht die Textanalyse.
    static let maxTextZeichen = 30_000

    /// Text → Schlagwörter und extraktive Kurzbeschreibung. `text`: der EXTRAHIERTE Text ohne vorangestellte Tags (sonst
    /// dominieren die vorhandenen Tags die Gewichtung). Leerer Text → „analysiert, nichts gefunden“.
    static func text(name: String, text: String, haeufigkeit: TagSchluesselwoerter.Haeufigkeit) -> Ergebnis {
        var erg = Ergebnis()
        let treffer = TagSchluesselwoerter.extrahiere(text: text, dateiname: name, haeufigkeit: haeufigkeit)
        erg.vorschlaege["text"] = TagKandidaten.aus(schluesselwoerter: treffer)
        erg.beschreibung = TagKurzbeschreibung.kurzbeschreibung(text: text, schluesselwoerter: treffer).map { ($0, "extraktiv") }
        return erg
    }

    /// Bild → Motive (Vision, deutsche Label-Tabelle), dominante Farben, Feature Print. `bild`: die Vorschau (bis 512 px).
    /// nil, wenn Vision gar nichts geliefert hat (Fehler, Modell fehlt): Das ist kein „nichts gefunden“ – `klassifiziere` liefert bei
    /// Erfolg immer die ganze Taxonomie –, die Karte bleibt dann offen und wird beim nächsten Lauf noch einmal versucht.
    static func bild(_ bild: CGImage) -> Ergebnis? {
        let beobachtungen = TagBildanalyse.klassifiziere(bild)
        let vektor = TagBildanalyse.featurePrint(bild)
        guard !beobachtungen.isEmpty || vektor != nil else { return nil }
        var erg = Ergebnis()
        erg.vorschlaege["bild"] = TagKandidaten.aus(bild: TagBildanalyse.vorschlaege(aus: beobachtungen))
        erg.vorschlaege["farbe"] = TagKandidaten.aus(farben: TagFarben.dominanteFarben(bild))
        erg.vektor = vektor
        return erg
    }

    /// Fingerabdruck des analysierten Textes samt Dateiname (der Name geht in die Schlagwörter ein): Ändert sich einer von beiden, ist die
    /// Textanalyse einer Karte veraltet (`Tagassistent.aktualisiere`). Ohne Namen (`""`) wie bisher nur der Text.
    static func texthash(_ text: String, name: String = "") -> String {
        SHA256.hash(data: Data((name.isEmpty ? text : name + "\n" + text).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Faktor auf die Pause zwischen zwei Karten: ×4 im Energiesparmodus, ×8 ab `thermalState` serious; beides zusammen multipliziert sich.
    static func pausenFaktor(energiesparmodus: Bool, thermisch: ProcessInfo.ThermalState) -> Int {
        (energiesparmodus ? 4 : 1) * (thermisch.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? 8 : 1)
    }

    /// Wann die schwere Stufe (KI-Beschreibung, 1–5 s je Karte) gar nicht läuft: Energiesparmodus oder Hitze.
    static var pausenGrund: String? {
        let p = ProcessInfo.processInfo
        if p.isLowPowerModeEnabled { return "Energiesparmodus" }
        if p.thermalState == .serious || p.thermalState == .critical { return "Gerät ist zu warm" }
        return nil
    }
}
