# Entwicklungsstand FUNDUS 1.3

Stand: Branch `redesign-1.3`, Version 1.3.1 (Build 6). Quellen: `Werkzeuge/LOGIK.md` und `Werkzeuge/logik/*.md`
(Logik), `docs/UNDO-AUDIT.md` (Widerrufen), die Berichte der Pakete U1 bis U9. Gebaut und geprüft wurde auf **einem** Mac
(Apple Silicon, macOS 27). Dieses Dokument nennt auch, was nicht geprüft ist.

## 1. Gebaut

| Bereich | Stand |
|---|---|
| Oberfläche (Redesign) | Designsystem mit Tokens und Komponenten (`Werkzeuge/DESIGN.md`), schwebende Leisten, Werkzeug-Dock, einklappbare Seitenleiste, Hell und Dunkel, ab macOS 26 Liquid Glass. Fenster 900 × 600 bis 2560 × 1440. |
| Sammlungen, Aktivität, Versionen | Gespeicherte Abfragen über alle Leinwände (sieben Vorlagen, Editor, Löschen mit Rückfrage), Aktivitäts-Zeitleiste, Versionsgruppen (`v1`, `v2`, `final` …). Stillgelegte Bedingungen zeigt der Editor als graue Zeile „Ziel nicht mehr vorhanden“. |
| Bedeutungssuche | Opt-in, Standard aus. Vektoren auf dem Mac, Ergebnisse in der Schnellsuche. |
| Tag-, Farb- und Kurzbeschreibungs-Vorschläge | Opt-in, Standard aus. Vorschläge im Inspektor, nur auf Knopfdruck übernommen, ein Schritt für Widerrufen. KI-Kurzbeschreibung nur ab macOS 26 mit Apple Intelligence. |
| Präsentation | Bereiche als Folien im Vollbild, Tastenmonitor, „?“-Übersicht, Zahl + Return; ⌘⌥P und ⇧⌘⌥P. |
| HTML-Paket | Ordner mit Betrachter (`index.html`), Kommentare standardmäßig aus; Dialog mit Warnungen. |
| Sync-Schutz | Journal-Wahl nach Ordner, Sperrdatei als Hinweis, Erkennung von Konfliktkopien, ersetzten Dateien und Nebendateien, Banner, Frage bei fremder Sperre, einmalige Vorab-Sicherung `Fundus.db.vor-1.3`. |
| Spotlight und Kurzbefehle | Opt-in, Standard aus, nur über die `setze…`-Funktionen der Dienste. Einstellungen nennen, was übergeben wird; „alles entfernen“ vorhanden. |
| Widerrufen | Siehe `docs/UNDO-AUDIT.md`: alle Änderungen am Inhalt einer Leinwand, bis 80 Schritte, ⌘Z geht bei Cursor im Textfeld an das Feld. |
| Hilfe, Kürzel, Onboarding (U9) | Hilfe um Präsentation, HTML-Paket, Bedeutung und Vorschläge, Spotlight, Widerrufen, Sync ergänzt; Kürzel-Übersicht mit festen Menübefehlen und allen Präsentationstasten; einmalige Seite „Neu in FUNDUS 1.3“ (Merker `neuInVersionGesehen`, Hilfe → „Neu in FUNDUS 1.3“, Sprung in die Einstellungen). Neue Installationen sehen sie nie, die Werkbank (`-Fundus…`) zeigt sie nie ungefragt. Der automatische Weg ist im Selbsttest mit eigenen Einstellungen belegt (erscheint einmal, nicht bei offenem Overlay, nicht ein zweites Mal); **ein echter Start nach einem Update von 1.2 wurde nicht von Hand geprüft** (siehe 5). |
| `datei_geaendert` nachtragen | Beim Öffnen einer Leinwand liest `AppModell.trageZeitenNach` die Änderungszeit der Dateien (nur Dateisystem, kein Netz) und schreibt Abweichungen über `Ablage.trageDateiZeitenNach` (nur ab 1 s Unterschied); Test in `SelbsttestsSammlungenUI`. „Zuletzt geändert“ und „Länger unberührt“ stimmen damit auch für ältere Karten. |
| Version | `project.yml`: `MARKETING_VERSION` und `CFBundleShortVersionString` 1.3.1, `CURRENT_PROJECT_VERSION` und `CFBundleVersion` 6. Gelesen wird sie von `Sperrdatei`, `HTMLExport` und `build-dmg.command` aus dem Bundle; nirgends steht eine feste Nummer. |

Die zwölf Pflichtpunkte der Integration (Anbindung nacheinander, wiederholbares Öffnen, Vorab-Sicherung abseits des Haupt-Threads,
Rückgabewerte der Ablage-Schreiber, nacheinander laufende Sicherungen, SQL-Funktionen auf Zweitverbindungen, graue Zeile für stillgelegte
Bedingungen, gebündelter Tag-Rückruf, Dialogtexte, Opt-ins aus, Warnungs-Gate, Dev-Kopien abmelden) sind im Code gesetzt. Per Suche
bestätigt wurden im letzten Lauf: `oeffnetGerade` in `starteFallsMoeglich`/`waehleOrt`, `Task.detached` mit
`Vorabsicherung.pruefeEigenstaendig`, `backupKette`/`backupAngemeldet`, `beobachteKarten` gebündelt, `Sammlungen.registriereFunktionen`
in `Ablage+Sammlungen.swift`, „Ziel nicht mehr vorhanden“ im `SammlungEditor`, Netz-Hinweis der Kurzbefehle in
`EinstellungenSpotlight`. **Nicht lückenlos geprüft:** dass jeder Aufrufer eines `Bool`-Schreibers das Ergebnis auswertet (Stichproben:
Widerrufen und Export melden Fehler; eine Prüfung aller Aufrufstellen steht aus).

### Nachtrag 1.3.1 (Build 6)

- **Doppelklick in die Titelzeile** füllt die nutzbare Bildschirmfläche und geht beim nächsten Mal zurück (`FensterStil`, `titelDoppelklickRahmen`; Selbsttest mit erzeugten Mausereignissen, noch kein Klick von Hand).
- **Tempo:** Punktraster als wiederholte Kachel (`RasterZeichnung`), Objekte in `ObjektEbene` mit gerastertem Sichtbereich (Selbsttest „nach Sprung und Herauszoomen sind alle Karten da“, Gegenprobe schlägt an). Gemessen in einer optimierten Kopie, Fenster 3000 × 1540, synthetische Karten, **Bildschirm dabei gesperrt** (Absolutwerte daher unsicher). „Vorher“ ist Build 5 (mit Leinwand-Fix), nicht das veröffentlichte 1.3, das beim Schwenken gar nicht neu zeichnete. ms je Schwenkschritt bei 100/50/25 %: 300 Karten 21/46/134 → 7/31/32, 2000 Karten 29/92/132 → 17/58/90; Zoomen unverändert (rund 21 bzw. 110 ms). Ohne Gewinn verworfen: Ebene vom Zoom entkoppeln, Kartenschatten auf schlichte Fläche legen. Karten ziehen ist unverändert (300 Karten: rund 32 ms je Schritt einzeln, rund 93 ms alle zusammen).

## 2. Geprüft (Mac dieses Laufs)

- Debug und Release bauen (Stand dieser Nachbesserung: beide grün), **0 neue Projektwarnungen** (es bleiben die zwei bekannten in `AppModell.swift`: `rasterWeite`, `makeIterator`).
- Selbsttests auf der Demo-Bibliothek (`Werkzeuge/dev-run.sh --lebensdauer 540 -- -FundusSelbsttest …`; die Standard-Lebensdauer von 180 s bricht die volle Suite ab): **249 Tests, 248 bestanden, 1 übersprungen** (die Migrationskopie in `Basis/Vorabsicherung` braucht eine echte Bibliothek), 0 fehlgeschlagen; darunter 21 „… [DELETE]“-Zwillinge. Demo-Zahlen unverändert (3 Leinwände, 28 Einträge, 2 Mappen, 13 Notizen, 5 Verbindungen, 6 Bereiche, 1 defekt). Dieselbe Suite im DELETE-Modus (`FUNDUS_TEST_JOURNAL=delete`): **228 Tests, 227 bestanden, 1 übersprungen**, 0 fehlgeschlagen. Nicht gefahren: `FUNDUS_SELBSTTEST_STRENG=1`.
- Migrationsprobe mit der Kopie einer echten Bibliothek: **249 Tests, 218 bestanden, 31 übersprungen** (alle „nur in der Demo“), 0 fehlgeschlagen; `integrity_check` ok, WAL. Geprüft wurden nur Zählungen und Integrität; die Prüfsummen der Kopie sind vor und nach dem Lauf gleich. Die Kopie ist klein (3 Einträge), die Probe ist ein Rauchtest.
- Ein voller Lauf hinterlässt keine neue Einstellungsdatei in `~/Library/Preferences` (Test „Testhygiene“).
- `docs/screenshot.png` (README) zeigt die 1.3-Oberfläche (Demo, hell, 1440 × 900, `dev-run.sh --hell`).
- Aufnahmen von Hilfe, Kürzel-Übersicht und „Neu in FUNDUS 1.3“ in Hell und Dunkel bei 1440 × 900 und 900 × 600 (nur Demo-Inhalt).

## 3. Nicht gebaut

- **Sync-Stufe 4 (nur Lesen).** Die Frage bei fremder Sperre kennt „Abbrechen“ und „Trotzdem öffnen“. Nachrüsthinweise: `p2-sync.md`, Kapitel 9.
- **Keine echte Zwei-Wege-Synchronisation.** FUNDUS bleibt eine Datenbankdatei; der Sync-Schutz erkennt und warnt, führt aber nichts zusammen.
- **„Zuletzt geöffnet“-Verfolgung** (laut Vorgabe nur vorhandene Felder).
- **Sammlungen im Paket-Manifest.** Bewusst nicht: Bedingungen nennen IDs, die in einer anderen Bibliothek nicht gelten. Backups enthalten die Tabelle.

## 4. Grenzen und bekannte Schwächen

- **macOS 14/15 und Intel sind ungeprüft** (Deployment-Target macOS 14). Betroffen vor allem: Sprachmodell der Bedeutungssuche (`p3-semantik.md`, Kapitel 8), Kurzbeschreibung per Systemmodell (`p4-tags.md`, Kapitel 0 und 9; schwach gelinkt, nur ab macOS 26).
- **Bedeutungssuche: Rang statt Prozent.** Es erscheinen immer bis zu 8 Treffer, auch wenn keiner inhaltlich passt (kein Schwellenwert; Details `p3-semantik.md`, Kapitel 8).
- **Die Sperrdatei ist ein Hinweis, keine Sperre.** Sync-Verzögerung, schlafender Mac und gleichzeitiger Start umgehen sie.
- **Nicht gegen echte Dienste geprüft:** Nextcloud, Dropbox, OneDrive, iCloud, Netzlaufwerk als Backup-Ziel, ein zweiter Mac. Alles über Testordner und ein Test-Home nachgestellt. Spotlight, Kurzbefehle, Siri: der echte Klick ist nicht automatisiert (`p6-spotlight.md`, Kapitel 9).
- **Version 1.2 setzt die Datei bei jedem Öffnen zurück auf WAL** und lässt leere `-wal`/`-shm` liegen. Darum müssen alle Macs einer Sammlung 1.3 haben (steht in README, Hilfe und „Neu in FUNDUS 1.3“).
- **Backup im DELETE-Modus:** Während `VACUUM INTO` warten Schreibzugriffe bis zu 3 s; ein COMMIT hinter einem langen Leser wartet bis zu 20 s, dann ROLLBACK. Ab etwa 1 GB Bibliothek wäre die Sicherung im Ablage-Actor auszuführen (`p0-basis.md`, 3.1).
- **Tag-Ähnlichkeit** (`tagsAehnliche`) vergleicht Bildvektoren im Ablage-Actor und hält ihn ab etwa 12.000 Vektoren länger als 20 ms (15.000: rund 23 ms; Messung der Prüfung, nicht neu gemessen). Läuft höchstens einmal je Sekunde.
- **Widerrufen** (`docs/UNDO-AUDIT.md`): nicht widerrufbar sind Sammlungen anlegen/ändern/löschen (mit Rückfrage), Leinwand anlegen/duplizieren/umbenennen/löschen (Löschen mit Rückfrage), Neu verknüpfen, „Alle reparieren“, „Alle Vorschläge löschen“. **⌘Z in Textfeldern und im Link-Sheet wurde nicht von Hand geprüft**, nur der Code-Weg.
- **Fehlende Dateien** in Sammlungen nutzen den gespeicherten Zustand `defekt`; er entsteht erst beim Prüfen einer geöffneten Leinwand und ist für nie geöffnete Leinwände veraltet.
- **HTML-Paket:** ZIP-Ausgabe unkomprimiert (Zip32, Grenzen 4 GB und 65.535 Dateien); HTML- und SVG-Dateien öffnet der Betrachter nicht im Browser, sondern bietet sie zum Speichern an. Lizenzfrage der SF-Symbols im Betrachter nicht geklärt.
- **Oberfläche:** VoiceOver für Karten und die Seitenleiste ist nur teilweise geprüft; die Kamera beim „Einpassen“ rechnet die Leisten nicht überall mit; die Andock-Geometrie eingeklappter Mappen und die Beschriftung kurzer Linien im Export sind bekannte Randfälle; die obere Leiste hat ein Budget von höchstens zwei Pillen (z. B. Version, Warnung), eine dritte hätte keinen Platz.
- **Erster Lauf nach dem Update:** Die Bildanalyse für Schlagwort-Vorschläge ist für geänderte Dateien neu fällig und läuft gedrosselt im Hintergrund.
- **Große echte Bibliothek ungeprüft.** Die Kopie der echten Bibliothek, mit der die Migrationsprobe lief, ist klein (eine Leinwand, wenige Karten): sie belegt Schema und Integrität, keine Last. Last wurde nur mit synthetischen Daten und nur im Debug-Bau gemessen.
- **Große Leinwände.** Karten und Notizen außerhalb des Sichtbereichs werden nicht gezeichnet (Sichtbereichsregel, `Sichtbereich.swift`; markierte Objekte und Griffe bleiben ausgenommen), der PNG-Export bremst die Auflösung bei mehr als 64 Megapixeln oder 16 384 px Kante (`Exportgroesse.swift`; unter Skala 0,25 lohnt ein PNG nicht, die Meldung verweist auf PDF). Gemessen wurde nur im Debug-Bau mit synthetischen 300 Karten (Schwenken 150 statt 465 ms); **offen:** „Alles markieren und ziehen“ bleibt bei 300 Karten zäh (Schleife p95 rund 2,6 s), 800 Karten und die Folienfahrt sind nicht neu gemessen, die Release-App wurde nie gestartet oder gemessen, das ⋯-Menü der Karten ist nur über den Code geprüft.
- **Verhalten gegenüber 1.2 hat sich geändert** (wer von 1.2 kommt, sollte es wissen): Der Kartenfuß zeigt jeden Kommentar; die frühere Inline-Suche ist jetzt die ⌘K-Kapsel mit Filter-Pille; Esc löscht den Leinwandfilter; der Export ist standardmäßig hell; „Leinwand löschen“ fragt nach; Änderungen in Textfeldern und Mehrfach-Tags sind Undo-Schritte; in der Präsentation fehlen Status-Abzeichen und Markierungspunkte (interne Hinweise).
- **Nachbesserung nach der zweiten Prüfung (neu in diesem Stand):** HTML-Betrachter rechnet die Linien wie die App (Kantenanbindung, Beschriftungskapseln, Punkte bei sehr kurzen Linien; Test `Betrachter: Verbindungsgeometrie …` führt die echte JavaScript-Funktion aus), Dateinamen brechen an `_` und `-`, Bereichstitel liegen über den Linien; Sammlungen: Leerzustand mit Knopf, Satz „… alle Bedingungen zutreffen / mindestens eine Bedingung zutrifft“; Hervorhebung blendet Mappen ohne Treffer ab; Sync-Banner zweizeilig (Name der Konfliktkopie lesbar); Einstellungen: Sperrdatei kurz mit „Mehr erfahren“; Hilfe führt auf „Neu in FUNDUS 1.3“; die Ablage-Schreiber `loescheOrdner`, `entferne` und `ersetzeInhalt` (beim Beenden) melden Fehler.
- **Nachbesserung nach der dritten Prüfung (Paket 39, Runde 2):** Schwenken und Zoomen liegen in einem eigenen Objekt `Kamera` (`Fundus/App/Kamera.swift`), nicht mehr im `AppModell`; die Karten sind `Equatable` und werten bei einem Schwenk nicht neu aus. Gemessen in einer optimierten Kopie mit 1021 Karten: Schwenken 205 → 5 ms je Schritt bei 100 % (443 → 5 ms bei 50 %, längste Runde 9557 → 13 ms), Zoomen 388 → 5 ms, Tippen in der Schnellsuche 180 → 87 ms (**Korrektur 2026-12-22:** Die Schwenk- und Zoom-Werte sind sehr wahrscheinlich ungültig, weil derselbe Code beim Schwenken nicht neu zeichnete. Mit behobenem Fehler, 2021 Karten, -O-Kopie: Schwenken 13 / 41 / 124 ms je Schritt bei 100 / 50 / 25 %, längste Runde 66 / 718 / 1659 ms; Zoomen nicht neu gemessen); Alles markieren und Löschen läuft in einer Transaktion (`Ablage.entferneMarkierte`, 3021 Karten: 18,7 s → 5,1 s, der Rest ist SwiftUI beim Abbau der Ansichten). Der Vorschau-Cache ist nach Pixeln begrenzt (256 MB). Sperrdatei ohne Kontonamen, Kürzel-Bereinigung beim Laden, „gilt / gilt nicht“ im Sammlungs-Editor, Vorlagennamen wie in der Aktivität, Menü hinter „+N“ bei Versionen, Export meldet „Wird exportiert …“ vor dem Rechnen. Nicht gebaut: `-FundusLeer`, Entkopplung der Karten vom `AppModell` insgesamt (Leinwandwechsel, Suche und Verschieben werten weiter alle sichtbaren Karten aus).
- **Abgelehnte Vorschläge der Prüfung** (Gründe in den Paketdokumenten): Swift-6-Warnungen der Testdateien, `AUTOINCREMENT` für Leinwand/Mappe/Bereich, Mindestgröße für den Bedeutungsindex, Namens-Schalter für Dev-Kopien, Umbau des Menüpunkts „Paket exportieren“.

## 5. Empfohlene nächste Schritte

1. **Auf einem zweiten, echten Mac mit macOS 14 oder 15 und auf Intel** bauen, die Selbsttests fahren und die Oberfläche ansehen (Liquid-Glass-Rückfall, Sprachmodell, `FoundationModels` nicht vorhanden).
2. **Sync mit einem echten Cloud-Ordner** (Nextcloud, iCloud) auf zwei Macs durchspielen: Sperrfrage, Konfliktkopie, ersetzte Datei, Vorab-Sicherung. Danach entscheiden, ob Stufe 4 (nur Lesen) nötig ist.
3. **Große Leinwände nachmessen** (siehe Kapitel 4, „Große Leinwände“): Alles markieren und ziehen bei 300 und 800 Karten, Folienfahrt, Release-Bau.
4. **⌘Z von Hand** im Link-Sheet, im Notiz-Editor und auf der Leinwand ausprobieren (ein Kurzcheck, siehe `docs/UNDO-AUDIT.md`).
5. **Eine große echte Bibliothek** (mehrere tausend Karten) in einer Kopie öffnen: Dauer des ersten Öffnens inklusive Vorab-Sicherung, Bedeutungsindex, Tag-Analyse, Spotlight-Abgleich.
6. „Neu in FUNDUS 1.3“ einmal wie ein Update-Nutzer erleben: in der Dev-App `haftungBestaetigt` setzen, `neuInVersionGesehen` weglassen, ohne `-Fundus…`-Argumente starten; die Seite soll etwa 1,5 s nach dem Öffnen der Sammlung erscheinen und beim zweiten Start nicht mehr. Siri und Kurzbefehle einmal von Hand auslösen; VoiceOver-Durchgang durch Seitenleiste, Dock und die drei Sheets (Hilfe, Kürzel, Neu).
7. Danach committen und die DMG bauen (`build-dmg.command`, hier bewusst nicht ausgeführt).
