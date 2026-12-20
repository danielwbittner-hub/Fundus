import Foundation

/// Gemeinsame Bausteine für Erweiterungen der Ablage: Jedes Thema (Sammlungen, Sync-Schutz, Tags …) schreibt seine Datenbankzugriffe
/// in eine EIGENE Datei `Ablage+<Thema>.swift` als `extension Ablage` und ändert `Ablage.swift` nicht. Dort laufen alle Methoden im
/// Actor; die Datenbankverbindung heißt `db`. Muster mit lauffähigem Beispiel: Werkzeuge/logik/p0-basis.md
extension Ablage {
    /// Ordner der Bibliothek (Fundus.db, .vorschau, .erfasst, Sperrdatei …). Ohne `await` lesbar. Nicht `ordner`: so heißt schon der Leser der Mappen.
    nonisolated var dbOrdner: URL { dbURL.deletingLastPathComponent() }

    /// Legt das Schema eines Themas an, falls es fehlt – am Anfang JEDER öffentlichen Methode des Themas aufrufen (eine kleine Funktion
    /// je Thema, die dies tut). `tabelle` = eine Tabelle des Themas, an der man erkennt, dass es schon da ist; `ddl` = die
    /// Anweisungen, EINE je Element (`CREATE TABLE/INDEX IF NOT EXISTS …`, rein additiv, abgeleitete Tabellen mit
    /// `REFERENCES eintrag(id) ON DELETE CASCADE`). Alles oder nichts (eine Transaktion). Kostet bei vorhandenem Schema eine
    /// Abfrage; ohne Zustand, darum auch nach Rollback einer äußeren Transaktion oder gelöschter Tabelle selbstheilend.
    /// Gibt false zurück, wenn das Anlegen scheitert (z. B. schreibgeschützt oder Datenträger voll): Das Thema bleibt dann ohne Tabellen.
    @discardableResult
    func stelleSchemaSicher(tabelle: String, _ ddl: [String]) -> Bool {
        let da = db.lies("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [.text(tabelle)]) { $0.ganz(0) }
        if !da.isEmpty { return true }
        return db.inTransaktion { for anweisung in ddl { db.schreibe(anweisung) } }   // ein Fehler rollt alles zurück
    }

    /// Alle Leinwände samt Inhalt (Karten, Mappen, Notizen, Verbindungen, Bereiche) in EINEM Actor-Aufruf – für Auswertungen und
    /// Exporte quer über die Bibliothek. Bei sehr großen Bibliotheken lieber je Leinwand `ladeBoard(_:)` aufrufen: Der Actor
    /// gibt dazwischen frei, und das Speichern der Leinwand wartet nicht auf einen langen Lauf.
    func alleBoardInhalte() -> [(board: BoardInfo, inhalt: BoardInhalt)] {
        alleBoards().map { (board: $0, inhalt: ladeBoard($0.id)) }
    }
}
