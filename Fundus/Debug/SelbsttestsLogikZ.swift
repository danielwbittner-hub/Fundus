#if DEBUG
import Foundation

extension Selbsttests {
    /// Hook „Logik-Strang Z (Bedeutungssuche, Tag-Vorschläge)“: jedes Paket trägt hier eine Zeile ein, z. B. `gruppeSammlungen()`
    /// (definiert in einer eigenen Datei `Selbsttests<Thema>.swift`).
    static func gruppenLogikZ() {
        gruppeSemantik()            // Paket 3 Bedeutungssuche: SelbsttestsSemantik.swift
        gruppeSemantikMessung()     // Paket 3: Qualität, Leistung, Migration (SelbsttestsSemantikMessung.swift)
        gruppeTags()                // Paket 4 Tag-Vorschläge: SelbsttestsTags.swift
        gruppeBeschreibung()        // Paket 4: Kurzbeschreibung extraktiv + KI (SelbsttestsTagsBeschreibung.swift)
        gruppeBildanalyse()         // Paket 4: Farben, Motive, Ähnlichkeit, Migration (SelbsttestsTagsBild.swift)
        gruppeGesamtHygiene()       // Zusammenführung: zuletzt – keine Einstellungsdatei hinterlassen (SelbsttestsGesamt.swift)
    }
}
#endif
