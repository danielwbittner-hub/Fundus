import SwiftUI

/// Kanban-Boards als Objekte auf der Leinwand (Ansicht: `Leinwand/BoardObjekt.swift`).
extension AppModell {
    /// Legt das Board in die Mitte des sichtbaren Ausschnitts. Dasselbe Board darf mehrfach liegen.
    func legeBoardAufLeinwand(_ kennung: String) {
        guard let ablage, bereit, praesentation == nil, !kanbanAktiv, let b = kanban.boards.first(where: { $0.id == kennung }) else { return }
        merke()
        let g = BoardMass.startgroesse(b)
        let r = CGRect(x: (leinwandGroesse.width / 2 - schwenk.width) / zoom - g.width / 2,
                       y: (leinwandGroesse.height / 2 - schwenk.height) / zoom - g.height / 2,
                       width: g.width, height: g.height)
        let leinwand = aktivBoard
        Task {
            guard let e = await ablage.fuegeBoard(kennung: b.id, name: b.name, board: leinwand, rahmen: r) else {
                exportMeldung = "Das Board ließ sich nicht auf die Leinwand legen."
                return
            }
            await ablage.setzeInhalt(e.id, name: e.name, inhalt: e.name)   // nur der Name: Suche auf der Leinwand, `indiziert = 1`
            guard leinwand == aktivBoard else { return }
            eintraege.append(e)
            einzelAuswahl(.karte(e.id))
        }
    }
}

extension BoardInhalt {
    /// Ohne die Board-Objekte und ihre Verbindungen (Exporte nach außen).
    var ohneBoards: BoardInhalt {
        let weg = Set(eintraege.filter(\.istKanban).map { Auswahl.karte($0.id) })
        guard !weg.isEmpty else { return self }
        var c = self
        c.eintraege.removeAll(where: \.istKanban)
        c.verbindungen.removeAll { weg.contains($0.von) || weg.contains($0.nach) }
        return c
    }
}
