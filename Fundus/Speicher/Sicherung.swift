import Foundation

/// Sichert die Datenbank (und beim großen Backup auch Vorschauen/erfasste Dateien)
/// in einen gewählten Ordner – z. B. auf einem externen oder gemounteten
/// Netzlaufwerk. Läuft im Hintergrund.
///
/// Die Datenbank kommt per `VACUUM INTO` über eine eigene, kurzlebige Verbindung (ohne Moduswunsch: WAL/DELETE der laufenden App bleiben
/// unberührt). Ergebnis ist EINE in sich vollständige Datei – auch was nur im WAL steht ist drin, -wal/-shm gibt es nicht, ein Checkpoint
/// vorher ist nicht nötig. Doku: Werkzeuge/logik/p0-basis.md
/// - Die Kopie entsteht zuerst lokal im Zwischenordner, nicht auf dem (womöglich langsamen) Ziel: Im DELETE-Modus hält `VACUUM INTO` die
///   Quelle für seine ganze Dauer unter Lesesperre. Eine Transaktion der App wartet darauf bis `Datenbank.commitGeduld` (20 s); reicht
///   das nicht, rollt sie zurück und meldet `false` – nie bleibt sie offen (sonst gingen alle späteren Schreibzugriffe still verloren).
///   Einzelne Schreibzugriffe ohne Transaktion geben nach `busy_timeout` (3 s) auf und melden ebenfalls `false`.
///   shortcut: Die Sperre dauert so lange wie das lokale Schreiben (gemessen mit der sqlite3-Kommandozeile: 257 MB in 0,35 s, also etwa
///   1,4 ms je MB bei warmem Cache, auf kaltem Datenträger mehr). Ab einigen GB Bibliothek im DELETE-Modus die Sicherung im Ablage-Actor
///   ausführen (dann warten Schreibzugriffe in der Warteschlange der Ablage statt zu scheitern) oder die Datei unter kurzer Lesesperre
///   klonen (APFS) und den Klon sichern.
/// - Zum Ziel geht es über `….part` und eine Umbenennung; nie wird etwas Vorhandenes überschrieben (gleiche Minute → `-2`, `-3` …).
///   Ein abgebrochener Versuch hinterlässt nichts unter dem endgültigen Namen; Reste (`….part`) zählt die Aufbewahrung nicht mit.
/// - Fehler (Platz, Ordner nicht beschreibbar, Quelle unlesbar …) kommen als Meldung zurück, nie als Absturz.
enum Sicherung {

    /// Ist das Ziel erreichbar und beschreibbar (Netzlaufwerk gemountet)?
    static func erreichbar(_ url: URL) -> Bool {
        var istOrdner: ObjCBool = false
        let da = FileManager.default.fileExists(atPath: url.path, isDirectory: &istOrdner)
        return da && istOrdner.boolValue && FileManager.default.isWritableFile(atPath: url.path)
    }

    /// Führt eine Sicherung aus. `gross` = komplettes Wochen-Backup inkl. Ordner.
    /// `zwischenordner` (lokal und schnell) und `platz` (freier Speicher je Ordner, nil = unbekannt) sind nur für Tests austauschbar.
    static func sichere(quelle dbOrdner: URL, ziel: URL, gross: Bool,
                        vorschau: URL?, erfasst: URL?,
                        zwischenordner: URL = FileManager.default.temporaryDirectory,
                        platz: (URL) -> Int64? = Vorabsicherung.freierPlatz) -> (ok: Bool, meldung: String, warnung: Bool) {
        let fm = FileManager.default
        let db = dbOrdner.appendingPathComponent("Fundus.db")
        guard fm.fileExists(atPath: db.path) else { return (false, "Keine Datenbank gefunden.", false) }
        guard erreichbar(ziel) else { return (false, "Backup-Ziel nicht erreichbar.", false) }

        let ordner = ziel.appendingPathComponent("Fundus-Sicherung/" + (gross ? "woechentlich" : "regelmaessig"), isDirectory: true)
        let kennung = UUID().uuidString.prefix(8)
        let lokal = zwischenordner.appendingPathComponent("fundus-sicherung-\(kennung).db")
        var teil: URL?   // Zwischenstand am Ziel; nach dem Umbenennen nil
        defer {
            try? fm.removeItem(at: lokal)
            if let teil { try? fm.removeItem(at: teil) }
        }
        do {
            try fm.createDirectory(at: ordner, withIntermediateDirectories: true)
            raeumeReste(in: ordner) { $0.pathExtension == "part" }
            raeumeReste(in: zwischenordner) { $0.lastPathComponent.hasPrefix("fundus-sicherung-") }   // Rest eines beendeten Laufs
            try schreibeKopie(von: db, nach: lokal, zielordner: ordner, platz: platz)

            var belegt = Set(((try? fm.contentsOfDirectory(atPath: ordner.path)) ?? []).map { $0.lowercased() })
            let name = Paket.eindeutig(gross ? "Fundus-\(zeitstempel())" : "Fundus-\(zeitstempel()).db", benutzt: &belegt)
            let endgueltig = ordner.appendingPathComponent(name, isDirectory: gross)
            let zwischen = ordner.appendingPathComponent("\(name).\(kennung).part", isDirectory: gross)
            teil = zwischen
            var fehlend = 0   // Dateien, die nicht mitkamen: Die Datenbank ist trotzdem gesichert, aber das muss man sehen
            if gross {
                try fm.createDirectory(at: zwischen, withIntermediateDirectories: false)
                try fm.copyItem(at: lokal, to: zwischen.appendingPathComponent("Fundus.db"))
                if let vo = vorschau { fehlend += kopiereFehlende(von: vo, nach: zwischen.appendingPathComponent(".vorschau")) }
                if let eo = erfasst { fehlend += kopiereFehlende(von: eo, nach: zwischen.appendingPathComponent(".erfasst")) }
            } else {
                try fm.copyItem(at: lokal, to: zwischen)
            }
            try fm.moveItem(at: zwischen, to: endgueltig)   // scheitert, wenn es das Ziel inzwischen gibt: nie überschreiben
            teil = nil
            // Eingefügte Bilder/Screenshots gibt es nur in `.erfasst`: Jede reguläre Sicherung ergänzt die neuen in einem gemeinsamen
            // Ordner neben den Ständen (die Aufbewahrung fasst ihn nicht an).
            if !gross, let eo = erfasst { fehlend += kopiereFehlende(von: eo, nach: ziel.appendingPathComponent("Fundus-Sicherung/erfasst")) }
            aufraeumen(ordner, behalte: gross ? 8 : 10)
            let meldung = (gross ? "Wochen-Backup: " : "Backup: ") + name
            if fehlend > 0 { return (true, meldung + " – \(fehlend) Datei(en) ließen sich nicht mitkopieren.", true) }
            return (true, meldung, false)
        } catch {
            return (false, "Backup fehlgeschlagen: \(error.localizedDescription)", false)
        }
    }

    /// Kopiert Datei für Datei, was am Ziel noch fehlt: Ein einzelner Fehler (gesperrte, nicht geladene Cloud-Datei) reißt so nicht
    /// den Rest mit, und ein abgebrochener Versuch (`….part`) zählt nicht als vorhanden. Rückgabe: Zahl der gescheiterten Dateien.
    static func kopiereFehlende(von: URL, nach: URL) -> Int {
        let fm = FileManager.default
        var istOrdner: ObjCBool = false
        guard fm.fileExists(atPath: von.path, isDirectory: &istOrdner) else { return 0 }
        if istOrdner.boolValue {
            guard let namen = try? fm.contentsOfDirectory(atPath: von.path),
                  (try? fm.createDirectory(at: nach, withIntermediateDirectories: true)) != nil else { return 1 }
            return namen.filter { $0 != ".DS_Store" }.reduce(0) { $0 + kopiereFehlende(von: von.appendingPathComponent($1), nach: nach.appendingPathComponent($1)) }
        }
        guard !fm.fileExists(atPath: nach.path) else { return 0 }
        let teil = URL(fileURLWithPath: nach.path + ".part")
        try? fm.removeItem(at: teil)
        do {
            try fm.copyItem(at: von, to: teil)
            try fm.moveItem(at: teil, to: nach)
            return 0
        } catch {
            try? fm.removeItem(at: teil)
            return 1
        }
    }

    // MARK: Helfer

    private struct Fehler: LocalizedError { let errorDescription: String? }

    /// Schreibt den vollständigen Stand der Datenbank als Einzeldatei nach `lokal`. Wirft mit lesbarem Grund; ein halbes Ergebnis räumt der Aufrufer weg.
    private static func schreibeKopie(von db: URL, nach lokal: URL, zielordner: URL, platz: (URL) -> Int64?) throws {
        let bedarf = Vorabsicherung.groesse(db.path) + Vorabsicherung.groesse(db.path + "-wal")
        for (ort, wo) in [(lokal.deletingLastPathComponent(), "im Zwischenordner"), (zielordner, "am Backup-Ziel")] {
            if let frei = platz(ort), !Vorabsicherung.reicht(frei: frei, fuer: bedarf) {
                throw Fehler(errorDescription: "zu wenig freier Speicherplatz \(wo) (Datenbank \(Vorabsicherung.mb(bedarf)), frei \(Vorabsicherung.mb(frei)))")
            }
        }
        let quelle = try Datenbank(pfad: db.path)   // ohne journal: der Modus der laufenden App bleibt, wie er ist
        defer { quelle.schliesse() }
        guard quelle.schreibe("VACUUM INTO ?", [.text(lokal.path)]) else { throw Fehler(errorDescription: quelle.letzteFehlermeldung) }
    }

    /// Entfernt Reste abgebrochener Läufe (die `passt`, älter als ein Tag; frischere gehören womöglich einem laufenden Backup):
    /// `….part` am Ziel und `fundus-sicherung-*.db` im Zwischenordner (dort bliebe sonst eine ganze Datenbank liegen).
    private static func raeumeReste(in ordner: URL, wo passt: (URL) -> Bool) {
        let fm = FileManager.default
        let grenze = Date().addingTimeInterval(-86_400)
        let inhalt = (try? fm.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for u in inhalt where passt(u) {
            if let t = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, t < grenze { try? fm.removeItem(at: u) }
        }
    }

    /// Behält die `behalte` jüngsten Einträge und löscht den Rest (Zwischenstände `….part` zählen nicht mit).
    private static func aufraeumen(_ ordner: URL, behalte: Int) {
        let fm = FileManager.default
        guard let inhalte = try? fm.contentsOfDirectory(
            at: ordner, includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]) else { return }
        let sortiert = inhalte.filter { $0.pathExtension != "part" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return a > b
        }
        for alt in sortiert.dropFirst(behalte) { try? fm.removeItem(at: alt) }
    }

    /// Minutengenau; zwei Sicherungen in derselben Minute bekommen deshalb ein Suffix (`Paket.eindeutig`).
    static func zeitstempel(_ datum: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HHmm"
        return f.string(from: datum)
    }
}
