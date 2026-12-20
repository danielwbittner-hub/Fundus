#if DEBUG
import Foundation

extension Selbsttests {
    /// Hook „Logik-Strang Y (Sync-Schutz, HTML-Export, Spotlight/Intents)“: jedes Paket trägt hier eine Zeile ein, z. B. `gruppeSammlungen()`
    /// (definiert in einer eigenen Datei `Selbsttests<Thema>.swift`).
    static func gruppenLogikY() {
        gruppeSyncDatenbank()           // Paket P2 Sync-Schutz: Fundus/Debug/SelbsttestsSyncDatenbank.swift
        gruppeSyncLogik()               // … SelbsttestsSyncLogik.swift
        gruppeSyncAblauf()              // … SelbsttestsSyncAblauf.swift
        gruppeHTMLExport()              // Paket P5 HTML-Export: Fundus/Debug/SelbsttestsHTMLExport.swift
        gruppeSpotlight()               // Paket P6 Spotlight/Intents: Fundus/Debug/SelbsttestsSpotlight.swift
        gruppeSpotlightDienst()         // … SelbsttestsSpotlightDienst.swift
    }
}
#endif
