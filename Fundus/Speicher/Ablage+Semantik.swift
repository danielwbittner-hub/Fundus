import Foundation

/// Datenbankzugriffe der Bedeutungssuche (Paket 3, Muster: Werkzeuge/logik/p0-basis.md). Die Tabelle `vektor` ist abgeleitet:
/// Sie lässt sich jederzeit neu berechnen, räumt sich über ON DELETE CASCADE selbst auf (Löschen, Undo) und hat keine Wirkung
/// auf Version 1.2, die sie einfach ignoriert. Alle Methoden sind kurz (Karten werden in kleinen Seiten gelesen), damit andere
/// Zugriffe auf die Ablage nie lange warten; das Rechnen (Texte, Hash, Einbettung) geschieht NICHT hier, sondern in der Facade.
extension Ablage {
    /// Legt die Tabelle an, falls sie fehlt. Nur die schreibenden Methoden und der Abgleich rufen das auf: Eine ausgeschaltete
    /// Bedeutungssuche ändert die Datenbank nie (Lesemethoden liefern bei fehlender Tabelle einfach 0 bzw. leer).
    func semantikSchemaSicher() {
        stelleSchemaSicher(tabelle: "vektor", [
            """
            CREATE TABLE IF NOT EXISTS vektor(
              eintrag_id INTEGER PRIMARY KEY REFERENCES eintrag(id) ON DELETE CASCADE,
              modell TEXT NOT NULL,        -- Modell, Revision, Dimension, Rezept (SemantikModell.kennung)
              dim INTEGER NOT NULL,
              daten BLOB NOT NULL,         -- dim × Float32, L2-normiert, Speicherabbild
              quellhash TEXT NOT NULL,     -- Semantik.quellHash des Einbettungstextes
              stand REAL NOT NULL DEFAULT 0
            );
            """,
            "CREATE INDEX IF NOT EXISTS vektor_modell ON vektor(modell);",
        ])
    }

    // MARK: Abgleich

    private static let kartenAbfrage = """
        SELECT e.id, e.name, e.endung, e.tags, e.kommentar, substr(t.inhalt, 1, 2000), v.modell, v.quellhash
        FROM eintrag e JOIN volltext t ON t.rowid = e.id LEFT JOIN vektor v ON v.eintrag_id = e.id
        """

    private func semantikKarten(_ rest: String, _ werte: [Datenbank.Wert]) -> [Semantik.Kartenzeile] {
        db.lies(Ablage.kartenAbfrage + " WHERE e.pfad NOT LIKE 'fundus-board://%' AND " + rest, werte) { z in
            Semantik.Kartenzeile(id: z.ganz(0), name: z.text(1), endung: z.text(2), tags: z.text(3), kommentar: z.text(4),
                                 inhalt: z.text(5), modell: z.textOpt(6), quellhash: z.textOpt(7))
        }
    }

    /// Ein Stück des Abgleichs: höchstens `seite` Karten MIT Volltextzeile und ID > `ab` (aufsteigend), mit Textanfang und Vektorstand.
    /// (Nicht nach `indiziert` filtern: Duplikate tragen den kopierten Volltext, aber `indiziert` = 0.) Leer = Ende. Nur Rohdaten:
    /// Die Entscheidung trifft `Semantik.pruefe` außerhalb des Actors.
    func semantikSeite(ab: Int, seite: Int) -> [Semantik.Kartenzeile] {
        semantikSchemaSicher()
        return semantikKarten("e.id > ? ORDER BY e.id LIMIT ?", [.ganz(ab), .ganz(seite)])
    }

    /// Eine einzelne Karte (nach Text-, Tag- oder Kommentaränderung); nil, wenn es sie nicht mehr gibt oder sie noch keinen Volltext hat.
    func semantikKarte(_ id: Int) -> Semantik.Kartenzeile? {
        semantikSchemaSicher()
        return semantikKarten("e.id = ?", [.ganz(id)]).first
    }

    // MARK: Vektoren

    /// Schreibt (ersetzt) den Vektor einer Karte; tut nichts, wenn die Karte inzwischen gelöscht wurde (kein Fremdschlüsselfehler).
    @discardableResult
    func semantikSetzeVektor(_ id: Int, modell: String, vektor: [Float], quellhash: String) -> Bool {
        semantikSchemaSicher()
        return db.schreibe("""
            INSERT OR REPLACE INTO vektor(eintrag_id,modell,dim,daten,quellhash,stand)
            SELECT ?,?,?,?,?,? WHERE EXISTS(SELECT 1 FROM eintrag WHERE id=?)
        """, [.ganz(id), .text(modell), .ganz(vektor.count), .daten(Semantik.daten(vektor)), .text(quellhash),
              .komma(Date().timeIntervalSince1970), .ganz(id)])
    }

    func semantikLoescheVektor(_ id: Int) {
        db.schreibe("DELETE FROM vektor WHERE eintrag_id=?", [.ganz(id)])
    }

    /// Löscht höchstens `seite` Vektoren und meldet, wie viele WIRKLICH gelöscht wurden (0 = nichts mehr da, auch ohne Tabelle, oder das
    /// Löschen scheiterte: schreibgeschützt, Datenträger voll – sonst liefe `while … > 0` endlos). In Stücken, damit „alles löschen“ bei
    /// 10.000 Karten den Actor nicht am Stück belegt.
    func semantikLoescheSeite(_ seite: Int) -> Int {
        let n = db.lies("SELECT COUNT(*) FROM (SELECT 1 FROM vektor LIMIT ?)", [.ganz(seite)]) { $0.ganz(0) }.first ?? 0
        guard n > 0, db.schreibe("DELETE FROM vektor WHERE eintrag_id IN (SELECT eintrag_id FROM vektor LIMIT ?)", [.ganz(seite)]) else { return 0 }
        return db.lies("SELECT changes()") { $0.ganz(0) }.first ?? 0
    }

    /// Anzahl gespeicherter Vektoren; mit `modell` nur die des aktuellen Modells (nil = alle). Legt nie die Tabelle an.
    func semantikAnzahl(modell: String? = nil) -> Int {
        if let modell { return db.lies("SELECT COUNT(*) FROM vektor WHERE modell=?", [.text(modell)]) { $0.ganz(0) }.first ?? 0 }
        return db.lies("SELECT COUNT(*) FROM vektor") { $0.ganz(0) }.first ?? 0
    }

    /// Anzahl der Karten mit Volltext – die grobe Obergrenze dessen, was einen Vektor bekommen kann (Bildkarten ohne Text nicht).
    func semantikIndizierteKarten() -> Int {
        db.lies("SELECT COUNT(*) FROM eintrag WHERE indiziert = 1 AND pfad NOT LIKE 'fundus-board://%'") { $0.ganz(0) }.first ?? 0
    }

    /// Ein Stück der Vektoren des Modells (ID > `ab`, aufsteigend) für den Aufbau der Matrix im Speicher. Zeilen anderer Modelle fehlen.
    func semantikLadeSeite(modell: String, ab: Int, seite: Int) -> [(id: Int, daten: Data)] {
        db.lies("SELECT eintrag_id, daten FROM vektor WHERE modell=? AND eintrag_id > ? ORDER BY eintrag_id LIMIT ?",
                [.text(modell), .ganz(ab), .ganz(seite)]) { (id: $0.ganz(0), daten: $0.daten(1)) }
    }

    // MARK: Suche

    /// Welche dieser Karten gibt es noch? (Die Matrix im Speicher kennt Löschungen und Undo nicht.)
    func semantikVorhandene(_ ids: [Int]) -> Set<Int> {
        guard !ids.isEmpty else { return [] }
        return Set(db.lies("SELECT id FROM eintrag WHERE id IN (\(ids.map(String.init).joined(separator: ",")))") { $0.ganz(0) })
    }

    /// ODER-verknüpfte Volltextsuche, nach bm25 sortiert (Zutat für den Hybrid; `suche` bleibt die UND-Suche). Ohne FTS5
    /// (Ersatztabelle) schlägt das MATCH fehl: leere Liste, die Bedeutungssuche läuft dann allein.
    func semantikRanglisteOder(_ text: String, grenze: Int = Semantik.listenLaenge) -> [Int] {
        guard let q = Semantik.ftsOder(text) else { return [] }
        return db.lies("SELECT rowid FROM volltext WHERE volltext MATCH ? ORDER BY bm25(volltext) LIMIT ?",
                       [.text(q), .ganz(grenze)]) { $0.ganz(0) }
    }

    /// Die Karten zu diesen IDs als Schnellsuche-Treffer (alle Leinwände), in der Reihenfolge der IDs; unbekannte IDs fehlen.
    func semantikTreffer(_ ids: [Int]) -> [GlobalTreffer] {
        guard !ids.isEmpty else { return [] }
        let zeilen = db.lies("""
            SELECT e.id, e.board_id, b.name, e.name, e.pfad, e.kategorie, e.tags
            FROM eintrag e JOIN board b ON b.id = e.board_id
            WHERE e.id IN (\(ids.map(String.init).joined(separator: ",")))
        """) { z in
            GlobalTreffer(id: z.ganz(0), boardID: z.ganz(1), boardName: z.text(2), name: z.text(3), pfad: z.text(4),
                          kategorie: .gespeichert(z.text(5), pfad: z.text(4)), tags: z.text(6))
        }
        let nachID = Dictionary(zeilen.map { ($0.id, $0) }, uniquingKeysWith: { erste, _ in erste })
        return ids.compactMap { nachID[$0] }
    }
}
