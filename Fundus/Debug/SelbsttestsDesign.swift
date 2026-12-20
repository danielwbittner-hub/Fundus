#if DEBUG
import Foundation

extension Selbsttests {
    /// Hook „Redesign-Strang“: jedes Paket trägt hier eine Zeile ein, z. B. `gruppeSammlungen()`
    /// (definiert in einer eigenen Datei `Selbsttests<Thema>.swift`).
    static func gruppenDesign() {
        gruppeWaechter()
        gruppeDesignKontrast()          // Fundus/Debug/SelbsttestsDesignKontrast.swift
        gruppeChrome()                  // Fundus/Debug/SelbsttestsChrome.swift
        gruppeObjekte()                 // Fundus/Debug/SelbsttestsObjekte.swift
        gruppeNachbessern()             // Fundus/Debug/SelbsttestsNachbessern.swift
    }
}
#endif
