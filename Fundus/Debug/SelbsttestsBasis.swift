#if DEBUG
import Foundation

/// Selbsttests des Pakets „Basis“ (Logik-Strang P0): BLOB-API der Datenbank, Bausteine für Ablage-Erweiterungen, Vorab-Sicherung.
/// Angemeldet in `gruppenLogikBasis()` (SelbsttestsLogikBasis.swift). Datei-/Datenbanktests nur in `basisTestordner`.
extension Selbsttests {
    /// Frischer, leerer Ordner im Lauf-Ordner der Dev-App (liegt im Cache und wird vom Skript nach dem Lauf gelöscht); nach `arbeit` entfernt.
    /// Auch für die Tests anderer Pakete gedacht.
    static func basisTestordner<T>(_ name: String, _ arbeit: (URL) async -> T) async -> T {
        let ordner = kontext.ort.appendingPathComponent("test-\(name)-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: ordner) }
        return await arbeit(ordner)
    }

    // MARK: BLOB

    static func gruppeBasisBlob() {
        registriere("Basis/BLOB: Round-Trip (leer, NULL, Nullbytes, 1 MB, Ausschnitt, Suchwert, neu geöffnet, Rollback)") {
            await basisTestordner("blob") { ordner in
                let pfad = ordner.appendingPathComponent("blob.db").path
                guard let db = try? Datenbank(pfad: pfad, journal: testJournal) else { return "Testdatenbank nicht angelegt" }
                db.exec("CREATE TABLE b(id INTEGER PRIMARY KEY, d BLOB)")
                let gross = Data((0..<1_048_576).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ ($0 >> 10)) })
                let faelle: [(name: String, wert: Data?)] = [
                    ("leer", Data()), ("NULL", nil), ("Nullbytes", Data([0, 0, 0])), ("Nullbyte mittendrin", Data([1, 0, 2, 0, 0, 3, 0])),
                    ("alle Byte-Werte", Data(0...255)), ("1 MB", gross), ("Ausschnitt", gross[100..<200]),
                ]
                var fehler: [String] = []
                db.inTransaktion {
                    for (i, f) in faelle.enumerated() {
                        let wert = f.wert.map { Datenbank.Wert.daten($0) } ?? Datenbank.Wert.leer
                        if !db.schreibe("INSERT INTO b(id,d) VALUES(?,?)", [.ganz(i), wert]) { fehler.append("\(f.name): Schreiben schlug fehl") }
                    }
                }
                func pruefe(_ d: Datenbank, _ wo: String) {
                    for (i, f) in faelle.enumerated() {
                        let zeile = d.lies("SELECT d, typeof(d), COALESCE(length(d), -1) FROM b WHERE id=?", [.ganz(i)]) { ($0.datenOpt(0), $0.text(1), $0.ganz(2)) }.first
                        guard let ist = zeile else { fehler.append("\(wo) \(f.name): Zeile fehlt"); continue }
                        if ist.0 != f.wert { fehler.append("\(wo) \(f.name): Inhalt weicht ab (\(ist.0?.count ?? -1) statt \(f.wert?.count ?? -1) Byte)") }
                        let soll = f.wert.map { ("blob", $0.count) } ?? ("null", -1)
                        if ist.1 != soll.0 || ist.2 != soll.1 { fehler.append("\(wo) \(f.name): SQL sieht \(ist.1)/\(ist.2) statt \(soll.0)/\(soll.1)") }
                        let roh = d.lies("SELECT d FROM b WHERE id=?", [.ganz(i)]) { $0.daten(0) }.first
                        if roh != (f.wert ?? Data()) { fehler.append("\(wo) \(f.name): daten() weicht ab") }
                    }
                }
                pruefe(db, "gleiche Verbindung:")
                if let zweite = try? Datenbank(pfad: pfad) { pruefe(zweite, "neu geöffnet:") } else { fehler.append("nicht neu geöffnet") }
                // Als Suchwert: gleiche Bytes finden, leerer BLOB ≠ NULL, ein Nullbyte weniger ist ein anderer Wert.
                func ids(_ w: Data) -> [Int] { db.lies("SELECT id FROM b WHERE d = ? ORDER BY id", [.daten(w)]) { $0.ganz(0) } }
                if ids(Data([0, 0, 0])) != [2] { fehler.append("Suche nach 3 Nullbytes: \(ids(Data([0, 0, 0])))") }
                if ids(Data([0, 0])) != [] { fehler.append("Suche nach 2 Nullbytes fand etwas") }
                if ids(Data()) != [0] { fehler.append("Suche nach leerem BLOB: \(ids(Data()))") }
                if ids(gross) != [5] { fehler.append("Suche nach 1 MB: \(ids(gross))") }
                // Ein Fehler in der Transaktion rollt auch BLOB-Zeilen zurück.
                db.inTransaktion {
                    db.schreibe("INSERT INTO b(id,d) VALUES(100,?)", [.daten(Data([9]))])
                    db.schreibe("INSERT INTO gibt_es_nicht(x) VALUES(1)")
                }
                if zahl(db, "SELECT COUNT(*) FROM b WHERE id=100") != 0 { fehler.append("Rollback ließ die BLOB-Zeile stehen") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    // MARK: Bausteine für Ablage-Erweiterungen

    static func gruppeBasisAblage() {
        registriereBeideModi("Basis/Ablage: Schema pro Thema (spät, idempotent, selbstheilend, alles-oder-nichts), Ordner, Kaskade, Gesamtauswertung") {
            await basisTestordner("ablage") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                var fehler: [String] = []
                func tabelle(_ n: String) -> Bool { !sicht.lies("SELECT 1 FROM sqlite_master WHERE name=?", [.text(n)]) { $0.ganz(0) }.isEmpty }
                if a.dbURL != url || a.dbOrdner.path != ordner.path { fehler.append("dbURL/ordner stimmen nicht") }
                if tabelle("basis_beispiel") { fehler.append("Tabelle des Themas schon vor der ersten Benutzung da") }
                guard let karte = await a.fuegeWeblink(adresse: "https://beispiel.invalid", titel: "Beispiel", x: 0, y: 0) else { return "Karte nicht angelegt" }
                let daten = Data([0, 1, 0, 2])
                let gesetzt = await a.basisBeispielSetze(karte.id, daten)
                if !gesetzt { fehler.append("Schreiben schlug fehl") }
                if !tabelle("basis_beispiel") { fehler.append("Tabelle nach der ersten Benutzung nicht angelegt") }
                let gelesen = await a.basisBeispielDaten(karte.id)
                if gelesen != daten { fehler.append("BLOB über die Ablage nicht gleich") }
                _ = await a.basisBeispielSetze(karte.id, Data())   // ersetzt; ein leerer BLOB bleibt eine Zeile (nicht NULL, nicht gelöscht)
                let leer = await a.basisBeispielDaten(karte.id), anzahl = await a.basisBeispielAnzahl()
                if leer != Data() || anzahl != 1 { fehler.append("Ersetzen/leerer BLOB: \(String(describing: leer)), \(anzahl) Zeile(n)") }
                // Idempotent: Ist das Schema da, wird nichts mehr ausgeführt.
                let nochmal = await a.stelleSchemaSicher(tabelle: "basis_beispiel", ["CREATE TABLE basis_nie(x)"])
                if !nochmal || tabelle("basis_nie") { fehler.append("vorhandenes Schema wurde erneut ausgeführt") }
                // Kaskade: Karte löschen → abgeleitete Zeile weg (foreign_keys der Ablage-Verbindung); Schreiben für eine fehlende Karte tut nichts.
                await a.entferne(karte.id)
                let nachLoeschen = await a.basisBeispielAnzahl()
                let fuerFehlende = await a.basisBeispielSetze(karte.id, daten)
                let nachFehlender = await a.basisBeispielAnzahl()
                if nachLoeschen != 0 || !fuerFehlende || nachFehlender != 0 { fehler.append("Kaskade: \(nachLoeschen) Zeile(n) nach dem Löschen, \(nachFehlender) nach Schreiben für fehlende Karte") }
                // Selbstheilend: Tabelle von außen gelöscht → die nächste Benutzung legt sie neu an.
                sicht.exec("DROP TABLE basis_beispiel")
                let geheilt = await a.basisBeispielAnzahl()
                if geheilt != 0 || !tabelle("basis_beispiel") { fehler.append("Schema nicht neu angelegt (\(geheilt))") }
                // Alles oder nichts: Eine fehlerhafte Anweisung rollt auch die vorhergehende zurück.
                let kaputt = await a.stelleSchemaSicher(tabelle: "basis_halb", ["CREATE TABLE basis_halb(x)", "CREATE TABL kaputt"])
                if kaputt || tabelle("basis_halb") { fehler.append("halbes Schema blieb stehen (Ergebnis \(kaputt))") }
                // Gesamtauswertung: alle Leinwände samt Inhalt = die Einzelleser je Leinwand.
                let zweite = await a.neuesBoard(name: "Zweite")
                _ = await a.fuegeNotiz(board: 1, x: 0, y: 0)
                _ = await a.fuegeNotiz(board: zweite, x: 0, y: 0)
                _ = await a.fuegeOrdner(board: zweite, x: 0, y: 0)
                _ = await a.fuegeRahmen(board: zweite, name: "Bereich", x: 0, y: 0, breite: 100, hoehe: 100, farbe: 1, reihenfolge: 0)
                _ = await a.fuegeWeblink(adresse: "https://zwei.invalid", titel: "Zwei", board: zweite, x: 0, y: 0)
                let alle = await a.alleBoardInhalte()
                let boards = await a.alleBoards()
                if alle.map({ $0.board }) != boards || boards.count != 2 { fehler.append("alleBoardInhalte: Leinwände \(alle.map { $0.board.id }) statt \(boards.map { $0.id })") }
                for e in alle {
                    let direkt = await a.ladeBoard(e.board.id)
                    let gleich = direkt.eintraege == e.inhalt.eintraege && direkt.ordner == e.inhalt.ordner && direkt.notizen == e.inhalt.notizen
                        && direkt.rahmen == e.inhalt.rahmen && direkt.verbindungen == e.inhalt.verbindungen
                    if !gleich { fehler.append("alleBoardInhalte weicht für Leinwand \(e.board.id) von ladeBoard ab") }
                }
                let z = alle.map { [$0.inhalt.eintraege.count, $0.inhalt.notizen.count, $0.inhalt.ordner.count, $0.inhalt.rahmen.count] }
                if z != [[0, 1, 0, 0], [1, 1, 1, 1]] { fehler.append("Zahlen je Leinwand (Karten, Notizen, Mappen, Bereiche): \(z)") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    // MARK: Vorab-Sicherung

    // Kleine Lesehilfen; `nonisolated`, damit auch die lokalen Funktionen in den Testrümpfen sie rufen dürfen.
    nonisolated private static func zahl(_ db: Datenbank, _ sql: String) -> Int? { db.lies(sql) { $0.ganz(0) }.first }
    nonisolated private static func version(_ db: Datenbank) -> Int? { zahl(db, "PRAGMA user_version") }
    nonisolated private static func integritaet(_ db: Datenbank) -> [String] { db.lies("PRAGMA integrity_check") { $0.text(0) } }

    /// Baut eine Bibliothek, wie Version 1.2 sie hinterlässt (`user_version` 0), über die echte Ablage (zwei Leinwände, Karte mit Volltext, Notiz,
    /// Mappe, Bereich, Verbindung) und reicht sie an `pruefung` (`sicht` = eigene Verbindung, `soll` = Zahlen). Die füllende Ablage bleibt dabei
    /// offen und hält das WAL am Leben: Der Stand liegt dann NUR dort, die Hauptdatei allein kennt ihn nicht – wie bei einer laufenden oder
    /// abgestürzten App. Antwort = Meldung der Prüfung (nil = bestanden).
    private static func mit12erBibliothek(_ url: URL, mitInhalt: Bool = true,
                                          _ pruefung: (_ sicht: Datenbank, _ soll: [String: Int]) async -> String?) async -> String? {
        guard let halter = try? Ablage(dbURL: url, journal: .wal) else { return "Testbibliothek nicht angelegt" }
        if mitInhalt {
            let zweite = await halter.neuesBoard(name: "Zweite")
            guard let karte = await halter.fuegeWeblink(adresse: "https://beispiel.invalid", titel: "Wärme-Test", kommentar: "Kommentar", x: 0, y: 0),
                  let notiz = await halter.fuegeNotiz(x: 5, y: 5), await halter.fuegeOrdner(x: 9, y: 9) != nil,
                  await halter.fuegeRahmen(board: zweite, name: "Bereich", x: 0, y: 0, breite: 100, hoehe: 100, farbe: 1, reihenfolge: 0) != nil,
                  await halter.fuegeVerbindung(von: .karte(karte.id), nach: .notiz(notiz.id)) != nil else { return "Testbibliothek nicht gefüllt" }
            await halter.setzeInhalt(karte.id, name: karte.name, inhalt: "Wärme im Herbst")
        }
        guard let sicht = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht lesbar" }
        sicht.exec("PRAGMA user_version=0;")   // die Ablage hat bei der noch leeren Bibliothek schon 13 gesetzt
        let meldung = await pruefung(sicht, zaehlen(sicht))
        withExtendedLifetime(halter) {}
        return meldung
    }

    static func gruppeBasisVorabsicherung() {
        registriere("Basis/Vorabsicherung: 1.2-Bibliothek → konsistente Kopie samt WAL-Stand, Version 13 (über Ablage.init)") {
            await basisTestordner("vorab") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                let ziel = Vorabsicherung.ziel(fuer: url)
                return await mit12erBibliothek(url) { sicht, soll in
                    let fm = FileManager.default
                    var fehler: [String] = []
                    // Voraussetzung: Der Stand steckt wirklich nur im WAL – die Hauptdatei allein (ohne -wal) kennt ihn nicht.
                    let roh = ordner.appendingPathComponent("roh.db")
                    try? fm.copyItem(at: url, to: roh)
                    let rohKarten = (try? Datenbank(pfad: roh.path)).flatMap { zahl($0, "SELECT COUNT(*) FROM eintrag") } ?? 0
                    if rohKarten >= (soll["eintraege"] ?? 1) { return "Testvoraussetzung verfehlt: Die Hauptdatei enthält den Stand schon ohne WAL" }
                    guard let a = try? Ablage(dbURL: url, journal: .wal) else { return "Ablage nicht geöffnet" }
                    if a.vorabSicherung != .angelegt(ziel) { fehler.append("Ergebnis: \(a.vorabSicherung)") }
                    if version(sicht) != 13 { fehler.append("Version der Bibliothek nach dem Öffnen: \(version(sicht) ?? -1) statt 13") }
                    // Die Sicherung selbst bleibt unberührt; geprüft wird eine Arbeitskopie davon.
                    let pruef = ordner.appendingPathComponent("pruefung.db")
                    try? fm.copyItem(at: ziel, to: pruef)
                    if let k = try? Datenbank(pfad: pruef.path) {
                        if zaehlen(k) != soll { fehler.append("Zahlen der Kopie \(zaehlen(k)) statt \(soll)") }
                        if integritaet(k) != ["ok"] { fehler.append("integrity_check der Kopie: \(integritaet(k))") }
                        let treffer = zahl(k, "SELECT COUNT(*) FROM volltext WHERE volltext MATCH 'warme'") ?? -1
                        if treffer != 1 { fehler.append("Volltext der Kopie findet „Wärme“ \(treffer)×") }
                        if version(k) != 0 { fehler.append("Kopie trägt Version \(version(k) ?? -1) statt dem Stand von 1.2 (0)") }
                    } else { fehler.append("Kopie nicht lesbar") }
                    // Form der Kopie: eine einzelne Datei im Rollback-Modus (Kopfbytes 18/19 = 1), keine Nebendateien, kein Rest.
                    if let kopf = try? FileHandle(forReadingFrom: ziel).read(upToCount: 20), kopf.count == 20, kopf[18] != 1 || kopf[19] != 1 { fehler.append("Kopie im WAL-Modus") }
                    for rest in ["-wal", "-shm", ".part"] where fm.fileExists(atPath: ziel.path + rest) { fehler.append("Nebendatei \(rest) neben der Kopie") }
                    return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
                }
            }
        }
        registriere("Basis/Vorabsicherung: zweites Öffnen legt nichts an, ein vorhandenes Ziel wird nie überschrieben") {
            await basisTestordner("vorab-zweimal") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                let ziel = Vorabsicherung.ziel(fuer: url)
                return await mit12erBibliothek(url) { sicht, _ in
                    var fehler: [String] = []
                    guard let a1 = try? Ablage(dbURL: url, journal: .wal) else { return "erste Ablage nicht geöffnet" }
                    guard a1.vorabSicherung == .angelegt(ziel), let erste = try? Data(contentsOf: ziel) else { return "erste Sicherung fehlt: \(a1.vorabSicherung)" }
                    guard let a2 = try? Ablage(dbURL: url, journal: .wal) else { return "zweite Ablage nicht geöffnet" }
                    if a2.vorabSicherung != .nichtNoetig { fehler.append("zweites Öffnen: \(a2.vorabSicherung)") }
                    if (try? Data(contentsOf: ziel)) != erste { fehler.append("Sicherung beim zweiten Öffnen verändert") }
                    // Fremdinhalt am Ziel, Version wieder 0 (z. B. eine zurückgespielte 1.2-Datei): wird nicht überschrieben.
                    let fremd = Data("nicht anfassen".utf8)
                    try? fremd.write(to: ziel)
                    sicht.exec("PRAGMA user_version=0;")
                    guard let a3 = try? Ablage(dbURL: url, journal: .wal) else { return "dritte Ablage nicht geöffnet" }
                    if a3.vorabSicherung != .vorhanden(ziel) { fehler.append("vorhandenes Ziel: \(a3.vorabSicherung)") }
                    if (try? Data(contentsOf: ziel)) != fremd { fehler.append("vorhandenes Ziel wurde überschrieben") }
                    if version(sicht) != 13 { fehler.append("Version nach „vorhanden“: \(version(sicht) ?? -1) statt 13") }
                    return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
                }
            }
        }
        registriere("Basis/Vorabsicherung: vor dem Öffnen auf einem Hintergrund-Thread über eine eigene Verbindung (Anbindung); danach legt Ablage.init nichts mehr an") {
            await basisTestordner("vorab-vorab") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                let ziel = Vorabsicherung.ziel(fuer: url)
                return await mit12erBibliothek(url) { sicht, soll in
                    var fehler: [String] = []
                    let pfad = url.path
                    let ergebnis = await Task.detached { () -> Vorabsicherung.Ergebnis? in
                        guard let d = try? Datenbank(pfad: pfad) else { return nil }   // ohne `journal:` bleibt der Modus der Datei unberührt
                        return Vorabsicherung.pruefe(d, dbURL: URL(fileURLWithPath: pfad))
                    }.value
                    if ergebnis != .angelegt(ziel) { fehler.append("Vorab-Sicherung im Hintergrund: \(String(describing: ergebnis))") }
                    if version(sicht) != 13 { fehler.append("Version nach der Vorab-Sicherung: \(version(sicht) ?? -1) statt 13") }
                    guard let a = try? Ablage(dbURL: url, journal: .wal) else { return "Ablage nicht geöffnet" }
                    if a.vorabSicherung != .nichtNoetig { fehler.append("Ablage.init danach: \(a.vorabSicherung)") }
                    let pruef = ordner.appendingPathComponent("pruefung.db")
                    try? FileManager.default.copyItem(at: ziel, to: pruef)
                    if let k = try? Datenbank(pfad: pruef.path) {
                        if zaehlen(k) != soll { fehler.append("Zahlen der Kopie \(zaehlen(k)) statt \(soll)") }
                        if integritaet(k) != ["ok"] { fehler.append("integrity_check der Kopie: \(integritaet(k))") }
                    } else { fehler.append("Kopie nicht lesbar") }
                    return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
                }
            }
        }
        registriere("Basis/Vorabsicherung: neue, leere, schon markierte und fremd nummerierte Bibliothek, schreibgeschützte Sitzung – keine Kopie") {
            await basisTestordner("vorab-leer") { ordner in
                var fehler: [String] = []
                func keineKopie(_ url: URL, _ was: String) { if FileManager.default.fileExists(atPath: Vorabsicherung.ziel(fuer: url).path) { fehler.append("\(was): Kopie angelegt") } }
                // neu: noch keine Tabellen
                let neu = ordner.appendingPathComponent("neu.db")
                if let db = try? Datenbank(pfad: neu.path) {
                    let e = Vorabsicherung.pruefe(db, dbURL: neu)
                    if e != .nichtNoetig || version(db) != 13 { fehler.append("neu: \(e), Version \(version(db) ?? -1)") }
                } else { fehler.append("neu: nicht geöffnet") }
                keineKopie(neu, "neu")
                // leer = Schema und Leinwand 1, nichts darauf (so legt Version 1.2 eine neue Sammlung an) → 13 setzen, nichts sichern;
                // dreizehn = schon von 1.3 geöffnet, fremd = andere Nummer (nie angefasst): beide mit Inhalt, trotzdem keine Kopie
                for (name, inhalt, vorher, nachher) in [("leer", false, 0, 13), ("dreizehn", true, 13, 13), ("fremd", true, 5, 5)] {
                    let url = ordner.appendingPathComponent("\(name).db")
                    let meldung = await mit12erBibliothek(url, mitInhalt: inhalt) { sicht, _ in
                        sicht.exec("PRAGMA user_version=\(vorher);")
                        guard let a = try? Ablage(dbURL: url, journal: .wal) else { return "nicht geöffnet" }
                        return a.vorabSicherung == .nichtNoetig && version(sicht) == nachher ? nil : "\(a.vorabSicherung), Version \(version(sicht) ?? -1) statt \(nachher)"
                    }
                    if let meldung { fehler.append("\(name): \(meldung)") }
                    keineKopie(url, name)
                }
                // schreibgeschützte Sitzung (Sync-Schutz): nichts anlegen, nichts ändern
                let ro = ordner.appendingPathComponent("ro.db")
                let meldung = await mit12erBibliothek(ro) { sicht, _ in
                    guard let db = try? Datenbank(pfad: ro.path) else { return "nicht geöffnet" }
                    db.exec("PRAGMA query_only=ON;")
                    let e = Vorabsicherung.pruefe(db, dbURL: ro)
                    return e == .nichtNoetig && version(sicht) == 0 ? nil : "\(e), Version \(version(sicht) ?? -1) statt 0"
                }
                if let meldung { fehler.append("schreibgeschützt: \(meldung)") }
                keineKopie(ro, "schreibgeschützt")
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
        registriere("Basis/Vorabsicherung: Fehler (zu wenig Platz, Ordner nicht beschreibbar) verhindern nichts, hinterlassen keine Reste, nächster Versuch gelingt") {
            await basisTestordner("vorab-fehler") { ordner in
                let fm = FileManager.default
                let url = ordner.appendingPathComponent("Fundus.db")
                let ziel = Vorabsicherung.ziel(fuer: url)
                guard let db = try? Datenbank(pfad: url.path) else { return "Testdatenbank nicht angelegt" }
                db.exec("CREATE TABLE eintrag(id INTEGER PRIMARY KEY, x TEXT)")
                db.schreibe("INSERT INTO eintrag(x) VALUES('a')")
                var fehler: [String] = []
                func pruefe(_ was: String, _ e: Vorabsicherung.Ergebnis, soll: Bool) {
                    let scheiterte: Bool = { if case .fehlgeschlagen = e { return true } else { return false } }()
                    if scheiterte != soll { fehler.append("\(was): \(e)") }
                    if soll {
                        if fm.fileExists(atPath: ziel.path) || fm.fileExists(atPath: ziel.path + ".part") { fehler.append("\(was): Reste liegen da") }
                        if version(db) != 0 { fehler.append("\(was): Version \(version(db) ?? -1) statt 0 (kein Neuversuch)") }
                    }
                }
                // 1. Platzprüfung: weniger frei als nötig → saubere Meldung, gar kein Versuch
                pruefe("zu wenig Platz", Vorabsicherung.pruefe(db, dbURL: url, platz: { _ in 1000 }), soll: true)
                // 2. Der Ordner nimmt keine neue Datei an: VACUUM INTO scheitert beim Anlegen des Ziels
                try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: ordner.path)
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ordner.path) }
                pruefe("Ordner nicht beschreibbar", Vorabsicherung.pruefe(db, dbURL: url, platz: { _ in nil }), soll: true)
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ordner.path)
                if zahl(db, "SELECT COUNT(*) FROM eintrag") != 1 || integritaet(db) != ["ok"] { fehler.append("Original nach den Fehlschlägen beschädigt") }
                // 3. Ein Rest eines abgebrochenen Versuchs (…part) stört nicht; der Neuversuch gelingt
                try? Data("halb".utf8).write(to: URL(fileURLWithPath: ziel.path + ".part"))
                pruefe("Neuversuch", Vorabsicherung.pruefe(db, dbURL: url, platz: { _ in nil }), soll: false)
                if !fm.fileExists(atPath: ziel.path) || fm.fileExists(atPath: ziel.path + ".part") || version(db) != 13 { fehler.append("Neuversuch: Kopie fehlt, Rest da oder Version \(version(db) ?? -1)") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
        registriere("Basis/Vorabsicherung: Migrationskopie der echten Bibliothek – Sicherung vollständig und unversehrt") {
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) == nil else { return ueberspringe("Demo-Bibliothek (neu angelegt, nichts zu sichern)") }
            let live = zaehlen(kontext.db)
            let ziel = Vorabsicherung.ziel(fuer: kontext.ort.appendingPathComponent("Fundus.db"))
            let hatInhalt = ["eintraege", "ordner", "notizen", "verbindungen", "rahmen"].contains { (live[$0] ?? 0) > 0 } || (live["boards"] ?? 0) > 1
            guard FileManager.default.fileExists(atPath: ziel.path) else {
                return hatInhalt ? "keine Sicherung neben der Bibliothek angelegt" : ueberspringe("Bibliothek ohne Inhalt")
            }
            return await basisTestordner("vorab-kopie") { ordner in
                let pruef = ordner.appendingPathComponent("pruefung.db")
                try? FileManager.default.copyItem(at: ziel, to: pruef)
                guard let k = try? Datenbank(pfad: pruef.path) else { return "Sicherung nicht lesbar" }
                var fehler: [String] = []
                if zaehlen(k) != live { fehler.append("Zahlen der Sicherung \(zaehlen(k)) statt \(live)") }
                if integritaet(k) != ["ok"] { fehler.append("integrity_check der Sicherung: \(integritaet(k))") }
                if version(k) != 0 { fehler.append("Sicherung trägt Version \(version(k) ?? -1) statt 0") }
                if version(kontext.db) != 13 { fehler.append("Bibliothek trägt Version \(version(kontext.db) ?? -1) statt 13") }
                // Die Sicherung ist der Stand VOR Version 1.3: Alles, was sie an Tabellen/Indizes/Auslösern hat, muss unverändert (gleiches DDL) in der Bibliothek stehen.
                func schema(_ db: Datenbank) -> [String: String] {
                    Dictionary(db.lies("SELECT name, COALESCE(sql, '') FROM sqlite_master WHERE name NOT LIKE 'sqlite!_%' ESCAPE '!'") { ($0.text(0), $0.text(1)) },
                               uniquingKeysWith: { erste, _ in erste })
                }
                let vorher = schema(k), jetzt = schema(kontext.db)
                let veraendert = vorher.filter { jetzt[$0.key] != $0.value }.keys.sorted()
                if vorher.isEmpty || !veraendert.isEmpty { fehler.append("Bestehendes Schema verändert oder leer gelesen: \(veraendert)") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }
}

/// Beispiel-Erweiterung für das Muster aus Werkzeuge/logik/p0-basis.md (nur Debug). Echte Themen liegen in `Fundus/Speicher/Ablage+<Thema>.swift`.
extension Ablage {
    /// Schema des Themas – EINE Funktion je Thema, am Anfang jeder Methode aufrufen.
    private func schemaBasisBeispiel() {
        stelleSchemaSicher(tabelle: "basis_beispiel", [
            """
            CREATE TABLE IF NOT EXISTS basis_beispiel(
              eintrag_id INTEGER PRIMARY KEY REFERENCES eintrag(id) ON DELETE CASCADE,
              daten BLOB NOT NULL,
              stand REAL NOT NULL DEFAULT 0
            );
            """,
        ])
    }

    /// Schreibt (ersetzt) die Daten einer Karte; tut nichts, wenn die Karte inzwischen gelöscht wurde.
    func basisBeispielSetze(_ id: Int, _ daten: Data) -> Bool {
        schemaBasisBeispiel()
        return db.schreibe("""
            INSERT OR REPLACE INTO basis_beispiel(eintrag_id,daten,stand)
            SELECT ?,?,? WHERE EXISTS(SELECT 1 FROM eintrag WHERE id=?)
        """, [.ganz(id), .daten(daten), .komma(Date().timeIntervalSince1970), .ganz(id)])
    }

    func basisBeispielDaten(_ id: Int) -> Data? {
        schemaBasisBeispiel()
        return db.lies("SELECT daten FROM basis_beispiel WHERE eintrag_id=?", [.ganz(id)]) { $0.daten(0) }.first
    }

    func basisBeispielAnzahl() -> Int {
        schemaBasisBeispiel()
        return db.lies("SELECT COUNT(*) FROM basis_beispiel") { $0.ganz(0) }.first ?? -1
    }
}
#endif
