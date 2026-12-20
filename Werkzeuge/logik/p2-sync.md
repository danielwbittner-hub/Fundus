# Paket 2 – Sync-Schutz: Journal-Automatik, Sperrdatei, Erkennung von Konfliktkopien und ersetzten Dateien

Schutz für Sammlungen, die in einem Sync-Ordner (Nextcloud, iCloud Drive, Dropbox, OneDrive, Google Drive …) oder auf einem Netzlaufwerk liegen und von mehreren Macs geöffnet werden. Ohne Oberfläche: alles liefert Daten (Befunde, Texte, Hinweise, Fragen); Dialog, Banner und Einstellungen baut die Oberflächen-Integration (Kapitel 7, mit übersetzungsgeprüftem Code). Gebaut sind die Stufen 1, 2, 3 und 5 der Recherche; **Stufe 4 (schreibgeschützte Sitzung) ist bewusst nicht gebaut** (Kapitel 9).

Getestet: 17 Selbsttests `Sync-Schutz/…` (Kapitel 8), Debug + Release grün, Migrationsprobe mit der Kopie der echten Bibliothek grün (Zählungen und `integrity_check` unverändert, `journalMode` weiter `wal`, Prüfsummen der Kopie vorher/nachher gleich). Eine `Fundus.lock` entsteht in der App nicht: `SyncSitzung(` und `uebernehme(` haben außerhalb der Tests und des Pakets keinen Aufrufer, erst die Anbindung (Kapitel 7) legt sie an. Rein additiv: kein Schema, Version 1.2 öffnet dieselbe Datenbank weiter (aber siehe die Warnung).

> **Version 1.2 kippt die Datei bei jedem Öffnen zurück auf WAL** (`PRAGMA journal_mode=WAL` im alten `Datenbank.init`) und lässt leeres `-wal` und `-shm` liegen. Das ist kein Fehler dieses Pakets, sondern der Grund, warum **alle Macs, die dieselbe Sammlung öffnen, FUNDUS 1.3 brauchen** (die Texte der Einstellung sagen es). Öffnet 1.3 die Datei danach wieder, stellt es sie ohne Meldung um (Selbsttest „Version 1.2 kippt die Datei …“). Schreibt ein Mac mit 1.2 in eine Sammlung, die 1.3 im DELETE-Modus offen hat, tauchen `-wal`/`-shm` mit Inhalt im Ordner auf: `SyncSitzung` meldet das als kritischen Hinweis `nebendateien` (Kapitel 4).

| Datei | Inhalt |
|---|---|
| `Fundus/Speicher/Datenbank.swift` | `enum Journal`, `journal`, `letzteAenderung`; `init(pfad:journal:)` mit Öffnungsprobe und `PERSIST_WAL=0`; `schliesse()`; `checkpoint() -> Bool`; `checkpointFallsRuhig(nach:)`; Schutz gegen Aufrufe nach `schliesse()` (kleine Hunks in `init`, `deinit`, `exec`, `schreibe`, `letzteID`, `checkpoint`) |
| `Fundus/Speicher/Ablage.swift` | nur `init(dbURL:journal:)` (Standard `.wal`, also unverändert) und `checkpoint() -> Bool` (2 Hunks) |
| `Fundus/Speicher/Ablage+SyncSchutz.swift` | `journalModus()`, `letzteAenderung()`, `schliesse()`, `syncWartung(vorher:ruhe:)` (enthält den Ruhe-Checkpoint) |
| `Fundus/Logik/SyncSchutz/Sperrdatei.swift` | `enum Sperrdatei` (Befunde, Entscheidungen, Texte, Systemabfragen) und `SperrdateiWaechter` (Datei + Herzschlag-Timer) |
| `Fundus/Logik/SyncSchutz/SyncErkennung.swift` | `enum SyncErkennung`: Sync-Dienst, Netzlaufwerk, Cloud-Platzhalter |
| `Fundus/Logik/SyncSchutz/KonfliktKopien.swift` | `enum KonfliktKopien`: Konfliktkopien von `Fundus.db` und Nebendateien im Ordner |
| `Fundus/Logik/SyncSchutz/SyncSchutz.swift` | `enum SyncSchutz`: `JournalWahl`, Entscheidung beim Öffnen (`Frage`, `Antwort`, `Plan`, `Entscheidung`), `Hinweis`, `Nebendateien`, `DateiStand`/`Wache`/`Wartung`, `statusText` |
| `Fundus/Logik/SyncSchutz/SyncSitzung.swift` | `SyncSitzung` (`@MainActor`, `ObservableObject`): hält Sperre, Wartungsschleife und die aktuellen Hinweise einer geöffneten Sammlung |
| `Fundus/Debug/SelbsttestsSync{Datenbank,Logik,Ablauf}.swift` | die Tests; angemeldet in `gruppenLogikY()` (`SelbsttestsLogikY.swift`, drei Zeilen) |

Neue Namen im Modul: `Datenbank.Journal`, `Sperrdatei`, `SperrdateiWaechter`, `SyncErkennung`, `KonfliktKopien`, `SyncSchutz`, `SyncSitzung`; alles andere ist darin verschachtelt. In der App-Schicht sind **keine** Dateien geändert; ohne die Anbindung aus Kapitel 7 bleibt die App wie sie ist (WAL, keine Sperre, kein Banner).

## 1. Datenbank und Ablage (Stufen 1 und 3, Mechanik)

```swift
Datenbank(pfad: String, journal: Datenbank.Journal? = nil) throws   // .wal | .delete | nil = Modus der Datei NICHT anfassen
db.journal                        // tatsächlicher Modus nach dem Öffnen (maßgeblich, nicht der Wunsch)
db.schliesse()                    // sqlite3_close_v2: letzter Checkpoint, danach liegt nur Fundus.db da; später scheitern alle Aufrufe leise
@discardableResult db.checkpoint() -> Bool           // false = nicht vollständig (fremder Leser hält das WAL) oder Datenbank zu; im DELETE-Modus true
db.checkpointFallsRuhig(nach: 5)  // periodisch: schreibt nur, wenn seit `ruhe` Sekunden nichts geschrieben wurde
Ablage(dbURL: URL, journal: Datenbank.Journal? = .wal) throws        // Standard .wal = Verhalten wie bisher
// Ablage+SyncSchutz (alle im Actor, also mit await):
journalModus() -> Datenbank.Journal · letzteAenderung() -> Date · schliesse()
syncWartung(vorher: SyncSchutz.DateiStand?, ruhe: TimeInterval = 5) -> SyncSchutz.Wartung
```

- **`journal: nil` ist der Standard von `Datenbank` und Pflicht für jede Zweitverbindung** (Selbsttest-Verbindung, Poller in `Entwicklung`): Ein `PRAGMA journal_mode=WAL` einer zweiten Verbindung kippt eine ruhende DELETE-Datei für alle (gemessen, Recherche E14; der Mutationstest in Kapitel 8 weist es nach). Folge für andere Stränge: **Eine mit `Datenbank(pfad:)` neu angelegte Testdatenbank startet jetzt im DELETE-Modus** (früher WAL); wer WAL braucht, ruft `Datenbank(pfad:, journal: .wal)`. `Ablage(dbURL:)` bleibt bei WAL.
- **Öffnungsprobe:** Eine gesperrte, defekte oder nicht lesbare Datei wirft jetzt „Datenbank ist nicht lesbar“, wo vorher eine **leere Bibliothek** erschien (und `Schema` darauf angelegt worden wäre). Bei exklusiv gesperrter Datei wartet die Probe 3 s (`busy_timeout`, gemessen 3,2 s); `AppModell.oeffne` ruft `Ablage(dbURL:)` auf dem Haupt-Thread, ein Netz-/Sperrfall kann den Start also bis zu 3 s anhalten (wie bisher jeder langsame Dateizugriff dort).
- **`PERSIST_WAL=0`** wird immer vor dem Moduswechsel gesetzt: Apples SQLite lässt `-wal`/`-shm` sonst nach `close` liegen (Standard 1, gemessen). Das App-Ende (`exit`) ruft kein `close`: Wer saubere Ordner will, ruft `SyncSitzung.beende()` bzw. `Ablage.schliesse()` (Kapitel 7.2). Reihenfolge in `init`: busy_timeout → Probe → PERSIST_WAL → Modus (nur bei Wunsch) → foreign_keys → Ist-Modus zurücklesen.
- **Moduswechsel braucht exklusiven Zugriff.** Hält eine zweite Verbindung die WAL-Datei offen (auch eine ruhende), scheitert die Umstellung WAL→DELETE sofort (gemessen: 0,00 s, „database is locked“); `journal` meldet den tatsächlichen Modus, `SyncSitzung` macht daraus den Hinweis `modusNichtUmgestellt`. DELETE→WAL ohne weitere offene Verbindung gelingt (getestet).
- **Hot-Journal beim Öffnen:** Die Probe zwingt SQLite, ein heißes `-journal` vor dem Moduswechsel zurückzurollen (Selbsttest: Absturzbild mitten in einer Transaktion, geöffnet mit `.wal` → Ausgangszeilen, `integrity_check` ok). Ein WAL-Stand eines „abgestürzten“ Schreibers wird beim Öffnen mit `.delete` übernommen und der Ordner danach sauber (alle 500 Zeilen).
- **Ruhe-Checkpoint:** nur im WAL-Modus wirksam. `Datenbank.letzteAenderung` wird bei jedem Schreiben (`exec`, `schreibe`) und bei jedem Checkpoint gesetzt; die Dateiwache nutzt dasselbe (Kapitel 4).

## 2. Sperrdatei (Stufe 2)

`Fundus.lock` neben `Fundus.db`, JSON (sortierte Schlüssel, ISO-8601, sekundengenau): `sitzung`, `host` (Computername, nur Anzeige), `geraet` (SHA-256 der Hardware-UUID, 32 Hex-Zeichen: entscheidet „gleicher Mac?“; die Roh-UUID gehört nicht in einen Sync-Ordner), `benutzer`, `pid`, `appVersion`, `start`, `herzschlag`. Herzschlag alle 20 s (atomares Schreiben über eine `.sb-`-Temporärdatei, die Sync-Clients ignorieren), veraltet nach 90 s.

**Die Sperrdatei ist ein Hinweis, kein Mutex.** Sie verhindert nicht, dass zwei Macs dieselbe Sammlung öffnen, solange der Sync die Datei noch nicht geliefert hat, der andere Mac schläft oder beide gleichzeitig starten; wer „Trotzdem öffnen“ wählt, übernimmt sie bewusst. Das steht in `Sperrdatei.erklaerung` (Einstellungen/Hilfe) und im Text der Frage.

**Datenschutz und Größe.** Die Datei nennt Computername und FUNDUS-Version im Klartext (die Gerätekennung nur als Hash) und **keinen Kontonamen** (`benutzer` bleibt als leerer Schlüssel im JSON); `Sperrdatei.erklaerung` sagt das ausdrücklich, die Einstellungen zeigen den Text. Wer den Sammlungsordner teilt (z. B. eine Nextcloud-Freigabe), teilt diese Angaben mit. Der Wächter liest alle 5 s; damit eine fremde oder defekte Datei unter dem Namen nicht beliebig viel Speicher belegt, liest `Sperrdatei.lies(_:) -> Data?` höchstens `Sperrdatei.maxBytes` (64 KB) und meldet Größeres als `unlesbar` (Rückgabe: `nil` = nicht lesbar oder fehlend, leeres `Data()` = zu groß; Test `Sync-Schutz/Sperrdatei: Befunde …`).

| Befund (`Sperrdatei.Befund`) | Bedeutung | Reaktion |
|---|---|---|
| `frei` | keine Datei | öffnen |
| `unlesbar` | kein gültiges JSON (halb synchronisiert, defekt) oder größer als 64 KB (`Sperrdatei.maxBytes`) | wie frei, Info-Hinweis `sperrdateiFehler` |
| `eigene` | diese Sitzung oder derselbe Prozess | öffnen |
| `eigenerAbsturz` | gleicher Mac, Prozess existiert nicht mehr (auch: PID wiederverwendet, Prozess jünger als Herzschlag + 5 s) | still übernehmen |
| `andererProzess` | gleicher Mac, Prozess lebt (zweite Instanz, Dev-Build) | **Frage** |
| `fremdFrisch` | anderer Mac, Herzschlag < 90 s alt (auch in der Zukunft) | **Frage** |
| `fremdVeraltet` | anderer Mac, ≥ 90 s | übernehmen, Hinweis `sperreVeraltet` („nicht sauber beendet“) |

„Gleicher Mac“ entscheidet die Gerätekennung, nur ohne sie (auf beiden Seiten) der Rechnername. Der Herzschlag überschreibt **nie** eine fremde lebende Sperre: `SperrdateiWaechter` meldet über `beiFremderSperre` genau einmal je Fremdsitzung (→ Hinweis `fremdeSperre`, kritisch). `beende()` löscht nur die eigene Sperre und beendet den Wächter: Danach schreibt auch ein verspäteter `schlage()` (z. B. der Aufwachen-Task von `SyncSitzung.aufgewacht()`, der erst nach dem Beenden an die Reihe kommt) keine Sperre mehr, bis `uebernehme()` erneut aufgerufen wird (Selbsttest; ohne das lebte die gelöschte Sperre für den anderen Mac 90 s lang wieder auf). Fehler (Ordner nicht beschreibbar …) landen in `fehler`; der Wächter wirft nie und fasst `Fundus.db` nie an.

```swift
SperrdateiWaechter(ordner: URL, umgebung: Sperrdatei.Umgebung = Sperrdatei.Umgebung())
w.pruefe() -> Sperrdatei.Befund          // liest, schreibt nichts
w.uebernehme(intervall: 20, beiFremderSperre: ((Sperrdatei.Inhalt) -> Void)? = nil)   // schreibt die Sperre + startet den Timer
w.schlage()                              // ein Herzschlag-Schritt (nach dem Aufwachen)
w.beende()                               // löscht die eigene Sperre, stoppt den Timer
w.fehler: String?                        // letzter Schreib-/Löschfehler, threadsicher, blockiert nie
Sperrdatei.frage(_ b: Befund, jetzt: Date) -> SyncSchutz.Frage?   // nur bei andererProzess/fremdFrisch
Sperrdatei.erklaerung                    // Text für Einstellungen/Hilfe
```

`Sperrdatei.Umgebung` (Sitzungs-ID `sitzung`, `host`, `geraet`, `pid`, `appVersion`, Uhr `jetzt`, Prozessabfrage `prozess`) ist für Tests austauschbar. Die Prozessabfrage ist `kill(pid, 0)` plus `sysctl`-Startzeit (EPERM = lebt, PID ≤ 1 = tot).

## 3. Journal-Automatik und Erkennung (Stufen 3 und 5)

**Wahl** (`SyncSchutz.JournalWahl`: `automatisch` (Standard) · `immerWAL` · `immerDELETE`), gespeichert in UserDefaults (Kapitel 6). `SyncSchutz.journal(sync:wahl:)`: automatisch → DELETE, wenn der Ordner geteilt ist (`SyncErkennung.Befund.istGeteilt` = Sync-Dienst erkannt, Netzlaufwerk oder Cloud-Platzhalter `SF_DATALESS`), sonst WAL. Die Wahl gilt ab dem nächsten Öffnen (kein Umschalten im laufenden Betrieb).

**`SyncErkennung.pruefe(ordner:home:) -> Befund`** (Dateizugriff, ca. 1 ms): Marker im Ordner und in Vorfahren bis zum Home-Ordner (`.sync_<hex>.db`, `._sync_*.db`, `.csync_journal.db` = Nextcloud/ownCloud-Client; `.stfolder` = Syncthing; `.dropbox`), `isUbiquitousItem` (iCloud), Pfadregeln (`~/Library/Mobile Documents`, `~/Library/CloudStorage/<Anbieter>`), Ordnername unter Home (nur Indiz: Dropbox, OneDrive, Google Drive, Nextcloud, ownCloud, kDrive), `statfs` (kein lokales Volume oder smbfs/nfs/afpfs/webdav/cifs/ftp), `lstat` (Cloud-Platzhalter). Symlinks werden zuerst aufgelöst. Je Dienst zählt der stärkste Beleg (Marker > Pfad > Ordnername); bei einem Pfadtreffer wird nichts mehr aufgelistet.

**`KonfliktKopien.finde(in: URL)`** (und `finde(in: [String])` für Namenslisten) liest nur die Namen im Sammlungsordner: Nextcloud `Fundus (conflicted copy [Benutzer ]yyyy-MM-dd hhmmss).db…` und `Fundus_conflict-…` (**belegt**, aus dem Programm des Clients), dazu Dropbox/„Konflikt“, Seafile, Syncthing, iCloud `Fundus 2.db`, `Fundus (1).db`, OneDrive `Fundus-<Rechner>.db` (**unsicher**: aus Dokumentation; der Text trägt den Fehlalarm-Hinweis). Endungen `.db`, `.db-wal`, `.db-shm`, `.db-journal`, `.lock`. `Fundus.db.vor-1.3`, `….part`, `….sb-…` und `Fundus.lock` selbst treffen kein Muster (getestet).

**Öffnen-Entscheidung** (`SyncSchutz.pruefeVorOeffnen(ordner:waechter:wahl:home:jetzt:) -> Entscheidung`: sammelt Befunde, schreibt nichts; die reine Variante `entscheide(sync:sperre:konflikte:nebendateien:wahl:jetzt:)` ist ohne Systemzugriff testbar):

```swift
enum Entscheidung: Equatable { case oeffnen(Plan); case fragen(Frage, trotzdem: Plan) }
struct Plan: Equatable { let journal: Datenbank.Journal; let sync: SyncErkennung.Befund; let hinweise: [Hinweis] }
struct Frage: Equatable { let titel: String; let text: String }
enum Antwort: CaseIterable { case abbrechen, trotzdem }   // .beschriftung: „Abbrechen“ / „Trotzdem öffnen“
```

Bei `Abbrechen` darf **nichts** geändert werden: bisherige Sammlung, ihre Sperre und der gespeicherte Ort bleiben (deshalb Prüfen und Fragen, bevor die bisherige Sammlung geschlossen wird).

`SyncSchutz.statusText(sync:journal:)` liefert eine Zeile für die Einstellungen („Sync-Ordner: Nextcloud · Journal: DELETE“, „Lokaler Ordner · Journal: WAL“, „Netzlaufwerk (smbfs)“).

## 4. Hinweise und Dateiwache (Stufe 5)

`SyncSchutz.Hinweis`: `art`, `schwere` (`info` < `warnung` < `kritisch`), `text`, `id` = Art (je Art höchstens einer); `SyncSchutz.sortiere` = schwerstes zuerst.

| Art | Quelle | Schwere |
|---|---|---|
| `sperreVeraltet` | Plan (vor dem Öffnen) | warnung |
| `fremdeSperre` | Herzschlag findet fremde lebende Sperre | kritisch |
| `sperrdateiFehler` | unlesbare Sperre (Plan) oder Schreib-/Löschfehler | info |
| `konfliktkopien` | Plan und `aktualisiereKonflikte()` | kritisch (belegt) / warnung (unsicher) |
| `nebendateien` | **vor dem Öffnen** nur im geteilten Ordner: `-journal` mit Inhalt, oder `-wal` mit Inhalt bei Ziel DELETE. **Im Betrieb**: `-journal` mit Inhalt, oder im DELETE-Modus `-wal` mit Inhalt (ein anderer Schreiber) | warnung / kritisch |
| `dateiErsetzt`, `dateiFehlt` | Dateiwache | kritisch |
| `dateiGeaendert` | Dateiwache | warnung |
| `modusNichtUmgestellt` | Ist-Modus ≠ Plan (WAL statt DELETE: warnung, umgekehrt: info) | warnung / info |

Leeres `-wal` und `-shm` (normale Reste von 1.2) lösen **nie** einen Hinweis aus; ein `-wal` mit Inhalt im lokalen WAL-Betrieb ebenfalls nicht. Beim schreibenden Öffnen stellt SQLite WAL und Journal selbst wieder her; der Hinweis warnt nur vor gemischter Herkunft (Journal oder WAL gehört nicht zur Hauptdatei daneben, Recherche E13 b1/b2: still gemischter Stand, `integrity_check` ok).

**Dateiwache** (`SyncSchutz.DateiStand` = Gerät + Inode + Größe + Änderungszeit + Zeitpunkt der Messung; `SyncSchutz.Wache.vergleiche(alt:neu:eigeneAenderung:)` → `unveraendert | eigeneAenderung | ersetzt | vonAussenGeaendert | fehlt`):

- anderes Gerät oder andere Inode ⇒ **`ersetzt`**, immer (ein Sync-Client hat die Datei per Umbenennen ausgetauscht; im WAL-Modus schreibt FUNDUS danach still in die ausgehängte Datei, im DELETE-Modus scheitern Lesen und Schreiben mit einem SQLite-Fehler, Recherche E10).
- Datei fehlt ⇒ `fehlt`.
- gleiche Inode, Größe oder Zeit anders: **nur wenn die Sitzung seit der letzten Messung nicht selbst geschrieben hat** ⇒ `vonAussenGeaendert`; sonst `eigeneAenderung` (jeder eigene Commit ändert Größe/Zeit, auch der Ruhe-Checkpoint). `Datenbank.letzteAenderung` liefert den Zeitpunkt.
- Grenze (`shortcut:` im Code): Eine Fremdänderung im selben Intervall wie eine eigene bleibt unbemerkt; ein Austausch (Inode) fällt trotzdem auf.
- `Ablage.syncWartung(vorher:ruhe:)` führt Ruhe-Checkpoint, Messung und Nebendateien in einem Zug im Actor aus (nie mitten in einem eigenen Commit) und liefert `SyncSchutz.Wartung`; `SyncSchutz.hinweise(_:)` macht daraus Hinweise.

**`SyncSitzung`** (`@MainActor`, `ObservableObject`) bündelt das für eine geöffnete Sammlung:

```swift
SyncSitzung(ablage: Ablage, waechter: SperrdateiWaechter, plan: SyncSchutz.Plan)   // Wächter und Plan aus pruefeVorOeffnen; Ablage mit plan.journal geöffnet
@Published private(set) var hinweise: [SyncSchutz.Hinweis]      // schwerstes zuerst
var statusText: String
func beginne(intervall: TimeInterval = 5) async      // Sperre übernehmen, erste Messung, Wartungsschleife (alle 5 s)
func wartung() async                                  // ein Schritt (die Schleife ruft ihn; Tests auch)
func aktualisiereKonflikte() async                    // Konfliktkopien neu suchen (App wird aktiv)
func aufgewacht()                                     // nach dem Ruhezustand: Sperre sofort prüfen (abseits des Main-Threads)
func beende() async                                   // Schleife stoppen, Sperre löschen, Datenbank schließen (endgültig)
func gibSperreFrei()                                  // nur fürs App-Ende: Sperre sofort und synchron weg
```

Zwei Töpfe je Art: „dauerhaft“ bleibt bis zum Neuöffnen (Fremdsperre, ersetzte Datei, Modus nicht umgestellt …), „aktuell“ wird bei jeder Messung neu bestimmt (Nebendateien, Konfliktkopien, Sperrdatei-Fehler).

## 5. Threading

| Was | Regel |
|---|---|
| `Datenbank` | nicht thread-sicher: nur innerhalb des Actors `Ablage` (oder in einer eigenen, einzelnen Verbindung eines Tests) benutzen |
| `Ablage`-Methoden dieses Pakets | actor-isoliert, also `await`; `syncWartung` läuft komplett im Actor und kann nie in einen eigenen Commit fallen; `schliesse()` ist endgültig |
| `SyncErkennung.pruefe`, `KonfliktKopien.finde`, `SyncSchutz.pruefeVorOeffnen`, `Nebendateien.lies`, `DateiStand.lies` | zustandslos und thread-sicher, aber **reiner Dateizugriff: nicht auf dem Main-Thread** (Netzlaufwerke und Cloud-Platzhalter können hängen). In der Anbindung per `Task.detached` |
| `SperrdateiWaechter` | eigene serielle Queue (`de.dwbkd.fundus.sperrdatei`); `pruefe()` und `schlage()` laufen per `queue.sync` und dürfen auch aus einem Hintergrund-Task kommen; `uebernehme()` und `beende()` gehören auf den Main-Thread (sie fassen die Timer-Variable an, die nicht gesichert ist); `fehler` hat ein eigenes Schloss. Der Rückruf `beiFremderSperre` kommt auf der Queue (Hintergrund): `SyncSitzung` wechselt selbst auf den Main-Thread. **Nie `pruefe()`/`schlage()` aus dem Rückruf aufrufen** (Selbstblockade der Queue) |
| `SyncSitzung` | `@MainActor`; `hinweise` ändert sich nur dort; `wartung()` wartet auf den Actor der Ablage, blockiert den Main-Thread nicht |
| Schreiben/Löschen der Sperrdatei | `uebernehme()` und `beende()` schreiben/löschen synchron auf dem aufrufenden Thread (≈ 1 ms lokal); auf einem hängenden Netzlaufwerk blockiert das kurz, wie schon `Ablage.init` |

## 6. UserDefaults

| Schlüssel | Typ | Werte | Standard | Wirkt |
|---|---|---|---|---|
| `journalModus` | String | `automatisch`, `immerWAL`, `immerDELETE` | `automatisch` (auch bei fehlendem oder unbekanntem Wert) | ab dem nächsten Öffnen einer Sammlung |

Lesen/Schreiben: `SyncSchutz.JournalWahl.gespeichert(_ defaults: UserDefaults = .standard)` und `wahl.speichere(in:)`. Sonst nichts: keine weiteren Opt-ins; die Sperrdatei ist immer an (sie schadet nicht und ist der Kern des Schutzes). Tests nutzen eine eigene Suite (seit der Zusammenführung mit absolutem Pfad im Testordner, damit keine leere Plist in `~/Library/Preferences` zurückbleibt) und räumen sie ab (`.standard` wird nie beschrieben).

## 7. Anbindung durch die Oberflächen-Integration

Nichts davon ist gebaut (die Dateien gehören der Integration: `Fundus/App/*`, `Fundus/UI/*`). **Der Code unten ist gegen die echten Typen übersetzt** (eine Prüfdatei mit genau diesen Snippets, `AppModell`-Eigenschaften nachgebildet, baute ohne neue Warnung und wurde danach wieder gelöscht); die Auslassungen `…` sind der bisherige Code.

### 7.1 `AppModell`: Eigenschaften, `waehleOrt`, `oeffne(ort:)`

Bisher setzt `waehleOrt` den Ort (UserDefaults `dbOrt` und `dbOrt`) **vor** `oeffne`, und `oeffne` leitet `vorschauOrdner`/`erfasstOrdner` aus `dbOrt` ab. Das bleibt so; neu merkt sich `waehleOrt` den alten Ort und stellt ihn bei „Abbrechen“ wieder her. `oeffne` liefert `false` **nur** bei „Abbrechen“ (alles wie vorher); Öffnungsfehler setzen wie bisher `fehler` und liefern `true`. `starteFallsMoeglich` bleibt unverändert (`@discardableResult`); bricht der Nutzer beim Start ab, bleibt die Begrüßung/Ordnerwahl stehen.

```swift
import Combine

// neue Eigenschaften in AppModell
@Published private(set) var syncHinweise: [SyncSchutz.Hinweis] = []   // schwerstes zuerst, fürs Banner
@Published private(set) var syncStatus = ""                            // „Sync-Ordner: Nextcloud · Journal: DELETE“
@Published var journalWahl = SyncSchutz.JournalWahl.gespeichert() { didSet { journalWahl.speichere() } }   // wirkt ab dem nächsten Öffnen
private var sync: SyncSitzung?
private var syncBeobachter: AnyCancellable?

func waehleOrt(_ ort: URL) async {
    let vorher = dbOrt
    UserDefaults.standard.set(ort.path, forKey: "dbOrt")
    dbOrt = ort
    let geoeffnet = await oeffne(ort: ort)
    if !geoeffnet {                                  // „Abbrechen“ in der Sperr-Frage: alles wie vorher
        dbOrt = vorher
        UserDefaults.standard.set(vorher?.path, forKey: "dbOrt")     // nil entfernt den Schlüssel
    }
}

@discardableResult
private func oeffne(ort: URL) async -> Bool {
    // 1. Prüfen und entscheiden, solange die bisherige Sammlung noch offen ist; Dateizugriff abseits des Main-Threads
    let waechter = SperrdateiWaechter(ordner: ort), wahl = journalWahl
    let entscheidung = await Task.detached { SyncSchutz.pruefeVorOeffnen(ordner: ort, waechter: waechter, wahl: wahl) }.value
    let plan: SyncSchutz.Plan
    switch entscheidung {
    case .oeffnen(let p): plan = p
    case .fragen(let frage, let trotzdem):
        guard SperrDialog.frage(frage) == .trotzdem else { return false }   // Abbrechen: nichts ändern
        plan = trotzdem
    }
    await beendeSync()                               // 2. erst jetzt die bisherige Sammlung beenden (Sperre löschen, Datenbank schließen)
    do {
        let db = ort.appendingPathComponent("Fundus.db")
        let neu = try Ablage(dbURL: db, journal: plan.journal)       // 3. statt Ablage(dbURL: db)
        ablage = neu
        // … bisheriger Code unverändert: Ordner anlegen, benenneStandardMappen, boards, ladeBoardInhalt, bereit = true, fehler = nil …
        let s = SyncSitzung(ablage: neu, waechter: waechter, plan: plan)
        await s.beginne()                            // 4. Sperre übernehmen, Wartung alle 5 s
        sync = s
        syncStatus = s.statusText
        syncBeobachter = s.$hinweise.sink { [weak self] in self?.syncHinweise = $0 }
        pruefeSicherung()                            // (vorhandener Aufruf am Ende bleibt)
        return true
    } catch {
        fehler = "Datenbank ließ sich nicht öffnen: \(error.localizedDescription)"   // wie bisher; zeigt nun auch „Datenbank ist nicht lesbar“
        bereit = false
        return true
    }
}

private func beendeSync() async {
    let s = sync
    sync = nil; syncBeobachter = nil; syncHinweise = []; syncStatus = ""
    await s?.beende()                                // Schleife stoppen, eigene Sperre löschen, Datenbank schließen
}
```

Optional, wenn beim Wechsel der Sammlung noch Änderungen der alten in Tasks hängen können: in Schritt 2 statt `beendeSync()` `await sichereBeimBeenden()` (speichert den Leinwandstand und ruft `beendeSync()`, siehe 7.2). Zwischen `beendeSync()` und `ablage = neu` verwirft die geschlossene alte Ablage Schreibaufrufe leise (Millisekunden).

### 7.2 Beenden

Der App-Ablauf ist `applicationShouldTerminate` → `sichereBeimBeenden()` → Antwort → `willTerminate` → `beende()`. `sichereBeimBeenden()` ist der Hauptpfad, `beende()` das Sicherheitsnetz:

```swift
func sichereBeimBeenden() async {
    guard let ablage, bereit else { return }
    await ablage.ersetzeInhalt(…)             // wie bisher
    await ablage.checkpoint()                 // wie bisher (harmlos, schliesse() macht den letzten ohnehin)
    await beendeSync()                        // NEU: Sperre löschen, Datenbank schließen – danach liegt nur Fundus.db im Ordner
}

func beende() {                               // willTerminate
    sync?.gibSperreFrei()                     // NEU, synchron, ≈ 1 ms
    let a = ablage
    Task { await a?.checkpoint() }            // wie bisher (nach schliesse() wirkungslos, kein Fehler)
}
```

Bei Absturz oder `kill -9` bleibt die Sperre liegen: am selben Mac wird sie als `eigenerAbsturz` still übernommen, am anderen Mac meldet sie sich nach 90 s als „nicht sauber beendet“.

### 7.3 Ereignisse

```swift
// AppModell
func syncAufgewacht() { sync?.aufgewacht() }
func syncAktualisiere() { Task { await sync?.aktualisiereKonflikte() } }

// Wurzel (FundusApp.swift), bei den vorhandenen .onReceive:
.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in app.pruefeSicherung(); app.syncAktualisiere() }   // vorhandene Zeile erweitern
.onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in app.syncAufgewacht() }                      // neu
```

Für `fremdeSperre` (zwei Macs ändern schon dieselbe Sammlung) ist ein **modaler Alert** besser als ein Banner: `syncHinweise.first { $0.art == .fremdeSperre }` beim erstmaligen Auftauchen einmal anzeigen.

### 7.4 Dialog, Banner, Einstellungen

```swift
@MainActor enum SperrDialog {                 // Fundus/UI/…
    static func frage(_ f: SyncSchutz.Frage) -> SyncSchutz.Antwort {
        let a = NSAlert()
        a.alertStyle = .warning; a.messageText = f.titel; a.informativeText = f.text
        for antwort in SyncSchutz.Antwort.allCases { a.addButton(withTitle: antwort.beschriftung) }   // erster Knopf (Return) = Abbrechen
        return a.runModal() == .alertFirstButtonReturn ? .abbrechen : .trotzdem
    }
}

// Banner (Beispiel, im Design der App gestalten): app.syncHinweise, schwerstes zuerst
if let h = app.syncHinweise.first {
    HStack(alignment: .top, spacing: 8) {
        Image(systemName: h.schwere == .kritisch ? "exclamationmark.octagon.fill" : (h.schwere == .warnung ? "exclamationmark.triangle.fill" : "info.circle"))
        Text(h.text).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
    .background(h.schwere == .kritisch ? Color.red.opacity(0.15) : Color.yellow.opacity(0.2))
}

// Einstellungen (neuer Abschnitt „Synchronisation“)
Picker("Journal-Modus", selection: $app.journalWahl) { ForEach(SyncSchutz.JournalWahl.allCases) { Text($0.titel).tag($0) } }
Text(app.journalWahl.erklaerung).font(.caption)      // enthält den Hinweis auf Version 1.2 und „gilt ab dem nächsten Öffnen“
Text(Sperrdatei.erklaerung).font(.caption)           // enthält „ein Hinweis, keine echte Sperre“
Text(app.syncStatus).font(.caption)                  // „Sync-Ordner: Nextcloud · Journal: DELETE“
```

`SperrDialog.frage` blockiert (modal) – das ist gewollt, die Dateiprüfung davor lief bereits abseits des Main-Threads.

### 7.5 Texte anpassen (die App empfiehlt heute Cloud-Ordner ohne Warnung)

- `Fundus/App/FundusApp.swift`, `Dateiauswahl.neueDatenbank()`, `panel.message` (Zeile ~1028 „Gern in einer Cloud (Nextcloud, iCloud …) …“): anhängen „Öffne dieselbe Sammlung nie auf zwei Macs gleichzeitig; alle Macs brauchen FUNDUS 1.3.“
- `Fundus/UI/Einstellungen.swift` (Zeile ~47 „Tipp: den Ort in der Nextcloud wählen – …“): denselben Satz anhängen.
- `README.md` (Abschnitt Datenhaltung, Zeile ~143 „WAL-Modus; … **Nicht an zwei Rechnern gleichzeitig öffnen.**“): Journal-Automatik (DELETE in Sync-Ordnern, WAL mit Ruhe-Checkpoint lokal), Sperrdatei (ein Hinweis, keine echte Sperre) und „beide Macs auf 1.3; 1.2 stellt die Datei bei jedem Öffnen wieder auf WAL um“ ergänzen.

## 8. Selbsttests

`Werkzeuge/dev-run.sh --lebensdauer 480 -- -FundusSelbsttest /private/tmp/…/e.json` (Demo-Bibliothek) und `Werkzeuge/dev-run.sh --lebensdauer 480 --bibliothek-kopie <Kopie> -- -FundusSelbsttest …` (Migrationsprobe). Alles in `basisTestordner`-Unterordnern (nie in echten Sync-Ordnern; Sync-Ordner werden über ein Test-Home nachgestellt), Prozesstest nur mit eigenem `/bin/sleep`-Kind. Gruppen in `SelbsttestsSync{Datenbank,Logik,Ablauf}.swift` (6 + 6 + 5):

- `Datenbank` (6): Modi und Nebendateien (nach `schliesse()` nur `Fundus.db`, Zweitverbindung ohne Wunsch lässt WAL und DELETE stehen, Umschalten hin und zurück, Aufrufe nach `schliesse()`); Wechsel bei offener Zweitverbindung scheitert und meldet den Ist-Modus; **Absturzbilder** (WAL-Schreiber ohne Checkpoint, Bild mit `.delete` geöffnet: alle Zeilen, Kopf 1/1, nur `b.db`; DELETE-Schreiber mitten in einer Transaktion mit kleinem Cache, Hot-Journal-Bild mit `.wal` geöffnet: zurückgerollt, `integrity_check` ok; mit Vorbedingungen „Journal heiß“ und „Hauptdatei verändert“, sonst bewiese der Test nichts); Ruhe-Checkpoint ruhig/nicht ruhig und Checkpoint-Ergebnis bei festgehaltenem WAL (`false`, später `true`); defekte, gesperrte und fehlende Datei werfen; 1.2-Kippen und Selbstheilung.
- `Logik` (6): Sperrdatei (19 Befund-Fälle inkl. PID-Wiederverwendung, Uhren, doppelte Rechnernamen; Herzschlag, Entfernen, Texte „keine echte Sperre“, Kodierung); Prozessstatus mit eigenem Kindprozess; Erkennung (Marker, Pfade, Netz-Dateisysteme, echte Ordner unter Test-Home); Konfliktkopien (14 Treffer-, 19 Nicht-Treffer-Namen inkl. `vor-1.3`, `.part`, `.sb-`); Entscheidung (Journal-Matrix, UserDefaults-Suite, Dialog, Hinweise, Nebendateien, Statuszeile); Dateiwache (Tabelle und echte Dateien: Anhängen, Austausch per Umbenennen, Löschen).
- `Ablauf` (5): Wächter mit zwei „Macs“ (Frage, Übernahme, Herzschlag überschreibt nie, Beenden löscht nur die eigene, **verspäteter Herzschlag nach dem Beenden legt keine Sperre neu an**, veraltet, unlesbar, Absturz, Timer, Fehler); echte `Ablage` + `SyncSitzung` in einem nachgestellten OneDrive-Ordner (Mac A, Mac B mit Frage und „Trotzdem“, Fremdsperre-Warnung, Dateiwache, **eigene Schreibvorgänge lösen keinen Alarm aus**, Nebendateien, Konfliktkopien, ersetzte Datei); lokaler WAL-Ordner (Ruhe-Checkpoint ohne Fehlalarm, nach dem Beenden nur `Fundus.db`, `gibSperreFrei()` und ein danach folgendes `aufgewacht()` lassen keine Sperre zurück, Ablage-Standard bleibt WAL); Modus nicht umgestellt; Journal-Wechsel an einer `VACUUM INTO`-Kopie der Bibliothek (Zählungen und Integrität unverändert, laufende Verbindung bleibt WAL).
- Empfindlichkeit geprüft: Mit bewusst eingebauten Fehlern (PERSIST_WAL an, Probe wirkungslos, Zweitverbindung ohne Wunsch kippt den Modus, eigene Änderungen nicht berücksichtigt) werden genau die zuständigen Tests rot (11 von 29); danach Originalstand zurück, wieder alles grün.
- Nicht automatisiert (kein Dienst installiert): echte Nextcloud/Dropbox/OneDrive/iCloud-Ordner, echtes Netzlaufwerk, zwei echte Macs. Dort gilt die Recherche (E1–E16, `recherche/sync-schutz.md`) und die Nachbildung über Test-Home und Dateisnapshots.

## 9. Bekannte Grenzen und was nicht gebaut ist

- **Nicht gebaut: Stufe 4** (schreibgeschützte Sitzung per `immutable=1`/`query_only` samt Sperre der Oberfläche). Die Frage kennt darum nur „Abbrechen“ und „Trotzdem öffnen“. Wer Stufe 4 nachrüstet: `Datenbank.init(nurLesen:)` nach Recherche Kap. 4.6; `Ablage.init` muss bei `immutable` ohne `query_only` die Vorab-Sicherung überspringen (`vorabSicherung = .nichtNoetig`), sonst entstünde eine Datei neben der schreibgeschützten Bibliothek; `Plan` um `nurLesen` erweitern; Nebendateien-Hinweis für den Lese-Fall (ein `-journal`/`-wal` mit Inhalt wird beim Lesen ignoriert, man sähe still einen alten oder halben Stand, E16).
- **Nicht gebaut:** Umschalten des Journal-Modus im laufenden Betrieb (die Wahl wirkt beim nächsten Öffnen), alle Oberflächenteile (Dialog, Banner, Einstellungen, Texte; Kapitel 7).
- **`Sicherung.sichere` (Backup) ist seit der Zusammenführung auf `VACUUM INTO` umgestellt** (Einzelheiten, Tests und Grenze: `p0-basis.md` Kapitel 3.1). Die frühere Sorge dieses Kapitels (lebende `Fundus.db` per `copyItem` kopiert: im DELETE-Modus kein Checkpoint, ein Commit mitten im Kopieren ergibt eine zerrissene Kopie, im WAL-Modus kann der Ruhe-Checkpoint die Datei während der Kopie beschreiben) entfällt: `VACUUM INTO` über eine eigene Zweitverbindung liefert einen konsistenten Stand in einer Datei, unabhängig vom Modus, und `SyncSitzung.wartung()` muss dafür nicht angehalten werden. **Grenze:** Im DELETE-Modus hält diese Zweitverbindung die Quelle für die Dauer des lokalen Schreibens unter Lesesperre; Schreibzugriffe der App warten bis zu 3 s (`busy_timeout`), danach scheitern sie. Darum wird erst lokal in den Temp-Ordner geschrieben und dann zum (womöglich langsamen) Ziel kopiert. Ab rund 1 GB Bibliothek wäre die Sicherung im Ablage-Actor auszuführen.
- **Der Modus wird beim Öffnen festgestellt.** Schaltet ein anderer Mac (Version 1.2) die Datei danach auf WAL, folgt die offene Verbindung nach SQLite-Verhalten dem Dateikopf (nicht getestet), `Datenbank.journal` bleibt aber `.delete` und der Ruhe-Checkpoint ruht; sichtbar wird das über den kritischen Hinweis `nebendateien` im Betrieb.
- **Die Sperrdatei kann Gleichzeitigkeit nicht verhindern** (Kapitel 2); der Herzschlag erzeugt alle 20 s Sync-Verkehr (eine kleine Datei) und gibt Computername, Benutzername und eine Gerätekennung (nur als Hash) im Klartext an jeden, der den Ordner sieht. Zeitstempel sind sekundengenau; geht die Uhr eines anderen Macs vor, gilt seine Sperre als frisch.
- **Dateiwache:** Eine Fremdänderung im selben Intervall (5 s) wie ein eigener Schreibvorgang bleibt unbemerkt; der Austausch der Datei (Inode) nie.
- **Erkennung:** Der klassische Nextcloud-Client ist nur über seine Marker oder den Ordnernamen erkennbar (`isUbiquitousItem` und `volumeIsLocal` zeigen nichts). Pfade unter `~/Library/CloudStorage` und die Marker `.dropbox` sind aus der Dokumentation, hier nicht prüfbar (kein Dienst installiert). Ordnernamen unter Home sind nur Indizien. Konfliktmuster außer Nextcloud sind unsicher (Fehlalarm-Hinweis im Text). Das Auflisten der Vorfahren-Ordner kann in einem geschützten Ordner (Dokumente, Schreibtisch …) theoretisch eine Datenschutzabfrage des Systems auslösen; dort liegt die Sammlung selbst, die Freigabe besteht dann schon (nicht geprüft).
- **Hot-Journal im DELETE-Modus** bleibt ein Restrisiko (E13: Journal und Hauptdatei gemischter Herkunft rollen still einen Stand zusammen, `integrity_check` ok). Das Fenster ist klein (Commit-Dauer plus „bis zum nächsten Öffnen“); der Hinweis `nebendateien` warnt vorher, heilen kann ihn nichts. DELETE ist kleiner im Risiko als WAL im Sync-Ordner, nicht null.
- **Die Vorab-Sicherung (Paket 0) läuft in `Ablage.init` nach dem Moduswechsel** (`VACUUM INTO` ist unabhängig vom Modus). `Fundus.db.vor-1.3` und `Fundus.lock` liegen im Sammlungsordner: Paket-Export, Backup, HTML-Export und Sync-Scan müssen sie bewusst ein- oder ausschließen (die Sperrdatei nie mitkopieren).

## 10. Hinweise für Folgepakete

- **Zweitverbindungen** immer mit `Datenbank(pfad:)` (ohne Modus-Wunsch). Wer eine neue Testdatenbank mit WAL-Verhalten braucht, nennt `journal: .wal` ausdrücklich. Tests, die `PRAGMA journal_mode` an `Selbsttests.kontext.db` lesen, sehen weiter `wal` (die App öffnet mit `.wal`).
- **Beenden:** Wer eine `Ablage` je Sitzung anlegt und nie schließt, lässt `-wal`/`-shm` liegen (wie bisher). Mit `SyncSitzung` übernimmt `beende()` das Schließen; `Ablage.schliesse()` ist endgültig (spätere Aufrufe scheitern leise: erst Inhalte speichern).
- **Neue Dateien im Sammlungsordner** (Vorschau, Export, Backup …): nicht auf Namen wie `Fundus (…).db`, `Fundus 2.db`, `Fundus-<Name>.db` anlegen, sonst melden die Konfliktmuster Fehlalarme.
- **Hinweis-Texte** sind Daten (`Hinweis.text`, `Frage`, `JournalWahl.erklaerung`, `Sperrdatei.erklaerung`): in Anzeigen nicht kürzen, den Satz „ein Hinweis, keine echte Sperre“ nicht entfernen.
- **Testhilfen** dieses Pakets (`syncNamen`, `syncKopf`, `syncZahl`, `syncIntegritaet`, `syncKopiere`, `syncAnhang`, `SyncTestPruefer`, `SyncTestUhr`, `SyncTestSammler` in `SelbsttestsSyncDatenbank.swift`) sind wiederverwendbar; eigene Hilfen mit Themenpräfix benennen.
- **Build-Hinweis:** Der Warnungsfilter von `Werkzeuge/dev-build.sh` griff unter `/private/tmp` nicht (Pfad `/tmp/claude-501/…` im Log gegen `/private/tmp/…` im Skript): „Neue Projektwarnungen: 0“ stand dort auch bei echten neuen Warnungen. In der Kopie „gesamt“ ist das Gate korrigiert (`LOGROOT="${ROOT#/private}"` in `Werkzeuge/dev-build.sh`, vom Orchestrator): „Neue Projektwarnungen: N“ ist dort aussagekräftig (Basis = die zwei bekannten Warnungen in `AppModell`, `makeIterator` und `rasterWeite`). Die Basisdatei wird nie neu gesetzt (`--basis-neu` nicht benutzen).
