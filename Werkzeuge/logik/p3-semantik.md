# Paket 3 – Bedeutungssuche (semantische Suche, Opt-in)

Findet Karten nach Bedeutung, nicht nur nach Wörtern („Preisangebot Kleidergeschäft“ findet „Angebot Modehaus Lindner.pdf“). Rechnet vollständig auf dem Mac mit dem System-Sprachmodell (`NLContextualEmbedding`, lateinisches Modell, ab macOS 14), ohne Netz. **Opt-in, standardmäßig AUS**: Solange `semantikAktiv` nicht gesetzt ist, lädt nichts ein Modell, schreibt nichts in die Bibliothek und ändert sich kein Verhalten der App. Fehlt das Modell, gibt es keine Vektoren oder ist die Funktion aus, bleibt alles bei der Volltextsuche (FTS5), unverändert und getestet.

Gebaut und getestet: Debug und Release grün (keine neuen Projektwarnungen), 14 Selbsttests `Semantik/…` (alle 25 Tests der Läufe grün, Demo-Bibliothek und Kopie der echten Bibliothek), Migration mit der Kopie der echten Bibliothek ohne `vektor`-Tabelle im Original. **Nicht angebunden**: Es gibt keine Oberfläche; die Anbindung steht in Abschnitt 6 (Datei, Stelle, Code).

| Datei | Inhalt |
|---|---|
| `Fundus/Logik/Semantik/Semantik.swift` | `enum Semantik`: reine Funktionen (Einbettungstexte, Hash, Abgleichsentscheidung, Float↔Data, zentrierter Kosinus mit Accelerate, Top-k, RRF, FTS-ODER-Anfrage, Drosselfaktor) und `SemantikIndex` (Matrix + Schwerpunkt im Speicher) |
| `Fundus/Logik/Semantik/SemantikEinbettung.swift` | `actor SemantikEinbettung`: das System-Modell, seriell, eine geteilte Instanz (`.geteilt`); `requestAssets` wird NIE aufgerufen |
| `Fundus/Logik/Semantik/Bedeutungssuche.swift` | `actor Bedeutungssuche`: die Facade (Einstellung, Hintergrundpflege, Suche, Zähler, Löschen) und `SemantikFortschritt` |
| `Fundus/Speicher/Ablage+Semantik.swift` | `extension Ablage`: Tabelle `vektor` (Muster aus `p0-basis.md`), kleine Lese-/Schreibaufrufe, ODER-Volltext, `semantikTreffer` |
| `Fundus/Debug/SelbsttestsSemantik.swift` | 10 Tests (Rechnen, Einbettung, Speicher, Aus, Rückfall, Pflege, Drosselung/Abbruch/Ausschalten, Suche, Matrix-Frist, Selbstheilung) |
| `Fundus/Debug/SelbsttestsSemantikMessung.swift` | 4 Tests (Qualität MRR, Leistung 10.000 Karten, große Texte, Migration auf einer Kopie) |
| `Fundus/Debug/SelbsttestsSemantikDaten.swift` | 28 erfundene Karten und 51 Anfragen (nur Daten) |
| `Fundus/Debug/SelbsttestsLogikZ.swift` | zwei Anmeldezeilen in `gruppenLogikZ()` |

## 1. Einstiegspunkte (`Bedeutungssuche`, eine Instanz je geöffneter Bibliothek)

Alle Methoden sind Actor-Methoden und werden von außen mit `await` gerufen (`async` steht nur dort, wo sie selbst warten).

```swift
let semantik = Bedeutungssuche(ablage: ablage)   // Standard: SemantikEinbettung.geteilt, UserDefaults.standard
static let schluesselAktiv = "semantikAktiv"     // Bool, Standard false

nonisolated var aktiviert: Bool                  // ohne await lesbar
func setzeAktiviert(_ an: Bool) async            // schreibt den Schalter; an: Pflege starten; aus: Pflege beenden, Modell entladen, Speicher-Index verwerfen (Vektoren bleiben)
func verfuegbar() async -> Bool                  // Sprachmodell da? Aus: prüft nur die Sprachdaten (lädt nichts); an: lädt das Modell (einmalig 50–650 ms) und sagt, ob es ladbar ist
func zaehler() async -> (erfasst: Int, gesamt: Int)   // „n von m Karten erfasst“; gesamt = max(erfasst, Zahl der einbettbaren Karten laut letztem Abgleich; davor grob: Karten mit `indiziert = 1`)
func beobachteFortschritt(_ nehmer: (@Sendable (SemantikFortschritt) -> Void)?) async   // nach dem Abgleich, alle 10 Karten und am Ende (laeuft: false, auch nach Abbruch); Hintergrund-Executor
func starteSemantikPflege(pause: Duration = .milliseconds(20)) async    // tut nichts bei aus oder wenn schon eine läuft
func stoppeSemantikPflege() async                // wartet höchstens auf die gerade laufende Karte (≈ 30 ms)
func warteAufPflege() async; var laeuft: Bool    // (Tests, Diagnose)
func aktualisiere(karte id: Int) async           // eine Karte sofort auf Stand bringen (≈ 15–55 ms); tut nichts bei aus
func suche(_ text: String, limit: Int = 8, ausser: Set<Int> = []) async -> [(eintragID: Int, rang: Int)]?
func aehnliche(zu text: String, k: Int = 50) async -> [(id: Int, wert: Float)]?   // nur Bedeutung; wert nie anzeigen
func loescheAlles() async; func berechneNeu(pause:) async   // Vektoren löschen (in Seiten à 500) bzw. löschen und neu rechnen (nur bei an)
func invalidiere() async                         // Matrix im Speicher verwerfen (nur nötig nach fremden Änderungen an `vektor`)
```

- `suche` liefert **Rang statt Prozent** (1 = beste), höchstens `limit` Karten ohne die IDs in `ausser`. `nil` heißt: keine Bedeutungssuche möglich (aus, kein Modell, noch keine Vektoren, leere Anfrage) – die Oberfläche zeigt dann nur die gewohnten Treffer. Eine leere Liste heißt: möglich, aber nichts Passendes (oder `limit` 0). Es gibt keinen Schwellenwert (Werte sind niedrig und eng; Messreihe der Recherche); ein Fremdtreffer kann auf den unteren Rängen stehen.
- Die Hybridsuche fusioniert zwei Ranglisten (je 50) per Reciprocal Rank Fusion (k = 60): Bedeutung (zentrierter Kosinus gegen den Schwerpunkt der Bibliothek, zur Anfragezeit berechnet) und ODER-Volltext (`"wort"*` je Wort ≥ 3 Zeichen, ohne Füllwörter, höchstens `Semantik.maxOderBegriffe` = 6 – bei mehr bleiben die längsten, in der Reihenfolge der Anfrage; nach bm25: 12 Begriffe hielten die Ablage bei 50.000 Karten gut 40 ms, die Bedeutung trägt den Rest). Gleichstand: kleinere ID.
- **Anfragen entprellen.** Jede Suche kostet den Ablage-Actor bis zu 20–40 ms (ODER-Volltext bei 50.000 Karten) und das Modell ≈ 8 ms (Anfrage einbetten): Die Oberfläche ruft `suche` erst, wenn die Eingabe etwa 250 ms ruht, nicht bei jedem Tastendruck, und verwirft die Antwort einer überholten Anfrage. Ein Ergebnis-Cache je Anfragetext ist nicht gebaut (er müsste bei jedem Schreibzugriff der Pflege verfallen).
- `Ablage.semantikTreffer(_ ids: [Int]) -> [GlobalTreffer]` macht aus den IDs die Zeilen der ⌘K-Liste (in der Reihenfolge der IDs; Leinwandname inklusive).

## 2. Threading

- **Keine Methode läuft im Haupt-Thread** (alles `async` auf Actor-Executoren; ein `await` aus dem Main-Actor blockiert die Oberfläche nicht). Die Pflege läuft als `Task(priority: .utility)`.
- Drei Actors: `Bedeutungssuche` (Facade, hält Matrix, Zähler, Pflege-Task), `SemantikEinbettung` (EIN seriell benutztes Modell; zwei Threads auf einer Instanz stürzen ab – gemessen), `Ablage` (nur kurze Aufrufe).
- **Die Rechenarbeit liegt nie in der Ablage**: Der Abgleich liest Karten in Seiten (`Semantik.seitenGroesse` = 10, Textanfang `substr(…,1,2000)`); Texte, Hash und Entscheidung (`Semantik.pruefe`) rechnet die Facade; die Ablage sieht je Karte ein kurzes `INSERT`. Eine Abgleichseite belegt die Ablage ≈ 0,1 ms plus ≈ 0,2 ms je MB Volltext der Karten darauf (SQLite liest den ganzen Wert); eine Seite bleibt also unter 20 ms, solange ihre 10 Karten zusammen ≤ 100 MB Volltext haben. Gemessen (10.000 Karten à 2 KB): Median 0,08 ms, größte 0,2 ms; gleichzeitige Aufrufe anderer Teile während der Pflege: 99 % unter 0,1 ms, größter Einzelwert 2 ms.
- Eine Suche wartet bei laufender Pflege höchstens auf die gerade laufende Karten-Einbettung (≈ 30 ms), weil das Modell seriell ist.
- **Matrix im Speicher und die Pflege.** Die Pflege schreibt fortlaufend Vektoren (bei 50.000 Karten über eine Stunde); würde jede Suche deshalb die ganze Matrix neu lesen, kostete das bis zu 150 ms und 300 MB Spitze je Suche. Darum macht das Schreiben der Pflege den Index nur „weich“ veraltet: Während die Pflege läuft, wird er höchstens alle 30 s neu gebaut (`Bedeutungssuche(…, indexFrist:)`, Standard 30 s), nach dem Ende der Pflege immer. Eigene Eingriffe des Nutzers (`aktualisiere(karte:)`, Aus/An, `loescheAlles`, `invalidiere()`) gelten sofort. Folge: Bei der ERSTEN Pflege einer großen Bibliothek sehen Suchen einen bis zu 30 s alten Stand (die zuletzt erfassten Karten tauchen verzögert auf); Test `Semantik/Index: Suchen während der Pflege …`.
- Auch der Abgleich (Phase 1, ohne Einbettung) legt alle 20 Seiten die Pause ein (×4 Energiesparmodus, ×8 Hitze); bei 50.000 Karten rechnete er sonst rund 4 s ohne Atempause auf einem Kern.
- Die Pflege ist abbrechbar (`stoppeSemantikPflege`, Ausschalten) und selbstheilend: Jeder Start gleicht ALLE Karten mit Volltext seitenweise ab (Text-Hash, Modellkennung) und zieht Fehlendes, Veraltetes und Fremdes nach; Gespeichertes bleibt, ein späterer Start macht dort weiter. Die Drosselung: `pause` je Karte (20 ms), ×4 im Energiesparmodus, ×8 ab `thermalState` serious (multipliziert sich).

## 3. Daten

```sql
CREATE TABLE IF NOT EXISTS vektor(
  eintrag_id INTEGER PRIMARY KEY REFERENCES eintrag(id) ON DELETE CASCADE,
  modell TEXT NOT NULL,      -- "nlctx-<8 Zeichen Modell-ID>-r<Revision>-d<Dimension>-k<Rezept>"
  dim INTEGER NOT NULL,
  daten BLOB NOT NULL,       -- dim × Float32, L2-normiert (512 × 4 = 2 KB)
  quellhash TEXT NOT NULL,   -- SHA-256 (CryptoKit), erste 8 Byte als 16 Hexzeichen, über den Einbettungstext
  stand REAL NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS vektor_modell ON vektor(modell);
```

- Angelegt über `stelleSchemaSicher` (P0) und **erst bei Gebrauch** (Pflege, Einzelkarte, Schreiben); Lesen und die Funktion bei „aus“ legen sie nie an. Eine Bibliothek, in der die Funktion nie an war, hat also keine Tabelle (im Test mit der Kopie der echten Bibliothek geprüft). Version 1.2 ignoriert die Tabelle; sie ist abgeleitet und jederzeit neu berechenbar.
- Der Kartenvektor ist das normierte Mittel zweier Einbettungen: Kopf (Name ohne Dateiendung · Tags · Kommentar, je Feld ≤ 120 Zeichen) und Kopf + erste 300 Zeichen des Volltexts (Rezept `Semantik.rezept` = 1; Änderung des Rezepts macht alle Vektoren „veraltet“ und löst Neuberechnung aus).
- Karten ohne mindestens 3 Wörter mit je ≥ 3 Buchstaben (IMG_0231.jpg, Screenshot …, leere Dokumente) bekommen **keinen** Vektor und gelten nie als „veraltet“; sie bleiben über die Volltextsuche auffindbar.
- Löschen einer Karte (und das Ersetzen des Inhalts beim Rückgängigmachen) entfernt den Vektor über `ON DELETE CASCADE`. Undo bringt die Karte ohne Vektor zurück; die Pflege holt ihn nach (oder `aktualisiere(karte:)` nach `neuIndiziere`).
- Die Bibliotheksdatei wächst um ≈ 4 KB je Karte (ein 2-KB-Vektor füllt mit seiner Zeile eine ganze 4-KB-Seite; 10.000 Karten ≈ 41 MB, mit SQLite nachgemessen). Beim Löschen schrumpft sie nicht, solange kein `VACUUM` läuft.

## 4. UserDefaults

| Schlüssel | Typ | Standard | Wirkung |
|---|---|---|---|
| `semantikAktiv` | Bool | `false` | Funktion an/aus. Nur über `Bedeutungssuche.setzeAktiviert` setzen (siehe Falle unten). Tests schalten nie `.standard` um: Sie verwenden eine flüchtige Suite (`semantikMitEinstellungen(an:in:)`, am Ende `removePersistentDomain`) und übergeben sie der Facade. |

**Hinweis für alle Tests mit `UserDefaults(suiteName:)`:** Eine Suite mit bloßem Namen legt in `~/Library/Preferences` eine Plist an, die auch nach `removePersistentDomain` als leere Datei (`{}`) stehen bleibt – und das System schreibt sie nach dem Löschen der Datei noch einmal neu (gemessen: 153 Reste nach rund 25 Läufen). Darum ist der Suite-Name hier ein **absoluter Pfad im Testordner** (`<Testordner>/einstellungen`): Die Plist liegt dann im Testordner (`basisTestordner`) und verschwindet mit ihm; in `~/Library/Preferences` entsteht nichts. Seit der Zusammenführung halten alle Tests aller Stränge diese Regel; der letzte Test des Laufs (`Testhygiene`) schlägt an, wenn doch eine neue Datei mit „fundus“ oder „selbsttest“ im Namen entsteht.

## 5. Rückfall (Funktion aus, Modell fehlt, keine Vektoren)

- **Aus**: kein Modell geladen, keine Tabelle, jede Methode ohne Wirkung (`suche`/`aehnliche` → nil), Volltextsuche unverändert.
- **Modell fehlt** (Assets nicht installiert, Laden scheitert, Sprache ohne Modell): `SemantikEinbettung.modell()` bleibt nil (Fehlschlag wird gemerkt), Pflege tut nichts, `suche` → nil. Getestet mit einer Sprache ohne Modell (`.hebrew`) und, auf Macs ohne Sprachdaten, mit `uebersprungen("kein Sprachmodell")`.
- **Ohne FTS5** (Ersatztabelle): der ODER-Volltext liefert eine leere Liste, die Bedeutung läuft allein.
- Es wird nie nachgeladen: `requestAssets` kommt im Code nicht vor (nur im Kommentar), es gibt keinen Netzzugriff.

## 6. Anbindung durch die Oberflächen-Integration (nicht von mir umgesetzt)

Alles in `Fundus/App/AppModell.swift`, `Fundus/UI/Schnellsuche.swift`, `Fundus/UI/Einstellungen.swift` (gehören nicht zu diesem Strang). Zeilennummern ungefähr.

**a) Zustand** (`AppModell`, neben `ocrAktiv` ≈ 74 und `paletteTreffer` ≈ 37):

```swift
@Published var semantikAktiv: Bool                 // init (neben ocrAktiv ≈ 231): UserDefaults.standard.bool(forKey: Bedeutungssuche.schluesselAktiv)
@Published var semantikFortschritt = SemantikFortschritt(erfasst: 0, gesamt: 0, laeuft: false)
@Published var semantikModellDa: Bool?             // nil = noch nicht geprüft
@Published var paletteBedeutungAb: Int?            // Index in paletteTreffer, ab dem die Bedeutungs-Treffer beginnen
private(set) var semantik: Bedeutungssuche?        // eine je geöffneter Bibliothek
```

**b) Bibliothek öffnen** (`oeffne(ort:)`, direkt nach `ablage = neu` ≈ 329):

```swift
await semantik?.stoppeSemantikPflege()             // NICHT setzeAktiviert(false): Das schaltet die Einstellung aus
await semantik?.beobachteFortschritt(nil)
let s = Bedeutungssuche(ablage: neu)               // Standard: gemeinsames Modell, UserDefaults.standard
semantik = s
await s.beobachteFortschritt { [weak self] f in Task { @MainActor in self?.semantikFortschritt = f } }
await s.starteSemantikPflege()                     // tut nichts, solange die Funktion aus ist
```

**c) Karte geändert** (`anreichern` ≈ 821–853): Vor den drei `Task.detached` `let semantik = self.semantik`, und in allen drei **nach** `setzeInhalt` und **außerhalb** von `indexDrossel.mit { … }` (die Einbettung dauert ≈ 30 ms und soll keinen der 3 Drossel-Plätze halten):

```swift
Task.detached(priority: .utility) {                // Weblink (ohne Drossel)
    await ablage.setzeInhalt(e.id, name: e.name, inhalt: text)
    await semantik?.aktualisiere(karte: e.id)
}
Task.detached(priority: .utility) {                // Ordner extern und Dateien: nach dem Block
    await self.indexDrossel.mit { /* … wie bisher … await ablage.setzeInhalt(…) */ }
    await semantik?.aktualisiere(karte: e.id)
}
```

`setzeTags`, `bearbeiteWeblink` und `setzeWeblinkTitel` laufen schon über `anreichern` und sind damit abgedeckt. Zusätzlich nötig, wo es einen Pfad **ohne** `anreichern` gibt: `Ablage.setzeKommentar` (hat heute keinen Aufrufer; wer es anbindet, ruft danach `await semantik?.aktualisiere(karte: id)`; auf Dateikarten berührt ein Kommentar den Volltext nie) und optional nach `dupliziereEintrag` (Duplikat bekommt sonst erst beim nächsten Pflegelauf seinen Vektor). Alles Übrige (Umbenennen, Undo, ältere App-Version, Modellwechsel) fängt der Abgleich der Pflege beim nächsten Start auf.

**d) Schnellsuche ⌘K** (`paletteSucheAnstossen` ≈ 1866; in `oeffnePalette` und beim leeren Text zusätzlich `paletteBedeutungAb = nil`). Ein zweiter Block „Ähnliche Bedeutung“ **unter** den gewohnten UND-Treffern, in derselben Liste (Pfeiltasten und `springeZu` bleiben unverändert):

```swift
Task {
    try? await Task.sleep(nanoseconds: 150_000_000)   // Debounce
    guard token == palToken else { return }
    var treffer = await ablage.globalSuche(text)
    var bedeutungAb: Int?
    if let semantik, semantik.aktiviert,
       let gefunden = await semantik.suche(text, limit: 8, ausser: Set(treffer.map(\.id))), !gefunden.isEmpty {
        let weitere = await ablage.semantikTreffer(gefunden.map(\.eintragID))
        if !weitere.isEmpty { bedeutungAb = treffer.count; treffer += weitere }
    }
    if token == palToken { paletteTreffer = treffer; paletteBedeutungAb = bedeutungAb }
}
```

In `Schnellsuche.liste` vor der Zeile `i == app.paletteBedeutungAb` eine Kopfzeile, die Höhe um ≈ 28 vergrößern; keine Prozentwerte anzeigen:

```swift
if i == app.paletteBedeutungAb {
    Text("Ähnliche Bedeutung").font(Design.grotesk(10.5, gewicht: .semibold)).foregroundStyle(Design.paneelInhalt)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 2)
}
```
(Die Leinwand-Filtersuche `ablage.suche` bleibt unverändert. Hat die UND-Liste viele Treffer, liegt der Block unterhalb des sichtbaren Bereichs; ggf. die UND-Liste bei vorhandenem Block auf ≈ 12 Zeilen kürzen.)

**e) Einstellungen** (`EinstellungenView`, neue `Section` nach „Indizierung“; Vorlage ist der OCR-Schalter):

```swift
Section("Bedeutungssuche") {
    Toggle("Nach Bedeutung suchen (Karten mit ähnlichem Sinn finden, nicht nur mit gleichen Wörtern)",
           isOn: Binding(get: { app.semantikAktiv }, set: { app.setzeSemantikAktiv($0) }))
    if app.semantikAktiv { Text(app.semantikStatusText) }
    HStack {
        Button("Neu aufbauen") { app.semantikNeuAufbauen() }.disabled(!app.semantikAktiv)
        Button("Bedeutungsdaten löschen") { app.semantikLoeschen() }   // immer da, auch bei ausgeschalteter Funktion: Die Daten bleiben dann in der Bibliothek liegen
    }
    Text("Rechnet vollständig auf diesem Mac mit dem in macOS enthaltenen Sprachmodell; es wird nichts gesendet und nichts aus dem Netz geladen. "
         + "Die Bedeutungsdaten liegen in der Bibliotheksdatei (ca. 4 KB je Karte) und lassen sich jederzeit löschen.")
        .font(Design.grotesk(11)).foregroundStyle(Design.gedaempft)
}
```

```swift
// AppModell
func setzeSemantikAktiv(_ an: Bool) {
    semantikAktiv = an
    guard let semantik else { UserDefaults.standard.set(an, forKey: Bedeutungssuche.schluesselAktiv); return }
    Task { await semantik.setzeAktiviert(an); await aktualisiereSemantikStatus() }   // NICHT nur @AppStorage: Sonst startet/stoppt nichts
}
func aktualisiereSemantikStatus() async {          // beim Erscheinen der Einstellungen und bei jedem Fortschritt (laeuft == false) aufrufen
    guard let semantik else { return }
    semantikModellDa = await semantik.verfuegbar()
    let z = await semantik.zaehler()
    semantikFortschritt.erfasst = z.erfasst; semantikFortschritt.gesamt = z.gesamt
}
var semantikStatusText: String {
    if semantikModellDa == false { return "Das Sprachmodell ist auf diesem Mac nicht installiert – die Suche bleibt bei gleichen Wörtern." }
    return "\(semantikFortschritt.erfasst) von \(semantikFortschritt.gesamt) Karten erfasst" + (semantikFortschritt.laeuft ? " …" : "")
}
func semantikNeuAufbauen() { guard let semantik else { return }; Task { await semantik.berechneNeu() } }
func semantikLoeschen() { guard let semantik else { return }; Task { await semantik.loescheAlles(); await aktualisiereSemantikStatus() } }
```

**Fallen bei der Anbindung**

- Den Schalter immer über `await semantik.setzeAktiviert(neu)` setzen; mit `@AppStorage` allein startet das Einschalten keine Pflege und das Ausschalten beendet sie nicht und entlädt das Modell nicht. Beim Wechsel der Bibliothek nur `stoppeSemantikPflege()` rufen, nie `setzeAktiviert(false)`.
- `SemantikEinbettung.geteilt` ist die EINE Instanz der App; die Tag-Vorschläge (Paket 4, ebenfalls Strang Z) nehmen dieselbe und rufen kein eigenes `NLContextualEmbedding`. `setzeAktiviert(false)` entlädt sie; Paket 4 lädt dann beim nächsten Aufruf selbstständig nach (`modell()` lädt bei Bedarf, 50–650 ms).
- `zaehler()` und `verfuegbar()` laden bei „an“ das Modell, wenn es noch nicht geladen ist: nur mit `await` aus einem `Task` rufen, nie in einer Berechnung der Oberfläche (`body`), und nicht bei jeder Fortschrittsmeldung.
- `gesamt` bleibt bis zum nächsten Abgleich auf dem alten Stand (neue Karten erhöhen es erst beim nächsten Pflegestart); darum zeigt `zaehler()` `max(erfasst, gesamt)`.
- Gleichzeitige Suchen bei kalter Matrix (nach dem Einschalten, ≈ 20–30 ms bei 10.000 Karten) warten alle auf dieselbe Ladung (getestet: vier gleichzeitige Suchen, eine Ladung, vier Ergebnisse). Wird währenddessen ein Vektor geschrieben, kann ein einzelnes Ergebnis ihn noch nicht enthalten; die nächste Suche lädt neu.
- Das Selbsttest-Szenario `-FundusSemantik` gibt es nicht; wer ein App-Szenario für Screenshots will, braucht einen Eintrag in `Entwicklung.bekannt` (dieser Strang darf die Datei nicht ändern).

## 7. Messwerte (Mac dieses Laufs, Debug-Build, Median/größter Wert)

- **Qualität** (MRR, 45 Anfragen an 28 erfundene Karten, kein Mindestwert erzwungen): FTS-UND **0,18** | FTS-ODER **0,42** | nur Bedeutung **0,74** | Hybrid **0,76** (Recherche: 0,18 | 0,42 | 0,74 | 0,75). Je Anfragetyp (Hybrid): Umschreibungen 0,77, Wortanfragen 1,00, Englisch↔Deutsch 0,38, Mischfälle 0,78.
- **Leistung, 10.000 Karten** (je ≈ 2 KB Volltext): Abgleich in 1000 Seiten 1,5 s gesamt, Ablage je Seite Median 0,08 / größte 0,2 ms; Vektoren laden + Matrix + Schwerpunkt ≈ 20–27 ms; Ranking (zentriert, Top-50) Median ≈ 4–5 ms; **Suche warm Median ≈ 13 ms** (davon Anfrage einbetten ≈ 8 ms), **kalt ≈ 33 ms** (mit Laden der Matrix), größter ≈ 15 ms; Pflege über 10.000 Karten (40 neu eingebettet) ≈ 2,5–3,6 s, andere Ablage-Aufrufe währenddessen 99 % ≈ 0,1 ms, größter Einzelwert 0,1–2,3 ms über sieben Läufe; alle Vektoren löschen in 20 Seiten à 500: 20 ms gesamt, größter Aufruf 1,3 ms.
- **Große Texte** (2/8/20 MB Volltext in einer Karte): Einzelkarte 0,4 / 1,4 / 3,4 ms, Abgleichseite 6,0 / 4,8 / 3,4 ms (≈ 0,2 ms je MB).
- **Laufzeit der Tests**: die 14 Semantik-Tests zusammen ≈ 20–28 s (10.000-Karten-Test ≈ 10–12 s, Rest je ≤ 5 s); der gesamte Selbsttestlauf aller Pakete braucht inzwischen mehrere Minuten (150 Tests, auf einem belasteten Mac 3 bis 6 Minuten): `Werkzeuge/dev-run.sh --lebensdauer 480 -- -FundusSelbsttest …` verlängert die Standard-Lebensdauer von 180 s, sonst bricht `dev-run.sh` mit Exit 6 ab.
- Die Testmessungen stehen im Log als `SELBSTTEST Messung Semantik: …` (Zeilen, die nicht `ok`/`FEHLER` melden).

## 8. Grenzen und bekannte Stolperstellen

- Das Sprachmodell ist **maschinenabhängig**: nur geprüft auf Apple Silicon unter macOS 27; macOS 14/15 und Intel sind ungeprüft (das Modell gibt es seit 14.0; die Revision kann sich je Mac unterscheiden). Wer zwei Macs mit unterschiedlicher Modellrevision an einer synchronisierten Bibliothek hat, ersetzt die Vektoren abwechselnd (Primärschlüssel `eintrag_id`, eine Zeile je Karte) – das kostet Rechenzeit, aber keine Daten; die Tabelle gehört zur Bibliotheksdatei.
- **Schwach**: Englisch↔Deutsch (MRR 0,31 nur Bedeutung / 0,38 Hybrid), sehr kurze Kommentare (verdünnen sich), Karten ohne Text (kein Vektor). **Kein Schwellenwert**: Es gibt immer Treffer, auch bei Unsinn; darum rangbasiert, höchstens 8 unter „Ähnliche Bedeutung“, nie Prozent anzeigen.
- **Beschädigte Vektoren**: Zeilen mit NaN oder unendlichen Werten werden beim Laden der Matrix ignoriert (`Semantik.vektor` liefert nil); die Wurzeln der Abstandsrechnung sind nach unten begrenzt (1e-6), damit ein Index aus lauter gleichen Vektoren (z. B. fünf gleiche Karten) keine NaN-Werte ergibt (Test `Semantik/Rechnen`, Block 2b).
- **Keine Mindestgröße des Index**: Die Suche ist rangbasiert und liefert auch bei einer Karte oder fünf gleichen Karten ein Ergebnis; bei sehr kleinen Bibliotheken (unter etwa 20 Karten) ist der Schwerpunkt aber instabil und die Reihenfolge kaum aussagekräftig. Die Oberfläche kann den Abschnitt „Ähnliche Bedeutung“ dann ausblenden (`await semantik.zaehler().erfasst`).
- Das System-Modell liest nur 256 Token (≈ 570 Zeichen Deutsch): Der Anfang des Texts zählt, nicht das Ende.
- Die Sprachdaten kommen vom System; es gibt bewusst keinen „Sprachdaten laden“-Knopf (`requestAssets` braucht das Netz). Fehlen sie, zeigt die Statuszeile das an.
- Eine Seite des Abgleichs belegt die Ablage ≈ 0,1 ms + 0,2 ms je MB Volltext. Die Textextraktion lässt bis zu 60 MB Office-XML zu, PDFs unbegrenzt: 10 aufeinanderfolgende Karten mit je > 10 MB Volltext würden die Ablage einmal 20–40 ms belegen (nur andere Datenbankzugriffe merken das, die Oberfläche nicht). Wer das ausschließen will, kürzt den Volltext beim Speichern oder liest den Textanfang über `sqlite3_blob_open` (nicht gebaut).
- Eine Messung von außen (Zeit zwischen Aufruf und Rückkehr des `await`) zeigte in zwei von sieben Läufen einzelne Werte von 29–50 ms bei sonst 0,1 ms. Im Actor selbst gemessen (also einschließlich des SQLite-Aufrufs) liegt das Maximum bei ≈ 0,3 ms; der Datenbankaufruf war demnach nicht die Ursache, die Verzögerung entstand außerhalb (Scheduling des Systems; nicht weiter untersucht). Der Test erzwingt deshalb das Maximum im Actor und für die gleichzeitigen Aufrufe während der Pflege das 99-%-Quantil unter 20 ms.
- Zu Gleichzeitigkeit: Schnelles Aus/An während der Pflege ist abgesichert und getestet (`setzeAktiviert` startet nach dem Ausschalten neu, falls der Schalter inzwischen wieder an ist).
- Bei Weblinks stehen Name und Kommentar im Kopf und noch einmal im Volltext (`AppModell.anreichern` schreibt Name, Adresse und Kommentar hinein), die Adresse zählt als Text: Das verwässert den Vektor leicht (nicht gemessen).
- Hinweis für alle Stränge (damals): Die Warnungsprüfung `Neue Projektwarnungen: 0` in `Werkzeuge/dev-build.sh` war unter `/private/tmp/…` blind (sie filterte auf den physischen Pfad `/private/tmp/…`, xcodebuild meldet `/tmp/…`). In der Kopie „gesamt“ ist das Gate korrigiert (`LOGROOT="${ROOT#/private}"` in `Werkzeuge/dev-build.sh`, vom Orchestrator): „Neue Projektwarnungen: N“ ist dort aussagekräftig (Basis = die zwei bekannten Warnungen in `AppModell`, `makeIterator` und `rasterWeite`). Die Basisdatei wird nie neu gesetzt (`--basis-neu` nicht benutzen).
