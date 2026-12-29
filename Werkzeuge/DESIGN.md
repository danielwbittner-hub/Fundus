# FUNDUS 1.3 – Designsystem

Ruhige Arbeitsfläche, ein Akzent, Ebenen statt Rahmen. Inhalt zuerst: Karten und Notizen sind die Hauptdarsteller,
das Chrome (Leisten, Paneele) tritt zurück. Hell und Dunkel sind gleichwertig – jede Farbe ist ein Paar.

Quellen: `Fundus/App/Design.swift` (Werte) · `Fundus/UI/Komponenten.swift` (Bausteine des Chromes) · `Fundus/UI/Formulare.swift`
(Knöpfe, Felder, Sheet-Rahmen, Einstellungszeilen) · `Fundus/Debug/DemoKatalog.swift` (Katalog zum Fotografieren). Verhalten, Kürzel und Datenformat bleiben unberührt; dieses System betrifft nur Aussehen.

## 0. Begriffe und Schreibweise (gelten für jeden sichtbaren Text)

- **Bibliothek** = die Datenbank samt Ordner (`Fundus.db`), die FUNDUS öffnet. **Sammlung** = nur die gespeicherte Abfrage der Seitenleiste
  (in 1.2 hieß die Datenbank noch „Sammlung“; diese Texte sind umbenannt, Dateinamen wie `Fundus.db`, `Fundus-Sicherung` und Export-Namen bleiben).
- **Marke im Fließtext: „FUNDUS“** (Großbuchstaben); „Fundus“ nur in Dateinamen. **Schlagwort** im Fließtext, „Tag“ nur dort, wo es als Name einer Vorlage oder Regel feststeht.
- **Sicherung** (nicht „Backup“, nicht „Sicherheitskopie“) für alles, was FUNDUS vom Bestand an einen Zielort kopiert: „Große Sicherung jetzt“, „Sicherung vor Version 1.3“. **Neu hinzugefügt**, **Lange unberührt** und **Ohne Schlagworte** heißen in Seitenleiste, Aktivität und bei den Vorlagen gleich (die Vorlage mit anderer Schwelle: „Länger als N Tage unberührt“).
- **Gilt / gilt nicht** schaltet in den Bedingungen einer Sammlung die Umkehrung (Menü statt Kästchen „nicht“).
- Tastenkürzel im Fließtext mit ⌘, ⌥, ⇧; Control schreibt man aus („Control-⌘-S“), weil „⌃“ in der Systemschrift wie ein Zirkumflex aussieht.
- Knopfzeilen (`EinstellungsAktionen`) brechen nie um: kurze Beschriftungen („Ordner wählen …“), Fachbegriffe (WAL, DELETE) nur mit Klartext daneben.

## 0a. Zwei Gestaltungen: „Standard“ und „Schlicht“

Einstellungen → Darstellung → Gestaltung. „Schlicht“ folgt dwbkd.de: Papierweiß bzw. dunkles Grau, Tinte als Akzent, Space Grotesk,
eckig, feine Linien, kein Glas, keine Schatten. Alles Weitere in dieser Datei beschreibt „Standard“. Damit neue Ansichten beides können:

- Farben nur über `Design.…` (jede liefert je Gestaltung ihren Wert); `Color.white` nur, wo wirklich Weiß gemeint ist.
- Ecken über `Design.radius.…`, Pillen als `Kapsel()` statt `Capsule()`.
- Textschrift über `Design.schrift.…`, `Design.font(…)` bzw. `Design.nsFont(…)` (auch beim Messen); nur Symbole nehmen `.system`.
- Werte, die eine Gestaltung liest, nicht in `static let` zwischenspeichern: Beim Wechsel werden nur die Ansichten neu aufgebaut.

## 1. Tokens

Alle Farben sind **dynamisch** (`Color.dynamisch(hell:dunkel:)`, `NSColor`-Provider): sie folgen dem Fenster
(`AppModell.erscheinung` → `NSApp.appearance`) und `.environment(\.colorScheme, …)`. Es gibt keine `dunkel:`-Flags mehr –
`app.istDunkel` reagiert nicht live auf einen Systemwechsel und ist für Farben tabu.

### Flächen und Linien

| Token | Hell | Dunkel | Wofür |
|---|---|---|---|
| `Design.leinwand` | `#F6F5F2` | `#161618` | Grund der Leinwand und der Fenster, flächig ohne Verlauf |
| `Design.flaeche` | `#FFFFFF` | `#1E1E21` | Karten, Sheets, Eingabefelder |
| `Design.erhoeht` | `#FFFFFF` | `#26262A` | was über einer Fläche liegt (Popover, Menü, angehobene Karte) |
| `Design.hoverFlaeche` | `#1B1A18` 6 % | `#F1F0ED` 8 % | Hover von Knöpfen, Zeilen, Reitern; neutraler Chip |
| `Design.druckFlaeche` | `#1B1A18` 10 % | `#F1F0ED` 13 % | gedrückt |
| `Design.kontur` | schwarz 8 % | weiß 10 % | 1-pt-Innenkontur, Trennlinie |
| `Design.raster` | `#1B1A18` 10 % | weiß 6 % | Rasterpunkte/-linien |
| `Design.linie` | `#1B1A18` 55 % | `#A8A6A1` 55 % | Verbindungslinien, Startpunkt, Pfeilspitze (≥ 3:1 zur Leinwand; dieselbe Deckkraft auf `text.sekundaer` gäbe in Hell nur 2.3:1) |
| `Design.vorschauGrund` | `#ECEBE5` | `#A8A7A3` | Matte hinter Vorschauen **mit durchsichtigen Stellen** (Logos, Symbole): in Dunkel ein mittleres Grau, damit dunkle Logos lesbar bleiben (Selbsttest: Zettel-Tinte ≥ 4.5:1); in Hell ein Hauch dunkler als die Leinwand (nachbessern r2; vorher `#F1F0EC`, fast gleich hell wie Leinwand und Karte) |
| `Design.vorschauGrundDeckend` | `#ECEBE5` | `#303035` | Matte hinter **deckenden** Vorschauen (Dokumentseiten, Fotos – die meisten): in Dunkel nur eine Stufe über der Kartenfläche (≈ 1,3:1), die weiße Seite trägt mit 13:1; vorher war die Matte mit `#A8A7A3` die lauteste Fläche des Dunkelmodus. Welche der beiden gilt, entscheidet `VorschauMatte` am Bild (siehe §3a) |

### Text

| Token | Hell | Dunkel | Regel |
|---|---|---|---|
| `Design.text.primaer` | `#1B1A18` | `#F1F0ED` | Standardtext, Titel |
| `Design.text.sekundaer` | `#5E5C57` | `#A8A6A1` | Nebentext, Metadaten, ruhende Symbole (≥ 4.5:1) |
| `Design.text.tertiaer` | `#8A8882` | `#7C7A75` | nur Platzhalter und Deko (≥ 3:1) – **nie Fließtext** |
| `Design.text.aufFuellung` | Weiß | Weiß | Schrift auf `akzentFuellung` und Statusfüllungen |

### Akzent (ein Primärakzent)

| Token | Hell | Dunkel | Wofür |
|---|---|---|---|
| `Design.akzent` | `#5156E0` | `#8F92FF` | Auswahl, Fokus, Verbindungen, Text/Symbole in Akzentfarbe (≥ 4.5:1 auf Leinwand und Fläche) |
| `Design.akzentFuellung` | `#5156E0` | `#5A5EE6` | Füllung unter weißer Schrift (primärer Knopf, aktiver Schalter) – in beiden Modi ≥ 4.5:1 zu Weiß |
| `Design.akzentTint` | Akzent 9 % | Akzent 12 % | Grund für Aktives: ausgewählter Reiter, Akzent-Chip, aktiver IconKnopf |
| `Design.fokus` | Akzent 75 % | Akzent 70 % | Fokusring von Feldern (≥ 3:1 zu Leinwand, Fläche und Sheet-Grund; der Selbsttest rechnet es) |
| `Design.marke` | Verlauf Cyan → Violett → Fuchsia | | **nur** Logo, Onboarding, dünner Indikator – nie flächig, nie auf Standard-Knöpfen |

### Status (als Text/Symbol ≥ 4.5:1 auf allen Flächen und auf der eigenen 12-%-Tönung)

`Design.status.ok` (`#26704B` / `#62C597`) · `Design.status.warnung` (`#824B00` / `#E6A94C`) ·
`Design.status.fehler` (`#B0302A` / `#F28279`). Als Kapsel: `Chip(…, stil: .ok | .warnung | .fehler)`. Defekt/fehlend ist ein
**dezenter** Hinweis (Symbol + Chip), keine knallige Rahmenfarbe. Hell ist der Ton bewusst so dunkel: Der Defekt-Chip trägt sonst über einem Paneelgrund
um `#E5E9EC` nur 4.3:1. Der Material-Fallback ist seit r2 in Leinwandfarbe getönt (Grund gemessen `#EEEEEC` bis `#F1F1EF`); der Selbsttest prüft vorsichtshalber
`#E4E4E2` (so dunkel wird der Grund höchstens über einer dunklen Karte dahinter).

### Objektfarben (Mappen, Bereiche, Zettel, Markierungen)

Sechs gedämpfte Töne, Hell und Dunkel getrennt kalibriert (Symbole/Striche ≥ 3:1 zur Leinwand). **Die Reihenfolge ist
gespeichert** (Farbindex in der Datenbank) – nie umsortieren, neue Töne nur hinten anhängen.

| Index | Name | Hell | Dunkel |
|---|---|---|---|
| 0 | Violett | `#6B5CD9` | `#A094F7` |
| 1 | Petrol | `#0E8793` | `#50C4CE` |
| 2 | Grün | `#3F8F52` | `#7ECB92` |
| 3 | Bernstein | `#B87510` | `#E9B24E` |
| 4 | Rose | `#C4476F` | `#F28FAE` |
| 5 | Blau | `#3A74D4` | `#7FAEF4` |

`Design.objektFarben` / `Design.objektFarbe(i)` / `Design.objektNamen`. `Design.farbe(index:hex:)` liefert die Farbe eines
Objekts (eigener Hex-Wert hat Vorrang). `Design.pastell(farbe)` ist die Zettel-Fläche (hell 70 % / dunkel 60 % Weiß über dem
Hell-Ton), die Zettel-Tinte darauf ist `Design.zettelTinte` (in beiden Modi dunkel, ≥ 4.5:1 auf allen sechs Pastellen).

**Falle Hex-Speicherung:** Der Farbwähler im Inspektor speichert `hexString` (eingefrorenes sRGB der gerade aktiven
Erscheinung) statt des Index, und markiert den gewählten Kreis mit `kreis.hexString == aktuell.hexString`. Damit alte Daten
und beide Modi stimmen, erkennen `farbe(index:hex:)`, `notizTextFarbe` und `linkFarbe` Hex-Werte, die einer Palettenfarbe
entsprechen (neue Hell-/Dunkel-Variante **oder** alte Neon-Palette), und liefern den dynamischen Palettenton – nur dann
bleibt der Kreis nach Moduswechsel und bei Altdaten markiert (Selbsttest „Farbwähler markiert …“). Eigene Farben (`#123456`)
bleiben unverändert. **Falle:** `FarbWahl` setzt `eigen` beim Erscheinen auf die aktuelle Farbe – der `onChange` des `ColorPicker` darf dann nichts speichern (er schrieb beim bloßen Öffnen des
Inspektors `farbhex` in die Datenbank samt Undo-Schritt); `setzen` läuft nur, wenn sich der Hex-Wert wirklich vom aktuellen unterscheidet. Das Datenformat ist unverändert. Standard-Links (ohne Hex) sind Petrol (Index 1, wie früher Cyan).

### Textfarben auf der Leinwand (Textfelder, Überschriften)

`Design.textPastell` / `Design.textPastellFarbe(i)` / `Design.notizTextFarbe(farbe:hex:)`: 0 Standard (= `text.primaer`),
1 Cyan `#0A6F7A`/`#86D6DE`, 2 Mint `#2A7440`/`#9BDAAE`, 3 Gelb `#85580A`/`#EBD38D`, 4 Rosa `#B03360`/`#F4A8C0`,
5 Flieder `#5B4BC2`/`#BDB4F8` – alle ≥ 4.5:1 auf der Leinwand.

### Schrift (SF Pro)

`Design.schrift.mikro` 10.5 · `klein` 11.5 · `text` 13 · `titel` 15 (semibold) · `ueberschrift` 20 (semibold) · `display` 28
(semibold) · `zahl` 11.5 medium mit `monospacedDigit` (Zoom %, Zähler, Größen). Gewichte per `.weight(_:)` anpassen
(`Design.schrift.text.weight(.medium)`). Die frei einstellbaren Canvas-Schriftgrößen (`szText`, `szH1` … in `AppModell`) sind
davon unabhängig und bleiben wirksam.

### Maße

`Design.radius`: `chip` 6 · `control` 10 · `karte` 14 (auch Paneel) · `sheet` 20; immer `.continuous`.
`Design.abstand`: `xs` 4 · `s` 8 · `m` 12 · `l` 16 · `xl` 24 (4-pt-Raster).

### Schatten und Bewegung

`Schatten` (zwei Lagen, im Dunkeln ×1.8): `.ruhend` (Karten) · `.paneel` (schwebende Leisten) · `.angehoben` (Hover) · `.sheet`;
anwenden mit `.schatten(.paneel)`. `Design.bewegung.hover` = easeOut 140 ms, `.feder` = Spring (response 0.35, damping 0.8).

## 2. Bausteine (`Fundus/UI/Komponenten.swift`)

```swift
// Schwebende Leiste/Karte: Material (ab macOS 26 Liquid Glass), 1-pt-Kontur, Schatten
HStack { … }.padding(6).paneel(in: Capsule())               // eigene Form
VStack { … }.padding(12).paneel()                            // Karte, Radius 14
suchfeld.paneel(dicht: true)                                 // dichter (Glas deckender, sonst .regularMaterial): wenn Text/Felder darin liegen

// Symbol-Knopf 28×28: Hover-Fläche, aktiver Zustand, Tooltip „Titel  (Kürzel)“, VoiceOver-Name
IconKnopf(symbol: "arrow.uturn.backward", titel: "Widerrufen", kuerzel: "⌘Z") { app.rueckgaengig() }
IconKnopf(symbol: "point.topleft.down.to.point.bottomright.curvepath", titel: "Verbinden", kuerzel: "V",
          aktiv: app.verbindenModus) { app.verbindenModus.toggle() }   // Modus sichtbar; .disabled(…) schaltet ab
IconKnopf(…, modus: app.verbindenModus) { … }                 // ein Modus LÄUFT: Akzent-Füllung + weißes Symbol (Dock „Verbinden“)
MenueKnopf(symbol: "ellipsis", titel: "Mehr") { Button("…") {} }   // Menü-Knopf im Look des IconKnopfs (Kopfleiste „Mehr“)
IconKnopfDarstellung(symbol: "pencil", zustand: .hover)       // reine Darstellung (Katalog, Fotos); .modus = Füllung
// `aktiv` ≠ deaktiviert: Abschalten geht nur über .disabled(…); `aktiv` tönt nur (Filter an), `modus` füllt (Modus läuft).

// Kapseln für Tags, Zähler, Badges
Chip("entwurf") · Chip("kunde", stil: .akzent) · Chip.zaehler(12, stil: .akzent, groesse: .klein)
Chip("Defekt", symbol: "exclamationmark.triangle.fill", stil: .warnung) · Chip("Bernstein", stil: .farbe(Design.objektFarbe(3)))

// Dateityp: Symbol der Kategorie + Endung (sonst Kurzname); .vorschau liegt auf Bildern (immer dunkler Grund, weiße Schrift)
TypBadge(kategorie: eintrag.kategorie, endung: eintrag.endung)      // auf Vorschaubild
TypBadge(kategorie: k, endung: "pdf", auf: .flaeche)                // in Listen

Trenner()  ·  Trenner(.vertical, laenge: 16)                         // Haarlinie (1 Gerätepixel)

// Reiter: aktiv = Akzent-Tint, gleitet mit Feder; Kapsel misst sich am Titel, begrenzt auf maxBreite (Text wird hinten gekürzt)
SegmentReiter(boards.map { .init(id: $0.id, titel: $0.name) }, auswahl: $aktiv, maxBreite: 160)
SegmentReiter(…, minBreite: 52)                                   // gleich breite Segmente (Einstellungen: System · Hell · Dunkel)
ReiterKapsel(aktiv: …, aktion: …) { Text("…") }                       // einzelne Kapsel (z. B. „+ Neu“)

// Mikro-Interaktion
karte.angehoben(hover)                             // Schatten + Skalierung ≤ 1.01; den Hover-@State hält die Ansicht selbst (Karte, Notiz, Mappe)
view.hoverAnimation(value: hover)                  // easeOut 140 ms; entfällt bei „Bewegung reduzieren“
view.federAnimation(value: auswahl)                // Feder; entfällt bei „Bewegung reduzieren“
```

**Glas oder Material:** `Glas.aktiv` ist ab macOS 26 wahr. Dann zeichnet `.paneel()` Liquid Glass mit Tint in Leinwandfarbe
(`PaneelStil.tint(dicht:)`: 66 %, bei `dicht: true` 92 %) – ohne Tint bleibt Glas im Dunkeln über hellen Karten durchsichtig und die Schrift unlesbar;
selbst mit 50 % schien weißer Kartengrund durch die Inspektor-Symbole, mit 86 % noch als Geisterbild durch die Kopfleiste. **`dicht: true`** für alles mit Text oder Feldern
(Reiter, Suche, Pillen, Seitenleiste, Inspektor, Schnellsuche, Toast), leichtes Glas nur für reine Symbolpaneele (Dock,
Mini-Karte). **Der Material-Pfad (macOS 14/15) trägt denselben Tint**, vor dem Material (`.background(tint).background(material)` – das spätere
`background` liegt hinten): ohne ihn waren die Paneele kühl blaugrau (hell `#E5E9EC`, dunkel `#202327`) auf dem warmen Grund, das Dock aber neutral. Heute liegen
Reiter, Seitenleiste, Suche, Dock und Mini-Karte in beiden Pfaden nur wenige Stufen auseinander (hell `#EEEEEC`–`#F1F1EF` Material, `#F5F3F0`–`#F7F7F3` Glas; dunkel `#171719`–`#17181B` Material, `#1A1A1D`–`#222123` Glas).
Material: `dicht` → `.regularMaterial`, mit Kontur und Schatten. **Beide Pfade fotografieren:** Standard und `-FundusOhneGlas YES`. Kein Paneel pro Karte (Leistung): Karten
bekommen `flaeche`, `.angehoben(…)` und einen `Schatten.ruhend`.
**Falle Menü-Beschriftung:** `Menu` im Stil `.borderlessButton` (AppKit-Knopf) zerlegt ein Label aus Text + Symbol in Titel und Bild und verliert dabei `frame`,
`background` und die Reihenfolge (das Symbol rutscht nach links) – eine feste Breite hält dort nicht. Eigene Beschriftung: `.menuStyle(.button).buttonStyle(.plain)` (Zoom-Menü);
reine Symbol-Label (`MenueKnopf`) bleiben bei `.borderlessButton`.

### Knöpfe, Felder, Sheets, Leerzustände (`Formulare.swift`, `Sheets.swift`, `LeerZustand` in `Komponenten.swift`)

Sheets, Einstellungen und Begrüßung zeichnen **keine eigenen** Knöpfe, Felder oder Flächen – sie bauen aus diesen Teilen
(alle im Katalog: `-FundusKatalog formulare`):

```swift
// Knopf: eine Hauptaktion pro Sheet (.primaer), sonst .sekundaer; .leise = Nebenaktion ohne Fläche. Größen klein · normal · gross.
Button("Fertig") { … }.buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
Button("Löschen", role: .destructive) { … }.buttonStyle(.fundus(.sekundaer))     // .destructive färbt Schrift und Tönung mit status.fehler
// Felder: Fokus = 2-pt-Ring in Design.fokus; autofokus setzt den Cursor beim Erscheinen hinein; beiEingabe = Return
FundusTextFeld(platzhalter: "example.com", text: $adresse, autofokus: true) { hinzufuegen() }
FundusTextEditor(text: $notiz, beschriftung: "Notiz", hoehe: 72)
liste.insetFlaeche()                                // eingelassene Fläche (Leinwandfarbe + Kontur) für Listen und Gruppen in Sheets
// Sheet: Kopf mit Symbol-Kachel, scrollbarer Inhalt (maxHoehe), Fuß mit den Aktionen; Ränder abstand.xl, Grund Design.erhoeht
SheetRahmen(symbol: "keyboard", titel: "Tastaturbefehle", untertitel: "…") { inhalt } fuss: { Spacer(); Button("Fertig") {} }
AbschnittsKopf(titel: "Fehlende Dateien", symbol: "exclamationmark.triangle.fill", farbe: Design.status.warnung, zaehler: 2)
ProblemZeile(symbol: "link", titel: "Altes Wiki", unter: "https://…") { Button("Entfernen") {} }     // Zeilen in .insetFlaeche(), getrennt durch Trenner()
// Einstellungen: Gruppe = EinstellungsAbschnitt (Kopf + Karte + Erklärtext), darin EinstellungsZeile / EinstellungsAktionen,
// getrennt durch EinstellungsTrenner(); ein weiteres Thema ist nur ein weiterer Aufruf in EinstellungenView.
SegmentSchalter(titel: "Erscheinungsbild", eintraege: [.init(id: 0, titel: "System")], auswahl: $wahl)   // wenige Optionen, Feder
// Leerzustand: kleine Symbol-Komposition (1–3 Symbole, das vordere in Akzent) + Titel + Hinweis. Ein leerer Raum bekommt immer einen
LeerZustand(symbole: ["photo", "arrow.down.doc", "link"], titel: "Diese Leinwand ist noch leer", hinweis: "Zieh Dateien hierher oder drücke ⌘V.")
LeerZustand(symbole: ["magnifyingglass"], titel: "Keine Treffer", hinweis: "…", groesse: .kompakt)           // in Listen und Popovern (die Seitenleiste ohne Bereiche bleibt bewusst bei einem Satz und einem Textlink)
```

**Sperr-Frage (`SperrFrageSheet`):** kein `NSAlert.runModal` (blockiert den Hauptthread, während die Sperrdatei weiterläuft), sondern ein Sheet an der `Wurzel` mit `CheckedContinuation` in `AppModell+SyncSchutz`: die Antwort wird **genau einmal** gegeben (Knopf, Esc, zweite Frage löst die erste mit „Abbrechen“). „Abbrechen“ ist die Standardaktion (`.primaer`), „Trotzdem öffnen“ `.sekundaer` destruktiv gefärbt – die gefährliche Wahl hat nie den Fokus. Der Text sagt ehrlich, dass die Sperrdatei ein Hinweis und keine echte Sperre ist. Muss in `ueberlagerungOffen` stehen; das Hilfe-Menü ist solange deaktiviert (zwei Sheets an einer Ansicht).

**Hilfe, Kürzel und „Neu in FUNDUS 1.3“ (U9):** Hilfe und die einmalige Seite „Neu in …“ (`NeuInVersionSheet`, `Fundus/UI/NeuInVersion.swift`) bauen ihre Zeilen aus
dem gemeinsamen Baustein `InfoZeile` (`Sheets.swift`: 28-pt-Kachel in `akzentTint`, Titel, Text, optional ein Zusatz wie ein `.fundus(.sekundaer, groesse: .klein)`-Knopf
unter dem Text; ohne Zusatz ein einziges Accessibility-Element). Eine neue Version bekommt in `NeuInVersion` eine neue `seite` und neue Punkte; Sprünge in die Einstellungen
laufen über `app.einstellungenZiel` (die `.id` der Gruppe in `EinstellungenView`) und `openSettings`. Die Seite sperrt nichts: sie erscheint einmal, erst wenn eine Bibliothek
offen und kein anderes Overlay im Weg ist (`HauptAnsicht.ueberlagerungOffen`), nie in der Werkbank. Höhe: das Sheet muss in ein 900 × 600 großes Fenster passen (Selbsttest
misst es in Hell und Dunkel), darum knappe Texte (höchstens 260 Zeichen je Punkt). Feste Menükürzel stehen in `FesteKuerzel` (Tastenkuerzel.swift) und werden vom Kollisionstest
gegen die belegbaren Befehle geprüft: ein neuer fester Menübefehl gehört dort hinein.

**Gefahr-Knopf:** Der Fehlerton steht als Schrift auf seiner eigenen Tönung. Die Deckkraft der Tönung ist `FundusKnopfStil.gefahrTint(hover:gedrueckt:)`
(10 / 12 / 15 %) – darüber fällt der Kontrast unter 4.5:1, der Selbsttest „Design: Kontrast …“ rechnet mit derselben Funktion.
**Tastenkappen** (Kürzel-Übersicht, Mindestbreite 56) wechseln im Hover von `text.sekundaer` auf `text.primaer`, in der Aufnahme auf `text.aufFuellung`.
**Fokus und Tastatur:** Mit „Tastaturnavigation“ des Systems erreicht Tab alles Klickbare; Knöpfe mit eigener Form legen den Fokusring mit
`.contentShape(.focusEffect, form)` auf ihre Rundung (`IconKnopf`, `ReiterKapsel`, Kopfleisten-Kapseln, Seitenleiste, `FundusKnopfStil`), sonst zeichnet das System ein Rechteck. Felder zeichnen ihren Ring selbst (`Design.fokus`). Farbkreise (`FarbWahl`) und der Text der Schlagwort-Chips im Inspektor sind echte `Button`s (Tab erreicht sie); die Chips auf den Karten bleiben Klickflächen – sonst fräße jede Karte mehrere Tab-Stopps. Return/Esc der Sheets: `.defaultAction`/`.cancelAction`.
**Bewegung:** Ablegen und Auswahl federn (`federAnimation(value:)` an Karte, Zettel, Mappe, Bereich – **innerhalb** der Ansicht, nie um den
Modifier, der die Position setzt, sonst hinkt das Objekt dem Zeiger hinterher); Paneele, Pillen, Toast und Inspektor laufen mit `.transition`
+ `hoverAnimation(value:)` ein und aus; die Seitenleiste klappt mit Feder. Alles entfällt bei „Bewegung reduzieren“, nichts verzögert eine Eingabe.

## 3. Chrome (Kopfleiste, Dock, Seitenleiste, Kontextzeile, Mini-Karte)

Alles Schwebende ist ein `.paneel()` über der Leinwand; die Zwischenräume gehören der Leinwand und lassen Klicks durch. **Alle Maße
stehen in `enum Chrome` (`Fundus/UI/Chrome.swift`)** – Ränder (16), Kopfleiste (oben 12, Kapseln 36 hoch; `kontextAbstand` darunter ebenfalls 12 = `kopfOben`, damit die Luft um die Kopfleiste gleichmäßig ist), Dock (Knopf 34,
`dockBreite` 328), Toast (420 × 34), Export-Status (420 × höchstens 80), Seitenleiste (196, Griff 20 × 44), Mini-Karte (166 × 148; r2 verkleinert von 194 × 168, Titel in `text.sekundaer`), Inspektor (höchstens 640,
64 hoch), Suchkapsel (260; unter 1000 pt Fensterbreite nur die Lupe), Zoom-Beschriftung (feste Breite 65: Platz für „888 %“, sonst sprang die rechte Gruppe). Wer ein Paneel verschiebt oder vergrößert, ändert es dort;
`-FundusEinpassen` (`Chrome.freierBereich`) und der Selbsttest „Chrome: Paneele überlappen sich in keiner Fenstergröße“
(`Chrome.paneele`, 900×600 bis 2560×1440, Seitenleiste auf und zu, Inspektor + beide Pillen + Hinweis + Export-Status + Toast gleichzeitig)
lesen dieselben Werte. **Titelleiste (r2):** durchsichtig, ohne Haarlinie, der Fensterhintergrund trägt die Leinwandfarbe (an `Wurzel`: `.toolbarBackground(.hidden, for: .windowToolbar)` für die Durchsichtigkeit,
dazu `FensterStil` mit `titlebarSeparatorStyle = .none` und `backgroundColor = Design.leinwandNS`) – kein zweiter, fremd getönter Streifen über der schwebenden Kopfleiste, Hell wie Dunkel pixelgleich zur Leinwand
(`#F6F5F2` / `#161618`, auch in Begrüßung, Sheets und beim Zoomen). Ampelknöpfe und Titel bleiben. Chrome-Ebene **und** Leinwand beginnen an der Unterkante der
Titelleiste (kein `ignoresSafeArea` mehr an `LeinwandView`): Karten laufen nie unter dem Titeltext durch, `Chrome.freierBereich(leinwand:offen:vorhanden:)` braucht keinen Titelversatz.
**Falle:** `titlebarAppearsTransparent` allein per AppKit zu setzen hält nicht – SwiftUI setzt es bei jedem Update seines Fensters zurück (gemessen mit einem KVO-Zähler: beim Laden mehrfach, beim
Schwenken und Zoomen bei **jedem** Schritt, ≈ 60 × pro Sekunde; ein KVO-Beobachter, der es zurückstellt, kämpft dann in jedem Frame gegen SwiftUI). Mit `.toolbarBackground(.hidden, for: .windowToolbar)` verwaltet SwiftUI den Schalter selbst:
gemessen 0 Änderungen von `titlebarAppearsTransparent`, `titlebarSeparatorStyle` und `backgroundColor` in 12 s Ruhe, 150 Schwenk- und 100 Zoomschritten. Neue Fenster-Eigenschaften gehören in `FensterStil.Halter`;
ob SwiftUI eine Eigenschaft zurücksetzt, vorher mit einem KVO-Zähler messen (Schwenken/Zoomen anstoßen), nicht nach einem Screenshot urteilen.

| Ort | Baustein (Datei) | Inhalt |
|---|---|---|
| oben links | `ReiterLeiste`, `ReiterAnsicht` (`Kopfleiste.swift`) | Reiter-Kapsel: misst sich am Text (≤ 160 pt, hinten gekürzt, Tooltip = voller Name), scrollt bei Platzmangel; Doppelklick benennt um; „+“ |
| oben rechts | `DefektChip`, `SuchKapsel`, `AnsichtGruppe` | Defekt-Chip → Reparatur · Suchkapsel (öffnet ⌘K; die Kartenzahl steht als ruhiger Text mit Tooltip „n Karten auf dieser Leinwand“ und als VoiceOver-Wert, ⌘K ist die einzige Kapsel) · Zoom-Menü „NN %“ (Einpassen, 50/100/200 %, +/−, zurücksetzen) · Hell/Dunkel (Symbol und Titel folgen der **dargestellten** Erscheinung über `@Environment(\.colorScheme)`, nicht `app.istDunkel` – das wird bei „System“ nicht neu gelesen) · Gesundheit · **Mehr-Menü** |
| links | `Seitenleiste`, `SeitenleistenAbschnitt` (`Seitenleiste.swift`) | einklappbar (`@AppStorage("seitenleisteOffen")`), eingeklappt nur ein Griff; **enum + switch** für weitere Abschnitte (seit U1 drei: Bereiche · Sammlungen · Aktivität, Umschalter oben in der Seitenleiste, gemerkt in `@AppStorage("seitenleisteAbschnitt")`, ⌘1/⌘2/⌘3, Menü „Ansicht“); „Bereiche“ gibt es immer – ohne Bereiche zeigt er nur einen Satz und den Textlink „Bereich anlegen“ (die Leinwand trägt den eigentlichen Leerzustand; `hatInhalt` ist dort `true`) |
| Mitte oben | `kontextZeile` in `HauptAnsicht`: `SymbolfilterPille`, `FilterPille`, `InspektorLeiste` | Pillen und Inspektor, mittig im Fenster (reicht der Platz neben der Seitenleiste nicht, rückt die Zeile **stetig** nach rechts: `Chrome.kontextRechts` = `min(links, max(rand, b − Inspektorbreite − links))`, kein Sprung beim Verkleinern) |
| Mitte oben, erste Zeile | `SyncBanner` (`SyncSchutzAnsichten.swift`) | Hinweis des Sync-Schutzes (Konfliktkopie, ersetzte Datei, Nebendateien, nicht sauber beendet, Vorab-Sicherung): ein Paneel, `Chrome.bannerHoehe` (48 pt, in `Chrome.kontextHoehe` budgetiert) × `inspektorBreite`, Symbol nach Schwere (Statusfarben), Titel + **eine** Textzeile (Tooltip und `SyncDetailsSheet` zeigen den ganzen Text – nie kürzen, nur anzeigen kürzen), `+N` für weitere, „Details“, „Im Finder zeigen“, Ausblenden (pro Text, nichts wird gelöscht). Erscheint nie leer; Ausblenden und neues Auftreten laufen über `SyncAnzeige.Meldung.schluessel`; die Ansage geht per `AccessibilityNotification.Announcement` |
| unten mittig | `WerkzeugDock` (`Dock.swift`) | Textfeld · Zettel · Link · Mappe · Bereich │ Verbinden │ Widerrufen · Wiederholen; Aktionen, Tooltips und Kürzel aus `Werkzeugbefehl`/`Tastenkuerzel`. **`dicht: true`** wie die Kopfleiste: Karten dahinter scheinen nicht als Geisterbild durch die Werkzeuge (nachbessern r2; unter Glas nicht fotografierbar, nur der Material-Pfad ist geprüft) |
| über dem Dock | `ExportToast`, `HTMLExportToast`, `VerbindenHinweis` | Toast verschwindet nach 2,8 s (die Aufgabe räumt bei Abbruch nichts ab: eine neue Meldung wird nie von der alten gelöscht); der Hinweis steht, solange „Verbinden“ läuft; `HTMLExportToast` (Stand des HTML-Exports, bis 80 pt hoch = `Chrome.exportStatusHoehe`) bleibt, bis man ihn schließt, und steht zwischen Hinweis und Dock-Toast |
| unten rechts | `MiniKarte` | feste Größe, ein-/ausblendbar (`app.zeigeMiniKarte`); **ohne Objekte auf der Leinwand gar nicht da** (sie zeigte nur ihr eigenes Sichtfenster in einem leeren Feld). Der Ausblenden-Knopf trägt `arrow.down.right.and.arrow.up.left` |
| Mitte | `Schnellsuche` | Scrim (`Design.scrim`), Abschnitte mit Kopf („Karten“ + Zähler), die markierte Zeile als **eingerückte runde Fläche** (8 pt vom Rand, `radius.control`, `akzentTint`; die Schrift bleibt auf 16 pt wie die Abschnittsköpfe), Fuß mit Hinweisen und „Auf Leinwand filtern“ |

**Mehr-Menü** (nach Gruppen mit Trennern; neue Einträge in die passende Gruppe): Export (Als Bild, Als PDF, Drucken) · Teilen
(Paket exportieren, Auswahl als Paket) · Ansicht (Andocken & Ausrichten) · Hilfe (Anleitung, Tastaturbefehle, Datenbank-Ordner
wechseln). „Als HTML-Paket exportieren (zum Weitergeben) …“ steht unter Teilen (auch unter Datei → Exportieren → „Als HTML-Paket …“); später passt „Präsentation starten“ unter Ansicht.
Menüeinträge tragen **nie** `.keyboardShortcut` – die Kürzel gehören den `CommandMenus` der App.

**Inspektor:** `InspektorRahmen` (privat) schmiegt das Paneel an den Inhalt (≤ `Chrome.inspektorBreite`); jede Gruppe ist ein
`InspektorGruppe(titel:) { … }` (Mikro-Kopf + Steuerelemente, mindestens 28 pt hoch), zwischen den Gruppen `Trenner(.vertical,
laenge: 28)`. „Vorschläge“, „Beschreibung“, „Versionen“ hängen sich als weitere Gruppe in die Leisten (`karteLeiste`, `notizLeiste`,
`ordnerLeiste`, `OrdnenLeiste`) ein.

**Inspektor, zweite Zeile (U3, `InspektorVorschlaege.swift`):** Datei-Karten haben – nur wenn eine Stufe der Tag-Vorschläge an ist und es etwas zu zeigen gibt – eine zweite Zeile im SELBEN Paneel
(`InspektorRahmen(unten:)`, Linie als `.overlay` – ein eigener Trenner nähme die ganze angebotene Breite und dehnte das Paneel auf 640): links **Vorschläge** (Kapseln mit „+“ zum Übernehmen und „×“ zum dauerhaft
Verwerfen, Quelle als dezentes Symbol, ein Farbvorschlag trägt einen Punkt, der die Objektfarbe setzt; „Alle übernehmen“, ab 6 mit Rückfrage `app.alleVorschlaegeFrage` – ein Eintrag in `ueberlagerungOffen`),
rechts **Beschreibung** (zwei Zeilen, bei KI die Chip-Kennzeichnung „KI-generiert – bitte prüfen“, Knopf „Als Kommentar übernehmen“ / „Kommentar ersetzen“ / „Kommentar entfernen“). Beide Gruppen sind 290 pt breit
(`VorschlagsZeile.gruppenBreite`; zwei + Trenner + Ränder bleiben unter `Chrome.inspektorBreite`), die Zeile ist `Chrome.vorschlagsZeile` (68 pt; gemessen 66,5) hoch und steht im Budget von `Chrome.kontextHoehe`. Ein KI-Text erscheint
nie auf der Leinwand: Der Kartenfuß zeigt (zwei Zeilen, `text.sekundaer`) nur den **Kommentar** der Karte – also einen Text, den der Nutzer selbst gesetzt oder aus der Beschreibung übernommen hat.
Die Zeile lädt Vorschläge und Beschreibung selbst (`.task(id:)` über Karte, Schlagworte, Name, `IntelligenzModell.tagsStand` und Schalter) und zeigt erst etwas, wenn die Daten zur gewählten Karte gehören.

**Chrome ausblenden (Präsentation):** `app.chromeSichtbar = false` blendet Kopfleiste, Seitenleiste, Kontextzeile, Dock, Toast und
Mini-Karte aus (die Leinwand und die Schnellsuche bleiben).

**Löschen ohne Widerrufen braucht eine Rückfrage** (Alert, steht in `ueberlagerungOffen`): Sammlung (`sammlungLoeschKandidat`) und Leinwand (`leinwandLoeschKandidat`, Kontextmenü „Leinwand löschen …“; der Widerrufen-Stapel gilt nur für die offene Leinwand). Jede neue Aktion, die Inhalt entfernt, ist entweder ein Widerrufen-Schritt (`merke()` vor der Änderung, `gebuendelt` für mehrere Teile) oder hat eine solche Rückfrage – Übersicht und Begründungen in `docs/UNDO-AUDIT.md`. **⌘Z/⇧⌘Z** gehen an das Textfeld, solange der Cursor in einem steht (`FundusApp.textBearbeitung`), sonst an die Leinwand.

**Tastenmonitor** (`installiereTastenWacht`): **Leinwand-Tasten** – Leertaste (Schwenken, Quick Look), Rücktaste (Auswahl löschen), ⌘V (Zwischenablage), Esc im Verbinden-Modus – gelten nur im Kontext `kontextLeinwand` = Ereignis gehört zum Leinwand-Fenster **und** kein Overlay offen (`ueberlagerungOffen`: Schnellsuche, Hilfe, Kürzel, Gesundheit, Reparatur, Link-Sheet, Haftung) **und** kein Textfeld im Fokus. Sonst gehen sie unverändert an das Fenster/Overlay durch (vorher löste die Leertaste im Sheet das Schwenken aus, die Rücktaste die Löschfrage der Auswahl dahinter). **Loslassen der Leertaste setzt `spaceAktiv`/`spaceGezogen` immer zurück**, auch außerhalb des Leinwand-Kontexts – sonst bliebe der Schwenk-Modus hängen. Das Quick-Look-Panel (Leertaste auf einer Datei) zählt weiter zum Leinwand-Fenster.
Einstellungen löste die Rücktaste sonst die Löschfrage der Auswahl dahinter aus. Das Quick-Look-Panel (Leertaste auf einer Datei) zählt weiter zum Leinwand-Fenster – dort galten beide Tasten schon immer.
Leertaste (Schwenken/Quick Look) und die Kürzel-Aufnahme bleiben bewusst ganz ohne diese Prüfung (das Quick-Look-Panel ist dann Key-Fenster).

**Zwei-Finger-Wischen:** Der Scroll-Monitor in `HauptAnsicht` schwenkt nur, wenn das Ereignis zum Leinwand-Fenster gehört, kein Sheet
und keine Schnellsuche offen ist, kein Textfeld den Fokus hat und **kein Paneel unter dem Zeiger liegt**. Das Paneel meldet sich über
`.chromeFlaeche("name")` (Hover-Register `ChromeHover`) – neue Paneele bekommen diesen Modifier, sonst schwenkt die Leinwand darunter.

**Messen statt raten:** `view.misst($groesse)` schreibt die Größe in einen `@State`. Damit hält sich der Reiterstreifen an den
Inhalt (`ScrollView` allein wäre gierig) und die Schlagwort-Reihe im Inspektor; `Chrome.kopfMasse` verteilt die Kopfleistenbreite.

**Sammlungen, Aktivität, Versionen (U1, `Fundus/UI/Sammlungen/`).** Dieselben Tokens und Bausteine, nichts Eigenes: Liste = Symbol, Name, Zähler als schlichter Text
(`schrift.zahl`, Tooltip = voller Name; eine Zähler-Kapsel kostete im 196-pt-Panel zu viel Name); Ergebniszeile = Miniatur 28 pt (`Chrome.miniaturKante`),
Name, „Leinwand · Art“ (`Chrome.kartenZeileHoehe` 38). Lange Listen (Ergebnisse, Zeitleiste) sind direkt `ScrollView`+`LazyVStack` – `ViewThatFits`
misst alle Kinder. **Hervorhebung** ist reine Darstellung (`app.hervorhebung`, gedimmt über `passt`, Mappen bleiben stehen, Esc beendet); ihre Pille teilt sich den Platz
der Filter-Pille (`Chrome.kontextHoehe` budgetiert genau zwei Pillen plus Inspektor – darum schließen sich Textfilter und Hervorhebung gegenseitig aus). Inspektor-Gruppe
„Versionen“: Chips mit `.fixedSize()` (sonst werden sie zu „…“ gequetscht), aktuelle Fassung `.akzent`, höchstens 5 + „+n“, Knopf „Ältere Versionen auswählen“ markiert nur.
Karten-Symbol „neuere Version“ (`NeuereVersionAbzeichen`, im Statusplatz der Karte, schwarz 0.75 mit `text.aufFuellung` wie das Typ-Abzeichen) nur bei sicherer Reihenfolge.
Graue Zeilen im Regel-Editor: „Ziel nicht mehr vorhanden“ (`~geloescht`) bzw. „Von einer neueren Version“ – Regel bleibt beim Sichern unverändert.

**Intelligenz & Datenschutz, Bedeutungssuche (U2, `EinstellungenIntelligenz.swift`, `AppModell+Bedeutung.swift`).** Einstellungsgruppe nach „Indizierung“, vor „Sicherung“: `IntelligenzAbschnitt` = ein `EinstellungsAbschnitt`, darin je
Funktion ein `IntelligenzFunktion`-Block (Schalter mit Erklärtext, drei Fakten-Zeilen mit Symbol, optionaler Warnhinweis, dann Status und Aktionen). Weitere Funktionen =
weiterer Block + `EinstellungsTrenner()` (U3: drei getrennte Schalter „Schlagwort-Vorschläge aus Text“, „Motive und Farben in Bildern erkennen“, „KI-Kurzbeschreibung (Apple Intelligence)“ – der letzte mit `sperre` = Klartext-Grund aus `TagKI.zustand`; je Stufe eine Statuszeile mit Balken, am Ende „Neu berechnen“ und „Alle Vorschläge löschen“), ihr Zustand in `IntelligenzModell` (eigenes `ObservableObject`, nicht `AppModell`: die Pflege meldet minutenlang mehrmals je Sekunde, das darf die Leinwand nicht neu zeichnen).
Hinweis „Sprachmodell nicht installiert“: Warnfarbe auf eigener Tönung, Symbol + Text, nie nur Farbe; der Schalter ist dann nur beim EINschalten gesperrt (ein bereits eingeschalteter lässt sich ausschalten).
Fortschritt: Text „n von m Karten erfasst“ (`monospacedDigit`) und ein dünner Balken (`akzentFuellung`), nur solange nicht alles erfasst ist. Schnellsuche: dritter Abschnitt „Ähnliche Bedeutung“ (bis zu 8, rangbasiert, **keine Prozentwerte**,
`.help` am Kopf), nur bei eingeschalteter Funktion und vorhandenem Modell; Fußzeilen-Hinweis, solange Modell fehlt oder die Erfassung läuft. Der Leinwand-Filter (`Ablage.suche`) kennt die Bedeutung nicht.

**Spotlight & Kurzbefehle (U7, `EinstellungenSpotlight.swift`).** Einstellungsgruppe zwischen „Intelligenz & Datenschutz“ und „Sicherung“: `SpotlightAbschnitt` = ein `EinstellungsAbschnitt` aus zwei `IntelligenzFunktion`-Blöcken (Spotlight, Kurzbefehle und Siri) mit Unterschalter „Vorschaubild einbeziehen“ (nur bei eingeschaltetem Spotlight) und dem Aufräum-Knopf „Alle FUNDUS-Einträge aus Spotlight entfernen“ (destruktiver Text-Knopf, `.help` nennt die Wirkung). `IntelligenzFunktion` und `IntelligenzStatus` sind der allgemeine Baustein für „Schalter + Erklärtext + Fakten + Status“ (nicht mehr `private`). Die Texte stehen gesammelt in `SpotlightTexte` (der Selbsttest prüft, dass sie nennen, was übergeben wird – Titel, Schlagworte, Kurzbeschreibung –, was nie – Volltext, Dateipfade –, die Sichtbarkeit im ganzen System samt Sperrbildschirm und den Netz-Hinweis der Link-Aktion). Beide Schalter sind AUS, wirken je geöffneter Bibliothek und werden nur über die Fassade (`SpotlightDienst.setze…`) umgeschaltet; ohne geöffnete Bibliothek ist die Gruppe gesperrt (`.disabled(!app.bereit)`). Statuszeile: „Aus – es wird nichts an Spotlight übergeben.“ / „Wird aufgebaut …“ / „n Einträge indexiert.“.

**Debug:** `-FundusSeitenleiste an|aus|bereiche|sammlungen|aktivitaet`, `-FundusSemantik YES|NO|ohneModell|ohneModellAn`, `-FundusEinstellungen intelligenz|spotlight|kurzbefehle`, `-FundusSpotlight an|vorschau|kurzbefehle`, `-FundusSammlung`, `-FundusAktivitaet`, `-FundusHervorheben`, `-FundusSammlungEditor`, `-FundusVersionenAuswahl`, `-FundusMarkierung Bereich`, `-FundusVerbinden YES`, `-FundusMeldung Text`,
`-FundusSymbolfilter name`, `-FundusFilter Text` (siehe `LIESMICH.md`) stellen jeden Zustand des Chromes her.

## 3a. Objekte auf der Leinwand (`Fundus/Leinwand/`)

**Präsentationsregel:** Was nur dem Arbeiten dient (Status-Abzeichen, gelber Markierungspunkt, Symbol-Abzeichen von Karten und Notizen), steht in `LeinwandView`/`KarteAnsicht` hinter `intern = app.praesentation == nil`: im Vollbild und im Export sieht man Inhalt, keine Werkzeug-Hinweise. Wer ein neues Abzeichen anlegt, entscheidet das dort mit.

**HTML-Betrachter (`Fundus/Speicher/viewer-template.html`):** Die Linienrechnung `geometrie()` spiegelt `LinienGeometrie.zwischen` (Kantenanbindung, Achse nach größerer Lücke); der Selbsttest „Betrachter: Verbindungsgeometrie …“ führt die echte JavaScript-Funktion aus und vergleicht – wer eine Seite ändert, ändert beide. Ebenen: Bereichstitel `z-index 1` (über den Linien, unter den Karten), Karten und Notizen `i + 2`, Beschriftungskapseln 100000. Sehr kurze Linien zeigen statt der Kapsel einen Punkt (`.punkt`). Farben nur aus den Variablen (`--akzent-tint`, `--o1` …), keine festen Werte.

**Sichtbereichsregel (Leistung):** Jedes neue Leinwandobjekt läuft durch den Sichtbereichsfilter in `LeinwandView.body` (`Sichtbereich.ausschnitt` / `.beruehrt`,
reine Rechnung in `Fundus/Logik/Leinwand/Sichtbereich.swift`, Rand = halbe Fenstergröße je Seite): nur Objekte nahe am Fenster werden als Ansichten erzeugt, **markierte Objekte sind ausgenommen**
(sonst verschwände ein Griff beim Schwenken). Verbindungen, Mini-Karte und Export zeichnen alles. Gemessen mit 300 Karten (Debug mit -O, ein Lauf, ohne Bedienungshilfen-Client; Hauptschleife, Median je Runde): Schwenken 150 statt 465 ms, Zoom-Folge 147 statt 336 ms, Auswahl wechseln 65 statt 126 ms; Mehrfach-Ziehen bei „alles markiert“ bleibt wegen der Ausnahme für Markiertes zäh (Schleife p95 2,6 s statt 23 s). Wer die Ausnahme verengt (nur das gezogene Objekt), muss neu messen. Wer Zustand in `AppModell` veröffentlicht, rechnet weiterhin jede **sichtbare** Karte neu: lieber lokaler `@State`.

**Präsentation zeigt nur Außenwirkung:** `KarteAnsicht.intern` ist in der Präsentation `false` und blendet Kommentar, Schlagworte, Dateigröße, „Datei fehlt“, Typ-Badge und Versions-Abzeichen aus (gilt für jede neue Karten-Zusatzzeile).

Karten, Mappen, Bereiche, Zettel und Verbindungen benutzen nur Tokens (`Design.…`), nie `.white`/`.black`/`neon*`. Hover ist lokaler
`@State` je Karte (jede Karte hängt an `app`; was in `AppModell` veröffentlicht wird, rechnet alle Karten neu). Kein Material und kein
Blur pro Karte, keine Schatten-Kaskaden: Karten tragen `Schatten.ruhend`, beim Hover/Auswahl `.angehoben(…)` (Schatten + Scale ≤ 1.01).

| Objekt | Baustein (Datei) | Aufbau |
|---|---|---|
| Datei-Karte | `KarteAnsicht` (`LeinwandView.swift`) | Vorschau oben auf der **Matte** (`VorschauMatte`: `Design.vorschauGrundDeckend` für deckende Bilder, `Design.vorschauGrund` für Bilder mit durchsichtigen Stellen; die Probe misst die Bildpunkte einer 32 × 32-Miniatur im Hintergrund – QuickLook liefert fast immer RGBA, auch für undurchsichtige Seiten, darum entscheidet nicht der Kanal –, bis sie fertig ist gilt „deckend“; Ergebnis je Datei und Änderungsdatum gemerkt; der Export zeichnet hell, dort sind beide Töne gleich), **Overlay-Slot** `statusSlot`: heute `TypBadge` oben links mit festem Rand 8 – 75 % Schwarz, Padding 6/2, damit der Titel des Vorschaubilds nicht durchscheint –, das **Statussymbol** (`SymbolAbzeichen`, 22 pt) sitzt um (−13, −13) versetzt auf der Ecke und berührt das Badge nie; später weitere Statussymbole), darunter Fußzeile: Name (13, medium, 2 Zeilen; Umbruchstellen als Zero-Width-Space hinter „_“ und „-“, damit „Foto_|Schaufenster.jpg“ umbricht statt mitten in der Endung), Meta (11, sekundär; bei Finder-Ordnern „n Objekte · Finder-Ordner“, auf schmalen Karten die kurze Fassung „n Objekte“ statt eines Umbruchs), Tags als `TagChips` (bis 3 + „+N“; reicht die Breite nicht, zeigt die Reihe 2, dann 1 Chip – nie einen auf zwei Buchstaben gekürzten). Objektfarbe nur als Punkt vor dem Namen. In der Fußzeile ist Platz für eine zweite Kurzzeile (Kurzbeschreibung) vorgesehen, heute nicht angezeigt (Kommentar im Code) |
| Hover | `schnellleiste` in `KarteAnsicht`, Maße `Schnellleiste.mass` | Material-Kapsel oben rechts: Öffnen · Im Finder zeigen · Vorschau (Quick Look) · Tag (springt ins Schlagwortfeld des Inspektors über `app.fokusSchlagwort`) · Ziehgriff „In Finder ziehen“ (`ZiehGriff`). Defekte Karten zeigen nur „Tag“. Gegenskaliert (`1/zoom`, bis Zoom ⅓ in Bildschirmgröße) **und nie breiter als die Karte** (Kartenbreite − 8 links − 24 rechts, dort bleibt der Eck-Griff frei; die Zahlen stehen in `Schnellleiste.rand…`, View und Rechnung lesen dieselben): Reicht die Breite nicht, fallen zuerst „Im Finder zeigen“ und „Vorschau“ weg (beides bleibt im Kontextmenü bzw. auf der Leertaste), erst danach wird die Leiste kleiner |
| Auswahl | `KarteAnsicht`, `OrdnerAnsicht`, `NotizAnsicht` | 2-pt-Akzentring + weicher Glow, Griffe (`EckGriffe`) nur bei Einzelauswahl. Die Griffe messen 10 pt sichtbar / 22 pt greifbar **auf dem Bildschirm**: Kante, Rand und Ring werden mit `min(1/zoom, 3)` skaliert (sie liegen im skalierten Container; das Ziehen rechnet weiter `translation / zoom`). Sie sitzen auf der gerundeten Ecke und lassen Tags, erste Buchstaben und das Typ-Badge frei; unter 100 % Zoom rücken sie stetig (bis 50 %) um bis zu 5 pt weiter hinaus (`EckGriffe.versatz` 7 → 12), weil der Inhalt der kleiner gezeichneten Karte sonst unter ihnen liegt. Mit Statussymbol fehlt der Griff oben links (das Symbol sitzt dort) |
| Defekt | `KarteAnsicht` | gedimmte, entsättigte Vorschau, `Chip(„Datei fehlt“, .warnung)`, Kontur in `status.warnung` 65 % – kein knalliges Rot |
| Mappe | `OrdnerAnsicht`, `OrdnerKapsel` | ausgeklappt: Rahmen in Mappenfarbe (6 %), Kopfband mit Pfeil, Ordner-Zeichen **oder** – wenn gewählt – dem Symbol an dessen Stelle (nie beides), Titel (einzeilig, hinten gekürzt, Tooltip = voller Name), Zähler-Chip; der Pfeil trifft auf dem Bildschirm immer eine 14 × 20-Fläche (die Greiffläche wächst mit `min(1/zoom, 3)` mit); eingeklappt: **schmale Kapsel** (Breite aus `OrdnerKapsel.breite`, 36 hoch in einem 46 hohen Rahmen). `AppModell.rechteck(.ordner)` rechnet mit denselben Maßen, damit Verbindungen an der sichtbaren Kante andocken |
| Bereich | `RahmenAnsicht`, `BereichsFlaeche`, `BereichsTitel` | Fläche 4,5 % in Bereichsfarbe, gestrichelter Rahmen mit Alpha 0,3, Titel als Kapsel oben links; Griffe nur 30 % sichtbar, bis man sie berührt. Dieselben Bausteine zeichnen den Export |
| Zettel | `NotizAnsicht`, `ZettelForm` | Pastell (`Design.pastell`), Tinte `Design.zettelTinte`, `Schatten.zettel`, Eselsohr unten rechts. Freier Text: rahmenlos, Fläche + Akzentring nur bei Auswahl/Bearbeiten, Farbe aus `Design.notizTextFarbe`. **Text und Blatt:** `NotizInhalt` zeichnet jede Zeile in natürlicher Höhe (`fixedSize` vertikal – vorher drückte der Blatt-Platz die Zeilen zusammen: „…“ und Überlauf), das Blatt **schneidet** den Text an seiner Form ab (`clipShape(blattForm)`) statt ihn auf die Leinwand hängen zu lassen. Beim **Beenden des Bearbeitens wächst** die Höhe auf den Bedarf des Textes (`AppModell.wachseNotiz`, nie schrumpfen, höchstens bis 600 pt, kein eigener Undo-Schritt, Mappen-Zuordnung bleibt; gemessen mit derselben Ansicht in einem `NSHostingView`). Mindestmaße je Stil (`AppModell.notizMinimum`: H1 240 × 70, H2 200 × 54, H3 180 × 46) gelten für den Stilwechsel **und** als Untergrenze der Eck-Griffe |
| Verbindung | `VerbindungsZeichnung`, `VerbindungenCanvas`, `VerbindungPunkt`, `VerbindungsBeschriftung` (`Verbindungen.swift`) | neutrale Linie (`Design.linie`, 1,5 pt), bei Hover/Auswahl der Enden Akzent 2 pt; Pfeilspitze sauber am Rand (Linie endet an der Pfeilbasis, Spitze 0,5 pt vor dem Rand, ausgerichtet an der Sehne); Beschriftung als Material-Kapsel genau in der Linienmitte – **außer die Linie ist auf dem Bildschirm zu kurz** (Luftlinie < geschätzte Kapselbreite + 2 Pfeillängen + 4 pt): dann bleibt nur der Punkt (Tooltip nennt den Text), die Kapsel samt Werkzeugen erscheint beim Überfahren. Der Export zeigt die Kapsel immer |
| Andock-Linien | `HilfslinienCanvas` | `Design.akzent` 90 %, gestrichelt |
| Export | `ExportLeinwand`, `LeinwandExport` | dieselben Karten, Mappen, Zettel, Bereiche und Verbindungen ohne Griffe und Hover; Standard **hell** (lesbar auf Papier), `schema:` löst alle dynamischen Farben im gewählten Erscheinungsbild auf; Beschriftungen deckend (ImageRenderer kennt kein Material) |

**Symbol-Abzeichen** (`SymbolAbzeichen`, `Symbolkatalog.swift`): wählt die Glyphenfarbe selbst (Weiß oder Tinte, je nach Kontrast zur
aufgelösten Füllung, `SymbolAbzeichen.glyphenfarbe(auf:schema:)`); auf Karten mit Ring und leichtem Schatten, `flach: true` für Kopfzeilen.

**Falle PDF-Export:** Der PDF-Zeichner von `ImageRenderer` stellt Verläufe mit durchsichtigen Stützstellen (`.clear`, `.opacity(…)`) **schwarz** dar,
das PNG nicht. Verläufe nur mit deckenden Stützstellen bauen (`Design.pastell(_, tiefe:)` für Papier und Eselsohr). Der Objekte-Selbsttest
vergleicht das gerasterte PDF mit dem Bild und schlägt dabei an.

**Falle Verbindungs-Beschriftung:** `offset` vor `overlay` setzt die Beschriftung in den Ursprung – immer `Color.clear.frame(width: 0,
height: 0).overlay { … }.offset(mitte)`. **Falle Geometrie:** `AppModell.linienGeometrie` verbindet übereinanderliegende Objekte über
Ober-/Unterkante (senkrechte Kontrollpunkte), seitlich liegende über die Seitenkanten; die Spitze trifft immer rechtwinklig.

**HTML-Paket** (`Fundus/UI/HTMLExportPanel.swift`, Zustand `AppModell+HTMLExport.swift`, Rechenhilfen `Fundus/Logik/HTMLExportPlan.swift`, Logik `Fundus/Speicher/HTMLExport*.swift`):
Sheet `HTMLExportPanel` (`SheetRahmen`, 540 pt, Inhalt scrollbar und so hoch, wie das Fenster erlaubt: `SheetHoehe.inhalt(fenster:hoechstens:)` = Fensterhöhe − 230, mindestens 260, höchstens 560 (HTML-Panel 720) – bei 900×600 passt das Sheet, bei 1440×900 liegt kaum etwas unter dem Falz; dasselbe gilt für „Neu in FUNDUS 1.3“; `SheetRahmen` setzt außerdem `.tint(Design.akzentFuellung)`, damit Schalter im Sheet Indigo sind, nicht Systemblau) mit der Reihenfolge Umfang (`SegmentSchalter`, Auswahl
nur mit Auswahl, „Alle Leinwände“ nur bei mehreren) → Zielordner → Optionen (`EinstellungsZeile` + Schalter) → „Gut zu wissen“ (`insetFlaeche`, Fakten mit Symbol).
Der wichtigste Satz („Gib den Ordner als Ganzes weiter“) steht im Untertitel, weil der Rest scrollt. Entscheidungen: **Kommentare beginnen bei jedem Öffnen AUS** (frischer
`@State`, nie gemerkt; `app.oeffneHTMLExport()` setzt den Entwurf zurück), nichts wird in UserDefaults gespeichert (nur der Zielordner der Sitzung), vom Zielordner steht nur der
letzte Pfadbestandteil im Panel (voller Pfad im Tooltip: hält Kontonamen aus Aufnahmen). Zielprüfung live (`HTMLExportPlan.pruefeZiel`: fehlt/kein Ordner/nicht beschreibbar
→ `status.fehler`-Zeile und „Exportieren“ gesperrt; zu wenig Platz → `status.warnung`). Das Sheet steht in `HauptAnsicht.ueberlagerungOffen` (`zeigeHTMLPanel`). Der Export läuft
als `Task` im Hintergrund; **Finder und Browser öffnen nur die Knöpfe im Toast** (nie der Export selbst). `HTMLExportToast` hat drei Formen: läuft (Spinner, „Abbrechen“), fertig
(zwei Zeilen: Titel, Zusammenfassung, ✕; darunter „Im Finder zeigen“, „Im Browser öffnen“, bei Warnungen „n Hinweise“ als Popover) und Fehler (Grund auf Deutsch, „Erneut
versuchen“); er sagt jeden Zustandswechsel per `AccessibilityNotification.Announcement` an. Farben: `Color.hexPaar` löst dynamische Farben im Hellen und im Dunklen getrennt auf
(auf dem Hauptthread, vor dem Export) – nie hell = dunkel. Aufnahmen: `-FundusHTMLExportPanel …`, `-FundusHTMLExportZustand …`, `-FundusHTMLExport Ordner` (Werkzeuge/LIESMICH.md).

**Präsentation** (`Fundus/UI/PraesentationEbene.swift`, Zustand `AppModell+Praesentation.swift`, Logik `Fundus/Logik/Praesentation/`):
Start über Ansicht → „Präsentation starten“ (⌘⌥P; ab gewähltem Bereich ⇧⌘⌥P, auch im Kontextmenü eines Bereichs und der Seitenleiste) und das
Mehr-Menü. Das Chrome verschwindet über **einen** Schalter (`chromeSichtbar = false`, nicht gespeichert); die Ebene darüber ist eine durchsichtige
Klickfläche (Klick = weiter) mit der Fortschrittskapsel „3 / 12 · Titel“ unten (`.paneel(in: Capsule(), dicht: true)`, `Design.schrift.zahl`, blendet
nach 2 s samt Mauszeiger aus, kehrt mit der Mausbewegung zurück) und der Tastenübersicht „?“ (`Design.scrim` + `.paneel(radius: Design.radius.sheet)`,
Tastenkappen wie `Tastenkappe`). **Einzige feste Farbe: `Color.black` für „Bild schwarz“ (B)** – es muss in Hell wie Dunkel gleich schwarz sein. Auf der
Folie stehen weder Titelchip noch Eck-Griffe der Bereiche (die „ruhigen“ Griffe säßen sonst in jeder Ecke); Auswahl, Markierung, aktiver Bereich und
Filter sind neutral (sonst Auswahlring, 2-pt-Kontur, gedimmte Karten) und kommen mit Esc exakt zurück. Entscheidungen: natives Vollbild
(`toggleFullScreen` – das System kümmert sich um Space, Bildschirm des Fensters, Menüleiste und Dock), Verlassen von Hand (⌃⌘F, grüner Knopf) beendet
die Präsentation; Schwenken, ⌘+Scroll und Pinch sind **gesperrt** statt zurückzufedern (sie würden die Kamera der Leinwand speichern – die
Fahrt zwischen Folien schreibt nur `zoom`/`schwenk`, nie `sichereKamera()`); alle Menübefehle außer „Präsentation“ sind gesperrt (die Menüleiste
blendet im Vollbild ein, und ein Widerrufen könnte einen Bereich löschen); ⌘W beendet die Präsentation statt das Fenster zu schließen; Fokusverlust
lässt sie weiterlaufen; „Bewegung reduzieren“ = harter Schnitt; Ruhezustand verhindert `ProcessInfo.beginActivity` (zwei Einträge in
`pmset -g assertions`, am Ende freigegeben). Auf der Folie `accessibilityLabel` an der Klickfläche und eine VoiceOver-Ansage je Folie. Menüleiste und Dock blendet das System im Vollbild selbst
aus (Darstellung „automatisch ausblenden“, sie erscheinen am Bildschirmrand); `NSApp.presentationOptions` von Hand zu setzen blieb ohne Wirkung und
entfiel. Einziger Debug-Lesezugriff außerhalb von `AppModell`: `Entwicklung.praesentationAnzeigeFest` in `PraesentationEbene` (`#if DEBUG`, hält die
Anzeige für Aufnahmen fest).

## 4. Raster der Leinwand

`RasterStil` (`punkte` · `linien` · `aus`), gespeichert unter `@AppStorage("rasterStil")`, wählbar in Einstellungen →
Darstellung. `RasterHintergrund(zoom:schwenk:)` liest die Einstellung, `RasterZeichnung(stil:zoom:schwenk:)` zeichnet ohne sie
(Vorschau/Katalog). Farbe `Design.raster`; Raster blendet unter einer Rasterweite von 7 (Punkte) bzw. 14 pt (Linien) aus.
Debug: `-FundusRaster punkte|linien|aus`.

## 5. Do / Don't

**Do**
- Semantische Tokens statt Werte: `Design.text.primaer`, `Design.flaeche`, `Design.akzent`, `Design.radius.karte`.
- Jedes Klickbare reagiert auf Hover (`IconKnopf`, `ReiterKapsel`, Karten über `.angehoben(…)`), hat `.help` (Name + Kürzel) und
  `accessibilityLabel`.
- Animationen über `hoverAnimation`/`federAnimation` (respektieren „Bewegung reduzieren“).
- Meldungen, die von selbst verschwinden (Toast, Hinweis beim Verbinden), sagen sich zusätzlich per `AccessibilityNotification.Announcement(…).post()` an – sonst verpasst VoiceOver sie.
- Zahlen mit `Design.schrift.zahl` bzw. `monospacedDigit()`.
- Neue Farbpaare erst im Katalog ansehen und in `SelbsttestsDesignKontrast.swift` aufnehmen (Kontrast wird gerechnet).
- Tiefe durch Fläche, 1-pt-Kontur und zweilagigen Schatten; Akzent sparsam (Auswahl, Fokus, primäre Aktion).
- Sheets auf `SheetRahmen`, Knöpfe `.buttonStyle(.fundus(…))`, Felder `FundusTextFeld`; leere Räume bekommen einen `LeerZustand`.
- Abstände aus `Design.abstand` (4-pt-Raster), Radien aus `Design.radius`. Ausnahmen mit Grund: das Innenleben der Karten (Notiz-/Link-/Dateikarte,
  `LeinwandView.swift`) und Mikro-Abzeichen (`TypBadge`, Mini-Karte) haben eigene Maße, damit Text- und Umbruchverhalten von Canvas und Export gleich bleiben.
- Neues schwebendes Paneel: Maße in `Chrome`, `.paneel(…, dicht: true)` bei Text, `.chromeFlaeche("name")` anhängen und den Selbsttest
  „Chrome: Paneele überlappen sich …“ (`Chrome.paneele`) um das Rechteck ergänzen.

**Don't**
- Kein `.white`, `.black`, `Color(red:…)` oder `Color(hex:)` im Chrome – schon gar nicht `.white` auf Material.
- Kein `app.istDunkel` oder `dunkel:`-Parameter für Farben.
- Kein Verlauf auf Standard-Knöpfen (`Design.marke` nur für Logo/Onboarding/Indikator).
- Kein Material/Blur pro Karte, keine verschachtelten Schatten-Kaskaden, `drawingGroup` nur nach Messung.
- `text.tertiaer` nie für Fließtext; Objektfarben nie umsortieren; Hex-Werte der Palette nie von Hand in Daten schreiben.
- Hover von Karten bleibt lokaler `@State` (nie in `app` veröffentlichen) und hebt über `.angehoben(…)` an – keine eigenen `.shadow`-Kaskaden.
- Kein `.keyboardShortcut` an Dock- oder Menüknöpfen der Kopfleiste (doppelte Belegung mit den `CommandMenus`); keine magischen
  Offsets in Ansichten – Maße gehören in `Chrome`.

## 6. Migration (alt → neu)

| Alt | Neu |
|---|---|
| `.white`, `.white.opacity(0.x)` auf Paneel | `Design.text.primaer` / `Design.text.sekundaer` |
| `Design.paneel` als Hintergrund | `.paneel()` bzw. `.paneel(in: Capsule())` |
| `Design.paneelInhalt` | `Design.text.sekundaer` |
| `Design.neonCyan`, `Design.neonViolett` | `Design.akzent` (Text, Symbol, Ring) oder `Design.akzentFuellung` (Fläche unter weißer Schrift) |
| `Design.neonFuchsia` | `Design.status.fehler` (Fehler/Defekt) oder `Design.akzent` (Hilfslinien) |
| `Design.neon` (Verlauf) | `Design.akzentFuellung`; Logo/Onboarding: `Design.marke` |
| `Design.papier` / `karte` / `tinte` / `gedaempft` / `rahmen` | `Design.leinwand` / `flaeche` / `text.primaer` / `text.sekundaer` / `kontur` |
| `Design.leinwandVerlauf(dunkel:)` | `Design.leinwand` (flach) |
| `Design.rasterPunkt` | `Design.raster` (Zeichnung: `RasterHintergrund`) |
| `Design.serife(…)`, `Design.grotesk(…)` | `Design.schrift.…` bzw. `.system(size:weight:)` |
| `Color.black.opacity(0.4)` als Schatten | `.schatten(.ruhend/.angehoben)` |
| eigene Hover-Kapsel/-Knopf | `IconKnopf`, `ReiterKapsel`, `SegmentReiter`, `Chip` |

### Übergangs-Aliase

Es gibt keine mehr: `neonCyan`/`neonViolett`/`neonFuchsia`/`neon`, `papier`/`tinte`/`gedaempft`/`rahmen`, `leinwandVerlauf`, `serife`/`grotesk`
sowie `karte`, `rasterPunkt`, `paneel` und `paneelInhalt` sind aus `Design.swift` entfernt (Beleg: `grep -rn "neonCyan\|neonViolett\|neonFuchsia\|Design.neon\|paneelInhalt\|Design.paneel" Fundus`
ist leer). Verbleibendes `.white`: `Design.text.aufFuellung` (das Token selbst), `TypBadge` (Weiß auf dunkler Kapsel über dem Vorschaubild),
der Startwert des Farbwählers im Inspektor und Testcode. Neue Vorkommen sind Fehler.

## 7. Prüfen

- **Katalog:** `Werkzeuge/dev-run.sh [--hell] --fensternr 2 --out /private/tmp/…/k.png -- -FundusKatalog farben|komponenten|formulare`
  (Material-Pfad: `-FundusOhneGlas YES`). Neue Bausteine gehören zuerst in `Fundus/Debug/DemoKatalog.swift`.
- **Selbsttests** (`-FundusSelbsttest …json`): „Design: Farben folgen Hell/Dunkel“, „Design: Kontrast …“ (rechnet WCAG über
  die echten Tokens in beiden Modi: Text ≥ 4.5, Symbole ≥ 3, Weiß auf Füllungen, Zettel-Tinte auf Pastell und auf der Vorschau-Matte, Statusfarben auf
  Tönung), „Design: Palette …“ (Reihenfolge, Hex-Zuordnung alter und neuer Werte), „Chrome: …“ (kein Überlappen in 900×600 bis
  2560×1440, Dock = alle Objekt-Werkzeuge samt Widerrufen/Wiederholen, echte Größen von Dock/Toast/Hinweis, langer Reitername,
  Scroll-Entscheidung, Kopfleistenbreite, Zoom-Beschriftung hat Platz für „888 %“).
- **Objekte-Selbsttests:** „Objekte: Verbindungen docken rechtwinklig an der sichtbaren Kante an“, „… Rechteck der eingeklappten Mappe folgt der
  Kapsel“, „… Export zeichnet Karten im neuen Stil, hell wie dunkel“ (rendert `LeinwandExport.bild` in beiden Erscheinungen und das PDF, prüft Grundfarbe
  und Inhalt, vergleicht die Helligkeit von PDF und Bild und legt `…-export-hell.png`/`…-export-dunkel.png`/`…-export-pdf.png` (Seite 1 gerastert) neben das
  Ergebnis-JSON – zum Ansehen; nur in der Demo-Bibliothek) und „… Symbol-Abzeichen wählt eine
  lesbare Glyphenfarbe“.
- **Nachbessern-Selbsttests** (`SelbsttestsNachbessern.swift`): „Vorschau-Matte erkennt Durchsichtigkeit an den Bildpunkten“ (Schwelle 1 % einer 32 × 32-Probe, Bild und PNG-Datei über den echten ImageIO-Weg),
  „Matten-Töne“ (deckend dunkel 1,1 bis 1,6:1 zur Kartenfläche, weiße Seite ≥ 8:1 bzw. in Hell ≥ 1,1:1), „Schnellleiste passt in jede Kartenbreite und jeden Zoom“ (`Schnellleiste.mass`, Zoom ⅓ bis 4, Karten 120 bis 900),
  „Notiz zeigt jede Zeile in natürlicher Höhe, Mindestmaße je Stil“, „Farbnamen gehören zu ihren Paletten; Abstand unter der Kopfleiste gleich dem darüber“.
- **Feste Bilder** (siehe `LIESMICH.md`): Pinnwand dunkel/hell, Kampagne hell, Auswahl, Suche (mit und ohne Treffer), Einstellungen, Begrüßung
  (`-FundusOnboarding YES`), die Sheets (`-FundusSheet hilfe|gesundheit|kuerzel|haftung|link|reparatur`), die leere Leinwand (`-FundusBoard 3`), dazu das Chrome in
  1440×900 und 900×600, hell und dunkel (Pinnwand, Karte, Notiz, Suche, Seitenleiste zu, leer, Ordnen, Verbinden + Toast, Pillen).
  In Hell muss H2 „Launch · KW 44“ lesbar sein. Menüs (Zoom, Mehr, Kontext) sind keine Fenster der App und fehlen auf Aufnahmen.

## 8. Bekannte Altlasten (für die folgenden Arbeitspakete)

- Alle Ansichten sind umgebaut und hell wie dunkel lesbar: Chrome (Abschnitt 3), Leinwand-Objekte (3a), Sheets, Gesundheits-Check, Einstellungen und
  Begrüßung. Der `SymbolWaehler` (Symbolkatalog) hat Tokens, Leerzustand und Skala, ist aber nicht neu gestaltet. Das Über-Fenster bleibt das des Systems,
  `.alert`s und die Datei-Dialoge (Paket-/Bild-Export) ebenso.
- Kurze Verbindungen: Auf dem Bildschirm zu kurze Linien zeigen nur den Punkt, die Kapsel kommt beim Überfahren (Abschnitt 3a). Offen bleibt der
  **Export**: dort steht die Kapsel immer in der Linienmitte und deckt bei kurzen Linien die Pfeilspitze. Außerdem kann eine Kapsel in einem schmalen
  Zoombereich (≈ 85–90 %) den Titel eines Bereichs um wenige Punkte berühren; eine Verschiebung entlang der Linie wäre die Lösung (Anker an einer Stelle,
  neben `linienGeometrie`, für Leinwand und Export).
- Eingeklappte Mappen: `andockPunkt`, `inhaltRechteck`, `markiereBereich` und `alleEinpassen` rechnen noch mit der vollen
  `o.breite` × 46 statt mit `OrdnerKapsel` (nur `rechteck`/`zentrum`/`linienGeometrie` und die Mini-Karte kennen die Kapsel). Die vier Stellen
  zu ändern verändert Andocken, Gummiband-Treffer und Einpassen – also Verhalten, nicht Aussehen; darum ein eigenes Paket.
- Kamera: `einpassen`/`springeZuRahmen`/`alleEinpassen` rechnen mit der ganzen `leinwandGroesse`; die Seitenleiste (links) und die Mini-Karte
  (unten rechts) verdecken dann einen Teil. Der Debug-Hook `-FundusEinpassen` nutzt `Chrome.freierBereich` schon – die App noch nicht (Verhaltensänderung).
- Karten sind seit der Nachbesserung 1.3 ein VoiceOver-Element (`KarteZugaenglichkeit` in `LeinwandView.swift`: „Name, Typ“, Selected-Trait, Aktionen Öffnen, Im Finder zeigen, Schlagwort hinzufügen). Mappen, Bereiche und Zettel sind es noch nicht (nur `onTapGesture`/`DragGesture`); die Bedienelemente
  im Chrome und Inspektor sind beschriftet. Ein eigenes Paket (Label „Name, Typ“, Selected-Trait, Standardaktion).
- Quick-Search: „Auf Leinwand filtern“ gibt es nur per Klick (ein `⌘↩` wäre ein neues Kürzel – bewusst nicht ergänzt).
- Export-Grenze: `ImageRenderer` startet keine `.task`-Aufgaben – eine Finder-Ordner-Karte zeigt im Export darum nur Kopf und
  „Finder-Ordner“, nicht ihren Inhalt.
- Sheets: Der Gesundheits-Check folgt dem Inhalt (`SheetRahmen(maxHoehe: 454, minHoehe: 200)` ≈ 330 bis 580 pt); Reparatur (520 × 480) und Kürzel (460 × 560) haben feste Größen.
- Seitenleiste: `SeitenleistenAbschnitt.hatInhalt` ist für „Bereiche“ immer `true`, `vorhanden(in:)` also immer wahr – die Spalte verschwindet nie ganz
  (eingeklappt bleibt der Griff). Ein weiterer Abschnitt, der leer sein darf, entscheidet in seinem eigenen `hatInhalt`.
- Fokus-Ringe der Systemsteuerelemente (Menü „Zoom“, Farbwähler) und der `Menu`-Knöpfe kommen vom System; nur Fundus-eigene Formen sind angepasst.
- Kleine Reste der Prüfung (Nachbesserung r1 und r2, bewusst offen): Der Textlink „Bereich anlegen“ in der leeren Seitenleiste hat keine Hover-Reaktion (`.leise`
  würde ihn einrücken); der Farbwähler „Eigene Farbe“ bleibt die System-Pille (ein eigener runder Knopf müsste Klicks an den `ColorPicker` durchreichen, die Pille
  lässt sich nicht verkleinern; in der zweiten Prüfung erneut gemeldet, erneut abgelehnt – der Zuschnitt der Pille ist nicht überprüfbar); die Reiterleiste und die Trefferliste der Schnellsuche scrollen ohne Kantenverlauf (ihnen fehlt das Polster, das den Inhalt in Ruhe aus dem Verlauf hält – eine
  Maske verdeckte die erste bzw. letzte Zeile; die Scroll-Position bräuchte `GeometryReader` + `PreferenceKey`); die Sheet-Listen haben ihn seit r2 (16 pt, `SheetRahmen`, Polster 24 pt), die Seitenleiste (Scroll-Rückfall, 8 pt) und die Inspektor-Zeile (12 pt, `.kantenAusblendung`) seit der zweiten Nachbesserung; die Hover-
  Schnellleiste einer Karte, die bei 400 % oben aus dem Fenster ragt, rutscht unter die Kopfleiste; der Akzent-Glow hängt an jeder Karte (Deckkraft 0; Leistung bei 300 Karten seit der Sichtbereichsregel gemessen, siehe „Sichtbereichsregel“, Schwenken 150 ms); Glas lässt hinter den dichten Kopfleisten-Kapseln trotz Tint 0,92 an den Rändern noch ein schwaches Geisterbild der Karten ahnen (Material-Pfad: sauber).
- Bewusst so (Nachbesserung r2, zur Prüfung abgelehnt): **Typ-Badge** 75 % Schwarz (das Leitbild nennt „halbtransparent“; weniger ließe den Titel des Vorschaubilds durchscheinen) ·
  **Eck-Griffe** erscheinen bei Hover **und** Auswahl (so auch im Stand vor dem Umbau; Hover-Griffe wegzunehmen wäre Verhalten) · **Bereichs-Griffe** und **Mittelpunkte unbeschrifteter Verbindungen**
  bleiben sichtbar (die Bereichsfläche ist absichtlich nicht treffbar, die Griffe sind ihre einzige Greiffläche; der Mittelpunkt ist die einzige Trefferfläche für „Beschriften/Entfernen“) – die Griffe sind
  auf 30 % abgeblendet · **Erklärtexte der Einstellungen**: Zeilen-Detail (innerhalb der Karte, gilt für diese Zeile) und Abschnitts-Fußnote (unter der Karte, gilt für die Gruppe) haben verschiedene Aufgaben ·
  **Schnellleiste** sitzt oben rechts (nur bei sehr schmalen Karten wirkt sie mittig) · **Statusglyphen**: Die Glyphenfarbe folgt dem Kontrast zur Füllung (`SymbolAbzeichen.glyphenfarbe`).
- Offen nach der zweiten Prüfung (Nachbesserung r2/2): **Akzentfarbe der Systemsteuerelemente** – erledigt: `project.yml` setzt `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor`, der Farbsatz `AccentColor` liegt im Katalog (hell `#5156E0`, dunkel `#8F92FF`). · **Mindesthöhe der Karten-Vorschau** gibt es nicht
  (Kartenhöhe ist gespeichert, eine Mindesthöhe schöbe Fuß und Tags aus der Form) · **`chromeFlaeche`/`chromeSichtbar`** haben noch keinen Schalter in der Oberfläche (Vorbereitung für `-FundusPraesentation`, kommt mit dem Integrations-Strang) ·
  **Doppelklick auf den Mappenpfeil** schaltet nichts um (neue Geste; „Gesten bleiben unverändert“) · Die Wirkung von `dicht: true` am Dock und der Rest-Rand der Kopfleisten-Kapsel sind unter Glas nicht fotografierbar (`-FundusFoto` zeichnet dort keine Paneele) –
  nur der Material-Pfad ist geprüft. · Der **Tastenmonitor** (Leertaste/Rücktaste/Esc im Sheet) ist nicht automatisiert prüfbar (kein Tastendruck-Treiber in der Werkbank).
- Nicht in den Aufnahmen prüfbar (Nachbesserung r2): Die Einstellungs-Aufnahme zeigt im Feld „Ordner“ den Lauf-Ordner mit dem Konto-Namen – für weitergegebene Bilder `FUNDUS_DEV_CACHE` auf einen neutralen Pfad setzen oder
  das Feld abschneiden; das ist kein Fehler der App.

## 9. App-Icon (`Fundus/Assets.xcassets/AppIcon.appiconset`)

Das Icon hat keine Vektorquelle (`docs/fundus.svg` ist ein Oberflächen-Mockup, kein Icon). Seine Quelle ist `docs/appicon/zeichne-icon.swift`
(CoreGraphics, keine Abhängigkeit) mit der Silhouette `docs/appicon/silhouette.png` (Alpha-Maske des Vorgängers, damit die Kontur gleich bleibt):

```bash
swift docs/appicon/zeichne-icon.swift /private/tmp/icon-neu        # erzeugt icon_16 … icon_1024.png (sRGB, mit Alpha)
cp /private/tmp/icon-neu/icon_*.png Fundus/Assets.xcassets/AppIcon.appiconset/        # Contents.json bleibt unverändert
```

Motiv unverändert (Blattstapel, Lupe, zwei verbundene Punkte), Look ruhiger: Indigo-Verlauf statt Nachtblau mit Neon, weiße Blätter mit sanften Schatten,
Lupe in Bernstein, feine Licht- und Schattenkante. Die Verbindungspunkte entfallen unter 64 px. **Nach einem Tausch** `dev-build.sh` laufen lassen und
`touch` auf `~/Library/Caches/Fundus-Dev/dd/Build/Products/Debug/Fundus.app`: IconServices hält sonst das alte Bild zwischen (die Begrüßung zeigt
`NSApp.applicationIconImage`). Prüfen: 1024 px, dazu 16/32/64 px auf Hell und Dunkel nebeneinander.
