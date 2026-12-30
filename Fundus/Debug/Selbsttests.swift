#if DEBUG
import Foundation

/// Selbsttests der Werkbank (nur Debug). Start: `Werkzeuge/dev-run.sh -- -FundusSelbsttest /pfad/ergebnis.json`.
/// Die App öffnet die Bibliothek, führt alle Tests aus, schreibt ein JSON und beendet sich mit Exit 0 (alles ok) oder 1.
///
/// Neuen Test hinzufügen: in einer eigenen Datei `Fundus/Debug/Selbsttests<Thema>.swift` als `extension Selbsttests`
/// eine `static func gruppe…()` anlegen (nicht private), darin `registriere("Name") { … }` aufrufen (nil = bestanden,
/// sonst Fehlertext; Zugriff auf `kontext.app` / `kontext.db`) und die Gruppe in der Hook-Funktion deines Strangs eintragen (`gruppenLogikX()`, `gruppenDesign()`, `gruppenIntegration()` …, je in eigener Datei).
@MainActor
enum Selbsttests {
    /// Was ein Test braucht: die App und eine zweite, nur lesend genutzte Datenbankverbindung.
    struct Kontext {
        let app: AppModell
        let ort: URL
        let db: Datenbank
    }
    private(set) static var kontext: Kontext!
    private static var tests: [(name: String, lauf: () async -> String?)] = []

    static func registriere(_ name: String, _ lauf: @escaping () async -> String?) { tests.append((name, lauf)) }

    /// Rückgabewert für einen Test, der hier nichts zu prüfen hat (zählt als bestanden).
    static func uebersprungen(_ grund: String) -> String { "SKIP:" + grund }

    /// Alle Gruppen anmelden. Jeder Arbeitsstrang hat eine eigene Hook-Funktion in eigener Datei (parallele Stränge ändern
    /// nie dieselbe Datei, sonst scheitert die spätere Zusammenführung): eine Zeile je Paket gehört in die Hook-Funktion.
    private static func sammle() {
        grundlagen()
        gruppenLogikBasis()             // Fundus/Debug/SelbsttestsLogikBasis.swift
        gruppenLogikX()                 // Fundus/Debug/SelbsttestsLogikX.swift
        gruppenLogikY()                 // Fundus/Debug/SelbsttestsLogikY.swift
        gruppenLogikZ()                 // Fundus/Debug/SelbsttestsLogikZ.swift
        gruppenDesign()                 // Fundus/Debug/SelbsttestsDesign.swift
        gruppenIntegration()            // Fundus/Debug/SelbsttestsIntegration.swift
        gruppeSichern()                 // Fundus/Debug/SelbsttestsSichern.swift
        gruppeZurueckspielen()          // zuletzt: ersetzt die Datei der Bibliothek (SelbsttestsBericht2.swift)
    }

    // MARK: Lauf

    static func laufe(_ app: AppModell, ergebnis pfad: String) async {
        guard let ort = app.dbOrt, let db = try? Datenbank(pfad: ort.appendingPathComponent("Fundus.db").path) else {
            ausgabe("SELBSTTEST FEHLER Bibliothek nicht lesbar")
            exit(1)
        }
        kontext = Kontext(app: app, ort: ort, db: db)
        tests = []
        sammle()
        var ergebnisse: [[String: Any]] = []
        for t in tests {
            let roh = await t.lauf()
            let uebersprungen = roh?.hasPrefix("SKIP:") == true
            let ok = roh == nil || uebersprungen
            let detail = uebersprungen ? "übersprungen: " + String(roh!.dropFirst(5)) : (roh ?? "")
            ergebnisse.append(["name": t.name, "ok": ok, "detail": detail])
            ausgabe("SELBSTTEST \(ok ? "ok" : "FEHLER") \(t.name)\(detail.isEmpty ? "" : " – " + detail)")
        }
        let fehler = ergebnisse.filter { ($0["ok"] as? Bool) == false }.count
        let json: [String: Any] = ["bibliothek": uebersicht(db), "tests": ergebnisse, "ok": fehler == 0]
        let daten = (try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        do { try daten.write(to: URL(fileURLWithPath: pfad)) } catch {
            ausgabe("SELBSTTEST FEHLER Ergebnisdatei nicht schreibbar: \(error)")
            exit(1)
        }
        ausgabe("SELBSTTEST Ergebnis: \(fehler == 0 ? "alles ok" : "\(fehler) fehlgeschlagen") (\(ergebnisse.count) Tests) → \(pfad)")
        exit(fehler == 0 ? 0 : 1)
    }

    /// Zahlen und Zustand der Bibliothek – nur Zählwerte und Tabellennamen, nie Inhalte (läuft auch gegen Kopien echter Daten).
    private static func uebersicht(_ db: Datenbank) -> [String: Any] {
        var z: [String: Any] = zaehlen(db)
        z["integrityCheck"] = db.lies("PRAGMA integrity_check") { $0.text(0) }.joined(separator: "; ")
        z["journalMode"] = db.lies("PRAGMA journal_mode") { $0.text(0) }.first ?? "?"
        z["tabellen"] = db.lies("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name") { $0.text(0) }
        return z
    }

    static func zaehlen(_ db: Datenbank) -> [String: Int] {
        func n(_ sql: String) -> Int { db.lies(sql) { $0.ganz(0) }.first ?? 0 }
        return ["boards": n("SELECT COUNT(*) FROM board"), "eintraege": n("SELECT COUNT(*) FROM eintrag"),
                "ordner": n("SELECT COUNT(*) FROM ordner"), "notizen": n("SELECT COUNT(*) FROM notiz"),
                "verbindungen": n("SELECT COUNT(*) FROM verbindung"), "rahmen": n("SELECT COUNT(*) FROM rahmen"),
                "defekt": n("SELECT COUNT(*) FROM eintrag WHERE zustand='defekt'")]
    }

    private static func ausgabe(_ zeile: String) { FileHandle.standardError.write(Data((zeile + "\n").utf8)) }

    // MARK: Gruppe „Grundlagen" (Werkbank selbst)

    /// Sollzahlen der Demo-Bibliothek (siehe LIESMICH). Wer die Demo erweitert, passt sie hier und dort an.
    private static let demoSoll = ["boards": 3, "eintraege": 28, "ordner": 2, "notizen": 13, "verbindungen": 5, "rahmen": 6, "defekt": 1]

    private static func grundlagen() {
        registriere("Datenbank: integrity_check meldet ok") {
            let r = kontext.db.lies("PRAGMA integrity_check") { $0.text(0) }
            return r == ["ok"] ? nil : "integrity_check: " + r.joined(separator: "; ")
        }
        registriere("Demo-Bibliothek: erwartete Anzahlen") {
            // Feste Sollwerte UND der Marker: Der Marker stammt aus derselben Erzeugung und könnte allein dasselbe Falsche bestätigen.
            guard let marker = DemoBibliothek.erwarteteZahlen(in: kontext.ort) else { return uebersprungen("keine Demo-Bibliothek (.fundus-demo fehlt)") }
            let ist = zaehlen(kontext.db)
            func abweichungen(_ soll: [String: Int], _ wer: String) -> [String] {
                soll.keys.sorted().filter { ist[$0] != soll[$0] }.map { "\(wer) \($0): \(ist[$0] ?? -1) statt \(soll[$0] ?? -1)" }
            }
            let fehler = abweichungen(demoSoll, "Soll") + abweichungen(marker, "Marker")
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }
        registriere("Werkbank: Wächter sperrt Nutzerordner, Symlinks und „..“") {
            let fm = FileManager.default
            let ordner = URL(fileURLWithPath: "/private/tmp/fundus-waechter-\(getpid())")
            defer { try? fm.removeItem(at: ordner) }
            let nutzer = NSHomeDirectory()
            let umweg = ordner.appendingPathComponent("umweg")   // Symlink aus einem erlaubten Ordner hinaus (nach /usr)
            try? fm.createDirectory(at: ordner, withIntermediateDirectories: true)
            try? fm.createSymbolicLink(at: umweg, withDestinationURL: URL(fileURLWithPath: "/usr"))
            let faelle: [(pfad: String, erlaubt: Bool)] = [
                (ordner.path + "/neu/e.json", true),                       // erlaubt, auch wenn der Rest noch fehlt
                ("/private/var/folders/zz/fundus-waechter/e.json", true),
                (nutzer + "/Desktop/fundus-waechter/e.json", false),       // Nutzerordner
                ("/private/tmp/../Users/fundus-waechter/e.json", false),   // „..“ wird nie aufgelöst
                (ordner.path + "/nichtda/../../e.json", false),
                (umweg.path + "/e.json", false),                           // Symlink führt aus dem Testordner hinaus
                ("e.json", false),                                         // relativ
            ]
            var fehler = faelle.filter { Entwicklung.erlaubt($0.pfad) != $0.erlaubt }.map { "„\($0.pfad)“ falsch beurteilt" }
            if Entwicklung.symlinkIn(ordner) != nil { fehler.append("Symlink-Alarm im leeren Ordner") }
            let ziel = ordner.appendingPathComponent("ziel.txt")
            try? Data("x".utf8).write(to: ziel)
            try? fm.createSymbolicLink(at: ordner.appendingPathComponent("Fundus.db-wal"), withDestinationURL: ziel)
            if Entwicklung.symlinkIn(ordner) != "Fundus.db-wal" { fehler.append("untergeschobenes Fundus.db-wal nicht erkannt") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }
        registriere("Demo-Bibliothek: Vorschau und Volltext vollständig") {
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil else { return uebersprungen("keine Demo-Bibliothek") }
            let db = kontext.db
            let offen = db.lies("SELECT COUNT(*) FROM eintrag WHERE indiziert=0") { $0.ganz(0) }.first ?? -1
            let ohneVorschau = db.lies("SELECT COUNT(*) FROM eintrag WHERE kategorie IN ('pdf','bild') AND vorschau IS NULL") { $0.ganz(0) }.first ?? -1
            // „Wärme" steht im Text der Konzept-PDFs: findet FTS sie, hat die PDF-Textextraktion funktioniert.
            let treffer = db.lies("SELECT COUNT(*) FROM volltext WHERE volltext MATCH 'inhalt:warme'") { $0.ganz(0) }.first ?? -1
            var fehler: [String] = []
            if offen != 0 { fehler.append("\(offen) Karten nicht indiziert") }
            if ohneVorschau != 0 { fehler.append("\(ohneVorschau) PDF/Bild-Karten ohne Vorschau") }
            if treffer < 5 { fehler.append("Volltext „Wärme“ nur \(treffer)× gefunden (erwartet ≥ 5)") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }
    }
}
#endif
