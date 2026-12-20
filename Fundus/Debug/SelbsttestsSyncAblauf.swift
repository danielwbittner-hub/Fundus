#if DEBUG
import Foundation

/// Selbsttests des Pakets „Sync-Schutz“ (Logik-Strang Y), Teil Ablauf: der Sperrdatei-Wächter mit zwei „Macs“, die echte Ablage mit
/// `SyncSitzung` in einem (nachgestellten) Sync-Ordner und in einem lokalen Ordner, Journal-Wechsel an einer Kopie der Bibliothek.
/// Alles in Unterordnern von `basisTestordner`. Angemeldet in `gruppenLogikY()`.
extension Selbsttests {
    /// Umgebung eines „Macs“ für Tests: feste Sitzung, Rechner und Geräte-ID, Uhr und Prozessabfrage ersetzt.
    nonisolated private static func syncUmgebung(_ sitzung: String, _ host: String, _ geraet: String, pid: Int32 = 4242, uhr: SyncTestUhr,
                                                 prozess: @escaping (Int32) -> Sperrdatei.ProzessStatus = { _ in .lebt(start: nil) }) -> Sperrdatei.Umgebung {
        var u = Sperrdatei.Umgebung()
        u.sitzung = sitzung; u.host = host; u.geraet = geraet; u.pid = pid; u.jetzt = { uhr.jetzt }; u.prozess = prozess
        return u
    }

    static func gruppeSyncAblauf() {
        registriere("Sync-Schutz/Sperrdatei-Wächter: zwei Macs (Frage, Übernahme, Herzschlag überschreibt nie, Beenden löscht nur die eigene), veraltet, Absturz, Timer, Fehler") {
            await basisTestordner("sync-waechter") { ordner in
                var p = SyncTestPruefer()
                let fm = FileManager.default
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let uhr = SyncTestUhr(start)
                let lock = ordner.appendingPathComponent(Sperrdatei.dateiname)
                func inhalt() -> Sperrdatei.Inhalt? { (try? Data(contentsOf: lock)).flatMap(Sperrdatei.dekodiere) }
                let a = SperrdateiWaechter(ordner: ordner, umgebung: syncUmgebung("S-A", "Mac A", "GER-A", uhr: uhr))
                let b = SperrdateiWaechter(ordner: ordner, umgebung: syncUmgebung("S-B", "Mac B", "GER-B", uhr: uhr))
                p.pruefe(a.pruefe() == .frei && b.pruefe() == .frei && !fm.fileExists(atPath: lock.path), "leerer Ordner: frei, pruefe() schreibt nichts")

                let gemeldet = SyncTestSammler<Sperrdatei.Inhalt>()
                a.uebernehme(intervall: 3600, beiFremderSperre: { gemeldet.add($0) })
                p.pruefe(inhalt()?.sitzung == "S-A" && inhalt()?.host == "Mac A" && inhalt()?.geraet == "GER-A" && inhalt()?.herzschlag == start, "A schreibt seine Sperre")
                p.pruefe(a.pruefe() == .eigene && a.fehler == nil, "A erkennt sie als eigene")
                uhr.weiter(30); a.schlage()
                p.pruefe(inhalt()?.herzschlag == start.addingTimeInterval(30) && inhalt()?.start == start, "Herzschlag erneuert, Start bleibt")
                if case .fremdFrisch(let s) = b.pruefe() { p.pruefe(s.sitzung == "S-A", "B sieht A") } else { p.pruefe(false, "B sieht A nicht als frisch: \(b.pruefe())") }

                b.uebernehme(intervall: 3600)   // „Trotzdem öffnen“
                p.pruefe(inhalt()?.sitzung == "S-B", "B übernimmt die Sperre")
                a.schlage(); a.schlage()
                p.pruefe(inhalt()?.sitzung == "S-B", "A's Herzschlag überschreibt die fremde lebende Sperre nicht")
                p.pruefe(gemeldet.alle.map(\.sitzung) == ["S-B"], "A warnt genau einmal je Fremdsitzung: \(gemeldet.alle.map(\.sitzung))")
                a.beende()
                p.pruefe(inhalt()?.sitzung == "S-B", "A's Beenden lässt B's Sperre stehen")
                b.beende()
                p.pruefe(!fm.fileExists(atPath: lock.path), "B's Beenden löscht die eigene Sperre")

                // Veraltet: A schreibt, der Herzschlag bleibt aus, 100 s später übernimmt B ohne Frage
                a.uebernehme(intervall: 3600)
                uhr.weiter(100)
                if case .fremdVeraltet(let s) = b.pruefe() { p.pruefe(s.sitzung == "S-A", "veraltete Sperre von A") } else { p.pruefe(false, "100 s alte Sperre gilt nicht als veraltet: \(b.pruefe())") }
                b.uebernehme(intervall: 3600)
                p.pruefe(inhalt()?.sitzung == "S-B", "B übernimmt die veraltete Sperre")
                b.beende(); a.beende()
                p.pruefe(!fm.fileExists(atPath: lock.path), "aufgeräumt")

                // Unlesbare Datei (halb synchronisiert) wird ersetzt
                try? Data("{kaputt".utf8).write(to: lock)
                p.pruefe(b.pruefe() == .unlesbar, "kaputte Sperrdatei: unlesbar")
                b.uebernehme(intervall: 3600)
                p.pruefe(inhalt()?.sitzung == "S-B", "unlesbare Sperrdatei ersetzt")
                b.beende()

                // Eigener Absturz am selben Mac: die alte Sperre eines toten Prozesses wird still übernommen
                let tot = Sperrdatei.Inhalt(sitzung: "S-A0", host: "Mac A", geraet: "GER-A", benutzer: "daniel", pid: 54321, appVersion: "1.3", start: start, herzschlag: start)
                try? Sperrdatei.kodiere(tot).write(to: lock)
                let nachAbsturz = SperrdateiWaechter(ordner: ordner, umgebung: syncUmgebung("S-A1", "Mac A", "GER-A", pid: 111, uhr: uhr, prozess: { $0 == 54321 ? .tot : .lebt(start: nil) }))
                if case .eigenerAbsturz = nachAbsturz.pruefe() {} else { p.pruefe(false, "toter Prozess am selben Mac: \(nachAbsturz.pruefe())") }
                let zweiteInstanz = SperrdateiWaechter(ordner: ordner, umgebung: syncUmgebung("S-A2", "Mac A", "GER-A", pid: 111, uhr: uhr, prozess: { _ in .lebt(start: nil) }))
                if case .andererProzess = zweiteInstanz.pruefe() {} else { p.pruefe(false, "lebender Prozess am selben Mac: \(zweiteInstanz.pruefe())") }
                try? fm.removeItem(at: lock)

                // Der Timer schlägt von selbst (Intervall 0,1 s; das System darf den Takt etwas strecken)
                let vorher = uhr.anzahl
                a.uebernehme(intervall: 0.1)
                for _ in 0..<100 where uhr.anzahl < vorher + 3 { try? await Task.sleep(nanoseconds: 50_000_000) }
                p.pruefe(uhr.anzahl >= vorher + 3, "Timer-Herzschlag: \(uhr.anzahl - vorher) Schläge")
                a.beende()
                p.pruefe(!fm.fileExists(atPath: lock.path), "nach dem Beenden keine Sperre, kein Timer-Rest")
                // Ein verspäteter Herzschlag (z. B. der Aufwachen-Task, der erst nach dem Beenden an die Reihe kommt) schreibt nichts mehr
                a.schlage()
                p.pruefe(!fm.fileExists(atPath: lock.path), "schlage() nach beende() legt keine neue Sperre an")
                a.uebernehme(intervall: 3600)
                p.pruefe(inhalt()?.sitzung == "S-A", "ein neues uebernehme() nach beende() schreibt wieder")
                a.beende()
                p.pruefe(!fm.fileExists(atPath: lock.path), "und beende() räumt wieder auf")

                // Fehler (Ordner fehlt): nie ein Absturz, nur eine Warnung
                let weg = SperrdateiWaechter(ordner: ordner.appendingPathComponent("gibt/es/nicht"), umgebung: syncUmgebung("S-W", "Mac W", "GER-W", uhr: uhr))
                weg.uebernehme(intervall: 3600)
                p.pruefe(weg.fehler?.contains("nicht schreiben") == true && weg.pruefe() == .frei, "fehlender Ordner: Warnung statt Absturz (\(weg.fehler ?? "nil"))")
                weg.schlage(); weg.beende()
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Ablauf: zwei Macs im Sync-Ordner (echte Ablage, DELETE) – Frage, Fremdsperre-Warnung, Dateiwache, Nebendateien, Konfliktkopien") {
            await basisTestordner("sync-ablauf") { ordner in
                var p = SyncTestPruefer()
                let fm = FileManager.default
                let home = ordner.appendingPathComponent("home")
                let sammlung = home.appendingPathComponent("Library/CloudStorage/OneDrive-Test/Sammlung")
                try? fm.createDirectory(at: sammlung, withIntermediateDirectories: true)
                let db = sammlung.appendingPathComponent("Fundus.db")
                let uhr = SyncTestUhr(Date(timeIntervalSince1970: (Date().timeIntervalSince1970).rounded(.down)))

                // Mac A öffnet: nichts da → öffnen, Journal DELETE (Sync-Ordner erkannt)
                let wA = SperrdateiWaechter(ordner: sammlung, umgebung: syncUmgebung("S-A", "Mac A", "GER-A", uhr: uhr))
                let entA = SyncSchutz.pruefeVorOeffnen(ordner: sammlung, waechter: wA, wahl: .automatisch, home: home.path, jetzt: uhr.jetzt)
                guard case .oeffnen(let planA) = entA else { return "Mac A wurde gefragt: \(entA)" }
                p.pruefe(planA.journal == .delete && planA.sync.namen == "OneDrive" && planA.hinweise.isEmpty, "Plan A: \(planA)")
                guard let ablageA = try? Ablage(dbURL: db, journal: planA.journal) else { return "Ablage A nicht geöffnet" }
                let sA = SyncSitzung(ablage: ablageA, waechter: wA, plan: planA)
                await sA.beginne(intervall: 3600)
                p.pruefe(await ablageA.journalModus() == .delete && sA.hinweise.isEmpty, "A läuft im DELETE-Modus ohne Hinweise")
                p.pruefe(sA.statusText == "Sync-Ordner: OneDrive · Journal: DELETE", "Status: \(sA.statusText)")
                p.pruefe(syncNamen(sammlung) == ["Fundus.db", "Fundus.lock"], "A: nur Datenbank und Sperrdatei im Ordner: \(syncNamen(sammlung))")
                let board = await ablageA.neuesBoard(name: "Zwei")
                _ = await ablageA.fuegeNotiz(board: board, x: 1, y: 2)
                await sA.wartung()
                p.pruefe(sA.hinweise.isEmpty, "eigene Schreibvorgänge lösen keinen Alarm aus: \(sA.hinweise.map(\.art))")
                p.pruefe(syncNamen(sammlung) == ["Fundus.db", "Fundus.lock"], "DELETE-Modus: auch nach dem Schreiben keine Nebendateien")

                // Mac B will dieselbe Sammlung öffnen: frische Fremdsperre → Frage mit Hinweis-Charakter
                let wB = SperrdateiWaechter(ordner: sammlung, umgebung: syncUmgebung("S-B", "Mac B", "GER-B", uhr: uhr))
                let entB = SyncSchutz.pruefeVorOeffnen(ordner: sammlung, waechter: wB, wahl: .automatisch, home: home.path, jetzt: uhr.jetzt)
                guard case .fragen(let frage, let planB) = entB else { return "Mac B wurde nicht gefragt: \(entB)" }
                p.pruefe(frage.text.contains("Mac A") && frage.text.contains("keine echte Sperre"), "Frage nennt Mac A und dass die Sperre nur ein Hinweis ist")
                guard let ablageB = try? Ablage(dbURL: db, journal: planB.journal) else { return "Ablage B nicht geöffnet" }
                let sB = SyncSitzung(ablage: ablageB, waechter: wB, plan: planB)
                await sB.beginne(intervall: 3600)   // = „Trotzdem öffnen“
                p.pruefe(sB.hinweise.isEmpty, "B: keine Hinweise (\(sB.hinweise.map(\.art)))")

                // A wacht auf (Ruhezustand) und findet B's Sperre: Warnung, die Sperre bleibt B's
                sA.aufgewacht()
                for _ in 0..<60 where !sA.hinweise.contains(where: { $0.art == .fremdeSperre }) { try? await Task.sleep(nanoseconds: 50_000_000) }
                p.pruefe(sA.hinweise.first?.art == .fremdeSperre && sA.hinweise.first?.schwere == .kritisch, "A warnt vor Mac B: \(sA.hinweise.map(\.art))")

                // B schreibt: für A ist das eine Änderung von außen (A selbst hat nichts geschrieben)
                _ = await ablageB.neuesBoard(name: "Von B")
                await sA.wartung()
                p.pruefe(sA.hinweise.contains { $0.art == .dateiGeaendert }, "Dateiwache: Änderung von außen bemerkt: \(sA.hinweise.map(\.art))")

                // Nebendateien tauchen im Betrieb auf (anderer Schreiber mit WAL) und verschwinden wieder
                fm.createFile(atPath: db.path + "-wal", contents: Data(repeating: 7, count: 64))
                await sA.wartung()
                p.pruefe(sA.hinweise.contains { $0.art == .nebendateien && $0.schwere == .kritisch }, "WAL mit Inhalt im DELETE-Betrieb: Hinweis")
                try? fm.removeItem(atPath: db.path + "-wal")
                await sA.wartung()
                p.pruefe(!sA.hinweise.contains { $0.art == .nebendateien }, "Hinweis verschwindet mit der Nebendatei")

                // Konfliktkopien
                let konflikt = sammlung.appendingPathComponent("Fundus (conflicted copy 2026-12-19 120000).db")
                fm.createFile(atPath: konflikt.path, contents: Data("x".utf8))
                await sA.aktualisiereKonflikte()
                p.pruefe(sA.hinweise.contains { $0.art == .konfliktkopien && $0.schwere == .kritisch }, "Konfliktkopie gemeldet")
                try? fm.removeItem(at: konflikt)
                await sA.aktualisiereKonflikte()
                p.pruefe(!sA.hinweise.contains { $0.art == .konfliktkopien }, "Konfliktkopie weg → Hinweis weg")

                // Ein Sync-Client ersetzt die Datei (neue Inode): kritisch und dauerhaft
                let tmp = sammlung.appendingPathComponent("Fundus.db.tmp-sync")
                do { try fm.copyItem(at: db, to: tmp); try fm.removeItem(at: db); try fm.moveItem(at: tmp, to: db) } catch { return "Austausch nicht nachgestellt: \(error)" }
                await sA.wartung(); await sA.wartung()
                p.pruefe(sA.hinweise.contains { $0.art == .dateiErsetzt && $0.schwere == .kritisch }, "ersetzte Datei: kritischer Hinweis, bleibt bestehen")
                p.pruefe(sA.hinweise.first?.schwere == .kritisch, "schwerste Hinweise zuerst")

                await sB.beende()
                await sA.beende()
                p.pruefe(syncNamen(sammlung) == ["Fundus.db"], "nach dem Beenden: nur Fundus.db (Sperren weg, nichts übrig): \(syncNamen(sammlung))")
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Ablauf: lokaler Ordner (WAL) – Ruhe-Checkpoint ohne Fehlalarm, Beenden hinterlässt nur Fundus.db, Standard der Ablage bleibt WAL") {
            await basisTestordner("sync-lokal") { ordner in
                var p = SyncTestPruefer()
                let sammlung = ordner.appendingPathComponent("Sammlung")
                try? FileManager.default.createDirectory(at: sammlung, withIntermediateDirectories: true)
                let db = sammlung.appendingPathComponent("Fundus.db"), wal = syncAnhang(db, "-wal")
                let waechter = SperrdateiWaechter(ordner: sammlung)   // echte Umgebung dieses Rechners
                let ent = SyncSchutz.pruefeVorOeffnen(ordner: sammlung, waechter: waechter, wahl: .automatisch, home: ordner.appendingPathComponent("home").path)
                guard case .oeffnen(let plan) = ent, plan.journal == .wal, plan.hinweise.isEmpty else { return "lokaler Ordner: unerwartete Entscheidung \(ent)" }
                guard let ablage = try? Ablage(dbURL: db) else { return "Ablage nicht geöffnet" }
                p.pruefe(await ablage.journalModus() == .wal, "Ablage(dbURL:) ohne Angabe bleibt bei WAL (Verhalten wie bisher)")
                let sitzung = SyncSitzung(ablage: ablage, waechter: waechter, plan: plan)
                await sitzung.beginne(intervall: 3600)
                p.pruefe(sitzung.statusText == "Lokaler Ordner · Journal: WAL" && sitzung.hinweise.isEmpty, "Status und Hinweise: \(sitzung.statusText)")
                let s0 = await ablage.syncWartung(vorher: nil, ruhe: 3600).stand
                for i in 0..<30 { _ = await ablage.neuesBoard(name: "B\(i)") }
                p.pruefe(syncGroesse(wal) > 0, "Vorbedingung: WAL hat Inhalt")
                let w0 = await ablage.syncWartung(vorher: s0, ruhe: 3600)
                p.pruefe(syncGroesse(wal) > 0 && [.unveraendert, .eigeneAenderung].contains(w0.datei), "nicht ruhig: kein Checkpoint, kein Alarm (\(String(describing: w0.datei)))")
                p.pruefe(SyncSchutz.hinweise(w0).isEmpty, "WAL mit Inhalt im WAL-Betrieb ist normal: kein Hinweis")
                let w1 = await ablage.syncWartung(vorher: w0.stand, ruhe: 0)
                p.pruefe(syncGroesse(wal) == 0 && [.unveraendert, .eigeneAenderung].contains(w1.datei), "ruhig: WAL zurückgeschrieben, der eigene Checkpoint löst keinen Alarm aus (\(String(describing: w1.datei)))")
                p.pruefe(SyncSchutz.hinweise(w1).isEmpty && w1.journal == .wal, "keine Hinweise nach dem Ruhe-Checkpoint")
                let kopie = ordner.appendingPathComponent("nur-haupt.db")
                try? syncKopiere(db, kopie)
                if let k = try? Datenbank(pfad: kopie.path) {
                    p.pruefe(syncZahl(k, "SELECT COUNT(*) FROM board") == 31, "Hauptdatei allein enthält alles (\(syncZahl(k, "SELECT COUNT(*) FROM board") ?? -1) Bereiche)")
                    k.schliesse()
                }
                _ = await ablage.neuesBoard(name: "noch eins")   // wieder Inhalt im WAL, dann sauber beenden
                p.pruefe(syncNamen(sammlung).contains("Fundus.lock"), "Sperrdatei liegt im Betrieb im Ordner")
                sitzung.gibSperreFrei()
                p.pruefe(!syncNamen(sammlung).contains("Fundus.lock"), "gibSperreFrei(): Sperre sofort und synchron weg")
                sitzung.aufgewacht()   // der Aufwachen-Task kommt erst nach dem Beenden an die Reihe: er darf die Sperre nicht neu anlegen
                try? await Task.sleep(nanoseconds: 300_000_000)
                p.pruefe(!syncNamen(sammlung).contains("Fundus.lock"), "aufgewacht() nach gibSperreFrei(): keine neue Sperre")
                await sitzung.beende()
                p.pruefe(syncNamen(sammlung) == ["Fundus.db"], "nach dem Beenden nur Fundus.db: \(syncNamen(sammlung))")
                p.pruefe(syncKopf(db) == "2/2", "Datei bleibt im WAL-Modus (Kopf \(syncKopf(db)))")
                if let k = try? Datenbank(pfad: db.path) {
                    p.pruefe(syncZahl(k, "SELECT COUNT(*) FROM board") == 32 && syncIntegritaet(k) == ["ok"], "alles in Fundus.db, integrity_check ok")
                    k.schliesse()
                }
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Ablauf: Modus ließ sich nicht umstellen → Hinweis (zweite Verbindung hält die Datei offen)") {
            await basisTestordner("sync-modus") { ordner in
                var p = SyncTestPruefer()
                let db = ordner.appendingPathComponent("Fundus.db")
                guard let x = try? Ablage(dbURL: db) else { return "Ablage X nicht geöffnet" }
                guard let y = try? Ablage(dbURL: db, journal: .delete) else { return "Ablage Y nicht geöffnet" }
                p.pruefe(await y.journalModus() == .wal, "Y wollte DELETE und meldet den tatsächlichen Modus WAL")
                let plan = SyncSchutz.Plan(journal: .delete, sync: SyncErkennung.Befund(), hinweise: [])
                let sitzung = SyncSitzung(ablage: y, waechter: SperrdateiWaechter(ordner: ordner), plan: plan)
                await sitzung.beginne(intervall: 3600)
                p.pruefe(sitzung.hinweise.map(\.art) == [.modusNichtUmgestellt] && sitzung.hinweise.first?.schwere == .warnung, "Hinweis: \(sitzung.hinweise.map(\.art))")
                p.pruefe(sitzung.statusText.hasSuffix("Journal: WAL"), "Status zeigt den tatsächlichen Modus: \(sitzung.statusText)")
                await sitzung.beende()
                await x.schliesse()
                p.pruefe(syncNamen(ordner) == ["Fundus.db"], "alles geschlossen: nur Fundus.db (\(syncNamen(ordner)))")
                return p.meldung
            }
        }

        registriere("Sync-Schutz/Bibliothek: Journal-Wechsel an einer Kopie der Bibliothek – Zählungen und Integrität unverändert, laufende Verbindung bleibt WAL") {
            await basisTestordner("sync-kopie") { ordner in
                var p = SyncTestPruefer()
                // Die Selbsttest-Verbindung (ohne Wunsch) fasst den Modus der laufenden Bibliothek nicht an
                p.pruefe(kontext.db.journal == .wal && kontext.db.lies("PRAGMA journal_mode") { $0.text(0) } == ["wal"], "laufende Bibliothek bleibt im WAL-Modus (\(kontext.db.journal))")
                let live = zaehlen(kontext.db)
                let kopie = ordner.appendingPathComponent("Fundus.db")
                guard kontext.db.exec("VACUUM INTO '\(kopie.path.replacingOccurrences(of: "'", with: "''"))'") else { return "Kopie per VACUUM INTO nicht angelegt" }
                @MainActor func geprueft(_ was: String, _ modus: Datenbank.Journal, kopf: String) async {
                    guard let a = try? Ablage(dbURL: kopie, journal: modus) else { p.pruefe(false, "\(was): Ablage nicht geöffnet"); return }
                    p.pruefe(await a.journalModus() == modus, "\(was): Modus")
                    await a.schliesse()
                    p.pruefe(syncKopf(kopie) == kopf, "\(was): Kopf \(syncKopf(kopie)) statt \(kopf)")
                    p.pruefe(syncNamen(ordner).filter { !$0.hasSuffix(".vor-1.3") } == ["Fundus.db"], "\(was): nach schliesse() nur Fundus.db (\(syncNamen(ordner)))")
                    guard let sicht = try? Datenbank(pfad: kopie.path) else { p.pruefe(false, "\(was): Kopie nicht lesbar"); return }
                    p.pruefe(zaehlen(sicht) == live, "\(was): Zählungen \(zaehlen(sicht)) statt \(live)")
                    p.pruefe(syncIntegritaet(sicht) == ["ok"], "\(was): integrity_check")
                    sicht.schliesse()
                }
                await geprueft("DELETE", .delete, kopf: "1/1")
                await geprueft("WAL", .wal, kopf: "2/2")
                await geprueft("DELETE (zweites Mal)", .delete, kopf: "1/1")
                return p.meldung
            }
        }
    }
}
#endif
