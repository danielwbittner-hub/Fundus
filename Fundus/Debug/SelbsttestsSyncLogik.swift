#if DEBUG
import Foundation

/// Selbsttests des Pakets „Sync-Schutz“ (Logik-Strang Y), Teil Logik: Sperrdatei, Erkennung, Konfliktkopien, Entscheidung, Dateiwache.
/// Reine Funktionen ohne Systemzugriff, dazu echte Dateien nur in Unterordnern von `basisTestordner`. Angemeldet in `gruppenLogikY()`.
extension Selbsttests {
    static func gruppeSyncLogik() {
        registriere("Sync-Schutz/Sperrdatei: Befunde (zwei Macs, Absturz, PID-Wiederverwendung, Uhren), Herzschlag, Entfernen, Texte, Kodierung") {
            var p = SyncTestPruefer()
            let jetzt = Date(timeIntervalSince1970: 1_800_001_000)
            func herz(_ alter: TimeInterval) -> Date { jetzt.addingTimeInterval(-alter) }
            func lock(_ sitzung: String, geraet: String?, host: String = "Mac X", pid: Int32 = 222, herz h: Date) -> Data {
                Sperrdatei.kodiere(Sperrdatei.Inhalt(sitzung: sitzung, host: host, geraet: geraet, benutzer: "daniel", pid: pid, appVersion: "1.3",
                                                     start: h.addingTimeInterval(-60), herzschlag: h))
            }
            func env(geraet: String? = "GER-ME", host: String = "Mac Me", prozess: @escaping (Int32) -> Sperrdatei.ProzessStatus = { _ in .tot }) -> Sperrdatei.Umgebung {
                var u = Sperrdatei.Umgebung()
                u.sitzung = "S-ME"; u.host = host; u.geraet = geraet; u.pid = 111; u.jetzt = { jetzt }; u.prozess = prozess
                return u
            }
            func art(_ b: Sperrdatei.Befund) -> String {
                switch b {
                case .frei: return "frei"
                case .unlesbar: return "unlesbar"
                case .eigene: return "eigene"
                case .eigenerAbsturz: return "eigenerAbsturz"
                case .andererProzess: return "andererProzess"
                case .fremdFrisch: return "fremdFrisch"
                case .fremdVeraltet: return "fremdVeraltet"
                }
            }
            let faelle: [(String, Data?, Sperrdatei.Umgebung, String)] = [
                ("keine Datei", nil, env(), "frei"),
                ("Müll", Data("kaputt".utf8), env(), "unlesbar"),
                ("leere Datei", Data(), env(), "unlesbar"),
                ("eigene Sitzung", lock("S-ME", geraet: "GER-ME", herz: herz(5)), env(), "eigene"),
                ("gleicher Mac, derselbe Prozess, andere Sitzung", lock("S-X", geraet: "GER-ME", pid: 111, herz: herz(5)), env(), "eigene"),
                ("gleicher Mac, Prozess tot", lock("S-X", geraet: "GER-ME", herz: herz(5)), env(), "eigenerAbsturz"),
                ("gleicher Mac, Prozess lebt", lock("S-X", geraet: "GER-ME", herz: herz(5)), env(prozess: { _ in .lebt(start: herz(500)) }), "andererProzess"),
                ("gleicher Mac, Prozess lebt, Start unbekannt", lock("S-X", geraet: "GER-ME", herz: herz(5)), env(prozess: { _ in .lebt(start: nil) }), "andererProzess"),
                ("PID wiederverwendet (Prozess 6 s jünger als der Herzschlag)", lock("S-X", geraet: "GER-ME", herz: herz(100)),
                 env(prozess: { _ in .lebt(start: herz(100).addingTimeInterval(6)) }), "eigenerAbsturz"),
                ("Prozessstart genau 5 s nach dem Herzschlag (Toleranz)", lock("S-X", geraet: "GER-ME", herz: herz(100)),
                 env(prozess: { _ in .lebt(start: herz(100).addingTimeInterval(5)) }), "andererProzess"),
                ("anderer Mac, Herzschlag vor 10 s", lock("S-X", geraet: "GER-X", herz: herz(10)), env(), "fremdFrisch"),
                ("anderer Mac, Herzschlag vor 89 s", lock("S-X", geraet: "GER-X", herz: herz(89)), env(), "fremdFrisch"),
                ("anderer Mac, Herzschlag vor 90 s", lock("S-X", geraet: "GER-X", herz: herz(90)), env(), "fremdVeraltet"),
                ("anderer Mac, Herzschlag vor einem Tag", lock("S-X", geraet: "GER-X", herz: herz(86_400)), env(), "fremdVeraltet"),
                ("anderer Mac, Herzschlag in der Zukunft (Uhr geht vor)", lock("S-X", geraet: "GER-X", herz: herz(-300)), env(), "fremdFrisch"),
                ("gleicher Rechnername, andere Hardware", lock("S-X", geraet: "GER-X", host: "Mac Me", herz: herz(5)), env(), "fremdFrisch"),
                ("Datei ohne Geräte-ID, gleicher Name, Prozess tot", lock("S-X", geraet: nil, host: "Mac Me", herz: herz(5)), env(), "eigenerAbsturz"),
                ("Datei ohne Geräte-ID, anderer Name", lock("S-X", geraet: nil, host: "Mac X", herz: herz(5)), env(), "fremdFrisch"),
                ("beide ohne Geräte-ID, gleicher Name", lock("S-X", geraet: nil, host: "Mac Me", herz: herz(5)), env(geraet: nil), "eigenerAbsturz"),
            ]
            for (name, daten, u, soll) in faelle {
                let ist = art(Sperrdatei.bewerte(daten, u))
                p.pruefe(ist == soll, "\(name): \(ist) statt \(soll)")
            }

            let s = Sperrdatei.Inhalt(sitzung: "S-X", host: "Mac X", geraet: "GER-X", benutzer: "daniel", pid: 222, appVersion: "1.3", start: herz(600), herzschlag: herz(20))
            let aktionen: [(Sperrdatei.Befund, Sperrdatei.Aktion)] = [
                (.frei, .schreiben), (.unlesbar, .schreiben), (.eigene, .schreiben), (.eigenerAbsturz(s), .schreiben), (.fremdVeraltet(s), .schreiben),
                (.andererProzess(s), .warnen(s)), (.fremdFrisch(s), .warnen(s)),
            ]
            for (b, soll) in aktionen { p.pruefe(Sperrdatei.herzschlagAktion(b) == soll, "Herzschlag bei \(art(b))") }
            let alle: [Sperrdatei.Befund] = [.frei, .unlesbar, .eigene, .eigenerAbsturz(s), .andererProzess(s), .fremdFrisch(s), .fremdVeraltet(s)]
            p.pruefe(alle.filter { Sperrdatei.darfEntfernen($0) }.map(art) == ["eigene"], "Entfernen nur bei der eigenen Sperre")

            // Dialogtexte: nur bei lebender fremder Sperre, und sie sagen, dass die Sperrdatei ein Hinweis ist, kein Mutex
            let fremd = Sperrdatei.frage(.fremdFrisch(s), jetzt: jetzt), lokal = Sperrdatei.frage(.andererProzess(s), jetzt: jetzt)
            p.pruefe(fremd != nil && fremd!.text.contains("Mac X") && fremd!.text.contains("ein Hinweis, keine echte Sperre") && !fremd!.titel.isEmpty, "Frage bei frischer Fremdsperre")
            p.pruefe(lokal != nil && lokal!.text.contains("Prozess 222") && lokal!.text.contains("keine echte Sperre"), "Frage bei zweiter Instanz")
            p.pruefe([Sperrdatei.Befund.frei, .unlesbar, .eigene, .eigenerAbsturz(s), .fremdVeraltet(s)].allSatisfy { Sperrdatei.frage($0, jetzt: jetzt) == nil }, "sonst keine Frage")
            p.pruefe(Sperrdatei.erklaerung.contains("keine echte Sperre") && Sperrdatei.erklaerung.contains(Sperrdatei.dateiname), "Erklärungstext für die Einstellungen")
            p.pruefe(Sperrdatei.veraltetText(s, jetzt: jetzt).contains("nicht sauber beendet") && Sperrdatei.fremdeSperreText(s, jetzt: jetzt).contains("Mac X"), "Hinweistexte nennen den anderen Mac")
            p.pruefe(Sperrdatei.vorZeit(herz(3), jetzt: jetzt) == "gerade eben" && Sperrdatei.vorZeit(herz(-10), jetzt: jetzt) == "gerade eben"
                     && Sperrdatei.vorZeit(herz(20), jetzt: jetzt).hasPrefix("vor ") && Sperrdatei.vorZeit(herz(200), jetzt: jetzt).contains("Minute"), "Zeitangaben")

            // Kodierung: Round-Trip, unbekannte Felder und fehlende Geräte-ID stören nicht
            p.pruefe(Sperrdatei.dekodiere(Sperrdatei.kodiere(s)) == s, "Round-Trip")
            let fremdJSON = #"{"sitzung":"a","host":"h","benutzer":"b","pid":5,"appVersion":"1","start":"2026-12-19T10:00:00Z","herzschlag":"2026-12-19T10:00:30Z","zukunft":true}"#
            let d = Sperrdatei.dekodiere(Data(fremdJSON.utf8))
            p.pruefe(d != nil && d!.geraet == nil && d!.pid == 5, "unbekanntes Feld, fehlende Geräte-ID")
            p.pruefe(Sperrdatei.dekodiere(Data("{}".utf8)) == nil, "unvollständiges JSON ist unlesbar")
            p.pruefe(Sperrdatei.erklaerung.contains("Computername") && Sperrdatei.erklaerung.contains("keinen Kontonamen"), "Erklärung nennt, was in der Datei steht (und was nicht)")

            // Lesen mit Obergrenze: eine riesige Datei dieses Namens wird nicht in den Speicher geladen, sondern gilt als unlesbar
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fundus-sperre-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }
            let klein = tmp.appendingPathComponent("klein.lock"), gross = tmp.appendingPathComponent("gross.lock"), genau = tmp.appendingPathComponent("genau.lock")
            try? Sperrdatei.kodiere(s).write(to: klein)
            try? Data(repeating: 0x20, count: Sperrdatei.maxBytes + 1).write(to: gross)
            try? Data(repeating: 0x20, count: Sperrdatei.maxBytes).write(to: genau)
            p.pruefe(Sperrdatei.lies(klein).flatMap(Sperrdatei.dekodiere) == s, "normale Sperrdatei wird gelesen")
            p.pruefe(Sperrdatei.lies(gross) == Data(), "Datei über der Obergrenze gilt als unlesbar (leere Daten)")
            p.pruefe(Sperrdatei.lies(genau)?.count == Sperrdatei.maxBytes, "Datei genau an der Obergrenze wird gelesen")
            p.pruefe(Sperrdatei.lies(tmp.appendingPathComponent("gibt-es-nicht.lock")) == nil, "fehlende Datei: nil")
            p.pruefe(art(Sperrdatei.bewerte(Sperrdatei.lies(gross), Sperrdatei.Umgebung(sitzung: "S-1", host: "h", geraet: "g", pid: 1, jetzt: { Date() }, prozess: { _ in .tot }))) == "unlesbar", "überlange Datei wird wie unlesbar bewertet")
            return p.meldung
        }

        registriere("Sync-Schutz/Sperrdatei: Prozessstatus (eigener, toter, fremder Prozess), Hardware-ID, Rechnername") {
            var p = SyncTestPruefer()
            let jetzt = Date()
            if case .lebt(let start) = Sperrdatei.prozessStatus(getpid()) {
                p.pruefe(start != nil && start! <= jetzt && start! > jetzt.addingTimeInterval(-86_400 * 400), "Startzeit des eigenen Prozesses plausibel: \(String(describing: start))")
            } else { p.pruefe(false, "eigener Prozess gilt als tot") }
            for pid in [Int32(0), 1, -1, -7, 999_999] { p.pruefe(Sperrdatei.prozessStatus(pid) == .tot, "PID \(pid) gilt als tot") }
            // Ein eigener Kindprozess (nur dieser wird beendet, per PID)
            let kind = Process()
            kind.executableURL = URL(fileURLWithPath: "/bin/sleep"); kind.arguments = ["30"]
            do { try kind.run() } catch { return "Kindprozess nicht gestartet: \(error)" }
            let pid = kind.processIdentifier
            if case .lebt(let start) = Sperrdatei.prozessStatus(pid) {
                p.pruefe(start != nil && abs(start!.timeIntervalSinceNow) < 120, "Startzeit des Kindprozesses plausibel")
            } else { p.pruefe(false, "laufender Kindprozess gilt als tot") }
            kind.terminate(); kind.waitUntilExit()
            for _ in 0..<40 where Sperrdatei.prozessStatus(pid) != .tot { try? await Task.sleep(nanoseconds: 50_000_000) }
            p.pruefe(Sperrdatei.prozessStatus(pid) == .tot, "beendeter Kindprozess gilt als tot")
            let g = Sperrdatei.geraetekennung()
            p.pruefe(g != nil && g == Sperrdatei.geraetekennung() && g!.count == 32 && UUID(uuidString: g!) == nil, "Gerätekennung vorhanden, stabil, kein Roh-UUID")
            p.pruefe(!Sperrdatei.computername().isEmpty, "Rechnername vorhanden")
            return p.meldung
        }

        registriere("Sync-Schutz/Erkennung: Marker, Pfadregeln, Netz-Dateisysteme, echte Ordner (Test-Home)") {
            await basisTestordner("sync-erkennung") { ordner in
                var p = SyncTestPruefer()
                typealias T = SyncErkennung.Treffer
                p.pruefe(SyncErkennung.dienstAusNamen([".sync_a1b2c3d4e5f6.db", "x"]) == T(dienst: "Nextcloud", beleg: "Marker"), "Marker .sync_<hex>.db")
                p.pruefe(SyncErkennung.dienstAusNamen(["._sync_abc123.db"]) == T(dienst: "Nextcloud", beleg: "Marker") && SyncErkennung.dienstAusNamen([".csync_journal.db"]) == T(dienst: "Nextcloud", beleg: "Marker"), "Marker ._sync_ und .csync_journal.db")
                p.pruefe(SyncErkennung.dienstAusNamen([".stfolder"]) == T(dienst: "Syncthing", beleg: "Marker") && SyncErkennung.dienstAusNamen([".dropbox"]) == T(dienst: "Dropbox", beleg: "Marker"), "Marker Syncthing, Dropbox")
                p.pruefe(SyncErkennung.dienstAusNamen([".sync_ZZZ.db", "sync_abc.db", "Fundus.db", ".stfolder.alt"]) == nil && SyncErkennung.dienstAusNamen([]) == nil, "keine Fehlalarme bei ähnlichen Namen")
                let home = "/Users/test"
                let pfade: [(String, String?, String)] = [
                    (home + "/Library/Mobile Documents/com~apple~CloudDocs/Fundus", "iCloud Drive", "Pfad"),
                    (home + "/Library/Mobile Documents", "iCloud Drive", "Pfad"),
                    (home + "/Library/CloudStorage/OneDrive-Firma/Fundus", "OneDrive", "Pfad"),
                    (home + "/Library/CloudStorage/GoogleDrive-x@y.de/Meine Ablage", "Google Drive", "Pfad"),
                    (home + "/Library/CloudStorage/Dropbox/Fundus", "Dropbox", "Pfad"),
                    (home + "/Library/CloudStorage/Box-Box/Fundus", "Box", "Pfad"),
                    (home + "/Library/CloudStorage/Irgendwer-X/Fundus", "Cloud-Dienst (File Provider)", "Pfad"),
                    (home + "/Dropbox (Privat)/Fundus", "Dropbox", "Ordnername"),
                    (home + "/Nextcloud/Sammlung", "Nextcloud", "Ordnername"),
                    (home + "/ownCloud/Sammlung", "Nextcloud", "Ordnername"),
                    (home + "/Google Drive/x", "Google Drive", "Ordnername"),
                    (home + "/Documents/Fundus", nil, ""),
                    (home + "/Library/Mobile Documentsx/abc", nil, ""),
                    (home, nil, ""),
                    ("/Volumes/Extern/Nextcloud/Fundus", nil, ""),
                ]
                for (pfad, dienst, beleg) in pfade {
                    let t = SyncErkennung.dienstAusPfad(pfad, home: home)
                    p.pruefe(t == dienst.map { T(dienst: $0, beleg: beleg) }, "Pfad \(pfad.replacingOccurrences(of: home, with: "~")): \(String(describing: t))")
                }
                p.pruefe(!SyncErkennung.istNetzDateisystem(typ: "apfs", lokal: true) && SyncErkennung.istNetzDateisystem(typ: "smbfs", lokal: true)
                         && SyncErkennung.istNetzDateisystem(typ: "apfs", lokal: false) && SyncErkennung.istNetzDateisystem(typ: "nfs", lokal: true)
                         && SyncErkennung.istNetzDateisystem(typ: "webdav", lokal: true) && !SyncErkennung.istNetzDateisystem(typ: "msdos", lokal: true), "Netz-Dateisysteme")
                let befund = SyncErkennung.Befund(treffer: [T(dienst: "Nextcloud", beleg: "Marker"), T(dienst: "Dropbox", beleg: "Pfad")])
                p.pruefe(befund.istSync && befund.istGeteilt && befund.namen == "Nextcloud, Dropbox", "Befund: istSync, namen")
                p.pruefe(!SyncErkennung.Befund().istGeteilt && SyncErkennung.Befund(netzlaufwerk: true).istGeteilt && SyncErkennung.Befund(nurInCloud: true).istGeteilt, "Befund: istGeteilt")

                // Echte Ordner unter einem Test-Home (nichts davon liegt in einem echten Sync-Ordner)
                let fm = FileManager.default
                let h = ordner.appendingPathComponent("home")
                func ordnerAnlegen(_ rel: String) -> URL { let u = h.appendingPathComponent(rel); try? fm.createDirectory(at: u, withIntermediateDirectories: true); return u }
                func datei(_ rel: String) { fm.createFile(atPath: h.appendingPathComponent(rel).path, contents: Data("x".utf8)) }
                func treffer(_ u: URL) -> [T] { SyncErkennung.pruefe(ordner: u, home: h.path).treffer }
                let lokal = ordnerAnlegen("Dokumente/Sammlung")
                let b = SyncErkennung.pruefe(ordner: lokal, home: h.path)
                p.pruefe(!b.istSync && !b.netzlaufwerk && !b.nurInCloud && !b.istGeteilt && !b.dateisystem.isEmpty, "lokaler Ordner: \(b)")
                p.pruefe(treffer(ordnerAnlegen("Library/CloudStorage/OneDrive-Test/Sammlung")) == [T(dienst: "OneDrive", beleg: "Pfad")], "CloudStorage-Ordner")
                p.pruefe(treffer(ordnerAnlegen("Library/Mobile Documents/com~apple~CloudDocs/Sammlung")) == [T(dienst: "iCloud Drive", beleg: "Pfad")], "iCloud-Pfad")
                let nc = ordnerAnlegen("Nextcloud/Sammlung")
                p.pruefe(treffer(nc) == [T(dienst: "Nextcloud", beleg: "Ordnername")], "Ordnername allein ist nur ein Indiz")
                datei("Nextcloud/.sync_1a2b3c4d.db")
                p.pruefe(treffer(nc) == [T(dienst: "Nextcloud", beleg: "Marker")], "Marker im Vorfahrenordner schlägt den Ordnernamen")
                let st = ordnerAnlegen("Projekte/Sammlung"); _ = ordnerAnlegen("Projekte/.stfolder")
                p.pruefe(treffer(st) == [T(dienst: "Syncthing", beleg: "Marker")], "Syncthing-Marker im Vorfahren")
                let selbst = ordnerAnlegen("Irgendwo/Sammlung"); datei("Irgendwo/Sammlung/.sync_ff00.db")
                p.pruefe(treffer(selbst) == [T(dienst: "Nextcloud", beleg: "Marker")], "Marker im Sammlungsordner selbst")
                let link = h.appendingPathComponent("Verknuepft")
                try? fm.createSymbolicLink(at: link, withDestinationURL: h.appendingPathComponent("Library/CloudStorage/OneDrive-Test/Sammlung"))
                p.pruefe(treffer(link) == [T(dienst: "OneDrive", beleg: "Pfad")], "Symlink wird zuerst aufgelöst")
                let dateiURL = lokal.appendingPathComponent("Fundus.db")
                fm.createFile(atPath: dateiURL.path, contents: Data("x".utf8))
                p.pruefe(!SyncErkennung.istNurInCloud(dateiURL) && !SyncErkennung.istNurInCloud(lokal.appendingPathComponent("gibt-es-nicht")), "gewöhnliche Datei ist kein Cloud-Platzhalter")
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Konfliktkopien: Muster je Dienst, keine Treffer bei Hilfsdateien (vor-1.3, .part, .sb-), Warntexte, echter Ordner") {
            await basisTestordner("sync-konflikt") { ordner in
                var p = SyncTestPruefer()
                typealias A = KonfliktKopien.Art
                let positive: [(String, String, A, KonfliktKopien.Sicherheit)] = [
                    ("Fundus (conflicted copy 2026-12-19 120000).db", "Nextcloud", .datenbank, .belegt),
                    ("Fundus (conflicted copy Daniel 2026-12-19 120000).db-wal", "Nextcloud", .wal, .belegt),
                    ("Fundus (conflicted copy Daniel B 2026-12-19 120000).db-shm", "Nextcloud", .shm, .belegt),
                    ("Fundus (conflicted copy 2026-12-19 120000).db-journal", "Nextcloud", .journal, .belegt),
                    ("Fundus (conflicted copy 2026-12-19 120000).lock", "Nextcloud", .sperre, .belegt),
                    ("Fundus_conflict-20261219-120000.db", "Nextcloud (alt)", .datenbank, .belegt),
                    ("Fundus (Daniels conflicted copy 2026-12-19).db", "Dropbox", .datenbank, .unsicher),
                    ("Fundus (in Konflikt stehende Kopie von Daniel 2026-12-19).db", "Dropbox", .datenbank, .unsicher),
                    ("Fundus (SFConflict daniel@x.de 2026-12-19-12-00-00).db", "Seafile", .datenbank, .unsicher),
                    ("Fundus.sync-conflict-20261219-120000-ABCDEFG.db", "Syncthing", .datenbank, .unsicher),
                    ("Fundus 2.db", "iCloud Drive", .datenbank, .unsicher),
                    ("Fundus 12.db-wal", "iCloud Drive", .wal, .unsicher),
                    ("Fundus (1).db", "Cloud-Dienst (Duplikat)", .datenbank, .unsicher),
                    ("Fundus-MacBook Pro.db", "OneDrive", .datenbank, .unsicher),
                ]
                for (name, dienst, art, sicher) in positive {
                    let t = KonfliktKopien.finde(in: [name])
                    p.pruefe(t.count == 1 && t[0].dienst == dienst && t[0].art == art && t[0].sicherheit == sicher, "\(name): \(t.map { "\($0.dienst)/\($0.art)/\($0.sicherheit)" })")
                }
                let negative = ["Fundus.db", "Fundus.db-wal", "Fundus.db-shm", "Fundus.db-journal", "Fundus.lock", "Fundus.db.vor-1.3", "Fundus.db.vor-1.3.part",
                                "Fundus.lock.sb-1234-abcd", "Fundus.db.sb-xyz", "Fundus.db.part", "Fundus 2.db.vor-1.3", "Fundus.db 2", "Notiz 2.db",
                                "Backup Fundus 2.db", "Fundus.db-wal.part", "Fundus-.db", "Fundus (conflicted copy 2026-12-19 120000).db.part", "Vorschau", ".DS_Store"]
                p.pruefe(KonfliktKopien.finde(in: negative).isEmpty, "keine Treffer bei \(KonfliktKopien.finde(in: negative).map(\.name))")
                p.pruefe(KonfliktKopien.warntext([]) == nil && SyncSchutz.Hinweis.konfliktkopien([]) == nil, "ohne Treffer kein Text")
                let belegt = KonfliktKopien.finde(in: ["Fundus (conflicted copy 2026-12-19 120000).db"])
                let unsicher = KonfliktKopien.finde(in: ["Fundus 2.db"])
                let wal = KonfliktKopien.finde(in: ["Fundus (conflicted copy 2026-12-19 120000).db-wal"])
                let sperre = KonfliktKopien.finde(in: ["Fundus (conflicted copy 2026-12-19 120000).lock"])
                p.pruefe(KonfliktKopien.warntext(belegt)?.contains("Konfliktkopie der Datenbank") == true && KonfliktKopien.warntext(belegt)?.contains("Fehlalarm") == false, "Text belegt: Datenbank")
                p.pruefe(KonfliktKopien.warntext(unsicher)?.contains("Fehlalarm") == true, "Text unsicher trägt den Fehlalarm-Hinweis")
                p.pruefe(KonfliktKopien.warntext(wal)?.contains("Nebendateien") == true && KonfliktKopien.warntext(sperre)?.contains("Sperrdatei") == true, "Texte WAL und Sperre")
                p.pruefe(SyncSchutz.Hinweis.konfliktkopien(belegt)?.schwere == .kritisch && SyncSchutz.Hinweis.konfliktkopien(unsicher)?.schwere == .warnung, "Schwere: belegt kritisch, unsicher Warnung")
                // Echter Ordner: nur Namen zählen, Hilfsdateien nie
                for n in ["Fundus.db", "Fundus.db-wal", "Fundus (conflicted copy 2026-12-19 120000).db", "Fundus 2.db", "Fundus.db.vor-1.3", "Fundus.lock"] {
                    FileManager.default.createFile(atPath: ordner.appendingPathComponent(n).path, contents: Data("x".utf8))
                }
                p.pruefe(KonfliktKopien.finde(in: ordner).map(\.name) == ["Fundus (conflicted copy 2026-12-19 120000).db", "Fundus 2.db"], "echter Ordner: \(KonfliktKopien.finde(in: ordner).map(\.name))")
                p.pruefe(KonfliktKopien.finde(in: ordner.appendingPathComponent("gibt-es-nicht")).isEmpty, "fehlender Ordner: keine Treffer")
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Entscheidung: Journal-Wahl (Einstellung, Matrix), Dialog, Hinweise, Nebendateien, Statuszeile") {
            var p = SyncTestPruefer()
            typealias S = SyncSchutz
            // Einstellung: nur über eine eigene Suite, nie über .standard. Absoluter Pfad als Name: Die Plist liegt im Testordner und verschwindet
            // mit ihm (ein bloßer Name ließe in ~/Library/Preferences je Aufruf eine leere Datei zurück).
            let ordner = kontext.ort.appendingPathComponent("test-sync-einstellung-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: ordner) }
            let suite = ordner.appendingPathComponent("einstellungen").path
            guard let ud = UserDefaults(suiteName: suite) else { return "UserDefaults-Suite nicht anlegbar" }
            defer { ud.removePersistentDomain(forName: suite) }
            p.pruefe(S.JournalWahl.gespeichert(ud) == .automatisch && S.JournalWahl.standard == .automatisch && S.JournalWahl.schluessel == "journalModus", "Standard automatisch")
            for w in S.JournalWahl.allCases { w.speichere(in: ud); p.pruefe(S.JournalWahl.gespeichert(ud) == w, "speichern/lesen \(w)") }
            ud.set("quatsch", forKey: S.JournalWahl.schluessel)
            p.pruefe(S.JournalWahl.gespeichert(ud) == .automatisch, "unbekannter Wert → Standard")
            ud.set(5, forKey: S.JournalWahl.schluessel)
            p.pruefe(S.JournalWahl.gespeichert(ud) == .automatisch, "Zahl statt Text → Standard")
            p.pruefe(S.JournalWahl.allCases.count == 3 && S.JournalWahl.allCases.allSatisfy { !$0.titel.isEmpty && $0.erklaerung.contains("1.3") && $0.erklaerung.contains("1.2") },
                     "drei Wahlmöglichkeiten mit Titel und Erklärung samt Hinweis auf Version 1.2")

            // Journal-Matrix
            typealias T = SyncErkennung.Treffer
            let lokal = SyncErkennung.Befund()
            let sync = SyncErkennung.Befund(treffer: [T(dienst: "Nextcloud", beleg: "Marker")])
            let netz = SyncErkennung.Befund(netzlaufwerk: true, dateisystem: "smbfs")
            let wolke = SyncErkennung.Befund(nurInCloud: true)
            for (name, b, auto) in [("lokal", lokal, Datenbank.Journal.wal), ("Sync", sync, .delete), ("Netz", netz, .delete), ("Cloud-Platzhalter", wolke, .delete)] {
                p.pruefe(S.journal(sync: b, wahl: .automatisch) == auto && S.journal(sync: b, wahl: .immerWAL) == .wal && S.journal(sync: b, wahl: .immerDELETE) == .delete, "Journal-Wahl bei \(name)")
            }

            // Entscheidung
            let jetzt = Date(timeIntervalSince1970: 1_800_001_000)
            let s = Sperrdatei.Inhalt(sitzung: "S-X", host: "Mac X", geraet: "GER-X", benutzer: "daniel", pid: 222, appVersion: "1.3",
                                      start: jetzt.addingTimeInterval(-600), herzschlag: jetzt.addingTimeInterval(-20))
            func entscheide(_ sperre: Sperrdatei.Befund, sync: SyncErkennung.Befund = SyncErkennung.Befund(), konflikte: [KonfliktKopien.Treffer] = [],
                            neben: S.Nebendateien.Stand = S.Nebendateien.Stand(), wahl: S.JournalWahl = .automatisch) -> S.Entscheidung {
                S.entscheide(sync: sync, sperre: sperre, konflikte: konflikte, nebendateien: neben, wahl: wahl, jetzt: jetzt)
            }
            func plan(_ e: S.Entscheidung) -> S.Plan {
                switch e { case .oeffnen(let p): return p; case .fragen(_, let p): return p }
            }
            let frei = entscheide(.frei)
            if case .oeffnen(let pl) = frei { p.pruefe(pl.journal == .wal && pl.hinweise.isEmpty, "frei + lokal: WAL, keine Hinweise") } else { p.pruefe(false, "frei + lokal fragt") }
            p.pruefe(plan(entscheide(.frei, sync: sync)).journal == .delete, "frei + Sync-Ordner: DELETE")
            for b in [Sperrdatei.Befund.fremdFrisch(s), .andererProzess(s)] {
                if case .fragen(let f, let pl) = entscheide(b, sync: sync) {
                    p.pruefe(!f.titel.isEmpty && f.text.contains("keine echte Sperre") && pl.journal == .delete, "Frage bei lebender Fremdsperre samt Plan")
                } else { p.pruefe(false, "lebende Fremdsperre fragt nicht") }
            }
            p.pruefe(S.Antwort.allCases == [.abbrechen, .trotzdem] && S.Antwort.abbrechen.beschriftung == "Abbrechen" && S.Antwort.trotzdem.beschriftung == "Trotzdem öffnen", "Antworten: nur Abbrechen und Trotzdem öffnen")
            p.pruefe(plan(entscheide(.fremdVeraltet(s))).hinweise.map(\.art) == [.sperreVeraltet], "veraltete Fremdsperre: Hinweis ohne Frage")
            if case .oeffnen = entscheide(.fremdVeraltet(s)) {} else { p.pruefe(false, "veraltete Fremdsperre fragt") }
            p.pruefe(plan(entscheide(.unlesbar)).hinweise.map(\.art) == [.sperrdateiFehler] && plan(entscheide(.unlesbar)).hinweise.first?.schwere == .info, "unlesbare Sperrdatei: Info")
            p.pruefe(plan(entscheide(.eigenerAbsturz(s))).hinweise.isEmpty && plan(entscheide(.eigene)).hinweise.isEmpty, "eigener Absturz und eigene Sperre: still")
            let konflikt = KonfliktKopien.finde(in: ["Fundus (conflicted copy 2026-12-19 120000).db"])
            let gemischt = plan(entscheide(.fremdVeraltet(s), sync: sync, konflikte: konflikt, neben: S.Nebendateien.Stand(wal: nil, shm: nil, journal: 4096)))
            p.pruefe(gemischt.hinweise.map(\.art) == [.konfliktkopien, .nebendateien, .sperreVeraltet], "Hinweise nach Schwere und Art sortiert: \(gemischt.hinweise.map(\.art))")

            // Nebendateien: VOR dem Öffnen nur im geteilten Ordner und nur mit Inhalt; WAL nur, wenn danach DELETE gilt
            typealias N = S.Nebendateien
            func vor(_ st: N.Stand, _ ziel: Datenbank.Journal, _ geteilt: Bool) -> Bool { N.vorDemOeffnen(st, zielmodus: ziel, geteilt: geteilt) != nil }
            p.pruefe(vor(N.Stand(journal: 4096), .wal, true) && vor(N.Stand(journal: 4096), .delete, true), "Journal mit Inhalt im Sync-Ordner: Hinweis")
            p.pruefe(!vor(N.Stand(journal: 4096), .delete, false) && !vor(N.Stand(journal: 0), .delete, true), "Journal lokal oder leer: kein Hinweis")
            p.pruefe(vor(N.Stand(wal: 4096), .delete, true) && !vor(N.Stand(wal: 4096), .wal, true) && !vor(N.Stand(wal: 4096), .delete, false), "WAL mit Inhalt nur bei Ziel DELETE im Sync-Ordner")
            p.pruefe(!vor(N.Stand(wal: 0, shm: 32768), .delete, true) && !vor(N.Stand(shm: 32768), .delete, true) && !vor(N.Stand(), .delete, true), "leeres WAL und -shm (Reste von 1.2): kein Hinweis")
            func lauf(_ st: N.Stand, _ modus: Datenbank.Journal) -> S.Hinweis? { N.imLauf(st, modus: modus) }
            p.pruefe(lauf(N.Stand(wal: 100), .delete)?.schwere == .kritisch && lauf(N.Stand(wal: 100), .wal) == nil, "im Lauf: WAL mit Inhalt nur im DELETE-Modus störend")
            p.pruefe(lauf(N.Stand(journal: 100), .wal) != nil && lauf(N.Stand(journal: 100), .delete) != nil && lauf(N.Stand(journal: 0), .delete) == nil, "im Lauf: Journal mit Inhalt immer störend")
            p.pruefe(lauf(N.Stand(wal: 0, shm: 32768), .delete) == nil && lauf(N.Stand(), .wal) == nil, "im Lauf: -shm und leeres WAL stören nicht")

            // Hinweise und Statuszeile
            let arts: [S.Hinweis] = [.dateiErsetzt(), .dateiFehlt(), .dateiGeaendert(), .sperrdateiFehler("x"), .fremdeSperre(s, jetzt: jetzt), .sperreVeraltet(s, jetzt: jetzt),
                                     .modusNichtUmgestellt(gewuenscht: .delete, tatsaechlich: .wal)]
            p.pruefe(Set(arts.map(\.id)).count == arts.count && arts.allSatisfy { !$0.text.isEmpty }, "je Art genau eine id, Texte vorhanden")
            p.pruefe(S.Hinweis.dateiErsetzt().schwere == .kritisch && S.Hinweis.dateiGeaendert().schwere == .warnung && S.Hinweis.fremdeSperre(s, jetzt: jetzt).schwere == .kritisch, "Schweregrade")
            let wechselA = S.Hinweis.modusNichtUmgestellt(gewuenscht: .delete, tatsaechlich: .wal), wechselB = S.Hinweis.modusNichtUmgestellt(gewuenscht: .wal, tatsaechlich: .delete)
            p.pruefe(wechselA.schwere == .warnung && wechselB.schwere == .info && wechselA.text.contains("DELETE") && wechselA.text.contains("WAL"), "Modus nicht umgestellt: Schwere je Richtung")
            p.pruefe(S.sortiere(arts).first?.schwere == .kritisch && S.sortiere(arts) == S.sortiere(arts.reversed()), "Sortierung stabil und schwerstes zuerst")
            p.pruefe(S.statusText(sync: lokal, journal: .wal) == "Lokaler Ordner · Journal: WAL" && S.statusText(sync: sync, journal: .delete) == "Sync-Ordner: Nextcloud · Journal: DELETE"
                     && S.statusText(sync: netz, journal: nil) == "Netzlaufwerk (smbfs)" && S.statusText(sync: wolke, journal: .delete).contains("Datei nur in der Cloud"), "Statuszeile")
            return p.meldung
        }

        registriere("Sync-Schutz/Dateiwache: Austausch (Inode) immer, Größe/Zeit nur ohne eigene Änderung, echte Dateien") {
            await basisTestordner("sync-wache") { ordner in
                var p = SyncTestPruefer()
                typealias D = SyncSchutz.DateiStand
                let t0 = Date(timeIntervalSince1970: 1_800_000_000)
                func stand(dev: Int32 = 1, ino: UInt64 = 10, groesse: Int64 = 100, mtime: Double = 5) -> D {
                    D(geraet: dev, inode: ino, groesse: groesse, geaendert: Date(timeIntervalSince1970: mtime), gelesen: t0)
                }
                let alt = stand()
                let vorher = t0.addingTimeInterval(-1), nachher = t0.addingTimeInterval(1)
                typealias E = SyncSchutz.Wache.Ergebnis
                let faelle: [(String, D?, Date, E)] = [
                    ("gleich", stand(), .distantPast, .unveraendert),
                    ("gleich, eigene Änderung dazwischen", stand(), nachher, .unveraendert),
                    ("Datei fehlt", nil, nachher, .fehlt),
                    ("andere Inode, ohne eigene Änderung", stand(ino: 11), .distantPast, .ersetzt),
                    ("andere Inode, trotz eigener Änderung", stand(ino: 11), nachher, .ersetzt),
                    ("anderes Gerät", stand(dev: 2), nachher, .ersetzt),
                    ("Größe anders, eigene Änderung danach", stand(groesse: 200), nachher, .eigeneAenderung),
                    ("Größe anders, keine eigene Änderung", stand(groesse: 200), .distantPast, .vonAussenGeaendert),
                    ("Größe anders, eigene Änderung davor", stand(groesse: 200), vorher, .vonAussenGeaendert),
                    ("Größe anders, eigene Änderung genau zur Messzeit", stand(groesse: 200), t0, .vonAussenGeaendert),
                    ("nur Änderungszeit anders, eigene Änderung danach", stand(mtime: 9), nachher, .eigeneAenderung),
                    ("nur Änderungszeit anders, keine eigene Änderung", stand(mtime: 9), .distantPast, .vonAussenGeaendert),
                ]
                for (name, neu, eigene, soll) in faelle {
                    let ist = SyncSchutz.Wache.vergleiche(alt: alt, neu: neu, eigeneAenderung: eigene)
                    p.pruefe(ist == soll, "\(name): \(ist) statt \(soll)")
                }
                // Echte Datei
                let fm = FileManager.default
                let f = ordner.appendingPathComponent("f.db")
                fm.createFile(atPath: f.path, contents: Data(repeating: 1, count: 100))
                p.pruefe(D.lies(ordner.appendingPathComponent("gibt-es-nicht")) == nil, "fehlende Datei: nil")
                guard let s0 = D.lies(f) else { return "Datei nicht lesbar" }
                p.pruefe(s0.groesse == 100 && SyncSchutz.Wache.vergleiche(alt: s0, neu: D.lies(f), eigeneAenderung: .distantPast) == .unveraendert, "unverändert")
                if let h = try? FileHandle(forWritingTo: f) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data([2])); try? h.close() }
                p.pruefe(SyncSchutz.Wache.vergleiche(alt: s0, neu: D.lies(f), eigeneAenderung: .distantPast) == .vonAussenGeaendert, "von außen angehängt")
                p.pruefe(SyncSchutz.Wache.vergleiche(alt: s0, neu: D.lies(f), eigeneAenderung: Date()) == .eigeneAenderung, "dieselbe Änderung nach eigenem Schreiben: kein Alarm")
                guard let s1 = D.lies(f) else { return "Datei nicht lesbar (2)" }
                let tmp = ordner.appendingPathComponent("tmp.db")
                fm.createFile(atPath: tmp.path, contents: Data(repeating: 3, count: 101))
                try? fm.removeItem(at: f); try? fm.moveItem(at: tmp, to: f)
                p.pruefe(SyncSchutz.Wache.vergleiche(alt: s1, neu: D.lies(f), eigeneAenderung: Date()) == .ersetzt, "Austausch per Umbenennen: ersetzt (auch nach eigenem Schreiben)")
                guard let s2 = D.lies(f) else { return "Datei nicht lesbar (3)" }
                try? fm.removeItem(at: f)
                p.pruefe(SyncSchutz.Wache.vergleiche(alt: s2, neu: D.lies(f), eigeneAenderung: .distantPast) == .fehlt, "gelöscht: fehlt")
                // Hinweise aus einem Wartungsschritt
                func hinweise(_ datei: E?, _ neben: SyncSchutz.Nebendateien.Stand = SyncSchutz.Nebendateien.Stand(), _ modus: Datenbank.Journal = .delete) -> [SyncSchutz.Hinweis.Art] {
                    SyncSchutz.hinweise(SyncSchutz.Wartung(stand: nil, datei: datei, nebendateien: neben, journal: modus)).map(\.art)
                }
                p.pruefe(hinweise(nil).isEmpty && hinweise(.unveraendert).isEmpty && hinweise(.eigeneAenderung).isEmpty, "keine Hinweise ohne Befund")
                p.pruefe(hinweise(.ersetzt) == [.dateiErsetzt] && hinweise(.fehlt) == [.dateiFehlt] && hinweise(.vonAussenGeaendert) == [.dateiGeaendert], "Hinweise je Ergebnis")
                p.pruefe(hinweise(nil, SyncSchutz.Nebendateien.Stand(wal: 10)) == [.nebendateien] && hinweise(nil, SyncSchutz.Nebendateien.Stand(wal: 10), .wal).isEmpty, "Nebendateien im Wartungsschritt")
                return p.meldung
            }
        }
    }
}
#endif
