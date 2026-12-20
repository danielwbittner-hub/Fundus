#if DEBUG
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Selbsttests des Pakets „Tag-Vorschläge, Kurzbeschreibungen, Farben“, Gruppe „Beschreibung“ (extraktive Kurzbeschreibung und optionale
/// KI-Beschreibung); angemeldet in `gruppenLogikZ()`. Das Sprachmodell wird NIE gefragt: Die KI-Stufe läuft mit einem Ersatz-Erzeuger,
/// geprüft werden Verfügbarkeits-Abbildung, Rangfolge (KI ersetzt extraktiv, nie umgekehrt), Mindesttext, Fehlerabbruch und Rückfall.
extension Selbsttests {
    static func gruppeBeschreibung() {
        tagsRegistriere("Beschreibung/Extraktiv: Fließtextsatz statt Überschrift, höchstens 240 Zeichen, nichts bei Zahlenlisten, Floskeln und leerem Text") {
            tagsExtraktivPruefung()
        }
        tagsRegistriere("Beschreibung/KI-Antwort: Anführungszeichen, Vorspann, Zeilenumbrüche, Müll und Überlänge werden bereinigt; Eingabe begrenzt") {
            tagsKIAntwortPruefung()
        }
        tagsRegistriere("Beschreibung/Verfügbarkeit: Zustand des Systemmodells (nur macOS 26+), Abbildung jedes Falls in Klartext, kein Aufruf des Modells") {
            tagsKIZustandPruefung()
        }
        tagsRegistriere("Beschreibung/Speicher: KI ersetzt extraktiv, extraktiv nie KI, Textstufe ohne Satz löscht nur die extraktive, Kennzeichnung nur bei KI") {
            await tagsBibliothek("beschr-speicher", text: nil) { u in await tagsBeschreibungSpeicherPruefung(u) }
        }
        tagsRegistriere("Beschreibung/KI-Stufe: Ersatz-Erzeuger, kurze Texte ohne Aufruf, Einzelfehler verbucht, drei Fehler am Stück brechen ab, Rückfall, Pause, Schalter") {
            await tagsKIStufePruefung()
        }
    }

    // MARK: Extraktiv (rein)

    private static func tagsExtraktivPruefung() -> String? {
        var f: [String] = []
        func beschreibung(_ text: String, name: String = "Dokument.pdf") -> String? {
            TagAnalyse.text(name: name, text: text, haeufigkeit: .init()).beschreibung.map { $0.text }
        }
        let satz = "Das Angebot für die Bäckerei Müller in Ottweiler umfasst ein neues Logo, eine Farbpalette und die Gestaltung der Brötchentüten."
        if let b = beschreibung("Angebot Corporate Design\n\n" + satz + "\nMit freundlichen Grüßen aus Ottweiler") {
            if b.contains("Corporate Design\n") || b.hasPrefix("Angebot Corporate Design") { f.append("Überschrift als Beschreibung: \(b)") }
            if !b.contains("Bäckerei") || b.count > TagKI.maxBeschreibungZeichen { f.append("Beschreibung unbrauchbar: \(b)") }
        } else { f.append("Fließtext ergibt keine Beschreibung") }
        if TagAnalyse.text(name: "x.pdf", text: TagsTestdaten.angebot, haeufigkeit: .init()).beschreibung?.quelle != "extraktiv" { f.append("Quelle ist nicht „extraktiv“") }
        // sehr langer Satz (34 Wörter, 313 Zeichen) → gekürzt mit Auslassungszeichen
        let langSatz = "Die Ausstellung zeigt Fotografien, Plakate, Zeichnungen, Skizzen, Entwürfe, Modelle, Briefe, Tagebücher, Notizen, Landkarten, Gemälde, Skulpturen, Möbel, Textilien, Schmuck, Keramik, Glas, Porzellan, Münzen, Urkunden, Werkzeuge, Instrumente, Maschinen und Fahrzeuge aus fünf Jahrzehnten der regionalen Geschichte."
        if let b = beschreibung(langSatz) { if b.count > TagKI.maxBeschreibungZeichen || !b.hasSuffix("…") { f.append("langer Satz nicht gekürzt: \(b.count) Zeichen") } }
        else { f.append("langer Fließtextsatz ergibt keine Beschreibung") }
        // Zahlenliste, Tabelle, Anrede, leer, nur Überschrift
        let zahlen = (1...30).map { "\($0) \($0 * 12) \($0 * 3),50" }.joined(separator: "\n")
        if beschreibung("Pos Menge Preis\n" + zahlen) != nil { f.append("Zahlenliste ergab eine Beschreibung") }
        if beschreibung("Sehr geehrte Damen und Herren, hiermit senden wir Ihnen die gewünschten Unterlagen zu.") != nil { f.append("Anrede ergab eine Beschreibung") }
        if beschreibung("") != nil || beschreibung("   \n\n  ") != nil { f.append("leerer Text ergab eine Beschreibung") }
        if beschreibung("Ein kurzer Titel") != nil { f.append("Überschrift allein ergab eine Beschreibung") }
        // Englisch
        let en = "The annual report summarises the revenue growth of the regional bakery and describes the planned expansion into three new cities."
        if let b = beschreibung(en, name: "report.pdf") { if !b.contains("bakery") { f.append("englischer Text: \(b)") } } else { f.append("englischer Fließtext ergibt keine Beschreibung") }
        // deterministisch
        if beschreibung(TagsTestdaten.protokoll) != beschreibung(TagsTestdaten.protokoll) { f.append("nicht deterministisch") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: KI-Antwort und Eingabe (rein)

    private static func tagsKIAntwortPruefung() -> String? {
        var f: [String] = []
        let faelle: [(roh: String, soll: String?)] = [
            ("  \"Das Angebot umfasst ein neues Logo und eine Farbpalette.\"  ", "Das Angebot umfasst ein neues Logo und eine Farbpalette."),
            ("„Das Angebot umfasst ein neues Logo.“", "Das Angebot umfasst ein neues Logo."),
            ("Zusammenfassung: Das Angebot umfasst ein neues Logo.", "Das Angebot umfasst ein neues Logo."),
            ("Beschreibung:\nDas Angebot umfasst\nein neues Logo.", "Das Angebot umfasst ein neues Logo."),
            ("-", nil), ("", nil), ("   ", nil), ("ok", nil), ("1234567890123", nil),
        ]
        for (roh, soll) in faelle {
            let ist = TagKI.bereinigeAntwort(roh)
            if ist != soll { f.append("„\(roh.prefix(30))“ → \(String(describing: ist)), erwartet \(String(describing: soll))") }
        }
        let lang = TagKI.bereinigeAntwort(String(repeating: "Das ist ein langer Satz über das Angebot. ", count: 20))
        if lang == nil || lang!.count > TagKI.maxBeschreibungZeichen || !lang!.hasSuffix("…") { f.append("Überlänge nicht gekürzt: \(String(describing: lang?.count))") }
        let eingabe = TagKI.eingabe(aus: String(repeating: "Wort ", count: 5_000))
        if eingabe.count > TagKI.maxEingabeZeichen || eingabe.isEmpty { f.append("Eingabe nicht begrenzt: \(eingabe.count) Zeichen") }
        if TagKI.kennzeichnung != "KI-generiert – bitte prüfen" { f.append("Kennzeichnung geändert") }
        if TagBeschreibung(text: "x", ki: true).kennzeichnung != TagKI.kennzeichnung || TagBeschreibung(text: "x", ki: false).kennzeichnung != nil { f.append("Kennzeichnung gehört nur an KI-Beschreibungen") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Verfügbarkeit

    private static func tagsKIZustandPruefung() -> String? {
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *) else { return ueberspringe("macOS 26 nötig (darunter ist der Zustand immer „nicht verfügbar“)") }
        var f: [String] = []
        let faelle: [(SystemLanguageModel.Availability, Bool, String)] = [
            (.available, true, "bereit"),
            (.available, false, "Deutsch"),
            (.unavailable(.deviceNotEligible), true, "unterstützt Apple Intelligence nicht"),
            (.unavailable(.appleIntelligenceNotEnabled), true, "ausgeschaltet"),
            (.unavailable(.modelNotReady), true, "geladen"),
        ]
        for (verfuegbarkeit, deutsch, erwartet) in faelle {
            let z = FMBackend.zustand(fuer: verfuegbarkeit, deutsch: deutsch)
            switch z {
            case .bereit: if erwartet != "bereit" { f.append("\(verfuegbarkeit) → bereit, erwartet „\(erwartet)“") }
            case .nichtVerfuegbar(let grund): if erwartet == "bereit" || !grund.contains(erwartet) { f.append("\(verfuegbarkeit) → „\(grund)“, erwartet „\(erwartet)“") }
            }
        }
        // das echte Modell nur befragen, ob es da ist (keine Erzeugung): beide Ergebnisse sind gültig
        switch TagKI.zustand {
        case .bereit: break
        case .nichtVerfuegbar(let grund): if grund.isEmpty { f.append("Grund leer") }
        }
        tagsMessung("Systemmodell: " + (TagKI.zustand == .bereit ? "bereit" : "nicht bereit"))
        return f.isEmpty ? nil : f.joined(separator: "; ")
        #else
        return ueberspringe("FoundationModels nicht im SDK")
        #endif
    }

    // MARK: Speicher

    private static func tagsBeschreibungSpeicherPruefung(_ u: TagsUmgebung) async -> String? {
        var f: [String] = []
        let (a, d) = (u.a, u.d)
        let id = await a.semantikTestKarte(name: "Karte.pdf", text: TagsTestdaten.protokoll)
        func ergebnis(_ text: String?, _ quelle: String = "extraktiv") -> TagAnalyse.Ergebnis {
            var e = TagAnalyse.Ergebnis(); e.beschreibung = text.map { ($0, quelle) }; return e
        }
        await a.tagsSpeichereErgebnis(id, stufe: "text", signatur: TagAnalyse.signaturText, ergebnis: ergebnis("Extraktiv eins."))
        if await a.tagsBeschreibung(id)?.text != "Extraktiv eins." { f.append("extraktive Beschreibung nicht gespeichert") }
        await a.tagsSpeichereErgebnis(id, stufe: "text", signatur: TagAnalyse.signaturText, ergebnis: ergebnis("Extraktiv zwei."))
        if await a.tagsBeschreibung(id)?.text != "Extraktiv zwei." { f.append("extraktive wurde nicht durch neuere extraktive ersetzt") }
        await a.tagsSpeichereErgebnis(id, stufe: "ki", signatur: TagAnalyse.signaturKI, ergebnis: ergebnis("Beschreibung der KI.", "ki"))
        let ki = await a.tagsBeschreibung(id)
        if ki?.text != "Beschreibung der KI." || ki?.quelle != "ki" { f.append("KI ersetzt extraktiv nicht: \(String(describing: ki))") }
        await a.tagsSpeichereErgebnis(id, stufe: "text", signatur: TagAnalyse.signaturText, ergebnis: ergebnis("Extraktiv drei."))
        if await a.tagsBeschreibung(id)?.quelle != "ki" { f.append("extraktive überschreibt KI") }
        await a.tagsSpeichereErgebnis(id, stufe: "text", signatur: TagAnalyse.signaturText, ergebnis: ergebnis(nil))
        if await a.tagsBeschreibung(id)?.text != "Beschreibung der KI." { f.append("Textstufe ohne Satz hat die KI-Beschreibung gelöscht") }
        await a.tagsSpeichereErgebnis(id, stufe: "ki", signatur: TagAnalyse.signaturKI, ergebnis: ergebnis("Neuere KI.", "ki"))
        if await a.tagsBeschreibung(id)?.text != "Neuere KI." { f.append("KI ersetzt ältere KI nicht") }
        // nur extraktive Beschreibung: Textstufe ohne Satz löscht sie
        let id2 = await a.semantikTestKarte(name: "Zwei.pdf", text: TagsTestdaten.presse)
        await a.tagsSpeichereErgebnis(id2, stufe: "text", signatur: TagAnalyse.signaturText, ergebnis: ergebnis("Extraktiv."))
        await a.tagsSpeichereErgebnis(id2, stufe: "text", signatur: TagAnalyse.signaturText, ergebnis: ergebnis(nil))
        if await a.tagsBeschreibung(id2) != nil { f.append("veraltete extraktive Beschreibung blieb stehen") }
        // Anzeige: nur mit eingeschalteter Stufe, mit Kennzeichnung nur bei KI
        if await d.beschreibung(fuer: id) != nil { f.append("Beschreibung ohne eingeschaltete Stufe sichtbar") }
        await d.setzeAktiv(.text, true)
        await d.warteAufPflege()
        let b = await d.beschreibung(fuer: id)
        if b?.ki != true || b?.kennzeichnung != "KI-generiert – bitte prüfen" { f.append("KI-Beschreibung ohne Kennzeichnung: \(String(describing: b))") }
        await d.setzeAktiv(.text, false)
        if await d.beschreibung(fuer: id) != nil { f.append("Beschreibung nach dem Ausschalten sichtbar") }
        if let meldung = tagsIntegritaet(u.ordner) { f.append(meldung) }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: KI-Stufe mit Ersatz-Erzeuger

    private static func tagsKIStufePruefung() async -> String? {
        var f: [String] = []
        let lang1 = TagsTestdaten.styleguide, lang2 = TagsTestdaten.protokoll, lang3 = TagsTestdaten.presse
        let kurz = "Kurze Notiz zum Termin am Montag um neun Uhr im Büro."
        // 1. Alles gut: Ersatz-Erzeuger liefert eine Beschreibung; kurze Karte wird ohne Aufruf als erledigt verbucht
        let eingaben = TagsSammler<String>()
        let meldung1 = await tagsBibliothek("ki-gut", text: true, ki: true, kiErzeuger: { text in eingaben.add(text); return "Zusammenfassung vom Ersatz-Erzeuger." }) { u in
            let (a, d, sicht) = (u.a, u.d, u.sicht)
            let k1 = await a.semantikTestKarte(name: "Eins.pdf", tags: "Kunde Marke", text: lang1)
            let k2 = await a.semantikTestKarte(name: "Zwei.pdf", text: lang2)
            let k3 = await a.semantikTestKarte(name: "Drei.pdf", text: kurz)
            let k4 = await a.semantikTestKarte(name: "Vier.pdf", text: lang3)
            await d.starteTagPflege(pause: .zero)
            await d.warteAufPflege()
            var g: [String] = []
            let aufrufe = eingaben.alle
            if aufrufe.count != 3 { g.append("Erzeuger \(aufrufe.count)× gerufen, erwartet 3 (die kurze Karte nicht)") }
            if aufrufe.contains(where: { $0.hasPrefix("Kunde Marke") }) { g.append("Eingabe enthält die vorangestellten Tags") }
            if aufrufe.contains(where: { $0.count > TagAnalyse.maxTextZeichen }) { g.append("Eingabe zu lang") }
            let stand = sicht.lies("SELECT eintrag_id FROM tag_analysestand WHERE quelle='ki' ORDER BY eintrag_id") { $0.ganz(0) }
            if stand != [k1, k2, k3, k4] { g.append("KI-Stand: \(stand)") }
            for k in [k1, k2, k4] {
                let b = await d.beschreibung(fuer: k)
                if b?.ki != true || b?.text != "Zusammenfassung vom Ersatz-Erzeuger." || b?.kennzeichnung == nil { g.append("Karte \(k): \(String(describing: b))") }
            }
            let b3 = await d.beschreibung(fuer: k3)
            if b3?.ki == true { g.append("kurze Karte hat eine KI-Beschreibung") }
            let fo = await d.fortschritt()
            if fo.ki != TagFortschritt.Teil(erledigt: 4, gesamt: 4) || fo.text != TagFortschritt.Teil(erledigt: 4, gesamt: 4) { g.append("Fortschritt: \(fo)") }
            // Zweiter Lauf: keine Arbeit
            let vorher = eingaben.alle.count
            await d.starteTagPflege(pause: .zero)
            await d.warteAufPflege()
            if eingaben.alle.count != vorher { g.append("zweiter Lauf hat den Erzeuger erneut gerufen") }
            // Textstufe läuft erneut (Version hoch) → die KI-Beschreibung bleibt
            sicht.schreibe("UPDATE tag_analysestand SET signatur='alt' WHERE quelle='text'")
            await d.starteTagPflege(pause: .zero)
            await d.warteAufPflege()
            if await d.beschreibung(fuer: k1)?.ki != true { g.append("neue Textanalyse hat die KI-Beschreibung verdrängt") }
            if let m = tagsIntegritaet(u.ordner) { g.append(m) }
            return g.isEmpty ? nil : g.joined(separator: "; ")
        }
        if let meldung1 { f.append("gut: " + meldung1) }

        // 2. Einzelfehler: erster Aufruf scheitert, danach klappt es → die gescheiterte Karte wird verbucht (nicht endlos versucht), Rückfall extraktiv
        let zaehler1 = TagsSammler<Int>()
        let meldung2 = await tagsBibliothek("ki-einzel", text: true, ki: true, kiErzeuger: { _ in
            zaehler1.add(1)
            return zaehler1.alle.count == 1 ? nil : "Beschreibung vom Ersatz-Erzeuger."
        }) { u in
            let (a, d, sicht) = (u.a, u.d, u.sicht)
            let k1 = await a.semantikTestKarte(name: "Eins.pdf", text: lang1)
            let k2 = await a.semantikTestKarte(name: "Zwei.pdf", text: lang2)
            await d.starteTagPflege(pause: .zero)
            await d.warteAufPflege()
            var g: [String] = []
            let stand = sicht.lies("SELECT eintrag_id FROM tag_analysestand WHERE quelle='ki' ORDER BY eintrag_id") { $0.ganz(0) }
            if stand != [k1, k2] { g.append("Stand nach Einzelfehler: \(stand)") }
            let (b1, b2) = (await d.beschreibung(fuer: k1), await d.beschreibung(fuer: k2))
            if b1?.ki == true || b1 == nil { g.append("gescheiterte Karte: erwartet extraktiven Rückfall, bekam \(String(describing: b1))") }
            if b2?.ki != true { g.append("zweite Karte ohne KI-Beschreibung") }
            if zaehler1.alle.count != 2 { g.append("\(zaehler1.alle.count) Aufrufe, erwartet 2") }
            return g.isEmpty ? nil : g.joined(separator: "; ")
        }
        if let meldung2 { f.append("Einzelfehler: " + meldung2) }

        // 3. Drei Fehler am Stück: Abbruch, nichts verbucht, Rückfall; ein späterer Lauf mit funktionierendem Erzeuger holt alles nach
        let zaehler2 = TagsSammler<Int>()
        let meldung3 = await tagsBibliothek("ki-aus", text: true, ki: true, kiErzeuger: { _ in zaehler2.add(1); return nil }) { u in
            let (a, d, sicht) = (u.a, u.d, u.sicht)
            var ids: [Int] = []
            for i in 0..<5 { ids.append(await a.semantikTestKarte(name: "K\(i).pdf", text: TagsTestdaten.alle[1 + i % 3] + " Nummer \(i)")) }
            await d.starteTagPflege(pause: .zero)
            await d.warteAufPflege()
            var g: [String] = []
            if zaehler2.alle.count != 3 { g.append("\(zaehler2.alle.count) Versuche, erwartet 3 (dann Abbruch)") }
            if tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='ki'") != 0 { g.append("Fehlschläge wurden verbucht") }
            if await d.laeuft { g.append("läuft nach dem Abbruch weiter") }
            let b = await d.beschreibung(fuer: ids[0])
            if b == nil || b?.ki == true { g.append("kein extraktiver Rückfall: \(String(describing: b))") }
            let fo = await d.fortschritt()
            if fo.ki.erledigt != 0 || fo.ki.gesamt != 5 { g.append("Fortschritt KI: \(fo.ki)") }
            // „später wieder“: neue Instanz (anderer Erzeuger) auf derselben Bibliothek holt alles nach
            let neu = Tagassistent(ablage: a, einstellungen: u.einstellungen, vorschauOrdner: u.ordner.appendingPathComponent(".vorschau", isDirectory: true),
                                   kiBeschreibung: { _ in "Nachgeholt." }, kiZustand: { .bereit }, pausenGrund: { nil }, pausenIntervall: .milliseconds(5))
            await neu.starteTagPflege(pause: .zero)
            await neu.warteAufPflege()
            let nachher = tagsZahl(sicht, "SELECT COUNT(*) FROM tag_beschreibung WHERE quelle='ki'")
            if nachher != 5 { g.append("nachgeholt: \(nachher) von 5") }
            return g.isEmpty ? nil : g.joined(separator: "; ")
        }
        if let meldung3 { f.append("Abbruch: " + meldung3) }

        // 4. Pausengrund (Energiesparmodus/heiß): die KI-Stufe wartet, ohne zu rechnen; Stoppen beendet sie zügig; Text läuft trotzdem
        let zaehler3 = TagsSammler<Int>()
        let meldung4 = await tagsBibliothek("ki-pause", text: true, ki: true, kiErzeuger: { _ in zaehler3.add(1); return "Ersatz-Beschreibung." }, pausenGrund: { "Energiesparmodus" }) { u in
            let (a, d, sicht) = (u.a, u.d, u.sicht)
            let k = await a.semantikTestKarte(name: "Eins.pdf", text: lang1)
            await d.starteTagPflege(pause: .zero)
            try? await Task.sleep(for: .milliseconds(250))
            var g: [String] = []
            if !(await d.laeuft) { g.append("Analyse endete trotz Pausengrund") }
            if zaehler3.alle.count != 0 { g.append("Erzeuger trotz Pausengrund gerufen") }
            if tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='text' AND eintrag_id=\(k)") != 1 { g.append("Textstufe wartete mit auf die KI") }
            let t0 = DispatchTime.now().uptimeNanoseconds
            await d.stoppeTagPflege()
            if Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9 > 2 { g.append("Stoppen dauerte zu lange") }
            if await d.laeuft || zaehler3.alle.count != 0 { g.append("nach dem Stoppen: läuft \(await d.laeuft), Aufrufe \(zaehler3.alle.count)") }
            return g.isEmpty ? nil : g.joined(separator: "; ")
        }
        if let meldung4 { f.append("Pausengrund: " + meldung4) }

        // 5. Systemmodell nicht bereit: KI-Stufe tut nichts, der Grund ist abrufbar, Textstufe läuft normal
        let zaehler4 = TagsSammler<Int>()
        let meldung5 = await tagsBibliothek("ki-nicht-bereit", text: true, ki: true, kiErzeuger: { _ in zaehler4.add(1); return "Ersatz-Beschreibung." },
                                            kiZustand: { .nichtVerfuegbar(grund: "Apple Intelligence ist ausgeschaltet.") }) { u in
            let (a, d, sicht) = (u.a, u.d, u.sicht)
            let k = await a.semantikTestKarte(name: "Eins.pdf", text: lang1)
            await d.starteTagPflege(pause: .zero)
            await d.warteAufPflege()
            var g: [String] = []
            if zaehler4.alle.count != 0 || tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='ki'") != 0 { g.append("KI-Stufe lief, obwohl das Modell nicht bereit ist") }
            if d.kiZustand() != .nichtVerfuegbar(grund: "Apple Intelligence ist ausgeschaltet.") { g.append("Zustand nicht durchgereicht") }
            let b = await d.beschreibung(fuer: k)
            if b == nil || b?.ki == true { g.append("kein extraktiver Rückfall: \(String(describing: b))") }
            return g.isEmpty ? nil : g.joined(separator: "; ")
        }
        if let meldung5 { f.append("nicht bereit: " + meldung5) }

        // 6. Ohne eingeschalteten KI-Schalter wird der Erzeuger nie gerufen (auch wenn einer vorhanden ist)
        let zaehler5 = TagsSammler<Int>()
        let meldung6 = await tagsBibliothek("ki-aus-schalter", text: true, ki: nil, kiErzeuger: { _ in zaehler5.add(1); return "Ersatz-Beschreibung." }) { u in
            let (a, d) = (u.a, u.d)
            _ = await a.semantikTestKarte(name: "Eins.pdf", text: lang1)
            await d.starteTagPflege(pause: .zero)
            await d.warteAufPflege()
            return zaehler5.alle.isEmpty ? nil : "Erzeuger ohne eingeschalteten Schalter gerufen"
        }
        if let meldung6 { f.append("Schalter aus: " + meldung6) }
        return f.isEmpty ? nil : f.joined(separator: " | ")
    }
}
#endif
