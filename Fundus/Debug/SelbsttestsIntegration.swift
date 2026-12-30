#if DEBUG
import Foundation

extension Selbsttests {
    /// Hook „Oberflächen-Integration“: jedes Paket trägt hier eine Zeile ein, z. B. `gruppeSammlungen()`
    /// (definiert in einer eigenen Datei `Selbsttests<Thema>.swift`).
    static func gruppenIntegration() {
        gruppeSammlungenUI()            // U1: Fundus/Debug/SelbsttestsSammlungenUI.swift
        gruppeSemantikUI()              // U2: Fundus/Debug/SelbsttestsSemantikUI.swift
        gruppeVorschlaegeUI()           // U3: Fundus/Debug/SelbsttestsVorschlaegeUI.swift
        gruppePraesentationUI()         // U4: Fundus/Debug/SelbsttestsPraesentationUI.swift
        gruppeHTMLExportUI()            // U5: Fundus/Debug/SelbsttestsHTMLExportUI.swift
        gruppeSyncUI()                  // U6: Fundus/Debug/SelbsttestsSyncUI.swift
        gruppeSpotlightUI()             // U7: Fundus/Debug/SelbsttestsSpotlightUI.swift
        gruppeUndoUI()                  // U8: Fundus/Debug/SelbsttestsUndo.swift
        gruppeNeuUI()                   // U9: Fundus/Debug/SelbsttestsNeuUI.swift
        gruppeNachbessernUI()           // Nachbesserung 1.3: Fundus/Debug/SelbsttestsNachbessern2.swift
        gruppeBetrachter()              // Betrachter-Geometrie gegen die App: Fundus/Debug/SelbsttestsBetrachter.swift
        gruppeNachbessernR2()           // Nachbesserung 1.3, Runde 2: Fundus/Debug/SelbsttestsNachbessernR2.swift
        gruppeMail()                    // Mail-Verknüpfungen: Fundus/Debug/SelbsttestsMail.swift
        gruppeLeinwandLink(); gruppeWiedervorlage(); gruppeSchnellablage()            // Links auf Leinwände: Fundus/Debug/SelbsttestsLeinwandLink.swift
        gruppeKanban()                  // Kanban-Boards: Fundus/Debug/SelbsttestsKanban.swift
        gruppeVerknuepfungen()          // Dateikarten wiederfinden: Fundus/Debug/SelbsttestsVerknuepfungen.swift
        gruppeVorschauTeilen()          // Nach 1.5: Fundus/Debug/SelbsttestsBericht2.swift
        gruppeOfficeText(); gruppeReparatur(); gruppeDienst(); gruppeNeueFunktionen(); gruppeKleines(); gruppeMarkierungZiehen()
    }
}
#endif
