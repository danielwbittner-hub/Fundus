#if DEBUG
import AppKit
import Foundation

/// Selbsttests der Präsentation (Paket U4, Vollbild-Modus): die reine Tastentabelle (Rücktaste löscht nie), der Zustandsautomat auf der
/// Demo ohne Vollbild (Start, weiter/zurück mit Anschlag, Zahl + Return, Bild schwarz, Hilfe, Esc stellt alles exakt her, die gespeicherte
/// Kamera bleibt unberührt) und der Fehlerfall ohne Bereiche. Angemeldet in `gruppenIntegration()`. Die Läufe mit der geöffneten Bibliothek
/// laufen nur auf der Demo (nicht mit `--bibliothek-kopie`: sie wechseln die Leinwand) und stellen Leinwand und Zustand wieder her.
extension Selbsttests {
    /// Führt `lauf` auf der Leinwand `id` aus und kehrt danach zur vorigen zurück. `aktivBoard` wechselt sofort, der Inhalt erst nach dem
    /// Laden: Darum wird gewartet, bis sich die Objekte der Leinwand geändert haben (und beim Zurückkehren wieder dieselben sind).
    @MainActor private static func aufLeinwand(_ id: Int, _ lauf: () async -> String?) async -> String? {
        let app = kontext.app, ursprung = app.aktivBoard
        func stand() -> [[Int]] { [app.eintraege.map(\.id), app.rahmenListe.map(\.id), app.notizen.map(\.id)] }
        let vorher = stand()
        if ursprung != id {
            app.wechsleBoard(id)
            guard await Entwicklung.warte("Leinwand \(id)", 5, { app.aktivBoard == id && stand() != vorher }) else { return "Leinwand \(id) nicht geladen" }
        }
        let ergebnis = await lauf()
        if ursprung != id {
            app.wechsleBoard(ursprung)
            await Entwicklung.warte("Leinwand \(ursprung)", 5) { app.aktivBoard == ursprung && stand() == vorher }
        }
        return ergebnis
    }

    static func gruppePraesentationUI() {
        registriere("Präsentation/UI: Tastentabelle – Rücktaste ist „zurück“ und nie Löschen, Ziffern/Return/„?“/Esc, ⌘-Kombinationen") {
            typealias E = PraesentationEingabe
            func a(_ taste: UInt16, _ z: String = "", umschalt: Bool = false, hilfe: Bool = false, zahl: Bool = false) -> E.Aktion {
                E.aktion(taste: taste, zeichen: z, umschalt: umschalt, hilfeOffen: hilfe, zahlOffen: zahl)
            }
            var fehler: [String] = []
            func erwarte(_ ist: E.Aktion, _ soll: E.Aktion, _ was: String) { if ist != soll { fehler.append("\(was): \(ist) statt \(soll)") } }
            erwarte(a(51), .befehl(.zurueck), "Rücktaste")
            erwarte(a(51, "\u{7F}"), .befehl(.zurueck), "Rücktaste mit Zeichen")
            erwarte(a(51, zahl: true), .ziffernEntfernen, "Rücktaste mit angefangener Zahl")
            erwarte(a(124), .befehl(.weiter), "→"); erwarte(a(125), .befehl(.weiter), "↓")
            erwarte(a(123), .befehl(.zurueck), "←"); erwarte(a(126), .befehl(.zurueck), "↑")
            erwarte(a(49, " "), .befehl(.weiter), "Leertaste"); erwarte(a(49, " ", umschalt: true), .befehl(.zurueck), "⇧ Leertaste")
            erwarte(a(115), .befehl(.erste), "Pos 1"); erwarte(a(119), .befehl(.letzte), "Ende")
            erwarte(a(11, "b"), .befehl(.schwarz), "B"); erwarte(a(47, "."), .befehl(.schwarz), "„.“")
            erwarte(a(53), .befehl(.beenden), "Esc")
            erwarte(a(36), .befehl(.weiter), "Return ohne Zahl"); erwarte(a(36, zahl: true), .springe, "Return mit Zahl")
            erwarte(a(76, zahl: true), .springe, "Enter mit Zahl")
            erwarte(a(53, zahl: true), .ignoriert, "Esc mit angefangener Zahl (verwirft nur die Zahl)")
            erwarte(a(18, "1"), .ziffer("1"), "Ziffer 1"); erwarte(a(29, "0"), .ziffer("0"), "Ziffer 0")
            erwarte(a(44, "?", umschalt: true), .hilfeZeigen, "?")
            erwarte(a(53, hilfe: true), .hilfeSchliessen, "Esc bei offener Hilfe"); erwarte(a(44, "?", hilfe: true), .hilfeSchliessen, "? bei offener Hilfe")
            erwarte(a(124, hilfe: true), .ignoriert, "→ bei offener Hilfe"); erwarte(a(51, hilfe: true), .ignoriert, "Rücktaste bei offener Hilfe")
            erwarte(a(0, "a"), .ignoriert, "unbelegte Taste")
            for (z, soll) in [("q", E.Systemtaste.system), ("h", .system), ("m", .system), ("w", .beenden), ("v", .verschlucken), ("z", .verschlucken),
                              ("\u{7F}", .verschlucken), ("p", .verschlucken), ("f", .verschlucken)] where E.systemtaste(zeichen: z, control: false) != soll {
                fehler.append("⌘\(z): \(E.systemtaste(zeichen: z, control: false)) statt \(soll)")
            }
            if E.systemtaste(zeichen: "f", control: true) != .system { fehler.append("⌃⌘F gehört dem System (Vollbild verlassen)") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Präsentation/UI: Zustandsautomat auf der Demo (Leinwand 2) – Start ab Bereich, Anschläge, Zahl, schwarz, Hilfe, Rücktaste, Esc stellt exakt her") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil, let ablage = app.ablage,
                  app.boards.contains(where: { $0.id == 2 }) else { return ueberspringe("keine Demo-Bibliothek mit Leinwand 2") }
            return await aufLeinwand(2) {
            let folgen = Praesentation.folgen(rahmen: app.rahmenListe, gesamt: app.inhaltRechteck())
            guard folgen.count >= 3, let karte = app.eintraege.first else { return "Leinwand 2 hat \(folgen.count) Folien (erwartet mindestens 3)" }
            var fehler: [String] = []

            let kameraOriginal = await ablage.kamera(board: 2)
            // Ein bekannter Ausgangszustand, den Esc exakt wiederherstellen muss.
            let kamera0 = Praesentation.Kamera(zoom: 0.8, schwenk: CGSize(width: 120, height: -40))
            app.zoom = kamera0.zoom; app.schwenk = kamera0.schwenk
            app.sichereKamera()
            let auswahl0 = Auswahl.karte(karte.id), markierung0: Set<Auswahl> = [.karte(karte.id)], aktiv0 = folgen[2].rahmenID
            app.auswahl = auswahl0; app.markierung = markierung0; app.aktiverRahmen = aktiv0
            app.hervorhebung = [karte.id]; app.symbolFilter = nil
            let anzahlKarten = app.eintraege.count, meldung0 = app.exportMeldung
            await Entwicklung.pause(0.5)   // die Speicher-Aufgabe der Kamera abwarten
            let dbKamera0 = await ablage.kamera(board: 2)
            func nahe(_ a: Praesentation.Kamera, _ b: Praesentation.Kamera) -> Bool {
                abs(a.zoom - b.zoom) < 1e-6 && abs(a.schwenk.width - b.schwenk.width) < 1e-3 && abs(a.schwenk.height - b.schwenk.height) < 1e-3
            }
            @MainActor func soll(_ i: Int) -> Praesentation.Kamera? { .einpassen(folgen[i].rechteck, in: CGRect(origin: .zero, size: app.leinwandGroesse)) }
            @MainActor func steht(_ i: Int) -> Bool { app.praesentation?.index == i && soll(i).map { nahe(.init(zoom: app.zoom, schwenk: app.schwenk), $0) } == true }
            @MainActor func gehe(_ taste: UInt16, _ z: String = "", umschalt: Bool = false) async {
                _ = app.praesentationTaste(taste: taste, zeichen: z, umschalt: umschalt)
                await Entwicklung.warte("Kamerafahrt", 3, leise: true) { app.praesentation.map { l in soll(l.index).map { nahe(.init(zoom: app.zoom, schwenk: app.schwenk), $0) } ?? true } ?? true }
            }
            @MainActor func pruefe(_ was: String, index i: Int) { if !steht(i) { fehler.append("\(was): Folie \(app.praesentation.map { $0.index + 1 } ?? 0) / Kamera falsch, erwartet \(i + 1)") } }

            // Start ab dem zweiten Bereich.
            if app.praesentationTaste(taste: 124, zeichen: "", umschalt: false) { fehler.append("Taste ohne Präsentation wurde verbraucht") }
            guard app.startePraesentation(ab: folgen[1].rahmenID, vollbild: false) else { return "Start ab Bereich 2 wurde abgelehnt" }
            pruefe("Start ab Bereich 2", index: 1)
            if app.praesentation?.anzahl != folgen.count { fehler.append("Folienzahl \(app.praesentation?.anzahl ?? -1) statt \(folgen.count)") }
            if app.chromeSichtbar { fehler.append("Chrome nach dem Start sichtbar") }
            if app.auswahl != nil || !app.markierung.isEmpty || app.aktiverRahmen != nil || app.hervorhebung != nil { fehler.append("Auswahl/Markierung/aktiver Bereich/Hervorhebung nicht neutral") }
            if !HauptAnsicht.ueberlagerungOffen(app) { fehler.append("`ueberlagerungOffen` meldet während der Präsentation nichts") }
            if app.praesentationMerker?.ruhezustandSperre == nil { fehler.append("keine Ruhezustandssperre") }
            if app.praesentationVollbild != .keiner { fehler.append("Vollbild-Zustand \(app.praesentationVollbild) trotz vollbild: false") }
            if app.startePraesentation(vollbild: false) { fehler.append("zweiter Start wurde angenommen") }
            pruefe("nach zweitem Start", index: 1)

            await gehe(115); pruefe("Pos 1", index: 0)
            await gehe(123); pruefe("← am Anfang bleibt stehen", index: 0)
            await gehe(124); pruefe("→", index: 1)
            await gehe(49, " "); pruefe("Leertaste", index: 2)
            await gehe(125); pruefe("↓ am Ende bleibt stehen (kein Umlauf, kein Ende)", index: 2)
            if app.praesentation == nil {
                await ablage.setzeKamera(board: 2, zoom: kameraOriginal.zoom, x: kameraOriginal.x, y: kameraOriginal.y)
                return "die Präsentation endete am letzten Folienende"
            }
            await gehe(49, " ", umschalt: true); pruefe("⇧ Leertaste", index: 1)
            await gehe(119); pruefe("Ende", index: 2)
            // Zahl + Return, Rücktaste in der Zahl, Zahl über der Anzahl, Zahl 0.
            _ = app.praesentationTaste(taste: 18, zeichen: "1", umschalt: false)
            if app.praesentationZahl != "1" { fehler.append("Ziffer nicht im Puffer: „\(app.praesentationZahl)“") }
            _ = app.praesentationTaste(taste: 51, zeichen: "\u{7F}", umschalt: false)
            if !app.praesentationZahl.isEmpty || app.praesentation?.index != 2 { fehler.append("Rücktaste in der Zahl blätterte oder löschte die Ziffer nicht") }
            _ = app.praesentationTaste(taste: 19, zeichen: "2", umschalt: false); await gehe(36); pruefe("2 + Return", index: 1)
            if !app.praesentationZahl.isEmpty { fehler.append("Puffer nach Return nicht leer") }
            for z in ["9", "9", "9", "9", "9"] { _ = app.praesentationTaste(taste: 25, zeichen: z, umschalt: false) }
            if app.praesentationZahl.count != 4 { fehler.append("Zahlenpuffer nicht auf 4 Stellen begrenzt: „\(app.praesentationZahl)“") }
            await gehe(36); pruefe("9999 + Return klemmt auf die letzte Folie", index: folgen.count - 1)
            _ = app.praesentationTaste(taste: 29, zeichen: "0", umschalt: false); await gehe(36); pruefe("0 + Return klemmt auf die erste Folie", index: 0)
            // Bild schwarz: Umschalter; jede Bewegung hebt es auf.
            _ = app.praesentationTaste(taste: 11, zeichen: "b", umschalt: false)
            if !app.praesentationSchwarz { fehler.append("B schaltet nicht schwarz") }
            _ = app.praesentationTaste(taste: 11, zeichen: "B", umschalt: true)
            if app.praesentationSchwarz { fehler.append("zweites B hebt schwarz nicht auf") }
            _ = app.praesentationTaste(taste: 11, zeichen: "b", umschalt: false); await gehe(124)
            if app.praesentationSchwarz { fehler.append("→ hebt schwarz nicht auf") }
            pruefe("→ aus schwarz", index: 1)
            // Hilfe: „?“ zeigt, Esc schließt zuerst die Hilfe (und beendet nicht), Tasten sind darin gesperrt.
            _ = app.praesentationTaste(taste: 44, zeichen: "?", umschalt: true)
            if !app.praesentationHilfe { fehler.append("? zeigt die Hilfe nicht") }
            _ = app.praesentationTaste(taste: 124, zeichen: "", umschalt: false)
            if app.praesentation?.index != 1 { fehler.append("→ blätterte bei offener Hilfe") }
            _ = app.praesentationTaste(taste: 53, zeichen: "", umschalt: false)
            if app.praesentationHilfe || app.praesentation == nil { fehler.append("Esc schloss nicht nur die Hilfe") }
            // Rücktaste = zurück, löscht nie: keine Löschfrage, keine Karte weniger.
            app.auswahl = nil
            await gehe(51, "\u{7F}"); pruefe("Rücktaste", index: 0)
            if app.loeschKandidat != nil || app.loeschMehrere || app.eintraege.count != anzahlKarten { fehler.append("Rücktaste löschte oder fragte nach dem Löschen") }
            // Größenänderung des Fensters: die Folie wird neu eingepasst (harter Schnitt).
            let groesse = app.leinwandGroesse
            app.leinwandGroesse = CGSize(width: groesse.width * 0.7, height: groesse.height * 0.7)
            app.zeigeFolie(animiert: false)
            pruefe("kleinere Leinwand", index: 0)
            app.leinwandGroesse = groesse; app.zeigeFolie(animiert: false)
            pruefe("Leinwand wieder groß", index: 0)

            // Ende: alles exakt wie vorher; die gespeicherte Kamera wurde nie angefasst.
            _ = app.praesentationTaste(taste: 53, zeichen: "", umschalt: false)
            if app.praesentation != nil { fehler.append("Esc beendet nicht") }
            if !nahe(.init(zoom: app.zoom, schwenk: app.schwenk), kamera0) { fehler.append("Kamera nicht wiederhergestellt: \(app.zoom) \(app.schwenk)") }
            if app.auswahl != auswahl0 || app.markierung != markierung0 || app.aktiverRahmen != aktiv0 { fehler.append("Auswahl/Markierung/aktiver Bereich nicht wiederhergestellt") }
            if app.hervorhebung != [karte.id] { fehler.append("Hervorhebung nicht wiederhergestellt") }
            if !app.chromeSichtbar { fehler.append("Chrome nicht wieder sichtbar") }
            if app.praesentationMerker != nil || app.praesentationSchwarz || app.praesentationHilfe || !app.praesentationZahl.isEmpty { fehler.append("Rest-Zustand nach dem Ende") }
            if app.praesentationVollbild != .keiner { fehler.append("Vollbild-Zustand \(app.praesentationVollbild) nach dem Ende") }
            if HauptAnsicht.ueberlagerungOffen(app) { fehler.append("`ueberlagerungOffen` meldet nach dem Ende noch etwas") }
            app.beendePraesentation()   // idempotent
            if app.exportMeldung != meldung0 { fehler.append("Meldung geändert: \(app.exportMeldung ?? "nil")") }
            await Entwicklung.pause(0.5)
            let dbKamera1 = await ablage.kamera(board: 2)
            if dbKamera1 != dbKamera0 { fehler.append("gespeicherte Kamera geändert: \(dbKamera0) → \(dbKamera1)") }
            // Aufräumen für die folgenden Tests: auch die gespeicherte Kamera der Demo bekommt ihren alten Wert zurück.
            app.auswahl = nil; app.markierung = []; app.aktiverRahmen = nil; app.hervorhebung = nil
            await ablage.setzeKamera(board: 2, zoom: kameraOriginal.zoom, x: kameraOriginal.x, y: kameraOriginal.y)
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("Präsentation/UI: ohne Bereiche (leere Leinwand 3) – kein Start, Hinweis „Lege Bereiche an …“, nichts verändert") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil, app.boards.contains(where: { $0.id == 3 }) else { return ueberspringe("keine Demo-Bibliothek mit Leinwand 3") }
            return await aufLeinwand(3) {
            var fehler: [String] = []
            guard app.eintraege.isEmpty, app.rahmenListe.isEmpty, app.notizen.isEmpty else { return "Leinwand 3 ist nicht leer" }
            let meldung0 = app.exportMeldung
            app.exportMeldung = nil
            let (zoom0, schwenk0) = (app.zoom, app.schwenk)
            if app.startePraesentation(vollbild: false) { fehler.append("Start auf leerer Leinwand wurde angenommen") }
            if app.praesentation != nil || app.praesentationMerker != nil { fehler.append("Zustand trotz abgelehntem Start") }
            if !(app.exportMeldung ?? "").contains("Bereiche") { fehler.append("kein Hinweis: „\(app.exportMeldung ?? "nil")“") }
            if !app.chromeSichtbar || app.zoom != zoom0 || app.schwenk != schwenk0 { fehler.append("Chrome oder Kamera durch den abgelehnten Start geändert") }
            app.exportMeldung = meldung0
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }
}
#endif
