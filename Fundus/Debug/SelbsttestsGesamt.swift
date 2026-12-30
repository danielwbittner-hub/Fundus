#if DEBUG
import Foundation

/// Selbsttests der Zusammenführung (Logik-Strang Gesamt): Sicherung über `VACUUM INTO`, Journal-Modus der Tests, Testhygiene.
/// Angemeldet in `gruppenLogikBasis()` (die Hygiene-Prüfung am Ende von `gruppenLogikZ()`). Alles in Unterordnern von `basisTestordner`.
extension Selbsttests {

    // MARK: Journal-Modus der Tests

    /// Modus, in dem die Tests ihre Bibliotheken anlegen: WAL wie Version 1.2. Mit `FUNDUS_TEST_JOURNAL=delete` in der Umgebung von
    /// `Werkzeuge/dev-run.sh` läuft dieselbe Suite im DELETE-Modus (Sync-Ordner); `registriereBeideModi` fährt einzelne Tests immer in beiden.
    static var testJournal: Datenbank.Journal = ProcessInfo.processInfo.environment["FUNDUS_TEST_JOURNAL"] == "delete" ? .delete : .wal
    /// Wie die über `testAblage` geöffneten Bibliotheken wirklich stehen (nach dem Dateikopf, nicht nach dem Wunsch).
    private(set) static var testModi: [Datenbank.Journal] = []

    /// Öffnet eine Test-Bibliothek im Modus des Laufs. Zweitverbindungen der Tests öffnen weiter ohne `journal:` und lassen den Modus unberührt.
    static func testAblage(_ url: URL) throws -> Ablage {
        let a = try Ablage(dbURL: url, journal: testJournal)
        testModi.append(syncKopf(url) == "2/2" ? .wal : .delete)
        return a
    }

    /// Meldet einen Test, der seine Bibliotheken über `testAblage` öffnet, zweimal an: im Modus des Laufs und als „… [DELETE]“.
    /// Beide Läufe prüfen zusätzlich, dass die Bibliotheken wirklich im gemeinten Modus standen.
    static func registriereBeideModi(_ name: String, _ lauf: @escaping () async -> String?) {
        registriere(name) { await imModus(testJournal, lauf) }
        if testJournal != .delete { registriere(name + " [DELETE]") { await imModus(.delete, lauf) } }
    }

    private static func imModus(_ modus: Datenbank.Journal, _ lauf: () async -> String?) async -> String? {
        let vorher = testJournal
        testJournal = modus; testModi = []
        defer { testJournal = vorher }
        if let meldung = await lauf() { return meldung }   // auch „SKIP:…“
        return testModi.isEmpty || testModi.contains { $0 != modus } ? "Bibliotheken nicht im Modus \(modus): \(testModi)" : nil
    }

    // MARK: Übersprungene Tests

    /// Wie `uebersprungen` (der Lauf zählt den Test als bestanden, im Log und in der Ergebnisdatei steht „übersprungen: …“), aber mit
    /// `FUNDUS_SELBSTTEST_STRENG=1` in der Umgebung von `Werkzeuge/dev-run.sh` gilt ein übersprungener Test als FEHLER. So lässt sich ein
    /// Lauf erzwingen, der nichts auslässt (Mac mit Sprachmodell und Vision, echte Bibliothek). Alle Tests dieses Strangs rufen diese
    /// Funktion statt `uebersprungen` (Selbsttests.swift selbst ist nicht änderbar).
    static func ueberspringe(_ grund: String) -> String {
        ProcessInfo.processInfo.environment["FUNDUS_SELBSTTEST_STRENG"] == "1" ? "übersprungen, aber FUNDUS_SELBSTTEST_STRENG=1: \(grund)" : uebersprungen(grund)
    }

    // MARK: Zeitmessung

    /// Rechenzeit des aufrufenden Threads in ms. Für Leistungsgrenzen statt der Wanduhr: Eine belastete Maschine (parallele Builds, ANE,
    /// Datenträger) dehnt die Wanduhr um ein Mehrfaches (gemessen: 4- bis 8-fach), die Rechenzeit kaum. Nur für Abschnitte OHNE `await`
    /// (der Thread wechselt dort). shortcut: zählt Warten auf Datenträger nicht mit; wer genau das prüfen will, misst mit der Wanduhr.
    nonisolated static func rechenzeitMs() -> Double {
        var t = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
        return Double(t.tv_sec) * 1000 + Double(t.tv_nsec) / 1e6
    }

    // MARK: Gruppe

    static func gruppeGesamt() {
        einstellungenVorher = einstellungsdateien()

        registriere("Journal/Testmodus: Test-Bibliotheken entstehen im Modus des Laufs (FUNDUS_TEST_JOURNAL), eine Zweitverbindung lässt ihn unberührt") {
            await basisTestordner("journal-testmodus") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let zweit = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht angelegt" }
                var f: [String] = []
                if await a.journalModus() != testJournal { f.append("Ablage steht im Modus \(await a.journalModus()) statt \(testJournal)") }
                if zweit.journal != testJournal { f.append("Zweitverbindung meldet \(zweit.journal) statt \(testJournal)") }
                if testModi.last != testJournal { f.append("Dateikopf \(syncKopf(url)) passt nicht zu \(testJournal)") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Datenbank/Transaktion: Commit wartet auf fremde Leser (commitGeduld) und rollt dann zurück, fremder Schreiber hält BEGIN auf, Fehler (auch in exec, auch verschachtelt) rollen alles zurück, nie bleibt eine Transaktion offen (WAL und DELETE)") {
            var fehler: [String] = []
            for modus in [Datenbank.Journal.wal, .delete] {
                if let meldung = await basisTestordner("transaktion", { gesamtTransaktion(modus, $0) }) { fehler.append("\(modus): \(meldung)") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Schreibfehler/Schleifen: bei dauerhaft scheiternden Schreibzugriffen enden „Alles löschen“ und die Hintergrundpflege (Bedeutungssuche, Tags) in Sekunden, die Ablage meldet false und verliert nichts, danach klappt alles wieder") {
            await basisTestordner("schreibfehler") { await gesamtSchreibfehler($0) }
        }

        registriereBeideModi("Undo/Löschen: ersetzeInhalt bringt gelöschte Karten mit hinzugefügt-/Dateidatum und abgelehnten Tag-Vorschlägen zurück (auch beim zweiten Mal), eine neue Karte mit wiederverwendeter ID bleibt unberührt") {
            await basisTestordner("undo-zeiten") { await gesamtUndo($0) }
        }

        registriere("Sicherung/Konsistenz: Schreibzugriffe während der Sicherung gehen nicht verloren, die Kopie ist ein ganzer Stand (WAL und DELETE)") {
            var fehler: [String] = []
            for modus in [Datenbank.Journal.wal, .delete] {
                if let meldung = await basisTestordner("sicherung-konsistenz", { await gesamtKonsistenz(modus, $0) }) { fehler.append("\(modus): \(meldung)") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sicherung/Aufbau: Stand nur im WAL ist drin, Einzeldatei, Quelle unberührt, Wochen-Backup mit Vorschau, nie überschrieben (gleiche Minute → -2)") {
            await basisTestordner("sicherung-aufbau") { await gesamtAufbau($0) }
        }

        registriere("Sicherung/Aufbewahrung: 10 regelmäßige und 8 wöchentliche, Zwischenstände (….part) zählen nicht mit, alte Reste verschwinden") {
            await basisTestordner("sicherung-aufbewahrung") { await gesamtAufbewahrung($0) }
        }

        registriere("Sicherung/Fehler: Ordner nicht beschreibbar, zu wenig Platz, unlesbare oder fehlende Quelle – Meldung statt Absturz, keine Reste, Quelle heil, nächster Versuch gelingt") {
            await basisTestordner("sicherung-fehler") { await gesamtFehler($0) }
        }
    }

    /// Letzter Test der Logik-Gruppen (angemeldet am Ende von `gruppenLogikZ()`): Kein Test hat Einstellungsdateien hinterlassen.
    static func gruppeGesamtHygiene() {
        registriere("Testhygiene: der Lauf hat keine neue Einstellungsdatei (plist) mit „fundus“ oder „selbsttest“ im Namen in ~/Library/Preferences hinterlassen") {
            let neu = einstellungsdateien().subtracting(einstellungenVorher).sorted()
            return neu.isEmpty ? nil : "neue Dateien in ~/Library/Preferences: \(neu.prefix(8)) (UserDefaults-Suite nur mit absolutem Pfad im Testordner)"
        }
    }

    private static var einstellungenVorher: Set<String> = []

    private static func einstellungsdateien() -> Set<String> {
        let ordner = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
        let namen = (try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? []
        // Die eigene Domain der App (<Bundle-ID>.plist: Fensterposition, Merker) entsteht beim ersten Lauf unter einer neuen Dev-ID mitten im Lauf; das ist kein Leck.
        let eigene = (Bundle.main.bundleIdentifier ?? "") + ".plist"
        return Set(namen.filter { $0 != eigene && $0.hasSuffix(".plist") && ($0.lowercased().contains("fundus") || $0.lowercased().contains("selbsttest")) })
    }

    // MARK: Sicherung

    nonisolated private static func gesamtOrdner(_ ordner: URL, _ namen: [String]) -> [URL] {
        namen.map { name in
            let u = ordner.appendingPathComponent(name, isDirectory: true)
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
            return u
        }
    }

    /// Schaltet für `arbeit` alle Schreibzugriffe der Ablage ab (`PRAGMA query_only`: Datenträger voll oder schreibgeschützt). Endet `arbeit` nicht
    /// in `sekunden`, wird der Schutz aufgehoben: Die hängende Schleife, die der Test aufdecken will, endet dann von selbst, statt die übrigen
    /// Tests zu bremsen. false = nicht rechtzeitig fertig.
    private static func gesamtGeschuetzt(_ a: Ablage, sekunden: Double = 8, _ arbeit: @escaping @Sendable () async -> Void) async -> Bool {
        await a.gesamtSchreibschutz(true)
        let fertig = SyncTestSammler<Bool>()
        let aufgabe = Task { await arbeit(); fertig.add(true) }
        let ende = Date().addingTimeInterval(sekunden)
        while fertig.alle.isEmpty, Date() < ende { try? await Task.sleep(for: .milliseconds(25)) }
        let rechtzeitig = !fertig.alle.isEmpty
        await a.gesamtSchreibschutz(false)
        await aufgabe.value
        return rechtzeitig
    }

    private static func gesamtSchreibfehler(_ ordner: URL) async -> String? {
        let url = ordner.appendingPathComponent("Fundus.db")
        guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht angelegt" }
        let suite = ordner.appendingPathComponent("einstellungen").path   // absoluter Pfad: Plist verschwindet mit dem Testordner
        guard let einst = UserDefaults(suiteName: suite) else { return "Einstellungen nicht angelegt" }
        defer { einst.removePersistentDomain(forName: suite) }
        einst.set(true, forKey: Bedeutungssuche.schluesselAktiv); einst.set(true, forKey: Tagassistent.schluesselText)
        let sem = Bedeutungssuche(ablage: a, einbettung: semantikEinbettung, einstellungen: einst)
        let tag = Tagassistent(ablage: a, einstellungen: einst, vorschauOrdner: ordner.appendingPathComponent(".vorschau", isDirectory: true), pausenGrund: { nil }, pausenIntervall: .milliseconds(5))
        let kasten = TagsKasten(sicht)
        var f: [String] = []
        var ids: [Int] = []
        for i in 0..<12 { ids.append(await a.semantikTestKarte(name: "Dok\(i).pdf", tags: i == 0 ? "alt" : "", text: TagsTestdaten.alle[i % 4] + " Nr \(i)")) }
        await a.semantikSchemaSicher(); await a.tagsSchemaSicher()
        func zahl(_ tabelle: String) -> Int { syncZahl(sicht, "SELECT COUNT(*) FROM \(tabelle)") ?? -1 }
        func fuelle() {   // Zeilen, die „Alles löschen“ entfernen muss (modell „test“ ist fremd: die Pflege der Bedeutungssuche löscht sie später selbst)
            for id in ids {
                sicht.schreibe("INSERT OR REPLACE INTO vektor(eintrag_id,modell,dim,daten,quellhash,stand) VALUES(?,'test',1,zeroblob(4),'x',0)", [.ganz(id)])
                sicht.schreibe("INSERT OR REPLACE INTO tag_beschreibung(eintrag_id,text,quelle,stand) VALUES(?,'b','extraktiv',0)", [.ganz(id)])
            }
        }

        // 1. „Alles löschen“: endet, löscht dabei nichts (nichts ging, nichts gilt als gelöscht) und klappt danach
        fuelle()
        let unter = SyncTestSammler<Int>()
        if await !gesamtGeschuetzt(a, { await sem.loescheAlles(); unter.add(syncZahl(kasten.wert, "SELECT COUNT(*) FROM vektor") ?? -1) }) { f.append("Bedeutungssuche.loescheAlles hängt bei Schreibfehlern") }
        if unter.alle != [12] { f.append("Vektoren nach dem Löschversuch unter Schreibschutz: \(unter.alle)") }
        fuelle()
        await sem.loescheAlles()
        if zahl("vektor") != 0 { f.append("Bedeutungssuche.loescheAlles danach: \(zahl("vektor")) Vektoren übrig") }

        fuelle()
        let unterT = SyncTestSammler<Int>()
        if await !gesamtGeschuetzt(a, { await tag.loescheAlles(); unterT.add(syncZahl(kasten.wert, "SELECT COUNT(*) FROM tag_beschreibung") ?? -1) }) { f.append("Tagassistent.loescheAlles hängt bei Schreibfehlern") }
        if unterT.alle != [12] { f.append("Beschreibungen nach dem Löschversuch unter Schreibschutz: \(unterT.alle)") }
        fuelle()
        await tag.loescheAlles()
        if zahl("tag_beschreibung") != 0 { f.append("Tagassistent.loescheAlles danach: \(zahl("tag_beschreibung")) Beschreibungen übrig") }

        // 2. Die Ablage meldet den Fehlschlag und lässt alles beim Alten
        await a.gesamtSchreibschutz(true)
        let (tags, entfernt, inhalt, ergebnis) = (await a.setzeTags(ids[1], "neu"), await a.entferne(ids[2]), await a.setzeInhalt(ids[3], name: "x", inhalt: "y"),
                                                  await a.tagsSpeichereErgebnis(ids[4], stufe: "text", signatur: "s", texthash: "h", ergebnis: TagAnalyse.Ergebnis(vorschlaege: [:], beschreibung: nil, vektor: nil)))
        let stand = (await a.tagsVon(ids[1]), await a.tagsVon(ids[2]))
        await a.gesamtSchreibschutz(false)
        if tags || entfernt || inhalt || ergebnis { f.append("unter Schreibschutz melden setzeTags \(tags), entferne \(entfernt), setzeInhalt \(inhalt), tagsSpeichereErgebnis \(ergebnis) (erwartet false)") }
        if stand.0 != "" || stand.1 == nil { f.append("unter Schreibschutz verändert: Tags \(String(describing: stand.0)), Karte weg: \(stand.1 == nil)") }
        let wieder = await a.setzeTags(ids[1], "neu"), danach = await a.tagsVon(ids[1])
        if !wieder || danach != "neu" { f.append("setzeTags nach dem Aufheben des Schreibschutzes: \(wieder), Tags \(String(describing: danach))") }

        // 3. Hintergrundpflege der Tags: gibt nach drei Schreibfehlern in Folge auf (statt endlos dieselben Karten zu versuchen), danach holt ein neuer Lauf alles nach
        let gesamt = zahl("eintrag")
        let bearbeitetVorher = await tag.bearbeitet["text"] ?? 0
        let nochLaeuft = SyncTestSammler<Bool>()
        if await !gesamtGeschuetzt(a, { await tag.starteTagPflege(pause: .zero); await tag.warteAufPflege(); nochLaeuft.add(await tag.laeuft) }) { f.append("Tag-Pflege hängt bei Schreibfehlern") }
        if (await tag.bearbeitet["text"] ?? 0) != bearbeitetVorher || nochLaeuft.alle != [false] { f.append("Tag-Pflege unter Schreibschutz: bearbeitet \(await tag.bearbeitet["text"] ?? 0), läuft noch \(nochLaeuft.alle)") }
        await tag.starteTagPflege(pause: .zero)
        await tag.warteAufPflege()
        let text = syncZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='text'") ?? -1
        if text != gesamt { f.append("nach dem Aufheben: \(text) von \(gesamt) Karten analysiert") }

        // 4. Pflege der Bedeutungssuche (braucht das Sprachmodell): endet ebenfalls, fremde Vektoren bleiben, danach werden sie ersetzt
        if let modell = await semantikEinbettung.modell() {
            fuelle()
            let laeuft = SyncTestSammler<Bool>()
            if await !gesamtGeschuetzt(a, { await sem.starteSemantikPflege(pause: .zero); await sem.warteAufPflege(); laeuft.add(await sem.laeuft) }) { f.append("Pflege der Bedeutungssuche hängt bei Schreibfehlern") }
            if laeuft.alle != [false] { f.append("Pflege der Bedeutungssuche läuft nach dem Ende weiter") }
            await sem.starteSemantikPflege(pause: .zero)
            await sem.warteAufPflege()
            let eigene = syncZahl(sicht, "SELECT COUNT(*) FROM vektor WHERE modell='\(modell.kennung)'") ?? -1
            if eigene != 12 || zahl("vektor") != 12 { f.append("nach dem Aufheben: \(eigene) Vektoren des Modells, \(zahl("vektor")) insgesamt (erwartet 12/12)") }
        }
        if syncIntegritaet(sicht) != ["ok"] { f.append("integrity_check: \(syncIntegritaet(sicht))") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    /// Eine fremde Verbindung mit offener Lesetransaktion (DELETE-Modus: Lesesperre, auf die ein COMMIT des Schreibers warten muss).
    /// Wird von einem anderen Thread freigegeben als dem, der sie öffnete; benutzt wird sie nie gleichzeitig.
    private final class FremderLeser: @unchecked Sendable {
        private let db: Datenbank
        init?(pfad: String, tabelle: String) {
            guard let d = try? Datenbank(pfad: pfad), d.exec("BEGIN;") else { return nil }
            let gelesen = d.lies("SELECT COUNT(*) FROM \(tabelle)", []) { $0.ganz(0) }   // die Lesesperre entsteht erst mit dem ersten Lesen
            guard !gelesen.isEmpty else { return nil }
            db = d
        }
        func loslassen() { db.exec("COMMIT;"); db.schliesse() }
        func loslassen(nach sekunden: TimeInterval) { DispatchQueue.global().asyncAfter(deadline: .now() + sekunden) { self.loslassen() } }
    }

    /// `Datenbank.inTransaktion` gegen echte Konkurrenz einer zweiten Verbindung. Im DELETE-Modus hält ein Leser den COMMIT auf (die
    /// Sicherung per VACUUM INTO tut das), im WAL-Modus nicht; ein fremder Schreiber hält in beiden Modi schon das BEGIN auf.
    private static func gesamtTransaktion(_ modus: Datenbank.Journal, _ ordner: URL) -> String? {
        let url = ordner.appendingPathComponent("Fundus.db")
        guard let w = try? Datenbank(pfad: url.path, journal: modus), w.journal == modus else { return "Bibliothek nicht im Modus angelegt" }
        w.exec("CREATE TABLE t(id INTEGER PRIMARY KEY, v TEXT)")
        w.exec("PRAGMA busy_timeout=150;")   // schnell scheitern; die Geduld des COMMIT ist `commitGeduld`, nicht `busy_timeout`
        func zeilen() -> [String] {   // Sicht einer frischen Verbindung: nur Festgeschriebenes
            guard let z = try? Datenbank(pfad: url.path) else { return ["?"] }
            defer { z.schliesse() }
            return z.lies("SELECT v FROM t ORDER BY id", []) { $0.text(0) }
        }
        func dauer(_ arbeit: () -> Bool) -> (ok: Bool, s: TimeInterval) { let t = Date(); let ok = arbeit(); return (ok, Date().timeIntervalSince(t)) }
        @discardableResult func einfuegen(_ v: String) -> Bool { w.schreibe("INSERT INTO t(v) VALUES(?)", [.text(v)]) }
        var f: [String] = []
        let delete = modus == .delete

        // (a) Ein Leser hält länger als busy_timeout, aber kürzer als die Geduld: der Commit wartet und gelingt.
        guard let l1 = FremderLeser(pfad: url.path, tabelle: "t") else { return "Leser nicht geöffnet" }
        l1.loslassen(nach: 0.9)
        w.commitGeduld = 10
        let a = dauer { w.inTransaktion { einfuegen("a") } }
        if !a.ok || zeilen() != ["a"] { f.append("(a) Commit nach dem Leser: \(a.ok), Zeilen \(zeilen())") }
        if delete && a.s < 0.5 { f.append("(a) Vorbedingung: der Leser hielt den Commit nur \(a.s) s auf") }

        // (b) Der Leser hält länger als die Geduld: zurückgerollt, `false`, und danach ist die Verbindung sauber (nichts bleibt offen).
        guard let l2 = FremderLeser(pfad: url.path, tabelle: "t") else { return "zweiter Leser nicht geöffnet" }
        w.commitGeduld = 0.4
        let b = dauer { w.inTransaktion { einfuegen("b") } }
        l2.loslassen()
        if b.ok == delete { f.append("(b) inTransaktion meldet \(b.ok), im Modus \(modus) erwartet \(!delete)") }
        if delete && b.s > 2 { f.append("(b) gab erst nach \(b.s) s auf (Geduld 0,4 s)") }
        if !einfuegen("c") { f.append("(b) Schreibzugriff nach dem Rückgang scheitert") }
        if zeilen() != (delete ? ["a", "c"] : ["a", "b", "c"]) { f.append("(b) danach festgeschrieben: \(zeilen()) (offene Transaktion oder Verlust)") }

        // (c) Ein fremder Schreiber hält die Datei: die Transaktion beginnt nicht, die Arbeit läuft NICHT, danach klappt es wieder.
        guard let x = try? Datenbank(pfad: url.path), x.exec("BEGIN IMMEDIATE;") else { return "fremder Schreiber nicht geöffnet" }
        var lief = false
        let c = w.inTransaktion { lief = true; einfuegen("d") }
        x.exec("ROLLBACK;"); x.schliesse()
        if c || lief { f.append("(c) fremder Schreiber: Ergebnis \(c), Arbeit lief \(lief)") }
        if !w.inTransaktion({ einfuegen("e") }) { f.append("(c) nach dem fremden Schreiber scheitert die Transaktion") }

        // (d) Fehler rollen alles zurück: SQL-Fehler in schreibe, in exec, verschachtelt.
        if w.inTransaktion({ einfuegen("f"); w.schreibe("INSERT INTO gibt_es_nicht VALUES(1)") }) { f.append("(d) Fehler in schreibe meldet Erfolg") }
        if w.inTransaktion({ einfuegen("g"); w.exec("INSERT INTO gibt_es_nicht VALUES(1)") }) { f.append("(d) Fehler in exec meldet Erfolg") }
        if w.inTransaktion({ einfuegen("h"); w.inTransaktion { w.exec("INSERT INTO gibt_es_nicht VALUES(1)") } }) { f.append("(d) Fehler in verschachtelter Transaktion meldet Erfolg") }
        if !w.inTransaktion({ einfuegen("i"); w.inTransaktion { einfuegen("j") } }) { f.append("(d) verschachtelte Transaktion ohne Fehler meldet Misserfolg") }
        let sicht = zeilen()
        if sicht.contains(where: { ["f", "g", "h"].contains($0) }) || !sicht.contains("e") || !sicht.contains("i") || !sicht.contains("j") { f.append("(d) festgeschrieben: \(sicht)") }
        if syncIntegritaet(w) != ["ok"] { f.append("integrity_check: \(syncIntegritaet(w))") }
        w.schliesse()
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    /// Sicherung läuft im Hintergrund, die Ablage schreibt unterdessen ohne Pause weiter.
    private static func gesamtKonsistenz(_ modus: Datenbank.Journal, _ ordner: URL) async -> String? {
        let o = gesamtOrdner(ordner, ["lib", "ziel", "zwischen"]), lib = o[0], ziel = o[1], zwischen = o[2]
        let url = lib.appendingPathComponent("Fundus.db")
        guard let a = try? Ablage(dbURL: url, journal: modus), let sicht = try? Datenbank(pfad: url.path) else { return "Bibliothek nicht angelegt" }
        var fehler: [String] = []
        if await a.journalModus() != modus { fehler.append("Bibliothek steht im Modus \(await a.journalModus())") }
        await a.gesamtProbeAnlegen(megabyte: 64)

        let fertig = SyncTestSammler<Double>()
        let sicherung = Task.detached { () -> (ok: Bool, meldung: String, warnung: Bool) in
            let start = Date()
            let r = Sicherung.sichere(quelle: lib, ziel: ziel, gross: false, vorschau: nil, erfasst: nil, zwischenordner: zwischen)
            fertig.add(Date().timeIntervalSince(start))
            return r
        }
        var geschrieben = 0, gescheitert = 0
        repeat {
            if await a.gesamtProbeSchreibe() { geschrieben += 1 } else { gescheitert += 1 }
        } while fertig.alle.isEmpty
        let r = await sicherung.value
        let dauer = String(format: "%.2f", fertig.alle.first ?? -1)
        FileHandle.standardError.write(Data("SELBSTTEST Messung Sicherung (\(modus)): \(geschrieben) Schreibzugriffe während der Sicherung, VACUUM INTO + Kopie von rund 64 MB in \(dauer) s\n".utf8))

        if !r.ok { fehler.append("Sicherung: \(r.meldung)") }
        if gescheitert > 0 { fehler.append("\(gescheitert) von \(geschrieben + gescheitert) Schreibzugriffen während der Sicherung scheiterten") }
        if geschrieben == 0 { fehler.append("kein Schreibzugriff während der Sicherung (Test zu kurz)") }
        // Festgeschrieben? Eine zweite Verbindung sieht nur, was committet ist (ein stiller Commit-Fehler fiele hier auf).
        let a1 = syncZahl(sicht, "SELECT COUNT(*) FROM probe_a") ?? -1, b1 = syncZahl(sicht, "SELECT COUNT(*) FROM probe_b") ?? -1
        if a1 != geschrieben || b1 != geschrieben { fehler.append("Bibliothek danach: \(a1)/\(b1) Zeilen statt \(geschrieben) (Schreibzugriff verloren)") }
        if await a.journalModus() != modus { fehler.append("Modus nach der Sicherung \(await a.journalModus())") }

        let regel = ziel.appendingPathComponent("Fundus-Sicherung/regelmaessig")
        let kopien = syncNamen(regel)
        guard kopien.count == 1, let kopie = try? Datenbank(pfad: regel.appendingPathComponent(kopien[0]).path) else {
            fehler.append("Kopie: \(kopien)")
            return fehler.joined(separator: "; ")
        }
        let ka = syncZahl(kopie, "SELECT COUNT(*) FROM probe_a") ?? -1, kb = syncZahl(kopie, "SELECT COUNT(*) FROM probe_b") ?? -1
        if ka != kb { fehler.append("Kopie ist ein halber Commit: \(ka)/\(kb) Zeilen") }
        if ka < 0 || ka > geschrieben { fehler.append("Kopie hat \(ka) Zeilen, geschrieben wurden höchstens \(geschrieben)") }
        if syncZahl(kopie, "SELECT COUNT(*) FROM probe_gross") != 64 { fehler.append("Nutzlast der Kopie unvollständig") }
        if syncIntegritaet(kopie) != ["ok"] { fehler.append("integrity_check der Kopie: \(syncIntegritaet(kopie))") }
        if zaehlen(kopie) != zaehlen(sicht) { fehler.append("Zahlen der Kopie \(zaehlen(kopie)) statt \(zaehlen(sicht))") }
        for rest in ["-wal", "-shm", "-journal"] where FileManager.default.fileExists(atPath: regel.appendingPathComponent(kopien[0]).path + rest) {
            fehler.append("Nebendatei \(rest) neben der Kopie")
        }
        if !syncNamen(zwischen).isEmpty { fehler.append("Zwischenordner nicht leer: \(syncNamen(zwischen))") }
        return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
    }

    private static func gesamtAufbau(_ ordner: URL) async -> String? {
        let fm = FileManager.default
        let o = gesamtOrdner(ordner, ["lib", "ziel", "ziel-minute", "ziel-woche", "zwischen"])
        let lib = o[0], ziel = o[1], zielMinute = o[2], zielWoche = o[3], zwischen = o[4]
        let url = lib.appendingPathComponent("Fundus.db")
        guard let a = try? Ablage(dbURL: url, journal: .wal), let sicht = try? Datenbank(pfad: url.path) else { return "Bibliothek nicht angelegt" }
        let zweite = await a.neuesBoard(name: "Zweite")
        guard let karte = await a.fuegeWeblink(adresse: "https://beispiel.invalid", titel: "Sicherungstest", kommentar: "Kommentar", x: 0, y: 0),
              await a.fuegeNotiz(x: 5, y: 5) != nil, await a.fuegeNotiz(board: zweite, x: 0, y: 0) != nil else { return "Bibliothek nicht gefüllt" }
        await a.setzeInhalt(karte.id, name: karte.name, inhalt: "Wärme im Herbst")
        var fehler: [String] = []
        let soll = zaehlen(sicht)

        // Voraussetzung: Der Stand steckt nur im WAL – die Hauptdatei allein (ohne -wal) kennt die Karte noch nicht.
        let roh = ordner.appendingPathComponent("roh.db")
        try? fm.copyItem(at: url, to: roh)
        if let r = try? Datenbank(pfad: roh.path), (syncZahl(r, "SELECT COUNT(*) FROM eintrag") ?? 0) >= (soll["eintraege"] ?? 1) {
            return "Testvoraussetzung verfehlt: Die Hauptdatei enthält den Stand schon ohne WAL"
        }
        let hauptVorher = try? Data(contentsOf: url), walVorher = syncGroesse(syncAnhang(url, "-wal"))

        // regelmäßig: ohne vorherigen Checkpoint vollständig, Einzeldatei, Quelle unberührt
        let r1 = Sicherung.sichere(quelle: lib, ziel: ziel, gross: false, vorschau: nil, erfasst: nil, zwischenordner: zwischen)
        let regel = ziel.appendingPathComponent("Fundus-Sicherung/regelmaessig")
        let kopien = syncNamen(regel)
        if !r1.ok || kopien.count != 1 || !kopien[0].hasPrefix("Fundus-") || !kopien[0].hasSuffix(".db") { fehler.append("regelmäßig: \(r1) \(kopien)") }
        else if let k = try? Datenbank(pfad: regel.appendingPathComponent(kopien[0]).path) {
            if zaehlen(k) != soll { fehler.append("Zahlen der Kopie \(zaehlen(k)) statt \(soll)") }
            if syncIntegritaet(k) != ["ok"] { fehler.append("integrity_check der Kopie: \(syncIntegritaet(k))") }
            if syncZahl(k, "SELECT COUNT(*) FROM volltext WHERE volltext MATCH 'warme'") != 1 { fehler.append("Volltext der Kopie findet „Wärme“ nicht") }
            if syncKopf(regel.appendingPathComponent(kopien[0])) != "1/1" { fehler.append("Kopie nicht im Rollback-Modus: \(syncKopf(regel.appendingPathComponent(kopien[0])))") }
        } else { fehler.append("Kopie nicht lesbar") }
        if (try? Data(contentsOf: url)) != hauptVorher { fehler.append("Sicherung hat die Hauptdatei der Bibliothek verändert") }
        if syncGroesse(syncAnhang(url, "-wal")) < walVorher || syncKopf(url) != "2/2" { fehler.append("Sicherung hat WAL oder Modus der Bibliothek verändert (\(syncKopf(url)))") }
        if await a.journalModus() != .wal { fehler.append("Ablage meldet nicht mehr WAL") }
        if !syncNamen(zwischen).isEmpty { fehler.append("Zwischenordner nicht leer: \(syncNamen(zwischen))") }

        // gleiche Minute: nie überschreiben, sondern -2 (Vorbelegung für diese und die nächste Minute: egal, wann die Sicherung landet)
        let jetzt = Date()
        let marken = [jetzt, jetzt.addingTimeInterval(60)].map { "Fundus-\(Sicherung.zeitstempel($0))" }
        let regelMinute = zielMinute.appendingPathComponent("Fundus-Sicherung/regelmaessig")
        try? fm.createDirectory(at: regelMinute, withIntermediateDirectories: true)
        for (i, m) in marken.enumerated() { try? Data("alt \(i)".utf8).write(to: regelMinute.appendingPathComponent(m + ".db")) }
        let r2 = Sicherung.sichere(quelle: lib, ziel: zielMinute, gross: false, vorschau: nil, erfasst: nil, zwischenordner: zwischen)
        let neu = syncNamen(regelMinute).filter { !marken.contains(String($0.dropLast(3))) }
        if !r2.ok || neu.count != 1 || !neu[0].hasSuffix("-2.db") { fehler.append("gleiche Minute: \(r2) neu \(neu)") }
        else if (try? Datenbank(pfad: regelMinute.appendingPathComponent(neu[0]).path)).flatMap({ syncIntegritaet($0) }) != ["ok"] { fehler.append("gleiche Minute: -2 nicht lesbar") }
        for (i, m) in marken.enumerated() where (try? Data(contentsOf: regelMinute.appendingPathComponent(m + ".db"))) != Data("alt \(i)".utf8) {
            fehler.append("gleiche Minute: Sicherung \(m) überschrieben")
        }

        // wöchentlich: Ordner mit Fundus.db, .vorschau und .erfasst; gleiche Minute ebenfalls nie überschrieben
        let vorschau = lib.appendingPathComponent(".vorschau", isDirectory: true), erfasst = lib.appendingPathComponent(".erfasst")
        try? fm.createDirectory(at: vorschau, withIntermediateDirectories: true)
        try? Data("bild".utf8).write(to: vorschau.appendingPathComponent("1.png"))
        try? Data("erfasst".utf8).write(to: erfasst)
        let woche = zielWoche.appendingPathComponent("Fundus-Sicherung/woechentlich")
        try? fm.createDirectory(at: woche, withIntermediateDirectories: true)
        for m in marken {
            try? fm.createDirectory(at: woche.appendingPathComponent(m), withIntermediateDirectories: true)
            try? Data("alt".utf8).write(to: woche.appendingPathComponent(m + "/marke.txt"))
        }
        let r3 = Sicherung.sichere(quelle: lib, ziel: zielWoche, gross: true, vorschau: vorschau, erfasst: erfasst, zwischenordner: zwischen)
        let neuW = syncNamen(woche).filter { !marken.contains($0) }
        if !r3.ok || neuW.count != 1 || !neuW[0].hasSuffix("-2") { fehler.append("wöchentlich: \(r3) neu \(neuW)") }
        else {
            let w = woche.appendingPathComponent(neuW[0])
            if syncNamen(w).sorted() != [".erfasst", ".vorschau", "Fundus.db"] { fehler.append("wöchentlich: Inhalt \(syncNamen(w))") }
            if (try? Data(contentsOf: w.appendingPathComponent(".erfasst"))) != Data("erfasst".utf8)
                || (try? Data(contentsOf: w.appendingPathComponent(".vorschau/1.png"))) != Data("bild".utf8) { fehler.append("wöchentlich: Vorschau/Erfasst nicht kopiert") }
            if (try? Datenbank(pfad: w.appendingPathComponent("Fundus.db").path)).flatMap({ zaehlen($0) }) != soll { fehler.append("wöchentlich: Zahlen der Kopie weichen ab") }
        }
        for m in marken where syncNamen(woche.appendingPathComponent(m)) != ["marke.txt"] { fehler.append("wöchentlich: Sicherung \(m) verändert") }
        if !syncNamen(zwischen).isEmpty { fehler.append("Zwischenordner nicht leer: \(syncNamen(zwischen))") }
        return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
    }

    private static func gesamtUndo(_ ordner: URL) async -> String? {
        let url = ordner.appendingPathComponent("Fundus.db")
        guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
        func karte(_ name: String, erstellt: Double, geaendert: Double) -> SammlungTestKarte {
            var k = SammlungTestKarte(); k.name = name; k.pfad = "/t/" + name; k.erstellt = erstellt; k.geaendert = geaendert; return k
        }
        let ids = SammlungTestdaten.fuegeEin(sicht, [karte("eins", erstellt: 1_700_000_000, geaendert: 1_690_000_000), karte("zwei", erstellt: 1_710_000_000, geaendert: 0),
                                                     karte("drei", erstellt: 1_720_000_000, geaendert: 1_715_000_000)])
        func zeiten() -> [[Double]] { sicht.lies("SELECT erstellt,datei_geaendert FROM eintrag ORDER BY id") { [$0.komma(0), $0.komma(1)] } }
        let soll = zeiten()
        guard await a.tagsLehneAb(ids[0], tag: "Rechnung") else { return "Ablehnung nicht gespeichert" }
        let vor = await a.ladeBoard(1)
        func rueckgaengig(_ b: BoardInhalt) async -> Bool {
            await a.ersetzeInhalt(board: 1, eintraege: b.eintraege, ordner: b.ordner, notizen: b.notizen, verbindungen: b.verbindungen, rahmen: b.rahmen)
        }
        var f: [String] = []
        for durchgang in 1...2 {
            // 1. Durchgang: Karten einzeln gelöscht (wie die App); 2. Durchgang: über ersetzeInhalt (Redo mit dem Stand ohne die beiden)
            if durchgang == 1 { await a.entferne(ids[0]); await a.entferne(ids[1]) }
            else {
                var ohne = vor; ohne.eintraege.removeAll { $0.id == ids[0] || $0.id == ids[1] }
                let redo = await rueckgaengig(ohne)
                if !redo { f.append("Redo schlug fehl") }
            }
            if sicht.lies("SELECT COUNT(*) FROM eintrag", [], { $0.ganz(0) }).first != 1 { f.append("Durchgang \(durchgang): Karten nicht gelöscht") }
            let undo = await rueckgaengig(vor)
            if !undo { f.append("Durchgang \(durchgang): Undo schlug fehl") }
            if zeiten() != soll { f.append("Durchgang \(durchgang): Zeiten \(zeiten()) statt \(soll)") }
            let abgelehnt = await a.tagsAbgelehnt(ids[0])
            if abgelehnt != ["rechnung"] { f.append("Durchgang \(durchgang): abgelehnte Vorschläge \(abgelehnt)") }
            let fremd = await a.tagsAbgelehnt(ids[1])
            if !fremd.isEmpty { f.append("Durchgang \(durchgang): fremde Ablehnung bei Karte 2") }
        }
        // Eine nicht gelöschte Karte wird durch ein Undo nie verändert; eine NEUE Karte mit der wiederverwendeten ID behält ihre Zeiten.
        await a.entferne(ids[2])
        let neu = SammlungTestdaten.fuegeEin(sicht, [karte("neu", erstellt: 5, geaendert: 6)])
        if neu != [ids[2]] { return "Vorbedingung: ID nicht wiederverwendet (\(neu) statt \([ids[2]]))" }
        _ = await rueckgaengig(vor)   // die Karte „drei“ von früher: ihre ID gibt es wieder (INSERT OR IGNORE lässt „neu“ stehen)
        let jetzt = sicht.lies("SELECT erstellt,datei_geaendert FROM eintrag WHERE id=?", [.ganz(ids[2])]) { [$0.komma(0), $0.komma(1)] }
        if jetzt.first != [5, 6] { f.append("neue Karte mit alter ID wurde überschrieben: \(jetzt)") }
        if sicht.lies("PRAGMA integrity_check", [], { $0.text(0) }) != ["ok"] { f.append("integrity_check") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    private static func gesamtAufbewahrung(_ ordner: URL) async -> String? {
        let fm = FileManager.default
        let o = gesamtOrdner(ordner, ["lib", "ziel", "zwischen"]), lib = o[0], ziel = o[1], zwischen = o[2]
        guard (try? testAblage(lib.appendingPathComponent("Fundus.db"))) != nil else { return "Bibliothek nicht angelegt" }
        let regel = ziel.appendingPathComponent("Fundus-Sicherung/regelmaessig"), woche = ziel.appendingPathComponent("Fundus-Sicherung/woechentlich")
        for u in [regel, woche] { try? fm.createDirectory(at: u, withIntermediateDirectories: true) }
        let alt = Date(timeIntervalSince1970: 1_000_000_000)
        func datiere(_ u: URL, tage: Int) { try? fm.setAttributes([.creationDate: alt.addingTimeInterval(Double(tage) * 86_400)], ofItemAtPath: u.path) }
        func name(_ i: Int) -> String { String(format: "Fundus-2001-09-%02d_0000", i) }
        for i in 1...12 { let u = regel.appendingPathComponent(name(i) + ".db"); try? Data("x".utf8).write(to: u); datiere(u, tage: i) }
        for i in 1...9 {
            let u = woche.appendingPathComponent(name(i))
            try? fm.createDirectory(at: u, withIntermediateDirectories: true); try? Data("x".utf8).write(to: u.appendingPathComponent("Fundus.db")); datiere(u, tage: i)
        }
        // Zwischenstände: ein frischer (könnte zu einem laufenden Backup gehören) bleibt, ein zwei Tage alter wird entfernt; beide zählen nicht mit
        let frisch = regel.appendingPathComponent(name(1) + ".db.AAAAAAAA.part"), veraltet = regel.appendingPathComponent(name(1) + ".db.BBBBBBBB.part")
        for u in [frisch, veraltet] { try? Data("halb".utf8).write(to: u) }
        try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 86_400)], ofItemAtPath: veraltet.path)
        let veraltetW = woche.appendingPathComponent(name(1) + ".CCCCCCCC.part", isDirectory: true)
        try? fm.createDirectory(at: veraltetW, withIntermediateDirectories: true)
        try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 86_400)], ofItemAtPath: veraltetW.path)
        // Im Zwischenordner (sonst der temporäre Ordner des Systems): Reste eines beendeten Laufs gehen nach einem Tag weg, frische, fremde Namen und
        // fremde Dateien bleiben.
        let zAlt = zwischen.appendingPathComponent("fundus-sicherung-AAAAAAAA.db"), zFrisch = zwischen.appendingPathComponent("fundus-sicherung-BBBBBBBB.db")
        let zFremd = zwischen.appendingPathComponent("sicherung-fremd.db"), zAndereEndung = zwischen.appendingPathComponent("fundus-notizen.txt")
        for u in [zAlt, zFrisch, zFremd, zAndereEndung] { try? Data("x".utf8).write(to: u) }
        for u in [zAlt, zFremd, zAndereEndung] { try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 86_400)], ofItemAtPath: u.path) }

        var fehler: [String] = []
        let r1 = Sicherung.sichere(quelle: lib, ziel: ziel, gross: false, vorschau: nil, erfasst: nil, zwischenordner: zwischen)
        let r2 = Sicherung.sichere(quelle: lib, ziel: ziel, gross: true, vorschau: nil, erfasst: nil, zwischenordner: zwischen)
        if !r1.ok || !r2.ok { fehler.append("Sicherung: \(r1.meldung) / \(r2.meldung)") }
        let jetztRegel = syncNamen(regel), jetztWoche = syncNamen(woche)
        let sollRegel = Set((4...12).map { name($0) + ".db" } + [frisch.lastPathComponent]), sollWoche = Set((3...9).map { name($0) })
        let neuRegel = jetztRegel.filter { !sollRegel.contains($0) }, neuWoche = jetztWoche.filter { !sollWoche.contains($0) }
        if neuRegel.count != 1 || !sollRegel.isSubset(of: Set(jetztRegel)) || jetztRegel.count != 11 { fehler.append("regelmäßig: \(jetztRegel)") }
        if neuWoche.count != 1 || !sollWoche.isSubset(of: Set(jetztWoche)) || jetztWoche.count != 8 { fehler.append("wöchentlich: \(jetztWoche)") }
        if fm.fileExists(atPath: veraltet.path) || fm.fileExists(atPath: veraltetW.path) { fehler.append("veralteter Zwischenstand nicht entfernt") }
        if fm.fileExists(atPath: zAlt.path) { fehler.append("alter Rest im Zwischenordner nicht entfernt") }
        if !fm.fileExists(atPath: zFrisch.path) || !fm.fileExists(atPath: zFremd.path) || !fm.fileExists(atPath: zAndereEndung.path) { fehler.append("im Zwischenordner wurde Fremdes oder Frisches entfernt") }
        return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
    }

    private static func gesamtFehler(_ ordner: URL) async -> String? {
        let fm = FileManager.default
        let o = gesamtOrdner(ordner, ["lib", "lib-kaputt", "lib-leer", "ziel", "ziel-ohne-unterordner", "ziel-gesperrt", "zwischen"])
        let lib = o[0], kaputt = o[1], leer = o[2], ziel = o[3], zielOhne = o[4], zielGesperrt = o[5], zwischen = o[6]
        let url = lib.appendingPathComponent("Fundus.db")
        guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Bibliothek nicht angelegt" }
        _ = await a.neuesBoard(name: "Zweite")
        try? Data(String(repeating: "kein SQLite ", count: 2_000).utf8).write(to: kaputt.appendingPathComponent("Fundus.db"))
        let regel = ziel.appendingPathComponent("Fundus-Sicherung/regelmaessig")
        try? fm.createDirectory(at: regel, withIntermediateDirectories: true)
        try? fm.createDirectory(at: zielOhne.appendingPathComponent("Fundus-Sicherung"), withIntermediateDirectories: true)
        let soll = zaehlen(sicht)
        let sperren = [regel, zielOhne.appendingPathComponent("Fundus-Sicherung"), zielGesperrt]
        func sperre(_ u: URL, _ an: Bool) { try? fm.setAttributes([.posixPermissions: an ? 0o500 : 0o755], ofItemAtPath: u.path) }
        defer { sperren.forEach { sperre($0, false) } }

        var fehler: [String] = []
        func versuch(_ was: String, quelle: URL = lib, ziel z: URL = ziel, erwarte: String, platz: (URL) -> Int64? = Vorabsicherung.freierPlatz) {
            let r = Sicherung.sichere(quelle: quelle, ziel: z, gross: false, vorschau: nil, erfasst: nil, zwischenordner: zwischen, platz: platz)
            if r.ok || !r.meldung.contains(erwarte) { fehler.append("\(was): \(r)") }
            let reste = syncNamen(zwischen) + syncNamen(z.appendingPathComponent("Fundus-Sicherung/regelmaessig"))
            if !reste.isEmpty { fehler.append("\(was): Reste \(reste)") }
        }
        sperre(regel, true)
        versuch("Zielordner schreibgeschützt", erwarte: "Backup fehlgeschlagen")
        sperre(regel, false)
        sperre(zielOhne.appendingPathComponent("Fundus-Sicherung"), true)
        versuch("Unterordner nicht anlegbar", ziel: zielOhne, erwarte: "Backup fehlgeschlagen")
        sperre(zielGesperrt, true)
        versuch("Backup-Ziel schreibgeschützt", ziel: zielGesperrt, erwarte: "nicht erreichbar")
        versuch("zu wenig Platz im Zwischenordner", erwarte: "Zwischenordner", platz: { $0.path.hasPrefix(zwischen.path) ? 1_000 : nil })
        versuch("zu wenig Platz am Ziel", erwarte: "Backup-Ziel", platz: { $0.path.hasPrefix(ziel.path) ? 1_000 : nil })
        versuch("Quelle unlesbar", quelle: kaputt, erwarte: "Backup fehlgeschlagen")
        versuch("Quelle fehlt", quelle: leer, erwarte: "Keine Datenbank")
        for u in sperren { sperre(u, false) }

        if zaehlen(sicht) != soll || syncIntegritaet(sicht) != ["ok"] { fehler.append("Bibliothek nach den Fehlschlägen verändert") }
        let r = Sicherung.sichere(quelle: lib, ziel: ziel, gross: false, vorschau: nil, erfasst: nil, zwischenordner: zwischen)
        if !r.ok || syncNamen(regel).count != 1 || !syncNamen(zwischen).isEmpty { fehler.append("Neuversuch: \(r) \(syncNamen(regel)) \(syncNamen(zwischen))") }
        return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
    }
}

extension Ablage {
    /// Nur für Tests: Alle Schreibzugriffe dieser Verbindung scheitern (`PRAGMA query_only`), wie bei vollem oder schreibgeschütztem Datenträger.
    func gesamtSchreibschutz(_ an: Bool) { db.exec("PRAGMA query_only=\(an ? 1 : 0);") }

    /// Probe-Tabellen für die Sicherungstests: `probe_a` und `probe_b` bekommen immer gemeinsam je eine Zeile (eine Transaktion);
    /// ein Stand mit ungleichen Zahlen wäre ein halber Commit. `probe_gross` macht die Datei groß genug, damit die Sicherung messbar dauert.
    func gesamtProbeAnlegen(megabyte: Int) {
        db.exec("CREATE TABLE IF NOT EXISTS probe_a(id INTEGER PRIMARY KEY, v BLOB)")
        db.exec("CREATE TABLE IF NOT EXISTS probe_b(id INTEGER PRIMARY KEY, v BLOB)")
        db.exec("CREATE TABLE IF NOT EXISTS probe_gross(id INTEGER PRIMARY KEY, v BLOB)")
        db.inTransaktion { for _ in 0..<megabyte { db.schreibe("INSERT INTO probe_gross(v) VALUES(zeroblob(1000000))") } }
    }

    /// true = beide Zeilen geschrieben UND festgeschrieben (`inTransaktion` meldet auch ein gescheitertes COMMIT).
    func gesamtProbeSchreibe() -> Bool {
        var ok = false
        let festgeschrieben = db.inTransaktion { ok = db.schreibe("INSERT INTO probe_a(v) VALUES(zeroblob(64))") && db.schreibe("INSERT INTO probe_b(v) VALUES(zeroblob(64))") }
        return ok && festgeschrieben
    }
}
#endif
