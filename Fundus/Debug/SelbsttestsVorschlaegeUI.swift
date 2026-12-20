#if DEBUG
import Foundation

/// Selbsttests der Oberflächen-Anbindung der Tag-Vorschläge (Paket U3): Standard AUS, Anbindung wiederholbar, Neuladen nur bei der gezeigten
/// Karte, Farbnamen → Punkt, Statustexte, „Verwerfen“ wieder zulassen, Namensänderung rechnet neu, Übernehmen/Verwerfen/Kommentar mit
/// „Widerrufen“. Angemeldet in `gruppenIntegration()`. Die Funktionen werden nie dauerhaft eingeschaltet: Die Tests benutzen flüchtige
/// Suiten (absoluter Pfad im Testordner) und eigene Bibliotheken; der Test mit der geöffneten Bibliothek läuft nur auf der Demo
/// (nicht mit `--bibliothek-kopie`) und stellt alles wieder her.
extension Selbsttests {
    static func gruppeVorschlaegeUI() {
        registriere("Vorschläge/UI: Standard AUS – nichts dauerhaft gespeichert, Anzeige gleich Dienst, keine tag_*-Tabelle in der geöffneten Bibliothek") {
            let app = kontext.app
            guard let dienst = app.tags else { return "kein Tag-Dienst an der geöffneten Sammlung" }
            if Entwicklung.vorschlaegeAn { return ueberspringe("-FundusVorschlaege schaltet die Stufen für diesen Lauf ein") }
            var fehler: [String] = []
            // Schaltete ein früherer Lauf (oder `defaults`) etwas dauerhaft ein, steht der Schlüssel in der Domäne der Dev-App.
            let dom = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
            for s in Tagassistent.Stufe.allCases where dom?[s.schluessel] != nil { fehler.append("„\(s.schluessel)“ steht dauerhaft in den Einstellungen der Dev-App") }
            if dienst.irgendeineStufeAktiv { fehler.append("eine Stufe ist an") }
            let m = app.intelligenz
            if m.tagsText != dienst.aktiv(.text) || m.tagsBild != dienst.aktiv(.bild) || m.tagsKI != dienst.aktiv(.ki) { fehler.append("Anzeige und Dienst stimmen nicht überein") }
            if !dienst.irgendeineStufeAktiv, vorschlaegeTabellen(kontext.db) { fehler.append("Tabelle `tag_*` in einer Bibliothek, in der alles aus ist") }
            if await dienst.laeuft { fehler.append("Analyse läuft, obwohl alles aus ist") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Vorschläge/UI: Anbindung wiederholbar (Sammlung wechseln) – neuer Dienst, Anzeige zurückgesetzt, bei „aus“ nichts angelegt") {
            let app = kontext.app
            guard let a = app.ablage, let alt = app.tags else { return "keine Sammlung geöffnet" }
            if Entwicklung.vorschlaegeAn { return ueberspringe("-FundusVorschlaege schaltet die Stufen für diesen Lauf ein") }
            var fehler: [String] = []
            for _ in 0..<2 { await app.starteTagVorschlaege(fuer: a) }
            guard let neu = app.tags else { return "kein Dienst nach dem Anbinden" }
            if neu === alt { fehler.append("derselbe Dienst nach dem Wechsel") }
            if app.intelligenz.tagsFortschritt != .leer { fehler.append("Fortschritt nicht zurückgesetzt") }
            if app.intelligenz.tagsText || app.intelligenz.tagsBild || app.intelligenz.tagsKI { fehler.append("Anzeige zeigt eine Stufe als an") }
            if !neu.irgendeineStufeAktiv, vorschlaegeTabellen(kontext.db) { fehler.append("Tabelle `tag_*` angelegt, obwohl alles aus ist") }
            if await neu.laeuft { fehler.append("Analyse gestartet, obwohl alles aus ist") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Vorschläge/UI: Inspektor lädt nur neu, wenn die gezeigte Karte betroffen ist (nicht bei Mehrfachauswahl, nicht bei fremden Karten)") {
            let app = kontext.app
            guard app.eintraege.count >= 2 else { return uebersprungen("weniger als zwei Karten") }
            let (a, b) = (app.eintraege[0].id, app.eintraege[1].id)
            let (auswahl0, markierung0) = (app.auswahl, app.markierung)
            defer { app.auswahl = auswahl0; app.markierung = markierung0 }
            let m = app.intelligenz
            var fehler: [String] = []
            app.markierung = []
            app.auswahl = .karte(a)
            var stand = m.tagsStand
            app.tagsKartenNeu([b]); if m.tagsStand != stand { fehler.append("fremde Karte löste ein Neuladen aus") }
            app.tagsKartenNeu([a, b]); if m.tagsStand != stand + 1 { fehler.append("gezeigte Karte löste kein Neuladen aus") }
            stand = m.tagsStand
            app.markierung = [.karte(a), .karte(b)]
            app.tagsKartenNeu([a]); if m.tagsStand != stand { fehler.append("Mehrfachauswahl lud neu") }
            app.markierung = []; app.auswahl = nil
            app.tagsKartenNeu([a]); if m.tagsStand != stand { fehler.append("ohne Auswahl lud der Inspektor neu") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Vorschläge/UI: Farbnamen → Objektfarben-Punkt (alle 12 Namen, nur Palettenfarben, Neutrale ohne Punkt)") {
            let namen = ["rot", "orange", "gelb", "grün", "türkis", "blau", "violett", "rosa", "braun", "schwarz", "weiß", "grau"]
            var fehler: [String] = []
            for n in namen {
                let i = Vorschlagsfarbe.index(n)
                if TagFarben.neutral.contains(n) { if i != nil { fehler.append("\(n) hat einen Punkt") } }
                else if let i { if !(0..<Design.objektFarben.count).contains(i) { fehler.append("\(n) → \(i) außerhalb der Palette") } }
                else { fehler.append("\(n) ohne Punkt") }
            }
            if Vorschlagsfarbe.index("Grün") != 2 || Vorschlagsfarbe.index("blau") != 5 || Vorschlagsfarbe.index("violett") != 0 { fehler.append("Zuordnung Grün/Blau/Violett") }
            if Design.objektNamen.count != Design.objektFarben.count { fehler.append("Namen und Farben der Palette gleich lang") }
            if Vorschlagsfarbe.index("") != nil || Vorschlagsfarbe.index("kampagne") != nil { fehler.append("Nicht-Farben haben einen Punkt") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Vorschläge/UI: Statustexte (n von m, läuft, Rest, leer, aus) und Fortschritt-Nullwert") {
            typealias M = IntelligenzModell
            func t(_ e: Int, _ g: Int) -> TagFortschritt.Teil { .init(erledigt: e, gesamt: g) }
            var fehler: [String] = []
            func pruefe(_ ist: String?, _ soll: String?, _ was: String) { if ist != soll { fehler.append("\(was): „\(ist ?? "nil")“ statt „\(soll ?? "nil")“") } }
            pruefe(M.tagsStatusText(aktiv: true, teil: t(14, 14), laeuft: false, einheit: "Karten analysiert", leer: "L"), "14 von 14 Karten analysiert", "fertig")
            pruefe(M.tagsStatusText(aktiv: true, teil: t(3, 14), laeuft: true, einheit: "Karten analysiert", leer: "L"), "3 von 14 Karten analysiert …", "läuft")
            pruefe(M.tagsStatusText(aktiv: true, teil: t(3, 14), laeuft: false, einheit: "Karten analysiert", leer: "L"),
                   "3 von 14 Karten analysiert – der Rest wird beim nächsten Start nachgeholt", "steht")
            pruefe(M.tagsStatusText(aktiv: true, teil: t(0, 0), laeuft: false, einheit: "Karten analysiert", leer: "Noch keine Karte mit Text"), "Noch keine Karte mit Text", "leer")
            pruefe(M.tagsStatusText(aktiv: true, teil: t(0, 0), laeuft: true, einheit: "Karten analysiert", leer: "L"), "Zählt …", "zählt")
            pruefe(M.tagsStatusText(aktiv: false, teil: t(5, 5), laeuft: false, einheit: "Karten analysiert", leer: "L"), nil, "aus")
            if TagFortschritt.leer.laeuft || TagFortschritt.leer.text.gesamt != 0 { fehler.append("TagFortschritt.leer ist nicht leer") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Vorschläge/UI: Textstand umfasst den Namen (Umbenennen rechnet neu, ohne Änderung nicht), Hash ohne Namen unverändert") {
            var fehler: [String] = []
            if TagAnalyse.texthash("abc") != TagAnalyse.texthash("abc", name: "") { fehler.append("Hash ohne Namen geändert") }
            if TagAnalyse.texthash("abc", name: "a.pdf") == TagAnalyse.texthash("abc", name: "b.pdf") || TagAnalyse.texthash("abc", name: "a.pdf") == TagAnalyse.texthash("abc") { fehler.append("Name geht nicht in den Hash ein") }
            let r = await tagsBibliothek("u3-name") { u in
                let (a, d, sicht) = (u.a, u.d, u.sicht)
                let id = await a.semantikTestKarte(name: "Alt.pdf", text: TagsTestdaten.angebot)
                await d.starteTagPflege(pause: .zero); await d.warteAufPflege()
                func stand() -> Double? { sicht.lies("SELECT berechnet FROM tag_analysestand WHERE quelle='text' AND eintrag_id=?", [.ganz(id)]) { $0.komma(0) }.first }
                let s0 = stand()
                await d.aktualisiere(karte: id)
                if stand() != s0 { return "ohne Änderung neu gerechnet" }
                sicht.schreibe("UPDATE eintrag SET name=? WHERE id=?", [.text("Neu.pdf"), .ganz(id)])
                await d.aktualisiere(karte: id)
                let s1 = stand()
                if s1 == s0 { return "nach dem Umbenennen nicht neu gerechnet" }
                await d.aktualisiere(karte: id)
                if stand() != s1 { return "nach dem Umbenennen zweimal gerechnet" }
                return nil
            }
            if let r { fehler.append(r) }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        tagsRegistriere("Vorschläge/UI: Verwerfen lässt sich zurücknehmen (alle Schreibweisen; Ablehnung ohne Vorschlag verschwindet ganz)", beideModi: true) {
            await tagsBibliothek("u3-zulassen") { u in
                let (a, d) = (u.a, u.d)
                let id = await a.semantikTestKarte(name: "Angebot.pdf", text: TagsTestdaten.angebot)
                await d.starteTagPflege(pause: .zero); await d.warteAufPflege()
                let vor = (await d.vorschlaege(fuer: id)).map(\.tag)
                guard let tag = vor.first else { return "keine Vorschläge" }
                var f: [String] = []
                guard await d.verwirf(karte: id, tag: tag.uppercased()) else { return "Verwerfen scheiterte" }
                if (await d.vorschlaege(fuer: id)).contains(where: { $0.id == tag.lowercased() }) { f.append("verworfener Vorschlag noch da") }
                guard await d.lasseWiederZu(karte: id, tag: tag.lowercased()) else { return "Wieder-Zulassen scheiterte" }
                if !(await d.vorschlaege(fuer: id)).contains(where: { $0.id == tag.lowercased() }) { f.append("Vorschlag nach dem Zulassen nicht zurück") }
                if await a.tagsAbgelehnt(id).contains(tag.lowercased()) { f.append("Ablehnung steht noch") }
                // Eine Ablehnung ohne Vorschlag (Zeile `quelle = 'abgelehnt'`) verschwindet ganz.
                await d.verwirf(karte: id, tag: "zzfrei")
                if !(await a.tagsAbgelehnt(id)).contains("zzfrei") { f.append("Ablehnung ohne Vorschlag nicht gemerkt") }
                await d.lasseWiederZu(karte: id, tag: "ZZFrei")
                if !(await a.tagsAbgelehnt(id)).isEmpty { f.append("Ablehnung ohne Vorschlag bleibt: \(await a.tagsAbgelehnt(id))") }
                if await !d.lasseWiederZu(karte: id, tag: "gibtesnicht") { f.append("Zulassen eines nie abgelehnten Tags meldet Fehler") }
                // Eine neue Analyse bringt die Vorschläge nicht doppelt zurück.
                await d.berechneNeu(pause: .zero)
                let nach = (await d.vorschlaege(fuer: id)).map(\.tag)
                if Set(nach).count != nach.count { f.append("Vorschläge doppelt: \(nach)") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Vorschläge/UI: Übernehmen, Verwerfen, Alle übernehmen (Rückfrage ab 6) und Kommentar sind widerrufbar – Demo-Bibliothek, danach wiederhergestellt") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil, app.aktivBoard == 1,
                  let k = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }), let a = app.ablage else { return uebersprungen("keine Demo-Bibliothek auf Leinwand 1") }
            let id = k.id, tagsVor = k.tags, kommentarVor = k.kommentar
            return await basisTestordner("vorschlaege-ui") { @MainActor ordner -> String? in
                let suite = ordner.appendingPathComponent("einstellungen").path
                guard let ein = UserDefaults(suiteName: suite) else { return "Einstellungen nicht angelegt" }
                defer { ein.removePersistentDomain(forName: suite) }
                ein.set(true, forKey: Tagassistent.schluesselText)
                let dienst = Tagassistent(ablage: a, einstellungen: ein, vorschauOrdner: ordner, pausenGrund: { nil })
                let alt = app.tags
                app.tags = dienst
                defer { app.tags = alt }
                @MainActor func karte() -> Eintrag? { app.eintraege.first { $0.id == id } }
                @MainActor func dbTags() -> String { kontext.db.lies("SELECT tags FROM eintrag WHERE id=?", [.ganz(id)]) { $0.text(0) }.first ?? "?" }
                @MainActor func dbKommentar() -> String { kontext.db.lies("SELECT kommentar FROM eintrag WHERE id=?", [.ganz(id)]) { $0.text(0) }.first ?? "?" }
                func abwarten(_ was: String, _ bedingung: () async -> Bool) async -> Bool {
                    for _ in 0..<60 { if await bedingung() { return true }; try? await Task.sleep(nanoseconds: 100_000_000) }
                    return false
                }
                func imVolltext(_ wort: String) async -> Bool { await a.globalSuche(wort).contains { $0.id == id } }
                var f: [String] = []
                let gefunden = Set(tagsVor.split(separator: " ").map { $0.lowercased() })

                // Übernehmen: ein Schritt, Volltext folgt; Widerrufen und Wiederholen auch.
                app.uebernehmeVorschlaege(id, ["zzneu1", "zzneu2"])
                if karte()?.tagListe.contains("zzneu1") != true || karte()?.tagListe.contains("zzneu2") != true { f.append("Übernehmen setzt die Schlagworte nicht") }
                if !(await abwarten("Volltext") { await imVolltext("zzneu1") }) { f.append("übernommenes Schlagwort nicht im Volltext") }
                app.rueckgaengig()
                if karte()?.tags != tagsVor { f.append("Widerrufen stellt die Schlagworte nicht her: \(karte()?.tags ?? "nil")") }
                if !(await abwarten("DB") { dbTags() == tagsVor }) { f.append("Datenbank nach Widerrufen: \(dbTags())") }
                if !(await abwarten("Volltext") { await !imVolltext("zzneu1") }) { f.append("Widerrufen lässt das alte Schlagwort im Volltext") }
                app.wiederherstellen()
                if karte()?.tagListe.contains("zzneu1") != true { f.append("Wiederholen setzt die Schlagworte nicht") }
                if !(await abwarten("Volltext") { await imVolltext("zzneu1") }) { f.append("Wiederholen: Schlagwort nicht im Volltext") }
                app.rueckgaengig()
                if !(await abwarten("DB") { dbTags() == tagsVor }) { f.append("Datenbank nach zweitem Widerrufen: \(dbTags())") }

                // Verwerfen: Ablehnung in der Datenbank, Widerrufen lässt wieder zu, Wiederholen lehnt wieder ab.
                app.verwirfVorschlag(id, "ZZVerwerfen")
                if app.verworfeneVorschlaege[id] != ["zzverwerfen"] { f.append("Spiegel der Ablehnungen: \(String(describing: app.verworfeneVorschlaege[id]))") }
                if !(await abwarten("Ablehnung") { await a.tagsAbgelehnt(id).contains("zzverwerfen") }) { f.append("Ablehnung nicht gespeichert") }
                app.rueckgaengig()
                if !(app.verworfeneVorschlaege[id] ?? []).isEmpty { f.append("Widerrufen leert den Spiegel nicht") }
                if !(await abwarten("Ablehnung weg") { await !a.tagsAbgelehnt(id).contains("zzverwerfen") }) { f.append("Widerrufen lässt die Ablehnung stehen") }
                app.wiederherstellen()
                if !(await abwarten("Ablehnung") { await a.tagsAbgelehnt(id).contains("zzverwerfen") }) { f.append("Wiederholen lehnt nicht wieder ab") }
                app.rueckgaengig()
                if !(await abwarten("Ablehnung weg") { await !a.tagsAbgelehnt(id).contains("zzverwerfen") }) { f.append("Ablehnung nach dem Aufräumen") }

                // Alle übernehmen: bis 5 ohne Frage, ab 6 mit Frage; jeweils ein Widerrufen-Schritt.
                guard let e = karte() else { return "Karte weg" }
                app.uebernehmeAlleVorschlaege(e, ["zza1", "zza2", "zza3", "zza4", "zza5"])
                if app.alleVorschlaegeFrage != nil { f.append("Rückfrage schon bei 5 Vorschlägen") }
                if (karte()?.tagListe.filter { $0.hasPrefix("zza") }.count ?? 0) != 5 { f.append("5 Vorschläge nicht übernommen") }
                app.rueckgaengig()
                if karte()?.tags != tagsVor { f.append("ein Widerrufen stellt „Alle übernehmen“ nicht her: \(karte()?.tags ?? "nil")") }
                app.uebernehmeAlleVorschlaege(e, ["zzb1", "zzb2", "zzb3", "zzb4", "zzb5", "zzb6"])
                if app.alleVorschlaegeFrage?.tags.count != 6 { f.append("keine Rückfrage bei 6 Vorschlägen") }
                if karte()?.tags != tagsVor { f.append("vor der Bestätigung wurde schon übernommen") }
                app.bestaetigeAlleVorschlaege()
                if app.alleVorschlaegeFrage != nil || (karte()?.tagListe.filter { $0.hasPrefix("zzb") }.count ?? 0) != 6 { f.append("Bestätigen übernimmt nicht alle 6") }
                app.rueckgaengig()
                if karte()?.tags != tagsVor { f.append("ein Widerrufen stellt die bestätigte Übernahme nicht her") }
                if !(await abwarten("DB") { dbTags() == tagsVor }) { f.append("Datenbank nach „Alle übernehmen“ widerrufen: \(dbTags())") }

                // Kommentar: nur auf Aufruf, widerrufbar; derselbe Text ändert nichts.
                app.setzeKartenKommentar(id, "Zzprüftext")
                if karte()?.kommentar != "Zzprüftext" { f.append("Kommentar nicht gesetzt") }
                if !(await abwarten("Kommentar") { dbKommentar() == "Zzprüftext" }) { f.append("Kommentar nicht gespeichert: \(dbKommentar())") }
                app.rueckgaengig()
                if karte()?.kommentar != kommentarVor { f.append("Widerrufen stellt den Kommentar nicht her") }
                if !(await abwarten("Kommentar") { dbKommentar() == kommentarVor }) { f.append("Kommentar in der Datenbank nach Widerrufen: \(dbKommentar())") }
                app.wiederherstellen()
                if karte()?.kommentar != "Zzprüftext" { f.append("Wiederholen setzt den Kommentar nicht") }
                app.rueckgaengig()
                let schritte = app.kannUndo
                app.setzeKartenKommentar(id, kommentarVor)   // derselbe Text: kein Schritt, keine Änderung
                if app.kannUndo != schritte { f.append("derselbe Kommentar legte einen Schritt an") }

                // Aufräumen: nichts bleibt in der Demo-Bibliothek zurück (die Tabellen selbst sind erst bei Gebrauch entstanden).
                _ = await abwarten("DB") { dbTags() == tagsVor && dbKommentar() == kommentarVor }
                await dienst.loescheAlles()
                if !gefunden.isSubset(of: Set(dbTags().split(separator: " ").map { $0.lowercased() })) { f.append("Schlagworte der Karte verändert") }
                if dbTags() != tagsVor || dbKommentar() != kommentarVor { f.append("Karte nicht wiederhergestellt: „\(dbTags())“ / „\(dbKommentar())“") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    /// Gibt es in der Bibliothek irgendeine Tabelle der Tag-Vorschläge?
    static func vorschlaegeTabellen(_ sicht: Datenbank) -> Bool {
        !sicht.lies("SELECT 1 FROM sqlite_master WHERE type='table' AND name LIKE 'tag\\_%' ESCAPE '\\'") { $0.ganz(0) }.isEmpty
    }
}
#endif
