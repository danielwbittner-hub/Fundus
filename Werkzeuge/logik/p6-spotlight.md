# Paket 6 – Spotlight und App Intents (Opt-in, Standard AUS)

Karten und Leinwände einer Sammlung auf Wunsch in den systemweiten Spotlight-Index geben (nur Titel, Schlagworte und eine Kurzbeschreibung, auf einen eigenen Unterschalter hin ein kleines Vorschaubild), einen Spotlight-Treffer in FUNDUS öffnen und fünf Aktionen mit drei Sprachbefehlen für Kurzbefehle, Siri und Spotlight (App Intents) anbieten. **Alles ist je Sammlung und je Mac eingeschaltet** (UserDefaults, nie in der Datenbank – eine per Nextcloud gespiegelte Sammlung soll auf einem anderen Mac nicht still „an“ sein) und **standardmäßig AUS**. Ohne Oberfläche: Schalter, Löschknöpfe und die Anbindung an `AppModell`/`FundusApp` baut die Oberflächen-Integration (Kapitel 7, mit übersetzungsgeprüftem Code). **In `Fundus/App/`, `UI/`, `Leinwand/` und `project.yml` ist nichts geändert.** Ohne die Anbindung bleibt die App wie sie ist: Nichts geht an Spotlight, und die Aktionen in Kurzbefehle antworten nur mit „ausgeschaltet“.

Getestet: 20 Selbsttests `Spotlight/…` (Kapitel 8), Debug und Release grün, Gesamtlauf 63 von 63 Tests auf der Demo-Sammlung **und** auf der Migrationskopie der echten Bibliothek (Zählungen und `integrity_check` unverändert, `journalMode` weiter `wal`, Prüfsummen der Kopie vorher/nachher gleich; die sechs Tests, die in den Spotlight-Index der Dev-App schreiben würden, entfallen dort ausdrücklich). Im Release-Binary stehen keine Testnamen und keine Debug-Schalter (15 Muster, alle 0 Treffer). Die App-Intents-Metadaten (`Metadata.appintents`) entstehen ohne Warnung und ohne Fehler.

| Datei | Inhalt |
|---|---|
| `Fundus/Logik/Spotlight/SpotlightLogik.swift` | reine Logik ohne Systemaufrufe: `SpotlightZeile`, `SpotlightZiel`, `SpotlightSchluessel` (UserDefaults), `SpotlightLogik` (Kennungen, Anzeigetitel, Kurzbeschreibung, Fingerabdruck, `abgleich`, `brauchtVollaufbau`, `istFluechtig`) |
| `Fundus/Logik/Spotlight/SpotlightIndex.swift` | `actor SpotlightIndex`: alle CoreSpotlight-Aufrufe, `suchobjekt` (reine Zusammenstellung), `miniatur` (256 px, JPEG) |
| `Fundus/Logik/Spotlight/SpotlightDienst.swift` | `@MainActor SpotlightDienst` (die Fassade, `ObservableObject`), Protokoll `SpotlightAppZugang`, `SpotlightMerker`, `SpotlightWiederaufbau` (Delegat des Systems) |
| `Fundus/Logik/Spotlight/SpotlightDienst+Oeffnen.swift` | Treffer öffnen (Kaltstart, anderer Sammlung, veraltet), Bereitschaft (`stelleBereit`), Zugang der Intents, `SpotlightEingang` (NSUserActivity) |
| `Fundus/Logik/Spotlight/SpotlightDienst+AppModell.swift` | `extension AppModell: SpotlightAppZugang` samt `aenderungen` (eine Erweiterung, kein Eingriff in `AppModell.swift`) |
| `Fundus/Logik/Intents/FundusIntents.swift` | 5 Aktionen, 2 Entitäten mit Abfragen, 3 App Shortcuts mit deutschen Sprachbefehlen |
| `Fundus/Speicher/Ablage+Spotlight.swift` | lesende Abfragen der Ablage (`spotlightZeilen`, `spotlightKarten`, `eintragVorhanden`); nie `volltext`, nie `pfad` |
| `Fundus/Debug/SelbsttestsSpotlight.swift`, `SelbsttestsSpotlightDienst.swift` | die Tests (nur Debug); angemeldet in `gruppenLogikY()` (`SelbsttestsLogikY.swift`, zwei Zeilen) |

Neue Namen im Modul: `SpotlightZeile`, `SpotlightZiel`, `SpotlightSchluessel`, `SpotlightLogik`, `SpotlightIndex`, `SpotlightDienst`, `SpotlightAppZugang`, `SpotlightSammlung`, `SpotlightMerker`, `SpotlightWiederaufbau`, `SpotlightEingang`, `FundusIntentFehler`, `LeinwandEntity`/`LeinwandQuery`, `KarteEntity`/`KarteQuery`, `DateiHinzufuegenIntent`, `LinkHinzufuegenIntent`, `KartenSucheIntent`, `LeinwandOeffnenIntent`, `KarteOeffnenIntent`, `FundusShortcuts`, `IntentLeinwand`, `IntentKarte`. Die Oberfläche kommt später als `SystemintegrationAbschnitt` (Kapitel 7.4).

## 1. Was in den Index geht – und was nie

| Feld des Eintrags | Inhalt | Quelle |
|---|---|---|
| `title`, `displayName` | Name der Karte (leer → „Ohne Titel“) bzw. der Leinwand (leer → „Leinwand“) | `eintrag.name`, `board.name` |
| `contentDescription` | `Leinwand „<Name>“ · #tag #tag · <Anfang des Kommentars, höchstens 160 Zeichen>`; fehlende Teile entfallen | Leinwandname, `eintrag.tags`, `eintrag.kommentar` |
| `keywords` | die Tags (nur wenn welche da sind) | `eintrag.tags` |
| `kind` | `FUNDUS-Karte` / `FUNDUS-Leinwand` | – |
| `thumbnailData` | **nur mit Unterschalter „Vorschaubilder“**: die vorhandene Vorschau, auf höchstens 256 px verkleinert, JPEG auf Weiß; Dateiname mit `/` wird verworfen | `eintrag.vorschau` in `.vorschau/` |
| `expirationDate` | 90 Tage ab dem Senden | – |

**Nie gesetzt:** `textContent` (Volltext, OCR), `contentURL` und `path` (Dateipfad), `thumbnailURL`. Der Test „Index-Zusammenstellung“ prüft das mit einer **Erlaubnisliste der Attribute** (jedes unerwartete Attribut schlägt an; die drei vom System selbst gesetzten `_kMDItem…`-Attribute stehen ausdrücklich darauf) und mit Markern in Pfad und Volltext der synthetischen Sammlung. Die Abfrage der Ablage liest `volltext` und `pfad` gar nicht erst (Test „Datenschutz“: weder Pfad- noch Volltext-Marker in irgendeiner Zeile). Netzzugriff: keiner im Paket (nur CoreSpotlight, lokal); die Aktion „Link hinzufügen“ ruft die vorhandene `fuegeWeblink`, die wie bei jedem von Hand angelegten Link Titel und Symbol der Seite holt.

**Kennungen** (Kapitel 3.2 der Recherche): Sammlung = die ersten 6 Byte (12 Hex-Zeichen) von SHA-256 über den aufgelösten, standardisierten, NFC-normalisierten Ordnerpfad (Symlink, `..`, Schrägstrich am Ende und NFC/NFD ergeben dieselbe Kennung). Domain `fundus.<sammlung>.b<leinwand>` (löscht man `fundus.<sammlung>`, geht alles darunter mit; `fundus` löscht alles von FUNDUS). `uniqueIdentifier` `<sammlung>:k:<leinwand>:<id>` (Karte) bzw. `<sammlung>:l:<leinwand>` (Leinwand), weil Karten-IDs nur in einer Sammlung eindeutig sind. `SpotlightLogik.ziel(aus:)` liest sie streng zurück (fremde oder kaputte Kennungen → `nil`).

## 2. Die Fassade `SpotlightDienst` (Schnittstelle der Anbindung)

Eine Instanz für die App: `SpotlightDienst.gemeinsam` (echte UserDefaults, echter Index, Merker im Caches-Ordner). Alles auf dem Haupt-Thread (`@MainActor`), alles billig und nie blockierend.

| Aufruf | Wann | Wirkung |
|---|---|---|
| `sammlungGeoeffnet(ablage:)` | am Ende des Öffnens, **nach** `bereit = true` | meldet die Sammlung, liest die drei Schalter, hört bei Spotlight AN auf Änderungen der App, gleicht den Index ab (bei AUS nichts); stößt einen vorgemerkten Treffer an |
| `sammlungGeschlossen()` | **vor** dem Schließen/Ersetzen der bisherigen Sammlung | bricht die zuletzt gestartete Pflege und den geplanten Abgleich ab (ein Aufbau, der schon läuft, wird für die alte Sammlung zu Ende geführt, sie hat ihre eigene Domain), lässt die `Ablage` los, Schalter zurück auf aus; **der Index bleibt** |
| `appVerlaesst()` | `NSApplication.didResignActiveNotification` | letzter Abgleich, damit Spotlight den Stand zeigt, den man verlässt |
| `inhaltGeaendert()` | muss **niemand** aufrufen: die Fassade hört selbst auf `zugang.aenderungen` (bei `AppModell`: Änderungen von `eintraege` und `boards`) | plant EINEN Abgleich, 8 s nach der **ersten** Änderung (spätere verlängern nichts) |
| `setzeSpotlightAktiv(_:)` | Schalter „In Spotlight suchen und öffnen“ | AN: Vollaufbau; AUS: Index dieser Sammlung wird gelöscht. Geht nicht, wenn `!verfuegbar` (Meldung in `status`) |
| `setzeVorschauenAktiv(_:)` | Unterschalter | baut bei jeder Änderung alles neu auf (Domain löschen, neu senden): kein altes Bild bleibt zurück |
| `setzeIntentsAktiv(_:)` | Schalter „Für Kurzbefehle und Siri freigeben“ | wirkt sofort; unabhängig von Spotlight |
| `loescheIndexDieserSammlung()` | Knopf; geht auch bei AUS | löscht die Domain der Sammlung **und schaltet Spotlight für sie aus** (sonst käme alles beim nächsten Abgleich zurück; anders als im Entwurf der Recherche) |
| `loescheAlles()` | Knopf „Alle FUNDUS-Einträge aus Spotlight entfernen“ | löscht die ganze Wurzel `fundus` (auch verschobene, umbenannte, nicht erreichbare Sammlungen), schaltet Spotlight für alle bekannten Sammlungen aus, leert Register und Merker |
| `spotlightAktiv`, `vorschauenAktiv`, `intentsAktiv`, `status` | `@Published` (nur lesen) | Zustand für die Oberfläche; `status` z. B. „52 Einträge indexiert.“ (U7: leer = „Wird aufgebaut …“ bzw. bei AUS „nichts übergeben“; wird beim Schließen der Sammlung und beim Einschalten zurückgesetzt) |
| `verfuegbar`, `intentsErlaubt` | lesen | `CSSearchableIndex.isIndexingAvailable()`; Intents-Schalter (auch vor dem Öffnen: aus der zuletzt benutzten Sammlung) |
| `SpotlightEingang.verarbeite(_:)` | Spotlight-Klick (`NSUserActivity`) | `true`, wenn es ein FUNDUS-Treffer war; doppelte Meldung desselben Klicks (AppDelegate **und** SwiftUI) wird innerhalb von 1,5 s verschluckt |

**Abgleich** (`abgleichen(vollstaendig:)`): liest alle Zeilen aus der Ablage (eigene Abfrage im Actor), berechnet SHA-256-Fingerabdrücke in einem `Task.detached(priority: .utility)`, vergleicht mit dem **Merker** und sendet nur Neues/Geändertes, löscht nur Entferntes (`abgleich(alt:neu:sammlung:)`, rein, getestet). Der Merker wird erst nach Erfolg gespeichert (Fehler werden nachgeholt). **Vollaufbau** (Domain löschen, alles senden): beim Einschalten, nach Wechsel des Unterschalters, ohne Merker (Cache geleert), wenn der letzte Aufbau älter als 7 Tage ist (die Einträge laufen nach 90 Tagen ab), und wenn das System seit dem letzten Aufbau um einen Neuaufbau gebeten hat. Mehrere Aufrufe **laufen nacheinander und brechen sich nie gegenseitig ab** (ein späterer, harmloser Abgleich – etwa „App verlassen“ – darf einen Vollaufbau nicht verdrängen: Der Merker weiß nichts vom Unterschalter der Vorschaubilder, die Bilder blieben sonst im Index; Test „Vorschau-Unterschalter“); nur Schließen der Sammlung und die Löschfunktionen brechen ab. Eine leere oder unlesbare Bibliothek (jede echte hat mindestens eine Leinwand) löscht nie etwas.

**Zugang zur App:** Die Fassade kennt `AppModell` nur über das Protokoll `SpotlightAppZugang`, das `AppModell` mit den vorhandenen Mitgliedern erfüllt (`extension AppModell: SpotlightAppZugang`, Datei `SpotlightDienst+AppModell.swift`; der Compiler prüft die Schnittstelle bei jedem Bau). Mitglieder: `bereit`, `dbOrt`, `boards`, `leinwandGroesse`, `schwenk`, `zoom`, `exportMeldung`, `starteFallsMoeglich()`, `waehleOrt(_:)`, `wechsleBoard(_:)`, `springeZu(_:)`, `importiere(_:an:)`, `fuegeWeblink(adresse:titel:kommentar:)` und die vier mit Standardumsetzung (`aenderungen`, `holeNachVorn()`, `blickMitte()`, `zeigeKarte(boardID:karteID:)`). Die Selbsttests setzen eine Nachbildung ein.

## 3. Threading

| Was | Regel |
|---|---|
| `SpotlightDienst` | `@MainActor`; `@Published`-Zustand nur dort. Abgleich, Löschen und Aufbau laufen als **eine** Kette von Tasks (`aufgabe`), nie gleichzeitig |
| `SpotlightIndex` | `actor`: alle CoreSpotlight-Aufrufe und die Vorschaubilder (`CGImageSource`, JPEG; Messwert der Recherche ≈ 6 ms je Bild im Release); sendet in Stücken zu 50 (`stueck:`) und bricht dazwischen bei `cancel()` ab (Latenz bei Bildkarten mit Miniatur höchstens etwa 0,2 s; vorher 200 je Stück: 0,5–1,2 s); Stücke mit Miniaturen folgen mit 5 ms Pause (`pause:`, ×4 im Energiesparmodus, ×8 bei Hitze), denn 15.000 Bildkarten kosten sonst 36–90 s Dauerlast am Stück (gemessen 2,4 ms je Miniatur, synthetisch 512×384) |
| Datenbank | nur im Actor `Ablage` (`spotlightZeilen()` ist eine kurze, lesende Abfrage; bei sehr großen Sammlungen blockiert sie andere Ablage-Aufrufe für deren Dauer, höchstens alle 8 s) |
| Fingerabdrücke, Merker lesen und schreiben | `Task.detached(priority: .utility)`, nicht auf dem Haupt-Thread |
| `SpotlightWiederaufbau` | Delegat des Systems (Hintergrund-Queue); wechselt selbst auf den Haupt-Thread. `indexDelegate` ist **weak**: darum hält `SpotlightIndex` den Delegaten |
| App Intents | `perform()` und die Abfragen laufen `@MainActor` im **App-Prozess** (kein Erweiterungsziel) und gehen alle durch die Fassade |

Nichts startet die App ungefragt im Vordergrund: Datei, Link und Suche haben `openAppWhenRun = false` und rufen nie `holeNachVorn()`; nur die beiden Öffnen-Aktionen (`LeinwandOeffnenIntent`, `KarteOeffnenIntent`) und ein Klick auf einen Treffer holen FUNDUS nach vorn (der Test „Intents“ zählt die Aufrufe).

## 4. UserDefaults und Dateien

Alles in `UserDefaults.standard` der laufenden App (die echte App: `de.dwbkd.fundus`, die Dev-Variante ihre eigene Domain). **Ein fehlender Schlüssel heißt AUS**; ein frischer Mac hat keinen dieser Schlüssel, und die App schreibt keinen, solange niemand einen Schalter berührt (Test „Standard AUS“).

| Schlüssel | Typ | Standard | Bedeutung |
|---|---|---|---|
| `spotlight.<sammlung>` | Bool | aus | Opt-in „In Spotlight suchen und öffnen“ |
| `spotlightVorschau.<sammlung>` | Bool | aus | Unterschalter Vorschaubilder (wirkt nur, wenn Spotlight an ist) |
| `intents.<sammlung>` | Bool | aus | Opt-in „Für Kurzbefehle und Siri freigeben“ (unabhängig von Spotlight) |
| `spotlightAufbau.<sammlung>` | Date | fehlt | Zeitpunkt des letzten Vollaufbaus |
| `spotlightSammlungen` | Dictionary Kennung → Pfad | fehlt | Sammlungen mit Spotlight AN (für Treffer anderer Sammlungen, „Alle entfernen“, Delegat) |
| `spotlightZuruecksetzung` | Date | fehlt | letzte Bitte des Systems um Neuaufbau |

`<sammlung>` ist die 12-stellige Kennung aus Kapitel 1. **Merker:** `~/Library/Caches/<Bundle-ID>/spotlight-<sammlung>.json` (Kennung → Fingerabdruck; kein Klartext der Karten). Er ist reiner Zwischenspeicher: Geht er verloren, folgt ein Vollaufbau. In den Sammlungsordner schreibt das Paket nur über die Aktionen „Datei hinzufügen“ und „Link hinzufügen“ (mit einer Datei-Adresse; Dateien an flüchtigen Orten – Temp, Container, Cache – werden nach `.erfasst/<8 Zeichen>-<Name>` kopiert; Dateien mit festem Ort werden wie beim Ziehen und Ablegen nur referenziert).

## 5. App Intents

| Aktion | Verhalten | Vordergrund |
|---|---|---|
| `DateiHinzufuegenIntent` „Datei zu FUNDUS hinzufügen“ | legt die Dateien als Karten an die Blickmitte der aktuellen Leinwand | nein |
| `LinkHinzufuegenIntent` „Link zu FUNDUS hinzufügen“ | Weblink-Karte (eine Datei-Adresse wird wie eine Datei behandelt) | nein |
| `KartenSucheIntent` „In FUNDUS suchen“ | Volltextsuche der App, **ausgegeben werden nur Titel und Leinwandname** (bis 25 Treffer) | nein |
| `LeinwandOeffnenIntent` (OpenIntent) | wechselt die Leinwand | ja (ausdrücklicher Wunsch) |
| `KarteOeffnenIntent` (OpenIntent) | springt zur Karte | ja |

Entitäten: `LeinwandEntity` (Auswahlliste), `KarteEntity` (Suchtreffer; `suggestedEntities` ist leer, damit keine Namen in Vorschlagslisten wandern). Die `id` jeder Entität ist die Spotlight-Kennung samt Sammlung: Ein gespeicherter Kurzbefehl trifft nie versehentlich etwas aus einer anderen Sammlung. **App Shortcuts** (jede Phrase enthält `\(.applicationName)`, keine Parameter in den Phrasen): „Datei zu FUNDUS hinzufügen“ / „Füge eine Datei zu FUNDUS hinzu“; „In FUNDUS suchen“ / „Suche in FUNDUS“; „Leinwand in FUNDUS öffnen“ / „Öffne eine Leinwand in FUNDUS“.

**Bei ausgeschaltetem Schalter** liefern Abfragen eine leere Liste und jede Aktion bricht mit einer freundlichen Meldung ab, **ohne die Sammlung zu öffnen oder die Datenbank anzufassen** (`FundusIntentFehler.ausgeschaltet`). Die Aktionen bleiben in Kurzbefehle trotzdem sichtbar: Die Metadaten sind statisch und lassen sich nicht an einen Schalter binden. **Bei AN** wartet eine Aktion bis 20 s darauf, dass die Sammlung offen ist (Kaltstart). Gibt es das Modell der App noch nicht (`AppModell.shared` ist `weak` und bis zum Bau des Fensters `nil`), wartet sie einfach; gibt es das Modell und ist die Sammlung nach 1,5 s Karenz nicht offen, stößt die Fassade `starteFallsMoeglich()` selbst an – **genau einmal je Aufruf** (siehe 7.1: das muss wiederholbar sein). Ist gar keine Sammlung gewählt (Begrüßung), gibt die Aktion sofort mit „keine Sammlung geöffnet“ auf.

## 6. Treffer öffnen

`SpotlightEingang.verarbeite(_:)` liest die Kennung aus `CSSearchableItemActivityIdentifier` und ruft `oeffneTreffer`. Der letzte Klick gewinnt. Ist die App noch nicht bereit (Kaltstart), wird das Ziel vorgemerkt und nach dem Öffnen der Sammlung ausgeführt; lässt sich nichts öffnen, wird es **verworfen** (nie Minuten später überraschend springen). Gehört der Treffer zu einer **anderen Sammlung** (der Index bleibt nach einem Wechsel bestehen), wechselt die Fassade über `waehleOrt` genau einmal dorthin, sofern ihr Ordner erreichbar ist (Pfad aus `spotlightSammlungen`), sonst `exportMeldung` „… nicht erreichbar“. Ein **veralteter** Treffer (Karte oder Leinwand gibt es nicht mehr) meldet das und nimmt den Eintrag aus dem Index. Nach dem Öffnen einer Karte wartet die Fassade höchstens 2 s auf das erste Layout (die Leinwandgröße; Kaltstart), bevor sie zentriert.

## 7. Anbindung durch die Oberflächen-Integration

**Gebaut in U7** (`FundusApp.swift`, `AppModell.oeffne(ort:)`, `EinstellungenSpotlight.swift`; Abweichungen: Präsentations-Sperre in `SpotlightAppZugang.praesentiert`, `status` wird zurückgesetzt, kein `AppModell.gemeinsam`). Ursprünglicher Entwurf: **Der Code unten ist gegen die echten Typen übersetzt:** eine Prüfdatei mit genau diesen Snippets (Einstellungsabschnitt, `AppDelegate`-Methode, die zwei `Wurzel`-Modifier, ein Nachbau von `starteFallsMoeglich`/`waehleOrt`/`oeffne(ort:)` im Stil von `p2-sync.md` 7.1) baute in Debug ohne neue Warnung und wurde danach wieder gelöscht. Die Fassade braucht **keine** Aufrufe an den einzelnen Änderungsstellen von `AppModell` (Karten anlegen, Tags, Rückgängig …): Sie hört selbst zu (Kapitel 2). Es sind genau vier Stellen.

### 7.1 `AppModell`: `starteFallsMoeglich()` und `waehleOrt` wiederholbar machen – **Pflicht**

`starteFallsMoeglich()` wird heute nur vom `.task` des Fensters gerufen und ist **nicht wiederholbar**: Ein zweiter Aufruf öffnet dieselbe Sammlung ein zweites Mal (zweite `Ablage`, mit Paket 2 ein zweiter Dialog) und läuft durch die Debug-Hooks `Entwicklung.vorStart`/`nachStart` ein zweites Mal. Die Fassade ruft es aber selbst, wenn ein Kurzbefehl die App kalt startet und die Sammlung nach 1,5 s noch nicht offen ist. Darum ein Merker, der **auch** `waehleOrt` abdeckt (beim Wechsel bleibt `bereit` `true`, ein bloßes `guard !bereit` reicht dort nicht):

```swift
// neue Eigenschaft in AppModell
private var startLaeuft = false      // true, solange eine Sammlung geöffnet wird (Start, Ortwahl, Spotlight/Kurzbefehle)

func starteFallsMoeglich() async {
    guard !bereit, !startLaeuft else { return }          // NEU (3 Zeilen): wiederholbar
    startLaeuft = true
    defer { startLaeuft = false }
    #if DEBUG
    await Entwicklung.vorStart(self)                     // … unverändert
    #endif
    guard let ort = dbOrt, FileManager.default.fileExists(atPath: ort.path) else { return }
    await oeffne(ort: ort)                               // … unverändert (mit Paket 2: `@discardableResult`, Ergebnis nicht gebraucht)
    #if DEBUG
    Entwicklung.nachStart(self)                          // … unverändert
    #endif
}

func waehleOrt(_ ort: URL) async {
    startLaeuft = true                                   // NEU
    defer { startLaeuft = false }                        // NEU
    // … bisheriger Rumpf; mit Paket 2: `let vorher = dbOrt` … `if !geoeffnet { … }` wie in p2-sync.md 7.1
}
```

Schlägt das Öffnen fehl (`fehler` gesetzt, `bereit == false`), darf ein späterer Aufruf es erneut versuchen – das tut `guard !bereit` so.

### 7.2 `AppModell.oeffne(ort:)`: zwei Zeilen

```swift
// In der Fassung von HEUTE (private func oeffne(ort: URL) async):
SpotlightDienst.gemeinsam.sammlungGeschlossen()           // NEU, ganz am Anfang: die bisherige Sammlung abmelden
do {
    let neu = try Ablage(dbURL: db)
    // … Ordner anlegen, boards, ladeBoardInhalt …
    bereit = true
    fehler = nil
    SpotlightDienst.gemeinsam.sammlungGeoeffnet(ablage: neu)   // NEU, direkt nach bereit = true / fehler = nil
    pruefeSicherung()
}
```

**Mit Paket 2** (`oeffne(ort:) -> Bool`, Anbindung `p2-sync.md` 7.1) gehört `sammlungGeschlossen()` **nach** der Entscheidung und **vor** `beendeSync()` – genau dort, wo die bisherige Sammlung wirklich beendet wird, und nie davor: Bei „Abbrechen“ in der Sperr-Frage (`return false`) darf sich nichts ändern, auch nicht der Zustand der Fassade:

```swift
    case .fragen(let frage, let trotzdem):
        guard SperrDialog.frage(frage) == .trotzdem else { return false }   // Abbrechen: nichts ändern (auch nicht Spotlight)
        plan = trotzdem
    }
    SpotlightDienst.gemeinsam.sammlungGeschlossen()      // NEU: vor beendeSync(), solange die alte Ablage noch lebt
    await beendeSync()
    do {
        let neu = try Ablage(dbURL: db, journal: plan.journal)
        // … bisheriger Code …
        bereit = true
        fehler = nil
        SpotlightDienst.gemeinsam.sammlungGeoeffnet(ablage: neu)   // NEU (vor SyncSitzung/pruefeSicherung ist unkritisch)
        let s = SyncSitzung(ablage: neu, waechter: waechter, plan: plan)
        // … wie in p2-sync.md …
```

Schließt Paket 2 die alte `Ablage` (`schliesse()` ist endgültig), liefert eine noch laufende Abfrage der Fassade nur eine leere Liste – und eine leere Liste löscht nie etwas (Kapitel 2).

### 7.3 `FundusApp.swift`: vier Zeilen

```swift
import CoreSpotlight                                              // neu oben (SwiftUI und AppKit sind schon da)

final class AppDelegate: NSObject, NSApplicationDelegate {
    // … vorhanden …
    /// Spotlight-Klick (CSSearchableItemActionType); kommt auch beim Kaltstart hier an.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        SpotlightEingang.verarbeite(userActivity)                 // NEU
    }
}

// in Wurzel, neben den vorhandenen .onReceive:
.onContinueUserActivity(CSSearchableItemActionType) { SpotlightEingang.verarbeite($0) }          // NEU, zweiter Weg zum selben Einstieg
.onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
    SpotlightDienst.gemeinsam.appVerlaesst()                      // NEU: Änderungen an Spotlight geben, sobald man FUNDUS verlässt
}
```

Beide Wege zum Klick bleiben, weil ohne echten Klick nicht feststeht, welcher bei welcher macOS-Version ankommt; die Fassade verschluckt den doppelten. **Empfohlen, ungetestet [N]:** Damit ein Kurzbefehl auch ein App-Modell vorfindet, bevor SwiftUI das Fenster gebaut hat (`AppModell.shared` ist `weak` und bis dahin `nil`; die Fassade wartet dann bis zu 20 s, statt sofort aufzugeben), das Modell als gemeinsame Instanz anlegen:

```swift
// AppModell, unter `static weak var shared`:
static let gemeinsam = AppModell()
// FundusApp: @StateObject private var app = AppModell.gemeinsam      (statt AppModell())
// SpotlightDienst.swift (eigene Datei): var zugangSuche … = { AppModell.gemeinsam }   (statt { AppModell.shared })
```

### 7.4 Einstellungen: ein Abschnitt (`Fundus/UI/SystemintegrationAbschnitt.swift`, neu) und eine Zeile

```swift
import SwiftUI

/// Einstellungen → „Systemintegration dieser Sammlung“ (beides standardmäßig AUS, je Sammlung und Mac).
struct SystemintegrationAbschnitt: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject private var spotlight = SpotlightDienst.gemeinsam

    var body: some View {
        Section("Systemintegration dieser Sammlung") {
            Toggle("In Spotlight suchen und öffnen", isOn: Binding(
                get: { spotlight.spotlightAktiv }, set: { spotlight.setzeSpotlightAktiv($0) }))
                .disabled(!app.bereit || !spotlight.verfuegbar)
            Text("Wenn eingeschaltet, übergibt FUNDUS an macOS: Titel, Schlagworte, den Anfang des Kommentars (160 Zeichen) "
                 + "und den Leinwand-Namen jeder Karte sowie die Namen deiner Leinwände. Spotlight zeigt das auch außerhalb "
                 + "von FUNDUS an. Dokumentinhalt (Volltext) und Dateipfade werden nie übergeben. Gilt nur für diese Sammlung auf diesem Mac.")
                .font(Design.grotesk(11)).foregroundStyle(Design.gedaempft)
            Toggle("Vorschaubilder der Karten mitgeben", isOn: Binding(
                get: { spotlight.vorschauenAktiv }, set: { spotlight.setzeVorschauenAktiv($0) }))
                .disabled(!spotlight.spotlightAktiv)
            Text("Spotlight zeigt dann ein kleines Bild (256 px) neben jedem Treffer. Das kann lesbare Teile des Dokuments zeigen – "
                 + "lass es aus, wenn dir Titel und Schlagworte genügen.")
                .font(Design.grotesk(11)).foregroundStyle(Design.gedaempft)
            Toggle("Für Kurzbefehle und Siri freigeben", isOn: Binding(
                get: { spotlight.intentsAktiv }, set: { spotlight.setzeIntentsAktiv($0) }))
                .disabled(!app.bereit)
            Text("Wenn eingeschaltet, dürfen Kurzbefehle und Siri Karten suchen (Titel und Leinwand-Name der Treffer), "
                 + "Dateien und Links ablegen und Leinwände öffnen. Beim Ablegen eines Links lädt FUNDUS Titel und Symbol der Website aus dem Netz. "
                 + "Ausgeschaltet bleiben die Aktionen in Kurzbefehle sichtbar, antworten aber nur mit einem Hinweis.")
                .font(Design.grotesk(11)).foregroundStyle(Design.gedaempft)
            HStack {
                Button("Spotlight-Index dieser Sammlung löschen") { spotlight.loescheIndexDieserSammlung() }.disabled(!app.bereit)
                Spacer()
                Button("Alle FUNDUS-Einträge aus Spotlight entfernen") { spotlight.loescheAlles() }
            }
            if let s = spotlight.status {
                Text(s).font(Design.grotesk(11, gewicht: .medium)).foregroundStyle(Design.gedaempft)
            }
        }
    }
}
```

In `EinstellungenView`, im `Form` zwischen `Section("Indizierung")` und `Section("Sicherung")`: `SystemintegrationAbschnitt()`. Das Fenster ist fest `.frame(width: 520, height: 600)` und bekommt einen sechsten Abschnitt; ob die Höhe wächst, entscheidet der erste Blick (nicht gerendert [N]). Der Text „Spotlight-Index dieser Sammlung löschen“ schaltet Spotlight für die Sammlung aus – das gehört in die Beschriftung oder einen Hilfetext, wenn die Oberfläche es nicht selbsterklärend macht. Optional ein Satz in `HilfeAnsicht` oder im Haftungstext, der beide Schalter erwähnt.

### 7.5 Was sich nicht ändert

`project.yml` (die Quellen sind rekursiv; Ziel 14.0, nicht sandboxed, Hardened Runtime), `Info.plist` und Entitlements (keine nötig: kein Erweiterungsziel, keine App-Gruppe, kein Netz), das Datenbank-Schema (nur lesende Abfragen), `build-dmg.command`.

## 8. Selbsttests

`Werkzeuge/dev-run.sh --lebensdauer 900 -- -FundusSelbsttest /private/tmp/…/e.json` (Demo-Sammlung) und mit `--bibliothek-kopie <Kopie>` (Migrationsprobe). 21 Tests `Spotlight/…`:

- **Reine Logik und Zusammenstellung (11, `SelbsttestsSpotlight.swift`):** Kennungen (stabil, verschieden, Schrägstrich, `.`, `..`, NFC/NFD, `/tmp` = `/private/tmp`; Rundlauf Karte und Leinwand, kaputte Kennungen abgelehnt, Domain ohne Punkt im Teil); Kurzbeschreibung (Reihenfolge, 160 Zeichen, Ersatztitel); Abgleich (Erstlauf, geändert, neu, entfernt, kein Rauschen; Vorschau und Leinwandname zählen mit); Vollaufbau (nie, älter als 7 Tage, vor der Zurücksetzung); Kurzbefehl-Dateien (flüchtige Orte); Zeilen der Bibliothek (vollständig, eindeutig, Vorschau nur als Dateiname; **auch gegen die Kopie der echten Bibliothek**, lesend); Datenschutz (Marker für Pfad und Volltext); Index-Zusammenstellung (Erlaubnisliste der Attribute, keine `contentURL`, kein `textContent`, Vorschau nie ohne Unterschalter); Vorschaubild (höchstens 256 px, JPEG, Pfadtricks und fehlende Dateien liefern nichts); **App-Intents-Metadaten im gebauten Paket** (`Metadata.appintents/extract.actionsdata`: 5 Aktionen, nur die zwei Öffnen-Aktionen mit Vordergrund, 2 Entitäten, 2 Abfragen, 3 App Shortcuts mit je 2 deutschen Phrasen, die `${applicationName}` enthalten).
- **Fassade, Index und Intents (10, `SelbsttestsSpotlightDienst.swift`):** Standard AUS (frische Einstellungen: nichts gesendet, nichts gelöscht, **kein Schlüssel geschrieben**, Meldungen der App lösen nichts aus, Schalter der einen Sammlung wirkt nicht auf eine andere); System (**echtes Spotlight**: Einschalten baut auf, Änderungen und Löschungen folgen nur als Unterschied, Meldung der App → ein Abgleich, Merker verhindert den Neuaufbau beim nächsten Start, Neuaufbau auf Bitte des Systems meldet erst nach dem Sichern „fertig“); Vorschau-Unterschalter (kein Bild ohne ihn, Bild mit ihm, wieder ohne); Löschen („Index dieser Sammlung“ räumt nur sie und schaltet aus, „Alle entfernen“ räumt alle Sammlungen, Schalter, Register, Merker; fremde Wurzeln bleiben); Treffer öffnen (Kaltstart merkt vor, Leinwand, Karte, veraltet, andere Sammlung mit genau einem Wechsel, unerreichbar, letzter Klick gewinnt, doppelter Eingang verschluckt, `NSUserActivity`); Intents (bei AUS Abbruch ohne die Sammlung zu öffnen und ohne Vordergrund, bei AN Datei, Link und Suche ohne `holeNachVorn`, Öffnen holt nach vorn); Kaltstart (Modell erscheint erst später: Schalter gilt schon vorher, die Aktion wartet statt abzubrechen, Öffnen höchstens einmal je Aufruf, ohne Sammlung sofort false, nicht ausführbarer Klick wird verworfen); Parameter-Auflösung gegen die Demo-Sammlung (Leinwände, Karten nach Titel und Volltext, Kennungen, bei AUS leer); Stückelung (**echtes Spotlight**: 7 Zeilen zu 3 kommen vollständig an; ohne Miniaturen schläft `indexiere` nicht, mit Miniaturen mindestens die Pause nach jedem Stück; ein Abbruch nach den ersten Stücken endet mit `CancellationError` mitten in 2000 Zeilen); Aufräumen (**der Index der Dev-App ist am Ende leer**).

Spotlight-Tests schalten **nie** einen Opt-in in den echten UserDefaults ein: jeder Test legt eine eigene Suite an (Name = absoluter Pfad `<Testordner>/einstellungen`; seit der Zusammenführung, vorher `de.dwbkd.fundus.test.spotlight.<UUID>`) und entfernt ihre Domain, eine eigene Domain-Wurzel `fundustest<Zufall>` im Index, einen Merker im Testordner und eine Nachbildung der App. Die Tests, die in den Index der Dev-App schreiben (System, Vorschau-Unterschalter, Löschen, Treffer öffnen, Aufräumen), und die Parameter-Auflösung (braucht eine eigene `Ablage` auf der Sammlung) laufen **nur in der Demo-Sammlung**; mit `--bibliothek-kopie` entfallen diese sechs als „übersprungen“, dort bleiben alle Opt-ins aus und nichts erreicht den System-Index. Der Index der Dev-App wird nur über `CSSearchableIndex` der Dev-App angesprochen (eigene Bundle-ID, Abfragen sehen nur den eigenen Bestand).

Empfindlichkeit: Die Erlaubnisliste der Attribute schlug schon beim ersten Lauf an (drei vom System selbst gesetzte Attribute, `_kMDItemDomainIdentifier`, `_kMDItemExpirationDate`, `_kMDItemExternalID`, standen nicht darauf); sie hätte jedes neue Feld wie `textContent` oder `contentURL` ebenso gemeldet. Der Test „Vorschau-Unterschalter“ ruft nach jedem Umschalten sofort `appVerlaesst()` auf; mit der früheren Fassung (jeder Abgleich bricht seinen Vorgänger ab) wurde genau dieser Test rot („5 gesendet statt 10“, Vorschaubilder 0 statt 1), alle anderen 62 blieben grün – danach Originalstand zurück, wieder alles grün.

## 9. Bekannte Grenzen, nicht gebaut, nicht geprüft

- **Nicht automatisiert [N]:** der echte Klick in einem Spotlight-Fenster (welcher der beiden Wege ankommt, auch beim Kaltstart), die Kurzbefehle-App (Liste der Aktionen, Ausführen, Auswahllisten), Siri-Sprachbefehle auf Deutsch, das Verhalten von macOS, wenn ein Intent die nicht laufende App startet (ob dabei das SwiftUI-Fenster erscheint), und das Verhalten auf anderen macOS-Versionen als der des Entwicklungs-Macs (macOS 27.2.1, Xcode 27.3; Zielsystem ab 14.0). Geprüft sind die Logik, der Index (echtes Spotlight der Dev-App, nur Demo-Daten), die Fassade mit einer Nachbildung der App und die Metadaten im gebauten Paket. Eine Checkliste für den Handtest steht in `recherche/spotlight-intents.md` Kapitel 9.3.
- **Der Index folgt nur, solange FUNDUS läuft.** Beim Beenden mit ⌘Q gehen Änderungen der letzten höchstens 8 Sekunden erst beim nächsten Start (oder beim Verlassen der App) in den Index; der Merker wird dort nicht nachgezogen. Wird FUNDUS länger als 90 Tage nicht geöffnet, laufen die Einträge ab (gewollt: „von selbst vergessen“).
- **Vorschaubilder:** Ändert sich der Inhalt einer Vorschaudatei unter gleichem Namen, bleibt das alte Bild im Index bis zum nächsten Vollaufbau (spätestens 7 Tage, oder Unterschalter aus und an). Spotlight zeigt nur, was beim Senden in der Datei stand.
- **Sammlung verschoben oder umbenannt:** neue Kennung, neue Domain; die Einträge der alten bleiben bis „Alle FUNDUS-Einträge aus Spotlight entfernen“ oder 90 Tage, ein Klick darauf meldet „nicht erreichbar“.
- **Mehrere Sammlungen:** Beim Wechsel bleibt der Index der alten bestehen (eigene Domain, eigener Schalter). Wer das nicht will, schaltet vorher aus. Eine Sammlung in einem Sync-Ordner hat auf jedem Mac ihren eigenen Schalter und ihren eigenen Index.
- **Die Aktionen in Kurzbefehle sind immer sichtbar** (auch bei AUS; sie antworten nur mit dem Hinweis). Die Metadaten sind statisch.
- **Link hinzufügen** holt wie jeder von Hand angelegte Link Titel und Symbol aus dem Netz (vorhandenes Verhalten von `fuegeWeblink`, nicht Teil dieses Pakets). Es ist die einzige Stelle der neuen Pakete, an der ein Opt-in (Kurzbefehle und Siri) indirekt das Netz berührt; **der Einstellungstext nennt es darum ausdrücklich** („Beim Ablegen eines Links lädt FUNDUS Titel und Symbol der Website aus dem Netz.“, Snippet in 7.4). Ohne den Satz weiß die Nutzerin nicht, dass ein Kurzbefehl eine Verbindung zu einer fremden Website aufbaut.
- **Systemeinstellungen:** Hat der Nutzer Spotlight für FUNDUS gesperrt oder abgeschaltet, ist `CSSearchableIndex.isIndexingAvailable()` falsch; der Schalter lässt sich dann nicht einschalten (`status` erklärt es). Was macOS selbst mit Spotlight-Treffern macht (z. B. „Spotlight-Vorschläge“), liegt außerhalb von FUNDUS.
- **Der Delegat des Systems** (`SpotlightWiederaufbau`) wird nur bei einem Indexverlust gerufen und ist deshalb nur über `indexNeuAufbauen` getestet, nicht über das System [N]; er ist gesetzt, solange irgendeine Sammlung dieses Macs Spotlight benutzt.
- **Nicht gebaut:** App-Erweiterung für Spotlight im Hintergrund (ohne laufende App), `NSUserActivity`-Indexierung, „In FUNDUS weitersuchen“ (Recherche 4.7), Siri-Parameter in den Phrasen (hätte Leinwandnamen an Siri/Spotlight gegeben), Vorschläge in Kurzbefehle (`suggestedEntities`).

## 10. Hinweise für Folgepakete und für das Aufräumen

- **Test-Suiten:** Die Tests legen UserDefaults-Suiten mit einem **absoluten Pfad im Testordner** als Namen an (`<Testordner>/einstellungen`) und entfernen ihre Domain; die Plist verschwindet mit dem Ordner. (Mit einem bloßen Namen `de.dwbkd.fundus.test.spotlight.<UUID>`, wie in der ersten Fassung dieses Pakets, legte cfprefsd je Test eine leere 42-Byte-`.plist` in `~/Library/Preferences` an, die sich durch Synchronisieren oder Löschen nicht verhindern ließ: rund acht je Lauf. Das ist in der Zusammenführung behoben; der Test `Testhygiene` prüft es.) In `defaults read de.dwbkd.fundus.devlogiky` (nur die Dev-Domain!) stehen nach den Läufen keine `spotlight.*`, `intents.*`, `spotlightSammlungen`, `spotlightZuruecksetzung`.
- **Dev-Kopien und die App Intents** (`Werkzeuge/dev-build.sh` ist nicht Teil dieses Auftrags und blieb unverändert): Eine Dev-Kopie trägt den Namen „FUNDUS“ und exportiert dieselben Aktionen, Entitäten und App Shortcuts (`Metadata.appintents`) wie die echte App; solange sie bei LaunchServices angemeldet ist, kann ein zweiter „FUNDUS“-Eintrag in Kurzbefehle, Spotlight und Siri auftauchen, der die Dev-Kopie startet (nicht beobachtet; `~/Library/Shortcuts` ist nicht lesbar). Die Metadaten bleiben im Bundle, denn der Test `Spotlight/App Intents: Metadaten im App-Paket …` liest sie. **Abhilfe nach den Läufen: `lsregister -u <Fundus.app der Dev-Kopie>`** (nicht nur wegen des Index, sondern auch wegen der Intents) und danach `lsregister -dump | grep -c <Dev-ID>` = 0. Der Orchestrator könnte `dev-build.sh` einen eigenen Anzeigenamen für Dev-IDs setzen lassen (wie beim Dienst „An Fundus senden“, `NSServices`); vorher prüfen, dass `Werkzeuge/fenster-id.swift` und die Tests nicht auf den Namen „FUNDUS“ bauen.
- **Index der Dev-App:** Der letzte Test („Aufräumen“) löscht alle Test-Wurzeln und die echte Wurzel `fundus` im Index der **Dev**-App und prüft, dass er leer ist. Wer die Dev-App danach bei LaunchServices abmeldet (`lsregister -u <Fundus.app>`, danach `lsregister -dump | grep -c <Dev-ID>` muss 0 sein – der Rückgabewert allein beweist es nicht), lässt nichts zurück. Jeder `dev-build.sh` und jeder `dev-run.sh` meldet die App neu an: abmelden also erst **nach** dem letzten Lauf.
- **Warnungs-Gate von `dev-build.sh` unter `/private/tmp`:** `xcodebuild` meldet Pfade als `/tmp/…`, das Gate erkannte die Projektpfade dann nicht, „Neue Projektwarnungen: 0“ war dort wertlos (in der Kopie „gesamt“ korrigiert: `LOGROOT="${ROOT#/private}"`). Damals geprüft im vollen Log (`--basis-neu`, dann `grep ': (warning|error): '`): nur die zwei bekannten Warnungen in `AppModell.swift` (`rasterWeite`, `makeIterator`), keine aus Spotlight, Intents oder Tests; der Schritt `ExtractAppIntentsMetadata` (`appintentsmetadataprocessor`) meldet nur „Starting …“, „Writing Metadata.appintents“ und den Pfad.
- **Neue Intents oder Entitäten:** durch `SpotlightDienst.aktuell` und `fuerAktion()` leiten (prüft den Schalter, bevor etwas geöffnet oder gelesen wird), `openAppWhenRun = false` lassen, nie `holeNachVorn()` außer bei einem ausdrücklichen Öffnen; der Metadaten-Test zählt die erwarteten Aktionen und schlägt bei einer neuen an (Zahl dort anpassen).
- **Neue Felder im Index:** nur in `SpotlightIndex.suchobjekt` und mit Eintrag in der Erlaubnisliste des Tests – und nur nach Prüfung, ob das Feld Volltext, Pfad oder Dokumentinhalt verrät. Ändert sich, was Spotlight sieht, den Fingerabdruck in `SpotlightLogik.fingerabdruck` mitziehen, sonst bemerkt der Abgleich die Änderung nicht.
- **Testhilfen** (`spotlightMitUmgebung`, `spotlightBibliothek`, `spotlightAbfrage`, `spotlightWarte`, `SpotlightTestZugang`) sind wiederverwendbar; eigene Hilfen mit Themenpräfix benennen.
- **Rückbau:** vorher „Alle FUNDUS-Einträge aus Spotlight entfernen“ klicken (sonst bleiben Treffer bis zu 90 Tage im Index, bei denen ein Klick FUNDUS nur noch startet), dann die Dateien der Tabelle oben löschen, die Zeilen aus `gruppenLogikY()` entfernen und die Stellen aus Kapitel 7 zurücknehmen.
