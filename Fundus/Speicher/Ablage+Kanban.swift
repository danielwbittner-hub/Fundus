import Foundation

/// Kanban-Boards in der Bibliothek. Rein additiv: eigene Tabellen `kanban_*`, die ältere Versionen nicht anfassen
/// (die Tabelle `board` sind die Leinwände).
extension Ablage {
    @discardableResult
    private func kanbanSchema() -> Bool {
        stelleSchemaSicher(tabelle: "kanban_karte_label", [
            "CREATE TABLE IF NOT EXISTS kanban_board(id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', erstellt REAL NOT NULL DEFAULT 0)",
            """
            CREATE TABLE IF NOT EXISTS kanban_spalte(id TEXT PRIMARY KEY,
              board_id TEXT NOT NULL REFERENCES kanban_board(id) ON DELETE CASCADE,
              name TEXT NOT NULL DEFAULT '', erledigt INTEGER NOT NULL DEFAULT 0, reihenfolge INTEGER NOT NULL DEFAULT 0)
            """,
            """
            CREATE TABLE IF NOT EXISTS kanban_karte(id TEXT PRIMARY KEY,
              spalte_id TEXT NOT NULL REFERENCES kanban_spalte(id) ON DELETE CASCADE,
              titel TEXT NOT NULL DEFAULT '', notiz TEXT NOT NULL DEFAULT '', faellig TEXT,
              archiviert INTEGER NOT NULL DEFAULT 0, erstellt REAL NOT NULL DEFAULT 0, reihenfolge INTEGER NOT NULL DEFAULT 0)
            """,
            """
            CREATE TABLE IF NOT EXISTS kanban_label(id TEXT PRIMARY KEY,
              board_id TEXT NOT NULL REFERENCES kanban_board(id) ON DELETE CASCADE,
              name TEXT NOT NULL DEFAULT '', farbe INTEGER NOT NULL DEFAULT 0, reihenfolge INTEGER NOT NULL DEFAULT 0)
            """,
            """
            CREATE TABLE IF NOT EXISTS kanban_karte_label(
              karte_id TEXT NOT NULL REFERENCES kanban_karte(id) ON DELETE CASCADE,
              label_id TEXT NOT NULL REFERENCES kanban_label(id) ON DELETE CASCADE,
              PRIMARY KEY(karte_id, label_id))
            """,
        ])
    }

    /// Eigener Aufruf neben `kanbanSchema`: Bibliotheken aus der ersten Board-Version haben diese Tabelle noch nicht.
    @discardableResult
    private func verweisSchema() -> Bool {
        stelleSchemaSicher(tabelle: "kanban_verweis", [
            """
            CREATE TABLE IF NOT EXISTS kanban_verweis(id TEXT PRIMARY KEY,
              board_id TEXT NOT NULL REFERENCES kanban_board(id) ON DELETE CASCADE,
              karte_id TEXT REFERENCES kanban_karte(id) ON DELETE CASCADE,
              pfad TEXT NOT NULL DEFAULT '', lesezeichen TEXT, ordner INTEGER NOT NULL DEFAULT 0, reihenfolge INTEGER NOT NULL DEFAULT 0)
            """,
        ])
    }

    private func hatTabelle(_ name: String) -> Bool {
        !db.lies("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [.text(name)]) { $0.ganz(0) }.isEmpty
    }

    /// Alle Boards samt Inhalt. Legt nichts an: Wer keine Boards nutzt, dessen Bibliothek bleibt, wie sie ist.
    func ladeKanban() -> [KanbanBoard] {
        guard hatTabelle("kanban_karte_label") else { return [] }

        var verweiseJeKarte: [String: [KanbanVerweis]] = [:], verweiseJeBoard: [String: [KanbanVerweis]] = [:]
        if hatTabelle("kanban_verweis") {
            for (board, karte, v) in db.lies("SELECT board_id,karte_id,id,pfad,lesezeichen,ordner FROM kanban_verweis ORDER BY reihenfolge", [], {
                ($0.text(0), $0.textOpt(1), KanbanVerweis(id: $0.text(2), pfad: $0.text(3), lesezeichen: $0.textOpt(4), istOrdner: $0.ganz(5) != 0))
            }) {
                if let karte { verweiseJeKarte[karte, default: []].append(v) } else { verweiseJeBoard[board, default: []].append(v) }
            }
        }

        var labelsJeKarte: [String: Set<String>] = [:]
        for (karte, label) in db.lies("SELECT karte_id,label_id FROM kanban_karte_label", [], { ($0.text(0), $0.text(1)) }) {
            labelsJeKarte[karte, default: []].insert(label)
        }
        var karten: [String: [KanbanKarte]] = [:]
        for (spalte, k) in db.lies("SELECT spalte_id,id,titel,notiz,faellig,archiviert,erstellt FROM kanban_karte ORDER BY reihenfolge", [], {
            ($0.text(0), KanbanKarte(id: $0.text(1), titel: $0.text(2), notiz: $0.text(3), faellig: $0.textOpt(4),
                                     archiviert: $0.ganz(5) != 0, erstellt: $0.komma(6)))
        }) {
            var karte = k
            karte.labels = labelsJeKarte[k.id] ?? []
            karte.verweise = verweiseJeKarte[k.id] ?? []
            karten[spalte, default: []].append(karte)
        }
        var spalten: [String: [KanbanSpalte]] = [:]
        for (board, s) in db.lies("SELECT board_id,id,name,erledigt FROM kanban_spalte ORDER BY reihenfolge", [], {
            ($0.text(0), KanbanSpalte(id: $0.text(1), name: $0.text(2), erledigt: $0.ganz(3) != 0))
        }) {
            var spalte = s
            spalte.karten = karten[s.id] ?? []
            spalten[board, default: []].append(spalte)
        }
        var labels: [String: [KanbanLabel]] = [:]
        for (board, l) in db.lies("SELECT board_id,id,name,farbe FROM kanban_label ORDER BY reihenfolge", [], {
            ($0.text(0), KanbanLabel(id: $0.text(1), name: $0.text(2), farbe: $0.ganz(3)))
        }) { labels[board, default: []].append(l) }

        return db.lies("SELECT id,name,erstellt FROM kanban_board ORDER BY erstellt, id", [], {
            KanbanBoard(id: $0.text(0), name: $0.text(1), erstellt: $0.komma(2))
        }).map { b in
            var board = b
            board.spalten = spalten[b.id] ?? []
            board.labels = labels[b.id] ?? []
            board.verweise = verweiseJeBoard[b.id] ?? []
            return board
        }
    }

    /// Schreibt EIN Board als Ganzes (alles oder nichts). Einfügen-oder-Ändern statt Löschen+Einfügen: An den Zeilen dürfen später
    /// Verknüpfungen hängen (`ON DELETE CASCADE`).
    /// shortcut: schreibt auch bei kleinen Änderungen das ganze Board; erst bei tausenden Karten je Board spürbar.
    func speichereKanban(_ b: KanbanBoard) -> Bool {
        guard kanbanSchema(), verweisSchema() else { return false }
        return db.inTransaktion {
            db.schreibe("INSERT INTO kanban_board(id,name,erstellt) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name",
                        [.text(b.id), .text(b.name), .komma(b.erstellt)])
            // Board-Objekte auf den Leinwänden führen den Namen mit: sonst fände die Suche dort den alten.
            let objekt: [Datenbank.Wert] = [.text(b.name), .text(Eintrag.kanbanPraefix + b.id), .text(b.name)]
            db.schreibe("UPDATE volltext SET name=?1, inhalt=?1 WHERE rowid IN (SELECT id FROM eintrag WHERE pfad=?2 AND name<>?3)", objekt)
            db.schreibe("UPDATE eintrag SET name=?1 WHERE pfad=?2 AND name<>?3", objekt)
            for (i, l) in b.labels.enumerated() {
                db.schreibe("""
                    INSERT INTO kanban_label(id,board_id,name,farbe,reihenfolge) VALUES(?,?,?,?,?)
                    ON CONFLICT(id) DO UPDATE SET name=excluded.name, farbe=excluded.farbe, reihenfolge=excluded.reihenfolge
                """, [.text(l.id), .text(b.id), .text(l.name), .ganz(l.farbe), .ganz(i)])
            }
            let bekannteLabels = Set(b.labels.map(\.id))
            for (s, spalte) in b.spalten.enumerated() {
                db.schreibe("""
                    INSERT INTO kanban_spalte(id,board_id,name,erledigt,reihenfolge) VALUES(?,?,?,?,?)
                    ON CONFLICT(id) DO UPDATE SET name=excluded.name, erledigt=excluded.erledigt, reihenfolge=excluded.reihenfolge
                """, [.text(spalte.id), .text(b.id), .text(spalte.name), .ganz(spalte.erledigt ? 1 : 0), .ganz(s)])
                for (i, k) in spalte.karten.enumerated() {
                    db.schreibe("""
                        INSERT INTO kanban_karte(id,spalte_id,titel,notiz,faellig,archiviert,erstellt,reihenfolge) VALUES(?,?,?,?,?,?,?,?)
                        ON CONFLICT(id) DO UPDATE SET spalte_id=excluded.spalte_id, titel=excluded.titel, notiz=excluded.notiz,
                          faellig=excluded.faellig, archiviert=excluded.archiviert, reihenfolge=excluded.reihenfolge
                    """, [.text(k.id), .text(spalte.id), .text(k.titel), .text(k.notiz), k.faellig.map { .text($0) } ?? .leer,
                          .ganz(k.archiviert ? 1 : 0), .komma(k.erstellt), .ganz(i)])
                    db.schreibe("DELETE FROM kanban_karte_label WHERE karte_id=?", [.text(k.id)])
                    for label in k.labels where bekannteLabels.contains(label) {
                        db.schreibe("INSERT INTO kanban_karte_label(karte_id,label_id) VALUES(?,?)", [.text(k.id), .text(label)])
                    }
                }
            }
            // Verknüpfungen nach den Karten (Fremdschlüssel).
            let karten = b.spalten.flatMap(\.karten)
            let verweise = b.verweise.enumerated().map { (String?.none, $0.offset, $0.element) }
                + karten.flatMap { k in k.verweise.enumerated().map { (String?.some(k.id), $0.offset, $0.element) } }
            for (karte, i, v) in verweise {
                db.schreibe("""
                    INSERT INTO kanban_verweis(id,board_id,karte_id,pfad,lesezeichen,ordner,reihenfolge) VALUES(?,?,?,?,?,?,?)
                    ON CONFLICT(id) DO UPDATE SET board_id=excluded.board_id, karte_id=excluded.karte_id, pfad=excluded.pfad,
                      lesezeichen=excluded.lesezeichen, ordner=excluded.ordner, reihenfolge=excluded.reihenfolge
                """, [.text(v.id), .text(b.id), karte.map { .text($0) } ?? .leer, .text(v.pfad), v.lesezeichen.map { .text($0) } ?? .leer,
                      .ganz(v.istOrdner ? 1 : 0), .ganz(i)])
            }
            raeume("kanban_verweis", "SELECT id FROM kanban_verweis WHERE board_id=?", board: b.id, behalte: Set(verweise.map(\.2.id)))
            // Was nicht mehr im Board steht, fällt weg – erst Karten, dann Spalten (die Kaskade nähme sonst verschobene Karten mit).
            raeume("kanban_karte", "SELECT k.id FROM kanban_karte k JOIN kanban_spalte s ON s.id=k.spalte_id WHERE s.board_id=?",
                   board: b.id, behalte: Set(b.spalten.flatMap { $0.karten.map(\.id) }))
            raeume("kanban_spalte", "SELECT id FROM kanban_spalte WHERE board_id=?", board: b.id, behalte: Set(b.spalten.map(\.id)))
            raeume("kanban_label", "SELECT id FROM kanban_label WHERE board_id=?", board: b.id, behalte: bekannteLabels)
        }
    }

    private func raeume(_ tabelle: String, _ vorhandene: String, board: String, behalte: Set<String>) {
        for id in db.lies(vorhandene, [.text(board)], { $0.text(0) }) where !behalte.contains(id) {
            db.schreibe("DELETE FROM \(tabelle) WHERE id=?", [.text(id)])
        }
    }

    func loescheKanban(_ id: String) -> Bool {
        guard kanbanSchema() else { return false }
        return db.schreibe("DELETE FROM kanban_board WHERE id=?", [.text(id)])
    }
}
