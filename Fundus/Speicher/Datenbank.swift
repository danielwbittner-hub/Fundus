import Foundation
import SQLite3
import os

/// Ein sehr schlanker Aufsatz auf SQLite – gerade genug, um Anweisungen mit
/// Parametern auszuführen und Zeilen zu lesen. Bewusst ohne Fremdpaket: die
/// Bibliothek steckt schon im System. Vorbild: Tafel (whiteboard/Mac-App).
///
/// Nicht nebenläufig: alle Zugriffe laufen über den Akteur `Ablage`.
final class Datenbank {
    private var griff: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private static let log = Logger(subsystem: "de.dwbkd.fundus", category: "datenbank")
    /// Eine Änderung kam nicht in die Datei (`object` = ihr Pfad) – die App sagt es im Banner.
    static let schreibfehler = Notification.Name("FundusSchreibfehler")
    private let pfad: String
    private func meldeSchreibfehler() { NotificationCenter.default.post(name: Datenbank.schreibfehler, object: pfad) }
    private var inTx = false      // läuft gerade eine Transaktion?
    private var txKaputt = false  // schlug darin eine Anweisung fehl? → ROLLBACK
    private var ungesichert = false   // seit dem letzten vollständigen Checkpoint geschrieben?
    /// Zeitpunkt der letzten eigenen Änderung an der Datei (Schreiben oder Checkpoint) – Grundlage von Ruhe-Checkpoint und Dateiwache.
    private(set) var letzteAenderung = Date.distantPast

    /// WAL: schnell, aber -wal/-shm daneben. DELETE: keine Nebendateien (für Sync-Ordner, Doku: Werkzeuge/logik/p2-sync.md).
    enum Journal { case wal, delete }
    /// Tatsächlicher Modus der Datei nach dem Öffnen (ein gewünschter Wechsel kann scheitern, siehe `init`).
    private(set) var journal = Journal.delete

    /// `journal`: gewünschter Modus. **nil = Modus der Datei nicht anfassen** – Pflicht für jede Zweitverbindung (Selbsttest,
    /// Poller): ein `PRAGMA journal_mode=WAL` auf einer ruhenden DELETE-Datei schaltet sie sonst für alle um (gemessen, E14).
    /// Der Wechsel braucht exklusiven Zugriff und scheitert still, solange eine zweite Verbindung die Datei offen hält:
    /// maßgeblich ist darum `self.journal` nach dem Öffnen, nicht der Wunsch.
    init(pfad: String, journal: Journal? = nil) throws {
        self.pfad = pfad
        if sqlite3_open(pfad, &griff) != SQLITE_OK {
            throw fehler("Datenbank ließ sich nicht öffnen")
        }
        exec("PRAGMA busy_timeout=3000;")
        // Ohne diese Probe wirkt eine gesperrte/defekte/nicht lesbare Datei wie eine LEERE Bibliothek.
        let probe = lies("SELECT count(*) FROM sqlite_master;", []) { $0.ganz(0) }
        if probe.isEmpty {
            let f = fehler("Datenbank ist nicht lesbar")
            schliesse()
            throw f
        }
        // Apples SQLite lässt -wal/-shm nach dem Schließen liegen (PERSIST_WAL=1, gemessen); aus → sie verschwinden.
        // Vor dem Moduswechsel setzen, sonst bleibt beim Wechsel nach DELETE ein altes -shm liegen (gemessen, E7b).
        var persist: Int32 = 0
        sqlite3_file_control(griff, "main", SQLITE_FCNTL_PERSIST_WAL, &persist)
        if let journal { exec(journal == .wal ? "PRAGMA journal_mode=WAL;" : "PRAGMA journal_mode=DELETE;") }
        exec("PRAGMA foreign_keys=ON;")
        self.journal = lies("PRAGMA journal_mode;", []) { $0.text(0) }.first == "wal" ? .wal : .delete
    }

    deinit { schliesse() }

    /// Sauber beenden: sqlite3_close macht den letzten Checkpoint, danach liegt nur noch Fundus.db im Ordner.
    /// Beim App-Ende läuft deinit nicht – deshalb vor dem Beenden ausdrücklich aufrufen. Danach scheitern alle Aufrufe ohne Absturz.
    func schliesse() {
        guard griff != nil else { return }
        sqlite3_close_v2(griff); griff = nil
    }

    /// Anweisung ohne Rückgabe. Gibt zurück, ob sie fehlerfrei lief.
    @discardableResult
    func exec(_ sql: String) -> Bool {
        guard griff != nil else { return false }   // nach schliesse(): sqlite3_exec(NULL) würde abstürzen
        ungesichert = true; letzteAenderung = Date()
        let ok = sqlite3_exec(griff, sql, nil, nil, nil) == SQLITE_OK
        if !ok && inTx { txKaputt = true }   // wie bei `schreibe`: ein Fehler mitten in der Transaktion kippt sie ganz
        return ok
    }

    @discardableResult
    func schreibe(_ sql: String, _ werte: [Wert] = []) -> Bool {
        guard let stmt = bereite(sql, werte) else { if inTx { txKaputt = true }; return false }
        defer { sqlite3_finalize(stmt) }
        ungesichert = true; letzteAenderung = Date()
        let ok = sqlite3_step(stmt) == SQLITE_DONE
        if !ok {
            if inTx { txKaputt = true }
            Datenbank.log.error("DB-Schreibfehler (Code \(self.fehlercode(), privacy: .public)): \(self.fehlertext(), privacy: .private)")
            meldeSchreibfehler()
        }
        return ok
    }

    /// Letzte vergebene rowid (nach einem INSERT).
    var letzteID: Int { griff == nil ? 0 : Int(sqlite3_last_insert_rowid(griff)) }

    /// Meldung des zuletzt fehlgeschlagenen Aufrufs – direkt nach dem Fehler lesen, sie wird vom nächsten Aufruf überschrieben.
    var letzteFehlermeldung: String { fehlertext() }

    func lies<T>(_ sql: String, _ werte: [Wert] = [], _ je: (Zeile) -> T) -> [T] {
        guard let stmt = bereite(sql, werte) else { return [] }
        defer { sqlite3_finalize(stmt) }
        var ergebnis: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            ergebnis.append(je(Zeile(stmt: stmt)))
        }
        return ergebnis
    }

    /// Wie lange ein COMMIT auf fremde Leser wartet (DELETE-Modus: `VACUUM INTO` der Sicherung, andere Verbindungen). Jeder Versuch
    /// wartet schon selbst `busy_timeout` (3 s); danach wird zurückgerollt und der Fehler gemeldet. Nur für Tests änderbar.
    var commitGeduld: TimeInterval = 20

    /// Führt `arbeit` in einer Transaktion aus. `true` = festgeschrieben. Schlägt darin eine Anweisung fehl, wird die GESAMTE
    /// Transaktion zurückgerollt statt einen halb geschriebenen Zustand zu committen (`false`). Lässt sie sich nicht beginnen
    /// (ein fremder Schreiber hält die Datei länger als `busy_timeout`), läuft `arbeit` NICHT und es gibt `false`: Einzelne
    /// Schreibzugriffe ohne Transaktion könnten halb gelingen. Scheitert das COMMIT (ein Leser hält die Datei länger als
    /// `commitGeduld`), wird zurückgerollt – nie bleibt eine offene Transaktion zurück, die alle späteren Schreibzugriffe
    /// stillschweigend aufnähme und beim Schließen verlöre. Verschachtelt gerufen gehört `arbeit` zur äußeren Transaktion
    /// (Ergebnis dann: bisher kein Fehler); über deren Ausgang entscheidet allein der äußere Aufruf.
    @discardableResult
    func inTransaktion(_ arbeit: () -> Void) -> Bool {
        guard griff != nil else { return false }
        if inTx { arbeit(); return !txKaputt }
        if sqlite3_get_autocommit(griff) == 0 {   // Rest einer gescheiterten Transaktion: sonst landet alles Weitere darin
            Datenbank.log.error("Offene Transaktion vorgefunden und zurückgerollt.")
            exec("ROLLBACK;")
        }
        guard exec("BEGIN IMMEDIATE;") else {
            Datenbank.log.error("Transaktion nicht begonnen (Code \(self.fehlercode(), privacy: .public)).")
            meldeSchreibfehler()
            return false
        }
        inTx = true; txKaputt = false
        arbeit()
        inTx = false
        if txKaputt {
            exec("ROLLBACK;")
            Datenbank.log.error("Transaktion zurückgerollt (Schreibfehler).")
            return false
        }
        // SQLITE_BUSY lässt die Transaktion offen: erneut versuchen, solange noch eine läuft und die Geduld reicht.
        let ende = Date().addingTimeInterval(commitGeduld)
        var ok = exec("COMMIT;")
        while !ok, sqlite3_get_autocommit(griff) == 0, Date() < ende { ok = exec("COMMIT;") }
        if !ok {
            let code = fehlercode()
            if sqlite3_get_autocommit(griff) == 0 { exec("ROLLBACK;") }
            Datenbank.log.error("COMMIT gescheitert (Code \(code, privacy: .public)), zurückgerollt.")
            meldeSchreibfehler()
        }
        return ok
    }

    /// Nextcloud-Freundlich: WAL in die Hauptdatei zurückschreiben, damit nur
    /// eine konsistente Datei synchronisiert wird. Gibt false zurück, wenn der
    /// Checkpoint nicht vollständig war (busy=1, z. B. fremder Leser) oder scheiterte.
    /// Im DELETE-Modus gibt es nichts zu tun (true).
    @discardableResult
    func checkpoint() -> Bool {
        guard journal == .wal else { ungesichert = false; return true }
        let busy = lies("PRAGMA wal_checkpoint(TRUNCATE);", []) { $0.ganz(0) }.first
        ungesichert = busy != 0; letzteAenderung = Date()
        return busy == 0
    }

    /// Ruhe-Checkpoint (periodisch aufrufen): sobald seit `ruhe` Sekunden nichts mehr geschrieben wurde,
    /// liegt alles in Fundus.db – ein Sync-Client sieht dann einen vollständigen Stand (gemessen: 1–4 ms).
    /// Ein unvollständiger Checkpoint wird erst nach der nächsten Ruhepause wiederholt.
    func checkpointFallsRuhig(nach ruhe: TimeInterval = 5) {
        guard ungesichert, !inTx, Date().timeIntervalSince(letzteAenderung) >= ruhe else { return }
        checkpoint()
    }

    // MARK: intern

    private func bereite(_ sql: String, _ werte: [Wert]) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(griff, sql, -1, &stmt, nil) == SQLITE_OK else {
            Datenbank.log.error("SQL nicht vorbereitet (Code \(self.fehlercode(), privacy: .public)): \(self.fehlertext(), privacy: .private)")   // `lies` meldete sonst nur „leer“
            return nil
        }
        for (i, w) in werte.enumerated() {
            let pos = Int32(i + 1)
            switch w {
            case .text(let s): sqlite3_bind_text(stmt, pos, s, -1, Datenbank.transient)
            case .ganz(let n): sqlite3_bind_int64(stmt, pos, Int64(n))
            case .komma(let d): sqlite3_bind_double(stmt, pos, d)
            case .leer:        sqlite3_bind_null(stmt, pos)
            case .daten(let d):
                // Ein leeres `Data` hat keine baseAddress und würde als NULL gebunden → leerer BLOB ausdrücklich über zeroblob.
                let r = d.isEmpty ? sqlite3_bind_zeroblob(stmt, pos, 0)
                    : d.withUnsafeBytes { sqlite3_bind_blob64(stmt, pos, $0.baseAddress, UInt64(d.count), Datenbank.transient) }
                if r != SQLITE_OK {   // nie still NULL schreiben
                    Datenbank.log.error("BLOB ließ sich nicht binden (Code \(self.fehlercode(), privacy: .public))")
                    sqlite3_finalize(stmt)
                    return nil
                }
            }
        }
        return stmt
    }

    private func fehler(_ was: String) -> NSError {
        return NSError(domain: "Fundus.Datenbank", code: 1,
                       userInfo: [NSLocalizedDescriptionKey: "\(was): \(fehlertext())"])
    }

    private func fehlertext() -> String {
        griff.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "?"
    }

    private func fehlercode() -> Int32 { griff.map { sqlite3_extended_errcode($0) } ?? SQLITE_MISUSE }

    // MARK: Werte & Zeilen

    enum Wert {
        case text(String)
        case ganz(Int)
        case komma(Double)
        case daten(Data)   // BLOB; auch leer (Länge 0) – unterscheidet sich von .leer (NULL)
        case leer
    }

    struct Zeile {
        let stmt: OpaquePointer?
        func text(_ i: Int32) -> String {
            guard let c = sqlite3_column_text(stmt, i) else { return "" }
            return String(cString: c)
        }
        func textOpt(_ i: Int32) -> String? {
            guard let c = sqlite3_column_text(stmt, i) else { return nil }
            let s = String(cString: c)
            return s.isEmpty ? nil : s
        }
        func ganz(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
        func ganzOpt(_ i: Int32) -> Int? {
            sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, i))
        }
        func komma(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
        /// BLOB-Spalte; NULL und leerer BLOB ergeben beide `Data()` (Unterschied: `datenOpt`). Kopiert die Bytes.
        func daten(_ i: Int32) -> Data { datenOpt(i) ?? Data() }
        func datenOpt(_ i: Int32) -> Data? {
            guard sqlite3_column_type(stmt, i) != SQLITE_NULL else { return nil }   // vor jedem column_blob/-bytes fragen
            guard let p = sqlite3_column_blob(stmt, i) else { return Data() }       // leerer BLOB: Zeiger NULL, Länge 0
            return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
        }
    }
}
