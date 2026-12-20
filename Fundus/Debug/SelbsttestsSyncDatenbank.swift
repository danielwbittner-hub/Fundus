#if DEBUG
import Foundation
import SQLite3

/// Sammelt die Prüfungen eines Selbsttests (Zählung + Fehlerliste); gemeinsam für die Sync-Schutz-Tests (Paket P2).
struct SyncTestPruefer {
    private(set) var n = 0
    private(set) var fehler: [String] = []
    mutating func pruefe(_ ok: Bool, _ was: @autoclosure () -> String) { n += 1; if !ok { fehler.append(was()) } }
    var meldung: String? { fehler.isEmpty ? nil : "\(fehler.count) von \(n) Prüfungen fehlgeschlagen: " + fehler.prefix(8).joined(separator: " | ") }
}

/// Uhr für Tests mit einem „zweiten Mac“: von beliebigen Threads lesbar (der Sperrdatei-Wächter ruft sie auf seiner eigenen Queue).
final class SyncTestUhr: @unchecked Sendable {
    private let schloss = NSLock()
    private var t: Date
    private var aufrufe = 0
    init(_ t: Date) { self.t = t }
    var jetzt: Date { schloss.lock(); defer { schloss.unlock() }; aufrufe += 1; return t }
    func weiter(_ sekunden: TimeInterval) { schloss.lock(); t = t.addingTimeInterval(sekunden); schloss.unlock() }
    var anzahl: Int { schloss.lock(); defer { schloss.unlock() }; return aufrufe }
}

/// Sammelt Rückrufe aus dem Hintergrund.
final class SyncTestSammler<T>: @unchecked Sendable {
    private let schloss = NSLock()
    private var werte: [T] = []
    func add(_ w: T) { schloss.lock(); werte.append(w); schloss.unlock() }
    var alle: [T] { schloss.lock(); defer { schloss.unlock() }; return werte }
}

/// Selbsttests des Pakets „Sync-Schutz“ (Logik-Strang Y), Teil Datenbank: Journal-Modi, Nebendateien, Absturzbilder, Ruhe-Checkpoint.
/// Alles in Unterordnern von `basisTestordner`; nichts davon liegt je in einem echten Sync-Ordner. Angemeldet in `gruppenLogikY()`.
extension Selbsttests {
    nonisolated static func syncNamen(_ ordner: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? []).sorted() }
    nonisolated static func syncGroesse(_ url: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? -1 }
    nonisolated static func syncZahl(_ db: Datenbank, _ sql: String) -> Int? { db.lies(sql) { $0.ganz(0) }.first }
    nonisolated static func syncIntegritaet(_ db: Datenbank) -> [String] { db.lies("PRAGMA integrity_check") { $0.text(0) } }
    /// Bytes 18/19 des Dateikopfs: 1/1 = Rollback-Journal (DELETE), 2/2 = WAL.
    nonisolated static func syncKopf(_ url: URL) -> String {
        guard let h = FileHandle(forReadingAtPath: url.path), let d = try? h.read(upToCount: 100), d.count >= 20 else { return "?" }
        try? h.close()
        return "\(d[18])/\(d[19])"
    }
    nonisolated static func syncKopiere(_ von: URL, _ nach: URL) throws {
        try FileManager.default.copyItem(at: von, to: nach)
    }
    nonisolated static func syncAnhang(_ url: URL, _ endung: String) -> URL { URL(fileURLWithPath: url.path + endung) }

    static func gruppeSyncDatenbank() {
        registriere("Sync-Schutz/Datenbank: Journal-Modi, Nebendateien, Zweitverbindung ohne Wunsch, Umschalten hin und zurück, Aufrufe nach schliesse()") {
            await basisTestordner("sync-modi") { ordner in
                var p = SyncTestPruefer()
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let w = try? Datenbank(pfad: url.path, journal: .wal) else { return "WAL-Datenbank nicht angelegt" }
                p.pruefe(w.journal == .wal, "neue Datei mit .wal öffnet im Modus \(w.journal)")
                w.exec("CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT)")
                w.inTransaktion { for i in 0..<200 { w.schreibe("INSERT INTO t(v) VALUES(?)", [.text("zeile \(i)")]) } }
                p.pruefe(syncGroesse(syncAnhang(url, "-wal")) > 0 && syncKopf(url) == "2/2", "WAL-Modus: -wal mit Inhalt, Kopf 2/2 (\(syncNamen(ordner)), \(syncKopf(url)))")
                // Zweitverbindung ohne Wunsch (journal: nil) lässt WAL, wie es ist
                if let z = try? Datenbank(pfad: url.path) {
                    p.pruefe(z.journal == .wal && syncZahl(z, "SELECT COUNT(*) FROM t") == 200, "Zweitverbindung auf WAL-Datei: Modus \(z.journal)")
                    z.schliesse()
                } else { p.pruefe(false, "Zweitverbindung auf WAL-Datei nicht geöffnet") }
                p.pruefe(w.checkpoint(), "Checkpoint im WAL-Modus ohne Leser ist vollständig")
                w.schliesse()
                p.pruefe(syncNamen(ordner) == ["Fundus.db"], "nach schliesse() liegt nur Fundus.db da: \(syncNamen(ordner))")
                // Nach schliesse() scheitert alles leise, ohne Absturz (auch ein zweites schliesse und der deinit)
                p.pruefe(!w.exec("SELECT 1") && !w.schreibe("INSERT INTO t(v) VALUES('x')") && w.lies("SELECT 1") { $0.ganz(0) }.isEmpty
                         && w.letzteID == 0 && !w.checkpoint(), "Aufrufe nach schliesse() scheitern leise")
                w.inTransaktion { w.schreibe("INSERT INTO t(v) VALUES('y')") }
                w.schliesse()

                // WAL → DELETE: Daten bleiben, Kopf 1/1, im Ruhezustand nur Fundus.db
                guard let d = try? Datenbank(pfad: url.path, journal: .delete) else { return "DELETE-Öffnen scheiterte" }
                p.pruefe(d.journal == .delete, "Wechsel nach DELETE: Modus \(d.journal)")
                p.pruefe(syncZahl(d, "SELECT COUNT(*) FROM t") == 200 && syncKopf(url) == "1/1" && syncNamen(ordner) == ["Fundus.db"],
                         "DELETE offen: 200 Zeilen, Kopf \(syncKopf(url)), Ordner \(syncNamen(ordner))")
                // Zweitverbindung ohne Wunsch kippt eine ruhende DELETE-Datei nicht zurück (Recherche E14)
                if let z = try? Datenbank(pfad: url.path) {
                    p.pruefe(z.journal == .delete && syncKopf(url) == "1/1", "Zweitverbindung auf DELETE-Datei: Modus \(z.journal), Kopf \(syncKopf(url))")
                    z.schliesse()
                } else { p.pruefe(false, "Zweitverbindung auf DELETE-Datei nicht geöffnet") }
                d.schreibe("INSERT INTO t(v) VALUES('d')")
                p.pruefe(syncNamen(ordner) == ["Fundus.db"], "DELETE: nach einem Commit wieder nur Fundus.db (\(syncNamen(ordner)))")
                p.pruefe(d.checkpoint(), "Checkpoint im DELETE-Modus: nichts zu tun, meldet vollständig")
                d.schliesse()

                // DELETE → WAL
                guard let w2 = try? Datenbank(pfad: url.path, journal: .wal) else { return "WAL-Öffnen scheiterte" }
                p.pruefe(w2.journal == .wal && syncKopf(url) == "2/2" && syncZahl(w2, "SELECT COUNT(*) FROM t") == 201, "Rückwechsel nach WAL: \(w2.journal), Kopf \(syncKopf(url))")
                p.pruefe(syncIntegritaet(w2) == ["ok"], "integrity_check nach zwei Wechseln")
                w2.schliesse()
                p.pruefe(syncNamen(ordner) == ["Fundus.db"], "nach WAL-schliesse() nur Fundus.db: \(syncNamen(ordner))")
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Datenbank: Wechsel bei offener Zweitverbindung scheitert, Ist-Modus wird gemeldet") {
            await basisTestordner("sync-wechsel") { ordner in
                var p = SyncTestPruefer()
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? Datenbank(pfad: url.path, journal: .wal) else { return "WAL-Datenbank nicht angelegt" }
                a.exec("CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT)"); a.schreibe("INSERT INTO t(v) VALUES('a')")
                // Die Umstellung braucht exklusiven Zugriff: Sie scheitert sofort und still, der tatsächliche Modus bleibt
                guard let b = try? Datenbank(pfad: url.path, journal: .delete) else { return "zweite Verbindung nicht geöffnet" }
                p.pruefe(b.journal == .wal, "Wechsel nach DELETE bei offener Verbindung: gemeldet \(b.journal) (Soll .wal)")
                p.pruefe(syncKopf(url) == "2/2" && syncZahl(b, "SELECT COUNT(*) FROM t") == 1, "Datei bleibt WAL und lesbar")
                b.schliesse(); a.schliesse()
                p.pruefe(syncNamen(ordner) == ["Fundus.db"], "beide geschlossen: nur Fundus.db (\(syncNamen(ordner)))")
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Datenbank: Absturzbilder – WAL-Stand wird mit DELETE geöffnet, Hot-Journal mit WAL (zurückgerollt)") {
            await basisTestordner("sync-absturz") { ordner in
                var p = SyncTestPruefer()
                // (1) „Absturz“ im WAL-Modus: der Schreiber committet und bleibt offen, ohne Checkpoint. Der Stand liegt nur im WAL.
                let a = ordner.appendingPathComponent("a.db")
                guard let w = try? Datenbank(pfad: a.path, journal: .wal) else { return "WAL-Schreiber nicht angelegt" }
                w.exec("CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT)")
                for k in 0..<5 { w.inTransaktion { for i in 0..<100 { w.schreibe("INSERT INTO t(v) VALUES(?)", [.text("w\(k)-\(i)")]) } } }
                p.pruefe(syncGroesse(syncAnhang(a, "-wal")) > 0, "Vorbedingung: WAL hat Inhalt")
                let nurHaupt = ordner.appendingPathComponent("nur-haupt.db")
                try? syncKopiere(a, nurHaupt)
                if let n = try? Datenbank(pfad: nurHaupt.path) {
                    p.pruefe(syncZahl(n, "SELECT COUNT(*) FROM t") == nil, "Vorbedingung: die Hauptdatei allein kennt den Stand nicht")
                    n.schliesse()
                } else { p.pruefe(false, "Hauptdatei-Kopie nicht lesbar") }
                let b = ordner.appendingPathComponent("b.db")
                do { try syncKopiere(a, b); try syncKopiere(syncAnhang(a, "-wal"), syncAnhang(b, "-wal")) } catch { return "Absturzbild nicht kopiert: \(error)" }
                if let d = try? Datenbank(pfad: b.path, journal: .delete) {
                    p.pruefe(d.journal == .delete, "WAL-Bild mit .delete geöffnet: Modus \(d.journal)")
                    p.pruefe(syncZahl(d, "SELECT COUNT(*) FROM t") == 500, "WAL-Bild: alle 500 Zeilen (\(syncZahl(d, "SELECT COUNT(*) FROM t") ?? -1))")
                    p.pruefe(syncIntegritaet(d) == ["ok"], "WAL-Bild: integrity_check")
                    d.schliesse()
                    p.pruefe(syncKopf(b) == "1/1", "WAL-Bild: Kopf nach dem Wechsel \(syncKopf(b))")
                    p.pruefe(syncNamen(ordner).filter { $0.hasPrefix("b.db") } == ["b.db"], "WAL-Bild: nach schliesse() nur b.db (\(syncNamen(ordner)))")
                } else { p.pruefe(false, "WAL-Bild nicht geöffnet") }
                w.schliesse()

                // (2) „Absturz“ im DELETE-Modus mitten in einer großen Transaktion (Cache klein, damit Seiten in die Hauptdatei ausgelagert werden)
                let h = ordner.appendingPathComponent("h.db")
                guard let o = try? Datenbank(pfad: h.path, journal: .delete) else { return "DELETE-Schreiber nicht angelegt" }
                o.exec("CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT)")
                o.inTransaktion { for i in 0..<3000 { o.schreibe("INSERT INTO t(v) VALUES(?)", [.text(String(repeating: "o", count: 200) + "\(i)")]) } }
                let vorher = (try? Data(contentsOf: h)) ?? Data()
                let summe = syncZahl(o, "SELECT SUM(LENGTH(v)) FROM t")
                o.exec("PRAGMA cache_size=10;"); o.exec("PRAGMA cache_spill=10;")
                o.exec("BEGIN IMMEDIATE;")
                o.exec("UPDATE t SET v = v || '++++++++++++++++++++++++++++++++++++++++++++++++'")
                let c = ordner.appendingPathComponent("c.db")
                do { try syncKopiere(h, c); try syncKopiere(syncAnhang(h, "-journal"), syncAnhang(c, "-journal")) } catch { o.exec("ROLLBACK;"); return "Hot-Journal-Bild nicht kopiert: \(error)" }
                o.exec("ROLLBACK;")
                let ersteByte = (try? Data(contentsOf: syncAnhang(c, "-journal")))?.first ?? 0
                p.pruefe(ersteByte != 0, "Vorbedingung: das Journal ist heiß (erstes Byte \(ersteByte))")
                p.pruefe(((try? Data(contentsOf: c)) ?? Data()) != vorher, "Vorbedingung: die Hauptdatei enthält ausgelagerte Seiten der offenen Transaktion")
                if let r = try? Datenbank(pfad: c.path, journal: .wal) {
                    p.pruefe(r.journal == .wal, "Hot-Journal-Bild mit .wal geöffnet: Modus \(r.journal)")
                    p.pruefe(syncZahl(r, "SELECT COUNT(*) FROM t") == 3000 && syncZahl(r, "SELECT SUM(LENGTH(v)) FROM t") == summe, "Hot-Journal: Originalzeilen zurückgerollt")
                    p.pruefe(syncIntegritaet(r) == ["ok"], "Hot-Journal-Bild: integrity_check")
                    r.schliesse()
                    p.pruefe(syncKopf(c) == "2/2" && syncNamen(ordner).filter { $0.hasPrefix("c.db") } == ["c.db"],
                             "Hot-Journal-Bild: Kopf \(syncKopf(c)), Ordner \(syncNamen(ordner).filter { $0.hasPrefix("c.db") })")
                } else { p.pruefe(false, "Hot-Journal-Bild nicht geöffnet") }
                o.schliesse()
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Datenbank: Ruhe-Checkpoint (ruhig / nicht ruhig) und Checkpoint-Ergebnis bei festgehaltenem WAL") {
            await basisTestordner("sync-ruhe") { ordner in
                var p = SyncTestPruefer()
                let url = ordner.appendingPathComponent("Fundus.db"), wal = syncAnhang(url, "-wal")
                guard let w = try? Datenbank(pfad: url.path, journal: .wal) else { return "WAL-Datenbank nicht angelegt" }
                w.exec("PRAGMA busy_timeout=150;")
                w.exec("CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT)")
                for i in 0..<20 { w.schreibe("INSERT INTO t(v) VALUES(?)", [.text("z\(i)")]) }
                p.pruefe(syncGroesse(wal) > 0, "Vorbedingung: WAL hat Inhalt")
                w.checkpointFallsRuhig(nach: 3600)
                p.pruefe(syncGroesse(wal) > 0, "nicht ruhig: kein Checkpoint")
                w.checkpointFallsRuhig(nach: 0)
                p.pruefe(syncGroesse(wal) == 0, "ruhig: WAL zurückgeschrieben und auf 0 gekürzt (\(syncGroesse(wal)))")
                let nurHaupt = ordner.appendingPathComponent("nur-haupt.db")
                try? syncKopiere(url, nurHaupt)
                if let n = try? Datenbank(pfad: nurHaupt.path) {
                    p.pruefe(syncZahl(n, "SELECT COUNT(*) FROM t") == 20, "nach dem Ruhe-Checkpoint reicht die Hauptdatei allein (\(syncZahl(n, "SELECT COUNT(*) FROM t") ?? -1) Zeilen)")
                    n.schliesse()
                }
                w.checkpointFallsRuhig(nach: 0)   // nichts mehr zu tun: darf nichts kaputt machen
                // Ein Leser mit offener Lesetransaktion hält das WAL fest: Ergebnis unvollständig, später vollständig
                guard let leser = try? Datenbank(pfad: url.path) else { return "Leser nicht geöffnet" }
                leser.exec("BEGIN;"); _ = syncZahl(leser, "SELECT COUNT(*) FROM t")
                w.schreibe("INSERT INTO t(v) VALUES('neu')")
                p.pruefe(!w.checkpoint(), "festgehaltenes WAL: Checkpoint meldet unvollständig")
                p.pruefe(syncGroesse(wal) > 0, "festgehaltenes WAL bleibt bestehen")
                leser.exec("COMMIT;")
                p.pruefe(w.checkpoint() && syncGroesse(wal) == 0, "nach dem Ende der Lesetransaktion vollständig (\(syncGroesse(wal)))")
                leser.schliesse(); w.schliesse()
                p.pruefe(syncNamen(ordner).filter { $0.hasPrefix("Fundus.db") } == ["Fundus.db"], "nur Fundus.db übrig: \(syncNamen(ordner))")
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Datenbank: defekte, gesperrte und fehlende Datei werfen, statt eine leere Bibliothek zu zeigen") {
            await basisTestordner("sync-defekt") { ordner in
                var p = SyncTestPruefer()
                let kaputt = ordner.appendingPathComponent("kaputt.db")
                try? Data(repeating: 0x78, count: 8192).write(to: kaputt)
                p.pruefe((try? Datenbank(pfad: kaputt.path)) == nil, "Datei ohne Datenbankformat wirft")
                p.pruefe((try? Datenbank(pfad: kaputt.path, journal: .wal)) == nil, "… auch mit Modus-Wunsch")
                do { _ = try Datenbank(pfad: kaputt.path) } catch { p.pruefe(error.localizedDescription.contains("nicht lesbar"), "Fehlertext: \(error.localizedDescription)") }
                p.pruefe(syncNamen(ordner) == ["kaputt.db"] && syncGroesse(kaputt) == 8192, "defekte Datei unangetastet, nichts angelegt: \(syncNamen(ordner))")
                p.pruefe((try? Datenbank(pfad: ordner.appendingPathComponent("gibt/es/nicht.db").path)) == nil, "fehlender Ordner wirft")
                let leer = ordner.appendingPathComponent("leer.db")
                FileManager.default.createFile(atPath: leer.path, contents: Data())
                if let l = try? Datenbank(pfad: leer.path, journal: .wal) { p.pruefe(l.journal == .wal, "leere Datei ist eine neue Datenbank"); l.schliesse() }
                else { p.pruefe(false, "leere Datei nicht geöffnet") }
                // Gesperrt: ein Schreiber hält die Datei exklusiv. Die Probe wartet 3 s (busy_timeout) und wirft dann.
                let g = ordner.appendingPathComponent("gesperrt.db")
                guard let halter = try? Datenbank(pfad: g.path) else { return "Sperr-Datenbank nicht angelegt" }
                halter.exec("CREATE TABLE t(id INTEGER)"); halter.exec("BEGIN EXCLUSIVE;")
                p.pruefe((try? Datenbank(pfad: g.path)) == nil, "exklusiv gesperrte Datei wirft")
                halter.exec("ROLLBACK;")
                if let nachher = try? Datenbank(pfad: g.path) { nachher.schliesse() } else { p.pruefe(false, "nach dem Ende der Sperre nicht geöffnet") }
                halter.schliesse()
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Datenbank: Version 1.2 kippt die Datei auf WAL und lässt Nebendateien liegen, Version 1.3 stellt sie ohne Meldung wieder um") {
            await basisTestordner("sync-zwoelf") { ordner in
                var p = SyncTestPruefer()
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let d = try? Datenbank(pfad: url.path, journal: .delete) else { return "DELETE-Datenbank nicht angelegt" }
                d.exec("CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT)"); d.schreibe("INSERT INTO t(v) VALUES('eins')")
                d.schliesse()
                p.pruefe(syncKopf(url) == "1/1" && syncNamen(ordner) == ["Fundus.db"], "Ausgangslage DELETE (\(syncKopf(url)), \(syncNamen(ordner)))")
                // Wie die alte Datenbank.init von 1.2: rohe Verbindung, PRAGMA journal_mode=WAL beim Öffnen, schreiben, schließen
                var roh: OpaquePointer?
                guard sqlite3_open(url.path, &roh) == SQLITE_OK else { return "rohe Verbindung nicht geöffnet" }
                sqlite3_exec(roh, "PRAGMA journal_mode=WAL;", nil, nil, nil)
                sqlite3_exec(roh, "INSERT INTO t(v) VALUES('zwei');", nil, nil, nil)
                sqlite3_exec(roh, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
                sqlite3_close(roh)
                p.pruefe(syncKopf(url) == "2/2", "1.2 setzt bei jedem Öffnen WAL (Kopf \(syncKopf(url)))")
                let neben = SyncSchutz.Nebendateien.lies(dbURL: url)
                p.pruefe(neben.wal == 0 && (neben.shm ?? 0) > 0, "1.2 lässt leeres -wal und -shm liegen: \(neben)")
                p.pruefe(SyncSchutz.Nebendateien.vorDemOeffnen(neben, zielmodus: .delete, geteilt: true) == nil, "diese 1.2-Reste sind normal und lösen keinen Hinweis aus")
                if let e = try? Datenbank(pfad: url.path, journal: .delete) {
                    p.pruefe(e.journal == .delete && syncZahl(e, "SELECT COUNT(*) FROM t") == 2, "1.3 stellt auf DELETE um, beide Zeilen da")
                    p.pruefe(syncKopf(url) == "1/1" && syncNamen(ordner) == ["Fundus.db"], "Kopf 1/1 und -wal/-shm verschwunden (\(syncKopf(url)), \(syncNamen(ordner)))")
                    e.schliesse()
                } else { p.pruefe(false, "1.3 öffnete die gekippte Datei nicht") }
                return p.meldung
            }
        }
    }
}
#endif
