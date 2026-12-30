# FUNDUS – Test- und Screenshot-Werkbank

Mit diesen Werkzeugen lässt sich FUNDUS bauen, gegen eine **frische, ausgedachte Bibliothek** starten, in
bestimmte Zustände bringen (Board, Auswahl, Suche, Sheet, Einstellungen …), als **Bild nur des App-Fensters**
aufnehmen und per Selbsttest prüfen – ohne die installierte App oder die echte Bibliothek zu berühren.

```bash
Werkzeuge/dev-build.sh                                   # Dev-Variante bauen (Debug)
Werkzeuge/dev-run.sh --out /tmp/x/pinnwand.png           # Demo-Bibliothek starten, Fenster aufnehmen
Werkzeuge/dev-run.sh -- -FundusSelbsttest /tmp/x/e.json  # Selbsttests, Exit-Code 0 = alles ok
```

## Sicherheitsmodell (das Wichtigste zuerst)

- **Eigene Identität:** Die Dev-App hat die Bundle-ID `de.dwbkd.fundus.dev` (die echte: `de.dwbkd.fundus`). Eigene
  Einstellungen, kein Zugriff auf deren Defaults. Der Dienst „An Fundus senden“ wird aus der gebauten Dev-App entfernt
  (und ihre Registrierung bei Launch Services danach neu eingelesen, siehe Stolpersteine).
- **Eigener Ort:** Gebaut wird nur nach `~/Library/Caches/Fundus-Dev/dd` – nie nach `build/` oder `dist/`
  (`dev-build.sh` verweigert einen Cache im Projekt). Jeder Lauf bekommt einen frischen Ordner `lauf.XXXXXX` im Cache
  und löscht ihn danach. Einen anderen Cache-Ordner (`FUNDUS_DEV_CACHE`) nehmen Skripte und App nur unterhalb von
  `~/Library/Caches` oder `/private/tmp` an (Exit 2 bzw. 5 sonst) – beide Sicherungen bleiben so unabhängig; aufgeräumt
  wird nur nach dem Muster `lauf.XXXXXX[.log|.bereit]`.
- **Zwei Sicherungen gegen die echte Bibliothek:**
  1. `dev-run.sh` übergibt `-dbOrt` selbst; nach `--` sind nur Paare `-Fundus… Wert` erlaubt (`-dbOrt`, `-backupOrt` …
     werden abgelehnt, ebenso die vom Skript gesetzten `-FundusDemo/-FundusBereit/-FundusBeenden/-FundusFenster` und
     `-FundusNetz`). Ein Wert darf nicht leer sein und nicht mit „-“ beginnen (Exit 2): So rutscht nie ein Schlüssel als
     „Wert“ durch (`-FundusSheet -dbOrt …`), und UserDefaults würde einen solchen Wert ohnehin stillschweigend verwerfen.
     `--bibliothek-kopie` nimmt nur Quellen aus `/private/tmp` oder dem Cache, nie die in den App-Defaults eingetragene
     echte Bibliothek, keine Symlinks, und kopiert nur (Quelle bleibt unverändert).
  2. Die App selbst (`Entwicklung.pruefeOrt`) arbeitet unter jedem `-Fundus…`-Argument **und in jeder Dev-Variante**
     (Bundle-ID `de.dwbkd.fundus.dev…`, auch ohne Argumente oder mit einem in ihren Einstellungen gespeicherten `dbOrt`)
     nur in `/private/tmp`, `/private/var/folders` oder `~/Library/Caches/Fundus-Dev` (Exit 5 sonst). Geprüft wird der
     aufgelöste Pfad (nie ein „..“; der vorhandene Teil per `realpath`, der fehlende Rest unverändert), und `Fundus.db`,
     `-wal`, `-shm`, `.fundus-demo`, `.vorschau`, `.erfasst`, `Beispieldateien` dürfen im Testordner keine Symlinks sein.
     Die Demo wird **nie** in einen Ordner mit fremder `Fundus.db` gelegt (Exit 4). Folge: Die Dev-App lässt sich nicht
     „einfach so“ starten (ohne `-dbOrt` in einem Testordner Exit 5) – das ist gewollt; ein normaler Xcode-Debug-Lauf mit
     der echten Bundle-ID bleibt davon frei, solange er kein `-Fundus…`-Argument bekommt. (Diese Bindung an die Bundle-ID
     ist nur aus dem Code und per Selbsttest der Erkennung belegt – ein Direktstart der Dev-App ist untersagt.)
- **Schreibziele sind gesperrt:** `dev-run.sh` prüft die Aufnahme (`--out`) und das Selbsttest-Ergebnis, die App selbst
  zusätzlich `-FundusSelbsttest` und `-FundusBereit` (`Entwicklung.istErlaubtesSchreibziel`; gilt für jede Dev-Variante,
  auch beim Direktstart ohne Skript). Erlaubt sind nur `*.png` / `*.json` / `*.bereit` unter `/private/tmp` oder dem Cache
  (Symlinks aufgelöst), ohne „..“, ohne Symlink und nie mit einem Namen `Fundus.db*`; Verstoß = Exit 5. Das Skript ersetzt zudem eine vorhandene Datei nur, wenn sie schon ein PNG bzw.
  JSON ist. Ein Tippfehler wie `--out ~/Desktop/Fundus.db` kann die echte Bibliothek so nicht erreichen.
- **Kein Netz:** Die Dev-App sperrt das Netz immer: Jede http(s)-Anfrage antwortet „200, leer“; Hosts auf `.invalid`
  schlagen fehl (so entsteht der „tote Link“). Es gibt dafür keinen Schalter mehr – `-FundusNetz` wurde entfernt (Regel:
  kein Netzwerkzugriff der App in Tests), das Skript lehnt es mit Exit 2 ab. **Grenze (geprüft):** Der Stub gilt nur für
  `URLSession.shared` (so arbeitet die Web-Erfassung); eine eigene `URLSession(configuration:)` umgeht ihn. Neue
  Netzzugriffe in der App deshalb über `URLSession.shared` führen oder den Stub in die `protocolClasses` eintragen.
- **Nur das Fenster:** Aufnahmen per `screencapture -l<Fenster-ID>`, nie Vollbild.
- **Nur eigene Prozesse:** `dev-run.sh` beendet ausschließlich die selbst gestartete PID (und prüft vorher, dass es
  noch das Dev-Binary ist). Niemals `pkill`/`killall` nach Namen – dabei träfe man die echte App. Prüfen, ob noch ein
  Dev-Prozess lebt: `pgrep -fl 'Fundus-Dev/d[d]'` (die Klammer verhindert, dass die Shell sich selbst trifft).
- **Notbremse (Lebensdauer):** Die App beendet sich nach `--lebensdauer` Sekunden (Standard 180) selbst **hart mit
  Exit 6** (`_exit`, im Log vermerkt) – auch bei `--behalten` und auch, wenn der Hauptthread hängt. Exit 6 und nicht 0,
  damit ein Selbsttest so nie „besteht“.
- **Keine Doppelläufe:** `dev-build.sh` (während des Bauens) und `dev-run.sh` (von vor dem Start bis nach der Aufnahme)
  halten dieselbe Sperre `werkbank.lock` im Cache. Parallele Aufrufe – auch ein Lauf während eines Builds – warten (bis
  15 min); sonst zeigt eine Aufnahme ein inaktives Fenster oder startet mit halb gebauter App. Verwaiste Sperren (toter
  Prozess) werden übernommen.
- **Release bleibt sauber:** Alles unter `Fundus/Debug/` steht in `#if DEBUG`. Prüfung am Release-Build
  (`FUNDUS_CONFIG=Release Werkzeuge/dev-build.sh`, danach das Produkt löschen): `strings -a` über **alle** Dateien in
  `Contents/MacOS` darf keines der Debug-Muster enthalten (`FundusDemo`, `FundusSelbsttest`, `FundusBereit`,
  `FundusBeenden`, `FundusZoom`, `Unbekanntes Argument`, `Atelier Kranich`, `OfflineProtokoll`, `ABBRUCH`, `Lebensdauer von`) –
  im Debug-Build liegt der Code in
  `Fundus.debug.dylib`, im Release gibt es nur `Fundus`. Zuletzt: Debug 1–4 Treffer je Muster, Release 0; `nm` findet die
  Debug-Typen nur im Debug-Build. (Muster mit Umlaut taugen nicht: `strings` trennt dort die Zeichenkette.)
- Echte Daten gehören nie in Screenshots oder Berichte. Die Kopie einer echten Bibliothek (`--bibliothek-kopie`) ist
  nur für `-FundusSelbsttest` gedacht und das **erzwingt** `dev-run.sh`: mit `--bibliothek-kopie` sind `--out`,
  `--behalten` und jedes andere Szenario Exit 5. Das JSON enthält nur Zähler, Integritätsstatus und Tabellennamen.

## dev-build.sh

```bash
Werkzeuge/dev-build.sh [--basis-neu]
FUNDUS_CONFIG=Release Werkzeuge/dev-build.sh     # Release muss ebenfalls kompilieren
```

Erzeugt das Projekt mit `xcodegen`, baut mit `xcodebuild` (ohne Signatur) und gibt nur Fehlerzeilen, Projektwarnungen,
„Neue Projektwarnungen: N“ und zuletzt `BUILD SUCCEEDED` / `BUILD FAILED` aus. Das volle Log liegt in
`~/Library/Caches/Fundus-Dev/build.log`.

- **Warn-Basis:** `warnungen-basis.txt` im Cache hält die bekannten Warnungen (zeilennummernfrei). „Neue
  Projektwarnungen“ zählt nur, was nicht darin steht. Ein inkrementeller Build zeigt nur Warnungen der neu
  kompilierten Dateien. Nach einem sauberen Voll-Build (`--basis-neu` = `clean build`) wird die Basis neu gesetzt.
  Aktuell bekannt (beide in `AppModell.swift`, nicht von der Werkbank): `rasterWeite` (MainActor-static) und
  `makeIterator` (async).
- Parallele Aufrufe warten über die Sperre `werkbank.lock` aufeinander (auch auf laufende `dev-run.sh`-Läufe).
- Nach dem Bauen entfernt das Skript den Dienst „An Fundus senden“ aus der Dev-App und liest ihre Registrierung bei
  Launch Services neu ein (`lsregister -f`); ein Release-Prüfbau (gleiche Dev-Bundle-ID) wird gleich wieder abgemeldet
  (`lsregister -u`) – danach genügt es, `dd/Build/Products/Release` zu löschen.
- Cache-Pfad, Sperre und `fehler()` kommen aus `gemeinsam.sh` (wird auch von `dev-run.sh` eingebunden).
- Exit-Codes: 0 ok · 2 Vorbereitung gescheitert oder Cache-Pfad abgelehnt · 3 falsche Bundle-ID · 4 Sperre nicht frei
  geworden · sonst der von `xcodebuild`.

## dev-run.sh

```bash
Werkzeuge/dev-run.sh [--out PNG] [--hell|--dunkel] [--fenster BxH] [--warte SEK] [--fensternr N]
                     [--behalten] [--lebensdauer SEK] [--trocken] [-- -Fundus… Wert …]
Werkzeuge/dev-run.sh [--bibliothek-kopie ORDNER] -- -FundusSelbsttest ergebnis.json
```

| Option | Bedeutung |
|---|---|
| `--out PNG` | Aufnahme des Fensters Nr. `--fensternr` nach `--warte` Sekunden (Standard 1 s). Nur `*.png` unter `/private/tmp` oder dem Cache (Exit 5 sonst), immer in sRGB; geht nicht zusammen mit `-FundusSelbsttest` |
| `--hell` / `--dunkel` | Erscheinungsbild (Standard dunkel) |
| `--fenster BxH` | Inhaltsgröße des Hauptfensters (Standard 1440x900 → PNG 2880x1800 px auf Retina) |
| `--fensternr N` | n-größtes sichtbares Fenster der App (1 = Hauptfenster, Sheets sind Teil davon, 2 = Einstellungsfenster) |
| `--bibliothek-kopie ORDNER` | statt der Demo eine **Kopie** von `Fundus.db` (+ -wal/-shm/.vorschau) aus ORDNER – **nur für den Selbsttest**: zusammen mit `--out`, `--behalten` oder anderen Szenarien als `-FundusSelbsttest` Exit 5 |
| `--behalten` | App und Lauf-Ordner nicht aufräumen; ausgegeben werden PID und Ordner. Die App endet nach `--lebensdauer` hart (Exit 6); vorher nur per `kill PID`. Danach den Ordner (und `.log`, `.bereit`) löschen |
| `--lebensdauer SEK` | Notbremse: nach SEK Sekunden beendet sich die App hart mit Exit 6 (Standard 180) |
| `--trocken` | zeigt nur den Plan (und prüft alle Argumente und Pfade), legt/startet nichts |

Ablauf: Prüfen (Argumente, Quelle, Schreibziele) → Sperre `werkbank.lock` → frischen Ordner anlegen (beim Selbsttest zuvor das
alte Ergebnis-JSON löschen) → App in eigener Sitzung starten, mit dem Lauf-Ordner als Arbeitsverzeichnis (relative
Schreibzugriffe landen so nie im Projekt/Nextcloud) → auf die Bereit-Datei warten (bis 120 s) → `--warte` → Aufnahme →
Warnungen der App ausgeben (siehe unten) → aufräumen. Bei `-FundusSelbsttest` wird stattdessen auf das Prozessende gewartet; die `SELBSTTEST …`-Zeilen werden
ausgegeben. **Exit 0 gibt es nur**, wenn die App Exit 0 meldet **und** im Log `SELBSTTEST Ergebnis: alles ok` steht
**und** das frische JSON `"ok": true` enthält – sonst Exit 6 mit Log-Ende (eine stumme App gilt nie als bestanden).

Exit-Codes: **0** ok · **1** Selbsttest fehlgeschlagen · **2** Aufruf/Voraussetzung (auch unzulässige Extra-Argumente,
Cache-Pfad, Sperre nach 15 min nicht frei) · **3** falsche Bundle-ID · **4** Demo verweigert (Ordner enthält fremde
`Fundus.db`) · **5** Quelle/Ort/Schreibziel abgelehnt (Skript oder App-Wächter; wird durchgereicht) · **6** App vorzeitig
beendet, Lebensdauer abgelaufen oder Selbsttest ohne gültiges Ergebnis · **7** nach 120 s nicht bereit (Selbsttest:
nicht fertig) · **8** Aufnahme fehlgeschlagen · **9** Szenario nicht (ganz) hergestellt (App meldete `WARNUNG`, s. u.).

### Szenario-Fehler: Exit 9 statt „0 = ok“

Ein Lauf, dessen `-Fundus…`-Argumente nicht gegriffen haben (Tippfehler im Schlüssel oder Namen, unlesbare Zahl,
Zeitüberschreitung beim Warten), lieferte früher still Exit 0 und das Bild des Grundzustands – für Vorher-Nachher-Vergleiche
wertlos. Jetzt gilt: Die App schreibt jede solche Beobachtung als `[Entwicklung] WARNUNG: …` ins Log (`Entwicklung.warne`);
`dev-run.sh` gibt die Zeilen nach der Aufnahme als `WARNUNG: …` aus (das Log wird beim Aufräumen gelöscht), nennt die Anzahl
und endet mit **Exit 9**. Das Bild bleibt liegen, **zeigt aber vermutlich den Grundzustand – dann nicht vergleichen**.
Gemeldet werden: unbekanntes `-Fundus…`-Argument (Schlüssel, die nicht in `Entwicklung.bekannt` stehen), `-FundusZoom`
nicht als Zahl mit Dezimalpunkt lesbar oder außerhalb 0.25 bis 4, `-FundusBoard` keine ganze Zahl oder größer als die Zahl
der Leinwände, unbekanntes `-FundusSheet`, `-FundusOnboarding` zusammen mit einem Argument, das eine geöffnete Bibliothek braucht, `-FundusAuswahl` ohne Fund, `-FundusEinpassen`/`-FundusEinstellungen` mit einem
anderen Wert als YES/NO, `-FundusOhneGlas`/`-FundusVerbinden` mit einem anderen Wert als YES/NO, `-FundusRaster`, `-FundusSeitenleiste`, aber auch `-FundusAktivitaet`, `-FundusSammlung`, `-FundusSammlungEditor` oder
`-FundusKatalog` mit unbekanntem Wert bzw. Namen (`-FundusHervorheben`/`-FundusVersionenAuswahl` ohne Wirkung ebenfalls), `-FundusHover` ohne passende Karte (oder mit einer Karte in einer eingeklappten Mappe), `-FundusMarkierung` ohne passenden Bereich (oder mit weniger als 2 Objekten darin),
ein nicht schreibbares `-FundusFoto`-Bild, `-FundusLangeNotiz` mit einem anderen Wert als YES/NO,
`-FundusFilter` ohne Trefferliste nach 5 s, fehlender ⌘,-Menüpunkt, jede Zeitüberschreitung beim Warten (Hauptfenster, Leinwandgröße,
Gesundheits-Check, Indizierung), `-FundusEinpassen`, wenn der Inhalt auch bei 25 % über das Fenster hinausreicht, und ein
fehlgeschlagenes Aktivieren der App. Keine Warnung ist **eine Suche ohne Treffer** (`-FundusSuche Unsinn`): So entsteht die
Leerzustand-Aufnahme, sie kostet nur die volle Wartezeit von 5 s (im Log als Hinweis vermerkt). Bei `-FundusSelbsttest` werden
die Warnungen nur ausgegeben; Exit-Code und Urteil bestimmen allein die Tests. Das Skript selbst prüft nur, was nie in der App
ankäme (leere oder mit „-“ beginnende Werte, gesperrte Schlüssel); Schlüssel und Werte kennt allein die App – so bleibt jedes
neue Szenario-Argument ohne Änderung am Skript möglich.

`fenster-id.swift` ermittelt die CGWindowID (n-größtes Layer-0-Fenster ≥ 50×50 pt eines Prozesses); `dev-run.sh`
kompiliert es bei Bedarf nach `~/Library/Caches/Fundus-Dev/fenster-id`.

## Startargumente der App (nur Debug)

`-Name Wert`, gelesen aus der Argument-Domain. `dev-run.sh` setzt die mit * markierten selbst (und lehnt sie in den
Extra-Argumenten ab); nach `--` sind nur Paare `-Fundus… Wert` erlaubt, alles andere Exit 2. Werte sind nie leer und beginnen
nie mit „-“; **Zahlen schreibt man mit Dezimalpunkt** (`1.5`, nicht `1,5` – `Double("1,5")` ist `nil`), Schalter mit `YES`
oder `NO` (nicht `ja`/`true`). Was die App nicht versteht, meldet sie als `WARNUNG` (Exit 9, siehe oben).

| Argument | Wirkung |
|---|---|
| `-FundusDemo YES` * | legt die Demo-Bibliothek in `-dbOrt` an (oder nutzt sie wieder, wenn dort der Marker `.fundus-demo` liegt) |
| `-FundusKanban w` | legt zwei ausgedachte Kanban-Boards an: `board` zeigt das erste, `karte` öffnet darin eine Karte, `leinwand` bleibt auf der Leinwand (nur die Reiter kommen dazu), `ziehen` hält eine Karte mitten im Zug fest |
| `-FundusKanban ordner…` | Boards mit ausgedachten Ordnern und Dateien unter `<Bibliothek>/Kanban-Beispiele/`: `ordner` (Übersicht), `ordnerkarte` (offene Karte), `ordnerunten` (Karte unten), `ordnerfehlt` (fehlende Ziele), `ordnerziehen`/`ordnerspalte` (Ablege-Hervorhebung an Karte bzw. Spalte) |
| `-FundusKanban uebersicht…` | Seitenleiste: `uebersicht` (Boards, Fällig, Ordner), `uebersicht-karte` (mit offener Karte), `uebersicht-suche` / `uebersicht-suche-leinwand` (Schnellsuche im Board bzw. auf der Leinwand) |
| `-FundusKanban platz…` | Board als Objekt auf der Leinwand: `platz` (groß und als Pille, mit Verbindung), `platz-ziehen` (Karte mitten im Zug), `platz-wahl` (Board-Wahl am Dock), `platz-export` (gelöschtes Board als Platzhalter, Bild-Export nach `/private/tmp/fundus-leinwand/export.png`) |
| `-FundusBoard n` | Board Nr. n (ganze Zahl, 1-basiert, höchstens so viele wie es Leinwände gibt) ist beim Start aktiv |
| `-FundusAuswahl Name` | wählt Karte, Mappe oder Notiz, deren Name/Text so beginnt (Groß/klein und Akzente egal), und zentriert sie |
| `-FundusHover Name` | zeigt die **Karte** (Datei, Link oder Finder-Ordner – Mappen, Zettel und Textfelder haben keinen Hover), deren Name so beginnt, im Hover-Zustand (Lift, Schnellaktionen oben rechts); wählt sie **nicht** aus und zentriert die Ansicht nur, wenn kein `-FundusAuswahl` angegeben ist. Warnung, wenn keine Karte passt oder die Karte in einer eingeklappten Mappe verborgen ist |
| `-FundusSuche Text` | öffnet die Schnellsuche mit diesem Text (ohne Treffer: Leerzustand, kein Fehler – wartet aber 5 s; mit `-FundusSemantik YES` zählen auch Treffer unter „Ähnliche Bedeutung“) |
| `-FundusZoom z` | Zoom setzen (1 = 100 %, erlaubt 0.25 bis 4, mit Dezimalpunkt) |
| `-FundusEinpassen YES` | Inhalt einpassen, ohne unter den schwebenden Paneelen zu liegen. Ist der Inhalt dafür selbst bei 25 % zu breit bzw. zu hoch, beginnt er links bzw. oben bündig am freien Bereich; reicht er auch dann über das Fenster hinaus, gibt es eine WARNUNG (dann ein größeres `--fenster`) |
| `-FundusSheet name` | `hilfe` · `neu` („Neu in FUNDUS 1.3“, ohne den Merker `neuInVersionGesehen` zu berühren; die Seite erscheint in der Werkbank nie von allein) · `gesundheit` · `kuerzel` · `haftung` · `link` · `reparatur` · `sync` (Details zu den Sync-Hinweisen) · `leinwandloeschen` (Rückfrage „Leinwand löschen?“ für die letzte Leinwand der Demo, „Neue Leinwand“; ein Alert; die Aufnahme mit `--out` zeigt ihn, `-FundusFoto` ist damit nicht geprüft) |
| `-FundusOnboarding YES` | zeigt die Begrüßung mit der Ordnerwahl (Willkommens-Ansicht) statt der Bibliothek: der Bibliotheksort wird nur im Speicher geleert, nichts wird geöffnet, angelegt oder in die Einstellungen geschrieben. Daneben gelten nur `-FundusDemo`, `-FundusBereit`, `-FundusBeenden`, `-FundusFenster`, `-FundusOhneGlas` und `-FundusRaster`; jedes andere Szenario-Argument meldet eine WARNUNG (Exit 9). Das Bereit-Signal setzt die Begrüßung selbst |
| `-FundusEinstellungen YES\|intelligenz\|vorschlaege\|ki\|sync\|spotlight\|kurzbefehle` | öffnet das Einstellungsfenster (ist dann Fenster Nr. 2); `sync` scrollt zu „Sync & Sicherung“ (Journal-Modus, Sperrdatei, Sicherung vor 1.3); `intelligenz` scrollt es zusätzlich zur Gruppe „Intelligenz & Datenschutz“ (sie liegt unterhalb des sichtbaren Teils), `vorschlaege` zu „Schlagwort-Vorschläge aus Text“ (darunter Bilder), `ki` zur KI-Kurzbeschreibung samt „Neu berechnen“ und „Alle Vorschläge löschen“, `spotlight` zur Gruppe „Spotlight & Kurzbefehle“ (Spotlight-Schalter, Vorschaubild, Aufräum-Knopf), `kurzbefehle` zum zweiten Schalter darin |
| `-FundusSperrdatei fremd\|frisch\|verwaist` | **nur Demo.** Legt VOR dem Öffnen eine Sperrdatei `Fundus.lock` in den Demo-Ordner. `fremd`: anderer Mac (synthetischer Name), Herzschlag vor 4 s → die Sperr-Frage (Sheet „Die Bibliothek ist gerade auf einem anderen Mac geöffnet“) steht offen; `frisch`: ein anderer lebender Prozess dieses Macs → „bereits in einem anderen FUNDUS geöffnet“; `verwaist`: anderer Mac, Herzschlag vor 10 Minuten → keine Frage, das Banner meldet „Zuletzt nicht sauber beendet“. Bei offener Frage kommen Bereit-Signal und `-FundusFoto` von einer Nebenaufgabe (die Wurzel erreicht `nachStart` nicht); `--out` zeigt also das Fenster MIT Sheet. Jeder Fall wird per `SperrdateiWaechter.pruefe()` gegengeprüft (Abweichung = WARNUNG) |
| `-FundusSperrAntwort trotzdem\|abbrechen` | nur zusammen mit `-FundusSperrdatei fremd\|frisch`: beantwortet die Frage selbst. `abbrechen` zeigt die Begrüßung mit dem roten Hinweis „nicht geöffnet“ (vor der ersten Bibliothek) bzw. den Toast, `trotzdem` die geöffnete Bibliothek |
| `-FundusKonfliktkopie YES` | **nur Demo.** Legt eine leere Datei `Fundus (conflicted copy 2026-12-18 093012).db` in den Demo-Ordner → Banner „Konfliktkopie der Datenbank gefunden“ (kritisch; „Details“, „Im Finder zeigen“, ausblenden) |
| `-FundusVorab YES` | **nur Demo.** Setzt `user_version` der Demo auf 0 (wie eine Bibliothek aus 1.2): das Öffnen legt `Fundus.db.vor-1.3` an, das Banner „Sicherung angelegt“ meldet es einmalig |
| `-FundusSemantik YES\|NO\|ohneModell\|ohneModellAn` | Bedeutungssuche nur für diesen Lauf (Registrierungs-Domäne, nichts wird gespeichert; ohne das Argument bleibt sie aus). `YES` schaltet sie ein und wartet vor dem Szenario, bis alle Karten erfasst sind (WARNUNG, wenn keine oder nicht alle; bei `-FundusSuche` auch, wenn „Ähnliche Bedeutung“ leer bleibt); `ohneModell` simuliert einen Mac ohne Sprachmodell (Funktion aus: Hinweis und gesperrter Schalter in den Einstellungen); `ohneModellAn` ebenso, aber eingeschaltet (Zustand nach einem macOS-Update ohne Modell: Hinweis auch unter der Schnellsuche). Beispiel: `-FundusSemantik YES -FundusSuche "Preisangebot Kleidergeschäft"` → Angebot_Modehaus steht oben unter „Ähnliche Bedeutung“. **Nur Demo:** auf die Modellkennung hat das Argument keinen Einfluss, die Demo-Texte sind klein – die Treffer sind rangbasiert (immer bis zu 8), nicht alle sind inhaltlich nah |
| `-FundusVorschlaege YES\|NO\|ki\|kiUebernommen\|kiGesperrt` | Tag-Vorschläge nur für diesen Lauf (Registrierungs-Domäne, nichts wird gespeichert; ohne das Argument bleiben sie aus, in jedem Selbsttest auch). `YES` schaltet „aus Text“ und „Motive und Farben in Bildern“ ein und wartet vor der Aufnahme, bis die Analyse steht (WARNUNG, wenn die gewählte Karte weder Vorschläge noch Beschreibung hat – dann eine andere Karte wählen, z. B. `-FundusAuswahl Konzept_v3`). `ki` schaltet zusätzlich die KI-Kurzbeschreibung ein – **synthetisch**: Ein Ersatz-Erzeuger liefert einen festen Satz, das echte Systemmodell wird nie gerufen (zeigt „KI-generiert – bitte prüfen“); `kiUebernommen` übernimmt die Beschreibung der gewählten Karte schon als Kommentar (zweite Zeile im Kartenfuß); `kiGesperrt` meldet die KI als „nicht verfügbar“ (gesperrter Schalter mit Grund in den Einstellungen). Beispiel: `-FundusVorschlaege ki -FundusAuswahl Konzept_v3` (Inspektor mit zweiter Zeile), `--fensternr 2 -- -FundusVorschlaege ki -FundusEinstellungen ki` |
| `-FundusSpotlight an\|vorschau\|kurzbefehle\|aus` | **nur Demo.** „Spotlight & Kurzbefehle“ nur für diesen Lauf einschalten, ohne etwas in den Einstellungen der Dev-App zu speichern: Die Einstellungen zeigen eine Ersatz-Instanz des Dienstes (`SpotlightDienst.ersatz`) mit eigener Suite in `NSTemporaryDirectory()`, eigener Domain-Wurzel `fundustest…` und eigenem Merker. `an` baut den Index wirklich im Spotlight der Dev-App auf (nur Demo-Karten, ohne Bilder; wartet auf „n Einträge indexiert.“, in der Demo 31), `vorschau` zusätzlich mit Vorschaubildern und eingeschalteten Kurzbefehlen, `kurzbefehle` nur den Kurzbefehle-Schalter. Der Index wird **sofort danach wieder geleert** – nach dem Lauf liegt nichts im System; der Schalter-Zustand der Oberfläche bleibt für die Aufnahme. Zusammen mit `-FundusEinstellungen spotlight` für Aufnahmen. Ungültiger Wert → „WARNUNG“ |
| `-FundusPraesentation n` | startet die Präsentation bei Folie n (1 = erste) **im Fenster, ohne Vollbild** – der Mac wechselt in keinen Vollbild-Space, die Aufnahme hat die Fenstergröße (Titelleiste bleibt sichtbar, im echten Vollbild gibt es sie nicht). Folien = Bereiche der Leinwand (Demo: `-FundusBoard 2` „Kampagne“ hat drei). WARNUNG bei ungültiger Zahl oder mehr als es Folien gibt; ohne Bereiche (`-FundusBoard 3`) startet nichts, die Aufnahme zeigt den Hinweis „Lege Bereiche an …“ (2,8 s, kein Fehler). Der Start räumt Auswahl und Filter ab wie im Betrieb |
| `-FundusPraesentationZustand z` | nur mit `-FundusPraesentation`: `anzeige` (Standard: Fortschritt „2 / 3 · Entwurf“ bleibt fest stehen – sonst blendet er nach 2 s aus und die Aufnahme wäre ein Glücksspiel) · `ruhig` (Anzeige fest weg, wie nach 2 s) · `hilfe` (Tastenübersicht „?“) · `schwarz` („B“) · `zahl` (Sprungzahl „12“ getippt) · `auto` (Anzeige wie im Betrieb; dann `--warte` klar unter oder über 2 s wählen). Bei gesperrtem Bildschirm (Exit 8) `-FundusFoto pfad.png` **mit** `-FundusOhneGlas YES` nehmen: Unter Liquid Glass zeichnet `-FundusFoto` Anzeige und Hilfe (Paneele) nicht mit |
| `-FundusPraesentationVollbild YES` | nutzt das **echte Vollbild** des Fensters (ändert den Bildschirm des Nutzers – nur bewusst und kurz): wartet auf den Übergang, meldet Fensterstil, Darstellungsoptionen und Größen ins Log, hält 4 s (dabei zeigt `pmset -g assertions` zwei Einträge „FUNDUS Präsentation“), beendet selbst und meldet den Zustand danach. Gedacht mit `--behalten --lebensdauer 60` und ohne `--out` (das Fenster liegt in einem anderen Space) |
| `-FundusHTMLExport Ordner` | führt den **echten HTML-Export** (Paket, alle Leinwände der Demo) in `Ordner` aus – derselbe Weg wie der Dialog (`starteHTMLExport`), wartet auf das Ende und schreibt den Pfad der `index.html` ins Log. `Ordner` muss unter `/private/tmp`, `/private/var/folders` oder dem Dev-Cache liegen (sonst Exit 5, kein Symlink-Umweg); fehlt er, wird er angelegt. Nur auf der Demo (sonst WARNUNG: der Export kopiert Dateien). Es öffnet sich nie Finder oder Browser; der Toast „fertig“ bleibt stehen. Das Ergebnis lässt sich im Browser ansehen (`file://…/index.html`, `#t=hell` oder `#t=dunkel`) |
| `-FundusHTMLExportOptionen a,b` | nur mit `-FundusHTMLExport`: `zip` · `kommentare` · `einzeldatei` (Standard: Paket, ohne ZIP, ohne Kommentare) |
| `-FundusHTMLExportPanel w` | öffnet das Export-Panel (Sheet): `YES` (Zielordner „Freigaben“ in der Demo gewählt) · `ohneZiel` · `zip` · `kommentare` · `einzeldatei` · `auswahl` (zwei Karten gewählt) · `alle` · `fehler` (Ziel ist ein schreibgeschützter Ordner: rote Zeile, „Exportieren“ gesperrt) · `leer` (mit `-FundusBoard 3`: „Hier gibt es nichts zu exportieren“). Das Sheet erscheint in der Aufnahme des Hauptfensters (`--out`), kein eigenes Fenster |
| `-FundusHTMLExportZustand z` | pinnt den Toast: `laeuft` (Fortschritt mit „Abbrechen“; ein Export der Demo ist zu schnell zum Fotografieren) oder `fehler` (**echter** Export in einen schreibgeschützten Demo-Ordner – der Fehlertext ist der echte; kein `WARNUNG`) |
| `-FundusOhneGlas YES` | Paneele (`.paneel()`) nutzen auch ab macOS 26 das Material statt Liquid Glass – damit lassen sich beide Pfade fotografieren (Standard: Glas ab macOS 26) |
| `-FundusRaster stil` | Raster der Leinwand nur für diesen Lauf: `punkte` · `linien` · `aus` (wirkt über die Registrierungs-Domäne, schreibt nichts in die Einstellungen der Dev-App) |
| `-FundusSeitenleiste wert` | Seitenleiste nur für diesen Lauf: `an` · `aus` (zeigt nur den schmalen Griff) · `bereiche` · `sammlungen` · `aktivitaet` (zeigt zusätzlich den Abschnitt). Registrierungs-Domäne wie `-FundusRaster`, schreibt nichts – auch den gemerkten Abschnitt (`seitenleisteAbschnitt`) nie |
| `-FundusSammlung Name` | öffnet die Sammlung (eigene oder Vorlage, Schreibweise egal, z. B. `Konzept-Fassungen`, `PDFs`) mit ihren Ergebnissen; wählt den Abschnitt „Sammlungen“ selbst |
| `-FundusHervorheben YES` | schaltet „Auf Leinwand hervorheben“ für die geöffnete Sammlung ein (Pille „n Karten hervorgehoben · m auf anderen Leinwänden“, übrige Karten gedimmt); WARNUNG ohne geöffnete Sammlung oder ohne Treffer auf der aktiven Leinwand |
| `-FundusSammlungEditor Name\|neu` | öffnet den Regel-Editor für eine eigene Sammlung (z. B. `"Alte Leinwand"` mit grauer Zeile „Ziel nicht mehr vorhanden“) oder leer (`neu`). Das Sheet ist ein eigenes Fenster: **nur per Bildschirmaufnahme (`--out`) sichtbar, nicht mit `-FundusFoto`** |
| `-FundusAktivitaet filter` | zeigt den Abschnitt „Aktivität“ mit dem Filter `geaendert` · `neu` · `unberuehrt` · `ohneMappe` · `ohneTags` · `fehlend` |
| `-FundusVersionenAuswahl YES` | drückt „Ältere Versionen auswählen“ für die mit `-FundusAuswahl` gewählte Karte (z. B. `-FundusAuswahl Konzept_v2`); wartet vorher auf die Versionsgruppen |
| `-FundusMarkierung Bereich` | markiert alle Objekte im Bereich, dessen Name so beginnt (→ die Ordnen-Leiste erscheint; „Material“ markiert 14 Objekte). Warnung, wenn es den Bereich nicht gibt oder weniger als 2 Objekte darin liegen |
| `-FundusVerbinden YES` | startet den Verbinden-Modus (Dock-Knopf gefüllt, Hinweis „1. Element wählen“) |
| `-FundusMeldung Text` | zeigt den Export-Toast mit diesem Text (er verschwindet nach 2,8 s von selbst – darum wird er erst unmittelbar vor dem Bereit-Signal gesetzt; `--warte` höchstens 2 lassen) |
| `-FundusReiter n` | legt n (1 bis 20) zusätzliche Leinwände an, die zweite mit sehr langem Namen; aktiv ist danach die letzte – prüft, dass der Reiterstreifen kürzt und scrollt, statt überzulaufen (nur in der frischen Demo-Bibliothek sinnvoll) |
| `-FundusSymbolfilter name` | setzt den Symbolfilter (SF-Symbol-Name, z. B. `checkmark.circle.fill`) → Pille „Nur dieses Symbol“ in der Kontextzeile |
| `-FundusFilter Text` | setzt den Leinwand-Filter (wie „Auf Leinwand filtern“ in der Schnellsuche) → Filter-Pille mit Trefferzahl, Nicht-Treffer gedimmt |
| `-FundusLangeNotiz YES` | hängt jeder Notiz mit Text zehn weitere Zeilen an (nur im Speicher, nichts wird gespeichert) – prüft, dass zu langer Text am Blatt endet statt auf die Leinwand zu hängen. Gut mit `-FundusAuswahl "Schrift prüfen"` und `-FundusZoom 1.0` |
| `-FundusFoto datei.png` | schreibt vor dem Bereit-Signal ein Bild des Fensterinhalts nach `datei.png` (Endung `.png`, in einem Testordner – sonst bricht der Lauf wie bei `-FundusBereit` mit Exit 5 ab). **Nur zusammen mit `-FundusOhneGlas YES` aussagekräftig:** Mit Liquid Glass zeichnet diese Aufnahme (`cacheDisplay`) keine Paneele – Kopfleiste, Seitenleiste, Dock und Mini-Karte fehlen vollständig; im Material-Pfad stimmt sie fast pixelgleich mit einer Bildschirmaufnahme überein (ohne Fensterrahmen, Titelleiste und Unschärfe). Gedacht für gesperrten Bildschirm, auf dem `screencapture` mit Exit 8 scheitert |
| `-FundusKatalog seite` | öffnet den Designsystem-Katalog (`Fundus/Debug/DemoKatalog.swift`) als zweites Fenster (Fenster Nr. 2, Größe passt sich dem Inhalt an): `farben` (Flächen, Text, Akzent, Status, Objekt- und Textfarben, Schrift, Raster) · `komponenten` (Paneele über unruhigem Grund, IconKnopf-Zustände, Chips, TypBadge, SegmentReiter, Hover-Lift) · `formulare` (Knopfstile in allen Größen samt Gefahr-Knopf, Textfeld, Segmentschalter, Abschnittskopf, Problemzeilen, Leerzustand groß/kompakt, Einstellungsgruppe) |
| `-FundusFenster BxH` * | Größe des Hauptfensters; wird auf dem Hauptbildschirm zentriert |
| `-FundusBeenden Sek` * | Notbremse: harter Abbruch mit Exit 6 nach Sek Sekunden (`--lebensdauer`) |
| `-FundusBereit Pfad` * | legt die Datei an, sobald das Szenario steht (nur `*.bereit` in einem Testordner) |
| `-FundusSelbsttest Pfad.json` | führt die Selbsttests aus, schreibt das JSON (nur `*.json` in einem Testordner), beendet mit Exit 0/1 |
| `-FundusViele N` | **nur Last.** Füllt die Demo-Leinwand 1 vor dem Start mit N Karten (1 bis 20 000), N/10 Zetteln, N/100 Mappen und N/10 Verbindungen (über eine zweite `Ablage` in die Demo-Bibliothek, `Fundus/Debug/EntwicklungLast.swift`). Die Karten sind Web-Links ohne Vorschau und ohne Netz |
| `-FundusWache datei.log` | schreibt ein Protokoll (`*.log` unter `/private/tmp` oder dem Cache) und meldet jede Runde des Hauptthreads über 50 ms als `BUSY n ms [Schritt]` – die Messgröße für „hängt“ |
| `-FundusStress schwenken\|zoomen\|tippen\|ziehen\|alleloeschen\|export\|alles` | **nur Last.** Läuft nach dem Szenario und schreibt `ERGEBNIS …` (Dauer, längste Runde, Summe der Runden, Speicher) und `VERGLEICH` (Datenbank gegen Speicher nach dem Löschen und Widerrufen); beendet die App danach mit Exit 0. Nur zusammen mit `-FundusViele` und `-FundusWache` sinnvoll. **Aussagekräftig nur in einer optimierten Kopie** (Debug-Zeiten sind 5 bis 10 Mal länger): Projektkopie mit `SWIFT_OPTIMIZATION_LEVEL=-O` in `dev-build.sh`, eigener `FUNDUS_DEV_CACHE` und `FUNDUS_DEV_ID`, Lauf mit `--behalten` und eigener PID-Beendigung |

Immer gesetzt: `-haftungBestaetigt YES -backupAktiv NO -ApplePersistenceIgnoreState YES -NSQuitAlwaysKeepsWindows NO
-AppleLanguages (de)` (kein Willkommensdialog, kein Backup-Lauf, keine wiederhergestellten Fenster, deutsche Oberfläche).

Vor der Aufnahme setzt die App den Mauszeiger aus dem Fenster (sonst hängen Hover-Effekte an seiner Position),
wartet, bis alle Karten indiziert sind (Vorschauen und Volltext fertig), und meldet sich über Launch Services als
aktive App an (sonst graue Fensterknöpfe).

### Rezepte

Der Ordner `S` muss unter `/private/tmp` (oder im Cache) liegen; `dev-run.sh` legt ihn bei Bedarf an.

```bash
S=/private/tmp/shots
Werkzeuge/dev-run.sh --out $S/pinnwand.png
Werkzeuge/dev-run.sh --hell --out $S/kampagne.png -- -FundusBoard 2
Werkzeuge/dev-run.sh --out $S/uebersicht.png -- -FundusBoard 2 -FundusEinpassen YES
Werkzeuge/dev-run.sh --out $S/auswahl.png -- -FundusAuswahl Konzept_v3
Werkzeuge/dev-run.sh --out $S/suche.png -- -FundusSuche Konzept
Werkzeuge/dev-run.sh --out $S/suche-leer.png -- -FundusSuche Unsinnxyzq      # Leerzustand, Exit 0 (wartet 5 s)
Werkzeuge/dev-run.sh --out $S/gesundheit.png -- -FundusSheet gesundheit
Werkzeuge/dev-run.sh --fensternr 2 --out $S/einstellungen.png -- -FundusEinstellungen YES
Werkzeuge/dev-run.sh --fenster 1000x700 --out $S/onboarding.png -- -FundusOnboarding YES                # Begrüßung (Ordnerwahl)
Werkzeuge/dev-run.sh --out $S/reparatur.png -- -FundusSheet reparatur
Werkzeuge/dev-run.sh --out $S/sperre.png -- -FundusSperrdatei fremd                                  # Sperr-Frage (auch: frisch, mit -FundusSperrAntwort abbrechen)
Werkzeuge/dev-run.sh --out $S/banner.png -- -FundusKonfliktkopie YES -FundusVorab YES              # Banner + „+1“; Details: -FundusSheet sync
Werkzeuge/dev-run.sh --fensternr 2 --out $S/sync.png -- -FundusEinstellungen sync                  # „Sync & Sicherung“
Werkzeuge/dev-run.sh --fensternr 2 --out $S/spotlight.png -- -FundusEinstellungen spotlight -FundusSpotlight vorschau   # „Spotlight & Kurzbefehle“, alles an
Werkzeuge/dev-run.sh --out $S/leer.png -- -FundusBoard 3                                              # leere Leinwand: Leerzustand
Werkzeuge/dev-run.sh --fensternr 2 --out $S/katalog-formulare.png -- -FundusKatalog formulare
Werkzeuge/dev-run.sh --fenster 1100x700 --out $S/klein.png -- -FundusZoom 1
Werkzeuge/dev-run.sh --fensternr 2 --out $S/katalog-farben.png -- -FundusKatalog farben
Werkzeuge/dev-run.sh --hell --fensternr 2 --out $S/katalog-komp.png -- -FundusKatalog komponenten -FundusOhneGlas YES
Werkzeuge/dev-run.sh --hell --out $S/raster-linien.png -- -FundusRaster linien
# Chrome (Kopfleiste, Dock, Seitenleiste, Inspektor, Toast, Mini-Karte)
Werkzeuge/dev-run.sh --fenster 900x600 --out $S/chrome-min.png -- -FundusAuswahl "Schrift prüfen"   # kleinstes Fenster, Notiz-Inspektor
Werkzeuge/dev-run.sh --out $S/seitenleiste-zu.png -- -FundusSeitenleiste aus
Werkzeuge/dev-run.sh --fenster 900x600 --out $S/reiter.png -- -FundusReiter 8                        # viele und lange Reiter
Werkzeuge/dev-run.sh --out $S/ordnen.png -- -FundusMarkierung Material                              # Ordnen-Leiste (Mehrfachauswahl)
Werkzeuge/dev-run.sh --fenster 900x600 --out $S/stapel.png -- -FundusVerbinden YES -FundusMeldung "Als Bild exportiert: Pinnwand.png"
Werkzeuge/dev-run.sh --fenster 900x600 --out $S/pillen.png -- -FundusFilter entwurf -FundusSymbolfilter checkmark.circle.fill -FundusAuswahl Konzept_v3
# Präsentation (Vollbild-Modus; Folien = Bereiche)
Werkzeuge/dev-run.sh --hell --out $S/praesentation.png -- -FundusBoard 2 -FundusPraesentation 2                  # Folie 2 von 3 mit Fortschrittsanzeige
Werkzeuge/dev-run.sh --fenster 900x600 --out $S/praesentation-hilfe.png -- -FundusBoard 2 -FundusPraesentation 1 -FundusPraesentationZustand hilfe
Werkzeuge/dev-run.sh --out $S/praesentation-leer.png -- -FundusBoard 3 -FundusPraesentation 1                      # keine Bereiche: Hinweis statt Präsentation
# HTML-Paket (Nur-Lesen-Betrachter): Panel, Toast, echter Export
Werkzeuge/dev-run.sh --hell --out $S/html-panel.png -- -FundusHTMLExportPanel YES -FundusOhneGlas YES
Werkzeuge/dev-run.sh --dunkel --fenster 900x600 --out $S/html-panel-auswahl.png -- -FundusHTMLExportPanel auswahl
Werkzeuge/dev-run.sh --out $S/html-panel-fehler.png -- -FundusHTMLExportPanel fehler
Werkzeuge/dev-run.sh --out $S/html-toast-fertig.png -- -FundusHTMLExport $S/export          # echter Export, danach steht der Toast „fertig“
Werkzeuge/dev-run.sh --hell --out $S/html-toast-laeuft.png -- -FundusHTMLExportZustand laeuft
Werkzeuge/dev-run.sh --out $S/html-toast-fehler.png -- -FundusHTMLExportZustand fehler
# Objekte (Karten, Mappen, Bereiche, Zettel, Verbindungen)
Werkzeuge/dev-run.sh --out $S/karte-nah.png -- -FundusZoom 1.6 -FundusAuswahl Konzept_final        # Auswahlring, Glow, Griffe, Pfeilspitzen am Kartenrand
Werkzeuge/dev-run.sh --hell --out $S/karte-hover.png -- -FundusZoom 1.6 -FundusHover Konzept_final  # Lift + Schnellaktionen (Material-Leiste oben rechts)
Werkzeuge/dev-run.sh --out $S/mappe-zu.png -- -FundusZoom 1.6 -FundusAuswahl Recherche              # eingeklappte Mappe als Kapsel
Werkzeuge/dev-run.sh --hell --out $S/mappe-offen.png -- -FundusZoom 1 -FundusAuswahl Bildmaterial   # ausgeklappte Mappe mit Kopfzeile
Werkzeuge/dev-run.sh --out $S/zettel.png -- -FundusZoom 1.6 -FundusAuswahl "Schrift prüfen"          # Notizzettel, Eselsohr, Auswahlring
```

**Feste Prüffälle** (nach jeder Gestaltungsänderung wiederholen und mit den Vorher-Bildern vergleichen): `pinnwand.png`
(dunkel), `kampagne.png` hell (`--hell`), `klein.png` (`--fenster 1100x700`; seit dem Chrome-Umbau überlappt dort nichts mehr –
die Bereiche-Navigation ist die einklappbare Seitenleiste), die Chrome-Rezepte oben bei `--fenster 900x600` (hell und dunkel),
`uebersicht.png`, `auswahl.png`, `suche.png`, `suche-leer.png`, `einstellungen.png`,
`gesundheit.png`, `onboarding.png`, die Sheets (`hilfe`, `kuerzel`, `haftung`, `link`, `reparatur`) und `leer.png` – je hell und dunkel. Jeder Lauf muss Exit 0 liefern; Exit 9 heißt: Szenario nicht hergestellt, Bild nicht verwenden.

Neues Szenario: in `Entwicklung.szenario(_:)` ein weiteres `-Fundus…`-Argument auswerten und die passende `AppModell`-Funktion
aufrufen. Den Schlüssel in **`Entwicklung.bekannt`** eintragen (sonst meldet jeder Lauf damit „Unbekanntes Argument“ und endet mit
Exit 9; die Warnung nennt diese Stelle). Jeden Fehlerfall (nichts gefunden, nicht lesbar, Zeitüberschreitung) mit
`Entwicklung.warne(…)` melden, nie still ignorieren – das Skript gibt die Meldung aus und endet mit Exit 9. Alles bleibt in
`#if DEBUG`; im App-Code selbst gibt es nur drei einzeilige Haken in `AppModell` (zwei in `starteFallsMoeglich`, einer in
`oeffne(ort:)`, je mit dem Kommentar „DEBUG-Hook“).

## Demo-Bibliothek

Ausgedacht: Agentur „Atelier Kranich“, Kunde „Modehaus Fernblick“. Alle Dateien (PDFs mit echtem Text, Bilder, ein
Ordner) werden bei jedem Lauf neu gezeichnet (`Beispieldateien/`), danach wie in der App indiziert (Vorschau, Text,
OCR). Der Marker `.fundus-demo` enthält die beim Anlegen gezählten Zahlen.

Zahlen: 3 Boards · 28 Karten · 2 Mappen · 13 Notizen/Textfelder · 5 Verbindungen · 6 Bereiche · 1 defekte Karte (unverändert
seit Paket U1: keine neuen Karten, nur gestreute Daten).
IDs und Positionen sind **deterministisch** (zwei Läufe liefern dieselbe Datenbank, geprüft). Wer die Demo erweitert,
hängt neue Objekte **nur hinten an**, damit bestehende IDs und alte/neue Screenshots vergleichbar bleiben.

- **Board 1 „Pinnwand“** (59 %): Textfelder „Herbst-Kampagne 2026“ (H1) und „Launch · KW 44“ (H2); Bereiche
  Entwürfe / Freigabe / Material; Karten 6–8 Konzept_v1–v3, 9 Konzept_final (Symbol „freigegeben“), 10 Plakat_A3,
  11 Briefing_Kunde, 12 Altes_Angebot_2024 (14 Monate alt), 13 **Layout_Variante_B (defekt: Datei fehlt)**,
  14 Angebot_Modehaus; Zettel (einer als Checkliste); Mappe „Bildmaterial“ (offen, Karten 15–21, darin ein
  Finder-Ordner-Verweis); Mappe „Recherche“ (eingeklappt, Karten 3–5: Notizen_Kickoff.txt, Texte_Webseite.md, toter
  Link „Altes Wiki“); zwei Website-Links (1, 2); fünf beschriftete Verbindungen.
- **Board 2 „Kampagne“** (77 %, zeigt Folie 1): drei Bereiche 1280×800 („1 Idee“, „2 Entwurf“, „3 Freigabe“) wie eine
  Folienreihe, Textfelder, Zettel, Karten 22–28 (Duplikate von Board-1-Dateien). `-FundusEinpassen YES` zeigt alle drei.
- **Board 3 „Neue Leinwand“**: leer (Leerzustand).

**Gestreute Daten (Paket U1).** Damit „Aktivität“ und „Versionen“ etwas zu zeigen haben, tragen einige Karten Alter:
Konzept_v1/v2/v3 sind vor 9/3/1 Tagen geändert und vor 12/5/1 Tagen hinzugefügt, Briefing_Kunde vor 20 Tagen, Altes_Angebot_2024
vor 400 Tagen hinzugefügt (`DemoBibliothek.karte(… alterTage:)` setzt die Dateizeit vor dem Einfügen,
`streueDatenUndSammlungen()` die Hinzufüge-Zeit). Karten mit Versionsnamen: Konzept_v1 · v2 · v3 · final (Board 1) und v3 · final
(Board 2) – daran hängen Inspektor-Gruppe „Versionen“ und das Symbol „neuere Version“ (Konzept_v1 und v2 haben es, v3 und final nicht).
**Die Demo-Bibliothek selbst enthält keine gespeicherten Sammlungen** (der Migrationstest der Sammlungs-Logik verlangt das);
vier Aufnahme-Sammlungen („Kundenprojekte“, „Druckfreigabe“, „Konzept-Fassungen“ und „Alte Leinwand“ mit stillgelegter
Bedingung) legt erst ein Szenario-Argument an (`-FundusSammlung`, `-FundusSammlungEditor`, `-FundusAktivitaet`,
`-FundusSeitenleiste sammlungen`), und nur, wenn es noch keine gibt.

Die Karten-Indizierung in `DemoBibliothek.anreichern` spiegelt `AppModell.anreichern` – bei Änderungen dort bitte hier
nachziehen.

## Selbsttests

```bash
Werkzeuge/dev-run.sh -- -FundusSelbsttest /tmp/x/ergebnis.json; echo $?
Werkzeuge/dev-run.sh --bibliothek-kopie /private/tmp/…/ordner-mit-Fundus.db -- -FundusSelbsttest /tmp/x/e.json
```

**Der vollständige Lauf braucht `--lebensdauer 900`** (die Voreinstellung 180 s endet vorher mit Exit 6):
`Werkzeuge/dev-run.sh --lebensdauer 900 -- -FundusSelbsttest /private/tmp/x/e.json`.

Die App öffnet die Bibliothek, führt alle Tests aus und schreibt ein JSON:
`bibliothek` (Zähler, `integrityCheck`, `journalMode`, `tabellen`), `tests` (`name`, `ok`, `detail`) und `ok`.
Auf der Konsole erscheint je Test eine Zeile `SELBSTTEST ok|FEHLER Name`. Exit 0 = alles ok, 1 = mindestens ein Test
fehlgeschlagen (oder Bibliothek nicht lesbar). `dev-run.sh` gibt Exit 0 nur weiter, wenn zusätzlich `alles ok` im Log
steht und das frisch geschriebene JSON `"ok": true` hat (sonst 6). Ein Test, der hier nichts zu prüfen hat (z. B.
Demo-Tests gegen eine Kopie), meldet `uebersprungen(...)` und zählt als bestanden.

Mitgeliefert: `integrity_check` ok · Demo-Zahlen unverändert (feste Sollwerte in `Selbsttests.demoSoll` **und** der
Marker `.fundus-demo` – wer die Demo erweitert, passt Konstante und die Zahlen im Abschnitt „Demo-Bibliothek“ an) · Wächter der Werkbank
(Nutzerordner, „..“ und Symlinks werden abgelehnt, Testorte nicht) · Demo vollständig indiziert (Vorschauen da, Volltext
findet „Wärme“). Gegen die Migrationskopie der echten Bibliothek laufen nur der Integritätstest, der Wächtertest und die
Zähler.

Zusätzlich liegt `Fundus/Debug/SelbsttestsWaechter.swift` bereit (`gruppeWaechter()`): die Bedingungen, mit denen die App ihre
eigenen Schreibziele prüft (Endung, nie `Fundus.db*`, nur Testordner, kein Symlink – `Entwicklung.istErlaubtesSchreibziel`),
der Symlink-Alarm für `Beispieldateien` und die Erkennung der Dev-Variante. Geprüft mit einem Mutationstest (jede Bedingung
einzeln ausgebaut → der Test schlägt an, Exit 1). **Angemeldet** über `gruppeWaechter()` in `gruppenDesign()` in
`Fundus/Debug/SelbsttestsDesign.swift` (Hook des Redesign-Strangs, der auch `Entwicklung.swift` besitzt; `Selbsttests.swift`
selbst bleibt unverändert); die Reihenfolge der Gruppen ist dem Test egal. Dort hängt auch `gruppeDesignKontrast()`
(`SelbsttestsDesignKontrast.swift`: Hell/Dunkel-Auflösung, WCAG-Kontraste samt Knopf-Tönungen der Sheets, Farbwähler-Markierung, Palette) –
Stand Arbeitspaket 4 (Feinschliff) meldet ein Selbsttest 19 Tests.

Neuen Test ergänzen, z. B. `Fundus/Debug/SelbsttestsSuche.swift`:

```swift
#if DEBUG
extension Selbsttests {
    static func gruppeSuche() {
        registriere("Suche: Volltext findet Konzept-PDFs") {
            let n = kontext.db.lies("SELECT COUNT(*) FROM volltext WHERE volltext MATCH 'inhalt:warme'") { $0.ganz(0) }.first ?? 0
            return n >= 5 ? nil : "nur \(n) Treffer"      // nil = bestanden, sonst Fehlertext
        }
    }
}
#endif
```

und in `Selbsttests.sammle()` die Zeile `gruppeSuche()` eintragen (bei parallelen Strängen stattdessen in die Hook-Funktion
des Strangs, siehe „Parallele Stränge“ am Ende dieser Datei). `kontext.app` gibt Zugriff auf `AppModell`,
`kontext.db` ist eine zweite, nur lesend genutzte Datenbankverbindung.

## Bekannte Stolpersteine

- **Fokus und Bildschirm:** Jeder Lauf meldet die Dev-App als aktive App an – sie schiebt sich kurz vor andere
  Fenster – und setzt den Mauszeiger aus dem Fenster. Schläft oder sperrt der Bildschirm, können Aufnahmen schwarz
  ausfallen oder mit Exit 8 enden; das ist **bewusst nicht abgefangen** (den Bildschirm zu wecken, wäre ein Eingriff in
  die Umgebung des Nutzers). Wer das braucht, hält den Mac vorher wach (z. B. `caffeinate -d`), nach Absprache mit dem Nutzer.
  Der Lauf selbst verhindert nur den Leerlauf-Systemschlaf.
- **Erster Lauf nach dem Neustart** kann deutlich länger dauern (Quick Look/Vision kalt; einmal 46 s gemessen).
  Üblich sind 4–5 s; das Limit liegt bei 120 s. Ein Lauf, der in „nicht bereit“ (Exit 7) endet, zeigt das Log-Ende.
- **Farbprofil der Aufnahmen:** `screencapture` übernimmt das Profil des Bildschirms – je nach Einstellung sRGB oder
  Display P3, und das wechselte zwischen zwei Läufen am selben Tag. Viewer ohne Farbverwaltung (auch das Bildlese-Werkzeug
  der Agenten) zeigen P3 blass (ein Cyan 42/186/194 wird zu 93/183/192), und Vorher-Nachher-Bilder wären nicht
  vergleichbar. Darum rechnet `dev-run.sh` jede Aufnahme mit `sips -m` nach sRGB um (bei sRGB bleibt sie pixelgleich).
  Ältere Aufnahmen prüft man mit `sips -g profile Datei.png`.
- **Einstellungsfenster:** `showSettingsWindow:` lässt sich von außen nicht mehr senden; die Werkbank löst den
  Menüpunkt mit ⌘, aus. Sheets (Hilfe, Gesundheits-Check, …) sind Teil der Hauptfenster-Aufnahme, Menüs und
  Kontextmenüs werden nicht erfasst.
- **Launch Services:** Der Start meldet die Dev-App unter `~/Library/Caches/Fundus-Dev/dd/…` an (sie beansprucht keine
  Dateitypen oder URL-Schemata; ihre Registrierung enthält nach `dev-build.sh` den Dienst „An Fundus senden“ nicht mehr).
  Vollständig aufräumen (nur wenn keine Dev-App läuft):
  1. `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u <Pfad zur Dev-App>`
  2. `rm -rf ~/Library/Caches/Fundus-Dev` (danach `dev-build.sh --basis-neu`)
  3. Einstellungen der Dev-App: `defaults delete de.dwbkd.fundus.dev` – **nur diese Domain mit `.dev`**, nie
     `de.dwbkd.fundus` (die echte App); dahinter steht die Datei `~/Library/Preferences/de.dwbkd.fundus.dev.plist`.
- **Beenden aus einem Main-Queue-Block hängt:** `NSApp.terminate(nil)` in einem `DispatchQueue.main`-Block kehrt nie
  zurück, weil die Antwort von `applicationShouldTerminate` (`.terminateLater`) über dieselbe Haupt-Queue käme – ein
  verschachtelter Runloop leert sie nicht. Deshalb ist die Lebensdauer eine harte Notbremse auf einer globalen Queue.
  ⌘Q ist davon **nicht** betroffen (Ereignis-Runloop): ein eingespeistes ⌘Q-Tastenereignis beendete den Dev-Build
  sauber mit Exit 0, der direkte Aufruf im Main-Queue-Block hing bis zur Notbremse (Experiment, nicht eingecheckt).
- **Verbindungs-Beschriftungen (behoben im Redesign-Paket Objekte):** Die Pillen von `VerbindungPunkt` (`Leinwand/Verbindungen.swift`)
  saßen im Dev-Build als winziger Punkt im Leinwand-Ursprung. Ursache war die Reihenfolge `offset` vor `overlay`; jetzt hängt der
  Inhalt als Overlay an einem 0×0-Anker und wird **danach** an die Linienmitte verschoben. Prüfen per `pinnwand.png`: die fünf
  Pillen „Basis für“ (2×), „gehört zu“, „Feedback“, „Motiv für“ liegen in der Mitte ihrer Linien (hell wie dunkel).
- **Beobachtungen für die Gestaltung:** Bei 1440×900 überlappt die Bereiche-Navigation die untere Kante der
  Werkzeugleiste um etwa 10 pt, bei 1100×700 deutlich (Rezept `--fenster 1100x700`); im hellen Modus ist die H2
  „Launch · KW 44“ (Neon-Cyan auf hellem Papier) schwach lesbar. Beides im Redesign beheben; die Szenarien `--fenster 1100x700`
  und `--hell` bleiben dafür feste Prüffälle (siehe Rezepte).
- **Bildvergleich ist nicht überall pixelgleich:** Die Gesundheits-Aufnahme zeigt den Pfad der defekten Karte mit dem zufälligen
  Ordnernamen `…/lauf.XXXXXX/Beispieldateien/…`; dieser Streifen (eine Textzeile) unterscheidet sich bei jedem Lauf (zwei Läufe
  direkt nacheinander: ca. 5000 Pixel). Beim Vergleichen mit `PIL.ImageChops.difference` die Zeile ausnehmen oder die Bounding-Box
  prüfen. Pixelgleich waren bei gleichem Szenario u. a. Pinnwand dunkel/hell und Board 2; bei Auswahl und Suche wichen zwei Aufnahmen
  verschiedener Läufe um 6–7 Pixel ab (Ursache nicht untersucht – einen kleinen Schwellwert zulassen).
- **Konto-Name im Bild:** Die Einstellungsaufnahme zeigt den Lauf-Ordner `/Users/<Konto>/Library/Caches/Fundus-Dev/lauf.…`. Für
  Bilder, die nach außen gehen, `FUNDUS_DEV_CACHE=/private/tmp/…` setzen (Pfad ohne Konto-Namen) – und zwar für **beide**
  Skripte: `dev-run.sh` sucht die App unter `$CACHE/dd`, es braucht also einen eigenen Build dort (Voll-Build, ca. 30–40 s) mit
  eigener Launch-Services-Registrierung; danach `lsregister -u <App>` und den Ordner löschen, sonst endet der Lauf mit Exit 2.

## Parallele Stränge (zwei Arbeitskopien gleichzeitig)
- **`FUNDUS_DEV_ID`**: eigene Dev-Bundle-ID je Strang (Standard `de.dwbkd.fundus.dev`; erlaubt nur Präfix `de.dwbkd.fundus.dev`, z. B. `de.dwbkd.fundus.devlogikx`) – eigene Einstellungen, eigene LaunchServices-Registrierung. Zusammen mit `FUNDUS_DEV_CACHE` (eigener DerivedData-/Lauf-Ordner) für `dev-build.sh` und `dev-run.sh` setzen.
- **Globale App-Sperre** (`~/Library/Caches/Fundus-Dev/app.lock`): `dev-run.sh` hält sie nur, solange die App läuft. Läufe verschiedener Stränge gehen dadurch nacheinander (Warten bis 1 h ist normal); gebaut werden darf parallel.
- **Selbsttest-Hooks** (eine Datei je Strang, `Selbsttests.swift` selbst bleibt unverändert): `SelbsttestsLogikBasis/X/Y/Z.swift` (`gruppenLogikBasis()` … `gruppenLogikZ()`), `SelbsttestsDesign.swift` (`gruppenDesign()`), `SelbsttestsIntegration.swift` (`gruppenIntegration()`).
