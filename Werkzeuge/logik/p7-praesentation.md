# Paket 7 – Präsentation (Folienfolge, Kamerafahrt, Lenkung)

Reine Logik für den Präsentationsmodus: Aus den Bereichen (`Rahmen`) einer Leinwand wird eine Folge von Folien, eine Kamera fährt von Folie zu Folie, eine kleine Lenkung hält fest, wo man steht. Ohne Oberfläche, ohne Datenbankzugriff, ohne Netz, ohne UserDefaults, ohne neue Abhängigkeit. Alles Folgende ist gebaut und getestet (16 Selbsttests `Praesentation/…`; Debug und Release grün; Migrationsprobe mit der Kopie der echten Bibliothek grün). Bestehendes Verhalten ist unverändert: Es wurde keine vorhandene Datei geändert, in den Hook `Fundus/Debug/SelbsttestsLogikX.swift` kam eine Zeile (`gruppePraesentation()`).

| Datei | Inhalt |
|---|---|
| `Fundus/Logik/Praesentation/PraesentationFolien.swift` | Namensraum `Praesentation`, `Folie`, `folgen(rahmen:gesamt:)`, `nummerierung(_:)`, `brauchbar(_:)` |
| `Fundus/Logik/Praesentation/PraesentationKamera.swift` | `Kamera` (`einpassen`, `mitte`, `sichtbar`), `Uebergang`, `sanft`, `distanz`, `dauer`, Konstanten |
| `Fundus/Logik/Praesentation/PraesentationLenkung.swift` | `Lenkung` (weiter, zurück, Sprung, Fortschritt), `Befehl`, `befehl(taste:…)` (Tasten) |
| `Fundus/Debug/SelbsttestsPraesentation.swift` | 16 Tests, angemeldet in `gruppenLogikX()` |

## 0. Einstiegspunkte

```swift
let folien = Praesentation.folgen(rahmen: app.rahmenListe, gesamt: app.inhaltRechteck())    // [Folie]; nur bei völlig leerer Leinwand leer
var lenkung = Praesentation.Lenkung(folien: folien, beginnBei: app.aktiverRahmen)           // naechste() / vorherige() / springe(zu:) → Bool „gewechselt“
let viewport = CGRect(origin: .zero, size: app.leinwandGroesse)                              // sichtbare Fläche der Leinwand-Ansicht
guard let folie = lenkung.aktuell, let ziel = Praesentation.Kamera.einpassen(folie.rechteck, in: viewport) else { return }
let fahrt = Praesentation.Uebergang(von: Praesentation.Kamera(zoom: app.zoom, schwenk: app.schwenk), nach: ziel, viewport: viewport,
                                    reduziert: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
let k = fahrt.kamera(nachSekunden: verstrichen)                                              // je Bild; dann app.zoom = k.zoom; app.schwenk = k.schwenk
Praesentation.befehl(taste: ev.keyCode, zeichen: ev.charactersIgnoringModifiers ?? "", umschalt: ev.modifierFlags.contains(.shift))   // Taste → Befehl?
```

Alles sind reine Funktionen und Wertetypen (kein Zustand, kein Singleton, keine Zeit-, Datei- oder Datenbankabfrage): Die Oberfläche hält den Zustand (`Lenkung`, laufende `Uebergang`) und treibt die Uhr.

## 1. Folienfolge: `Praesentation.folgen(rahmen:gesamt:)`

Eingabe: `[Rahmen]` (Reihenfolge der Eingabe spielt keine Rolle, Test) und optional `gesamt` = Rechteck aller Objekte (`AppModell.inhaltRechteck()`). Ausgabe: `[Folie]` mit `nummer` (ab 1), `rahmenID` (nil = Ersatzfolie), `titel`, `anzeigetitel`, `rechteck` (Leinwand-Koordinaten), `id` (= `rahmenID ?? 0`).

1. **Unbrauchbare Bereiche entfallen:** nicht endliche Maße, höchstens 1 pt breit oder hoch (dieselbe Grenze wie `AppModell.einpassen`), doppelte IDs (der erste zählt). Negative Maße werden in Normalform gebracht.
2. **Verschachtelt:** Ein Bereich, der vollständig in einem anderen liegt (Toleranz 1 pt, `umschliessToleranz`), ist keine eigene Folie – der äußere zeigt ihn mit. **Ausnahme:** Trägt der innere eine führende Nummer im Titel („2 Entwurf“), bleibt er eine Folie (ausdrückliche Wahl; der äußere bleibt ebenfalls). Deckungsgleiche Rechtecke: Es bleibt der nummerierte, sonst der mit kleinerem `reihenfolge`, dann kleinerer `id` (nur hier zählt `Rahmen.reihenfolge`). Teilweise Überlappung ändert nichts: beide bleiben.
3. **Leserichtung** (Vorgabe ohne Nummern): von oben nach unten in Zeilen, in der Zeile von links nach rechts. Die Bereiche werden nach Oberkante (dann Linkskante, `id`) sortiert; ein Bereich gehört zur zuletzt begonnenen Zeile, wenn er den ERSTEN Bereich dieser Zeile senkrecht zu mindestens 70 % der kleineren Höhe überdeckt (`zeilenUeberdeckung`), sonst beginnt er eine neue Zeile. In der Zeile zählen Linkskante, Oberkante, `id`. Folgen:
   - Raster mit Rütteln (±60 pt bei 800 pt hohen Folien) bleibt Raster; eine Treppe mit Stufen von mehr als 30 % der Höhe (hier 300 pt bei 800 pt) wird in beiden Richtungen von oben nach unten gelesen (nach rechts UND nach links abfallend).
   - Ein Gefälle unter 30 % der Höhe gilt als eine Zeile und wird links nach rechts gelesen, auch wenn es nach links abfällt (Test „flaches Gefälle nach links“).
   - Ein hoher Bereich links neben einer Spalte kleinerer („Magazin“) liest sich spaltenweise: hoher Bereich, dann die Spalte von oben nach unten. Der Anker der Zeile ist der erste Bereich; was senkrecht in ihm liegt, gehört dazu.
   - **Ein sehr hoher Anker zieht keine Nachbarn in seine Zeile** (`hoherAnker` = 3): Ist der erste Bereich einer Zeile mehr als dreimal so hoch wie der nächste, beginnt der nächste eine neue Zeile. Sonst läse sich ein hohes Seitenband („Agenda“) links neben einem Raster oder einer Spalte mit unruhigen Linkskanten als EINE Zeile und das Raster spaltenweise (Tests „hohes Band links, Spalte mit wackelnden Linkskanten rechts“ und „hohes Band links neben 3×3-Raster“). Der Magazin-Fall bleibt bis zum Faktor 3 spaltenweise (800 pt neben 300 pt = 2,7); darüber ordnet die Oberkante die Folgen, was bei einem Band neben einer Spalte dieselbe Reihenfolge ergibt.
4. **Nummern:** Bereiche mit führender Nummer im Titel tauschen untereinander die Plätze, die sie in der Leserichtung belegen, und stehen danach nach Nummer geordnet (gleiche Nummer: Leserichtung; Zahlen, nicht Text: 9 vor 10; `1` < `1.2` < `1.10` < `2`). Alle anderen bleiben auf ihrem Platz: Ein unnummerierter Titelbereich oben links bleibt vorn, ein „Ende“ unten bleibt hinten. Beispiel: `[Titel, „2 B“, „1 A“, Ende]` → Titel, A, B, Ende. Die Nummern müssen weder lückenlos sein noch bei 1 beginnen.
5. **Titel:** Leerraum wird zusammengezogen („A  B\nC“ → „A B C“). Ohne Namen heißt die Folie „Folie n“ (n = Platz in der Folge). `anzeigetitel` ist der Titel ohne Nummer und Trenner („02 – Ziele“ → „Ziele“); bleibt nichts übrig („3“), ebenfalls „Folie n“.
6. **Ohne brauchbaren Bereich:** eine Folie „Ganze Leinwand“ (`rahmenID` nil) mit `gesamt` (die Oberfläche fährt dann einfach auf alles: Einpassen). Ist auch `gesamt` unbrauchbar (nil, leer, nicht endlich): keine Folie – die Oberfläche startet dann nicht.

**Nummerierung** (`Praesentation.nummerierung(_:) -> (nummer: [Int], rest: String)?`): optional `#`, dann 1 bis 3 Ziffern (ASCII), optional `.Ziffern` weitere Teile („1.2.3“), danach Leerraum, eines von `. ) : - – — _ ·` oder das Ende. Erkannt: „1 Einleitung“, „02 – Ziele“, „3. Ergebnis“, „4) Fazit“, „5: Ausblick“, „5:Ausblick“, „6-Danke“, „02-Ziele“, „6-Über uns“, „5 - Punkte-Plan“, „7_Quellen“, „#8 Acht“, „1.2 Unterpunkt“, „10“. **Nicht** erkannt (kein Fehler, nur keine Nummer): „3D-Modell“, „2x4“, „50 % Rabatt“, „1,5 Mio“, „2024 Rückblick“ und „1000 Dank“ (vier Ziffern = Jahr), „12.03.2024 Termin“, „Bereich 3“ (die Zahl muss am Anfang stehen; der Standardname „Bereich N“ entsteht in der Reihenfolge des Anlegens und soll die Folge nicht bestimmen), „I. Einleitung“, „(1) Start“, „1a Abschnitt“. Als Nummer gelesen, obwohl es ein Datum sein könnte: „12.03. Kick-off“ → [12, 3] (zwei Teile); „12.03.2024 Termin“ dagegen nicht (dritter Teil mit vier Ziffern). **Ein Strich (`-`, `–`, `—`) oder Doppelpunkt, der OHNE Leerraum an den Ziffern UND am Rest klebt, zählt nur dann als Trenner, wenn der Rest mit einem Großbuchstaben beginnt und kein Wortverbund mit Bindestrich ist.** Deshalb sind „5-Punkte-Plan“, „24-Stunden-Betrieb“, „3-Sterne-Hotel“, „12–Monats–Plan“, „3-teilig“, „16:9“, „4:3 Format“, „50-50“, „9-5“, „1-1 Gespräch“, „1-3 Seiten“ und „12:30 Uhr Kaffee“ keine Nummerierung (sie wären sonst als Folie 5, 24, 3, 12 … einsortiert worden). Mit Leerraum dahinter („5 - Punkte-Plan“, „5: ausblick“) bleibt es eine Nummer. Wer einen solchen Titel doch nummerieren will, setzt ein Leerzeichen hinter die Zahl. shortcut: kleingeschriebene Titel direkt hinter dem Strich („6-danke“) gelten als Wortverbund-Verdacht und werden nicht nummeriert; wer das braucht, schreibt „6 danke“.

## 2. Kamera: `Praesentation.Kamera`

Dasselbe Modell wie `AppModell`: **Bildschirmpunkt = Leinwandpunkt · `zoom` + `schwenk`**, im Koordinatensystem der Leinwand-Ansicht. `app.zoom` und `app.schwenk` lassen sich also unmittelbar aus einer `Kamera` setzen und umgekehrt (`Kamera(zoom: app.zoom, schwenk: app.schwenk)`).

`Kamera.einpassen(_ rect:, in viewport:, rand:, minZoom:, maxZoom:) -> Kamera?`

- `viewport: CGRect` = freie Fläche in Koordinaten der Leinwand-Ansicht (Standard: `CGRect(origin: .zero, size: app.leinwandGroesse)`). Verdeckt eine Leiste einen Teil (Fortschrittsanzeige unten, 84 pt), nur den freien Teil angeben: `CGRect(x: 0, y: 0, width: b, height: h - 84)`; die Folie liegt dann in der Mitte DIESES Rechtecks.
- `rand` = freier Rand als **Anteil der kürzeren Viewport-Seite**, an allen vier Seiten gleich, auf 0 … 0,45 begrenzt, nicht endlich = Standard `standardRand` 0,06 (bei 900 pt Höhe 54 pt; `AppModell.springeZuRahmen` nimmt 60 pt, `alleEinpassen` 90 pt).
- Rechnung: `m = rand · min(Breite, Höhe)`; `zoom = clamp(min((Breite − 2m)/rect.Breite, (Höhe − 2m)/rect.Höhe), 0,25, 4)`; `schwenk = viewport.Mitte − rect.Mitte · zoom`. Das Rechteck liegt immer in der Mitte; begrenzen die Zoomgrenzen den Zoom (riesige oder winzige Folie), steht das Rechteck trotzdem mittig und ragt auf allen Seiten gleich weit hinaus bzw. hat mehr Rand – genau wie bei `AppModell.einpassen`.
- Zoomgrenzen `Praesentation.minZoom` 0,25 und `maxZoom` 4 sind dieselben Zahlen wie in `AppModell.einpassen`/`zoomStufe`/`zoomAnPunkt` (dort Literale; ändern sie sich, hier nachziehen).
- Beliebiges Seitenverhältnis: Hoch-, Querformat, Ultrabreit. Die Folie behält ihr eigenes Seitenverhältnis; die Leinwand ist unendlich, daneben können Nachbarfolien sichtbar bleiben (siehe 9).
- `nil` wie bei `AppModell.einpassen`: Viewport höchstens 20 pt breit oder hoch, Rechteck höchstens 1 pt oder nicht endlich.
- `mitte(in:)` = Leinwandpunkt in der Mitte des Viewports, `sichtbar(in:)` = sichtbarer Ausschnitt in Leinwand-Koordinaten (Maske, Mini-Karte, Tests).

## 3. Kamerafahrt: `Praesentation.Uebergang`

Reine Funktion Zeitanteil → Kamera: `Uebergang(von:nach:viewport:reduziert:)`, `kamera(bei: t)` (t = verstrichene Zeit / `dauer`) oder `kamera(nachSekunden:)`. Der Viewport wird beim Start festgehalten; ändert sich die Größe, beginnt die Oberfläche einen neuen Übergang (oder einen Schnitt).

- **Zoom logarithmisch:** `zoom(e) = z0 · exp(ln(z1/z0) · e)`, e = Easing. Gleiche Zoomfaktoren in gleichen Zeiten; bei der halben Zeit ist der Zoom das geometrische Mittel √(z0·z1); monoton, nie Überschwingen.
- **Versatz „sieht gerade aus“:** Die Mitte des Viewports wandert (in Leinwand-Koordinaten) auf der Geraden von der alten zur neuen Mitte, mit dem Anteil `h = expm1(−l·e) / expm1(−l)` (`l = ln(z1/z0)`; bei `l ≈ 0`: `h = e`). Das ist ein Zoom um einen festen Bildschirmpunkt: **jeder Leinwandpunkt läuft auf dem Bildschirm geradlinig und gleichsinnig** (Test mit 400 Zufallspaaren und je 5 Punkten). Den Versatz einfach linear zu mischen lässt die Fahrt bei großen Zoomunterschieden schwingen; nur die Mitte linear zu mischen verzerrt die Geschwindigkeit.
- **Easing** `Praesentation.sanft`: Smoothstep 3x² − 2x³ (Ease-in-out: Steigung 0 an beiden Enden, ½ → ½; außerhalb 0 … 1 geklemmt, NaN = 1).
- **Endpunkte exakt:** `t ≤ 0` → genau `von`, `t ≥ 1`, NaN, `dauer == 0` → genau `nach` (Vergleich mit `==` möglich; `k == fahrt.nach` beendet die Schleife der Oberfläche).
- **Dauer** (`Praesentation.distanz`, `Praesentation.dauer(distanz:)`): Weite `d = |Δ Mitte| · √(z0·z1) / Bilddiagonale + 0,5 · |log2(z1/z0)|` (Weg in Bilddiagonalen beim mittleren Zoom plus eine halbe Zoomstufe je Oktave; symmetrisch); `dauer = 0` bei `d ≤ 0,001` (nichts zu animieren), sonst `min(0,3 + 0,55 · ln(1 + 2d), 1,2)` s (`minDauer`, `maxDauer`), monoton in `d`. Beispiele (1440 × 900): benachbarte Folien im Abstand 1400 pt ≈ 0,8 s; über die ganze Leinwand 1,2 s; reines Hineinzoomen von 1 auf 4: 0,3 + 0,55·ln(3) ≈ 0,9 s.
- **Reduzierte Bewegung = harter Schnitt:** `reduziert: true` setzt `dauer = 0`; `kamera(bei:)` liefert dann für jedes t die Zielkamera. Die Oberfläche übergibt `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` JEDES Mal neu (der Nutzer kann es jederzeit ändern); beim Start der Präsentation und bei Größenänderung: `reduziert: true`.
- Unbrauchbare Kameras (Zoom ≤ 0, NaN, ∞): Dauer 0, Ziel; nie NaN in der Ausgabe.

## 4. Lenkung und Tasten

`Praesentation.Lenkung(folien:beginnBei:)` (Wertetyp, `Equatable`, `Sendable`; die Oberfläche hält ihn als `@Published var praesentation: Praesentation.Lenkung?`):

| Mitglied | Bedeutung |
|---|---|
| `naechste()`, `vorherige()`, `springe(zu: n)` | `true` = Folie gewechselt, `false` = stehen geblieben (an den Enden, leere Folge, gleiche Folie); **kein Umlauf**. `springe(zu:)` ist 1-basiert wie die Anzeige und klemmt (0, negativ, `Int.min` → erste; 99, `Int.max` → letzte) |
| `aktuell: Folie?`, `index` (0-basiert), `anzahl`, `folien` | nil bei leerer Folge |
| `istErste`, `istLetzte` | bei leerer Folge beide wahr |
| `fortschritt` | „3 / 12“, leer „0 / 0“ |
| `init(…, beginnBei: Rahmen.id?)` | unbekannte ID oder nil → erste Folie |

`Praesentation.befehl(taste:zeichen:umschalt:andereModifikatoren:) -> Befehl?` (`weiter`, `zurueck`, `erste`, `letzte`, `schwarz`, `beenden`; nil = keine Präsentationstaste). `taste` = `NSEvent.keyCode`, `zeichen` = `charactersIgnoringModifiers` (klein oder groß), `umschalt` = ⇧, `andereModifikatoren` = ⌘, ⌃ oder ⌥ gedrückt (dann nie ein Befehl; die Bits `.function`/`.numericPad` der Pfeiltasten dürfen NICHT dazu zählen: auf `[.command, .control, .option]` filtern).

| Befehl | Tasten |
|---|---|
| `.weiter` | → (124), ↓ (125), Bild↓ (121), Return (36), Enter (76), Leertaste (49) |
| `.zurueck` | ← (123), ↑ (126), Bild↑ (116), Rückschritt (51), ⇧ + Leertaste |
| `.erste` / `.letzte` | Pos1 (115) / Ende (119) |
| `.schwarz` | B oder . (Bild schwarz und wieder zurück) |
| `.beenden` | Esc (53) |

## 5. Threading

Alles ist rein und nicht isoliert (kein `@MainActor`, kein Actor) und von jedem Thread aus nutzbar; alle Typen sind `Sendable`. Die Rechnung ist so klein (`folgen` 2000 Bereiche: etwa 50 ms optimiert, 0,3 s Debug; eine Kamera Mikrosekunden), dass sie auf dem Hauptthread laufen kann. Die Uhr gehört der Oberfläche.

## 6. UserDefaults

**Keine** gelesen oder geschrieben, keine neuen Schlüssel; es gibt keinen Opt-in in diesem Paket. Die Bewegung folgt der Systemeinstellung „Bewegung reduzieren“. Die Präsentation startet nur auf ausdrückliche Handlung des Nutzers.

## 7. Anbindung durch die Oberflächen-Integration (Vollbild-Präsentation)

Hier steht, was in den Dateien dieses Pakets NICHT geändert werden durfte. Die zwei Code-Blöcke sind gegen die echte API typgeprüft (Attrappe von `AppModell`), nicht gegen die App gebaut.

### 7.1 Zustand und Kamerafahrt: `Fundus/App/AppModell.swift` (neue Mitglieder)

```swift
    // Neue Mitglieder in Fundus/App/AppModell.swift
    @Published var praesentation: Praesentation.Lenkung?     // nil = es wird nicht präsentiert
    @Published var praesentationSchwarz = false              // „B“: Bild schwarz
    private var kameraVorPraesentation: Praesentation.Kamera?
    private var fahrt: Task<Void, Never>?

    func startePraesentation() {
        guard praesentation == nil else { return }
        let folgen = Praesentation.folgen(rahmen: rahmenListe, gesamt: inhaltRechteck())
        guard !folgen.isEmpty else { return }
        // Stand vor der Schau sichern; eine ausstehende verzögerte Sicherung würde sonst die Folienkamera speichern.
        kameraSpeicherAufgabe?.cancel(); sichereKamera()
        kameraVorPraesentation = Praesentation.Kamera(zoom: zoom, schwenk: schwenk)
        spaceAktiv = false
        praesentation = Praesentation.Lenkung(folien: folgen, beginnBei: aktiverRahmen)
        zeigeFolie(animiert: false)
    }

    func beendePraesentation() {
        fahrt?.cancel()
        praesentation = nil
        praesentationSchwarz = false
        if let k = kameraVorPraesentation { zoom = k.zoom; schwenk = k.schwenk }   // gespeichert ist noch der alte Stand
        kameraVorPraesentation = nil
    }

    func praesentationBefehl(_ befehl: Praesentation.Befehl) {
        guard var l = praesentation else { return }
        let gewechselt: Bool
        switch befehl {
        case .weiter: gewechselt = l.naechste()
        case .zurueck: gewechselt = l.vorherige()
        case .erste: gewechselt = l.springe(zu: 1)
        case .letzte: gewechselt = l.springe(zu: Int.max)
        case .schwarz: praesentationSchwarz.toggle(); return
        case .beenden: beendePraesentation(); return
        }
        guard gewechselt else { return }       // an den Enden: stehen bleiben (oder beenden – Sache der Oberfläche)
        praesentation = l
        zeigeFolie(animiert: true)
    }

    /// Auch nach jeder Größenänderung der Leinwand aufrufen (Vollbild!): `onChange(of: app.leinwandGroesse)` → `zeigeFolie(animiert: false)`.
    func zeigeFolie(animiert: Bool) {
        fahrt?.cancel()
        let viewport = CGRect(origin: .zero, size: leinwandGroesse)
        guard let folie = praesentation?.aktuell, let ziel = Praesentation.Kamera.einpassen(folie.rechteck, in: viewport) else { return }
        let weich = animiert && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let u = Praesentation.Uebergang(von: Praesentation.Kamera(zoom: zoom, schwenk: schwenk), nach: ziel, viewport: viewport, reduziert: !weich)
        guard u.dauer > 0 else { zoom = ziel.zoom; schwenk = ziel.schwenk; return }
        let start = Date()
        fahrt = Task { @MainActor in
            while !Task.isCancelled {
                let k = u.kamera(nachSekunden: Date().timeIntervalSince(start))
                zoom = k.zoom; schwenk = k.schwenk                       // nie `sichereKamera()` aufrufen
                if k == u.nach { break }
                try? await Task.sleep(nanoseconds: 8_000_000)
            }
        }
    }
```

### 7.2 Tasten: `Fundus/App/FundusApp.swift`, `installiereTastenWacht`

Der Monitor sieht die Tasten VOR SwiftUI und VOR dem Menü: Leertaste runter = Schwenkmodus (`spaceAktiv`), Leertaste hoch = QuickLook der gewählten Karte, Esc = Verbinden-Modus beenden, Rückschritt = Löschdialog der Auswahl. Der Zweig der Präsentation muss darum **vor** `if ev.type == .keyUp` stehen (also nach dem `.scrollWheel`-Zweig) und alles verbrauchen:

```swift
// In installiereTastenWacht (Fundus/App/FundusApp.swift): nach dem .scrollWheel-Zweig, VOR „if ev.type == .keyUp“
var praesentiert = false
MainActor.assumeIsolated { praesentiert = app.praesentation != nil }
if praesentiert, ev.window === NSApp.mainWindow {      // Ereignisse anderer Fenster (Einstellungen …) laufen normal weiter
    let f = ev.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if !f.isDisjoint(with: [.command, .control, .option]) {      // ⌘Q/⌘W/⌘H/⌘M und ⌃⌘F bleiben beim System, alles andere (⌘V, ⌘Z …) nicht
        let b = ev.charactersIgnoringModifiers?.lowercased() ?? ""
        return ["q", "w", "h", "m"].contains(b) || (b == "f" && f.contains(.control)) ? ev : nil
    }
    if ev.type == .keyDown, !ev.isARepeat,
       let b = Praesentation.befehl(taste: ev.keyCode, zeichen: ev.charactersIgnoringModifiers ?? "", umschalt: f.contains(.shift)) {
        MainActor.assumeIsolated { app.praesentationBefehl(b) }
    }
    return nil       // alles andere verschlucken, auch das keyUp der Leertaste (sonst öffnet es QuickLook)
}
```

### 7.3 Weitere Anschlüsse und Fallen

1. **Leertaste:** keyDown UND keyUp verbrauchen (oben geschehen), sonst öffnet ein Tippen zusätzlich QuickLook. **Rückschritt** ist „zurück“ und darf nie den Löschzweig erreichen (`loeschKandidat`); **Esc** beendet und steht vor dem Verbinden-Zweig. Wiederholte Tasten (`isARepeat`) ignorieren, sonst blättert eine gehaltene Pfeiltaste durch die ganze Folge.
2. **Scrollen:** In den `.scrollWheel`-Zweig als erste Zeile `if app.praesentation != nil { return nil }` (sperrt Schwenken und ⌘+Scroll-Zoom).
3. **Kamera nie speichern:** Während der Schau KEINE der Funktionen `app.einpassen`, `springeZuRahmen`, `alleEinpassen`, `zoomStufe`, `zentriere`, `zoomAnPunkt` aufrufen (alle rufen `sichereKamera()`/`sichereKameraVerzoegert()` auf und schreiben die Kamera der Leinwand in die Datenbank). `zoom`/`schwenk` direkt zuweisen (nichts speichert sie), am Ende den alten Stand zurücksetzen. Beim Start eine ausstehende verzögerte Sicherung abbrechen (siehe 7.1), sonst speichert sie 350 ms später die Folienkamera. Geprüft: Weder `zoom` noch `schwenk` hat ein `didSet`, und es gibt kein `onChange` darauf; gespeichert wird nur durch ausdrückliche Aufrufe von `sichereKamera()` – auch in den Gesten von `LeinwandView.swift` (Schwenk-Drag und `MagnificationGesture`, je im `onEnded`) und in `Kopfleiste.setzeZoom`; die beiden Gesten sperrt Punkt 6.
4. **Vollbild:** `NSApp.keyWindow?.toggleFullScreen(nil)` beim Start (nur wenn nicht schon im Vollbild), am Ende nur zurück, wenn die Präsentation es selbst eingeschaltet hat. `leinwandGroesse` ändert sich dabei verzögert (GeometryReader in `LeinwandView`): `.onChange(of: app.leinwandGroesse) { if app.praesentation != nil { app.zeigeFolie(animiert: false) } }` fährt die aktuelle Folie als harten Schnitt neu ein. Verlässt der Nutzer das Vollbild von Hand (⌃⌘F, grüner Knopf: `NSWindow.didExitFullScreenNotification`), beendet das die Präsentation.
5. **Oberfläche ausblenden** (`HauptAnsicht.body`): `BereichsNavigation`, `Kopfleiste`, `InspektorLeiste`, die Symbolfilter-Kapsel, `exportMeldung`, die `MiniKarte` (`.overlay(alignment: .bottomTrailing)`) und die Schnellsuche mit `app.praesentation == nil` bedingen. Darüber: Fortschritt `app.praesentation?.fortschritt` + `aktuell?.anzeigetitel`, klein unten mittig, nach etwa 2 s ausblenden. **Schwarz:** als letztes Element des `ZStack` `if app.praesentationSchwarz { Color.black.ignoresSafeArea() }`.
6. **Leinwand sperren:** `LeinwandView().allowsHitTesting(app.praesentation == nil)`, sonst lassen sich Karten und Bereiche mit der Maus verschieben. Für Pinch-Gesten zusätzlich (billig, ohne Annahme über SwiftUI) `guard app.praesentation == nil` an den Anfang von `onChanged`/`onEnded` der Gesten in `LeinwandView.swift` (`zoomGeste` ändert `app.zoom` und speichert; ohne Sperre würde ein Pinch auf dem Trackpad die Folie verstellen UND in die Datenbank schreiben). Der Monitor in 7.2 lässt nur ⌘Q, ⌘W, ⌘H, ⌘M und ⌃⌘F durch; alles andere (⌘V fügt aus der Zwischenablage ein, ⌘Z, ⌘⌫ …) bleibt gesperrt.
7. **Start:** nur wenn kein Sheet, keine Palette (`zeigePalette`), kein Alert, kein Verbinden-Modus und keine Kürzel-Aufnahme aktiv ist; vorher `NSApp.keyWindow?.makeFirstResponder(nil)` (ein Textfeld mit Fokus lässt `firstResponder is NSText` wahr werden, dann reichen Monitor und Feld Tasten durch). Der Monitor sieht Ereignisse ALLER Fenster der App; der Block in 7.2 beschränkt sich darum auf das Hauptfenster (`ev.window === NSApp.mainWindow`).
8. **Bereichsnummern anzeigen:** Die Liste der `BereichsNavigation` steht in der Reihenfolge des Anlegens (`reihenfolge`, `id`; die App kennt kein Umordnen), die Folienfolge in Leserichtung und nach Nummern im Titel. Neben jedem Bereich die Foliennummer aus `Praesentation.folgen(…).first { $0.rahmenID == r.id }?.nummer` zu zeigen, vermeidet Überraschungen.
9. **Zahl + Return springt** (wie PowerPoint): `befehl` kennt keine Ziffern (nil) und bildet Return auf `.weiter` ab. Die Oberfläche sammelt Ziffern selbst und ruft bei Return `springe(zu:)` statt `.weiter`, wenn der Zahlenpuffer nicht leer ist.
10. **Maus:** Cursor nach 2 s Ruhe ausblenden (`NSCursor.setHiddenUntilMouseMoves(true)`). Klick = weiter und Rechtsklick = zurück gehören nicht zu `befehl` (nur Tasten); wer sie will, braucht eine durchsichtige Fläche über der Leinwand und `.rightMouseDown` im Monitor.
11. **Dev-Szenario:** Ein Startargument wie `-FundusPraesentation` muss die Integration in `Entwicklung.bekannt` (`Fundus/Debug/Entwicklung.swift`) eintragen, sonst meldet `dev-run.sh` eine WARNUNG (Exit 9). Zum Ansehen taugt die Demo-Bibliothek: Leinwand „Kampagne“ (Bereiche „1 Idee“, „2 Entwurf“, „3 Freigabe“) und „Pinnwand“ (Reihenfolge nach Leserichtung: Entwürfe, Freigabe, Material).
12. **Maske (Vorschlag):** Die Leinwand ist unendlich; ist das Seitenverhältnis des Bildschirms ein anderes als das der Folie, sind Nachbarfolien am Rand sichtbar. Abdunkeln außerhalb der Folie (Bildschirmrechteck der Folie = `rect · zoom + schwenk`, Form mit Even-Odd-Füllung) macht daraus echte Folien; als Wahl für den Nutzer, nicht als Vorgabe.

## 8. Selbsttests

`Werkzeuge/dev-run.sh --lebensdauer 480 -- -FundusSelbsttest <json>`; alle in `Fundus/Debug/SelbsttestsPraesentation.swift`, angemeldet in `gruppenLogikX()`. Reine Rechnung bis auf `…/Ablage` (Temp-Datenbank über `basisTestordner`) und `…/Bibliothek` (liest nur die Bibliothek der Selbsttest-Sitzung); nichts schreibt in UserDefaults, alles ist deterministisch (festes SplitMix64-Saatgut).

- `Praesentation/Folgen: Layouts …`: 26 Layouts (Raster 3×2 und 4×3 mit Rütteln, Zeile, Spalte, Treppen in beide Richtungen, flache Gefälle, Magazin, hohes Band links (zwei Fälle), gemischte Höhen, Titelzeile, überlappend, verschachtelt, Kette mit gemeinsamen Kanten, gleiche Rechtecke, nummerierter Innerer, 0,5-pt- und 5-pt-Überstand, Einzelbereich, doppelte ID, NaN/∞/zu klein), je in Eingabereihenfolge, umgekehrt und 8-mal gemischt.
- `…leer, ohne Bereiche (ganze Leinwand), unbrauchbar`: Ersatzfolie, unbrauchbares `gesamt` (zu schmal, NaN, `.null`, `.infinite`), negative Maße.
- `Praesentation/Nummerierung: …`: 30 erkannte und 32 abgelehnte Titel mit erwartetem Rest (darunter die Strich-/Doppelpunkt-Fälle ohne Leerraum).
- `…Nummern ordnen die nummerierten Plätze neu …` (8 Fälle: Titel vorn/Ende hinten, 9 vor 10, gleiche Nummer, Kapitelnummern, einzelne Nummer, Jahreszahl, Lücken, Nummer 0) und `…Titel („Folie n“ …)` (Namen, `anzeigetitel`, `nummer`, `id`, Rechteck).
- `…300 Zufallslayouts …`: Ergebnis unabhängig von der Eingabereihenfolge, keine doppelten IDs, Nummern 1 … n, Rechtecke wie die Bereiche, jeder weggefallene Bereich liegt in einem anderen und trägt keine Nummer.
- `Praesentation/Kamera: Einpassen …`: 11 von Hand gerechnete Fälle (Hoch-/Querformat, ultrabreit, Versatz, Rand, Grenzen 0,25 und 4, Rand-Klemmung, Normalform), eigene Zoomgrenzen, 10 Fälle für nil, Mitte/Ausschnitt; `…2000 Zufallsfälle …`: Rechteck mittig, Rand eingehalten, eine Achse genau, Zoomgrenzen, Rechteck im Ausschnitt.
- `Praesentation/Uebergang: Endpunkte …`: Endpunkte exakt, t geklemmt (±∞, NaN), Zoom logarithmisch, monoton, geometrisches Mittel, Rückweg, reines Schwenken gleichmäßig, reines Zoomen hält die Mitte, Easing (monoton, symmetrisch, flache Enden). `…Dauer …`: 0 ohne Bewegung, Grenzen, monoton, reduzierte Bewegung, Sekunden, unbrauchbare Kameras. `…400 Zufallspaare …`: Geradlinigkeit auf dem Bildschirm, Mitte auf der Strecke, kein Überschwingen, keine Sprünge, keine NaN.
- `Praesentation/Lenkung: …`: 12 Folien durchlaufen („1 / 12“ … „12 / 12“, `false` an den Enden), Sprünge geklemmt (auch `Int.min`/`Int.max`), leere und einzelne Folge, `beginnBei`; `…Tasten …`: 22 Tasten ± ⇧, alle mit ⌘/⌃/⌥ nil.
- `Praesentation/Ablage`: Bereiche über `Ablage.fuegeRahmen` in „falscher“ Reihenfolge angelegt, aus der Datenbank gelesen, Folgen, Kameras, Übergang, Lenkung bis „3 / 3“.
- `Praesentation/Bibliothek`: jede Leinwand der geöffneten Bibliothek (Demo oder, mit `--bibliothek-kopie`, die Kopie der echten): nur Zählungen und Invarianten, die Meldungen nennen nie Titel. Nur in der Demo (`DemoBibliothek.erwarteteZahlen`): feste Titel der drei Leinwände. Die Kopie der echten Bibliothek enthält zurzeit eine Leinwand ohne Bereiche (prüft den Weg „ganze Leinwand“); für Bereiche sorgen die Demo und die Zufallstests.
- `Praesentation/Leistung`: 2000 Bereiche unter 1 s (schnellster von 3 Läufen, Debug-Build; gemessen etwa 0,3 s Debug im Test-Gerüst, 50 ms optimiert).

## 9. Bekannte Grenzen

- **Reihenfolge ist eine Vermutung aus der Lage:** Zeilen nach 70 % senkrechter Überdeckung mit dem ersten Bereich der Zeile; Bereiche, die „eigentlich“ eine Spalte bilden, aber in der Höhe des Zeilenankers liegen, werden spaltenweise gelesen (Magazin). Wer es anders will, nummeriert die Titel („1 …“, „2 …“): Nummern gewinnen immer.
- `Rahmen.reihenfolge` zählt nur bei deckungsgleichen Rechtecken. Es gibt kein Umordnen der Folien per Ziehen; die Quelle der Wahrheit ist Lage + Titel.
- Nummern nur am Titelanfang, höchstens drei Ziffern je Teil, ASCII-Ziffern; Jahreszahlen und „Bereich 3“ zählen nicht. „12.03. Kick-off“ gilt als Nummer [12, 3].
- Ein verschachtelter Bereich ohne Nummer ist keine Folie; will man ihn einzeln zeigen, nummeriert man ihn („2 Detail“). Ragt der innere höchstens 1 pt über den äußeren hinaus, gilt er noch als enthalten.
- Kamera: Das Seitenverhältnis der Folie wird nicht erzwungen (kein 16:9-Ausschnitt), Nachbarfolien können am Rand sichtbar bleiben. Zoomgrenzen 0,25 … 4: Eine Folie breiter als 5328 pt oder höher als 3168 pt (bei 1440 × 900 und 6 % Rand) ragt über den Bildschirm hinaus; eine kleinere als 333 × 198 pt wird nur mit Zoom 4 gezeigt und füllt den Bildschirm nicht.
- Der Übergang rechnet mit EINEM Viewport; Größenänderung mitten in der Fahrt → neuer Übergang oder Schnitt (Abschnitt 7.3, Punkt 4).
- `folgen` vergleicht jeden Bereich mit jedem (Verschachtelung, O(n²)): bei 2000 Bereichen 50 ms optimiert. Reale Leinwände haben unter 100.
- Nicht gebaut: jede Oberfläche (Vollbild, Fortschrittsanzeige, Menü, Schnellzugriff), Bilder- oder PDF-Export der Folien, Redenotizen, Zeitsteuerung, Übergangsarten außer der Kamerafahrt.

## 10. Hinweise für Folgepakete

- **Kamera nie über `AppModell.einpassen` fahren** (Abschnitt 7.3, Punkt 3); `Praesentation.Kamera.einpassen` ist die reine Entsprechung ohne Seiteneffekt, mit anderem Rand (Anteil statt Punkte).
- Der HTML-Viewer-Export (`html-viewer/viewer-template.html`, Abschnitt „Präsentation“) nimmt die Bereiche in der Datenreihenfolge und 60 pt Rand und lehnt Leinwände ohne Bereiche ab. Wer die Reihenfolge angleichen will, sortiert beim Export mit `Praesentation.folgen` vor; das ist ein eigener Schritt (nicht Teil dieses Pakets).
- Für Tests der Oberfläche taugt `Praesentation.folgen(rahmen:)` mit festen Rechtecken (siehe `prLayouts` in `SelbsttestsPraesentation.swift`); die Kamera-Erwartungen dort sind von Hand gerechnet und rufen NIE `app.einpassen` auf (es speichert in die Datenbank).
- Ändert sich die Leinwandgröße oder der Zoomgrenzwert in `AppModell`, `Praesentation.minZoom`/`maxZoom` und den Test „Kamera: Einpassen“ (0,25/4 als Zahlen) mitziehen.
- Die Folie kennt nur `Rahmen`-Daten. Wer später Notizen je Folie will, hängt sie an `rahmenID` (nicht an `nummer`, die sich mit dem Titel ändert).
