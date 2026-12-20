# Paket 4 – Tag-Vorschläge, Kurzbeschreibungen, Farben (Opt-in)

Schlägt Schlagwörter vor und beschreibt Karten in ein bis zwei Sätzen. **Nur Vorschläge**: Nichts wird ohne Zutun des Nutzers zum echten Tag, nichts überschreibt vorhandene Tags, Namen oder Texte. Drei getrennte Opt-ins, **alle standardmäßig AUS**: Solange keiner gesetzt ist, lädt nichts ein Modell, schreibt nichts in die Bibliothek (nicht einmal die Tabellen) und ändert sich kein Verhalten der App.

| Stufe | Schalter | Was sie tut | Womit |
|---|---|---|---|
| A: Text | `tagsTextAktiv` | Schlagwörter aus dem Volltext + extraktive Kurzbeschreibung (1–2 Sätze, wörtlich aus dem Text) | `NaturalLanguage` (NLTagger, nur Deutsch/Englisch), IDF aus der Bibliothek |
| A: Bild | `tagsBildAktiv` | Motive (deutsche Tag-Tabelle, 247 Einträge) + dominante Farben; **Stufe C**: Feature Print je Bild, „ähnliche Karten“ und deren Tags | Vision (`VNClassifyImageRequest`, `VNGenerateImageFeaturePrintRequest`, jeweils Revision 2), CoreGraphics (Farben) |
| B: KI-Beschreibung | `tagsKIAktiv` | Beschreibung in freiem Text statt des extraktiven Satzes, immer mit „KI-generiert – bitte prüfen“; fehlt das Modell, bleibt die extraktive Beschreibung | `FoundationModels` (macOS 26+, Apple Intelligence, auf dem Gerät) |

**Nicht gebaut** (Auftrag): KI-Schlagwörter (geführte Erzeugung, `@Generable`, `contentTagging`), `PrivateCloudCompute`, Vision für Dokumente und Logos (die Bildstufe gilt nur für `kategorie = 'bild'` mit Vorschau), Farben für Vektorgrafiken.

Gebaut und getestet: Debug und Release grün (keine neuen Projektwarnungen), **18 Selbsttests** in den Gruppen `Tags/…` (8), `Beschreibung/…` (5), `Bildanalyse/…` (5); alle 43 Tests des Laufs grün (Demo-Bibliothek, ≈ 27 s mit App-Start) und auch mit der Kopie der echten Bibliothek (`--bibliothek-kopie`; dort entsteht keine Tabelle des Pakets im Original). **Nicht angebunden**: Es gibt keine Oberfläche; die Anbindung steht in Abschnitt 6 (Datei, Stelle, Code).

## 0. Zuerst lesen

**a) Folgefehler „Tags ändern verliert den OCR-Text“ – in der App erst nach einem Hunk in `AppModell` behoben.**
Befund: `Ablage.setzeTags` hat den Volltext nie angefasst (nur `UPDATE eintrag SET tags`). Verloren geht der OCR-Text in `AppModell.setzeTags` (≈ 1893): Es ruft danach `anreichern(e, ocr: false)`, das den Text **ohne OCR neu extrahiert** und per `setzeInhalt` über den Volltext schreibt – bei gescannten PDFs und Bildern bleibt dann nur noch der Tag-Präfix übrig. `Fundus/App/*` gehört nicht zu diesem Strang. Umgesetzt ist darum die Hälfte, die hier möglich ist:

- `Ablage.setzeTags(_:_:)` (`Ablage.swift`, ein Hunk im Funktionskörper) tauscht jetzt **selbst** den Tag-Präfix des Volltexts (`tags + "\n"`, wie `anreichern` ihn voranstellt) in derselben Transaktion, byte-genau, und lässt den Text dahinter unberührt (OCR, Dateitext, Adresse). Rückgabe `Bool` (`@discardableResult`, bestehende Aufrufer bleiben gültig): `true` = der Volltext passt danach zu den Tags; `false` = die Karte hat noch keinen Volltext oder der Präfix war nicht synchron (z. B. nach Undo) – der Volltext bleibt dann unverändert und der Aufrufer muss neu indizieren. Das Gleiche braucht `Tagassistent.uebernehme`, das ohne `anreichern` schreibt.
- **Noch zu tun (Oberflächen-Integration, `AppModell.setzeTags`):** das Ergebnis verwenden, sonst überschreibt `anreichern` den Volltext weiter:

```swift
        Task {
            // Ablage.setzeTags tauscht den Tag-Präfix im Volltext selbst (OCR-Text bleibt). Nur wenn das nicht ging
            // (noch kein Volltext oder Präfix nicht synchron, z. B. nach Undo), wie bisher neu indizieren.
            let passt = await ablage.setzeTags(id, sauber)
            if !passt { anreichern(e, ocr: false) }
        }
```

Nebeneffekt: Eine Tag-Änderung erzeugt nicht mehr jedes Mal Vorschau und Textextraktion neu. Getestet ist die Ablage-Seite (`Tags/Folgefehler`: Präfix-Tausch, Leeren, Setzen aus leer, gleiche Tags, unsynchroner Präfix, Karte ohne Volltext, unbekannte Karte, `indiziert` unangetastet, Suche findet das neue Tag und das OCR-Wort, nicht das alte Tag). Der Verlust **in der laufenden App** ist erst behoben, wenn der Hunk oben eingebaut ist. `DemoBibliothek` ruft `setzeTags` vor dem Indizieren (keine Volltextzeile → `false`, nichts ändert sich).

**b) FoundationModels wird schwach gelinkt, sobald das Paket benutzt wird – kein Eintrag in `project.yml` nötig.**
Geprüft mit einem Release-Build, in dem die Code-Pfade des Pakets erreichbar waren (eine temporäre `@objc`-Klasse, danach gelöscht). Ohne Aufrufer streicht der Linker praktisch den ganzen Code des Pakets (übrig bleiben Typ-Metadaten); das Release-Binary des Endstands enthält deshalb **gar keinen Verweis auf FoundationModels** (`nm -m` 0 Symbole, kein Ladebefehl) – bis die Oberfläche das Paket aufruft, ist das Framework also nicht einmal schwach gelinkt. Mit Aufrufer zeigte die Probe:

- `otool -l …/Fundus.app/Contents/MacOS/Fundus` → `LC_LOAD_WEAK_DYLIB /System/Library/Frameworks/FoundationModels.framework/Versions/A/FoundationModels` (nicht `LC_LOAD_DYLIB`).
- `nm -m` → alle 24 undefinierten Symbole aus FoundationModels sind `weak external`; `dyld_info -fixups` → `[weak-import]`. Unter macOS 14/15 (Framework fehlt) startet die App also, die Symbole bleiben ungebunden, und der gesamte Zugriff steckt hinter `#if canImport(FoundationModels)` + `#available(macOS 26.0, *)` (`TagKI`, `FMBackend`).
- **Nach der Anbindung noch einmal prüfen** (der Linker entscheidet nach dem tatsächlichen Gebrauch): `FUNDUS_CONFIG=Release Werkzeuge/dev-build.sh`, dann
  `otool -l <Cache>/dd/Build/Products/Release/Fundus.app/Contents/MacOS/Fundus | awk '/cmd LC_(LOAD|LOAD_WEAK)_DYLIB/ {c=$2} /^ +name / && c {print c, $2; c=""}' | grep FoundationModels` → muss `LC_LOAD_WEAK_DYLIB` zeigen, und `nm -m <Binary> | grep "(from FoundationModels)" | grep -vc weak` → `0`. Zeigt es `LC_LOAD_DYLIB`, stürzt die App unter macOS 14/15 beim Start ab: dann `OTHER_LDFLAGS: -weak_framework FoundationModels` in `project.yml` eintragen. Im Debug-Build liegt der Code in `Contents/MacOS/Fundus.debug.dylib`; ein Debug-Stub beweist nichts.
- Entitlements: `project.yml` hat Hardened Runtime an und Sandbox aus; ein Entitlement für das Systemmodell ist mir nicht bekannt; ausgeführt wurde das Modell aber nur in der einmaligen Handprobe mit der unsignierten Dev-Variante (Abschnitt 9), nicht in einer signierten, notarisierten App. Vor der Auslieferung mit einer signierten Version prüfen.

## 1. Dateien

| Datei | Inhalt |
|---|---|
| `Fundus/Logik/Tags/Tagassistent.swift` | `actor Tagassistent`: die Facade (Schalter, Pflege, Vorschläge, Beschreibung, Übernehmen/Verwerfen, Fortschritt) und die Typen `TagFortschritt`, `Tagvorschlag`, `TagBeschreibung`, `TagUebernahme` |
| `Fundus/Logik/Tags/TagAnalyse.swift` | `enum TagAnalyse`: was eine Stufe je Karte berechnet (rein, ohne Datenbank), Signaturen (`text-v1`, `bild-v1-vision2`, `ki-v1`), Texthash, Drosselfaktor |
| `Fundus/Logik/Tags/TagSchluesselwoerter.swift` | Schlagwörter: Nomen-Lemmata und Eigennamen (NLTagger), gewichtet mit TF × IDF über eine Stichprobe der eigenen Bibliothek, Stoppwörter, Dateiname |
| `Fundus/Logik/Tags/TagKurzbeschreibung.swift` | extraktive Kurzbeschreibung: bester Fließtextsatz (6–60 Wörter, keine Überschrift, keine Floskel), höchstens 240 Zeichen |
| `Fundus/Logik/Tags/TagTextaufbereitung.swift` | extrahierten Text (PDF/OCR) für die Sprachanalyse säubern: Silbentrennung auflösen, harte Zeilenumbrüche zusammenziehen, Leerraum glätten |
| `Fundus/Logik/Tags/TagKandidaten.swift` | `Kandidat` (Tag, Wert, Quelle), `token` (genau EIN Wort, damit `Eintrag.zerlegeTags` es nicht teilt), `bereinige` (Dedupe ohne Groß-/Kleinschreibung, ohne vergebene und abgelehnte) |
| `Fundus/Logik/Tags/TagFarben.swift` | dominante Farben: 64×64, k-Means in OKLab, zwölf deutsche Farbnamen |
| `Fundus/Logik/Tags/TagBildLabels.swift` | Tabelle Vision-Bezeichner → deutsches Tag (247 von 1.303; von Hand gepflegt, ein Selbsttest prüft sie gegen `supportedIdentifiers()`) |
| `Fundus/Indizierung/TagBildanalyse.swift` | Vision: Klassifikation, Feature Print, Abstand (Accelerate), BLOB ↔ `[Float]` |
| `Fundus/Indizierung/TagKI.swift` | Stufe B: `enum TagKI` (Zustand, Bereinigung, Anweisung) und `@available(macOS 26.0, *) enum FMBackend` (`LanguageModelSession`) |
| `Fundus/Speicher/Ablage+Tags.swift` | `extension Ablage`: Tabellen `tag_*` (Muster `stelleSchemaSicher` aus `p0-basis.md`), kleine Lese-/Schreibaufrufe, Warteschlange, Ähnlichkeit, Präfix-Tausch des Volltexts |
| `Fundus/Speicher/Ablage.swift` | **ein Hunk**: `setzeTags` (Abschnitt 0 a) |
| `Fundus/Debug/SelbsttestsTags.swift` | 8 Tests (Folgefehler, Regeln, Speicher, Aus, Pflege, Übernehmen, Ähnliche Karten, Leistung) und die Hilfen `tagsBibliothek`, `tagsIntegritaet` |
| `Fundus/Debug/SelbsttestsTagsBeschreibung.swift` | 5 Tests (extraktiv, KI-Antwort, Verfügbarkeit, Speicher, KI-Stufe mit Ersatz-Erzeuger) |
| `Fundus/Debug/SelbsttestsTagsBild.swift` | 5 Tests (Farben, Label-Tabelle, Feature Print, Bildpflege, Migration) mit synthetischen Bildern |
| `Fundus/Debug/SelbsttestsLogikZ.swift` | drei Anmeldezeilen: `gruppeTags()`, `gruppeBeschreibung()`, `gruppeBildanalyse()` |

## 2. Einstiegspunkte (`Tagassistent`, eine Instanz je geöffneter Bibliothek)

Alle Methoden sind Actor-Methoden und werden von außen mit `await` gerufen (`async` steht nur dort, wo sie selbst warten; `nonisolated` ist vermerkt).

```swift
let tags = Tagassistent(ablage: ablage)   // Standard: UserDefaults.standard, Vorschauordner <Bibliothek>/.vorschau, echtes Systemmodell
static let schluesselText = "tagsTextAktiv", schluesselBild = "tagsBildAktiv", schluesselKI = "tagsKIAktiv"   // Bool, Standard false
enum Stufe: String, CaseIterable { case text, bild, ki }

nonisolated func aktiv(_ stufe: Stufe) -> Bool          // ohne await lesbar
nonisolated var irgendeineStufeAktiv: Bool
nonisolated func kiZustand() -> TagKI.Zustand           // .bereit | .nichtVerfuegbar(grund:) mit Klartext für die Einstellungen
func setzeAktiv(_ stufe: Stufe, _ an: Bool) async       // schreibt den Schalter; an: Pflege starten (KI: Modell vorwärmen); aus: Pflege dieser Stufe endet nach der laufenden Karte, alle aus: Pflege endet
func fortschritt() async -> TagFortschritt              // .text/.bild/.ki: (erledigt, gesamt), .laeuft; ausgeschaltete Stufe = 0 von 0
func beobachteFortschritt(_ nehmer: (@Sendable (TagFortschritt) -> Void)?)         // zu Beginn, alle 10 Karten, am Ende jeder Stufe
func beobachteKarten(takt: Duration = .seconds(1), _ nehmer: (@Sendable (Set<Int>) -> Void)?)   // IDs der Karten mit neuen Vorschlägen/Beschreibung, GEBÜNDELT: höchstens ein Rückruf je `takt` (1 s) und am Ende jeder Stufe der Rest; `.zero` = jede Karte sofort (Tests)
func starteTagPflege(pause: Duration = .milliseconds(20))         // idempotent: läuft schon eine, wird sie verlängert; tut nichts, wenn alle Stufen aus sind
func stoppeTagPflege() async                            // wartet höchstens auf die laufende Karte (Text ≈ 10 ms, Bild ≈ 40–300 ms, KI bis die Antwort da ist)
func warteAufPflege() async; var laeuft: Bool           // (Tests, Diagnose)
func aktualisiere(karte id: Int) async                  // eine Karte SOFORT auf Stand bringen (Text und Bild, ohne Drosselung); tut nichts bei „aus“ oder wenn schon aktuell; ihre Meldung an `beobachteKarten` geht sofort hinaus (der Nutzer hat etwas getan), samt den bis dahin gesammelten
func vorschlaege(fuer id: Int, vorhanden: [String]? = nil, maximal: Int = 8) async -> [Tagvorschlag]
func beschreibung(fuer id: Int) async -> TagBeschreibung?
func aehnlicheKarten(zu id: Int, maximal: Int = 8) async -> [Int]
@discardableResult func uebernehme(karte id: Int, tag: String) async -> TagUebernahme?
@discardableResult func verwirf(karte id: Int, tag: String) async -> Bool
func loescheAlles(behalteAblehnungen: Bool = false) async     // Pflege beenden, alle Tabellen leeren (in Seiten à 500); echte Tags bleiben
func berechneNeu(pause: Duration = .milliseconds(20)) async   // löschen (Ablehnungen bleiben) und neu rechnen
```

```swift
struct Tagvorschlag: Sendable, Equatable, Identifiable {          // Identifiable: ForEach(liste) geht direkt
    let tag: String
    let quelle: String      // "text" | "bild" | "farbe" | "aehnlich" (Tag einer ähnlichen Karte) – fürs Symbol am Chip
    var id: String { tag.lowercased() }
}
struct TagBeschreibung: Sendable, Equatable { let text: String; let ki: Bool; var kennzeichnung: String? { get } }   // nur bei ki: "KI-generiert – bitte prüfen"
struct TagUebernahme: Sendable, Equatable { let tags: String; let volltextAktuell: Bool }
struct TagFortschritt: Sendable, Equatable { var text, bild, ki: Teil; var laeuft: Bool }   // Teil: Sendable, Equatable, (erledigt: Int, gesamt: Int)
```

- **Rang statt Prozent**: `vorschlaege` liefert die beste Reihenfolge zuerst; es gibt keinen Wert zum Anzeigen. Höchstens 8, ohne bereits vergebene Tags (`vorhanden`: die Tags, wie die Oberfläche sie gerade zeigt; nil = die der Datenbank) und ohne dauerhaft abgelehnte. Es erscheinen nur Quellen eingeschalteter Stufen; alle aus → leer.
- **`uebernehme`** hängt das Tag über `Ablage.setzeTags` an (Normalisierung, keine Duplikate, Tag-Präfix im Volltext, Abschnitt 0 a) und entfernt den Vorschlag; `volltextAktuell == false` heißt: Tag gesetzt, aber der Volltext zieht erst beim nächsten Indizieren der Karte nach. **Die Oberfläche nimmt besser `AppModell.fuegeTag`** (Undo, `eintraege` im Speicher) und fragt danach `vorschlaege(fuer:vorhanden:)` neu ab: ein vergebenes Tag erscheint nie mehr als Vorschlag.
- **`verwirf`** (×) merkt die Ablehnung dauerhaft: in jeder Schreibweise, auch nach „Neu berechnen“ und von jeder anderen Quelle; auch für ein Tag, das gar kein Vorschlag war.
- **`beschreibung`**: die KI ersetzt die extraktive Beschreibung, nie umgekehrt; eine neue Textanalyse verdrängt eine KI-Beschreibung nicht; eine Karte, die kein Satz hergibt (Tabellen, Zahlenlisten, Anreden), hat keine. KI-Beschreibungen **müssen** mit `kennzeichnung` angezeigt werden.

## 3. Threading

- **Keine Methode läuft im Haupt-Thread** (alles `async` auf Actor-Executoren). Die Pflege ist ein `Task(priority: .utility)`; die Rechenarbeit (NLTagger, Vision, Farben) läuft per `Task.detached` **außerhalb** von `Tagassistent` und `Ablage`. Die Ablage sieht nur kurze Aufrufe (Warteschlange 20 Karten, ein `INSERT`-Satz je Karte in einer Transaktion).
- Die Rückrufe `beobachteFortschritt` und `beobachteKarten` kommen von einem Hintergrund-Executor: die Oberfläche wechselt selbst auf den Main-Actor (`Task { @MainActor in … }`).
- **Meldungen sind gebündelt.** Die Analyse schafft 20–28 Karten je Sekunde; je Karte ein Sprung auf den Main-Actor samt Neuladen des Inspektors wären ebenso viele je Sekunde. Darum liefert `beobachteKarten` eine `Set<Int>` und höchstens einmal je Sekunde (`takt`; am Ende jeder Stufe und des Laufs der Rest; `aktualisiere(karte:)` sofort). **Die Oberfläche lädt den Inspektor nur neu, wenn die gezeigte Karte in der Menge liegt** (Snippet b). Die Fortschrittsmeldung („n von m“) ist ebenfalls gedrosselt: Zwischenstände höchstens alle 2 s, das Ende sofort. Die Zählung läuft über die Schattentabelle `volltext_docsize` des FTS5-Index (Messung der Prüfung an einer Kopie der 50.000-Karten-Bibliothek: 10,8 statt 114–131 ms im Actor; hier nicht erneut bei dieser Größe gemessen, im Test aber auf dasselbe Ergebnis geprüft); fehlt FTS5 oder eine der Tabellen, bleibt der gewöhnliche Test, ohne Fehlerprotokoll.
- Die Pflege ist abbrechbar und selbstheilend: Was fehlt, beantwortet die Datenbank (`tag_analysestand` gegen Version `signatur`, `datei_geaendert` und – nur Text – Fingerabdruck des Textes), nicht der Arbeitsspeicher. Gespeichertes bleibt; ein späterer Start macht dort weiter. Karten, die in einem Lauf nicht lösbar sind (Vorschau fehlt oder ist kein Bild, Vision liefert nichts, KI antwortet nicht), kommen in eine Ausschlussliste dieses Laufs und blockieren die Warteschlange nicht; beim nächsten Start werden sie wieder versucht.
- Drosselung: `pause` je Karte (20 ms), ×4 im Energiesparmodus, ×8 ab `thermalState` serious (multipliziert sich). Die KI-Stufe wartet bei Energiesparmodus oder Hitze ganz (Abfrage alle 30 s, sofort abbrechbar).
- **Schutz vor Endlosschleifen und Staus** (Nachbesserung): Scheitert das Speichern dreimal am Stück (Schreibschutz, voller Datenträger), gibt die Stufe auf, statt dieselben Karten endlos neu zu rechnen; „Alles löschen“ endet ebenso. Die Warteschlange hat einen Cursor (`Ablage.tagsOffene(…, nach:)`: eine Karte wird je Lauf nur einmal angesehen, der Abruf liest ab dem Cursor statt ab ID 1; vorher kostete er bei 50.000 Karten gegen Ende der Stufe bis zu 30 ms im Actor, Messung der Prüfung, hier nicht erneut gemessen). Bildanalysen laufen auf einer eigenen seriellen Warteschlange (`bildQueue`), damit gleichzeitige Aufrufe nicht alle Threads des Systems blockieren (vorher legte das die ganze Hintergrundarbeit lahm). Die Dokumenthäufigkeit (400 Texte) wird einmal berechnet und von allen gleichzeitigen Aufrufern geteilt. Karten, für die kein Ergebnis zu holen ist (Text noch nicht indiziert, Vorschau unlesbar, Vision ohne Ergebnis), werden mit derselben Pause behandelt wie die anderen; sie bekommen weiterhin keinen Analysestand und werden bei jedem Pflegestart erneut versucht (shortcut: wer das vermeiden will, bucht sie einmal mit Signatur und Dateistand als „nicht lösbar“ in `tag_analysestand`; nicht gebaut).
- **KI-Stufe**: eine `LanguageModelSession` je Anfrage (kein wachsendes Transkript), greedy, höchstens 120 Antwort-Token, Eingabe ≤ 3.000 Zeichen. Texte unter 200 Zeichen bekommen **keinen** Aufruf (sie sind schon so kurz wie eine Beschreibung; als erledigt verbucht). Drei Fehlschläge am Stück brechen die Stufe ab, **ohne** etwas zu verbuchen (vermutlich vorübergehend: Limit, Modell nicht bereit); ein einzelner Fehlschlag mit späterem Erfolg wird als erledigt verbucht (Schutzfilter des Modells nicht ewig neu versuchen) und die Karte behält die extraktive Beschreibung.
- Die dauerhaften Selbsttests rufen das Systemmodell nie auf (nur `kiZustand()` fragt die Verfügbarkeit ab): Der Konstruktor nimmt einen Ersatz-Erzeuger (`kiBeschreibung:`, dazu `kiZustand:`); mit ihm wird das echte Modell auch nicht vorgewärmt. Eine einmalige Handprobe mit dem echten Modell steht in Abschnitt 9.

## 4. Daten

Vier abgeleitete Tabellen (alle `REFERENCES eintrag(id) ON DELETE CASCADE`, angelegt über `stelleSchemaSicher`). Sie entstehen **erst bei Gebrauch** (Warteschlange, Speichern, Ablehnen); Lesen, Zählen, Löschen und jede Funktion bei „aus“ legen nie etwas an. Eine Bibliothek, in der das Paket nie an war, hat also keine (im Test mit der Kopie der echten Bibliothek geprüft). Version 1.2 ignoriert sie; sie sind jederzeit neu berechenbar. Das Schema ist rein additiv (kein `user_version`-Sprung).

```sql
tag_vorschlag(eintrag_id, tag, score REAL, quelle TEXT, abgelehnt INTEGER, stand REAL, PRIMARY KEY(eintrag_id, tag)) WITHOUT ROWID
   -- quelle: 'text' | 'bild' | 'farbe' | 'abgelehnt' (Ablehnung eines Tags, das nie vorgeschlagen war); abgelehnt=1 bleibt bei jeder Neuberechnung
tag_beschreibung(eintrag_id PRIMARY KEY, text, quelle TEXT, stand REAL)            -- quelle: 'extraktiv' | 'ki'
tag_analysestand(eintrag_id, quelle TEXT, signatur TEXT, datei_geaendert REAL, texthash TEXT, berechnet REAL, PRIMARY KEY(eintrag_id, quelle)) WITHOUT ROWID
   -- quelle ist die STUFE: 'text' | 'bild' | 'ki'; auch „nichts gefunden“ ist ein Stand (sonst würde die Karte endlos neu versucht)
tag_bildvektor(eintrag_id PRIMARY KEY, revision INTEGER, vektor BLOB)              -- 768 × Float32 = 3.072 Byte (Feature Print, Revision 2)
```

- Vorschläge liegen **getrennt** von den echten Tags (`eintrag.tags`); erst „Übernehmen“ schreibt dorthin. Eine Karte, die das Tag inzwischen selbst trägt, bekommt es nicht mehr vorgeschlagen.
- Welche Karten welche Stufe bearbeitet: **Text und KI** nur Karten mit Volltext und ohne Weblink/externen Ordner (ihr „Text“ sind Adresse und Dateinamen); **Bild** nur `kategorie = 'bild'` mit gesetzter Vorschau (die Analyse liest `.vorschau/<id>.png`, höchstens 512 px; die Originaldatei wird nie geöffnet). Defekte Karten (`zustand <> 'ok'`) nie. Die Bedingung steht zentral in `Ablage.tagsFilter` (`Ablage+Tags.swift`).
- Die Textanalyse sieht den Volltext **ohne** den vorangestellten Tag-Präfix und höchstens die ersten 30.000 Zeichen (`tagsTextFuerAnalyse`, liest nur den Anfang). Sonst würden vorhandene Tags die Gewichtung dominieren.
- Eine neue Version einer Stufe (`TagAnalyse.signatur…` hochzählen) lässt alle Karten still im Hintergrund neu rechnen. Der Feature-Print-Vektor trägt seine Revision; Abstände werden nur innerhalb derselben Revision verglichen (Revision 2 ist festgenagelt, auch wenn ein späteres macOS einen anderen Standard hätte).
- Löschen einer Karte räumt alle vier Tabellen über CASCADE; Rückgängig über `ersetzeInhalt` bringt die Karte ohne Vorschläge zurück (die Warteschlange rechnet sie neu), **die verworfenen Vorschläge aber mit**: `Ablage` merkt sie vor dem Löschen (Undo-Merker, `p0-basis.md` Kapitel 2.1; nur im Speicher, höchstens 2000 Karten, nach einem Neustart weg).
- Platz: je Bild ≈ 3 KB Vektor (+ eine Seite Overhead), je Vorschlag ≈ 50–100 Byte, je Karte eine Zeile Stand je Stufe. Die Bibliotheksdatei schrumpft beim Löschen nicht ohne `VACUUM`.

## 5. UserDefaults

| Schlüssel | Typ | Standard | Wirkung |
|---|---|---|---|
| `tagsTextAktiv` | Bool | `false` | Stufe Text an/aus |
| `tagsBildAktiv` | Bool | `false` | Stufe Bild (Motive, Farben, ähnliche Karten) an/aus |
| `tagsKIAktiv` | Bool | `false` | Stufe KI-Beschreibung an/aus; wirkt nur, wenn `kiZustand() == .bereit` |

Nur über `Tagassistent.setzeAktiv(_:_:)` setzen (sonst startet das Einschalten keine Pflege und das Ausschalten beendet keine). Tests schalten nie `.standard` um: Sie benutzen eine flüchtige Suite mit **absolutem Pfad im Testordner** (`tagsBibliothek`, am Ende `removePersistentDomain`; Begründung in `p3-semantik.md` Abschnitt 4) und übergeben sie dem Konstruktor.

## 6. Anbindung durch die Oberflächen-Integration (nicht von mir umgesetzt)

**Die Code-Blöcke dieses Abschnitts sind Skizzen und wurden nie kompiliert oder ausgeführt** (sie gehören in Dateien, die dieser Strang nicht ändern darf). Die Facade-Aufrufe darin sind gegen die echten Signaturen aus Abschnitt 2 geschrieben; alles andere (Layout, Namen in `AppModell`, `Design`-Werte) beim Einbau anpassen und mit Build und Selbsttest prüfen.

Alles in `Fundus/App/AppModell.swift`, `Fundus/UI/InspektorLeiste.swift`, `Fundus/UI/Einstellungen.swift` (gehören nicht zu diesem Strang). Zeilennummern ungefähr. Neben `semantik` (Paket 3) steht `tags`; beide unabhängig, Paket 4 benutzt `SemantikEinbettung` **nicht** (kein `NLContextualEmbedding`).

**a) Zustand** (`AppModell`):

```swift
private(set) var tags: Tagassistent?                              // eine je geöffneter Bibliothek
@Published var tagsFortschritt = TagFortschritt(text: .init(erledigt: 0, gesamt: 0), bild: .init(erledigt: 0, gesamt: 0), ki: .init(erledigt: 0, gesamt: 0), laeuft: false)
@Published var tagsStand = 0                                     // zählt hoch, wenn zu irgendeiner Karte neue Vorschläge da sind → Inspektor lädt neu
@Published var tagsTextAktiv: Bool, tagsBildAktiv: Bool, tagsKIAktiv: Bool   // init: UserDefaults.standard.bool(forKey: Tagassistent.schluesselText) usw.
```

**b) Bibliothek öffnen** (`oeffne(ort:)`, direkt nach `ablage = neu` ≈ 329):

```swift
await tags?.stoppeTagPflege()                   // NICHT setzeAktiv(…, false): Das schaltet die Einstellung aus
await tags?.beobachteFortschritt(nil); await tags?.beobachteKarten(nil)
let t = Tagassistent(ablage: neu)
tags = t
await t.beobachteFortschritt { [weak self] f in Task { @MainActor in self?.tagsFortschritt = f } }
await t.beobachteKarten { [weak self] ids in Task { @MainActor in          // gebündelt, höchstens 1× je Sekunde
    if let self, let gezeigt = self.inspektorKarteID, ids.contains(gezeigt) { self.tagsStand += 1 }   // nur, wenn der Inspektor diese Karte zeigt
} }
await t.starteTagPflege()                       // tut nichts, solange alle Stufen aus sind
```

`inspektorKarteID` steht für „die Karte, die der Inspektor gerade zeigt“ (im Modell bei einer einzelnen Auswahl deren ID, sonst `nil`); den Namen gibt es in der App nicht, die Integration nimmt, was dort die Auswahl hält. Ohne diese Prüfung lädt der Inspektor bei laufender Analyse jede Sekunde neu.

**c) Karte geändert** (`anreichern` ≈ 821–853, wie bei Paket 3): in allen drei `Task.detached` **nach** `setzeInhalt` und **außerhalb** von `indexDrossel.mit { … }`:

```swift
await tags?.aktualisiere(karte: e.id)           // Text (Fingerabdruck) und Bild (Datei geändert); ≈ 10–40 ms bzw. 40–300 ms
```

`let tags = self.tags` vor den `Task.detached` holen. Bei Weblinks und externen Ordnern tut der Aufruf nichts (Filter); die Vorschau ist an dieser Stelle schon gesetzt. `setzeTags` läuft über `anreichern` und ist damit abgedeckt; mit dem Hunk aus Abschnitt 0 a nur noch im Rückfall. Alles Übrige (neue Version, Undo, Dateien aus älteren App-Versionen, Vorschau nachträglich) fängt `starteTagPflege()` beim nächsten Start auf.

**d) Inspektor** (`InspektorLeiste.karteLeiste`, unter `TagWerkstatt`): eine Zeile mit den Vorschlägen als gestrichelte Chips; Klick = Tag übernehmen, × = verwerfen. Nichts anzeigen, solange `app.tagsTextAktiv || app.tagsBildAktiv` aus ist.

```swift
struct TagVorschlaege: View {                      // neue View in InspektorLeiste.swift
    @EnvironmentObject var app: AppModell
    let id: Int; let tags: [String]
    @State private var liste: [Tagvorschlag] = []
    @State private var beschreibung: TagBeschreibung?
    var body: some View {
        HStack(spacing: 6) {
            ForEach(liste) { v in
                HStack(spacing: 3) {
                    Image(systemName: symbol(v.quelle)).font(.system(size: 9))             // text: "text.alignleft", bild/farbe: "photo", aehnlich: "rectangle.on.rectangle"
                    Text(v.tag).font(Design.grotesk(12))
                        .onTapGesture { app.fuegeTag(id, v.tag) }                          // Undo und `eintraege` bleiben so konsistent
                    Button { app.verwirfTagVorschlag(id, v.tag) } label: { Image(systemName: "xmark").font(.system(size: 7, weight: .bold)) }.buttonStyle(.plain)
                }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .overlay(Capsule().strokeBorder(style: StrokeStyle(lineWidth: 0.7, dash: [3, 2])))
                .help("Vorschlag: Klick übernimmt, ✕ lehnt dauerhaft ab")
            }
        }
        .task(id: [id.description, tags.joined(separator: " "), String(app.tagsStand)]) {   // neu laden bei anderer Karte, geänderten Tags oder neuen Ergebnissen
            liste = await app.tags?.vorschlaege(fuer: id, vorhanden: tags) ?? []
            beschreibung = await app.tags?.beschreibung(fuer: id)
        }
    }
}
// AppModell
func verwirfTagVorschlag(_ id: Int, _ tag: String) { Task { await tags?.verwirf(karte: id, tag: tag); tagsStand += 1 } }
```

Die Beschreibung (`TagBeschreibung`) steht als eigene Zeile (zwei Zeilen Text, gedämpft); bei `beschreibung.ki` immer `beschreibung.kennzeichnung` dazu („KI-generiert – bitte prüfen“, kleiner, gedämpft). Prozentwerte gibt es nicht und werden nicht gezeigt.

**e) Einstellungen** (`EinstellungenView`, neue `Section` nach „Indizierung“; Vorlage ist der OCR-Schalter):

```swift
Section("Tag-Vorschläge") {
    Toggle("Schlagwörter aus dem Text vorschlagen", isOn: Binding(get: { app.tagsTextAktiv }, set: { app.setzeTagsStufe(.text, $0) }))
    Toggle("Motive und Farben in Fotos vorschlagen, ähnliche Bilder finden", isOn: Binding(get: { app.tagsBildAktiv }, set: { app.setzeTagsStufe(.bild, $0) }))
    Toggle("Kurzbeschreibungen mit dem Sprachmodell schreiben (macOS 26)", isOn: Binding(get: { app.tagsKIAktiv }, set: { app.setzeTagsStufe(.ki, $0) }))
        .disabled(app.tagsKIGrund != nil)
    if let grund = app.tagsKIGrund { Text(grund).font(Design.grotesk(11)).foregroundStyle(Design.gedaempft) }
    let tagsAn = app.tagsTextAktiv || app.tagsBildAktiv || app.tagsKIAktiv
    if tagsAn { Text(app.tagsStatusText) }
    HStack {
        Button("Neu berechnen") { app.tagsNeuBerechnen() }.disabled(!tagsAn)
        Button("Vorschläge löschen") { app.tagsLoeschen() }   // immer da, auch bei ausgeschalteten Stufen: Die Daten bleiben dann in der Bibliothek liegen
    }
    Text("Alles rechnet auf diesem Mac; es wird nichts gesendet. Vorschläge ändern nie ohne Zutun etwas an deinen Tags. "
         + "Beschreibungen des Sprachmodells sind als „KI-generiert“ gekennzeichnet. Die Daten liegen in der Bibliotheksdatei und lassen sich jederzeit löschen.")
        .font(Design.grotesk(11)).foregroundStyle(Design.gedaempft)
}
```

```swift
// AppModell
func setzeTagsStufe(_ stufe: Tagassistent.Stufe, _ an: Bool) {
    switch stufe { case .text: tagsTextAktiv = an; case .bild: tagsBildAktiv = an; case .ki: tagsKIAktiv = an }
    guard let tags else { UserDefaults.standard.set(an, forKey: stufe.schluessel); return }
    Task { await tags.setzeAktiv(stufe, an); tagsFortschritt = await tags.fortschritt(); tagsStand += 1 }   // NICHT nur @AppStorage
}
var tagsKIGrund: String? { if case .nichtVerfuegbar(let g)? = tags?.kiZustand() { return g }; return nil }   // nil = bereit (oder noch keine Bibliothek)
var tagsStatusText: String {
    let f = tagsFortschritt
    func teil(_ name: String, _ t: TagFortschritt.Teil) -> String? { t.gesamt > 0 ? "\(name) \(t.erledigt) von \(t.gesamt)" : nil }
    return ([teil("Text", f.text), teil("Bild", f.bild), teil("Beschreibung", f.ki)].compactMap { $0 }.joined(separator: " · ")) + (f.laeuft ? " …" : "")
}
func tagsNeuBerechnen() { guard let tags else { return }; Task { await tags.berechneNeu() } }
func tagsLoeschen() { guard let tags else { return }; Task { await tags.loescheAlles(); tagsFortschritt = await tags.fortschritt(); tagsStand += 1 } }
```

**Fallen bei der Anbindung**

- Den Schalter immer über `await tags.setzeAktiv(stufe, an)` setzen; beim Wechsel der Bibliothek nur `stoppeTagPflege()` rufen, nie `setzeAktiv(…, false)`.
- Den KI-Schalter nur anbieten, wenn `kiZustand() == .bereit`; sonst den Grund zeigen (Apple Intelligence aus, Gerät nicht geeignet, Modell lädt noch, Sprache nicht unterstützt, macOS < 26). Auch bei eingeschaltetem Schalter läuft die KI-Stufe nur bei `.bereit`; sonst bleibt die extraktive Beschreibung.
- `fortschritt()` macht je eingeschalteter Stufe zwei kurze `COUNT`-Abfragen (≈ 1 ms bei 4.000 Karten): nicht in `body` rufen, sondern aus dem Rückruf oder einem `Task`.
- `vorschlaege` mit `vorhanden:` (den Tags aus `app.eintraege`) rufen, nicht ohne: Gerade übernommene Tags stehen sonst für einen Moment noch nicht in der Datenbank und würden als Vorschlag stehen bleiben.
- Die Bildstufe braucht die Vorschau (`.vorschau/<id>.png`). Karten ohne Vorschau werden erst analysiert, wenn `vorschau` gesetzt ist und `aktualisiere(karte:)` oder `starteTagPflege()` läuft – das erledigt Hook c) nach `anreichern`.
- Das Selbsttest-Szenario `-FundusTags` gibt es nicht; wer ein App-Szenario für Screenshots will, braucht einen Eintrag in `Entwicklung.bekannt` (dieser Strang darf die Datei nicht ändern).

## 7. Rückfall (aus, kein Modell, keine Assets)

- **Alles aus** (Standard): kein Modell geladen, keine Tabelle, jeder Einstiegspunkt ohne Wirkung (`vorschlaege`/`aehnlicheKarten` leer, `beschreibung`/`uebernehme` nil, `verwirf` false, `starteTagPflege` startet nichts, `fortschritt` 0 von 0), Volltextsuche und Tags unverändert (getestet).
- **Ausgeschaltet nach Gebrauch**: Die gespeicherten Daten bleiben, werden aber nirgends mehr angezeigt; „Vorschläge löschen“ räumt sie auf.
- **Vision liefert nichts** (Modell fehlt, Fehler): Die Karte gilt nicht als analysiert und wird beim nächsten Lauf neu versucht (`klassifiziere` liefert bei Erfolg immer die ganze Taxonomie; eine leere Liste ist ein Fehler, kein „nichts gefunden“).
- **Vorschau fehlt oder ist kein Bild**: Die Karte wird übergangen, ohne die Warteschlange zu blockieren.
- **Sprache weder Deutsch noch Englisch** (NLTagger): keine Schlagwörter, keine Beschreibung; die Karte gilt als analysiert.
- **Systemmodell nicht bereit** (macOS < 26, Apple Intelligence aus, Modell lädt, Sprache nicht unterstützt): `kiZustand()` nennt den Grund, die KI-Stufe tut nichts, die extraktive Beschreibung bleibt. Die Abbildung jedes Falls ist getestet (`FMBackend.zustand(fuer:deutsch:)`, nur auf macOS 26+, sonst „übersprungen“).
- Es wird nie nachgeladen und nichts gesendet: kein `requestAssets`, kein `PrivateCloudCompute`.

## 8. Messwerte (Mac dieses Laufs, Debug-Build; Release ist schneller)

- **Text**: 6 Karten à ≈ 200–400 Zeichen in 42 ms inklusive Aufbau der Häufigkeitstabelle (≈ 7 ms je Karte); eine einzelne Analyse 4 KB ≈ 20 ms, 30.000 Zeichen (Obergrenze) ≈ 110 ms.
- **Bild** (synthetisch 96×96, mit dem ersten Vision-Aufruf): 3 Bilder in 117 ms (≈ 40 ms je Bild); echte Vorschauen mit 512 px liegen nach der Recherche bei 100–300 ms je Bild. Feature Print 768 Werte, gleiches Bild Abstand 0,0000, Schachbrett gegen Farbhälften 0,99, Grünfläche 0,79; der eigene Abstand stimmt mit `computeDistance` von Vision überein.
- **4.000 Karten in der Bibliothek**: Warteschlange (20 offene Karten finden) ≈ 1,1–1,3 ms, Fortschrittszähler ≈ 0,8 ms, **Ähnlichkeitssuche über 3.992 Vektoren ≈ 5–6 ms** (Accelerate; mit einer einfachen Schleife im Debug-Build ≈ 240 ms), Nachbar-Tags ≈ 5 ms, alles löschen in 16 Seiten à 500 (15.968 Zeilen) mit größter Seite 3 ms.
- **Migration**: Kopie der echten Bibliothek (`--bibliothek-kopie`): Schema wird zweimal angelegt (wiederholbar), Zahlen, Tags, Volltext, `user_version` unverändert, `integrity_check` ok, keine Analyse, im Original keine Tabelle. Demo-Bibliothek (Kopie): 20 Karten Text und 9 Bilder analysiert, wieder gelöscht, alles unverändert.
- **Laufzeit der Tests**: die 18 Tests dieses Pakets zusammen ≈ 4 s; der ganze Lauf mit App-Start ≈ 27 s (Budget 24–45 s, Lebensdauer 180 s). Messzeilen im Log: `SELBSTTEST Messung Tags: …`.

## 9. Grenzen und bekannte Stolperstellen

- **Folgefehler OCR**: siehe Abschnitt 0 a – erst mit dem Hunk in `AppModell.setzeTags` in der App behoben.
- **Sprachen**: Schlagwörter nur für Deutsch und Englisch (NLTagger/Lemmatisierung); die Tabelle der Bildmotive ist deutsch. Das KI-Modell schreibt auf Deutsch.
- **Bildstufe nur für Fotos** (`kategorie = 'bild'`): Dokumente, Logos und Vektorgrafiken bekommen weder Motive noch Farben noch Vektor. Wer das ändern will, passt `Ablage.tagsFilter("bild")` an und hebt die Signatur (`TagAnalyse.signaturBild`). Gemessen wurde nur an Fotos; bei Logos wären „Strand“ und „Berg“ Unsinn.
- **Vision sieht synthetische Bilder anders als Fotos**: Die Tests prüfen darum nie, welches Motiv erkannt wird, sondern nur Form, Farben, Abstände, Speicherung und Fehlerpfade. Die Qualität der Motiv-Tags wurde in der Recherche an echten Fotos gemessen (Schwelle 0,5, höchstens 5, Vorfahren verdrängt, Tabelle von Hand auf 247 Einträge gekürzt).
- **Das echte Systemmodell wird in den Selbsttests nie gefragt** (Dauer, Verfügbarkeit, Ergebnis wären Zufall; die Tests nehmen einen Ersatz-Erzeuger). Der Pfad `FMBackend.beschreibung` ist über die Zustandsabbildung abgesichert und wurde **einmal von Hand** ausgeführt (temporärer Test, danach gelöscht; Mac mit macOS 27, Apple Intelligence bereit): direkter Aufruf `TagKI.beschreibung(fuer:)` 2,8 s (kalt), über die Facade (Schalter an, Vorwärmen, Warteschlange, Speichern) 1,5 s; Antwort 235 Zeichen, Deutsch, eher stichwortartig als in ganzen Sätzen; `beschreibung(fuer:)` lieferte `ki == true` mit Kennzeichnung. Wer das wiederholen will, registriert kurz einen Test, der `TagKI.beschreibung(fuer:)` ruft. Das Kontextfenster ist unter macOS 26 4.096 Token; 3.000 Zeichen Eingabe lassen Luft.
- **Zwei Quellen, ein Tag**: Schlägt ein Tag zwei Quellen vor, bleibt der höhere Wert; läuft die stärkere Quelle neu, geht der schwächere Vorschlag erst mit dem nächsten Lauf der schwächeren Stufe wieder ein. Folge: ein Chip kann kurz fehlen, nie doppelt erscheinen (Dedupe ohne Groß-/Kleinschreibung).
- **Undo einer Kartenlöschung** bringt die verworfenen Vorschläge nur zurück, solange die App nicht neu gestartet wurde (und höchstens 2000 gelöschte Karten lang): Der Merker steht im Speicher wie der Undo-Stapel (`p0-basis.md` Kapitel 2.1).
- **Tags ähnlicher Karten** werden beim Anzeigen berechnet (nicht gespeichert; höchstens 5 Nachbarn, Abstand ≤ 0,55 = klar dasselbe Motiv) und sind nur bei eingeschalteter Bildstufe sichtbar.
- **Grenze der Ähnlichkeitssuche (Befund der Prüfung, teilweise umgesetzt):** `tagsAehnliche` vergleicht die Bildvektoren weiter einzeln im Ablage-Actor (Brute Force). Ab etwa 12.000 Bildvektoren hält ein Aufruf den Actor länger als 20 ms (15.000: rund 23 ms; Messung der Prüfung, hier nicht erneut gemessen). Durch die gebündelten Karten-Meldungen (höchstens eine je Sekunde) und das Neuladen nur bei Treffer auf die gezeigte Karte läuft er höchstens einmal je Sekunde und bei jeder Auswahl im Inspektor, nicht mehr je analysierter Karte. Wer das ganz beseitigen will: die Vektoren als flache Float-Matrix im Dienst halten (wie `SemantikIndex`), mit vDSP vergleichen und nur bei Änderung neu aufbauen (Hinweis `shortcut:` an der Funktion).
- **Zwei Macs an einer synchronisierten Bibliothek**: Vektoren und Vorschläge liegen in der Bibliotheksdatei; Revisionen sind festgenagelt, ein Mac mit älterem macOS ohne Revision 2 würde keinen Vektor schreiben (Vision liefert nichts → Karte bleibt offen). Rechenzeit, keine Daten, gehen verloren.
- **Hinweis für alle Stränge – FTS5 und `integrity_check`**: Eine länger offene Verbindung meldet nach Schreibzugriffen einer anderen fälschlich `fts5: checksum mismatch for table "volltext"` (zwischengespeicherter FTS5-Zustand; nach jeder Suche wieder ok, auf einer frischen Verbindung ok; mit dem sqlite3-Modul von Python nachgestellt). Wer in einem Test die Integrität prüft, öffnet dafür eine **frische** `Datenbank(pfad:)` (`tagsIntegritaet` in `SelbsttestsTags.swift`).
- Die Warnungsprüfung `Neue Projektwarnungen: 0` in `Werkzeuge/dev-build.sh` war unter `/private/tmp/…` blind (siehe `p3-semantik.md`; in der Kopie „gesamt“ korrigiert, dort ist sie aussagekräftig). Dieses Paket fügt keine Warnung hinzu (alle Dateien einmal vollständig neu übersetzt und geprüft; in der Zusammenführung Debug und Release sauber neu gebaut: nur die zwei bekannten Warnungen in `AppModell`).
