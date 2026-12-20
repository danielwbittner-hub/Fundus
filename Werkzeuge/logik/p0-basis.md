# Paket 0 – Basis: BLOB-API, Ablage-Erweiterungen, Vorab-Sicherung (und Backup über `VACUUM INTO`, Zusammenführung)

Datenschicht für alle Logik-Pakete von 1.3. Ohne Oberfläche, ohne Netz, ohne UserDefaults. Alles Folgende ist gebaut, getestet (Selbsttests `Basis/…`, Debug + Release grün, Migrationsprobe mit der Kopie der echten Bibliothek grün) und rein additiv: Version 1.2 öffnet dieselbe Datenbank weiter.

| Datei | Inhalt |
|---|---|
| `Fundus/Speicher/Datenbank.swift` | **BLOB**: `Wert.daten(Data)`, `Zeile.daten(_:)`, `Zeile.datenOpt(_:)`, `letzteFehlermeldung` (4 kleine Hunks) |
| `Fundus/Speicher/Ablage.swift` | `db` jetzt `internal`, neu `dbURL`, `vorabSicherung`; `init` ruft die Vorab-Sicherung (1 Hunk am Kopf der Klasse) |
| `Fundus/Speicher/Ablage+Basis.swift` | `dbOrdner`, `stelleSchemaSicher(tabelle:_:)`, `alleBoardInhalte()` |
| `Fundus/Logik/Basis/Vorabsicherung.swift` | `enum Vorabsicherung` (reine Funktion + Ergebnistyp) |
| `Fundus/Debug/SelbsttestsBasis.swift` | Tests (3 Gruppen, 7 Tests) + Beispiel-Erweiterung `basisBeispiel…`; angemeldet in `gruppenLogikBasis()` |

## 1. BLOB (`Datenbank`)

```swift
Datenbank.Wert.daten(Data)                 // binden; Data() (leer) = BLOB der Länge 0, .leer = NULL
Datenbank.Zeile.daten(_ i: Int32) -> Data  // NULL und leerer BLOB ergeben beide Data()
Datenbank.Zeile.datenOpt(_ i: Int32) -> Data?   // NULL = nil, leerer BLOB = Data()
Datenbank.letzteFehlermeldung: String      // Text des letzten Fehlers (direkt nach dem Fehler lesen)
```

- Schreiben: `db.schreibe("INSERT … VALUES(?,?)", [.ganz(id), .daten(bytes)])`; Lesen: `db.lies("SELECT v FROM t") { $0.daten(0) }`; als Suchwert geht `.daten` auch (`WHERE v = ?`).
- Nie stilles NULL: Lässt sich ein BLOB nicht binden (z. B. über 1 GB, SQLite-Grenze), scheitert die ganze Anweisung (`schreibe` = false, in einer Transaktion Rollback, `lies` = `[]`) und der Grund steht im Log.
- Die Bytes werden beim Binden und Lesen einmal kopiert (`SQLITE_TRANSIENT`); 1 MB ist im Test enthalten. Für sehr große Mengen (Hunderte MB) wäre ein Datei-Pfad in der Tabelle klüger als ein BLOB.
- Namensabgleich: Die Recherche zu Tags nutzt `Wert.blob(Data)` – dort durchgehend `.daten(` schreiben (Semantik-Recherche nutzt schon `.daten`).

## 2. Muster: Datenbankzugriffe eines Themas in `Ablage+<Thema>.swift`

Jedes Thema (Sammlungen, Sync-Schutz, Tags, Bedeutungssuche …) schreibt seine Zugriffe in EINE eigene Datei `Fundus/Speicher/Ablage+<Thema>.swift` als `extension Ablage` und lässt `Ablage.swift` in Ruhe.

Was `Ablage` dafür bereitstellt:

```swift
// Ablage.swift (Actor)
let db: Datenbank          // nur innerhalb von `extension Ablage …`, nie herausgeben (nicht nebenläufig)
let dbURL: URL             // Fundus.db; ohne await lesbar
let vorabSicherung: Vorabsicherung.Ergebnis   // ohne await lesbar

// Ablage+Basis.swift
nonisolated var dbOrdner: URL               // Ordner der Bibliothek (Fundus.db, .vorschau, .erfasst, Sperrdatei, Vorab-Sicherung …); ohne await lesbar.
                                            // Bewusst nicht `ordner`: so heißt schon der Leser der Mappen (`ordner(board:)`).
func stelleSchemaSicher(tabelle: String, _ ddl: [String]) -> Bool   // @discardableResult, siehe unten
func alleBoardInhalte() -> [(board: BoardInfo, inhalt: BoardInhalt)] // alle Leinwände samt Karten, Mappen, Notizen, Verbindungen, Bereichen
// bestehend, ebenfalls für Auswertungen: alleBoards(), ladeBoard(_:), eintraege(board:), ordner(board:), notizen(board:), verbindungen(board:), rahmen(board:)
```

**Schema pro Thema.** Eine kleine `private func schema<Thema>()`, die `stelleSchemaSicher` mit den `CREATE …`-Anweisungen des Themas ruft, und diese Funktion am ANFANG jeder Methode des Themas aufrufen („vor der ersten Benutzung“). `stelleSchemaSicher`:

- prüft über `sqlite_master`, ob `tabelle` (eine Leittabelle des Themas, die in `ddl` angelegt wird) schon da ist; wenn ja, kostet es eine kleine Abfrage und ändert nichts (idempotent, ohne Zustand → heilt sich selbst, wenn die Tabelle von außen gelöscht oder eine äußere Transaktion zurückgerollt wurde);
- sonst führt es `ddl` in EINER Transaktion aus (alles oder nichts; ein Fehler rollt auch die vorherigen Anweisungen zurück);
- gibt `false` zurück, wenn das Anlegen scheitert (schreibgeschützt, Datenträger voll); das Thema hat dann keine Tabellen – Lesemethoden liefern leere Ergebnisse, Schreibmethoden `false`;
- **eine Anweisung je Array-Element** (SQLite führt je `prepare` nur die erste aus), nur additiv: `CREATE TABLE/INDEX IF NOT EXISTS …`, abgeleitete Tabellen mit `REFERENCES eintrag(id) ON DELETE CASCADE` (`foreign_keys=ON`; Undo/Löschen räumt sie mit auf; sie müssen jederzeit neu berechenbar sein und dürfen die Kernspeicherung nie blockieren);
- ist selbst nicht nebenläufig: läuft im Actor. Aus einer äußeren `db.inTransaktion { … }` heraus gerufen, gilt sie als Teil der äußeren Transaktion (`inTransaktion` ist nicht schachtelbar) – besser VOR der Transaktion rufen.
- Spätere Schemaänderungen eines Themas (zusätzliche Spalte): `stelleSchemaSicher` erkennt nur „Leittabelle da“. Neue Spalten also mit einer eigenen Prüfung (`SELECT 1 FROM pragma_table_info('<tabelle>') WHERE name='<spalte>'`, dann `ALTER TABLE … ADD COLUMN … DEFAULT …`) oder eine neue Tabelle mit eigener Leittabelle anlegen.

**Lauffähiges Beispiel** (so steht es in `Fundus/Debug/SelbsttestsBasis.swift`, dort kompiliert und von der Gruppe „Basis/Ablage“ ausgeführt; für ein echtes Thema in `Fundus/Speicher/Ablage+<Thema>.swift` kopieren, `basisBeispiel`/`basis_beispiel` umbenennen, kein `#if DEBUG`):

```swift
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
```

Aufruf von außen (UI, andere Actors): `let ok = await ablage.basisBeispielSetze(id, bytes)`.

**Threading.**

- Alles läuft im Actor `Ablage`, seriell. Von außen immer `await`; nie `db` oder eine `Datenbank` an andere Threads geben.
- Lange Auswertungen (alle Karten, Vektoren, Export) in Päckchen (z. B. je Leinwand oder ~200 Karten) mit `await` dazwischen, damit Leinwand-Speichern und -Laden nicht hinter einem langen Lauf warten. `alleBoardInhalte()` ist EIN Aufruf: für große Bibliotheken lieber `alleBoards()` und je Leinwand `ladeBoard(_:)`.
- Rechenintensives (Vektoren berechnen, Dateien lesen) NICHT im Actor, sondern davor/danach; in den Actor nur das Lesen/Schreiben der Ergebnisse.

**Lesen für Auswertungen ohne neue SELECT-Spaltenlisten.** Die Modelltypen (`Eintrag`, `Ordner`, `Notiz`, `Rahmen`, `Verbindung`) kommen fertig aus den bestehenden Lesern; eine Auswertung über alle Leinwände ist `alleBoardInhalte()`. Spalten, die das Modell nicht trägt (`board_id`, `erstellt`, `datei_geaendert`, `indiziert`, `volltext`), holt man mit einer kleinen eigenen Abfrage `SELECT id, <spalte> FROM eintrag …` und verbindet über die `id` – nie die lange Spaltenliste aus `eintraege(board:)` kopieren.

### 2.1 Transaktionen, Schreibfehler, Undo-Merker (Nachbesserung nach der Prüfung)

- `db.inTransaktion { … } -> Bool` (`@discardableResult`): `true` nur, wenn Beginn, alle Anweisungen und COMMIT gelungen sind. Scheitert `BEGIN IMMEDIATE` (ein anderer Schreiber hält die Datei länger als `busy_timeout`, 3 s), läuft `arbeit` NICHT und das Ergebnis ist `false`. Scheitert eine Anweisung darin (`exec`/`schreibe` merken es), wird alles zurückgerollt (`false`). Meldet der COMMIT `SQLITE_BUSY` (im DELETE-Modus hält ein Leser die Datei, z. B. die Sicherung), wird er wiederholt, bis `commitGeduld` (20 s) abgelaufen ist; danach ROLLBACK und `false`. Nie bleibt eine offene Transaktion zurück. Der Actor ist in dieser Zeit belegt (schlimmster Fall etwa 23 s): Die Oberfläche ruft die Ablage immer mit `await` und wartet nie auf dem Haupt-Thread. Verschachtelt gerufen gehört `arbeit` zur äußeren Transaktion.
- Rückgabewerte sind auszuwerten: `Ablage.setzeTags`, `entferne`, `setzeInhalt`, `ersetzeInhalt`, `loescheOrdner` und `ordneSammlungen` liefern `Bool` (`@discardableResult`, `false` = nichts geändert); `loescheBoard` liefert die Kennungen der Vorschaubilder nur bei Erfolg (sonst `[]`: dann keine Vorschaudateien löschen). Bei `false` zeigt die Oberfläche einen Hinweis und behält ihren Stand, statt die Änderung stillschweigend zu verwerfen.
- `Datenbank.lies` protokolliert eine Anweisung, die SQLite nicht vorbereiten kann (fehlende Tabelle, Syntaxfehler: Code öffentlich, Text privat), und liefert wie bisher `[]`.
- **Undo-Merker** (in `Ablage`, nur im Speicher, höchstens 2000 Karten, die ältesten fallen zuerst heraus): `entferne` und das Aufräumen fehlender Karten merken Hinzufüge- und Änderungszeit sowie die abgelehnten Tag-Vorschläge. Stellt ein Undo die Karte mit ihrer alten ID über `ersetzeInhalt` wieder her, kommen sie zurück: Ohne den Merker wäre die Karte danach undatiert (trifft weder „zuletzt hinzugefügt“ noch „unberührt“) und abgelehnte Vorschläge erschienen wieder. Nach einem Neustart der App ist der Merker leer, wie der Undo-Stapel selbst. Eine neu angelegte Karte mit wiederverwendeter ID erbt nichts (die Zeiten werden nur dort gesetzt, wo noch 0 steht).

## 3. Vorab-Sicherung (`Vorabsicherung`)

Beim ERSTEN Öffnen einer Bibliothek durch 1.3 entsteht einmalig eine konsistente Kopie `Fundus.db.vor-1.3` neben `Fundus.db` (Stand von Version 1.2 → Rückweg, falls 1.3 etwas verdirbt).

```swift
enum Vorabsicherung {
    static let zielVersion = 13                  // PRAGMA user_version nach dem ersten Öffnen mit 1.3
    static let endung = ".vor-1.3"
    enum Ergebnis: Equatable, Sendable {
        case nichtNoetig            // neue/leere Bibliothek, schon von 1.3 geöffnet oder schreibgeschützt geöffnet
        case angelegt(URL)          // Kopie jetzt angelegt
        case vorhanden(URL)         // Ziel gab es schon – unangetastet
        case fehlgeschlagen(String) // kurzer Grund; die Bibliothek ist trotzdem geöffnet
    }
    static func ziel(fuer dbURL: URL) -> URL     // …/Fundus.db → …/Fundus.db.vor-1.3
    static func pruefe(_ db: Datenbank, dbURL: URL, platz: (URL) -> Int64? = Vorabsicherung.freierPlatz) -> Ergebnis   // wirft nie
}
```

Ablauf (`Ablage.init`, VOR `Ablage.schema`, also bevor 1.3 irgendetwas an der Datenbank ändert; Ergebnis steht in `ablage.vorabSicherung`):

1. `PRAGMA query_only` = 1 → `.nichtNoetig` (schreibgeschützte Sitzung, nichts anlegen, nichts ändern).
2. `PRAGMA user_version` ≠ 0 → `.nichtNoetig` (schon 13 oder fremde Nummer: nie anfassen). Version 1.2 setzt den Wert nie, also bedeutet 0 „noch nie von 1.3 geöffnet“; er steht im Datenbank-Kopf, 1.2 ignoriert ihn.
3. Kein Inhalt (keine Zeile in `eintrag`/`notiz`/`ordner`/`rahmen`/`verbindung`, höchstens eine Leinwand) → Version auf 13, `.nichtNoetig`, keine Kopie.
4. Ziel existiert → Version auf 13, `.vorhanden(ziel)`; nie überschrieben.
5. Platzprüfung: frei < Datenbank + WAL + 10 % + 16 MB → `.fehlgeschlagen("zu wenig freier Speicherplatz …")`, ohne Versuch.
6. `VACUUM INTO` nach `Fundus.db.vor-1.3.part` (Nextcloud lässt `*.part` aus), nach Erfolg Umbenennen → `.angelegt(ziel)`, Version 13. Ein Fehler löscht die `.part`-Reste, lässt die Version auf 0 (der nächste Start versucht es erneut) und meldet `.fehlgeschlagen(grund)` (zusätzlich OSLog, Kategorie `vorabsicherung`). Fehler verhindern das Öffnen nie.

Belegt: `VACUUM INTO` liest über die offene Verbindung – was nur im WAL steht, ist in der Kopie (Test mit absichtlich nur im WAL liegendem Stand; eine einfache Dateikopie der Hauptdatei hätte ihn nicht); Ergebnis ist EINE Datei im Rollback-Modus (kein `-wal`/`-shm`), `integrity_check` ok, FTS-Volltext durchsuchbar, `user_version` 0 (= Stand von 1.2). Voller Datenträger (manuell auf einem 3-MB-Datenträgerabbild nachgestellt): `VACUUM INTO` scheitert sauber mit „database or disk is full“, hinterlässt eine leere/halbe Zieldatei (wird gelöscht), das Original bleibt unversehrt.

### 3.1 Backup-Ziel: `Sicherung.sichere` über `VACUUM INTO` (seit der Zusammenführung)

Das Backup in den gewählten Ordner (`AppModell.sichereJetzt`, Einstellungen „Jetzt sichern“) benutzt dieselbe Technik. Die Signatur bleibt: `Sicherung.sichere(quelle:ziel:gross:vorschau:erfasst:) -> (ok: Bool, meldung: String)`; dazu zwei Parameter mit Standardwert am Ende (`zwischenordner:`, `platz:`), nur für Tests: Aufrufer ändern nichts. Ablauf:

1. `Fundus.db` da, Ziel erreichbar und beschreibbar (wie bisher; sonst „Keine Datenbank gefunden.“ / „Backup-Ziel nicht erreichbar.“).
2. Platzprüfung im Zwischenordner (System-Temp) UND am Ziel: Datenbank + WAL + 10 % + 16 MB (`Vorabsicherung.reicht`, dieselbe Rechnung wie bei der Vorab-Sicherung) – sonst „zu wenig freier Speicherplatz …“, ohne Versuch.
3. `VACUUM INTO` über eine eigene, kurzlebige Zweitverbindung (`Datenbank(pfad:)` ohne Moduswunsch: WAL/DELETE der laufenden App bleiben unberührt) in eine lokale Temp-Datei. Auch was nur im WAL steht ist drin; der Checkpoint vor dem Backup (`await ablage?.checkpoint()` in `sichereJetzt`) ist nicht mehr nötig (harmlos, kann bleiben oder entfallen).
4. Die Temp-Datei wird nach `<Ziel>/Fundus-Sicherung/regelmaessig/Fundus-<Minute>.db.<Kennung>.part` kopiert und umbenannt; `moveItem` scheitert, wenn es den Namen schon gibt: **nie überschrieben**. Derselbe Zeitstempel (er ist minutengenau; „Jetzt sichern“ zweimal in einer Minute) ergibt `-2`, `-3` … (`Paket.eindeutig`). Wochen-Backup: Der ganze Ordner entsteht als `Fundus-<Minute>.<Kennung>.part` (mit `Fundus.db`, `.vorschau`, `.erfasst`) und erscheint erst am Ende unter seinem Namen.
5. Aufbewahrung wie bisher (10 regelmäßige, 8 wöchentliche); `….part` zählen nicht mit, und ein `….part` älter als ein Tag (Rest eines Absturzes) wird beim nächsten Lauf entfernt.
6. Jeder Fehler (Platz, Ordner nicht beschreibbar, Quelle unlesbar, Ziel verschwunden) ergibt `(false, "Backup fehlgeschlagen: …")`; Temp-Datei und `.part` sind danach weg, nichts Halbes bleibt, die App arbeitet weiter, der nächste Versuch beginnt von vorn.

**Warum erst lokal:** Im DELETE-Modus hält `VACUUM INTO` die Quelle für seine ganze Dauer unter einer Lesesperre. Schreibzugriffe der App warten dann höchstens `busy_timeout` (3 s) und scheitern danach (`schreibe` liefert false, die Änderung geht verloren). Direkt auf ein Netzlaufwerk geschrieben, hinge die Sperrzeit an dessen Tempo; lokal dauert sie Sekundenbruchteile (gemessen: 257 MB in 0,35 s mit der sqlite3-Kommandozeile; im Selbsttest 64 MB samt Kopie in 0,11 bis 0,36 s; dabei laufen im DELETE-Modus je nach Lauf 100 bis 1 000 Schreibzugriffe weiter, alle erfolgreich). Im WAL-Modus blockiert der Leser den Schreiber nie (rund 3 400 gleichzeitige Schreibzugriffe). **Grenze:** Ab rund 1 GB Bibliothek kann die Sperre im DELETE-Modus über 3 s dauern; dann gehört die Sicherung in den Ablage-Actor (Schreibzugriffe warten dort in der Warteschlange statt zu scheitern) – `AppModell.sichereJetzt` müsste dafür geändert werden (im Code als `shortcut:` vermerkt).

`AppModell.pruefeSicherung` startet bei einem fälligen Start die regelmäßige und die wöchentliche Sicherung bisher gleichzeitig. Das funktioniert (verschiedene Zielordner, eigene Temp-Dateien mit eigener Kennung), im DELETE-Modus liegen dann aber zwei Lesesperren und zwei lokale Zwischenkopien (je Bibliotheksgröße) parallel. **Empfehlung für die Anbindung: nacheinander ausführen** (eine Task-Kette: erst `sichere(… gross: false)`, danach `sichere(… gross: true)`), nie zwei gleichzeitig. Reste eines beendeten Laufs räumt `Sicherung` selbst auf: `….part` am Ziel und `fundus-sicherung-*.db` im Zwischenordner (System-Temp), jeweils wenn älter als ein Tag (Test `Sicherung/Aufbewahrung`).

Beim Beenden der App nie auf eine Sicherung warten oder eine starten; ihr Fehler darf das Beenden nicht verhindern (`Sicherung.sichere` wirft nie, liefert `(false, Meldung)`).

## 4. UserDefaults

Keine. Dieses Paket hat weder Opt-ins noch Einstellungen.

## 5. Anbindung durch die Oberflächen-Integration

Optional, ändert keine Funktion: Der Nutzer erfährt, dass (oder dass nicht) die Sicherheitskopie angelegt wurde.

`Fundus/App/AppModell.swift`, `oeffne(ort:)`, direkt nach `ablage = neu` (und ein `@Published var vorabHinweis: String?` im Modell, das die Oberfläche als Hinweisleiste/Toast anzeigt):

```swift
switch neu.vorabSicherung {
case .angelegt(let kopie):
    vorabHinweis = "Vor dem ersten Öffnen mit Version 1.3 wurde „\(kopie.lastPathComponent)“ als Sicherheitskopie neben der Datenbank angelegt."
case .fehlgeschlagen(let grund):
    vorabHinweis = "Die Sicherheitskopie vor Version 1.3 konnte nicht angelegt werden (\(grund)). Die Sammlung ist trotzdem geöffnet; der nächste Start versucht es erneut."
case .nichtNoetig, .vorhanden: break
}
```

Einstellungen/Info (optional): die Kopie über `Vorabsicherung.ziel(fuer: ablage.dbURL)` im Finder zeigen oder nach Rückfrage löschen (danach bleibt die Version 13, es entsteht keine neue). Der Nutzer-Rückweg ist manuell: `Fundus.db.vor-1.3` zu `Fundus.db` umbenennen (App beenden, `-wal`/`-shm` neben der alten Datenbank entfernen); 1.3 legt beim nächsten Öffnen wieder eine Vorab-Sicherung an.

Backup: nichts zu tun (Signatur von `Sicherung.sichere` unverändert, Kapitel 3.1).

**Nicht auf dem Haupt-Thread kopieren.** `AppModell.oeffne` ruft `Ablage(dbURL:)` auf dem Haupt-Thread (`AppModell` ist `@MainActor`), und `Ablage.init` führt die Vorab-Sicherung synchron aus: Beim ERSTEN Start mit 1.3 steht die Oberfläche für die Dauer der Kopie (gemessen: 53 ms bei 1000 Karten, 0,6 s bei 10 000, 2,2 s bei 50 000 Karten / 587 MB; danach kostet das Öffnen 2 / 11 / 52 ms). Für übliche Bibliotheken unmerklich, für große nicht. Die Anbindung kann die Kopie vor dem Öffnen abseits des Haupt-Threads anlegen (belegt im Test `Basis/Vorabsicherung: vor dem Öffnen auf einem Hintergrund-Thread …`):

```swift
// vor `Ablage(dbURL:)`, z. B. in `oeffne(ort:)` mit einer Statuszeile „Sicherheitskopie wird angelegt …“
let pfad = db.path
let vorab = await Task.detached { () -> Vorabsicherung.Ergebnis? in
    guard let d = try? Datenbank(pfad: pfad) else { return nil }          // OHNE `journal:`: der Modus der Datei bleibt unberührt
    return Vorabsicherung.pruefe(d, dbURL: URL(fileURLWithPath: pfad))
}.value
let neu = try Ablage(dbURL: db)    // sieht user_version 13 → `neu.vorabSicherung == .nichtNoetig`
// für die Hinweisleiste das Ergebnis von `vorab` auswerten (nicht `neu.vorabSicherung`)
```

Nur die Verbindung benutzen, die in dem Task entstand (`Datenbank` ist nicht nebenläufig). Wer es nicht umbaut, behält das bisherige Verhalten (Kopie beim ersten Öffnen im Haupt-Thread).

## 6. Selbsttests

`Werkzeuge/dev-run.sh --lebensdauer 480 -- -FundusSelbsttest /private/tmp/…/e.json` (Demo-Bibliothek) und `Werkzeuge/dev-run.sh --lebensdauer 480 --bibliothek-kopie <Kopie> -- -FundusSelbsttest …` (Migrationsprobe). Gruppen in `Fundus/Debug/SelbsttestsBasis.swift`, angemeldet in `gruppenLogikBasis()`:

- `Basis/BLOB`: Round-Trip leer, NULL, Nullbytes, alle 256 Byte-Werte, 1 MB, `Data`-Ausschnitt, als Suchwert, neu geöffnete Verbindung, Rollback.
- `Basis/Ablage`: Schema spät/idempotent/selbstheilend/alles-oder-nichts, Kaskade beim Löschen der Karte, `dbOrdner`/`dbURL`, `alleBoardInhalte` = Einzelleser (läuft über die Beispiel-Erweiterung aus Kapitel 2).
- `Basis/Vorabsicherung` (6 Tests): 1.2-Bibliothek → vollständige Kopie samt WAL-Stand; zweites Öffnen/vorhandenes Ziel; neu, leer, schon 13, fremde Nummer, schreibgeschützt → keine Kopie; Fehlerfälle (zu wenig Platz, Ordner nicht beschreibbar, `.part`-Rest) ohne Reste und mit gelingendem Neuversuch; Migrationskopie der echten Bibliothek (Sicherung vollständig, gleiche Zahlen, `integrity_check` ok, kein bestehender Schemateil verändert; in der Demo übersprungen).
- `Basis/Vorabsicherung: vor dem Öffnen auf einem Hintergrund-Thread …`: die Vorab-Sicherung über eine eigene Verbindung in einem `Task.detached`, danach legt `Ablage.init` nichts mehr an (`.nichtNoetig`), Kopie vollständig und unversehrt (Anbindung Kapitel 5).
- Hilfsfunktion für alle Pakete: `Selbsttests.basisTestordner("name") { ordner in … }` legt einen frischen Ordner im Lauf-Ordner an und löscht ihn danach.
- **Zusammenführung** (`Fundus/Debug/SelbsttestsGesamt.swift`, angemeldet in `gruppenLogikBasis()`, die Hygiene-Prüfung am Ende von `gruppenLogikZ()`):
  - `Sicherung/Konsistenz` (WAL und DELETE): Die Ablage schreibt ohne Pause weiter, während das Backup läuft; jeder Schreibzugriff meldet true, nach dem Lauf ist jeder festgeschrieben (eine zweite Verbindung zählt nach), die Kopie ist ein ganzer Stand (zwei Probetabellen mit immer gleicher Zeilenzahl, `integrity_check` ok, gleiche Kernzahlen, 64 MB Nutzlast vollständig), Einzeldatei ohne Nebendateien, Zwischenordner leer.
  - `Sicherung/Aufbau`: Stand, der NUR im WAL steht, ist in der Kopie (ohne Checkpoint); Kopie im Rollback-Modus; Hauptdatei, WAL und Modus der Bibliothek unverändert; Wochen-Backup mit `.vorschau`/`.erfasst`; gleiche Minute ergibt `-2` und überschreibt nichts (belegt für diese und die nächste Minute, damit der Test nicht vom Minutenwechsel abhängt).
  - `Sicherung/Aufbewahrung`: 10 und 8 bleiben, frischer Zwischenstand bleibt und zählt nicht mit, veralteter wird entfernt; im Zwischenordner (System-Temp) verschwindet ein altes `fundus-sicherung-*.db`, ein frisches und fremde Dateien bleiben.
  - `Sicherung/Fehler`: Zielordner schreibgeschützt, Unterordner nicht anlegbar, Backup-Ziel schreibgeschützt, zu wenig Platz (Zwischenordner / Ziel, eingespeist), Quelle unlesbar oder fehlend: jeweils `ok == false` mit sprechender Meldung, keine Reste, Bibliothek unversehrt; danach gelingt der nächste Versuch.
  - `Journal/Testmodus`: Test-Bibliotheken entstehen im Modus des Laufs; eine Zweitverbindung lässt ihn unberührt.
  - `Datenbank/Transaktion` (WAL und DELETE): COMMIT wartet auf einen fremden Leser (`commitGeduld`) und rollt danach zurück; ein fremder Schreiber hält `BEGIN` auf, `arbeit` läuft dann nicht; ein Fehler (auch in `exec`, auch verschachtelt) rollt alles zurück; nie bleibt eine Transaktion offen.
  - `Schreibfehler/Schleifen`: Bei dauerhaft scheiternden Schreibzugriffen (Schreibschutz) enden „Alles löschen“ der Bedeutungssuche und der Tags sowie die Hintergrundpflege nach Sekunden statt in einer Endlosschleife; die Ablage meldet `false`, verliert nichts, danach läuft wieder alles.
  - `Undo/Löschen` (WAL und DELETE): `ersetzeInhalt` bringt gelöschte Karten mit Hinzufüge- und Dateidatum und abgelehnten Tag-Vorschlägen zurück (auch beim zweiten Mal); eine neue Karte mit wiederverwendeter ID erbt nichts.
  - `Testhygiene` (zuletzt): keine neue `.plist` mit „fundus“ oder „selbsttest“ im Namen in `~/Library/Preferences`; ausgenommen die eigene Datei der App (`<Bundle-ID>.plist`), die beim ersten Lauf unter einer neuen Dev-ID mitten im Lauf entsteht.

**Journal-Modus der Tests.** `Selbsttests.testAblage(url)` öffnet die Test-Bibliothek im Modus des Laufs (`Selbsttests.testJournal`): WAL, oder DELETE, wenn `FUNDUS_TEST_JOURNAL=delete` in der Umgebung von `Werkzeuge/dev-run.sh` steht (`FUNDUS_TEST_JOURNAL=delete Werkzeuge/dev-run.sh --lebensdauer 480 -- -FundusSelbsttest …` fährt die ganze Suite im DELETE-Modus; der Wert kommt in der App an, weil `dev-run.sh` das Programm mit der geerbten Umgebung startet). `testAblage` merkt sich den Modus, in dem die Datei danach WIRKLICH steht (Dateikopf 2/2 oder 1/1). `registriereBeideModi(name) { … }` meldet einen Test, der über `testAblage` arbeitet, zusätzlich als „… [DELETE]“ an und prüft, dass seine Bibliotheken wirklich im gemeinten Modus standen. Angemeldet sind 16 solche Zwillinge (`Basis/Ablage`, `Sammlungen/Ablage|Vorlagen|Bibliothek`, `Aktivitaet/Abfragen`, `Praesentation/Ablage`, `Semantik/Speicher|Pflege|Suche|Selbstheilung|Migration`, `Tags/Folgefehler|Speicher|Pflege (Text)|Übernehmen und Verwerfen`, `Bildanalyse/Migration`); die Lastläufe (10 000 und 20 000 Karten) laufen nur im Modus des Laufs. Wer eine Bibliothek braucht, deren WAL den Stand hält (Nachbau einer 1.2-Bibliothek in `Basis/Vorabsicherung`), nennt `journal: .wal` ausdrücklich.

**Einstellungen in Tests.** `UserDefaults(suiteName:)` mit einem bloßen Namen hinterlässt je Aufruf eine leere `.plist` in `~/Library/Preferences` (cfprefsd legt sie auch nach `removePersistentDomain` an). Alle Tests benutzen darum einen **absoluten Pfad im Testordner** als Suite-Namen (Vorbild: `Selbsttests.semantikMitEinstellungen(an:in:_:)`); die Plist verschwindet mit dem Ordner, und der Test `Testhygiene` am Ende des Laufs schlägt an, wenn es eine neue Datei gibt. Nie `UserDefaults.standard` beschreiben (Opt-ins bleiben aus).

## 7. Bekannte Grenzen

- Die Vorab-Sicherung entsteht nur beim ersten Öffnen mit 1.3 (Version 0); wer 1.2 danach weiter benutzt (Version bleibt 13), bekommt keine zweite Kopie. Gibt es `Fundus.db.vor-1.3` schon, wird nichts geschrieben.
- Sie wird nicht automatisch gelöscht und liegt (gewollt) im Bibliotheksordner, wandert also mit der Sammlung (Nextcloud synchronisiert sie als normale Datei, Größe = Datenbank).
- Voller Datenträger ist von Hand auf einem kleinen Datenträgerabbild geprüft, nicht automatisiert (braucht ein kleines Volume); automatisiert sind Platzvorprüfung und „Ordner nicht beschreibbar“.
- `stelleSchemaSicher` erkennt nur „Leittabelle vorhanden“ (Spaltenerweiterungen siehe Kapitel 2).
- `Sicherung.sichere` (Backup-Ziel) arbeitet seit der Zusammenführung über `VACUUM INTO` (Kapitel 3.1). Grenze: Im DELETE-Modus hält die Sicherung die Quelle für die Dauer des lokalen Schreibens unter Lesesperre (Schreibzugriffe der App warten bis 3 s); ab rund 1 GB Bibliothek wäre sie im Ablage-Actor auszuführen. Nicht geprüft: ein echtes Netzlaufwerk als Ziel (nachgestellt über einen lokalen Ordner).
- Transaktionen (`inTransaktion`, Kapitel 2.1): Im DELETE-Modus kann ein COMMIT hinter einem langen Leser (Sicherung, Spotlight-Abgleich) bis `commitGeduld` (20 s) warten, der Ablage-Actor ist dann in dieser Zeit belegt; danach wird zurückgerollt und der Aufrufer erfährt `false`. Im WAL-Modus (Standard) tritt das nicht auf.
- Der Undo-Merker (Kapitel 2.1) ist nur im Speicher: Nach einem Neustart oder nach mehr als 2000 gelöschten Karten kommen Zeiten und abgelehnte Tag-Vorschläge einer per Undo zurückgeholten Karte nicht mehr mit (die Karte selbst schon).
- Nicht geprüft: macOS 14 und 15 sowie Intel (gebaut und getestet wurde nur auf Apple Silicon unter macOS 27).

## 8. Hinweise für Folgepakete

- **Sync-Schutz** (`Ablage.init(dbURL:journal:nurLesen:)`): Die Vorab-Sicherung ruft sich über `PRAGMA query_only` selbst ab, wenn `Datenbank.init(nurLesen:)` es vor dem Ablage-Init setzt. Bei `immutable=1` OHNE `query_only` den Aufruf überspringen (`vorabSicherung = .nichtNoetig`), sonst würde eine Datei neben die schreibgeschützte Bibliothek geschrieben. `dbOrdner` ist der Ort für die Sperrdatei; `Fundus.db.vor-1.3` und `….part` treffen keines der Konflikt-Namensmuster der Recherche (alle verankert auf `Fundus (conflicted copy …).db` usw.), sind also keine Fehlalarme.
- **Tags**: `Wert.blob` der Recherche heißt hier `Wert.daten`.
- **Paket-Export, Backup, HTML-Export, Sync-Scan** (alles, was künftig den Bibliotheksordner durchsucht oder mitkopiert): `Fundus.db.vor-1.3` bewusst ein- oder ausschließen – sie ist so groß wie die Datenbank.
- **Tests mit Bibliothek:** über `Selbsttests.testAblage(url)` öffnen (Modus des Laufs, siehe Kapitel 6), Zweitverbindungen weiter mit `Datenbank(pfad:)` ohne `journal:`; Einstellungs-Suiten nur mit absolutem Pfad im Testordner. Neue Tests ohne Last können mit `registriereBeideModi` zusätzlich im DELETE-Modus laufen.
- **Alle**: neue Tabellen nur über `stelleSchemaSicher` in einer eigenen `Ablage+<Thema>.swift`; keine Änderungen in `Ablage.swift` außer dem, was das Thema zwingend braucht. Der Name `ordner` ist in `Ablage` schon vergeben (Leser der Mappen) – für den Bibliotheksordner `dbOrdner` nehmen. Testhilfe für alle: `Selbsttests.basisTestordner` (eigene Hilfen mit Themenpräfix benennen, `Selbsttests` ist der gemeinsame Namensraum aller Stränge).
