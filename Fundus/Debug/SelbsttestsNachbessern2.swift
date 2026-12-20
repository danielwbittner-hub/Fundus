#if DEBUG
import SwiftUI
import Foundation

/// Selbsttests der Nachbesserung nach der Prüfung von 1.3 (Paket 39): Sichtbereichs-Auswahl, Größenbremse des Exports, Verschieben
/// einer großen Markierung, Hervorhebung auf anderen Leinwänden, Zurücksetzen der Sammlungen beim Bibliothekswechsel, Texte der Sheets.
/// Angemeldet in `gruppenIntegration()`. Verändert nur Speicherzustand und stellt ihn wieder her (nichts wird gespeichert).
extension Selbsttests {
    static func gruppeNachbessernUI() {
        registriere("Nachbessern 39: Sichtbereich – Ausschnitt in Leinwandkoordinaten, Rand, nil bei unbrauchbaren Werten, Treffer an der Kante") {
            var f: [String] = []
            let fenster = CGSize(width: 1000, height: 800)
            if let a = Sichtbereich.ausschnitt(fenster: fenster, zoom: 1, schwenk: .zero) {
                if a != CGRect(x: -500, y: -400, width: 2000, height: 1600) { f.append("Ausschnitt bei Zoom 1: \(a)") }
            } else { f.append("Ausschnitt bei Zoom 1 ist nil") }
            // Zoom 2, Schwenk (−300, −200): sichtbar x 150…650, y 100…500, dazu je Seite die halbe Fenstergröße (250 × 200).
            if let a = Sichtbereich.ausschnitt(fenster: fenster, zoom: 2, schwenk: CGSize(width: -300, height: -200)) {
                if a != CGRect(x: -100, y: -100, width: 1000, height: 800) { f.append("Ausschnitt bei Zoom 2: \(a)") }
            } else { f.append("Ausschnitt bei Zoom 2 ist nil") }
            // Umkehrprobe: Ein Leinwandpunkt p erscheint bei p·zoom + schwenk; liegt er im Fenster, liegt er im Ausschnitt ohne Rand.
            for (zoom, sw) in [(0.25, CGSize(width: 40, height: -30)), (1.0, CGSize(width: -2000, height: 500)), (4.0, CGSize(width: -9000, height: -3000))] {
                guard let a = Sichtbereich.ausschnitt(fenster: fenster, zoom: zoom, schwenk: sw, rand: 0) else { f.append("nil bei Zoom \(zoom)"); continue }
                for (bx, by) in [(0.0, 0.0), (999.0, 799.0), (500.0, 400.0)] {
                    let p = CGPoint(x: (bx - sw.width) / zoom, y: (by - sw.height) / zoom)
                    if !a.insetBy(dx: -0.001, dy: -0.001).contains(p) { f.append("Fensterpunkt (\(bx), \(by)) bei Zoom \(zoom) fehlt im Ausschnitt") }
                }
            }
            let schlecht: [(CGSize, Double, CGSize)] = [(.zero, 1, .zero), (fenster, 0, .zero), (fenster, -1, .zero), (fenster, Double.nan, .zero),
                                                       (fenster, Double.infinity, .zero), (fenster, 1, CGSize(width: CGFloat.nan, height: 0)), (fenster, 1, CGSize(width: 0, height: CGFloat.infinity))]
            for (i, s) in schlecht.enumerated() where Sichtbereich.ausschnitt(fenster: s.0, zoom: s.1, schwenk: s.2) != nil { f.append("Fall \(i) müsste nil liefern") }
            let a = CGRect(x: 0, y: 0, width: 100, height: 100)
            if !Sichtbereich.beruehrt(nil, CGRect(x: 1e9, y: 1e9, width: 1, height: 1)) { f.append("nil muss alles durchlassen") }
            if !Sichtbereich.beruehrt(a, CGRect(x: 99, y: 99, width: 50, height: 50)) { f.append("überlappendes Objekt fehlt") }
            if !Sichtbereich.beruehrt(a, CGRect(x: -500, y: -500, width: 1000, height: 1000)) { f.append("umschließendes Objekt fehlt (große Mappe)") }
            if Sichtbereich.beruehrt(a, CGRect(x: 101, y: 0, width: 50, height: 50)) { f.append("entferntes Objekt gezeichnet") }
            if Sichtbereich.beruehrt(a, CGRect(x: 0, y: -80, width: 50, height: 50)) { f.append("Objekt oberhalb gezeichnet") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Nachbessern 39: Exportgröße – volle Auflösung, gekürzt, zu groß; Grenzen von Kante und Pixeln, Hinweistext") {
            var f: [String] = []
            func erwarte(_ g: CGSize, _ soll: Exportgroesse.Ergebnis, _ name: String) {
                let ist = Exportgroesse.skala(fuer: g)
                if ist != soll { f.append("\(name): \(ist) statt \(soll)") }
            }
            erwarte(CGSize(width: 1000, height: 1000), .voll(2), "klein")
            erwarte(CGSize(width: 0, height: 0), .voll(2), "leer")
            erwarte(CGSize(width: 10_000, height: 10_000), .gekuerzt(skala: 0.8), "100 Mpx")
            erwarte(CGSize(width: 100_000, height: 100_000), .zuGross, "riesig")
            if case .gekuerzt(let s) = Exportgroesse.skala(fuer: CGSize(width: 40_000, height: 1000)), abs(s - 16_384.0 / 40_000) > 1e-9 { f.append("Kantengrenze: \(s)") }
            // Eigenschaft: Was gerendert wird, überschreitet weder Kante noch Pixelzahl.
            for (w, h) in [(300.0, 200.0), (4000, 3000), (8192, 8192), (20_000, 500), (9000, 9000), (30_000, 30_000), (500, 60_000)] {
                guard let s = Exportgroesse.skala(fuer: CGSize(width: w, height: h)).skala else { continue }
                if w * s > Exportgroesse.hoechstKante + 0.5 || h * s > Exportgroesse.hoechstKante + 0.5 || w * s * h * s > Exportgroesse.hoechstPixel * 1.0001 {
                    f.append("\(Int(w))×\(Int(h)) bei Skala \(s) überschreitet die Grenze")
                }
                if s > 2 || s < Exportgroesse.kleinsteSkala { f.append("Skala \(s) außerhalb des erlaubten Bereichs") }
            }
            let hinweis = Exportgroesse.hinweis(.gekuerzt(skala: 0.8))
            if !hinweis.contains("40 %") || !hinweis.contains("Zu groß") { f.append("Hinweis: „\(hinweis)“") }
            if !Exportgroesse.hinweis(.voll(2)).isEmpty || !Exportgroesse.hinweis(.zuGross).isEmpty { f.append("Hinweis ohne Kürzung muss leer sein") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Nachbessern 39: Markierung verschieben – Karten, Notizen, Mappen samt Inhalt wie der Einzelschritt, Doppelte nur einmal, Stapel unverändert") {
            let app = kontext.app
            let karten0 = app.eintraege, notizen0 = app.notizen, ordner0 = app.ordnerListe, markierung0 = app.markierung
            defer { app.eintraege = karten0; app.notizen = notizen0; app.ordnerListe = ordner0; app.markierung = markierung0 }
            var f: [String] = []
            guard !karten0.isEmpty else { return nil }
            // Markiert: die ersten Karten, die erste Notiz, die erste Mappe (falls es sie gibt); eine Karte der Mappe zusätzlich selbst.
            var m: Set<Auswahl> = Set(karten0.prefix(3).map { .karte($0.id) })
            if let n = notizen0.first { m.insert(.notiz(n.id)) }
            if let o = ordner0.first {
                m.insert(.ordner(o.id))
                if let drin = karten0.first(where: { $0.ordnerID == o.id }) { m.insert(.karte(drin.id)) }
            }
            // Vergleichsrechnung: wer verschoben wird, steht fest – sonst bewegt sich nichts.
            let ordnerIDs = Set(ordner0.filter { m.contains(.ordner($0.id)) }.map(\.id))
            func sollKarte(_ e: Eintrag) -> Bool { m.contains(.karte(e.id)) || (e.ordnerID.map(ordnerIDs.contains) ?? false) }
            func sollNotiz(_ n: Notiz) -> Bool { m.contains(.notiz(n.id)) || (n.ordnerID.map(ordnerIDs.contains) ?? false) }
            app.markierung = m
            app.verschiebeMarkierung(dx: 13, dy: -7)
            for (v, n) in zip(karten0, app.eintraege) {
                let dx = sollKarte(v) ? 13.0 : 0, dy = sollKarte(v) ? -7.0 : 0
                if n.id != v.id || abs(n.x - (v.x + dx)) > 1e-9 || abs(n.y - (v.y + dy)) > 1e-9 { f.append("Karte \(v.id): (\(n.x), \(n.y)) statt (\(v.x + dx), \(v.y + dy))") }
            }
            for (v, n) in zip(notizen0, app.notizen) {
                let dx = sollNotiz(v) ? 13.0 : 0, dy = sollNotiz(v) ? -7.0 : 0
                if n.id != v.id || abs(n.x - (v.x + dx)) > 1e-9 || abs(n.y - (v.y + dy)) > 1e-9 { f.append("Notiz \(v.id): (\(n.x), \(n.y)) statt (\(v.x + dx), \(v.y + dy))") }
            }
            for (v, n) in zip(ordner0, app.ordnerListe) {
                let dx = ordnerIDs.contains(v.id) ? 13.0 : 0, dy = ordnerIDs.contains(v.id) ? -7.0 : 0
                if n.id != v.id || abs(n.x - (v.x + dx)) > 1e-9 || abs(n.y - (v.y + dy)) > 1e-9 { f.append("Mappe \(v.id): (\(n.x), \(n.y)) statt (\(v.x + dx), \(v.y + dy))") }
            }
            if app.eintraege.count != karten0.count || app.notizen.count != notizen0.count || app.ordnerListe.count != ordner0.count { f.append("Anzahl geändert") }
            // Doppelte IDs (beschädigte Daten) dürfen nicht abstürzen.
            if let erste = karten0.first {
                app.eintraege = karten0 + [erste]; app.markierung = [.karte(erste.id)]
                app.verschiebeMarkierung(dx: 1, dy: 1)
            }
            return f.isEmpty ? nil : f.prefix(6).joined(separator: "; ")
        }

        registriere("Nachbessern 39: Hervorhebung – der Zähler „auf anderen Leinwänden“ wird mit der Hervorhebung zurückgesetzt") {
            let app = kontext.app
            let vorher = (app.hervorhebung, app.hervorhebungAnderswo, app.suchtext)
            defer { app.hervorhebung = vorher.0; app.hervorhebungAnderswo = vorher.1; app.suchtext = vorher.2 }
            var f: [String] = []
            app.hervorhebung = [1, 2]
            app.hervorhebungAnderswo = 4
            if app.hervorhebungAnderswo != 4 { f.append("Zähler wird bei aktiver Hervorhebung überschrieben") }
            app.hervorhebung = nil
            if app.hervorhebungAnderswo != 0 { f.append("Zähler bleibt nach dem Beenden: \(app.hervorhebungAnderswo)") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Nachbessern 39: Sammlungen – zuruecksetzen() leert Listen und Zähler und fordert die Ansichten zum Neuladen auf; danach lädt die Liste wieder") {
            let sam = kontext.app.sam
            var f: [String] = []
            await sam.ladeListe()
            let vorherStand = sam.stand
            sam.zuruecksetzen()
            if sam.stand != vorherStand + 1 { f.append("stand zählt nicht hoch (\(vorherStand) → \(sam.stand))") }
            if !sam.gespeichert.isEmpty || !sam.zaehler.isEmpty || sam.offen != nil || !sam.ergebnis.isEmpty || !sam.zeitleiste.isEmpty || !sam.versionen.gruppen.isEmpty {
                f.append("Reste der alten Bibliothek bleiben stehen")
            }
            await sam.ladeListe()   // die Demo-Bibliothek ist wieder da: die Ansicht muss sich neu füllen können
            await sam.ladeVersionen()
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Nachbessern 39: Texte – Begriffe „Bibliothek“ (Datenbank) und „Sammlung“ (gespeicherte Abfrage), Marke FUNDUS, Sperrdatei-Erklärung, Sheet-Höhe") {
            var f: [String] = []
            // „Sammlung“ bedeutet seit 1.3 nur die gespeicherte Abfrage; für den Ordner mit Fundus.db heißt es Bibliothek.
            let texte: [(String, String)] = [("Sperrdatei.erklaerung", Sperrdatei.erklaerung), ("cloudHinweis", SyncAnzeige.cloudHinweis),
                                             ("versionsHinweis", SyncSchutz.versionsHinweis)] + SyncSchutz.JournalWahl.allCases.map { ("Journal \($0.rawValue)", $0.erklaerung) }
            for (name, t) in texte where t.contains("Sammlung") { f.append("\(name): „\(t.prefix(60))…“") }
            if !Sperrdatei.erklaerung.hasPrefix("Die Sperrdatei ist ein Hinweis, keine echte Sperre") { f.append("Sperrdatei-Erklärung beginnt nicht mit dem Kernsatz") }
            if !Sperrdatei.erklaerung.contains("Gerätekennung") { f.append("Sperrdatei-Erklärung nennt die Gerätekennung nicht") }
            for e in AktivitaetsFilter.allCases where e.erklaerung.count < 15 { f.append("Filter \(e.rawValue) ohne Erklärung") }
            // Höhe der Sheet-Inhalte folgt dem Fenster: nie unter 260, nie über dem Höchstwert.
            let h = [(CGSize(width: 900, height: 600), 560.0, 370.0), (CGSize(width: 2560, height: 1440), 560.0, 560.0), (.zero, 560.0, 260.0), (CGSize(width: 900, height: 600), 300.0, 300.0)]
            for (g, hoechst, soll) in h where abs(SheetHoehe.inhalt(fenster: g, hoechstens: hoechst) - soll) > 0.5 { f.append("SheetHoehe \(Int(g.height)) → \(SheetHoehe.inhalt(fenster: g, hoechstens: hoechst)) statt \(soll)") }
            for p in NeuInVersion.neu + NeuInVersion.optIn where p.text.contains("Gespeicherte Abfragen") { f.append("„Gespeicherte Abfragen“ steht noch in „Neu in 1.3“") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
