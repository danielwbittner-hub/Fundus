#if DEBUG
import SwiftUI
import AppKit

/// Selbsttests der Oberfläche „Sammlungen, Aktivität, Versionen“ (Paket U1): Nachzug der Dateizeit, Kürzel, sichere Versions-Erkennung
/// fürs Karten-Symbol, Hervorhebung, graue Zeilen unbekannter Bedingungen, Seitenleisten-Zustand. Angemeldet in `gruppenIntegration()`.
/// Tests mit der Demo-Bibliothek räumen nach sich auf (Hervorhebung, Auswahl, Meldung, Sammlungs-Zeilen, Dateizeit).
extension Selbsttests {
    static func gruppeSammlungenUI() {
        nachzugDateizeit()
        nachzugImLauf()
        kuerzelUndAbschnitte()
        versionenErkennung()
        hervorhebungUndFilter()
        graueZeilen()
        seitenleisteZustand()
    }

    // MARK: Nachzug der Dateizeit

    private static func nachzugDateizeit() {
        registriereBeideModi("Sammlungen/UI: Nachzug der Dateizeit schreibt nur Abweichungen (fehlende Karte, leere Liste, Rückgabewert)") {
            await basisTestordner("nachzug") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                let datei = ordner.appendingPathComponent("probe.txt")
                try? Data("x".utf8).write(to: datei)
                guard let e = await a.fuegeEin(url: datei, board: 1, x: 0, y: 0) else { return "Karte nicht angelegt" }
                func wert() -> Double { sicht.lies("SELECT datei_geaendert FROM eintrag WHERE id=?", [.ganz(e.id)]) { $0.komma(0) }.first ?? -1 }
                var fehler: [String] = []
                let anfang = wert()
                if anfang <= 0 { fehler.append("Einfügen trug keine Dateizeit ein (\(anfang))") }
                let neu = anfang - 5_000
                if await a.trageDateiZeitenNach([e.id: neu]) != true || abs(wert() - neu) > 0.001 { fehler.append("Abweichung nicht nachgetragen (\(wert()) statt \(neu))") }
                if await a.trageDateiZeitenNach([e.id: neu + 0.5]) != true || wert() != neu { fehler.append("Unterschied unter 1 s wurde geschrieben (\(wert()))") }
                if await a.trageDateiZeitenNach([:]) != true { fehler.append("leere Liste meldet Fehler") }
                if await a.trageDateiZeitenNach([e.id + 999: 1_000]) != true { fehler.append("unbekannte Karte meldet Fehler") }
                let zeilen = sicht.lies("SELECT COUNT(*) FROM eintrag") { $0.ganz(0) }.first ?? -1
                if zeilen != 1 { fehler.append("unbekannte Karte hat eine Zeile angelegt (\(zeilen))") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    /// Ende zu Ende: Ändert sich eine Datei der Demo, trägt das Öffnen der Leinwand die neue Zeit nach – und mit der Rückstellung wieder die alte.
    private static func nachzugImLauf() {
        registriere("Sammlungen/UI: Öffnen der Leinwand trägt die geänderte Dateizeit nach (Demo-Karte, danach zurückgestellt)") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil, app.aktivBoard == 1,
                  let karte = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }) else { return uebersprungen("keine Demo-Bibliothek auf Leinwand 1") }
            let fm = FileManager.default
            guard let original = (try? fm.attributesOfItem(atPath: karte.pfad))?[.modificationDate] as? Date else { return "Dateizeit nicht lesbar" }
            let dbPfad = kontext.ort.appendingPathComponent("Fundus.db").path
            guard let sicht = try? Datenbank(pfad: dbPfad) else { return "Sicht nicht geöffnet" }
            func wert() -> Double { sicht.lies("SELECT datei_geaendert FROM eintrag WHERE id=?", [.ganz(karte.id)]) { $0.komma(0) }.first ?? -1 }
            @MainActor func neuOeffnen() async {
                app.wechsleBoard(2)
                await Entwicklung.warte("Leinwand 2", 5, leise: true) { app.aktivBoard == 2 && !app.eintraege.contains { $0.id == karte.id } && !app.eintraege.isEmpty }
                app.wechsleBoard(1)
                await Entwicklung.warte("Leinwand 1", 5, leise: true) { app.aktivBoard == 1 && app.eintraege.contains { $0.id == karte.id } }
            }
            var fehler: [String] = []
            let alt = original.addingTimeInterval(-86_400 * 3)
            try? fm.setAttributes([.modificationDate: alt], ofItemAtPath: karte.pfad)
            await neuOeffnen()
            let nachgetragen = await Entwicklung.warte("Nachzug", 5, leise: true) { abs(wert() - alt.timeIntervalSince1970) < 1 }
            if !nachgetragen { fehler.append("neue Dateizeit nicht in der Datenbank (\(wert()) statt \(alt.timeIntervalSince1970))") }
            try? fm.setAttributes([.modificationDate: original], ofItemAtPath: karte.pfad)
            await neuOeffnen()
            let zurueck = await Entwicklung.warte("Rückstellung", 5, leise: true) { abs(wert() - original.timeIntervalSince1970) < 1 }
            if !zurueck { fehler.append("Dateizeit nicht zurückgestellt (\(wert()))") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Kürzel

    private static func kuerzelUndAbschnitte() {
        registriere("Sammlungen/UI: Kürzel der Seitenleiste sind eindeutig, kollidieren nicht mit festen Menükürzeln und liegen nicht im Dock") {
            var fehler: [String] = []
            func schluessel(_ k: Kuerzel) -> String { "\(k.taste)|\(k.command)|\(k.shift)|\(k.option)|\(k.control)" }
            let fest = ["e|true|false|false|false", "e|true|true|false|false", "p|true|false|false|false", "?|true|false|false|false"]   // ⌘E ⇧⌘E ⌘P ⌘?
            var gesehen: [String: Werkzeugbefehl] = [:]
            for b in Werkzeugbefehl.allCases where b.standard.belegt {
                let s = schluessel(b.standard)
                if let anderer = gesehen[s] { fehler.append("\(b.rawValue) und \(anderer.rawValue) teilen \(b.standard.anzeige)") }
                gesehen[s] = b
                if fest.contains(s) { fehler.append("\(b.rawValue) kollidiert mit einem festen Menükürzel (\(b.standard.anzeige))") }
            }
            let neue: [Werkzeugbefehl] = [.seitenleiste, .abschnittBereiche, .abschnittSammlungen, .abschnittAktivitaet]
            for b in neue {
                if b.gruppe != "Ansicht" { fehler.append("\(b.rawValue) gehört in die Gruppe „Ansicht“ (ist: \(b.gruppe))") }
                if Chrome.dockBefehle.contains(b) { fehler.append("\(b.rawValue) darf nicht im Dock stehen") }
            }
            for a in SeitenleistenAbschnitt.allCases where !neue.contains(Werkzeugbefehl.abschnitt(a)) { fehler.append("Abschnitt \(a.rawValue) ohne eigenen Befehl") }
            if Set(SeitenleistenAbschnitt.allCases.map { Werkzeugbefehl.abschnitt($0) }).count != SeitenleistenAbschnitt.allCases.count { fehler.append("zwei Abschnitte teilen einen Befehl") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Versions-Erkennung fürs Karten-Symbol

    private static func versionenErkennung() {
        registriere("Versionen/UI: „neuere Version“-Symbol nur bei sicherer Reihenfolge (Versionsnummer oder final), nie nach Datum, Kopie oder „alt“") {
            func zl(_ name: String) -> Versionen.Zerlegung { Versionen.zerlege(name: name, endung: "pdf") }
            func sicher(_ alt: String, _ neu: String) -> Bool { VersionsAuswertung.sichereNeuere(alt: zl(alt), aktuell: zl(neu)) }
            let soll: [(String, String, Bool)] = [
                ("Konzept_v1", "Konzept_v2", true), ("Konzept_v2", "Konzept_v1", false), ("Konzept_v2", "Konzept_v2", false),
                ("Konzept_v3", "Konzept_final", true), ("Konzept_final", "Konzept_v3", false), ("Konzept", "Konzept_final", true),
                ("Konzept_final", "Konzept_final2", false), ("Konzept_v1", "Konzept_v10", true), ("Konzept_v1.2", "Konzept_v1.10", true),
                ("Plakat", "Plakat Kopie", false), ("Plakat Kopie", "Plakat", false), ("Flyer (alt)", "Flyer", false), ("Flyer", "Flyer neu", false),
                ("Bericht 2024-03-01", "Bericht 2024-04-01", false), ("Konzept_v2", "Konzept_v2 (2)", false),
            ]
            var fehler: [String] = []
            for (alt, neu, erwartet) in soll where sicher(alt, neu) != erwartet { fehler.append("\(alt) → \(neu): \(!erwartet) statt \(erwartet)") }

            // Die Auswertung der ganzen Bibliothek: eine Gruppe mit Symbol, eine reine Datums-Reihe ohne Gruppe.
            func k(_ id: Int, _ name: String) -> VersionsKarte { VersionsKarte(id: id, name: name + ".pdf", endung: "pdf", geaendert: nil, groesse: id, pfad: "/t/\(id)") }
            let e = VersionsAuswertung.berechne([k(1, "Konzept_v1"), k(2, "Konzept_v2"), k(3, "Konzept_final"), k(4, "Protokoll 2024-03-01"), k(5, "Protokoll 2024-04-01"), k(6, "Einzeln")])
            if e.gruppen.count != 1 { fehler.append("\(e.gruppen.count) Gruppen statt 1 (Datums-Reihe muss fehlen)") }
            if e.neuere != [1: "Konzept_final.pdf", 2: "Konzept_final.pdf"] { fehler.append("Symbole: \(e.neuere)") }
            if e.gruppeVon[3] == nil || e.gruppeVon[4] != nil || e.gruppeVon[6] != nil { fehler.append("Gruppenzuordnung: \(e.gruppeVon)") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Hervorhebung, Ergebnislisten, Aktivität

    private static func hervorhebungUndFilter() {
        registriere("Sammlungen/UI: Hervorhebung dimmt über passt, schließt sich mit dem Textfilter aus und endet beim Leinwandwechsel") {
            let app = kontext.app
            guard app.eintraege.count >= 2 else { return uebersprungen("weniger als zwei Karten") }
            let (a, b) = (app.eintraege[0], app.eintraege[1])
            defer { app.hervorhebung = nil; app.suchtext = ""; app.symbolFilter = nil }
            var fehler: [String] = []
            app.hervorhebung = [a.id]
            if !app.passt(a) || app.passt(b) { fehler.append("passt folgt der Hervorhebung nicht") }
            app.suchtext = "x"
            if app.hervorhebung != nil { fehler.append("Textfilter ließ die Hervorhebung stehen") }
            app.hervorhebung = [a.id]
            if !app.suchtext.isEmpty { fehler.append("Hervorhebung ließ den Textfilter stehen") }
            app.hervorhebung = nil
            if !app.passt(a) || !app.passt(b) { fehler.append("ohne Hervorhebung wird gedimmt") }
            // Leinwandwechsel beendet die Hervorhebung (nur mit der Demo: Leinwand 2 hat Karten, danach zurück auf 1).
            if app.aktivBoard == 1, app.boards.contains(where: { $0.id == 2 }) {
                app.hervorhebung = [a.id]
                app.wechsleBoard(2)
                // Erst wenn die Karten der Leinwand 1 weg sind, ist die neue Leinwand geladen (aktivBoard wechselt sofort).
                await Entwicklung.warte("Leinwand 2", 5, leise: true) { app.aktivBoard == 2 && !app.eintraege.contains { $0.id == a.id } && !app.eintraege.isEmpty }
                if app.hervorhebung != nil { fehler.append("Leinwandwechsel ließ die Hervorhebung stehen") }
                app.wechsleBoard(1)
                await Entwicklung.warte("Leinwand 1", 5, leise: true) { app.aktivBoard == 1 && app.eintraege.contains { $0.id == a.id } }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sammlungen/UI: Ergebnisliste, Hervorheben und „Ältere Versionen auswählen“ auf der Demo-Bibliothek") {
            let app = kontext.app
            let sam = app.sam
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil, app.aktivBoard == 1,
                  let v2 = app.eintraege.first(where: { $0.name == "Konzept_v2.pdf" }) else { return uebersprungen("keine Demo-Bibliothek auf Leinwand 1") }
            defer { sam.oeffne(nil); app.hervorhebung = nil; app.leereAuswahl(); app.exportMeldung = nil }
            var fehler: [String] = []
            await sam.ladeListe()
            sam.oeffne(.vorlage("pdfs"))
            await Entwicklung.warte("Ergebnisse", 5, leise: true) { sam.ergebnisGesamt > 0 }
            let pdfs = app.eintraege.filter { $0.kategorie == .pdf }.map(\.id)
            if sam.ergebnis.isEmpty || sam.ergebnis.contains(where: { $0.kategorie != "pdf" }) { fehler.append("Ergebnisliste „PDFs“ enthält Fremdes oder ist leer") }
            if sam.ergebnisGesamt != sam.zaehler[SammlungsQuelle.vorlage("pdfs").id] { fehler.append("Zähler der Liste \(sam.zaehler[SammlungsQuelle.vorlage("pdfs").id] ?? -1) ≠ Ergebnis \(sam.ergebnisGesamt)") }
            await sam.schalteHervorhebung()
            if app.hervorhebung != Set(pdfs) { fehler.append("Hervorhebung \(app.hervorhebung?.count ?? -1) ≠ PDFs der Leinwand \(pdfs.count)") }
            await sam.schalteHervorhebung()
            if app.hervorhebung != nil { fehler.append("zweiter Aufruf schaltet nicht aus") }

            await sam.ladeVersionen()
            guard let g = sam.gruppe(fuer: v2.id) else { return "Konzept_v2 gehört zu keiner Versionsgruppe" }
            sam.waehleAeltere(von: v2.id)
            let erwartet = Set(g.veraltet.map(\.id).filter { id in app.eintraege.contains { $0.id == id } }.map { Auswahl.karte($0) })
            if erwartet.isEmpty || app.markierung != erwartet { fehler.append("Auswahl der älteren Versionen \(app.markierung.count) ≠ \(erwartet.count)") }
            if app.eintraege.count != Set(app.eintraege.map(\.id)).count { fehler.append("Karten verändert") }
            if app.neuereVersion[v2.id] == nil { fehler.append("kein Symbol „neuere Version“ an Konzept_v2") }
            if let final = app.eintraege.first(where: { $0.name == "Konzept_final.pdf" }), app.neuereVersion[final.id] != nil { fehler.append("Symbol an der aktuellen Fassung") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sammlungen/UI: Aktivität gruppiert nach Datum (Demo: Konzept_v3 ist gestern, nicht heute hinzugefügt)") {
            let app = kontext.app
            let sam = app.sam
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil else { return uebersprungen("keine Demo-Bibliothek") }
            defer { sam.filter = .geaendert }
            var fehler: [String] = []
            sam.filter = .neu
            await sam.ladeAktivitaet()
            let abschnitte = sam.zeitleiste
            if abschnitte.first?.art != .heute { fehler.append("erster Abschnitt ist nicht „Heute“") }
            let v3 = abschnitte.first { $0.eintraege.contains { $0.name == "Konzept_v3.pdf" && $0.boardID == 1 } }?.art
            if v3 == nil || v3 == .heute { fehler.append("Konzept_v3 steht in \(String(describing: v3)) statt vor heute") }
            if abschnitte.contains(where: { $0.eintraege.contains { $0.name == "Altes_Angebot_2024.pdf" } }) { fehler.append("Altes_Angebot_2024 ist in „Neu hinzugefügt“ (vor 400 Tagen)") }
            sam.filter = .unberuehrt
            await sam.ladeAktivitaet()
            if !sam.zeitleiste.contains(where: { $0.eintraege.contains { $0.name == "Altes_Angebot_2024.pdf" } }) { fehler.append("Altes_Angebot_2024 fehlt bei „Lange unberührt“") }
            sam.filter = .fehlend
            await sam.ladeAktivitaet()
            if sam.zeitleisteGesamt != 1 { fehler.append("„Fehlende Dateien“ zählt \(sam.zeitleisteGesamt) statt 1") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Graue Zeilen und der Schutz der Regel

    private static func graueZeilen() {
        registriere("Sammlungen/UI: stillgelegte und unbekannte Bedingungen als graue Zeile; Sichern ohne Regeländerung lässt die Regel unverändert") {
            var fehler: [String] = []
            func text(_ art: String) -> String { SammlungEditor.unbekanntText(.objekt(["art": .text(art), "zahl": .zahl(1)])) }
            if text("leinwand~geloescht") != "Ziel nicht mehr vorhanden" || text("mappe~geloescht") != "Ziel nicht mehr vorhanden" { fehler.append("stillgelegt: \(text("leinwand~geloescht"))") }
            if text("farbtemperatur") != "Von einer neueren Version" || SammlungEditor.unbekanntText(.text("x")) != "Von einer neueren Version" { fehler.append("neuere Version: \(text("farbtemperatur"))") }

            let app = kontext.app
            guard let a = app.ablage, let sicht = try? Datenbank(pfad: kontext.ort.appendingPathComponent("Fundus.db").path) else { return uebersprungen("keine Ablage") }
            let sam = app.sam
            await sam.ladeListe()
            defer { app.sammlungEditor = nil; sicht.schreibe("DELETE FROM sammlung WHERE name LIKE 'U1-%'") }
            // 1) unlesbar gespeicherte Regel: nur der Name ändert sich, der Text bleibt Byte für Byte
            guard sicht.schreibe("INSERT INTO sammlung(name,symbol,abfrage,reihenfolge,erstellt) VALUES('U1-unlesbar','','{kaputt',900,0)") else { return "Zeile nicht angelegt" }
            let unlesbarID = sicht.letzteID
            await sam.ladeListe()
            guard let u = sam.gespeichert.first(where: { $0.id == unlesbarID }) else { return "unlesbare Sammlung nicht geladen" }
            sam.bearbeite(u)
            guard var e = app.sammlungEditor else { return "Editor öffnet nicht" }
            if !e.unlesbar { fehler.append("unlesbare Regel nicht erkannt") }
            e.name = "U1-unlesbar 2"
            if await sam.sichere(e) != true { fehler.append("Sichern der unlesbaren Sammlung scheitert") }
            let roh = sicht.lies("SELECT abfrage FROM sammlung WHERE id=?", [.ganz(unlesbarID)]) { $0.text(0) }.first
            if roh != "{kaputt" { fehler.append("Regel verändert: \(roh ?? "nil")") }
            let anzahlVorher = await a.sammlungen().count
            app.exportMeldung = nil
            sam.dupliziere(u)
            if app.exportMeldung == nil { fehler.append("Duplizieren einer unlesbaren Sammlung meldet nichts") }
            try? await Task.sleep(nanoseconds: 200_000_000)
            if await a.sammlungen().count != anzahlVorher { fehler.append("unlesbare Sammlung ließ sich duplizieren") }
            app.exportMeldung = nil
            // 2) stillgelegte Bedingung bleibt beim Ändern der übrigen Regel erhalten
            let still = SammlungBedingung(.unbekannt(.objekt(["art": .text("leinwand~geloescht"), "zahl": .zahl(99)])))
            guard let s = await a.legeSammlungAn(name: "U1-stillgelegt", symbol: "tray", abfrage: SammlungAbfrage(.eine, [still])) else { return "Sammlung nicht angelegt" }
            await sam.ladeListe()
            guard let s2 = sam.gespeichert.first(where: { $0.id == s.id }) else { return "Sammlung nicht geladen" }
            sam.bearbeite(s2)
            guard var e2 = app.sammlungEditor else { return "Editor öffnet nicht (2)" }
            if e2.unlesbar { fehler.append("lesbare Regel als unlesbar erkannt") }
            e2.abfrage.bedingungen.append(SammlungBedingung(.tag("kunde")))
            e2.abfrageGeaendert = true
            if await sam.sichere(e2) != true { fehler.append("Sichern mit geänderter Regel scheitert") }
            let danach = await a.sammlungen().first { $0.id == s.id }?.abfrage
            if danach?.bedingungen.count != 2 || danach?.bedingungen.first != still { fehler.append("stillgelegte Bedingung nicht erhalten: \(String(describing: danach?.json))") }
            if sam.beschreibung(.gespeichert(s.id)) == nil { fehler.append("Beschreibung fehlt") }
            // 3) leerer Name: nichts geändert, Meldung statt stillem Erfolg
            var leer = e2; leer.name = "   "
            app.exportMeldung = nil
            if await sam.sichere(leer) { fehler.append("leerer Name wurde gesichert") }
            if app.exportMeldung == nil { fehler.append("keine Meldung bei gescheitertem Sichern") }
            app.exportMeldung = nil
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Seitenleiste

    private static func seitenleisteZustand() {
        registriere("Sammlungen/UI: Seitenleisten-Abschnitte vollständig, Rohwerte stabil, Vorlagen und Aktivitäts-Filter haben Namen") {
            var fehler: [String] = []
            if SeitenleistenAbschnitt.allCases.map(\.rawValue) != ["bereiche", "sammlungen", "aktivitaet"] { fehler.append("Abschnitte/Rohwerte: \(SeitenleistenAbschnitt.allCases.map(\.rawValue))") }
            for a in SeitenleistenAbschnitt.allCases where a.titel.isEmpty || a.symbol.isEmpty || !kontext.app.sammlungenHatInhalt(a) { fehler.append("Abschnitt \(a.rawValue) unvollständig") }
            if SeitenleistenAbschnitt(rawValue: "unbekannt") != nil { fehler.append("unbekannter Rohwert wird gelesen") }
            for f in AktivitaetsFilter.allCases where f.titel.isEmpty || f.vorlage.name.isEmpty { fehler.append("Filter \(f.rawValue) ohne Namen") }
            if Set(AktivitaetsFilter.allCases.map(\.vorlage.schluessel)).count != AktivitaetsFilter.allCases.count { fehler.append("Filter teilen Vorlagen") }
            for v in SammlungVorlagen.alle where SammlungsQuelle.vorlage(v.schluessel).id.isEmpty || v.name.isEmpty { fehler.append("Vorlage \(v.schluessel) ohne Namen") }
            let ids = Set(SammlungVorlagen.alle.map { SammlungsQuelle.vorlage($0.schluessel).id } + [SammlungsQuelle.gespeichert(1).id, SammlungsQuelle.gespeichert(2).id])
            if ids.count != SammlungVorlagen.alle.count + 2 { fehler.append("Quellen-IDs nicht eindeutig") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}

private extension AppModell {
    func sammlungenHatInhalt(_ a: SeitenleistenAbschnitt) -> Bool { a.hatInhalt(self) }
}
#endif
