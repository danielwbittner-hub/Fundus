#if DEBUG
import Foundation

extension Selbsttests {
    /// Hook „Logik-Strang X (Sammlungen, Präsentation)“: jedes Paket trägt hier eine Zeile ein, z. B. `gruppeSammlungen()`
    /// (definiert in einer eigenen Datei `Selbsttests<Thema>.swift`).
    static func gruppenLogikX() {
        gruppeSammlungen()              // Fundus/Debug/SelbsttestsSammlungen.swift (Paket 1)
        gruppeVersionen()               // Fundus/Debug/SelbsttestsVersionen.swift
        gruppeAktivitaet()              // Fundus/Debug/SelbsttestsAktivitaet.swift
        gruppePraesentation()           // Fundus/Debug/SelbsttestsPraesentation.swift (Paket 7)
    }
}
#endif
