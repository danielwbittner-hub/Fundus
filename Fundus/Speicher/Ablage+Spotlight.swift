import Foundation

// Zugänge der Ablage für die Spotlight-Anbindung (Fundus/Logik/Spotlight). Nur LESEN, nie ein Schema ändern. Gelesen werden nur
// Leinwand-ID/-Name und von Karten ID, Leinwand, Name, Tags, Kommentar und der Dateiname der Vorschau – nie `volltext`, nie `pfad`.
extension Ablage {
    /// Alle Leinwände und Karten der Sammlung, so wie Spotlight sie bekommen soll.
    func spotlightZeilen() -> [SpotlightZeile] { Ablage.spotlightZeilen(in: db) }

    /// Statisch, damit der Selbsttest sie auch mit seiner eigenen Lese-Verbindung (`Selbsttests.kontext.db`) aufrufen kann.
    nonisolated static func spotlightZeilen(in db: Datenbank) -> [SpotlightZeile] {
        let leinwaende = db.lies("SELECT id, name FROM board ORDER BY id") { z in
            SpotlightZeile(art: .leinwand, id: z.ganz(0), boardID: z.ganz(0), boardName: z.text(1),
                           titel: z.text(1), tags: "", kommentar: "", vorschau: nil)
        }
        let karten = db.lies("""
            SELECT e.id, e.board_id, b.name, e.name, e.tags, e.kommentar, e.vorschau
            FROM eintrag e JOIN board b ON b.id = e.board_id WHERE e.pfad NOT LIKE 'fundus-board://%' ORDER BY e.id
        """) { z in karteZeile(z) }
        return leinwaende + karten
    }

    /// Einzelne Karten (für gespeicherte Kurzbefehle): nur die, die es noch gibt.
    func spotlightKarten(ids: [Int]) -> [SpotlightZeile] {
        guard !ids.isEmpty else { return [] }
        let platz = Array(repeating: "?", count: ids.count).joined(separator: ",")
        return db.lies("""
            SELECT e.id, e.board_id, b.name, e.name, e.tags, e.kommentar, e.vorschau
            FROM eintrag e JOIN board b ON b.id = e.board_id WHERE e.id IN (\(platz)) AND e.pfad NOT LIKE 'fundus-board://%' ORDER BY e.id
        """, ids.map { .ganz($0) }) { z in Ablage.karteZeile(z) }
    }

    /// Gibt es die Karte noch, und liegt sie noch auf dieser Leinwand? (Für veraltete Spotlight-Treffer.)
    func eintragVorhanden(_ id: Int, board: Int) -> Bool {
        !db.lies("SELECT 1 FROM eintrag WHERE id=? AND board_id=?", [.ganz(id), .ganz(board)]) { $0.ganz(0) }.isEmpty
    }

    private nonisolated static func karteZeile(_ z: Datenbank.Zeile) -> SpotlightZeile {
        SpotlightZeile(art: .karte, id: z.ganz(0), boardID: z.ganz(1), boardName: z.text(2),
                       titel: z.text(3), tags: z.text(4), kommentar: z.text(5), vorschau: z.textOpt(6))
    }
}
