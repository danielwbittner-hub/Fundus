# Paket 5 – HTML-Export: interaktiver Betrachter und „Nur-Lesen-Paket“

Eine oder mehrere Leinwände (oder eine Auswahl daraus) als **eine selbstständige HTML-Datei** oder als **Ordner mit `index.html` + `dateien/`** (Kopien der Originale, optional zusätzlich als ZIP). Der Betrachter (Verschieben und Zoomen, Suche, Bereichsleiste, Präsentation, Übersichtskarte, Druck, hell/dunkel) läuft in jedem Browser, ohne FUNDUS und ohne Netz, und zeigt die Leinwand nur an: ein Nur-Lesen-Paket zum Weitergeben, etwa an Kund:innen. Ohne Oberfläche: Der Export ist reine Datenaufbereitung hinter **einer** Funktion (`HTMLExport.exportiere`, Kapitel 1); die Anbindung steht in Kapitel 9 (gegen die echten Typen geprüft, aber nicht in die App-Ordner eingefügt).

Getestet: 16 Selbsttests `HTML-Export/…` (Kapitel 10), Debug + Release grün (keine neuen Projektwarnungen; die Vorlage steckt in beiden `Fundus.app`), 43 von 43 Tests auf der Demo-Sammlung und auf der Migrationskopie der echten Bibliothek (Zählungen und `integrity_check` unverändert, Prüfsummen der Kopie vorher/nachher gleich). Zusätzlich 86 Prüfungen im echten Browser (Chrome headless über CDP) gegen die Ausgabe des echten Exporters. **Nicht getestet:** das ZIP unter Windows (Explorer, 7-Zip) und jede Oberfläche (Kapitel 9 ist kompiliert, nicht gestartet).

| Datei | Inhalt |
|---|---|
| `Fundus/Speicher/HTMLExport.swift` | `enum HTMLExport`: Einstieg `exportiere`, Eingabe- und Ausgabetypen, `filtere` (Auswahl), JSON-Aufbau (Schema v1, `private enum J`), Einbetten, Vorschaubilder, Dateikopie, Dateinamen |
| `Fundus/Speicher/HTMLExport+Zip.swift` | `HTMLExport.zippe(_:nach:)`: eigener ZIP-Schreiber (Zip32, unkomprimiert, UTF-8-Kennzeichen) |
| `Fundus/Speicher/viewer-template.html` | der Betrachter (HTML, CSS und JavaScript in einer Datei, rund 1200 Zeilen, ein Platzhalter `/*__DATEN__*/`); App-Ressource |
| `Fundus/Speicher/Paket.swift` | ein Hunk: `eindeutig(_:benutzt:)` ist nicht mehr `private` (nur das Wort entfernt) |
| `Fundus/Debug/SelbsttestsHTMLExport.swift` | 16 Tests `HTML-Export/…` (nur Debug) |
| `Fundus/Debug/SelbsttestsLogikY.swift` | eine Registrierungszeile: `gruppeHTMLExport()` |

Neuer Name im Modul: `HTMLExport` (alles andere ist darin verschachtelt) und die Ressource `viewer-template.html`. In `Fundus/App/`, `UI/`, `Leinwand/` und `project.yml` ist **nichts** geändert.

## 1. Einstieg

```swift
// Facade (async, wirft). Reine Daten: kein UI, kein AppKit, kein `Design`, kein `Ablage`.
HTMLExport.exportiere(_ quellen: [Quelle], aktiv: Int? = nil, auswahl: Set<Auswahl>? = nil, optionen: Optionen = Optionen(),
                      darstellung: Darstellung = Darstellung(), nach ziel: URL, name: String? = nil,
                      vorlage: String? = nil) async throws -> Ergebnis

Quelle(info: BoardInfo, inhalt: BoardInhalt, vorschauOrdner: URL?)      // eine Leinwand; `leer`
Optionen { modus = .paket /* .paket | .einzeldatei */, mitKommentaren = false, alsZip = false }
Darstellung { schrift: Schrift,                                           // Schriftgrößen der Notizen in px (szText, szH1 …)
              farbe: @Sendable (FarbRolle /* .objekt | .text */, Int, String?) -> FarbPaar? /* (hell, dunkel) als #RRGGBB; nil = Standard des Betrachters */,
              ordnerAnsicht: @Sendable (Eintrag) -> OrdnerAnsicht? /* Standard: Namen im verwiesenen Ordner (bis 40) */ }
Ergebnis { ordner: URL, index: URL, zip: URL?, zahlen: Zahlen, warnungen: [String] }
Zahlen { leinwaende, karten, notizen, mappen, bereiche, verbindungen, vorschauen, dateien, ohneDatei, bytesIndex, bytesZip }
Fehler: LocalizedError { templateFehlt, platzhalter, keineLeinwand, zuGross(Int), zielFehlt, zuWenigPlatz, zipZuGross }   // deutsche Texte

HTMLExport.filtere(_ q: Quelle, auswahl: Set<Auswahl>) -> Quelle?        // Auswahl anwenden (auch von `exportiere` benutzt); nil = nichts übrig
HTMLExport.geschaetzteBytes(karten: Int) -> Int                           // Größe der HTML-Datei, für den Dialog
HTMLExport.dateiname(leinwand: String, endung: String? = "html") -> String   // „Fundus-<Leinwand>-<yyyy-MM-dd_HHmm>[.html]“, plattformsicher
```

- **`quellen`**: alle Leinwände, die der Betrachter anbieten soll (Reiter). Die aktive Leinwand gehört aus dem Speicher der App (enthält Änderungen, die noch nicht in der Datenbank stehen), die übrigen aus der Datenbank (Kapitel 9).
- **`auswahl`**: nur diese Objekte; IDs sind über alle Leinwände eindeutig. Karten, Notizen und Mappen können dabei sein; gewählte Mappen bringen ihren Inhalt mit. Karten/Notizen, deren Mappe nicht dabei ist, liegen danach frei; **Bereiche entfallen**; Verbindungen bleiben nur, wenn **beide** Enden dabei sind. Ist nach dem Filtern nichts übrig, wirft `exportiere` `keineLeinwand`.
- **`aktiv`**: ID der Leinwand, die zuerst erscheint (Standard: die erste; eine nicht vorhandene ID zählt als Standard).
- **`name`**: Name von Ordner/Datei ohne Endung. Standard `dateiname(leinwand:endung: nil)`, bei mehreren Leinwänden „Fundus“.
- **`vorlage`**: nur für Tests; sonst die Vorlage aus dem App-Paket.
- **`Ergebnis`** je Modus: Paket: `ordner` = der neue Ordner, `index` = `…/index.html`, `zip` = `<Ziel>/<Name>.zip` oder nil. Einzeldatei: `ordner` = der Zielordner, `index` = die `.html`, `zip` = nil. Fürs Zeigen im Finder: `erg.zip ?? (paket ? erg.ordner : erg.index)`.
- **`zahlen.ohneDatei`**: Karten, die im Paket **keine** Datei haben (nicht gefunden, nicht kopierbar oder Bibliotheksdatei); sie erscheinen im Betrachter ohne Link. `zahlen.dateien` = tatsächlich kopierte Dateien (Dubletten teilen eine Kopie).
- **`warnungen`**: fertige deutsche Sätze für die Oberfläche (nie leer geschrieben): Karten ohne Datei (die ersten drei Namen und „und N weitere“); Bibliotheksdateien nie kopiert; Ordner-Verweise nicht kopiert (nur Paket); Vorschaubilder nicht lesbar; „ZIP nur für das Paket“ (Einzeldatei mit `alsZip`); ZIP nicht erstellt (mit Grund); Verknüpfungen fehlen im ZIP. Ein ZIP-Fehler ist **nie** fatal (nur der Abbruch wird weitergereicht): Der Ordner bleibt, es gibt eine Warnung.
- **Fehler** (`throws`): `zielFehlt` (Zielordner existiert nicht), `keineLeinwand`, `zuGross(MB)` (HTML über 120 MB: Notbremse, in der Praxis nicht erreichbar), `zuWenigPlatz` (`ENOSPC`/`EDQUOT` beim Kopieren), `platzhalter`/`templateFehlt` (kaputte Vorlage/App-Paket), dazu Dateisystemfehler und `CancellationError`. Bei jedem Fehler und jedem Abbruch bleibt **nichts Halbfertiges** zurück (kein Ordner, kein `.zip`, keine Teildatei).

## 2. Ausgabe

- **Paket** (Standard): `<Ziel>/<Name>/index.html` und `<Ziel>/<Name>/dateien/<Dateiname>`. Die Dateilinks im Betrachter sind relativ (`dateien/…`); es kommt kein absoluter Pfad vor.
- **Einzeldatei**: `<Ziel>/<Name>.html`, Vorschaubilder eingebettet, aber **keine Dateilinks** (es gibt ja keine Dateien daneben). Der Betrachter zeigt die Karten ohne Link.
- **ZIP** (`alsZip`, nur Paket): `<Ziel>/<Name>.zip` neben dem Ordner, oberster Eintrag = der Ordnername. Das ZIP braucht noch einmal so viel Platz wie das Paket.
- **Nie überschreiben**: Ist der Name belegt (Ordner, `.zip` oder `.html` zusammen geprüft), hängt `exportiere` `-2`, `-3` … an (bis `-100`, danach `CocoaError.fileWriteFileExists`).
- **Dateikopie**: `copyfile(3)` mit `COPYFILE_DATA | COPYFILE_EXCL | COPYFILE_RECURSIVE` (Pakete wie `.key` oder `.rtfd` werden mitsamt Inhalt kopiert). **Bewusst ohne `COPYFILE_STAT`/`XATTR`**: Sonst käme der Finder-Schutz „Gesperrt“ (`uchg`) mit ins Paket, das sich dann nicht mehr löschen ließe (auch nicht der halbfertige Ordner bei Abbruch), und Download-Adresse und Finder-Kommentare stünden im Paket (gemessen). Die Rechte der Quelle bleiben (z. B. 600). Dateinamen: NFC (macOS speichert Umlaute oft zerlegt; auf Windows/Linux/ZIP liefen die Links sonst ins Leere), `plattformsicher` (`< > : " / \ | ? *` und Steuerzeichen werden `_`, abschließende Punkte/Leerzeichen entfallen), Dubletten werden zu `name-2.pdf` (`Paket.eindeutig`). Foundation zerlegt Namen beim Anlegen immer zu NFD (`copyItem`, `URL.path`); darum übergibt der Code den NFC-String direkt an `copyfile`. **Verknüpfungen:** Ist die Karte selbst eine Verknüpfung auf eine Datei, wird sie aufgelöst (`resolvingSymlinksInPath`; sonst scheiterte `copyfile` mit EBADF). In einem kopierten Paket (`.key`, `.rtfd`, `.app` …) werden Verknüpfungen nicht verfolgt (`COPYFILE_NOFOLLOW_SRC`), danach aus der Kopie entfernt und gezählt: Warnung „In kopierten Paketen wurden N symbolische Verknüpfung(en) nicht übernommen (sie zeigten auf Dateien außerhalb des Pakets).“ Vorher kam der Inhalt des Ziels (z. B. ein Vertrag außerhalb des Pakets) als gewöhnliche Datei ins Paket und ins ZIP, und eine kaputte Verknüpfung ließ die ganze Paketkopie scheitern (Test `HTML-Export/Paket: Verknüpfungen …`).
- **Mehrere Karten, ein Pfad**: teilen eine Kopie. **Ordner-Verweise** (`ordnerExtern`) werden nie kopiert (können Gigabyte groß sein); der Betrachter zeigt die Namen darin (bis 40, `Darstellung.ordnerAnsicht`).
- **Bibliotheksdateien werden nie kopiert** (`istBibliotheksdatei`): Namen, die mit `fundus` beginnen und `.db` enthalten oder auf `.lock` enden (`Fundus.db`, `-wal`, `-shm`, `-journal`, `Fundus.lock`, `Fundus.db.vor-1.3`, Konfliktkopien). Sie enthalten alle Leinwände samt Pfaden und Kommentaren. Nur nach dem Namen geprüft, nicht der ganze Sammlungsordner: Dort liegt auch Erfasstes aus dem Web, das mitkopiert werden darf.

## 3. Entscheidungen und Begründungen

1. **Kommentare standardmäßig AUS** (`Optionen.mitKommentaren = false`; der Entwurf der Recherche hatte „an“). Kommentare an Karten sind oft intern gemeint („Preis zu hoch“, „vor Freigabe prüfen“); wer ein Nur-Lesen-Paket weitergibt, will sie nicht versehentlich mitgeben. Die Oberfläche soll den Schalter bei **jedem** Export auf AUS vorbelegen (nicht merken, Kapitel 8). Tags, Namen und **Notiztexte** sind immer dabei: Notizen und Zettel sind Inhalt der Leinwand; wer sie nicht herausgeben will, exportiert nur eine Auswahl.
2. **Betrachter nur Deutsch.** Die App ist durchgehend deutsch (Oberfläche, Meldungen), das Paket geht an dieselbe Zielgruppe. Die Texte des Betrachters stehen fest in der Vorlage (Hilfedialog „Bedienung“, Beschriftungen, Meldungen im Skript); eine zweite Sprache wäre eine Änderung dort (Tabelle plus `<html lang>`), am Schema ändert sich nichts.
3. **Symbole sind eigene Strichsymbole** (Katalog `IK` in der Vorlage), **keine exportierten SF-Symbols-Bilder.** Nach Apples Lizenzbedingungen (sinngemäß, nicht juristisch geprüft) sind SF Symbols für Oberflächen von Apps auf Apple-Plattformen gedacht; ein Export als Bild oder SVG in eine Web-Datei, die man weitergibt, wäre dort nicht gedeckt. Der Katalog bildet die in FUNDUS gewählten Symbolnamen auf nachgezeichnete Striche ab (SF-Symbol-Name → Zeichnung; „.fill“-Namen sind gefüllte Varianten). **Ein unbekannter Name wird zu einem Punkt (`IK.punkt`)**: Kommt in der App ein neues Symbol dazu, braucht es einen Eintrag im Katalog der Vorlage, sonst zeigt der Betrachter einen Punkt. Offen: Ob die Nachzeichnungen eigenständig genug sind, ist nicht geprüft.
4. **Ausgabe = Ordner PLUS optional ZIP.** Eine `index.html` allein verliert die Dateilinks (sie zeigen relativ auf `dateien/…`). Deshalb ist das Paket ein Ordner; ein ZIP ist nur die bequeme Form zum Weitergeben. Der Dialog muss das sagen (Text im Vorschlag, Kapitel 9): „Eine HTML-Datei allein hat keine Dateilinks: Die Dateien liegen nur im Ordner.“
5. **Eigener ZIP-Schreiber** (`HTMLExport+Zip.swift`). Gemessen mit macOS-Bordmitteln: Weder `zip` (3.0 von Apple, kein `-UN`) noch `ditto` noch `bsdtar` setzen das UTF-8-Kennzeichen (Bit 11); der Windows-Explorer liest Umlaute dann als CP437, und die Links im Betrachter liefen ins Leere. Außerdem packt `ditto` ohne Zusatzschalter `._*`-Einträge mit den erweiterten Attributen ein (darunter die Download-Adresse); `--sequesterRsrc` fügt `__MACOSX` hinzu. Der eigene Schreiber ist klein (rund 90 Zeilen): Zip32, **nur gespeichert** (Beilagen sind meist schon komprimiert), Bit 11, NFC-Namen, Namen relativ unter dem Ordnernamen, Rechte fest 644/755, keine Attribute, `crc32` aus `import zlib` (bindet `libz` selbst).
6. **Die Vorlage ist eine App-Ressource** (`Bundle.main`, `viewer-template.html`), kein Swift-String. xcodegen nimmt jede Nicht-Swift-Datei unter `Fundus/` als Ressource auf, `project.yml` bleibt unverändert (belegt: `viewer-template.html in Resources` in der `project.pbxproj`; die Datei steckt im Debug- und im Release-Paket, `cmp` identisch). **Falle:** Alles, was nicht auf `.swift` endet und unter `Fundus/` liegt, landet in der ausgelieferten App; nichts Internes dort ablegen.
7. **Favicon in der Vorlage** (einzige Abweichung von der Recherche-Fassung): zwei Zeilen nach `<title>` (Kommentar und `<link rel="icon">`) mit eingebettetem SVG als `data:`-URI (Akzentfarbe des Betrachters, „F“ aus Strichen), weil jedes HTML-Werkzeug ein eingebettetes Favicon im Hausstil bekommt. Die Content-Security-Policy erlaubt dafür `img-src data:` (Bilder gab es ohnehin nur als `data:`).

## 4. Datenschutz und Sicherheit

- **Nie exportiert:** absolute Pfade (kein Feld `pfad`), Lesezeichen (`lesezeichen`), `idmlQuelle`, `zustand`, interne Datenbankspalten, Volltext. Getestet: Das JSON enthält weder `pfad`/`lesezeichen` noch das Heimverzeichnis noch den Testordner.
- **Immer dabei:** Namen, Kategorien, Tags, Dateigrößen, Notiz- und Zetteltexte, Web-Adressen, die Namen in Ordner-Verweisen (bis 40 je Ordner, gelesen zum Zeitpunkt des Exports). `Darstellung.ordnerAnsicht = { _ in nil }` schaltet die Namen ab. **Web-Adressen werden ohne Zugangsdaten exportiert** (`HTMLExport.ohneZugangsdaten`: `benutzer:passwort@` fällt weg; lässt sich die Adresse nicht bereinigen, steht gar keine im Paket); **Pfad, Query und Fragment bleiben unverändert, ein Zugangsschlüssel darin (`?token=…`) steht also weiter im Paket**, er ist von außen nicht zu erkennen. Auf der Karte selbst zeigt der Betrachter nur den Host, der Link darunter enthält die ganze Adresse (Test `HTML-Export/Datenschutz: Link-Adressen ohne Zugangsdaten …`).
- **HTML-, SVG- und XML-Dateien im Paket** (kopierte Originale `dateien/….html|htm|xhtml|svg|xml`): Die CSP-Meta von `index.html` gilt für sie nicht; liegt ein Paket mit selbst gesammelten Webseiten auf einem Webserver (z. B. dwbkd.de), liefe ein Skript darin im Ursprung der Seite (gemessen: Skript ausgeführt, `index.html` lesbar, Cookies les- und schreibbar). Darum bietet der Betrachter solche Dateien zum Speichern an (`download`-Attribut, Hinweistext „Datei speichern“) statt sie im Browser zu öffnen (`aktivInhalt` in `viewer-template.html`). Das gilt nicht für andere Betrachter: Wer das Paket mit einem Webserver ausliefert, stellt es nur auf eine Adresse ohne Anmeldung und ohne Cookies. **Der Dialog der Oberfläche sagt das ausdrücklich** (Kapitel 9).
- **Kopierte Originale behalten ihre eigenen Metadaten** (EXIF/GPS in Fotos, Autor in PDFs …): Der Export ändert die Dateien nicht. Die **Vorschaubilder** dagegen sind neu codierte JPEGs (bei kleinen Symbolen PNG) ohne Metadaten (getestet: kein GPS/EXIF-Text).
- **Skriptsicher:** Das JSON steckt in `<script id="daten" type="application/json">`; `skriptSicher` macht `<`, `>`, `&` und U+2028/2029 zu `\uXXXX` (kein `</script>`, `<!--`, `<script` aus Namen, Kommentaren oder Notiztexten möglich). Der Platzhalter muss genau einmal in der Vorlage stehen (sonst `Fehler.platzhalter`, geprüft **vor** dem Kopieren). Der Betrachter vertraut keinem Feld (Zahlen, Farben gegen `#RRGGBB`, Bilder nur `data:image/…`, Links nur mit zugelassenem Schema; der Exporter lässt ohnehin nur `http`/`https` durch) schreibt Daten nur als Textknoten (`innerHTML` nur mit den eingebauten Symbol-Konstanten).
- **Kein Netz:** `Content-Security-Policy: default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'`, `referrer: no-referrer`. Selbsttest und Browser-Test prüfen: keine externe Ressource, keine einzige Anfrage außer `file:`/`data:`.
- **Originale werden nur gelesen.** Quelldateien mit Finder-Sperre (`uchg`) werden ohne Sperre kopiert (getestet).

## 5. Schema v1 (Vertrag zwischen Exporter und Betrachter)

Quelle der Wahrheit: `private enum J` in `HTMLExport.swift` (Schreiben) und `normBoard()` in der Vorlage (Lesen). Änderung gegenüber der Recherche-Fassung: `optionen.pfade` und `karte.pfad` sind **entfallen**; `optionen` ist jetzt `{ "kommentare": Bool }`. Die Version bleibt 1, weil der Betrachter beide Felder nie gelesen hat und unbekannte Felder ignoriert.

Regeln: Feldnamen deutsch, camelCase ohne Umlaute. **Optionale Felder fehlen, statt `null` zu sein.** `version` zählt nur brechende Änderungen (neue optionale Felder erhöhen sie nicht); ein Betrachter mit `version > 1` verweigert die Anzeige mit einem Hinweis. Koordinaten sind Weltkoordinaten der App, auf 0,1 gerundet; `kamera.zoom` auf 0,001 (Bildschirm = Welt · zoom + (x, y)); der Betrachter nutzt die gespeicherte Kamera nur mit `#k=1`, sonst passt er alles ein.

| Ebene | Felder |
|---|---|
| Wurzel | `format` (`"fundus-leinwand"`), `version` (1), `erstellt` (ISO-8601 UTC), `app` („FUNDUS 1.2“), `titel`, `modus` (`"datei"` oder `"paket"`), `optionen` `{kommentare}`, `schrift` `{text, h1, h2, h3, mappenTitel, dateiname}` (px), `aktiv` (Board-ID), `boards[]` |
| `boards[]` | `id`, `name`, `kamera` `{zoom, x, y}`, `bereiche[]`, `mappen[]`, `karten[]`, `notizen[]`, `verbindungen[]` |
| `bereiche[]` | `id`, `name`, `x`, `y`, `breite`, `hoehe`, `farbe` (Palettenindex), `farbHell?`, `farbDunkel?`, `reihenfolge` |
| `mappen[]` | `id`, `name`, Rechteck, `eingeklappt`, `farbe`, `farbHell?`, `farbDunkel?`, `symbol?` |
| `karten[]` | `id`, `name`, `kategorie`, `endung`, `groesse?`, Rechteck, `mappe?` (ID der Mappe), `tags?`, `kommentar?` (nur mit Option), `symbol?`, `farbHell?`/`farbDunkel?` (eigene Farbe), `defekt?`, `url?` (Web-Link), `datei?` (Paket: relativ `dateien/<Name>`), `vorschau?` (`data:`-URI), `vorschauMass?` `[Breite, Höhe]`, `vorschauArt?` (`bild`, `icon`, `banner`), `inhalt?` (Ordner-Verweis: `{anzahl, eintraege: [{name, ordner?}]}`) |
| `notizen[]` | `id`, `text`, Rechteck, `stil` (0 Text, 1–3 Überschriften), `zettel`, `farbe`, `farbHell?`, `farbDunkel?`, `mappe?`, `symbol?` |
| `verbindungen[]` | `id`, `von` und `nach` je `{art: "karte"\|"notiz"\|"mappe", id}`, `label?` |

Farben: Fehlen `farbHell`/`farbDunkel`, nimmt der Betrachter seine eigene Palette (6 Töne, `farbe` modulo 6). Die App hat dagegen **5** Objektfarben (`Design.objektFarben`) und 6 Textfarben (`Design.textPastell`); darum löst die Oberfläche die Farben vor (`Darstellung.farbe`, Kapitel 9), sonst stimmte Index 5 nicht überein. Gibt `farbe` für Textnotizen mit Index 0 `nil` zurück, nimmt der Betrachter die Textfarbe seines Themas (hell/dunkel).

## 6. Vorlage und Betrachter

- **`Fundus/Speicher/viewer-template.html` ist die Quelle der Wahrheit** (die Kopie in der Recherche ist nicht mehr maßgeblich). Einziger Unterschied zur Recherche-Fassung (per `diff` belegt): die zwei Favicon-Zeilen nach `<title>` (Kommentar und `<link rel="icon">`, Entscheidung 7). Der Platzhalter `/*__DATEN__*/` (genau einmal, in `<script id="daten" …>`) stand schon dort.
- **Funktionen:** Verschieben (Ziehen, Leertaste + Ziehen), Zoomen (Strg/⌘ + Scrollen, Pinch, `+`/`−`/`1`/`0`), Suche (`/` oder ⌘K: Name, Schlagworte, Kommentar, Notiztext; `#tag`), Treffer mit Enter, Präsentation durch die Bereiche (`P`), Übersichtskarte (`M`), Bereichsleiste (`B`), Erscheinungsbild (`T`), Druck (⌘P, ganze Leinwand auf einer Seite), Tastaturbedienung, `prefers-reduced-motion`, `prefers-color-scheme`. Mehrere Leinwände erscheinen als Reiter; `#b=<ID>` wählt eine, `#k=1` nimmt die gespeicherte Kamera.
- **Test-Haken:** `window.FundusViewer` bleibt als Einstieg für Browser-Tests (Zustand lesen: `kamera`, `board`; Ansicht steuern: `wechsleBoard`, `alleEinpassen`, `zoomAn`, `schwenke`, `setzeKamera`, `starteSchau`); die Selbsttests der App brauchen ihn nicht.
- **Ohne Daten** (Platzhalter nicht ersetzt) zeigt der Betrachter „Vorlage ohne Daten“; eine JSON-Datei auf die Seite zu ziehen lädt sie (Entwicklerkomfort).
- Wer die Vorlage ändert, startet danach die Browser-Tests (Kapitel 10) und die Selbsttests `HTML-Export/Vorlage`; sie prüfen Platzhalter, Content-Security-Policy und fehlende externe Ressourcen.

## 7. Threading und Abbruch

- `exportiere` ist `async`, darf vom Hauptakteur aufgerufen werden und rechnet in `Task.detached(priority: .userInitiated)`; ein `Task.cancel()` des Aufrufers wird per `withTaskCancellationHandler` weitergereicht. Als Erstes prüft es `Task.checkCancellation()` (ein vorab abgebrochener Task startet gar nicht).
- **Abbruchstellen** (alle werfen `CancellationError`, danach wird aufgeräumt): zwischen den Leinwänden, vor jeder Dateikopie, nach je 64 Vorschaubildern, nach dem Aufbau des Dokuments (vor dem Schreiben), je ZIP-Eintrag und je 1-MiB-Block. **Eine einzelne große Datei wird zu Ende kopiert** (`copyfile` ist nicht unterbrechbar); der Abbruch greift danach.
- **Die Closures in `Darstellung` (`farbe`, `ordnerAnsicht`) sind `@Sendable` und laufen im HINTERGRUND.** Kein `Design`, kein SwiftUI/AppKit darin: Die Oberfläche löst Farben vorher auf dem Hauptthread auf (Kapitel 9).
- **Vorschaubilder** entstehen mit `DispatchQueue.concurrentPerform` in Blöcken zu 64 (ImageIO-Miniaturen der Vorschaudateien in `Quelle.vorschauOrdner`, als JPEG neu codiert). Staffel nach Kartenzahl, damit die Datei klein bleibt: bis 150 Karten 480 px/0,70, bis 400: 360/0,62, bis 1000: 256/0,55, darüber 192/0,50. Notbremse: HTML über 120 MB → `zuGross`.
- Es gibt **keinen Fortschrittsrückruf**: Die Oberfläche zeigt einen unbestimmten Fortschritt und einen Abbrechen-Knopf.

## 8. UserDefaults

**Keine.** Das Paket schreibt und liest keinen Schlüssel. Falls die Oberfläche Wahlen merken will: höchstens `htmlExport.modus` (`paket`/`einzeldatei`) und `htmlExport.alsZip` (Bool, Standard `false`). **`mitKommentaren` nicht merken**: Der Schalter soll bei jedem Export AUS beginnen (Entscheidung 1).

## 9. Anbindung durch die Oberflächen-Integration

Geprüft in einer Scratch-Kopie von `Fundus/` mit den drei Einfügungen unten: `swiftc -typecheck -swift-version 5 -target arm64-apple-macos14.0 -D DEBUG $(find Fundus -name '*.swift')` → Exit 0, keine Fehler, nur die zwei bekannten Warnungen in `AppModell.swift`. **Nicht gebaut und nicht gestartet:** Das Panel, der Hinweisdialog und die Menüeinträge sind nie auf dem Bildschirm gewesen.

**a) Neue Datei `Fundus/App/AppModell+HTMLExport.swift`** (ein Hinweis: `ablage` ist `private` in `AppModell`, darum braucht es b):

```swift
import AppKit

extension AppModell {

    /// Leinwand, Auswahl oder alle Leinwände als HTML-Ansicht exportieren (Ordner mit index.html + dateien/, optional ZIP, oder eine
    /// einzelne HTML-Datei). Ablauf: Zielordner und Schalter in EINEM Panel → Export im Hintergrund → Finder zeigt das Ergebnis.
    func exportiereHTML(alleLeinwaende: Bool, nurAuswahl: Bool) {
        guard bereit, let vorschauOrdner, htmlExportAufgabe == nil else { return }
        let aktiv = aktivBoard
        let infos = alleLeinwaende ? boards : boards.filter { $0.id == aktiv }
        let auswahlMenge: Set<Auswahl>? = nurAuswahl ? (markierung.isEmpty ? (auswahl.map { [$0] } ?? []) : markierung) : nil
        guard !infos.isEmpty, auswahlMenge?.isEmpty != true else { exportMeldung = nurAuswahl ? "Nichts ausgewählt." : "Es gibt nichts zu exportieren."; return }
        // Die aktive Leinwand kommt aus dem Speicher (enthält Änderungen, die noch nicht in der Datenbank stehen), die übrigen aus der Datenbank.
        let live = BoardInhalt(eintraege: eintraege, ordner: ordnerListe, notizen: notizen, verbindungen: verbindungen, rahmen: rahmenListe,
                               zoom: zoom, schwenkX: schwenk.width, schwenkY: schwenk.height)
        // `Design` NUR hier auf dem Main-Thread auflösen: HTMLExport ruft die Farbfunktion später im Hintergrund auf.
        let objekt = Design.objektFarben.map(\.hexString), text = Design.textPastell.map(\.hexString)   // 5 bzw. 6 Einträge; der Betrachter rechnet sonst mit 6 Tönen
        var darstellung = HTMLExport.Darstellung(schrift: .init(text: szText, h1: szH1, h2: szH2, h3: szH3, mappenTitel: szOrdnerTitel, dateiname: szDateiname))
        darstellung.farbe = { rolle, index, hex in
            if let h = hex, !h.isEmpty { return (h, h) }
            if rolle == .text && index == 0 { return nil }          // Standardtext: der Betrachter nimmt die Farbe seines Themas (hell/dunkel)
            let liste = rolle == .objekt ? objekt : text
            let c = liste[((index % liste.count) + liste.count) % liste.count]
            return (c, c)                                           // hell = dunkel: der Betrachter prüft den Kontrast selbst
        }
        htmlExportAufgabe = Task {
            defer { htmlExportAufgabe = nil }
            var quellen: [HTMLExport.Quelle] = []
            for b in infos {
                let inhalt = b.id == aktiv ? live : await boardInhaltFuerExport(b.id)
                if let inhalt { quellen.append(.init(info: b, inhalt: inhalt, vorschauOrdner: vorschauOrdner)) }
            }
            let gefiltert = auswahlMenge.map { a in quellen.compactMap { HTMLExport.filtere($0, auswahl: a) } } ?? quellen
            let karten = gefiltert.flatMap { $0.inhalt.eintraege }
            guard !karten.isEmpty || gefiltert.contains(where: { !$0.leer }) else { exportMeldung = "Es gibt nichts zu exportieren."; return }
            let dateiMB = karten.filter(\.istDatei).reduce(0) { $0 + $1.groesse } / 1_048_576
            guard let wahl = Dateiauswahl.htmlZiel(karten: karten.count, dateiMB: dateiMB) else { return }     // Abbrechen = nichts passiert
            exportMeldung = "HTML-Export läuft …"
            do {
                let erg = try await HTMLExport.exportiere(quellen, aktiv: aktiv, auswahl: auswahlMenge, optionen: wahl.optionen,
                                                          darstellung: darstellung, nach: wahl.ordner)
                NSWorkspace.shared.activateFileViewerSelecting([erg.zip ?? (wahl.optionen.modus == .paket ? erg.ordner : erg.index)])
                exportMeldung = "HTML-Ansicht exportiert (\(erg.zahlen.karten) Karten" + (erg.zahlen.ohneDatei > 0 ? ", \(erg.zahlen.ohneDatei) ohne Datei)" : ")")
                if !erg.warnungen.isEmpty {         // die Kapsel von `exportMeldung` verschwindet nach 2,8 s und fasst nur eine Zeile → eigener Hinweis
                    let hinweis = NSAlert()
                    hinweis.messageText = "Hinweise zum Export"
                    hinweis.informativeText = erg.warnungen.joined(separator: "\n\n")
                    hinweis.runModal()
                }
            } catch is CancellationError {
                exportMeldung = "HTML-Export abgebrochen."
            } catch {
                exportMeldung = "HTML-Export fehlgeschlagen: \(error.localizedDescription)"
            }
        }
    }

    func brecheHTMLExportAb() { htmlExportAufgabe?.cancel() }
}

extension Dateiauswahl {
    struct HTMLWahl { var ordner: URL; var optionen: HTMLExport.Optionen }

    /// Zielordner und die drei Schalter in einem Panel (Zubehör-Ansicht). Der Name ist automatisch („Fundus-<Leinwand>-<Datum>“) und wird
    /// nie überschrieben – darum kein Speichern-Panel (dessen Überschreiben-Rückfrage passte nicht zu „-2“).
    @MainActor static func htmlZiel(karten: Int, dateiMB: Int) -> HTMLWahl? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true; panel.allowsMultipleSelection = false
        panel.title = "Als HTML-Ansicht exportieren"
        panel.prompt = "Exportieren"
        panel.message = "Zielordner wählen. Dort entsteht ein neuer Ordner mit index.html und den kopierten Dateien – nichts wird überschrieben. "
            + "Eine HTML-Datei allein hat keine Dateilinks: Die Dateien liegen nur im Ordner."
        let einzel = NSButton(checkboxWithTitle: "Nur eine einzelne HTML-Datei (ohne Dateien und Links)", target: nil, action: nil)
        let zip = NSButton(checkboxWithTitle: "Zusätzlich als ZIP-Datei zum Weitergeben (braucht noch einmal so viel Platz)", target: nil, action: nil)
        let kommentare = NSButton(checkboxWithTitle: "Kommentare der Karten mitnehmen (können interne Anmerkungen enthalten)", target: nil, action: nil)
        let mb = max(1, HTMLExport.geschaetzteBytes(karten: karten) / 1_048_576)
        let info = NSTextField(labelWithString: "\(karten) Karten – HTML-Datei etwa \(mb) MB, kopierte Dateien etwa \(dateiMB) MB")
        info.textColor = .secondaryLabelColor
        let stapel = NSStackView(views: [einzel, zip, kommentare, info])
        stapel.orientation = .vertical; stapel.alignment = .leading; stapel.spacing = 6
        stapel.edgeInsets = NSEdgeInsets(top: 8, left: 20, bottom: 8, right: 20)
        panel.accessoryView = stapel
        guard panel.runModal() == .OK, let ordner = panel.url else { return nil }
        var o = HTMLExport.Optionen()
        o.modus = einzel.state == .on ? .einzeldatei : .paket
        o.alsZip = zip.state == .on
        o.mitKommentaren = kommentare.state == .on
        return HTMLWahl(ordner: ordner, optionen: o)
    }
}
```

**b) `Fundus/App/AppModell.swift`**, direkt unter `@Published var exportMeldung: String?`:

```swift
    @Published var htmlExportAufgabe: Task<Void, Never>?   // laufender HTML-Export (nil = keiner); Abbrechen: brecheHTMLExportAb()

    /// Inhalt einer Leinwand aus der Datenbank (für den HTML-Export der nicht aktiven Leinwände).
    func boardInhaltFuerExport(_ id: Int) async -> BoardInhalt? { await ablage?.ladeBoard(id) }
```

**c) `Fundus/App/FundusApp.swift`**, Menüeinträge: im Hauptmenü hinter „Paket exportieren …“ (rund Zeile 96) eine Zeile, im Export-Menü der Werkzeugleiste hinter „Auswahl als Paket exportieren …“ (rund Zeile 534) ein Block:

```swift
                Button("Als HTML-Ansicht exportieren …") { app.exportiereHTML(alleLeinwaende: false, nurAuswahl: false) }
```
```swift
                    Divider()
                    Button("Als HTML-Ansicht exportieren …") { app.exportiereHTML(alleLeinwaende: false, nurAuswahl: false) }
                    Button("Auswahl als HTML-Ansicht exportieren …") { app.exportiereHTML(alleLeinwaende: false, nurAuswahl: true) }
                        .disabled(app.auswahl == nil && app.markierung.isEmpty)
                    Button("Alle Leinwände als HTML-Ansicht exportieren …") { app.exportiereHTML(alleLeinwaende: true, nurAuswahl: false) }
                    if app.htmlExportAufgabe != nil { Button("HTML-Export abbrechen") { app.brecheHTMLExportAb() } }
```

Zu bedenken bei der Integration:

- **Der alte Eintrag „Paket exportieren …“ ist ein interner Export.** `Paket.exportiere` (Bestand, unverändert) schreibt weiterhin die absoluten Quellpfade (`pfad` in `Manifest.json`, „Pfad:“ in `Manifest.md`) und alle Kommentare ins Manifest; das HTML-Paket dieses Kapitels dagegen keine Pfade und Kommentare nur mit Option. Stehen beide Einträge nebeneinander im Menü, gibt wer „Paket“ für Kunden wählt Pfade (oft mit Kunden- oder Projektnamen) und interne Notizen weiter. **Bei der Anbindung die beiden Einträge unterscheiden**, z. B. „Paket exportieren … (intern, mit Pfaden und Notizen)“ und „Als HTML-Ansicht exportieren … (zum Weitergeben)“. Das Verhalten des alten Exports zu ändern (Pfade und Notizen weglassen) wäre eine Änderung des Bestands und ist nicht Teil dieses Auftrags.
- **Der Dialog** sagt in `panel.message` ausdrücklich, dass die Dateien nur im Ordner liegen (Entscheidung 4) und dass nichts überschrieben wird; der Kommentar-Schalter steht AUS, das ZIP-Häkchen nennt den doppelten Platzbedarf. Statt eines Speichern-Panels gibt es ein Ordner-Panel, weil der Name automatisch entsteht (`Fundus-<Leinwand>-<Datum>`, bei Belegung `-2`). **Zwei Sätze gehören zusätzlich in den Dialog:** „Link-Adressen werden vollständig übernommen (ohne Benutzername und Passwort), ein Zugangsschlüssel in der Adresse bleibt aber stehen.“ und „Pakete mit HTML- oder SVG-Dateien nur auf eine Adresse ohne Anmeldung und ohne Cookies stellen.“
- **Größenangabe:** `HTMLExport.geschaetzteBytes(karten:)` (HTML) plus die Summe der `groesse` der Datei-Karten (kopierte Dateien); das ZIP braucht noch einmal beides.
- **Warnungen** erscheinen in einem `NSAlert` (die Kapsel von `exportMeldung` fasst eine Zeile und verschwindet nach 2,8 s). Bei Fehlern genügt `exportMeldung = "HTML-Export fehlgeschlagen: …"` (`localizedDescription` ist deutsch).
- **Farben** werden im Hauptthread vorab zu Hex aufgelöst und von der `@Sendable`-Closure nur nachgeschlagen (Kapitel 5 und 7). Der Text „Standardtext = Farbe des Betrachters“ ist die Zeile mit `return nil`.
- **Laufanzeige fehlt im Vorschlag:** Die Kapsel „HTML-Export läuft …“ verschwindet nach 2,8 s, ein großer Export läuft weiter. Die Integration ergänzt eine Anzeige (unbestimmter Fortschritt), gebunden an `app.htmlExportAufgabe != nil`; der Abbrechen-Eintrag im Menü ist die einzige Bedienung im Vorschlag.
- **Abbrechen:** `htmlExportAufgabe?.cancel()`; Ergebnis ist `CancellationError` → „HTML-Export abgebrochen.“ und kein Rest auf der Platte. Während eines Exports startet `exportiereHTML` nicht ein zweites Mal.
- **Release:** Solange niemand `HTMLExport` aus Release-Code ruft, entfernt der Linker es samt `libz`-Bindung (`otool -L` auf dem Release-Binary zeigt noch kein `libz`). Nach der Anbindung einmal prüfen: `otool -L …/Release/Fundus.app/Contents/MacOS/Fundus | grep libz`. Ein eigenständig mit `swiftc -O` gebauter Treiber (gleiche Quellen) bindet `libz.1.dylib` automatisch und erzeugt gültige ZIPs.

## 10. Selbsttests und Browser-Test

16 Tests in `SelbsttestsHTMLExport.swift` (`#if DEBUG`, in `gruppenLogikY()` angemeldet), alle auch auf der Migrationskopie grün (der Demo-Test ist dort übersprungen):

| Test | prüft |
|---|---|
| Einbetten | `skriptSicher` entschärft `</script>`, `<!--`, `&`, U+2028/2029; JSON bleibt gleich; Platzhalter genau einmal |
| Vorlage | im App-Paket, Platzhalter einmal, Content-Security-Policy ohne Netz, keine externen Ressourcen |
| Datenschutz | kein `pfad`/`lesezeichen`/`idmlQuelle`, Kommentar nur mit Option |
| Datenschutz (Adressen) | Link-Adressen ohne `benutzer:passwort@` (auch Benutzername allein), Pfad/Query/Fragment bleiben; der Betrachter bietet HTML/SVG zum Speichern an (`download`) |
| Verknüpfungen | Karte als Verknüpfung wird aufgelöst; in kopierten Paketen kommt nie Inhalt von außen mit, kaputte Verknüpfungen lassen die Kopie nicht scheitern, Warnung gezählt |
| Dateinamen | `plattformsicher` (Tabelle); auf der Platte steht derselbe NFC-Name wie im Link |
| Bibliotheksdateien | Namenstabelle; `kopiereDateien` lässt sie aus, Warnung |
| Vorschau-Staffel | nimmt mit der Kartenzahl nie zu; Schätzung unter der Notbremse |
| Bild | höchstens `maxKante`, nie hochskaliert, ohne GPS/EXIF, EXIF-Drehung angewendet |
| Auswahl | `filtere`: Teilmenge samt Mappeninhalt, Verbindungen nur zwischen Übernommenem, Bereiche entfallen, leer → nil |
| Paket | `index.html` + `dateien/`, fehlende Datei ohne Link, Dublette teilt eine Kopie, Ordner-Verweis nicht kopiert, Original unverändert, Zahlen/Warnungen, nie überschrieben (`x`, `x-2`) |
| Gesperrte Quelldatei | `uchg` wird nicht mitkopiert, das Paket bleibt löschbar |
| ZIP | `unzip -t` und `ditto -x -k`, Bit 11 an jedem Eintrag, NFC-Namen, nur `Paket/…`-Namen, keine `._`/`__MACOSX`, Inhalt gleich dem Ordner, 3-MB-Datei byte-gleich, kein Attribut, Symlinks ausgelassen und gezählt, Einzeldatei+ZIP → Warnung, Namenskollision → `Paket-2`/`Paket-2.zip` |
| Abbruch und Fehler | Abbruch mitten im Export und vorab abgebrochener Task: kein Ordner, kein ZIP-Rest; `zielFehlt`, `keineLeinwand`, `platzhalter`, `zuGross` |
| Demo-Leinwand | (nur Demo-Sammlung) echte Demo-Daten: Vorschauen eingebettet, defekte Karte ohne Link, Ordner-Verweis nicht kopiert, ohne Kommentare und Pfade |

Gegenprobe der Tests: Mit abgeschaltetem Bibliotheks-Wächter und zusätzlich `COPYFILE_STAT` wurden genau die zwei zugehörigen Tests rot (Bibliotheksdateien, gesperrte Quelldatei), alles andere blieb grün; danach zurückgenommen.

**Browser-Test (nicht Teil der App):** Chrome headless mit eigenem Profil, gesteuert über das DevTools-Protokoll mit `node`; keine Installation nötig. Skripte und Treiber liegen im Scratch der Entstehung (`…/scratchpad/p5-y/werkzeug/{cdp.mjs,tests.mjs,smoke.mjs}`, Treiber `…/p5-y/build/treiber` aus den echten Quelldateien) und sind **nicht** im Projekt; sie stammen aus `…/scratchpad/recherche/html-viewer/werkzeug/`. Ergebnis gegen die Ausgabe des echten Exporters: `tests.mjs` 86 OK, 0 Fehler (Einzeldatei mit Kommentaren, Paket, feindliche Namen mit `</script>` und Anführungszeichen, leere Vorlage); `smoke.mjs` (Standard-Export, Kommentare aus) 11 von 11 OK: kein Kommentar/Pfad/Heimverzeichnis im JSON, alle 11 Dateilinks existieren, keine Skript-/CSP-Fehler, keine Anfrage außer `file:`/`data:`, Kartenzahl wie im JSON, Suche findet keinen Kommentartext. Zusätzlich: ZIP mit Python `zipfile` (Bit 11 überall, NFC, Rechte 644/755), `unzip -tq`, `ditto -x -k` und `diff -r` gegen den Ordner.

## 11. Bekannte Grenzen und was nicht gebaut ist

- **ZIP unter Windows nicht getestet.** Bit 11 und NFC-Namen sind mit `unzip`, `ditto` und Python geprüft; Explorer und 7-Zip lesen UTF-8-Namen mit Bit 11 erwartungsgemäß richtig, ausprobiert wurde es hier nicht.
- **ZIP-Grenzen:** Zip32 und unkomprimiert. Über 4 GB oder 65 535 Einträge gibt es kein ZIP (Warnung, der Ordner bleibt). Symbolische Verknüpfungen in kopierten Paketen (`.key`, `.rtfd` …) werden nicht übernommen (Kapitel 3, Dateikopie), das ZIP enthält also keine; Finder-Aliasse sind gewöhnliche Dateien und kommen mit.
- **Windows-Namen:** `plattformsicher` deckt die verbotenen Zeichen und abschließende Punkte/Leerzeichen ab, **nicht** reservierte Namen (`CON`, `NUL`, `COM1` …) und Namen über 255 Zeichen (die Kopie scheitert dann, die Karte erscheint unter „ohne Datei“).
- **Schlüssel in Web-Adressen** (`?token=…`) und **EXIF/GPS in kopierten Originalen** (Kapitel 4) schützt der Export nicht; Benutzername und Passwort vor dem `@` entfernt er. Wer das will, schreibt es in den Dialogtext.
- **Kein Fortschritt, kein Abbruch mitten in einer Datei** (Kapitel 7).
- **Neue Symbolnamen** der App zeigt der Betrachter als Punkt, bis der Katalog ergänzt ist (Entscheidung 3).
- **Der Betrachter zeigt nur an.** Kein Bearbeiten, keine Dateivorschau über das Vorschaubild hinaus; PDFs und Dateien öffnet der Browser über den Link (nur im Paket).
- **Nicht gebaut:** jede Oberfläche (nur der geprüfte Vorschlag in Kapitel 9), Sprachwahl, Zip64/Kompression, Fortschrittsanzeige, ein Tabellen-/Listenmodus im Betrachter.

## 12. Hinweise für Folgepakete

- `Paket.eindeutig(_:benutzt:)` ist jetzt `internal` (`static func eindeutig(_ name: String, benutzt: inout Set<String>) -> String`; vergleicht kleingeschrieben, hängt `-2`, `-3` … vor die Endung).
- `HTMLExport.zippe(_:nach:)` ist allgemein brauchbar (z. B. für einen Sicherungs- oder Weitergabe-Export): Ordner → ZIP, Zip32, gespeichert, UTF-8-Kennzeichen, NFC, ohne `._`/`__MACOSX`; wirft `Fehler.zipZuGross`, räumt bei Fehler/Abbruch seine Teildatei weg.
- **Dateinamen und Unicode:** Foundation (`URL.path`, `copyItem`, `createFile`) zerlegt Namen beim Anlegen zu NFD. Wer Namen vergleicht oder verlinkt, nimmt `precomposedStringWithCanonicalMapping` und übergibt Strings an `copyfile(3)`/`open(2)` statt URLs.
- **Tests mit gesperrten Dateien** (`uchg`) brauchen `defer { chflags(pfad, 0) }`; sonst lässt sich der Testordner nicht löschen (Aufräumen von Hand: `chflags -R nouchg <Ordner>`).
- Eine Änderung am JSON-Modell (`private enum J`) ist immer auch eine Änderung an `normBoard()` in der Vorlage und im Kapitel 5 hier; neue Felder optional und ohne Versionssprung, brechende Änderungen mit `version = 2` (der Betrachter verweigert dann ältere Fassungen sauber).
- Die Selbsttests benutzen `Prozesslauf.fuehre` (`unzip`, `ditto` mit Frist; `Fundus/Indizierung/Prozesslauf.swift`) und `basisTestordner` (`SelbsttestsBasis.swift`).
- Beim Export nicht aktiver Leinwände lädt die Oberfläche je Leinwand `ablage.ladeBoard(id)` (Actor); bei sehr vielen Leinwänden vorher die Gesamtzahl der Karten prüfen (`Vorschauprofil` richtet sich nach der Summe).
