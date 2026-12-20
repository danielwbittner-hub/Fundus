import Foundation
import os

/// Vorab-Sicherung: Beim ERSTEN Öffnen einer Bibliothek durch Version 1.3 wird einmalig eine konsistente Kopie der
/// Datenbank neben sie gelegt (`Fundus.db.vor-1.3`), bevor 1.3 etwas daran ändert. Erkennung über `PRAGMA user_version`:
/// 0 bei vorhandenem Inhalt = noch nie von 1.3 geöffnet (1.2 kennt und ändert den Wert nie); danach 13.
/// Aufgerufen von `Ablage.init`, vor dem Schema. Doku: Werkzeuge/logik/p0-basis.md
///
/// - `VACUUM INTO` liest über die offene Verbindung: Was noch nur im WAL steht, ist in der Kopie. Ergebnis ist eine einzelne
///   Datei ohne -wal/-shm.
/// - Nie überschreiben: Existiert das Ziel schon, bleibt es unangetastet.
/// - Geschrieben wird erst nach `….part` (Sync-Clients überspringen solche Dateien meist) und nach Erfolg umbenannt:
///   Ein abgebrochener Versuch hinterlässt nie eine halbe Kopie unter dem endgültigen Namen.
/// - Fehler (zu wenig Platz, Ordner nicht beschreibbar …) verhindern das Öffnen nie: Sie stehen im Ergebnis und im Log, die
///   Version bleibt 0, der nächste Start versucht es erneut.
enum Vorabsicherung {
    /// Wert von `PRAGMA user_version` für „von Version 1.3 (oder neuer) geöffnet“.
    static let zielVersion = 13
    static let endung = ".vor-1.3"

    enum Ergebnis: Equatable, Sendable {
        case nichtNoetig                // neue/leere Bibliothek, schon von 1.3 geöffnet oder schreibgeschützt geöffnet
        case angelegt(URL)              // die Kopie wurde jetzt angelegt
        case vorhanden(URL)             // das Ziel gab es schon – unangetastet
        case fehlgeschlagen(String)     // Grund (kurz, für die Anzeige); die Bibliothek ist trotzdem geöffnet
    }

    /// Ort der Kopie: `Fundus.db` → `Fundus.db.vor-1.3` im selben Ordner.
    static func ziel(fuer dbURL: URL) -> URL { URL(fileURLWithPath: dbURL.path + endung) }

    private static let log = Logger(subsystem: "de.dwbkd.fundus", category: "vorabsicherung")
    /// Platz-Reserve über die Datenbankgröße hinaus (Kopie ≤ Hauptdatei + WAL; dazu Luft, damit die App weiterarbeiten kann).
    private static let reserve: Int64 = 16_000_000

    /// Prüft und sichert bei Bedarf. `db` ist die gerade geöffnete Verbindung (vor `Ablage.schema`). Wirft nie.
    /// `platz`: freier Speicher auf dem Datenträger des Ordners (nil = unbekannt → trotzdem versuchen); für Tests austauschbar.
    static func pruefe(_ db: Datenbank, dbURL: URL, platz: (URL) -> Int64? = Vorabsicherung.freierPlatz) -> Ergebnis {
        // Schreibgeschützte Sitzung (Sync-Schutz): nichts anlegen, nichts ändern.
        if zahl(db, "PRAGMA query_only") == 1 { return .nichtNoetig }
        // Nur bei genau 0: andere Werte stammen nicht von uns und werden nie angefasst.
        guard zahl(db, "PRAGMA user_version") == 0 else { return .nichtNoetig }
        guard hatInhalt(db) else { setzeVersion(db); return .nichtNoetig }

        let fm = FileManager.default
        let ziel = ziel(fuer: dbURL)
        if fm.fileExists(atPath: ziel.path) { setzeVersion(db); return .vorhanden(ziel) }

        let bedarf = groesse(dbURL.path) + groesse(dbURL.path + "-wal")
        if let frei = platz(dbURL.deletingLastPathComponent()), !reicht(frei: frei, fuer: bedarf) {
            return fehlschlag("zu wenig freier Speicherplatz (Datenbank \(mb(bedarf)), frei \(mb(frei)))")
        }
        let teil = URL(fileURLWithPath: ziel.path + ".part")
        try? fm.removeItem(at: teil)   // Rest eines abgebrochenen Versuchs (der Name gehört uns)
        guard db.schreibe("VACUUM INTO ?", [.text(teil.path)]) else {
            let grund = db.letzteFehlermeldung
            try? fm.removeItem(at: teil)   // bei vollem Datenträger lässt SQLite eine leere oder halbe Datei zurück
            return fehlschlag(grund)
        }
        do { try fm.moveItem(at: teil, to: ziel) } catch {   // scheitert, wenn das Ziel inzwischen existiert: nie überschreiben
            try? fm.removeItem(at: teil)
            return fehlschlag(error.localizedDescription)
        }
        setzeVersion(db)
        log.info("Vorab-Sicherung angelegt (\(mb(bedarf)))")
        return .angelegt(ziel)
    }

    /// Hat die Bibliothek Inhalt, der sich zu sichern lohnt (Karten, Mappen, Notizen, Bereiche, Verbindungen, weitere Leinwände)?
    private static func hatInhalt(_ db: Datenbank) -> Bool {
        let tabellen = Set(db.lies("SELECT name FROM sqlite_master WHERE type='table'") { $0.text(0) })
        for t in ["eintrag", "notiz", "ordner", "rahmen", "verbindung"] where tabellen.contains(t) {   // feste Namen, keine Eingabe
            if zahl(db, "SELECT EXISTS(SELECT 1 FROM \(t))") == 1 { return true }
        }
        return tabellen.contains("board") && (zahl(db, "SELECT COUNT(*) FROM board") ?? 0) > 1
    }

    private static func zahl(_ db: Datenbank, _ sql: String) -> Int? { db.lies(sql) { $0.ganz(0) }.first }

    private static func setzeVersion(_ db: Datenbank) { db.exec("PRAGMA user_version=\(zielVersion);") }

    private static func fehlschlag(_ grund: String) -> Ergebnis {
        log.error("Vorab-Sicherung fehlgeschlagen: \(grund, privacy: .private)")   // der Grund nennt oft Pfade (Benutzername): nie öffentlich
        return .fehlgeschlagen(grund)
    }

    static func mb(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    static func groesse(_ pfad: String) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: pfad))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Reicht `frei` für eine Kopie von `bedarf` Bytes (plus 10 % und Reserve)? Gemeinsam mit `Sicherung`: eine Rechnung für beide Kopien.
    static func reicht(frei: Int64, fuer bedarf: Int64) -> Bool { frei >= bedarf + bedarf / 10 + reserve }

    static func freierPlatz(in ordner: URL) -> Int64? {
        ((try? FileManager.default.attributesOfFileSystem(forPath: ordner.path))?[.systemFreeSize] as? NSNumber)?.int64Value
    }
}
