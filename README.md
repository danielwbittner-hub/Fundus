# Fundus

**Eine native macOS-App, die Dokumente als freie Pinnwand sammelt – ohne sie zu kopieren.**

Fundus legt Dateien als Karten auf eine unendliche Leinwand. Dabei wird **nie eine Kopie
angelegt**: Fundus merkt sich nur den Pfad (plus ein Datei-Lesezeichen, das Verschieben und
Umbenennen übersteht) und macht den **Inhalt durchsuchbar** – inklusive PDF-Text, OCR von
Scans, IDML/InDesign-Text und Office-Dokumenten. So entsteht ein visueller, durchsuchbarer
Überblick über verstreute Projektdateien, der die Originale an ihrem Ort belässt.

> Rein lokal. Kein Konto, kein Server, keine Telemetrie. Alles bleibt auf dem Mac.
>
> **Neu in 1.5.1:** Dateien auch per Dialog hinzufügen (⌘O), Kommentare an Dateikarten, ⌘K findet Notizen, flüssiges Ziehen vieler Karten und Sicherungen zurückspielen – siehe [Änderungsprotokoll](#änderungsprotokoll).

<p align="center"><img src="docs/screenshot.png" alt="Fundus – Beispielansicht der Leinwand" width="900"></p>

<p align="center"><sub>Beispielansicht mit Platzhalter-Inhalten.</sub></p>

<p align="center"><a href="https://github.com/danielwbittner-hub/Fundus/releases/latest"><b>⬇ Neueste Version herunterladen (.dmg)</b></a></p>

<p align="center"><a href="https://dwbkd.de/fundus.html">▶ Imagevideo ansehen (60 Sekunden, auf dwbkd.de)</a></p>

---

## Funktionen

**Erfassen**

- Dateien, ganze **Finder-Ordner** (zeigen ihren Inhalt, werden indexiert) und **Website-Links** per Drag & Drop, ⌘V oder über **Ablage → Dateien hinzufügen** (⌘O) ablegen – oder von überall per macOS-Dienst „**An Fundus senden**".
- **E-Mails aus Apple Mail** auf die Leinwand ziehen: Die Karte verweist auf die Mail und findet sie auch nach dem Verschieben in ein anderes Postfach.
- **Schnellablage** *(Opt-in, aus)*: ⌃⌥⌘F legt die in Mail markierten Nachrichten oder die offene Seite aus Safari bzw. Chrome auf die Leinwand. macOS fragt dafür nach der Automations-Erlaubnis.
- Links holen automatisch Titel und Favicon; eingefügte Bilder/Screenshots werden als Karte gesichert.
- **Vorschauen** für PDF, Bilder (inkl. PSD/TIFF/SVG), Office und mehr über QuickLook. Für **INDD** nutzt Fundus automatisch eine gleichnamige PDF daneben (gestochen scharf) bzw. die eingebettete Vorschau; auf Wunsch rendert es per InDesign eine echte Seitenvorschau. **Affinity**-Dateien zeigen ihre eingebettete Vorschau.

**Finden**

- Volltextsuche über Name **und** Inhalt (FTS5): PDF-Text, OCR, IDML, SVG-Text, Ordnerinhalte, Tags.
- **⌘K-Schnellsuche** über **alle Leinwände** hinweg – findet auch Kommentare, Notizzettel und Textfelder und springt direkt zum Treffer.
- **Schlagworte (Tags)** je Karte, als Filter anklickbar.
- **Sammlungen** (Seitenleiste, ⌘1 bis ⌘3): gespeicherte Abfragen über alle Leinwände, etwa „Tag *kunde*, nicht in einer Mappe, länger als ein Jahr unberührt“. Sieben Vorlagen liegen bei; eigene lassen sich anlegen und löschen (mit Rückfrage).
- **Aktivität und Versionen**: Karten nach Datum sortiert (Heute, Gestern, Diese Woche, Letzte Woche, Dieser Monat, Älter) und Fassungen wie `v1`, `v2`, `final` eines Dokuments auf einen Blick.
- **Bedeutungssuche** *(Opt-in, aus)*: findet Karten mit ähnlicher Bedeutung, auch wenn das Suchwort nicht darin steht. Rechnet nur auf dem Mac.

**Vorschläge** *(Opt-in, aus)*

- Schlagworte aus Text und Bild, eine Kurzbeschreibung und Farben je Karte als **Vorschlag**, den du übernimmst oder verwirfst; nichts wird ungefragt geschrieben. Die Kurzbeschreibung per Sprachmodell des Systems gibt es nur ab **macOS 26** mit Apple Intelligence. Einstellungen → „Intelligenz & Datenschutz“.

**Ordnen**

- **Mappen** (Container, die Karten mitnehmen und sich ein-/ausklappen lassen) und übergeordnete **Bereiche** mit vertikaler Navigation.
- Mehrfachauswahl (Rahmen ziehen oder ⇧-Klick) → **Ausrichten, Verteilen, am Raster einrasten, als Gitter anordnen, in eine Mappe fassen**.
- **Textfelder, farbige Notizzettel**, Verbindungslinien mit **Beschriftung**, Überschriften-Stile.
- **Links auf Leinwände und Bereiche** (Rechtsklick → „Link kopieren“): in Things oder anderen Programmen eingefügt, springt ein Klick genau dorthin.
- **Wiedervorlage** an Karten (auch für mehrere auf einmal): Die Seitenleisten zeigen, was wann wieder ansteht.

**Planen (Kanban-Boards)**

- Mehrere Boards, offline in der Bibliothek, als Reiter neben den Leinwänden: Spalten, Karten ziehen, Labels, Fälligkeit, Archiv, Widerrufen.
- **Ordner und Dateien** an Board oder Karte hängen (auch per Ziehen aus dem Finder), auf Wunsch gleich ein Board mit Projektordner. Fundus ändert an den Dateien nichts.
- **Weblinks** aus dem Browser aufs Board ziehen; Karten auf ein **anderes Board** verschieben.
- Seitenleiste mit Boards, „Fällig“ und verknüpften Ordnern; ⌘K findet auch die Karten aller Boards.
- Ein Board lässt sich als Objekt **auf die Leinwand** legen; Karten werden auch dort verschoben.
- Rechtsklick auf der Leinwand → **Auf Board setzen**; Boards und Karten duplizieren, Übersicht als Text kopieren, Termine als Kalenderdatei (.ics) sichern.

**Verlässlich**

- **Datei-Lesezeichen** heilen verschobene/umbenannte Dateien automatisch.
- **Gesundheits-Check**: fehlende Dateien, tote Web-Links und Dubletten auf einen Blick.
- **Automatische Sicherung** von Datenbank und eingefügten Bildern auf ein externes oder Netzlaufwerk (alle 2 Tage; zusätzlich wöchentlich ein großes Backup inkl. Vorschauen), **Zurückspielen** aus den Einstellungen.
- **Sync-Schutz** für Bibliotheken in einem Cloud-Ordner: Fundus warnt bei Konfliktkopien, ersetzten oder geänderten Dateien, störenden Nebendateien und einer Bibliothek, die laut Sperrdatei schon auf einem anderen Mac offen ist. Es **gleicht nichts ab** (siehe „Datenhaltung“).
- **Widerrufen und Wiederholen** (⌘Z, ⇧⌘Z, bis zu 80 Schritte je Leinwand); Löschen einer Leinwand oder Sammlung fragt vorher nach.

**Teilen**

- Karte per Drag in den **Finder** oder andere Apps ziehen.
- Leinwand als **PNG/PDF** exportieren, als **Paket** (Dateien + Manifest) weitergeben oder **drucken**.
- **HTML-Paket** (Ablage → Exportieren → Als HTML-Paket): ein Ordner mit Betrachter (Verschieben, Zoomen, Suche, Präsentation), der in jedem Browser ohne Fundus läuft. Kommentare sind nur auf Wunsch dabei.
- **Präsentation** (⌘⌥P, ab dem gewählten Bereich ⇧⌘⌥P): Die Bereiche einer Leinwand werden Folien im Vollbild, mit Pfeiltasten, Zahl + ↩, „B“ für schwarz und „?“ für alle Tasten.
- **Spotlight und Kurzbefehle** *(Opt-in, aus)*: Karten und Leinwände in der Spotlight-Suche; Aktionen für die Kurzbefehle-App und Siri. Einstellungen → „Spotlight & Kurzbefehle“.

**Ansicht**

- **Gestaltung „Schlicht“** (Einstellungen → Darstellung): Papierweiß bzw. dunkles Grau, Space Grotesk, eckig, feine Linien.
- Mehrere **Leinwände** als Reiter, **Mini-Karte** zur Navigation, **Hell/Dunkel**-Umschalter, ⌘-Scroll-Zoom, frei belegbare **Tastaturbefehle**.
- Neue **Oberfläche** (1.3): schwebende Leisten, Werkzeug-Dock, einklappbare Seitenleiste (Control-⌘-S), alles in Hell und Dunkel; ab macOS 26 mit Liquid Glass.

---

## Installation

Fertige App: die neueste `Fundus-<Version>.dmg` von der
[**Releases-Seite**](https://github.com/danielwbittner-hub/Fundus/releases/latest) laden, öffnen,
**Fundus** in den Programme-Ordner ziehen, starten. Beim ersten Start einen **Datenbank-Ordner** wählen – gern in einer Cloud (Nextcloud,
iCloud Drive …), damit die Bibliothek eine Neuinstallation übersteht. Dort legt Fundus `Fundus.db`
samt Vorschau-Ordnern an; die Originaldateien bleiben, wo sie sind.

**Voraussetzung: macOS 14 (Sonoma) oder neuer.** Einzelne Funktionen brauchen mehr: die KI-Kurzbeschreibung
(macOS 26 mit Apple Intelligence) und das Liquid-Glass-Aussehen (macOS 26); ohne sie läuft alles andere gleich.
Gebaut und geprüft wurde auf Apple Silicon unter macOS 27; **macOS 14/15 und Intel sind ungeprüft**.

**Update von 1.2:** Beim ersten Öffnen einer Bibliothek legt Fundus 1.3 einmalig die Kopie `Fundus.db.vor-1.3` daneben
(zum Zurückgehen; 1.2 öffnet die Datei weiter und ignoriert die neuen Tabellen). Beim ersten Start
zeigt „Neu in FUNDUS 1.3“ das Wichtigste; später unter Hilfe → „Neu in FUNDUS 1.3“.

### Erster Start – Gatekeeper

Die fertige DMG ist mit einer **Developer ID signiert und von Apple notarisiert** – Fundus startet auf jedem Mac
ohne Warnung. Nur bei einer **selbst gebauten** Kopie (ad-hoc signiert, nicht notarisiert) blockiert macOS
den ersten Start; dann einmalig die Download-Markierung (Quarantäne) entfernen:

```bash
xattr -dr com.apple.quarantine /Applications/Fundus.app
```

Der Befehl entfernt nur das „aus dem Internet geladen"-Attribut; an der App selbst ändert er nichts.
Bei einer selbst gebauten Kopie muss auf einem Mac mit mehreren Benutzern (Standard- statt Admin-Konto)
einmalig ein **Administrator** die App freigeben (oder den `xattr`-Befehl ausführen); sonst „hüpft" das Icon
ohne Meldung. Die notarisierte DMG braucht das nicht.

---

## Aus dem Quellcode bauen

Voraussetzungen: macOS 14+, **Xcode 16+** und [**XcodeGen**](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`). Das Xcode-Projekt wird aus `project.yml` **generiert** und ist nicht
eingecheckt.

```bash
cd Fundus
xcodegen generate          # erzeugt Fundus.xcodeproj aus project.yml
open Fundus.xcodeproj       # in Xcode öffnen und starten (⌘R)
```

Oder per Kommandozeile bauen:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -scheme Fundus -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

Verteilbare DMG (universal; mit Developer-ID-Zertifikat signiert, mit eingerichtetem notarytool-Profil auch notarisiert – sonst ad-hoc):

```bash
./build-dmg.command        # erzeugt dist/Fundus-<Version>.dmg
```

> **Wichtig:** Nach dem Hinzufügen neuer `.swift`-Dateien oder Änderungen an `project.yml` immer
> `xcodegen generate` ausführen – sonst findet der Build die neuen Typen nicht.

Im Team/eigene Signatur: in `project.yml` den `DEVELOPMENT_TEAM` anpassen und neu generieren.

---

## Architektur

Native **SwiftUI + AppKit**, Swift 5, Deployment-Target macOS 14. Keine Fremdpakete – alles kommt
aus dem System (inkl. SQLite). Grober Aufbau unter `Fundus/`:

| Ordner         | Inhalt                                                                               |
|----------------|--------------------------------------------------------------------------------------|
| `App/`         | Einstieg, zentraler Zustand `AppModell` (`@MainActor`), Design/Theme, Tastaturkürzel |
| `Leinwand/`    | Canvas-Darstellung, Karten/Mappen/Bereiche/Notizen, Export-Render                    |
| `Modell/`      | Datenmodelle (`Eintrag`, `Ordner`, `Notiz`, `Rahmen`, `Verbindung` …)                |
| `Speicher/`    | SQLite-Wrapper `Datenbank`, Akteur `Ablage`, Backup, Datei-Lesezeichen, Export-Paket |
| `Indizierung/` | Vorschauen, Textauszug (PDF/OCR/IDML/Office/SVG), Ordner- und Web-Erfassung          |
| `UI/`          | Einstellungen, Schnellsuche, Gesundheits-Check, Inspektor, Mini-Karte                |

**Datenhaltung.** Eine SQLite-Datei mit FTS5-Volltextindex. Alle Zugriffe laufen über den Akteur
`Ablage` (thread-sicher); schwere Arbeit (Vorschau, OCR, Dateiprüfung) läuft gedrosselt im
Hintergrund. Journal-Modus je nach Ordner (WAL lokal, DELETE ohne Nebendateien in Cloud-Ordnern);
Sicherungen entstehen als in sich vollständige Einzeldatei per `VACUUM INTO` (Cloud-freundlich).
**Nicht an zwei Rechnern gleichzeitig öffnen.**

**Sync-Hinweise.** Fundus bleibt eine einzelne Datenbankdatei und führt **keine** Änderungen zweier Macs zusammen.
Liegt die Bibliothek in iCloud, Nextcloud, Dropbox oder OneDrive: nie auf zwei Macs gleichzeitig öffnen, und
**beide Macs auf Fundus 1.3** bringen, weil 1.2 weder Sperrdatei noch Warnungen kennt und die Datei bei jedem Öffnen zurück auf den WAL-Modus stellt (1.3 wählt den Modus nach dem Ordner). Die Sperrdatei ist nur ein
Hinweis, keine Sperre (Sync-Verzögerung, schlafender Mac). Nicht gegen echte Dienste geprüft, nur mit Testordnern nachgestellt.

**Referenz statt Kopie.** Dateien werden per absolutem Pfad referenziert; zusätzlich wird ein
Security-Scoped Bookmark gespeichert, damit Referenzen Verschieben/Umbenennen überstehen.

---

## Datenschutz & Sicherheit

- **Rein lokal**: kein Konto, kein Server, keine Analyse/Telemetrie. **Auch die neuen Funktionen von 1.3 schicken nichts aus dem Mac**: Bedeutungssuche und Vorschläge rechnen mit Systemfunktionen auf dem Gerät, die Kurzbeschreibung mit dem Sprachmodell des Systems (macOS 26), die Präsentation und das HTML-Paket sind lokale Dateien.
- **Opt-in standardmäßig aus**: Bedeutungssuche, Vorschläge, Spotlight und Kurzbefehle laufen erst, wenn du sie in den Einstellungen einschaltest; dort steht, was sie speichern oder an Spotlight übergeben. Die dabei entstandenen Daten löschen die Knöpfe „… löschen“ in denselben Einstellungen (Spotlight: Ausschalten entfernt die Einträge).
- Ein **HTML-Paket** enthält Kopien der gewählten Dateien: wer es weitergibt, gibt diese Dateien weiter. Die Datenbank selbst und Kommentare (außer auf Wunsch) kommen nie hinein.
- **Netzzugriff nur** beim Hinterlegen eines Website-Links bzw. beim Gesundheits-Check – und nur auf die **vom Nutzer eingegebene Adresse** (nur `http`/`https`), mit **generischem User-Agent** ohne persönliche Daten und begrenzter Download-Größe.
- Externe Prozesse (`unzip`, InDesign-Export) laufen mit **Zeitlimit**; Datei-Parser mit **Größengrenzen** (Schutz gegen aufgeblähte/kaputte Dateien).
- Backups kopieren ausschließlich die Datenbank und Vorschauen an den selbst gewählten Zielort.
- Die **Sperrdatei** `Fundus.lock` im Bibliotheksordner (nur bei geöffneter Bibliothek) enthält Computername, Geräte-Kennung (Hash), Prozessnummer, Version und Zeitstempel, **keinen Kontonamen**. Liegt die Bibliothek in einem geteilten Sync-Ordner, sehen andere diesen Computernamen.

---

## Unterstützte Dateien (Vorschau & Volltext)

PDF (Text + OCR bei Scans), Bilder (PNG/JPEG/HEIC/TIFF/PSD/SVG/WebP …), InDesign (INDD via Sidecar-PDF/
eingebettete bzw. InDesign-gerenderte Vorschau), IDML (Volltext), Office (DOCX/PPTX/XLSX, Text),
Affinity (eingebettete Vorschau), Klartext/Markdown/HTML/RTF u. a. Nicht jedes Format liefert auf jedem
Mac eine Vorschau (QuickLook-abhängig); dann zeigt Fundus ein Typ-Symbol.

---

## Tastaturbefehle (Auswahl, frei belegbar)

| Aktion                                          | Standard                  |
|-------------------------------------------------|---------------------------|
| Schnell finden (alle Leinwände)                 | ⌘K                        |
| Schnellablage aus Mail, Safari, Chrome (Opt-in) | ⌃⌥⌘F                      |
| Dateien hinzufügen / Alles auswählen            | ⌘O / ⌘A                   |
| Textfeld / Notizzettel / Link / Mappe / Bereich | ⌘T / ⇧⌘T / ⌘L / ⇧⌘O / ⇧⌘B |
| Verbinden                                       | ⌘U                        |
| Neue Leinwand                                   | ⌘N                        |
| Alles einpassen / Zoom zurücksetzen             | ⌘0 / ⇧⌘0                  |
| Exportieren (Bild/PDF) / Drucken                | ⌘E / ⇧⌘E / ⌘P             |
| Bereiche / Sammlungen / Aktivität (Seitenleiste)| ⌘1 / ⌘2 / ⌘3              |
| Seitenleiste ein-/ausklappen                    | ⌃⌘S                       |
| Präsentation starten / ab gewähltem Bereich     | ⌘⌥P / ⇧⌘⌥P                |
| Widerrufen / Wiederholen                        | ⌘Z / ⇧⌘Z                  |
| Gesundheits-Check / Tastaturbefehle             | ⇧⌘J / ⌘/                  |

**Maus & Trackpad:** Leinwand schwenken = **Leertaste halten + ziehen**, Bereich verschieben =
**⌥ halten + ziehen**, Zoomen = **⌘ + Scrollrad**, Mehrfachauswahl = **⇧-Klick** oder auf leerer
Fläche ziehen, Schnellvorschau = **Leertaste** antippen, Fenster auf Bildschirmgröße = **Doppelklick in die Titelzeile**.

---

## Änderungsprotokoll

**1.5.1**

- Neu: Dateien und Ordner per Dialog hinzufügen (⌘O, Menü „Ablage“, Dock, leere Leinwand); Kommentare an Dateikarten.
- Neu: ⌘K findet auch Notizzettel, Textfelder und Kommentare; Schlagworte und Wiedervorlage für mehrere Karten; alle späteren Termine sichtbar.
- Neu: Sicherung in den Einstellungen zurückspielen; „Öffnen mit“; im Kanban Web-Links hineinziehen und Karten auf ein anderes Board verschieben.
- Schneller: viele markierte Karten ziehen. Export und Drucken stehen jetzt im Menü „Ablage“.
- Behoben: Vorschaubilder verschwanden nach Duplizieren und Löschen; die InDesign-Vorschau konnte ein offenes Dokument schließen; Sicherungen ließen eingefügte Screenshots aus; PowerPoint-Dateien ohne Notizen wurden nicht durchsucht; die Reparatur konnte die falsche gleichnamige Datei verknüpfen.

**1.5**

- Neu: E-Mails aus Apple Mail als Karten; Links auf Leinwände und Bereiche; Wiedervorlage; Schnellablage (Opt-in).
- Neu: Gestaltung „Schlicht“ als Einstellung, mit mitgelieferter Space Grotesk.
- Lizenz: ab 1.5 GNU GPL Version 3 (bis 1.4: MIT).
- Zwei Macs an einer Bibliothek: beide auf 1.5 bringen; ältere Fassungen kennen Wiedervorlagen und die neuen Links nicht.

**1.4**

- Neu: Kanban-Boards mit verknüpften Ordnern und Dateien, auch als Objekt auf der Leinwand (siehe „Planen“).
- Behoben: Nach dem Umbenennen im Finder galten Dateikarten als defekt.
- Behoben: Sofortiges Beenden während eines Wechsels konnte eine Leinwand leeren oder in die falsche Bibliothek schreiben.
- Behoben: Der Auswahlrahmen nahm unsichtbare Zettel aus eingeklappten Mappen mit, auch beim Löschen.
- Zwei Macs an einer Bibliothek: beide auf 1.4 bringen. 1.3.1 zeigt ein Board auf der Leinwand als defekte Dateikarte (dort nicht „Reparieren“).

**1.3.1**

- Behoben: Beim Schwenken und Zoomen wurde die Leinwand nicht neu gezeichnet; Karten und Verbindungslinien blieben stehen oder saßen versetzt, bis etwas anderes (etwa eine Auswahl) ein Neuzeichnen auslöste.
- Doppelklick in die Titelzeile: Das Fenster füllt den Bildschirm, ein zweiter Doppelklick stellt die alte Größe wieder her (wer in den Systemeinstellungen „Im Dock ablegen“ oder „Nichts“ gewählt hat, behält das).
- Damit das Neuzeichnen möglichst wenig bremst: Das Punktraster wird als wiederholte Kachel gezeichnet, und die Objekte werden beim Schwenken meist nur verschoben statt neu berechnet.

**1.3**

- Neue Oberfläche in Hell und Dunkel; Hilfe und Tastaturübersicht um alle neuen Funktionen erweitert, einmalige Seite „Neu in FUNDUS 1.3“.
- Sammlungen (gespeicherte Abfragen), Aktivität und Versionserkennung; Seitenleiste mit ⌘1 bis ⌘3.
- Präsentation der Bereiche im Vollbild; HTML-Paket mit Betrachter für den Browser.
- Sync-Schutz (Konfliktkopien, ersetzte Dateien, Sperrdatei als Hinweis), einmalige Kopie `Fundus.db.vor-1.3`, Vorab-Sicherung vor der Umstellung.
- Opt-in, standardmäßig aus: Bedeutungssuche, Schlagwort-, Farb- und Kurzbeschreibungs-Vorschläge, Spotlight und Kurzbefehle.
- Widerrufen und Wiederholen für Änderungen am Inhalt einer Leinwand (Karten, Mappen, Textfelder, Verbindungen, Bereiche, Schlagworte, Kommentare); Abdeckung und Lücken in `docs/UNDO-AUDIT.md`.
- Stand, Grenzen und offene Punkte: [`docs/ENTWICKLUNGSSTAND-1.3.md`](docs/ENTWICKLUNGSSTAND-1.3.md).

**1.2** und früher: siehe die Release-Seite auf GitHub.

---

## Lizenz

Copyright (C) 2026 Daniel Bittner

Fundus ist freie Software unter der GNU General Public License, Version 3 (GPL-3.0-only), siehe [LICENSE](LICENSE): Du darfst die App nutzen, ändern und weitergeben. Wer eine geänderte Fassung weitergibt, muss ihren Quellcode unter derselben Lizenz offenlegen. Die Software kommt ohne jede Gewährleistung.

Die Versionen bis 1.4 wurden unter der MIT-Lizenz veröffentlicht; für sie gilt diese weiter.

Die mitgelieferte Schrift Space Grotesk steht unter der [SIL Open Font License](Fundus/Schriften/OFL-SpaceGrotesk.txt).