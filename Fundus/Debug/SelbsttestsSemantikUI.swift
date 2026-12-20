#if DEBUG
import Foundation

/// Selbsttests der Oberflächen-Anbindung der Bedeutungssuche (Paket U2): Standard AUS, Drossel der Fortschrittsmeldungen, Texte von Status und
/// Hinweis, der Abschnitt „Ähnliche Bedeutung“ der Schnellsuche (keine Doppelten, höchstens 8, nur bei an und mit Modell). Angemeldet in
/// `gruppenIntegration()`. Die Funktion wird nie dauerhaft eingeschaltet: Die Tests benutzen flüchtige Suiten in eigenen Bibliotheken
/// (`semantikBibliothek`) und schreiben nichts in die geöffnete Bibliothek – bei `--bibliothek-kopie` ginge sonst die Tabelle `vektor` hinein.
extension Selbsttests {
    static func gruppeSemantikUI() {
        registriere("Semantik/UI: Standard AUS – nichts gespeichert, keine Tabelle in der geöffneten Bibliothek") {
            let app = kontext.app
            guard let dienst = app.semantik else { return "keine Bedeutungssuche an der geöffneten Sammlung" }
            var fehler: [String] = []
            // Schaltete ein früherer Lauf (oder `defaults`) die Funktion dauerhaft ein, steht der Schlüssel in der Domäne der Dev-App.
            let gespeichert = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0)?[Bedeutungssuche.schluesselAktiv] }
            if gespeichert != nil { fehler.append("„\(Bedeutungssuche.schluesselAktiv)“ steht dauerhaft in den Einstellungen der Dev-App") }
            if dienst.aktiviert != app.intelligenz.semantikAktiv { fehler.append("Anzeige und Dienst stimmen nicht überein") }
            if !dienst.aktiviert, semantikTabelleDa(kontext.db) { fehler.append("Tabelle `vektor` in einer Bibliothek, in der die Funktion aus ist") }
            if !dienst.aktiviert, await dienst.laeuft { fehler.append("Pflege läuft, obwohl die Funktion aus ist") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Semantik/UI: Fortschritt erreicht die Oberfläche höchstens zweimal je Sekunde, die letzte Meldung immer") {
            let t0 = ContinuousClock.now
            func ms(_ n: Int) -> ContinuousClock.Instant { t0.advanced(by: .milliseconds(n)) }
            let laeuft = SemantikFortschritt(erfasst: 10, gesamt: 100, laeuft: true), fertig = SemantikFortschritt(erfasst: 100, gesamt: 100, laeuft: false)
            var fehler: [String] = []
            if !IntelligenzModell.durchlassen(laeuft, letzte: nil, jetzt: ms(0)) { fehler.append("erste Meldung gedrosselt") }
            if IntelligenzModell.durchlassen(laeuft, letzte: ms(0), jetzt: ms(499)) { fehler.append("Meldung nach 499 ms durchgelassen") }
            if !IntelligenzModell.durchlassen(laeuft, letzte: ms(0), jetzt: ms(500)) { fehler.append("Meldung nach 500 ms gedrosselt") }
            if !IntelligenzModell.durchlassen(fertig, letzte: ms(0), jetzt: ms(1)) { fehler.append("letzte Meldung (laeuft: false) gedrosselt") }
            // Eine Pflege meldet alle 10 Karten (≈ 2,4 Meldungen je Sekunde): durchgelassen werden höchstens 2 je Sekunde.
            var letzte: ContinuousClock.Instant?
            var durchgelassen = 0
            for i in 0..<30 {
                let jetzt = ms(i * 420)
                if IntelligenzModell.durchlassen(laeuft, letzte: letzte, jetzt: jetzt) { letzte = jetzt; durchgelassen += 1 }
            }
            if Double(durchgelassen) / (29 * 0.42) > 2.0 { fehler.append("\(durchgelassen) Meldungen in 12,2 s (mehr als 2 je Sekunde)") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Semantik/UI: Status- und Hinweistexte (n von m erfasst, Modell fehlt, Daten bei ausgeschalteter Funktion)") {
            typealias M = IntelligenzModell
            func f(_ e: Int, _ g: Int, _ l: Bool = false) -> SemantikFortschritt { SemantikFortschritt(erfasst: e, gesamt: g, laeuft: l) }
            var fehler: [String] = []
            func pruefe(_ ist: String?, _ soll: String?, _ was: String) { if ist != soll { fehler.append("\(was): „\(ist ?? "nil")“ statt „\(soll ?? "nil")“") } }
            pruefe(M.statusText(aktiv: true, modellDa: true, fortschritt: f(14, 14)), "14 von 14 Karten erfasst", "Status fertig")
            pruefe(M.statusText(aktiv: true, modellDa: true, fortschritt: f(3, 14, true)), "3 von 14 Karten erfasst …", "Status läuft")
            pruefe(M.statusText(aktiv: true, modellDa: true, fortschritt: f(0, 0)), "Noch keine Karte mit genug Text zum Erfassen", "Status leer")
            pruefe(M.statusText(aktiv: true, modellDa: true, fortschritt: f(0, 14)), "0 von 14 Karten erfasst – „Neu berechnen“ holt den Rest nach", "Status nach Löschen")
            pruefe(M.statusText(aktiv: true, modellDa: false, fortschritt: f(0, 14)), nil, "Status ohne Modell (Hinweis steht an anderer Stelle)")
            pruefe(M.statusText(aktiv: true, modellDa: nil, fortschritt: f(0, 0)), nil, "Status ungeprüft")
            pruefe(M.statusText(aktiv: false, modellDa: true, fortschritt: f(0, 0)), nil, "aus, keine Daten")
            pruefe(M.statusText(aktiv: false, modellDa: true, fortschritt: f(7, 14)), "7 Karten haben noch Bedeutungsdaten (Funktion ist aus)", "aus, mit Daten")
            pruefe(M.suchHinweis(aktiv: false, modellDa: false, fortschritt: f(0, 0, true)), nil, "Suchhinweis bei aus")
            pruefe(M.suchHinweis(aktiv: true, modellDa: false, fortschritt: f(0, 0)), "Bedeutungssuche nicht verfügbar – Suche nur nach Wörtern", "Suchhinweis ohne Modell")
            pruefe(M.suchHinweis(aktiv: true, modellDa: true, fortschritt: f(3, 14, true)), "Bedeutungssuche erfasst noch Karten (3 von 14)", "Suchhinweis läuft")
            pruefe(M.suchHinweis(aktiv: true, modellDa: true, fortschritt: f(14, 14)), nil, "Suchhinweis fertig")
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Semantik/UI: Schnellsuche „Ähnliche Bedeutung“ – höchstens 8, ohne die gewöhnlichen Treffer, nur bei an und mit Modell") {
            guard await semantikEinbettung.modell() != nil else { return ueberspringe("kein Sprachmodell") }
            let frage = "Preisangebot Kleidergeschäft"   // gewöhnliche Suche: nichts (UND über alle Wörter); Bedeutung: „Angebot Modehaus Lindner“
            var fehler: [String] = []
            let an = await semantikBibliothek("ui-an", an: true) { a, d, ids, _ in
                await d.starteSemantikPflege(); await d.warteAufPflege()
                let treffer = await AppModell.bedeutungsTreffer(frage, ablage: a, semantik: d, ausser: [])
                if treffer.isEmpty || treffer.count > 8 { return "\(treffer.count) Treffer (erwartet 1 bis 8)" }
                if Set(treffer.map(\.id)).count != treffer.count { return "Karte doppelt" }
                if treffer.contains(where: { $0.name.isEmpty || $0.boardName.isEmpty }) { return "Treffer ohne Name oder Leinwand" }
                if !treffer.contains(where: { $0.id == ids["D01"] }) { return "„Angebot Modehaus Lindner“ fehlt unter den Treffern: \(treffer.map(\.name))" }
                // Ohne die gewöhnlichen Treffer (hier: alles, was „Angebot“ im Wort hat) – und das Limit bleibt bei 8.
                let ausser = Set(await a.globalSuche("Angebot").map(\.id))
                let rest = await AppModell.bedeutungsTreffer(frage, ablage: a, semantik: d, ausser: ausser)
                if rest.contains(where: { ausser.contains($0.id) }) { return "gewöhnliche Treffer stehen noch im Abschnitt" }
                if rest.isEmpty || rest.count > 8 { return "\(rest.count) Treffer ohne die gewöhnlichen (erwartet 1 bis 8)" }
                // Eine leere Anfrage und ohne Dienst: leer, kein Fehler.
                if !(await AppModell.bedeutungsTreffer("  ", ablage: a, semantik: d, ausser: [])).isEmpty { return "leere Anfrage liefert Treffer" }
                if !(await AppModell.bedeutungsTreffer(frage, ablage: a, semantik: nil, ausser: [])).isEmpty { return "ohne Dienst Treffer" }
                // Zu kurze Anfragen: sonst kämen für „K“ oder „§“ acht beliebige Karten (rangbasiert, kein Schwellenwert).
                for kurz in ["K", "§", "ab", " 7 "] where !(await AppModell.bedeutungsTreffer(kurz, ablage: a, semantik: d, ausser: [])).isEmpty { return "Treffer für „\(kurz)“" }
                return nil
            }
            if let an { fehler.append("an: " + an) }
            let aus = await semantikBibliothek("ui-aus", an: nil) { a, d, _, _ in
                await AppModell.bedeutungsTreffer(frage, ablage: a, semantik: d, ausser: []).isEmpty ? nil : "Treffer bei ausgeschalteter Funktion"
            }
            if let aus { fehler.append("aus: " + aus) }
            let ohne = SemantikEinbettung(sprache: .hebrew)
            if await ohne.modell() == nil {
                let ohneModell = await semantikBibliothek("ui-ohne", an: true, einbettung: ohne) { a, d, _, _ in
                    await d.starteSemantikPflege(); await d.warteAufPflege()
                    return await AppModell.bedeutungsTreffer(frage, ablage: a, semantik: d, ausser: []).isEmpty ? nil : "Treffer ohne Sprachmodell"
                }
                if let ohneModell { fehler.append("ohne Modell: " + ohneModell) }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}
#endif
