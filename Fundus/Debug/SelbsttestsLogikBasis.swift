#if DEBUG
import Foundation

extension Selbsttests {
    /// Hook „Logik-Strang Basis (P0)“: jedes Paket trägt hier eine Zeile ein, z. B. `gruppeSammlungen()`
    /// (definiert in einer eigenen Datei `Selbsttests<Thema>.swift`).
    static func gruppenLogikBasis() {
        gruppeBasisBlob()               // Fundus/Debug/SelbsttestsBasis.swift
        gruppeBasisAblage()
        gruppeBasisVorabsicherung()
        gruppeGesamt()                  // Zusammenführung: Sicherung über VACUUM INTO, Journal-Modus der Tests (SelbsttestsGesamt.swift)
    }
}
#endif
