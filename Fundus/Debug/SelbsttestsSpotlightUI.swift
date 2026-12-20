#if DEBUG
import AppKit
import SwiftUI
import Combine
import Foundation
@preconcurrency import CoreSpotlight

/// Selbsttests der Spotlight-Oberfläche (Paket U7): die Anbindung der App an die Fassade (Standard AUS, nichts im System-Index, nichts
/// in den Einstellungen), die Meldungen der echten App an die Fassade, der Einstellungsabschnitt (Texte, Größe, Hell und Dunkel) und die
/// Präsentations-Sperre. Angemeldet in `gruppenIntegration()`. Kein Test schaltet einen Opt-in in den echten Einstellungen ein: Der
/// einzige Test, der das echte Spotlight der Dev-App anfasst, läuft nur in der Demo, mit eigener Suite und eigener Domain-Wurzel
/// (`spotlightMitUmgebung`), und räumt am Ende auf.
extension Selbsttests {
    static func gruppeSpotlightUI() {
        registriere("Spotlight/UI: geöffnete App – die Fassade kennt die Sammlung, alles AUS, nichts im System-Index, keine Schlüssel in den Einstellungen") {
            let app = kontext.app
            let d = SpotlightDienst.gemeinsam
            var f: [String] = []
            guard let ort = app.dbOrt else { return "App ohne Sammlung" }
            if d.sammlung?.kennung != SpotlightLogik.sammlung(pfad: ort.path) { f.append("Fassade kennt die geöffnete Sammlung nicht (Anbindung in `oeffne(ort:)` fehlt?)") }
            if d.zugang !== app { f.append("Fassade erreicht die App nicht (`AppModell.shared`)") }
            if d.spotlightAktiv || d.vorschauenAktiv || d.intentsAktiv { f.append("ein Schalter ist an") }
            if SpotlightDienst.ersatz != nil { f.append("Ersatz-Dienst gesetzt: die App spräche nicht mit dem echten") }
            let index = SpotlightIndex.gemeinsam
            let gesendet = await index.gesendet, bilder = await index.vorschauenGesendet
            if gesendet != 0 || bilder != 0 { f.append("\(gesendet) Einträge (\(bilder) Bilder) in den System-Index gesendet, obwohl alles aus ist") }
            let schluessel = (UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]).keys
                .filter { $0.hasPrefix("spotlight") || $0.hasPrefix("intents") }.sorted()
            if !schluessel.isEmpty { f.append("Schlüssel in den Einstellungen der App: \(schluessel)") }
            if !d.registrierte().isEmpty { f.append("Register der Sammlungen nicht leer") }
            // Ausschalten ohne Wirkung: Meldungen der App und „App verlassen“ lösen bei AUS nichts aus.
            d.appVerlaesst(); d.inhaltGeaendert()
            try? await Task.sleep(nanoseconds: 300_000_000)
            if d.entprellAufgabe != nil { f.append("Abgleich geplant, obwohl Spotlight aus ist") }
            if await index.gesendet != 0 { f.append("nach appVerlaesst/inhaltGeaendert gesendet") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/UI: Änderungen der App erreichen die Fassade – Karten und Leinwände melden sich, Zoom und Schwenk nicht") {
            let app = kontext.app
            var n = 0
            let bestellung = app.aenderungen.sink { n += 1 }
            defer { bestellung.cancel() }
            app.eintraege = app.eintraege
            let nachKarten = n
            app.boards = app.boards
            let nachLeinwaenden = n
            app.zoom = app.zoom; app.schwenk = app.schwenk; app.auswahl = app.auswahl
            var f: [String] = []
            if nachKarten != 1 { f.append("Karten melden \(nachKarten)×") }
            if nachLeinwaenden != 2 { f.append("Leinwände melden nicht (\(nachLeinwaenden - nachKarten)×)") }
            if n != nachLeinwaenden { f.append("Zoom, Schwenk oder Auswahl melden \(n - nachLeinwaenden)×") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/UI: Integration mit der echten App – Einschalten indexiert im Hintergrund, Änderungen folgen als Unterschied, Ausschalten räumt auf (echtes Spotlight, nur Demo)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo: schreibt in den Spotlight-Index der Dev-App") }
            let app = kontext.app
            guard let ablage = app.ablage else { return "App ohne Ablage" }
            return await spotlightMitUmgebung("ui", system: true) { u in
                var f: [String] = []
                u.dienst.zugangErsatz = app                      // die ECHTE App statt der Nachbildung (Zugang, `aenderungen`, `boards` …)
                let alle = await ablage.spotlightZeilen()
                let zeilen = alle.count
                let erwartet = alle.filter { $0.art == .karte && $0.titel.hasPrefix("Konzept_final") }.count      // die Demo hat die Karte auf zwei Leinwänden
                if erwartet == 0 { return "Demo-Karte „Konzept_final“ fehlt" }
                u.dienst.sammlungGeoeffnet(ablage: ablage)
                if u.dienst.spotlightAktiv { return "frische Suite, aber Spotlight an" }
                u.dienst.entprellSekunden = 0.3
                func warteGesendet(_ ziel: Int) async -> Int {
                    for _ in 0..<48 {
                        let n = await u.index.gesendet
                        if n == ziel { return n }
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                    return await u.index.gesendet
                }
                let titel = "title == \"Konzept_final*\"c"

                // Einschalten: voller Aufbau im Hintergrund, Meldung „n Einträge indexiert.“, Treffer im System
                u.dienst.setzeSpotlightAktiv(true)
                await u.dienst.warteAufPflege()
                if u.dienst.status != "\(zeilen) Einträge indexiert." { f.append("Meldung nach dem Aufbau: \(u.dienst.status ?? "nil") statt „\(zeilen) Einträge indexiert.“") }
                let gesendet = await u.index.gesendet
                if gesendet != zeilen { f.append("\(gesendet) Einträge gesendet statt \(zeilen)") }
                if await u.index.vorschauenGesendet != 0 { f.append("Vorschaubilder ohne Unterschalter") }
                let treffer = await spotlightWarte(titel, erwartet: erwartet)
                if treffer != erwartet { f.append("Titel „Konzept_final“ im Index: \(treffer) Treffer statt \(erwartet)") }

                // Änderung in der App: eine leere Leinwand umbenennen → nur diese eine Zeile geht an Spotlight; zurück → wieder eine
                let leer = app.boards.last
                if let leer {
                    let alt = leer.name
                    app.benenneLeinwand(leer.id, alt + " (Spotlight-Test)")
                    let nachUmbenennen = await warteGesendet(zeilen + 1)
                    if nachUmbenennen != zeilen + 1 { f.append("Umbenennen: \(nachUmbenennen - zeilen) Zeilen gesendet statt 1") }
                    app.benenneLeinwand(leer.id, alt)
                    let zurueck = await warteGesendet(zeilen + 2)
                    if zurueck != zeilen + 2 { f.append("Zurückbenennen: \(zurueck - zeilen - 1) Zeilen gesendet statt 1") }
                    await u.dienst.warteAufPflege()
                    if u.dienst.status != "\(zeilen) Einträge indexiert." { f.append("Meldung nach dem Unterschied: \(u.dienst.status ?? "nil")") }
                } else { f.append("keine Leinwand") }
                if app.boards.last?.name != leer?.name { f.append("Leinwandname nicht zurückgesetzt") }

                // Ausschalten: Index der Sammlung weg, Meldung, nichts bleibt
                u.dienst.setzeSpotlightAktiv(false)
                await u.dienst.warteAufPflege()
                let danach = await spotlightWarte(titel, erwartet: 0)
                if danach != 0 { f.append("nach dem Ausschalten noch \(danach) Treffer") }
                if u.dienst.status?.contains("gelöscht") != true { f.append("Meldung nach dem Ausschalten: \(u.dienst.status ?? "nil")") }
                // Die ECHTE Fassade der App blieb die ganze Zeit aus und unberührt.
                if await SpotlightIndex.gemeinsam.gesendet != 0 { f.append("der Index der App wurde berührt") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/UI: Präsentation – kein Treffer öffnet etwas, keine Aktion legt etwas ab; danach geht es wieder") {
            await spotlightMitUmgebung("praesentation", system: false) { u in
                guard let lib = await spotlightBibliothek(u.ordner.appendingPathComponent("lib"), token: u.token, zugang: u.zugang) else { return "Testbibliothek nicht anlegbar" }
                let z = u.zugang
                let kennung = spotlightKennung(lib)
                var f: [String] = []
                SpotlightDienst.ersatz = u.dienst
                defer { SpotlightDienst.ersatz = nil }
                await spotlightOeffne(u, lib)
                u.dienst.setzeIntentsAktiv(true)
                z.praesentiert = true
                do { _ = try await u.dienst.fuerAktion(); f.append("Aktion während der Präsentation nicht abgelehnt") }
                catch FundusIntentFehler.praesentation {} catch { f.append("falscher Fehler: \(error)") }
                u.dienst.oeffneTreffer(.karte(sammlung: kennung, board: 1, id: lib.karten[0]))
                for _ in 0..<20 where z.exportMeldung == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
                if z.exportMeldung?.contains("Präsentation") != true { f.append("keine Meldung: \(z.exportMeldung ?? "nil")") }
                if !z.gezeigt.isEmpty || !z.boardWechsel.isEmpty || z.vorn != 0 || !z.importe.isEmpty { f.append("während der Präsentation etwas getan") }
                try? await Task.sleep(nanoseconds: 400_000_000)
                if !z.gezeigt.isEmpty { f.append("der Klick wurde nachgeholt") }
                z.praesentiert = false
                z.exportMeldung = nil
                u.dienst.oeffneTreffer(.karte(sammlung: kennung, board: 1, id: lib.karten[2]))      // anderes Ziel: der doppelte Klick wird nicht verschluckt
                for _ in 0..<40 where z.gezeigt.isEmpty { try? await Task.sleep(nanoseconds: 100_000_000) }
                if z.gezeigt.count != 1 { f.append("nach der Präsentation: \(z.gezeigt.count) Karten gezeigt statt 1") }
                do { _ = try await u.dienst.fuerAktion() } catch { f.append("Aktion nach der Präsentation abgelehnt: \(error)") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/UI: Einstellungen – Erklärung nennt, was übergeben wird und was nie; Netz-Hinweis der Kurzbefehle; Größe und beide Erscheinungen") {
            let app = kontext.app
            var f: [String] = []
            func nenntAlles(_ text: String, _ woerter: [String], _ wo: String) {
                for w in woerter where !text.contains(w) { f.append("\(wo): „\(w)“ fehlt") }
            }
            let spotlight = ([SpotlightTexte.spotlightErklaerung] + SpotlightTexte.spotlightFakten.map(\.text)).joined(separator: " ")
            nenntAlles(spotlight, ["Titel", "Schlagworte", "Kurzbeschreibung", "Volltext", "Dateipfade", "Sperrbildschirm", "90 Tage", "Ausschalten", "⌘Leertaste"], "Spotlight-Text")
            nenntAlles(SpotlightTexte.vorschauDetail, ["256 px", "lesbare Teile", "neu auf", "Nur zusammen mit"], "Vorschau-Text")
            nenntAlles(SpotlightTexte.kurzbefehlFakten.map(\.text).joined(separator: " "), ["aus dem Netz", "Kurzbefehle-App", "nur mit einem Hinweis", "nie den Inhalt"], "Kurzbefehl-Text")
            nenntAlles(SpotlightTexte.fuss, ["zunächst ausgeschaltet", "Spotlight-Index dieses Macs", "nichts an Dritte"], "Fußnote")
            if SpotlightTexte.spotlightFakten.contains(where: { $0.symbol.isEmpty }) { f.append("Fakt ohne Symbol") }
            // Der Fehlertext der Aktionen nennt den Abschnitt, wie er heißt.
            if String(localized: FundusIntentFehler.ausgeschaltet.localizedStringResource).contains("Systemintegration") { f.append("Fehlertext nennt noch „Systemintegration“") }
            // Standardzustand der Oberfläche: alle Schalter aus
            let d = SpotlightDienst.gemeinsam
            if d.spotlightAktiv || d.vorschauenAktiv || d.intentsAktiv { f.append("Schalter nicht aus") }
            for (name, erscheinung) in [("Hell", NSAppearance.Name.aqua), ("Dunkel", .darkAqua)] {
                let ansicht = NSHostingView(rootView: SpotlightAbschnitt(dienst: d).environmentObject(app).frame(width: 512).fixedSize(horizontal: false, vertical: true))
                ansicht.appearance = NSAppearance(named: erscheinung)
                ansicht.layoutSubtreeIfNeeded()
                let g = ansicht.fittingSize
                if g.width > 512.5 { f.append("\(name): \(Int(g.width)) pt breit (Fenster 560, Ränder 24)") }
                if g.height < 400 || g.height > 1500 { f.append("\(name): \(Int(g.height)) pt hoch") }
            }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
