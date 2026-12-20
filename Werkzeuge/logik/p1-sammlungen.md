# Paket 1 – Smarte Sammlungen, Versionserkennung, Aktivität

Reine Logik und SQL für 1.3, ohne Oberfläche, ohne Netz, ohne UserDefaults. Alles Folgende ist gebaut und getestet (Selbsttests `Sammlungen/…`, `Versionen/…`, `Aktivitaet/…`; Debug und Release grün, Migrationsprobe mit der Kopie der echten Bibliothek grün). Bestehendes Verhalten ist unverändert: Es wurde keine vorhandene Datei geändert, nur den Hook `Fundus/Debug/SelbsttestsLogikX.swift` füllt dieses Paket (drei Zeilen).

| Datei | Inhalt |
|---|---|
| `Fundus/Logik/Sammlungen/SammlungAbfrage.swift` | Abfragemodell: `SammlungAbfrage`, `SammlungBedingung`, `Sammlung`, `SammlungVorlage`, `SammlungJSON` (Codable, versioniert, tolerant) |
| `Fundus/Logik/Sammlungen/SammlungAuswertung.swift` | `SammlungKarte`, `SammlungSortierung`, `Sammlungen` (gemeinsame Textfunktionen), `SammlungPruefer`, `SammlungAbfrage.filtere/passt` (Swift-Auswertung) |
| `Fundus/Logik/Sammlungen/SammlungSQL.swift` | `SammlungSQL.wo/sortierung`: dieselbe Abfrage als SQL (reine Funktion) |
| `Fundus/Logik/Sammlungen/SammlungVorlagen.swift` | die sieben mitgelieferten Sammlungen (nicht gespeichert) |
| `Fundus/Speicher/Ablage+Sammlungen.swift` | Tabelle `sammlung`, CRUD, Auswertung über die ganze Bibliothek, SQL-Funktionen der Verbindung |
| `Fundus/Logik/Versionen/VersionenErkennung.swift` | `Versionen.gruppiere`, `Versionen.zerlege`, `VersionsKarte`, `Versionsgruppe` |
| `Fundus/Logik/Aktivitaet/Aktivitaet.swift` | `Aktivitaet` (sechs Abfragen als `SammlungVorlage`, Kalender, `zeitleiste`) |
| `Fundus/Debug/SelbsttestsSammlungen.swift`, `…Versionen.swift`, `…Aktivitaet.swift` | Tests, angemeldet in `gruppenLogikX()` |

## 1. Smarte Sammlungen

Eine Sammlung ist eine gespeicherte Abfrage über ALLE Leinwände („Tag kunde UND nicht in einer Mappe UND länger als ein Jahr unberührt“). Das Ergebnis ist immer eine Liste von Karten.

### 1.1 Speicher

```sql
CREATE TABLE IF NOT EXISTS sammlung(
  id INTEGER PRIMARY KEY, name TEXT NOT NULL, symbol TEXT NOT NULL DEFAULT '',      -- symbol = SF-Symbol-Name, leer = keins
  abfrage TEXT NOT NULL,                                                              -- JSON, siehe unten
  reihenfolge INTEGER NOT NULL DEFAULT 0, erstellt REAL NOT NULL DEFAULT 0)
```

- Rein additiv, über `stelleSchemaSicher` (Paket 0) beim ersten Aufruf einer Methode des Themas angelegt, nicht beim Öffnen. Keine Fremdschlüssel, keine Trigger, keine Views, keine Indizes mit eigenen Funktionen: Version 1.2 öffnet die Datei unverändert weiter und ignoriert die Tabelle (Test „Sammlungen/Ablage“: Das gespeicherte Schema nennt keine eigene Funktion, `user_version` bleibt, `integrity_check` ist ok, und die Tabelle lässt sich über eine Verbindung OHNE unsere Funktionen lesen).
- Die SQL-Funktionen `fundus_falte(text)` und `fundus_tags(text)` (siehe 1.4) leben nur an der Verbindung, nie im Schema.
- **Entscheidung Paket-Manifest: Sammlungen gehören NICHT hinein.** `Paket.exportiere` arbeitet je Leinwand; eine Sammlung gehört der ganzen Bibliothek, und ihre Bedingungen nennen IDs (Leinwand, Mappe, Bereich), die in einer anderen Bibliothek nichts bedeuten.
- **Datensicherung: enthalten, ohne Zutun.** `Sicherung.sichere` sichert seit der Zusammenführung per `VACUUM INTO` (ein ganzer Stand, auch ohne vorherigen Checkpoint; siehe `p0-basis.md` Kapitel 3.1), die Tabelle `sammlung` steckt also in jedem Backup (Test „Sammlungen/Ablage“ prüft es an einer Kopie mit `Sicherung.sichere`). (`Fundus.db.vor-1.3` dagegen ist der Stand VOR 1.3 und enthält die Tabelle nicht.)

### 1.2 Abfrage als JSON (`SammlungAbfrage.json`, Spalte `abfrage`)

```json
{"bedingungen":[{"art":"tag","text":"kunde"},{"art":"mappe","nicht":true},{"art":"aktivitaet","modus":"vor","zahl":365}],"kombinator":"alle","version":1}
```

`kombinator` = `alle` (UND) oder `eine` (ODER). Leere Liste: `alle` trifft jede Karte, `eine` keine. `nicht: true` kehrt eine Bedingung um (fehlt = false). Schlüssel sortiert, kompakt.

| `art` | Felder | trifft |
|---|---|---|
| `kategorie` | `werte` ["pdf","bild","vektor","indesign","idml","text","office","sonstiges","ordnerExtern","weblink"] | eine der `Kategorie.rawValue` (genau, wie gespeichert) |
| `endung` | `werte` ["pdf","jpg"] | eine der Endungen (ohne Punkt, Groß-/Kleinschreibung egal) |
| `name` | `text` | Name enthält den Text (wörtlich, ohne Platzhalter; leer = trifft jede Karte) |
| `tag` | `text` | hat genau dieses Schlagwort (nur das ERSTE Wort von `text` zählt; leer = trifft nie) |
| `tagsVorhanden` | – | hat mindestens ein Schlagwort („keine Tags“ = mit `nicht`) |
| `kommentarVorhanden` | – | Kommentar enthält mehr als Leerraum |
| `lesezeichenVorhanden` | – | technisches Datei-Lesezeichen (Security-Scoped Bookmark) gespeichert |
| `farbe` | `modus` `irgendeine` / `palette` (+`zahl`) / `hex` (+`text`) | eigene Farbe (Hex oder Palettenindex ≠ 0) / dieser Palettenindex (`Eintrag.farbe`) / dieser Hex-Wert (ohne `#`, ohne Groß-/Kleinschreibung) |
| `defekt` | – | Zustand `defekt` (Datei fehlt) |
| `geaendert`, `hinzugefuegt`, `aktivitaet` | `modus` `innerhalb` / `vor` (+`zahl` Tage) / `unbekannt` | Änderungsdatum der Datei / Hinzufüge-Datum / das jüngere von beiden: `innerhalb`: Datum ≥ jetzt − N Tage; `vor`: Datum < jetzt − N Tage; `unbekannt`: Datum 0 |
| `leinwand` | `zahl` | Karte liegt auf dieser Leinwand (`board.id`) |
| `mappe` | `zahl` (fehlt = irgendeine) | Karte liegt in dieser/irgendeiner Mappe (`ordner_id`) |
| `bereich` | `zahl` (fehlt = irgendeiner) | Mitte der Karte liegt im Rahmen (`rahmen.id`) bzw. in irgendeinem Rahmen derselben Leinwand (Rand eingeschlossen) |

**Tolerant gegen Fremdes:** unbekannte Felder werden ignoriert, fehlende bekommen Vorgaben; eine Bedingung, die diese Version nicht lesen kann (unbekannte `art`, fehlende oder falsch getypte Angabe), wird `.unbekannt(Rohwert)`: sie trifft NIE (auch nicht negiert) und bleibt beim erneuten Speichern wörtlich erhalten. Unlesbarer Kopf (Müll, kein Objekt, `kombinator: 5`) → `SammlungAbfrage.aus(json:)` = nil; `Ablage.sammlungen()` liefert so eine Zeile als `SammlungAbfrage.trifftNie` und lässt die Zeile unverändert, bis jemand die Abfrage ersetzt. `version` bleibt, wie gelesen.

**Stillgelegte Ziele (`art~geloescht`).** IDs von Leinwand, Mappe und Bereich werden nach dem Löschen NEU vergeben (`INTEGER PRIMARY KEY` ohne AUTOINCREMENT; das Schema darf nur wachsen, damit 1.2 die Datei weiter öffnet). Eine gespeicherte Bedingung mit einer ID, die gerade neu vergeben wird, meinte darum zwingend das gelöschte Ziel und hätte sonst plötzlich ein fremdes getroffen. `Ablage` legt sie deshalb beim Neuanlegen von Leinwand, Mappe, Bereich und beim Duplizieren still (`Sammlungen.legeNeuVergebeneZieleStill`, einmal je Neuvergabe, nur wenn die Tabelle `sammlung` existiert): `art` wird zu `leinwand~geloescht`, `mappe~geloescht` oder `bereich~geloescht` (alles andere bleibt), die Bedingung ist dann eine `.unbekannt`-Bedingung (trifft nie, auch nicht mit `nicht`, bleibt beim Speichern erhalten). Ein Undo, das ein gelöschtes Ziel mit seiner alten ID zurückholt, ändert nichts daran, solange die ID nicht inzwischen neu vergeben wurde (dann treffen die Bedingungen wieder).

### 1.3 Auswertung: ein Ergebnis, zwei Wege

Dieselbe Abfrage wird in SQL (Ablage, ganze Bibliothek) und als reine Swift-Funktion (Leinwand, Tests) ausgewertet; der Selbsttest „Sammlungen/Auswertung“ vergleicht beide mit zufälligen Daten (400 Karten, drei Leinwände, Bereiche, Umlaute, NFC/NFD, `%`/`_`, NULL, Nullbytes, Grenzwerte) für jede Einzelbedingung (±`nicht`) und 800 Zufallsabfragen.

- SQL: `SammlungSQL.wo(abfrage, jetzt:)` → `(sql, werte)` für `SELECT … FROM eintrag e WHERE <sql>`; nur gebundene Parameter, jedes Teilstück 0/1 (nie NULL, `COALESCE`/`IS`), kein `LIKE`, kein `'now'`: Schwellen rechnet Swift aus dem übergebenen `jetzt` (24-Stunden-Tage) und bindet sie. Sehr viele Bedingungen (mehr als etwa 1000) scheitern nicht an der Ausdruckstiefe von SQLite: `wo` verbindet in Gruppen zu höchstens 50 und halbiert rekursiv; die Werte behalten ihre Reihenfolge (getestet bis 5000 Bedingungen, SQL = Swift). Zahlen für Tage werden auf den Bereich 0 bis `Int.max` begrenzt, `Sammlungen.schwelle` rechnet ohne Überlauf (Test `Sammlungen/Zeitgrenzen`).
- Swift: `SammlungAbfrage.passt(_:jetzt:)`, `filtere(_ karten: [SammlungKarte], jetzt:)` (bereitet die Abfrage einmal vor) und für die Leinwand `filtere(_ eintraege: [Eintrag], boardID:, zeiten:, rahmen:, jetzt:) -> [Eintrag]`.
- `SammlungKarte` ist das Eingabeformat beider Wege. `Eintrag` trägt `erstellt`/`datei_geaendert`/Leinwand nicht: Auf dem Datenbankweg kommt alles aus SQL, auf dem Leinwandweg reicht der Aufrufer `zeiten: await ablage.sammlungZeiten(board:)` und `rahmen:` (die Bereiche der Leinwand) nach. Fehlen sie, gelten Zeitbedingungen als „unbekannt“ und keine Karte liegt in einem Bereich.

### 1.4 Text: warum eigene SQL-Funktionen

SQLite kann `lower()`/`LIKE` nur für ASCII, und macOS speichert Dateinamen oft zerlegt (NFD). Darum falten beide Wege mit derselben Swift-Funktion `Sammlungen.falte` (Unicode-Normalform C, dann Kleinschreibung; reines ASCII geht über einen schnellen Weg), im SQL als `fundus_falte(text)` und `fundus_tags(text)` (Schlagwörter als gefaltete Kette „ a b c “, Trenner wie `Eintrag.zerlegeTags`: Leerzeichen , Zeilenumbruch Tab #). „Enthält“ = `instr` auf den UTF-8-Bytes mit gebundenem Parameter. `Sammlungen.registriereFunktionen(db:)` legt die Funktionen an der Verbindung an (`SQLITE_DETERMINISTIC`, Mehrfachaufruf unschädlich); jede `Ablage`-Methode des Themas ruft es über `schemaSammlungen()`. **Wer `SammlungSQL.wo` auf einer EIGENEN Verbindung nutzt (z. B. Selbsttests, ein Hintergrund-Leser), muss `Sammlungen.registriereFunktionen(db:)` dort selbst rufen**, sonst scheitert die Abfrage mit „no such function“ und `lies` liefert `[]`.

### 1.5 API (alles in `actor Ablage`, von außen `await`)

```swift
func sammlungen() -> [Sammlung]                                              // in Reihenfolge der Seitenleiste
@discardableResult func legeSammlungAn(name:symbol:abfrage:jetzt:) -> Sammlung?   // ans Ende; Name nur Leerraum → nil
@discardableResult func aendereSammlung(_ id: Int, name: String? = nil, symbol: String? = nil, abfrage: SammlungAbfrage? = nil) -> Bool  // nil = unverändert; leerer Name/unbekannte ID → false
func loescheSammlung(_ id: Int)
func ordneSammlungen(_ ids: [Int])                                           // genannte zuerst, Unbekanntes/Doppeltes übergangen, Rest behält Reihenfolge; eine Transaktion
func sammlungIDs(_ abfrage:, sortierung: = .id, limit: = nil, jetzt: = Date()) -> [Int]
func sammlungKarten(_ abfrage:, sortierung: = .id, limit: = nil, jetzt: = Date()) -> [SammlungKarte]   // samt Leinwandname, Zeiten, Bereichen
func sammlungAnzahl(_ abfrage:, jetzt: = Date()) -> Int
func sammlungAnzahlen(jetzt: = Date()) -> [Int: Int]                         // Treffer je gespeicherter Sammlung (Seitenleiste)
func sammlungZeiten(board: Int) -> [Int: SammlungZeiten]                     // Karten-ID → (erstellt, dateiGeaendert) für den Leinwandfilter
```

`SammlungSortierung`: `.id`, `.hinzugefuegtNeuZuerst`, `.geaendertNeuZuerst`, `.aeltesteAktivitaetZuerst` (Unbekanntes = 0 immer zuletzt, Gleichstand nach `id`; SQL und Swift gleich: `sortiere(_:)`).

### 1.6 Mitgelieferte Sammlungen (`SammlungVorlagen.alle`, NICHT gespeichert)

Sieben `SammlungVorlage` (`schluessel`, `name`, `symbol`, `abfrage`, `sortierung`): `lesezeichen` („Lesezeichen“ = Karten der Art `weblink`, die Lesezeichen im Sinn des Browsers), `zuletztHinzugefuegt` („Neu hinzugefügt“, 30 Tage), `ohneTags` („Ohne Schlagworte“), `bilder`, `pdfs`, `fehlendeDateien`, `unberuehrt(tage:)` („Lange unberührt“, Standard 365, bei anderem Wert „Länger als N Tage unberührt“). Wer eine als eigene Sammlung möchte: `legeSammlungAn(name: v.name, symbol: v.symbol, abfrage: v.abfrage)`. Die Sortierung der Vorlage gehört zur Anzeige, nicht zur Abfrage; gespeicherte Sammlungen haben keine.

## 2. Versionserkennung

Reine Funktion über Namen: gruppiert Karten, die vermutlich Fassungen derselben Datei sind. Rechnet nichts über Dateiinhalte, liest keine Datei.

```swift
Versionen.gruppiere(_ karten: [VersionsKarte]) -> [Versionsgruppe]
VersionsKarte(id:name:endung:geaendert:groesse:pfad:)   // oder VersionsKarte(sammlungKarte); name MIT Endung, endung ohne Punkt, geaendert: Date? (nil = unbekannt)
struct Versionsgruppe { wurzel, familie, mitglieder: [VersionsMitglied], nurDatum: Bool; var aktuell; var veraltet }
struct VersionsMitglied { id, marken: [String], begruendung: String }   // z. B. „Marke „v2“ → Version 2“, „keine Versionsmarke (Ausgangsdatei)“
Versionen.zerlege(name:endung:) -> Zerlegung     // wurzel, schluessel, marken (Einzelfall, auch für die Anzeige)
Versionen.familie(endung:) -> String             // jpg = jpeg = jpe, tif = tiff, htm = html, doc = docx, xls = xlsx, ppt = pptx, md = markdown, yml = yaml, heif = heic
```

**Marken am Namensende** (auch gestapelt, höchstens 6; Trenner Leerzeichen _ - . – —; Marke nur an einer Wortgrenze, nie so, dass die Wurzel leer wird; auch in `(…)` oder `[…]`): `v2`, `V02`, `v1.10`, „Version 3“, `final`/`endgültig`/`endgueltig` (auch mit Zahl: `final2`), `neu`/`new`, `alt`/`old`/`Entwurf`/`draft`, `Korrektur`/`korrigiert`/`überarbeitet` (auch mit Zahl), `Kopie`/`copy` (auch mit Zahl), `(2)`, „Kopie von …“ und „Copy of …“ am Anfang, Datum (`2024-03-01`, `2024_03_01`, `2024.03.01`, `20240301`, `01.03.2024`, `01.03.24`, auch mit „Stand“/„vom“; gültig 1990–2100). **Keine Marken:** nackte Zahlen („Seite 2“, „Plakat 2024“, „Scan_001“), Formate („Flyer A5“), Farben, dreiteilige Versionen (`v1.2.3`), Wörter, die nicht am Ende stehen („Final Fantasy“), ein Name, der nur aus einer Marke besteht.

**Gruppe** = gleiche Wurzel (Marken entfernt, Trenner zusammengefasst, NFC, klein) UND gleiche Dateityp-Familie (nicht `Kategorie`: INDD ≠ IDML, PNG ≠ JPG), mindestens zwei Karten, die sich in ihren Marken unterscheiden, Wurzel mindestens 2 Zeichen, `endung` nicht leer (Web-Links, Ordner nehmen nicht teil), dieselbe Datei (gleicher nichtleerer `pfad`) zählt einmal. Grundsatz: lieber eine Gruppe zu wenig als eine falsche.

**Reihenfolge in der Gruppe** (aktuelle Fassung zuerst; das erste Mitglied ist `aktuell`, der Rest `veraltet`): Endfassung (final2 > final > keine) → Versionsnummer (Zahl, nicht Text; ohne Marke zählt die Datei wie `v1`) → neu/alt/Korrektur → Datum in der Marke → Änderungsdatum der Datei (jüngere zuerst, unbekanntes zuletzt) → Kopiernummer (das Original vor seinen Kopien) → Größe (größere zuerst) → ID. Eine Kopie gilt nicht von sich aus als neuer, das entscheidet das Änderungsdatum. **Gruppen** sind nach dem Änderungsdatum ihrer aktuellen Fassung geordnet (jüngste zuerst, unbekanntes zuletzt), dann nach Wurzel.

**Datumsreihen:** Dateien, die sich nur durch ein Datum unterscheiden („Protokoll 2024-03-01“, „… 2024-04-01“), bilden laut Vorgabe eine Gruppe, werden aber mit `nurDatum = true` gekennzeichnet (kann auch eine Serie verschiedener Dokumente sein); die Oberfläche kann solche Gruppen weglassen oder anders darstellen. Eine Ausgangsdatei plus ein datierter Stand ist keine reine Datumsreihe.

## 3. Aktivität

Aus vorhandenen Feldern, ohne neue Verfolgung (es gibt bewusst kein „zuletzt geöffnet“). „Hinzugefügt“ = `eintrag.erstellt`, „Geändert“ = `eintrag.datei_geaendert` (siehe Grenzen).

```swift
Aktivitaet.zuletztGeaendert(tage: 30)            // → SammlungVorlage, sortiert geaendertNeuZuerst
Aktivitaet.zuletztHinzugefuegt(tage: 30)         // hinzugefuegtNeuZuerst
Aktivitaet.langeUnberuehrt(tage: 365)            // Schwelle einstellbar; aeltesteAktivitaetZuerst; Aktivität = jüngeres von geändert/hinzugefügt
Aktivitaet.ohneMappeOderBereich()                // nicht in einer Mappe UND nicht in einem Bereich
Aktivitaet.ohneTags()  ·  Aktivitaet.fehlendeDateien()
Aktivitaet.unberuehrtTage                        // 365, Vorgabe (kein UserDefaults im Logikteil)
Aktivitaet.kalender(zeitzone:) -> Calendar       // gregorianisch, Locale de_DE, Woche beginnt Montag, minimumDaysInFirstWeek 4
Aktivitaet.zeitleiste(_ liste: [T], datum: (T) -> Date?, jetzt: Date, kalender: Calendar = Aktivitaet.kalender(), monate: Int = 12) -> [AktivitaetsAbschnitt<T>]
```

Jede Abfrage ist eine `SammlungVorlage`; ausgewertet wird sie wie eine Sammlung: `await ablage.sammlungKarten(v.abfrage, sortierung: v.sortierung, limit: n)` (Schlüssel `aktivitaet.*`). Die Zeitleiste ordnet Einträge (z. B. die `SammlungKarte`n mit `datum: { $0.hinzugefuegtAm }` oder `{ $0.geaendertAm }`) in Abschnitte `AktivitaetsAbschnitt { art, titel, eintraege, anzahl }`:

**Tagesbeginn über `Calendar.dateInterval(of:for:)`.** `zeitleiste` bestimmt „Gestern“, „Diese/Letzte Woche“ und die Monatsanfänge über Kalenderintervalle statt über Mitternachts-Arithmetik; das trägt auch Zeitzonen, deren Tag am Umstellungstag NICHT um 00:00 beginnt (São Paulo bis 2018, Havanna: Sommerzeit-Beginn um 00:00 → 01:00; Test `Aktivitaet/Zeitleiste`, auch der Montag danach).

`Heute`, `Gestern`, `Diese Woche` (ab Montag), `Letzte Woche`, `Dieser Monat`, dann je ein Abschnitt „<Monat Jahr>“ (z. B. „März 2026“) für die letzten `monate` Monate vor dem laufenden, `Älter`, zuletzt `Ohne Datum` (Datum nil). Jeder Eintrag steht in genau einem Abschnitt, der erste passende in dieser Reihenfolge gewinnt (Woche über den Monatswechsel: „Diese Woche“ vor „Dieser Monat“). Leere Abschnitte fehlen. Zukunft zählt zu „Heute“. Innerhalb eines Abschnitts: jüngster zuerst, gleiche Zeit in Eingabereihenfolge. Tage und Wochen rechnet der Kalender (Sommerzeit, Zeitzone), nie als feste 24 Stunden; `jetzt` und der Kalender werden übergeben, nichts liest die Uhr. Getestet: Berlin 29.03.2026 (23 Stunden) und 25.10.2026 (25 Stunden), Montag 00:00:00 und Sonntag 23:59:59, Woche über den Jahreswechsel, Woche über den Monatswechsel, Zeitzonen (Berlin/Los Angeles), eine Zeitzone mit Umstellung um Mitternacht (São Paulo 2018), `monate` 0/1/12.

## 4. Threading

- Alles mit Datenbank läuft im Actor `Ablage` (seriell): `let x = await ablage.sammlungKarten(…)`. Nie `db` herausgeben. `Sammlungen.ids/anzahl/karten(db:…)` (statisch, Datenbankebene) nur innerhalb von `extension Ablage` oder auf einer EIGENEN Verbindung nach `Sammlungen.registriereFunktionen(db:)`.
- Die reinen Teile (`SammlungSQL`, `SammlungPruefer`, `filtere`, `Versionen.*`, `Aktivitaet.zeitleiste`, alle Modelltypen: `Sendable`) sind nicht isoliert und von jedem Thread aus nutzbar. `Versionen.gruppiere` und große `filtere`-Läufe gehören NICHT in den Actor und nicht auf den Hauptthread, wenn die Bibliothek groß ist: Karten per `await` holen, dann `Task.detached { … }`.
- `sammlungKarten(SammlungAbfrage())` lädt die ganze Bibliothek (Debug, erster Lauf: 38 ms für 20 000 Karten) in EINEM Actor-Aufruf; für sehr große Bibliotheken `limit` nutzen.

## 5. UserDefaults

Die Logik liest und schreibt keine. Vorschlag für die Oberfläche (noch nicht angelegt): `aktivitaetUnberuehrtTage` (Int, Vorgabe 365) → `Aktivitaet.langeUnberuehrt(tage:)` und `SammlungVorlagen.unberuehrt(tage:)`. Es gibt keine Opt-in-Funktion in diesem Paket; nichts ist standardmäßig an oder aus. Tests nutzen nur Funktionsparameter.

## 6. Anbindung durch die Oberflächen-Integration

1. **Seitenleiste „Sammlungen“:** `await ablage.sammlungen()` und `sammlungAnzahlen()` (nach jedem Speichern/Hinzufügen/Löschen von Karten neu holen; die Zähler sind Abfragen, keine Zwischenspeicher). Darunter `SammlungVorlagen.alle` als Vorschläge („Als Sammlung anlegen“ → `legeSammlungAn`). Löschen mit Rückfrage (`loescheSammlung` ist endgültig). Umordnen per Ziehen → `ordneSammlungen(ids)`.
2. **Ergebnis anzeigen:** `await ablage.sammlungKarten(s.abfrage, sortierung: …)` → Liste/Raster mit `SammlungKarte` (`leinwand`, `boardID`, `name`, `endung`, `tags` …; Vorschaubilder holt die Oberfläche wie bisher über `id`). Klick = Leinwand `boardID` öffnen und Karte `id` auswählen. Karten anderer Leinwände sind nicht geladen, darum zeigt die Ergebnisliste `SammlungKarte`, nicht `Eintrag`.
3. **Filter auf der geöffneten Leinwand:** `abfrage.filtere(modell.eintraege, boardID: modell.aktivBoard, zeiten: await ablage.sammlungZeiten(board: modell.aktivBoard), rahmen: modell.rahmenListe)`; die Zeiten beim Öffnen der Leinwand und nach dem Hinzufügen neu holen.
4. **Editor einer Sammlung:** Zeilen je `SammlungBedingung` (Art-Auswahl, `nicht`-Schalter), Kombinator „alle/eine“; unbekannte Bedingungen (`.unbekannt`) als graue Zeile „Von einer neueren Version“ unverändert durchreichen, nicht löschen. Speichern: `aendereSammlung(id, abfrage:)`.
5. **Aktivität:** Abschnitte aus `Aktivitaet.zeitleiste(karten, datum: { $0.hinzugefuegtAm }, jetzt: Date())` (oder `geaendertAm`); „Länger unberührt“ mit dem Wert aus `aktivitaetUnberuehrtTage`; „Ohne Mappe oder Bereich“, „Ohne Tags“, „Fehlende Dateien“ als `Aktivitaet.…()` über `sammlungKarten`.
6. **Versionen:** `let alle = await ablage.sammlungKarten(SammlungAbfrage())`, dann abseits des Actors `Versionen.gruppiere(alle.map(VersionsKarte.init))`; Anzeige mit `aktuell` hervorgehoben, `veraltet` darunter, `begruendung` als Tooltip; `nurDatum`-Gruppen optional ausblenden. Karten über ein Wörterbuch `id → SammlungKarte` auflösen. Nie automatisch löschen: „veraltet“ ist eine Vermutung aus dem Namen.
7. Nach dem Löschen einer Leinwand, Mappe oder eines Bereichs bleiben gespeicherte Bedingungen mit deren ID bestehen und treffen dann nichts (kein Absturz). Wird die ID später neu vergeben (neue Leinwand, Mappe, Bereich), legt `Ablage` die alte Bedingung still: sie heißt dann `leinwand~geloescht` usw. (`.unbekannt`, siehe Kapitel 1.2). **Die Oberfläche zeigt solche Bedingungen als graue Zeile „Ziel nicht mehr vorhanden“** (erkennbar an `art` mit Endung `~geloescht` im Rohwert der `.unbekannt`-Bedingung) und lässt sie löschen oder neu auswählen; eine Sammlung mit einer stillgelegten Bedingung kann leer sein, auch wenn die Bedingung negiert ist (unbekannte Bedingungen treffen nie). Bedingungen, deren Ziel nur gelöscht, aber noch nicht neu vergeben ist, erkennt die Oberfläche, indem sie die Zahl der Bedingung gegen die vorhandenen IDs prüft.

## 7. Selbsttests

`Werkzeuge/dev-run.sh --lebensdauer 480 -- -FundusSelbsttest <json>`; Gruppen in `Fundus/Debug/SelbsttestsSammlungen.swift` (10 Tests), `SelbsttestsVersionen.swift` (3), `SelbsttestsAktivitaet.swift` (2), angemeldet in `gruppenLogikX()`. Alles in Temp-Ordnern (`basisTestordner`), nichts schreibt in UserDefaults.

- `Sammlungen/Modell`: JSON-Round-Trip aller Bedingungen, Toleranz (fremde/fehlende Felder, falsche Typen, Müll), Unbekanntes bleibt erhalten.
- `Sammlungen/Text`: `fundus_falte`/`fundus_tags` = Swift (Umlaute, NFC/NFD, ASCII-Schnellweg, Trenner, NULL, Nullbytes).
- `Sammlungen/Auswertung`: SQL = Swift (Zufallsdaten, alle Einzelbedingungen ±`nicht`, 800 Zufallsabfragen, Sortierung, Limit, Weg über `Ablage`, Leinwandfilter über `Eintrag`).
- `Sammlungen/Ablage`: CRUD, Reihenfolge, Schema additiv (keine eigene Funktion im Schema, von einer Verbindung ohne unsere Funktionen lesbar), in der Sicherung enthalten.
- `Sammlungen/Vorlagen`: erwartete Karten je Vorlage (Grenzen auf die Sekunde, unbekannte Zeiten, Zukunft), Sortierung.
- `Sammlungen/Neue IDs` (WAL und DELETE): Nach Löschen und Neuanlegen von Leinwand, Mappe, Bereich und Duplizieren trifft die alte Sammlung nichts Fremdes, die stillgelegte Bedingung bleibt erhalten (auch beim Speichern), ein Undo stellt die Treffer wieder her; ausgewertet wird die GESPEICHERTE Abfrage.
- `Sammlungen/Viele Bedingungen`: 10, 400, 1200 und 5000 Bedingungen (alle, alle plus eine abweichende, eine, alle negiert): SQL = Swift, Werte in der richtigen Reihenfolge. `Sammlungen/Zeitgrenzen`: Tage 0, −5, 1, 3, `Int.max`, `Int.min` für `hinzugefuegt`: SQL = Swift, kein Überlauf.
- `Sammlungen/Bibliothek`: Migration auf einer Kopie (`VACUUM INTO`) der GEÖFFNETEN Bibliothek (Demo oder, mit `--bibliothek-kopie`, die Kopie der echten): Vorlagen SQL = Swift, Zahlen und Integrität unverändert. Gibt nur Zahlen aus, keine Inhalte.
- `Sammlungen/Leistung`, `Versionen/Leistung`: 20 000 synthetische Einträge; die Grenze (100 ms je Abfrage, 500 ms für die Gruppierung) gilt für den schnellsten von drei Läufen.
- `Versionen/Namen`: 57 deutsche Dateinamen-Fälle (35 gruppieren, 22 nicht), je auch in umgekehrter Eingabereihenfolge; `Versionen/Ausgabe`: aktuell/veraltet, Begründungen, Rangfolge, Original gegen Kopie, Datum als Tie-Break, Gruppenreihenfolge, gleiche Datei, Zerlegung.
- `Aktivitaet/Abfragen`: jede Abfrage SQL = Swift mit erwarteten Karten, Schwellen (0, 100, 365, 10 000 Tage), Begrenzung, keine neue Spalte; Zeitleiste der geladenen Karten. `Aktivitaet/Zeitleiste`: siehe Kapitel 3.

Gemessen im ersten vollständigen Lauf (Debug-Build, 20 000 synthetische Einträge, Median von drei Läufen). Die Messzeilen `SAMMLUNGEN-MESSUNG`/`VERSIONEN-MESSUNG` stehen nur im Log eines FEHLGESCHLAGENEN Laufs (`dev-run.sh` zeigt bei Erfolg nur `SELBSTTEST`-Zeilen und löscht das Log); die Werte stammen also von einem Lauf, in dem andere Tests rot waren, vor der Änderung der Kopie-Rangfolge und vor der Umstellung der Grenze auf den schnellsten von drei Läufen: Einfügen 182 ms; Name enthält 25 ms (2129 Treffer); Tag enthält 16 ms; Name+ohne Tags+unberührt 26 ms; Zuletzt hinzugefügt (sortiert, 50) 1 ms; Länger unberührt (sortiert, 3795 Treffer) 4 ms; Ohne Mappe oder Bereich 7 ms; Zähler (Name oder Kategorie) 26 ms; Fehlende Dateien 1 ms; alle Karten laden 38 ms; Swift-Filter über 20 000 Karten 32 ms. **Versionen gruppieren (20 000 Karten, 3379 Gruppen, 7668 Mitglieder): 280 ms.** Der letzte grüne Lauf hat dieselben Grenzen (100 ms je Abfrage, 500 ms für die Gruppierung) eingehalten; seine Einzelwerte liegen nicht vor. Release-Zeiten wurden nicht gemessen.

## 8. Bekannte Grenzen

- **„Zuletzt geändert“ ist das Änderungsdatum der Datei, wie es BEIM HINZUFÜGEN gelesen wurde.** `datei_geaendert` wird nur in `fuegeEin` geschrieben und danach nie aktualisiert. Wer eine Datei später bearbeitet, sieht hier keine Änderung. Weblinks, Mappen-Verweise, Duplikate und per Undo wiederhergestellte Karten haben 0. **0 = unbekannt:** passt weder auf `innerhalb` noch auf `vor` (nur auf `unbekannt`) und steht in Sortierungen zuletzt. „Länger unberührt“ nutzt das jüngere von `datei_geaendert` und `erstellt`; eine Karte ohne beide Zeiten taucht dort nie auf.
- **„Fehlende Dateien“ ist der gespeicherte Zustand `defekt`**, der beim Prüfen einer geöffneten Leinwand entsteht. Für Leinwände, die seit dem Verschwinden der Datei nie geöffnet wurden, ist er veraltet.
- „Lesezeichen“ ist eine Web-Link-Sammlung (Kategorie `weblink`). Das technische Datei-Lesezeichen jeder Karte (Security-Scoped Bookmark) ist eine eigene Bedingung (`lesezeichenVorhanden`); es gibt kein Merkmal „Favorit“.
- Bereich = geometrisch: Mitte der Karte im Rechteck eines `rahmen` derselben Leinwand (Rand eingeschlossen), bei jeder Abfrage neu bestimmt, nicht gespeichert. Mappe = `ordner_id` (kein Fremdschlüssel): Eine hängengebliebene `ordner_id` zählt als „in einer Mappe“.
- Tag-Bedingung: ganzes Schlagwort, nicht Teilwort; nur das erste Wort des Textes zählt (Schlagwörter mit Leerzeichen gibt es nicht). Name-Bedingung: wörtlich, ohne Platzhalter, Unicode-gefaltet (NFC + klein), nicht „ä = ae“.
- Auf dem Leinwandweg kommt `kategorie` aus `Eintrag.kategorie.rawValue`; der Leser macht aus einem unbekannten gespeicherten Wert `sonstiges` (SQL sieht den Rohwert). Mit den heutigen Kategorien kein Unterschied.
- Zeitfenster sind 24-Stunden-Tage × N (kein Kalendertag); die Zeitleiste dagegen rechnet mit Kalendertagen.
- Versionen: nur Namen, kein Inhaltsvergleich; keine unscharfe Zuordnung („Plakat“ ≠ „Poster“), keine Monatsnamen als Datum („Plakat März 2024“), kein „r2“/„rev3“, `v1.2.3` ist keine Marke, eine Uhrzeit hinter einem vollen Datum zählt nicht als zweites Datum (macOS-Bildschirmfotos „… 2024-03-01 um 09.05.10“, „… at …“, „…-09-05-10“ bilden keine Gruppe; shortcut: „Bericht 2024-03-01 15.04.24“, also zwei echte Daten hintereinander, wird deshalb auch nicht erkannt), Marken in der Mitte des Namens zählen nicht. Die Wurzel muss mindestens 2 Zeichen haben. Verschiedene Ordner spielen keine Rolle: Gleichnamige Dateien aus verschiedenen Ordnern mit Marken gruppieren zusammen, wenn sie in der Bibliothek liegen (gewollt).
- `Sammlungen.registriereFunktionen` legt die Funktionen bei jedem Methodenaufruf des Themas neu an (Mikrosekunden); ein Aufruf INNERHALB einer laufenden Abfrage derselben Verbindung scheitert still (SQLite meldet „busy“), die vorhandenen Funktionen bleiben dann bestehen.
- Nicht gebaut: das Auffrischen von `datei_geaendert` (siehe Hinweise), jede Oberfläche, jede UserDefaults-Einstellung.

## 9. Hinweise für Folgepakete

- **Änderungsdatum auffrischen (empfohlen, nicht gebaut):** Beim Öffnen einer Leinwand (dort wird ohnehin geprüft, ob Dateien fehlen) das aktuelle Änderungsdatum je Karte lesen und mit einer kleinen Ablage-Methode (`UPDATE eintrag SET datei_geaendert=? WHERE id=?` in einer Transaktion, nur bei Abweichung) nachziehen. Erst dann bedeutet „Zuletzt geändert“ und „Länger unberührt“, was der Nutzer erwartet. Bis dahin sollte die Oberfläche „Zuletzt geändert“ als „Änderungsdatum beim Hinzufügen“ kennzeichnen oder die Abfrage ausblenden.
- Neue Bedingungsarten: in `SammlungBedingung.Art` ergänzen, JSON in `json`/`init(json:)`, SQL in `SammlungSQL.teil`, Swift in `SammlungPruefer.baue` – und dieselbe Bedingung in die Zufallsdaten von `Sammlungen/Auswertung` aufnehmen (die Kreuzprobe läuft dann automatisch). `version` nur erhöhen, wenn sich die Bedeutung bestehender Bedingungen ändert.
- Wer Tags (anderes Paket) neu gestaltet: `Sammlungen.tagKette` und `Eintrag.zerlegeTags` müssen dieselben Trenner meinen, sonst laufen SQL und Swift auseinander (der Test „Sammlungen/Text“ prüft das).
- Wer `eintrag` um Spalten erweitert, die eine Bedingung braucht: in `SammlungKarte`, `Sammlungen.karten(db:…)` (SELECT) und `SammlungKarte.init(_ e: Eintrag, …)` nachziehen.
- Jede neue `Ablage`-Methode dieses Themas beginnt mit `schemaSammlungen()` (private, in `Ablage+Sammlungen.swift`).
- Die Testdaten-Helfer `SammlungTestdaten` (`jetzt`, `fuegeEin`, `vorlagenKarten`) und `SammlungTestZufall` (SplitMix64) in `SelbsttestsSammlungen.swift` sind für weitere Tests der Pakete 2 ff. gedacht.
