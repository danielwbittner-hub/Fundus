import Foundation
import SQLite3

/// Zeiten einer Karte, die `Eintrag` nicht trägt (Sekunden seit 1970, 0 = unbekannt) – für Filter auf der Leinwand.
struct SammlungZeiten: Equatable, Sendable {
    var erstellt: Double
    var dateiGeaendert: Double
}

// MARK: Datenbank-Ebene (auch auf einer eigenen Lese-Verbindung nutzbar, z. B. in Selbsttests)

extension Sammlungen {
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Macht `fundus_falte(text)` und `fundus_tags(text)` an dieser Verbindung bekannt – die SQL-Auswertung braucht sie, weil
    /// SQLite nur ASCII klein schreiben kann. Mehrfaches Aufrufen schadet nicht. Die Funktionen leben nur an der Verbindung und
    /// stehen nie im gespeicherten Schema (kein View, Trigger, Index): Version 1.2 öffnet die Datei weiterhin. Nicht innerhalb einer
    /// laufenden Abfrage derselben Verbindung aufrufen.
    static func registriereFunktionen(db: Datenbank) {
        guard let griff = db.lies("SELECT 1", [], { sqlite3_db_handle($0.stmt) }).first.flatMap({ $0 }) else { return }
        let flags = SQLITE_UTF8 | SQLITE_DETERMINISTIC
        sqlite3_create_function_v2(griff, "fundus_falte", 1, flags, nil, { ctx, _, argv in
            let b = Sammlungen.text(argv)
            Sammlungen.antworte(ctx, Sammlungen.falteASCII(b) ?? Array(Sammlungen.falte(String(decoding: b, as: UTF8.self)).utf8))
        }, nil, nil, nil)
        sqlite3_create_function_v2(griff, "fundus_tags", 1, flags, nil, { ctx, _, argv in
            let b = Sammlungen.text(argv)
            Sammlungen.antworte(ctx, Sammlungen.tagKetteASCII(b) ?? Array(Sammlungen.tagKette(String(decoding: b, as: UTF8.self)).utf8))
        }, nil, nil, nil)
    }

    /// Text des ersten Arguments bis zum ersten Nullbyte (wie `String(cString:)` beim Lesen der Zeilen); NULL = leer.
    private static func text(_ argv: UnsafeMutablePointer<OpaquePointer?>?) -> UnsafeBufferPointer<UInt8> {
        guard let wert = argv?[0], let p = sqlite3_value_text(wert) else { return UnsafeBufferPointer(start: nil, count: 0) }
        return UnsafeBufferPointer(start: p, count: strlen(UnsafeRawPointer(p).assumingMemoryBound(to: CChar.self)))
    }

    private static func antworte(_ ctx: OpaquePointer?, _ bytes: [UInt8]) {
        if bytes.isEmpty { sqlite3_result_text(ctx, "", 0, transient); return }
        bytes.withUnsafeBufferPointer { p in
            sqlite3_result_text(ctx, UnsafeRawPointer(p.baseAddress!).assumingMemoryBound(to: CChar.self), Int32(p.count), transient)
        }
    }

    /// Leinwand-, Mappen- und Bereichs-IDs werden nach dem Löschen NEU vergeben (`INTEGER PRIMARY KEY` ohne AUTOINCREMENT; das Schema darf
    /// nur wachsen). Eine gespeicherte Bedingung mit einer ID, die gerade neu vergeben wird, meinte darum zwingend das GELÖSCHTE Ziel – Undo
    /// stellt es mit seiner alten ID wieder her und läuft nie über diese Funktion. Sie wird stillgelegt: `art` wird zu `art~geloescht`, alles
    /// andere bleibt. Damit trifft sie nie (wie jede unbekannte Bedingung) und bleibt beim Speichern erhalten. Die Tabelle `sammlung` wird
    /// hier nie angelegt; gibt es sie nicht, geschieht nichts.
    static func legeNeuVergebeneZieleStill(db: Datenbank, leinwaende: [Int] = [], mappen: [Int] = [], bereiche: [Int] = []) {
        let ziele = ["leinwand": Set(leinwaende), "mappe": Set(mappen), "bereich": Set(bereiche)]
        guard ziele.values.contains(where: { !$0.isEmpty }),
              !db.lies("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sammlung'", [], { $0.ganz(0) }).isEmpty else { return }
        for (id, text) in db.lies("SELECT id,abfrage FROM sammlung", [], { ($0.ganz(0), $0.text(1)) }) {
            guard var abfrage = SammlungAbfrage.aus(json: text) else { continue }
            var geaendert = false
            for i in abfrage.bedingungen.indices {
                let b = abfrage.bedingungen[i]
                var art = "", ziel: Int?
                switch b.art {
                case .leinwand(let z): art = "leinwand"; ziel = z
                case .mappe(let z): art = "mappe"; ziel = z
                case .bereich(let z): art = "bereich"; ziel = z
                default: continue
                }
                guard let ziel, ziele[art]?.contains(ziel) == true, case .objekt(var o) = b.json else { continue }
                o["art"] = .text(art + "~geloescht")
                abfrage.bedingungen[i] = SammlungBedingung(.unbekannt(.objekt(o)))
                geaendert = true
            }
            if geaendert { db.schreibe("UPDATE sammlung SET abfrage=? WHERE id=?", [.text(abfrage.json), .ganz(id)]) }
        }
    }

    /// IDs der Karten, die `abfrage` trifft (Auswertung in SQL). `limit` nil = alle.
    static func ids(db: Datenbank, _ abfrage: SammlungAbfrage, jetzt: Date = Date(), sortierung: SammlungSortierung = .id, limit: Int? = nil) -> [Int] {
        let (wo, werte) = SammlungSQL.wo(abfrage, jetzt: jetzt)
        return db.lies("SELECT e.id FROM eintrag e WHERE \(wo) ORDER BY \(SammlungSQL.sortierung(sortierung)) LIMIT ?",
                       werte + [.ganz(limit ?? -1)]) { $0.ganz(0) }
    }

    static func anzahl(db: Datenbank, _ abfrage: SammlungAbfrage, jetzt: Date = Date()) -> Int {
        let (wo, werte) = SammlungSQL.wo(abfrage, jetzt: jetzt)
        return db.lies("SELECT COUNT(*) FROM eintrag e WHERE \(wo)", werte) { $0.ganz(0) }.first ?? 0
    }

    /// Karten, die `abfrage` trifft (Filter in SQL), samt Leinwandname, Zeiten und Bereichen. `abfrage` = leeres „alle“ liefert die ganze Bibliothek.
    static func karten(db: Datenbank, _ abfrage: SammlungAbfrage, jetzt: Date = Date(), sortierung: SammlungSortierung = .id, limit: Int? = nil) -> [SammlungKarte] {
        let (wo, werte) = SammlungSQL.wo(abfrage, jetzt: jetzt)
        var rahmenJeLeinwand: [Int: [Rahmen]] = [:]
        for (board, r) in db.lies("SELECT board_id,id,x,y,breite,hoehe FROM rahmen ORDER BY id", [], { z in
            (z.ganz(0), Rahmen(id: z.ganz(1), name: "", x: z.komma(2), y: z.komma(3), breite: z.komma(4), hoehe: z.komma(5), farbe: 0, reihenfolge: 0))
        }) { rahmenJeLeinwand[board, default: []].append(r) }
        return db.lies("""
            SELECT e.id,e.board_id,COALESCE(b.name,''),e.pfad,e.name,e.endung,e.kategorie,e.groesse,e.tags,e.kommentar,
                   COALESCE(e.lesezeichen,'') <> '',e.farbe,e.farbhex,e.zustand = 'defekt',e.ordner_id,
                   e.x,e.y,e.breite,e.hoehe,e.erstellt,e.datei_geaendert
            FROM eintrag e LEFT JOIN board b ON b.id = e.board_id
            WHERE \(wo) ORDER BY \(SammlungSQL.sortierung(sortierung)) LIMIT ?
        """, werte + [.ganz(limit ?? -1)]) { z in
            let board = z.ganz(1)
            return SammlungKarte(
                id: z.ganz(0), boardID: board, leinwand: z.text(2), pfad: z.text(3), name: z.text(4), endung: z.text(5), kategorie: z.text(6),
                groesse: z.ganz(7), tags: z.text(8), kommentar: z.text(9), hatLesezeichen: z.ganz(10) != 0, farbe: z.ganz(11),
                farbhex: z.textOpt(12), defekt: z.ganz(13) != 0, mappeID: z.ganzOpt(14),
                bereichIDs: bereichIDs(x: z.komma(15), y: z.komma(16), breite: z.komma(17), hoehe: z.komma(18), in: rahmenJeLeinwand[board] ?? []),
                erstellt: z.komma(19), dateiGeaendert: z.komma(20))
        }
    }
}

// MARK: Ablage

extension Ablage {
    /// Schema des Themas (Tabelle `sammlung`, rein additiv) und die SQL-Funktionen der Verbindung – am Anfang jeder Methode des Themas.
    private func schemaSammlungen() {
        stelleSchemaSicher(tabelle: "sammlung", [
            """
            CREATE TABLE IF NOT EXISTS sammlung(
              id INTEGER PRIMARY KEY,
              name TEXT NOT NULL,
              symbol TEXT NOT NULL DEFAULT '',
              abfrage TEXT NOT NULL,
              reihenfolge INTEGER NOT NULL DEFAULT 0,
              erstellt REAL NOT NULL DEFAULT 0
            )
            """,
        ])
        Sammlungen.registriereFunktionen(db: db)
    }

    // MARK: gespeicherte Sammlungen

    /// Alle gespeicherten Sammlungen in der Reihenfolge der Seitenleiste. Eine unlesbare gespeicherte Abfrage kommt als `trifftNie` zurück
    /// (die Zeile bleibt unverändert, solange niemand ihre Abfrage ersetzt).
    func sammlungen() -> [Sammlung] {
        schemaSammlungen()
        return db.lies("SELECT id,name,symbol,abfrage,reihenfolge,erstellt FROM sammlung ORDER BY reihenfolge, id") { z in
            Sammlung(id: z.ganz(0), name: z.text(1), symbol: z.text(2), abfrage: SammlungAbfrage.aus(json: z.text(3)) ?? .trifftNie,
                     reihenfolge: z.ganz(4), erstellt: z.komma(5))
        }
    }

    /// Legt eine Sammlung ans Ende der Liste. Ein leerer Name (nur Leerraum) legt nichts an.
    @discardableResult
    func legeSammlungAn(name: String, symbol: String = "", abfrage: SammlungAbfrage, jetzt: Date = Date()) -> Sammlung? {
        schemaSammlungen()
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, db.schreibe("""
            INSERT INTO sammlung(name,symbol,abfrage,reihenfolge,erstellt)
            VALUES(?,?,?,(SELECT COALESCE(MAX(reihenfolge), -1) + 1 FROM sammlung),?)
        """, [.text(n), .text(symbol), .text(abfrage.json), .komma(jetzt.timeIntervalSince1970)]) else { return nil }
        return sammlungen().first { $0.id == db.letzteID }
    }

    /// Ändert, was angegeben ist (nil = unverändert), in einer Anweisung. false bei leerem Namen oder unbekannter ID.
    @discardableResult
    func aendereSammlung(_ id: Int, name: String? = nil, symbol: String? = nil, abfrage: SammlungAbfrage? = nil) -> Bool {
        schemaSammlungen()
        let n = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if n?.isEmpty == true { return false }
        guard db.schreibe("UPDATE sammlung SET name=COALESCE(?,name), symbol=COALESCE(?,symbol), abfrage=COALESCE(?,abfrage) WHERE id=?",
                          [n.map { .text($0) } ?? .leer, symbol.map { .text($0) } ?? .leer, abfrage.map { .text($0.json) } ?? .leer, .ganz(id)])
        else { return false }
        return db.lies("SELECT changes()") { $0.ganz(0) }.first == 1
    }

    func loescheSammlung(_ id: Int) {
        schemaSammlungen()
        db.schreibe("DELETE FROM sammlung WHERE id=?", [.ganz(id)])
    }

    /// Neue Reihenfolge der Seitenleiste: `ids` zuerst (unbekannte und doppelte werden übergangen), nicht genannte Sammlungen folgen
    /// in ihrer bisherigen Reihenfolge. Alles in einer Transaktion (`false` = zurückgerollt, die Reihenfolge blieb die alte).
    @discardableResult
    func ordneSammlungen(_ ids: [Int]) -> Bool {
        schemaSammlungen()
        let vorhanden = db.lies("SELECT id FROM sammlung ORDER BY reihenfolge, id") { $0.ganz(0) }
        let menge = Set(vorhanden)
        var gesehen = Set<Int>()
        let neu = (ids + vorhanden).filter { menge.contains($0) && gesehen.insert($0).inserted }
        return db.inTransaktion {
            for (i, id) in neu.enumerated() { db.schreibe("UPDATE sammlung SET reihenfolge=? WHERE id=?", [.ganz(i), .ganz(id)]) }
        }
    }

    // MARK: Auswertung über die ganze Bibliothek

    /// IDs der Karten (aller Leinwände), die `abfrage` trifft. Der schnelle Weg für Filter und Zähler.
    func sammlungIDs(_ abfrage: SammlungAbfrage, sortierung: SammlungSortierung = .id, limit: Int? = nil, jetzt: Date = Date()) -> [Int] {
        schemaSammlungen()
        return Sammlungen.ids(db: db, abfrage, jetzt: jetzt, sortierung: sortierung, limit: limit)
    }

    func sammlungKarten(_ abfrage: SammlungAbfrage, sortierung: SammlungSortierung = .id, limit: Int? = nil, jetzt: Date = Date()) -> [SammlungKarte] {
        schemaSammlungen()
        return Sammlungen.karten(db: db, abfrage, jetzt: jetzt, sortierung: sortierung, limit: limit)
    }

    func sammlungAnzahl(_ abfrage: SammlungAbfrage, jetzt: Date = Date()) -> Int {
        schemaSammlungen()
        return Sammlungen.anzahl(db: db, abfrage, jetzt: jetzt)
    }

    /// Trefferzahl je gespeicherter Sammlung (für die Seitenleiste), Schlüssel = Sammlungs-ID.
    func sammlungAnzahlen(jetzt: Date = Date()) -> [Int: Int] {
        Dictionary(uniqueKeysWithValues: sammlungen().map { ($0.id, Sammlungen.anzahl(db: db, $0.abfrage, jetzt: jetzt)) })
    }

    /// Dateiname der Vorschau je Karte (nur Karten, die eine haben) – für die Listen der Seitenleiste.
    func vorschauNamen(_ ids: [Int]) -> [Int: String] {
        guard !ids.isEmpty else { return [:] }
        return Dictionary(uniqueKeysWithValues: db.lies("SELECT id,vorschau FROM eintrag WHERE vorschau IS NOT NULL AND id IN (\(ids.map(String.init).joined(separator: ",")))") {
            ($0.ganz(0), $0.text(1))
        })
    }

    /// Die Spalten, die die Versions-Erkennung braucht, für die ganze Bibliothek (schlank: ohne Tags, Kommentare, Bereiche),
    /// dazu die Leinwand jeder Karte (Schlüssel = Karten-ID) für den Sprung.
    func versionsKarten() -> (karten: [VersionsKarte], boards: [Int: Int]) {
        var boards: [Int: Int] = [:]
        let karten = db.lies("SELECT id,name,endung,datei_geaendert,groesse,pfad,board_id FROM eintrag WHERE endung <> ''") { z -> VersionsKarte in
            boards[z.ganz(0)] = z.ganz(6)
            return VersionsKarte(id: z.ganz(0), name: z.text(1), endung: z.text(2), geaendert: z.komma(3) > 0 ? Date(timeIntervalSince1970: z.komma(3)) : nil,
                                 groesse: z.ganz(4), pfad: z.text(5))
        }
        return (karten, boards)
    }

    /// Trägt die Änderungszeit der Dateien nach (Schlüssel = Karten-ID, Wert = Sekunden seit 1970). Geschrieben wird nur bei
    /// Abweichung von mehr als 1 s, alles in einer Transaktion; ohne Abweichung öffnet sich keine. `false` = Schreiben gescheitert.
    @discardableResult
    func trageDateiZeitenNach(_ zeiten: [Int: Double]) -> Bool {
        guard !zeiten.isEmpty else { return true }
        let alt = Dictionary(uniqueKeysWithValues: db.lies("SELECT id,datei_geaendert FROM eintrag WHERE id IN (\(zeiten.keys.map(String.init).joined(separator: ",")))") {
            ($0.ganz(0), $0.komma(1))
        })
        let abweichend = zeiten.filter { id, z in alt[id].map { abs($0 - z) > 1 } ?? false }
        guard !abweichend.isEmpty else { return true }
        return db.inTransaktion {
            for (id, z) in abweichend { db.schreibe("UPDATE eintrag SET datei_geaendert=? WHERE id=?", [.komma(z), .ganz(id)]) }
        }
    }

    /// Hinzufüge- und Änderungsdatum der Karten einer Leinwand, Schlüssel = Karten-ID (für `SammlungAbfrage.filtere` auf der Leinwand).
    func sammlungZeiten(board: Int) -> [Int: SammlungZeiten] {
        schemaSammlungen()
        return Dictionary(uniqueKeysWithValues: db.lies("SELECT id,erstellt,datei_geaendert FROM eintrag WHERE board_id=?", [.ganz(board)]) {
            ($0.ganz(0), SammlungZeiten(erstellt: $0.komma(1), dateiGeaendert: $0.komma(2)))
        })
    }
}
