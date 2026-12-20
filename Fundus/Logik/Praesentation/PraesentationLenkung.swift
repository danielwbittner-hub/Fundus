import CoreGraphics
import Foundation

extension Praesentation {
    /// Wo die Präsentation steht und wie man darin weitergeht. Wertetyp: die Oberfläche hält ihn als `@Published` und ruft die
    /// Methoden auf; sie liefern `true`, wenn die Folie gewechselt hat. An den Enden bleibt es stehen (kein Umlauf): dann ist das
    /// Ergebnis `false`, und die Oberfläche entscheidet, ob sie dort beendet.
    struct Lenkung: Equatable, Sendable {
        private(set) var folien: [Folie]
        private(set) var index = 0     // 0-basiert; bei leerer Folge 0

        /// `beginnBei` = `Rahmen.id` der ersten Folie (z. B. der aktive Bereich); unbekannt oder nil: die erste Folie.
        init(folien: [Folie], beginnBei rahmenID: Int? = nil) {
            self.folien = folien
            if let id = rahmenID, let i = folien.firstIndex(where: { $0.rahmenID == id }) { index = i }
        }

        var anzahl: Int { folien.count }
        var aktuell: Folie? { folien.indices.contains(index) ? folien[index] : nil }
        /// Bei leerer Folge beides wahr: Es gibt weder davor noch danach etwas.
        var istErste: Bool { index == 0 }
        var istLetzte: Bool { index >= folien.count - 1 }
        /// „3 / 12“, bei leerer Folge „0 / 0“.
        var fortschritt: String { "\(folien.isEmpty ? 0 : index + 1) / \(folien.count)" }

        @discardableResult mutating func naechste() -> Bool { setze(index + 1) }
        @discardableResult mutating func vorherige() -> Bool { setze(index - 1) }
        /// Sprung zur Folie `nummer` (1-basiert, wie in der Anzeige „3 / 12“); außerhalb 1 … Anzahl gilt die nächstliegende.
        @discardableResult mutating func springe(zu nummer: Int) -> Bool { setze(min(max(nummer, 1), folien.count) - 1) }

        private mutating func setze(_ neu: Int) -> Bool {
            guard !folien.isEmpty else { return false }
            let ziel = min(max(neu, 0), folien.count - 1)
            guard ziel != index else { return false }
            index = ziel
            return true
        }
    }

    /// Was eine Taste während der Präsentation bedeutet.
    enum Befehl: Equatable, Sendable {
        case weiter, zurueck, erste, letzte
        case schwarz       // Bild schwarz schalten und wieder zurück („B“ oder „.“)
        case beenden
    }

    /// Taste → Befehl, wie in PowerPoint/Keynote. `taste` = `NSEvent.keyCode`, `zeichen` = `charactersIgnoringModifiers` (klein oder groß),
    /// `umschalt` = ⇧ gedrückt, `andereModifikatoren` = ⌘, ⌃ oder ⌥ gedrückt (dann nie ein Befehl: ⌘Q, ⌘W … gehören dem System; die Bits
    /// `.function`/`.numericPad` der Pfeiltasten dürfen NICHT dazu zählen). nil = keine Präsentationstaste.
    /// → →/↓/Bild↓/Return/Enter/Leertaste = weiter; ←/↑/Bild↑/Rückschritt/⇧Leertaste = zurück; Pos1/Ende = erste/letzte; Esc = beenden.
    static func befehl(taste: UInt16, zeichen: String = "", umschalt: Bool = false, andereModifikatoren: Bool = false) -> Befehl? {
        guard !andereModifikatoren else { return nil }
        switch taste {
        case 124, 125, 121, 36, 76: return .weiter
        case 49: return umschalt ? .zurueck : .weiter
        case 123, 126, 116, 51: return .zurueck
        case 115: return .erste
        case 119: return .letzte
        case 53: return .beenden
        default: return ["b", "."].contains(zeichen.lowercased()) ? .schwarz : nil
        }
    }
}
