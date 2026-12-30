#if DEBUG
import AppKit
import SwiftUI
import Foundation

/// Selbsttests der Sync-Schutz-Oberfläche (Paket U6): Banner-Auswahl und -Texte (rein), das Banner im Chrome-Budget, die Sperr-Frage
/// (Antwort genau einmal, „Abbrechen“ ändert nichts – nur auf der Demo), die Sitzung nach dem Start, die Vorab-Sicherung über die eigene
/// Verbindung und die geänderten Texte. Angemeldet in `gruppenIntegration()`. Kein Test schreibt in die Einstellungen (`journalModus`,
/// `dbOrt`) oder öffnet Finder und Dialoge; `app.syncHinweise`/`syncVerborgen` werden nur synchron (ohne `await` dazwischen) gesetzt und zurückgestellt.
extension Selbsttests {
    private static let fremdeSperre = Sperrdatei.Inhalt(sitzung: "test-sitzung", host: "Test-Mac (Beispiel)", geraet: "test-fremd", benutzer: "beispiel",
                                                         pid: 4242, appVersion: "1.3", start: Date().addingTimeInterval(-600), herzschlag: Date().addingTimeInterval(-3))

    static func gruppeSyncUI() {
        registriere("Sync/UI: Banner-Auswahl – schwerste zuerst, Vorab-Hinweis dazwischen, Ausblenden nach Text, jede Art hat eine Überschrift") {
            var fehler: [String] = []
            func erwarte(_ ok: Bool, _ was: String) { if !ok { fehler.append(was) } }
            let jetzt = Date()
            let h: [SyncSchutz.Hinweis] = SyncSchutz.sortiere([.sperreVeraltet(fremdeSperre, jetzt: jetzt), .dateiFehlt(), .sperrdateiFehler("x")])
            let alle = SyncAnzeige.meldungen(hinweise: h, vorab: .angelegt(URL(fileURLWithPath: "/x/Fundus.db.vor-1.3")), verborgen: [])
            erwarte(alle.count == 4, "4 Zeilen erwartet, \(alle.count)")
            erwarte(alle.first?.id == "dateiFehlt" && alle.first?.schwere == .kritisch, "kritischer Hinweis nicht vorn: \(alle.map(\.id))")
            erwarte(alle.map(\.schwere) == alle.map(\.schwere).sorted(by: >), "nicht nach Schwere sortiert: \(alle.map(\.id))")
            erwarte(alle.contains { $0.id == "vorab" && $0.schwere == .info }, "Vorab-Hinweis fehlt")
            let ohne = SyncAnzeige.meldungen(hinweise: h, vorab: nil, verborgen: [alle[0].schluessel])
            erwarte(ohne.count == 2 && !ohne.contains { $0.id == "dateiFehlt" }, "Ausblenden greift nicht: \(ohne.map(\.id))")
            var anders = h; anders[0] = SyncSchutz.Hinweis(art: h[0].art, schwere: h[0].schwere, text: h[0].text + " (neuer Befund)")
            let wieder = SyncAnzeige.meldungen(hinweise: anders, vorab: nil, verborgen: Set(alle.map(\.schluessel)))
            erwarte(wieder.contains { $0.id == h[0].art.rawValue }, "geänderter Text zeigt einen ausgeblendeten Hinweis nicht wieder")
            erwarte(SyncAnzeige.meldungen(hinweise: [], vorab: .nichtNoetig, verborgen: []).isEmpty, "nichtNoetig erzeugt eine Zeile")
            erwarte(SyncAnzeige.meldungen(hinweise: [], vorab: .vorhanden(URL(fileURLWithPath: "/x")), verborgen: []).isEmpty, "vorhanden erzeugt eine Zeile")
            // Texte bleiben ungekürzt: Die Zeile trägt den Volltext der Logik.
            erwarte(alle.first { $0.id == "sperreVeraltet" }?.text == Sperrdatei.veraltetText(fremdeSperre, jetzt: jetzt), "Volltext des Hinweises verändert")
            let treffer = [KonfliktKopien.Treffer(name: "Fundus (conflicted copy 2026-12-18 093012).db", dienst: "Nextcloud", art: .datenbank, sicherheit: .belegt)]
            let arten: [SyncSchutz.Hinweis] = [.sperreVeraltet(fremdeSperre, jetzt: jetzt), .fremdeSperre(fremdeSperre, jetzt: jetzt), .sperrdateiFehler("x"),
                                               SyncSchutz.Hinweis.konfliktkopien(treffer)!, .dateiErsetzt(), .dateiFehlt(), .dateiGeaendert(),
                                               .modusNichtUmgestellt(gewuenscht: .delete, tatsaechlich: .wal),
                                               SyncSchutz.Hinweis(art: .nebendateien, schwere: .warnung, text: "n")]
            let titel = arten.map(SyncAnzeige.titel)
            erwarte(Set(arten.map(\.art)).count == 9, "Testliste deckt nicht alle neun Arten ab")   // `Art` ist nicht CaseIterable
            erwarte(titel.allSatisfy { !$0.isEmpty && $0.count <= 45 } && Set(titel).count == titel.count, "Überschriften leer, zu lang oder doppelt: \(titel)")
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sync/UI: Vorab-Hinweis – Texte für angelegt und fehlgeschlagen; nichts für vorhanden oder nicht nötig") {
            var fehler: [String] = []
            let a = SyncAnzeige.vorab(.angelegt(URL(fileURLWithPath: "/x/Fundus.db.vor-1.3")))
            if a?.schwere != .info || a?.text.contains("Fundus.db.vor-1.3") != true || a?.text.contains("1.3") != true { fehler.append("angelegt: \(String(describing: a))") }
            let f = SyncAnzeige.vorab(.fehlgeschlagen("zu wenig freier Speicherplatz"))
            if f?.schwere != .warnung || f?.text.contains("zu wenig freier Speicherplatz") != true || f?.text.contains("Die Bibliothek ist trotzdem geöffnet") != true { fehler.append("fehlgeschlagen: \(String(describing: f))") }
            if SyncAnzeige.vorab(nil) != nil || SyncAnzeige.vorab(.nichtNoetig) != nil || SyncAnzeige.vorab(.vorhanden(URL(fileURLWithPath: "/x"))) != nil { fehler.append("Hinweis ohne Anlass") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sync/UI: Vorab-Sicherung über die eigene Verbindung – legt an, einmalig, ändert den Journal-Modus nicht, fehlende Datei = nil") {
            await basisTestordner("vorab") { ordner in
                var fehler: [String] = []
                let db = ordner.appendingPathComponent("Fundus.db")
                if Vorabsicherung.pruefeEigenstaendig(dbURL: db) != nil { fehler.append("fehlende Datei liefert ein Ergebnis") }
                guard let d = try? Datenbank(pfad: db.path, journal: .delete) else { return "Testdatenbank nicht angelegt" }
                d.exec("CREATE TABLE eintrag(id INTEGER PRIMARY KEY, x TEXT); INSERT INTO eintrag(x) VALUES('a'); PRAGMA user_version=0;")
                d.schliesse()
                let erst = Vorabsicherung.pruefeEigenstaendig(dbURL: db)
                guard case .angelegt(let kopie)? = erst else { return "erstes Mal: \(String(describing: erst)) statt .angelegt" }
                if kopie != Vorabsicherung.ziel(fuer: db) || !FileManager.default.fileExists(atPath: kopie.path) { fehler.append("Kopie fehlt: \(kopie.path)") }
                if Vorabsicherung.pruefeEigenstaendig(dbURL: db) != .nichtNoetig { fehler.append("zweites Mal nicht .nichtNoetig") }
                let nach = try? Datenbank(pfad: db.path)
                let version = nach?.lies("PRAGMA user_version", [], { $0.ganz(0) }).first
                let modus = nach?.lies("PRAGMA journal_mode", [], { $0.text(0) }).first
                nach?.schliesse()
                if version != Vorabsicherung.zielVersion { fehler.append("user_version nicht 13") }
                if modus != "delete" { fehler.append("Journal-Modus verändert") }
                let neben = (try? FileManager.default.contentsOfDirectory(atPath: ordner.path).sorted()) ?? []
                if neben != ["Fundus.db", "Fundus.db.vor-1.3"] { fehler.append("Ordner: \(neben)") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("Sync/UI: Banner – Höhe im Chrome-Budget (\(Int(Chrome.bannerHoehe)) pt), Breite ≤ \(Int(Chrome.inspektorBreite)) pt, auch mit dem längsten Konfliktkopien-Text") {
            let app = kontext.app
            var fehler: [String] = []
            let namen = ["Fundus (conflicted copy 2026-12-18 093012).db", "Fundus (conflicted copy 2026-12-18 093012).db-wal", "Fundus (conflicted copy 2026-12-18 093012).db-shm"]
            let treffer = namen.map { KonfliktKopien.Treffer(name: $0, dienst: "Nextcloud", art: $0.hasSuffix("-wal") ? .wal : ($0.hasSuffix("-shm") ? .shm : .datenbank), sicherheit: .belegt) }
            let hinweise: [SyncSchutz.Hinweis] = [SyncSchutz.Hinweis.konfliktkopien(treffer)!, .fremdeSperre(fremdeSperre, jetzt: Date()), .dateiErsetzt(), .dateiFehlt(),
                                                  .modusNichtUmgestellt(gewuenscht: .delete, tatsaechlich: .wal)]
            let meldungen = SyncAnzeige.meldungen(hinweise: hinweise, vorab: .fehlgeschlagen(String(repeating: "zu wenig freier Speicherplatz ", count: 8)), verborgen: [])
            for m in meldungen {
                let banner = SyncBanner(meldung: m, weitere: 12)
                let aussen = NSHostingView(rootView: banner.environmentObject(app).frame(width: Chrome.inspektorBreite))
                aussen.layoutSubtreeIfNeeded()
                let g = aussen.fittingSize
                if g.height > Chrome.bannerHoehe + 0.5 { fehler.append("\(m.id): \(Int(g.height)) pt hoch") }
                if g.width > Chrome.inspektorBreite + 0.5 { fehler.append("\(m.id): \(Int(g.width)) pt breit") }
                // Der Inhalt selbst muss in die Höhe passen (der Rahmen schneidet sonst still ab): natürliche Höhe der Zeile, ohne den festen Rahmen.
                let innen = NSHostingView(rootView: banner.inhalt.environmentObject(app).frame(width: Chrome.inspektorBreite).fixedSize(horizontal: false, vertical: true))
                innen.layoutSubtreeIfNeeded()
                if innen.fittingSize.height > Chrome.bannerHoehe - 8 { fehler.append("\(m.id): Inhalt \(Int(innen.fittingSize.height)) pt hoch, Rahmen \(Int(Chrome.bannerHoehe)) pt") }
                if innen.fittingSize.height < 20 { fehler.append("\(m.id): Ansicht leer (\(Int(innen.fittingSize.height)) pt)") }
            }
            if Chrome.kontextHoehe < Chrome.bannerHoehe + 2 * Chrome.pilleHoehe + Chrome.inspektorHoehe + Chrome.vorschlagsZeile { fehler.append("kontextHoehe rechnet das Banner nicht ein") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sync/UI: Banner-Zustand der App – Auswahl, Ausblenden, Überlagerung (Details-Sheet, Sperr-Frage)") {
            let app = kontext.app
            var fehler: [String] = []
            let hinweiseVorher = app.syncHinweise, verborgenVorher = app.syncVerborgen, vorabVorher = app.vorabErgebnis
            defer { app.syncHinweise = hinweiseVorher; app.syncVerborgen = verborgenVorher; app.vorabErgebnis = vorabVorher; app.zeigeSyncDetails = false; app.sperrFrage = nil }
            app.syncVerborgen = []; app.vorabErgebnis = nil
            app.syncHinweise = SyncSchutz.sortiere([.dateiGeaendert(), .dateiFehlt()])
            let m = app.syncMeldungen
            if m.first?.id != "dateiFehlt" || m.count != 2 { fehler.append("Banner-Zeilen: \(m.map(\.id))") }
            if let erste = m.first { app.verbergeSyncMeldung(erste) }
            if app.syncMeldungen.first?.id != "dateiGeaendert" || app.syncMeldungen.count != 1 { fehler.append("nach dem Ausblenden: \(app.syncMeldungen.map(\.id))") }
            if app.syncHinweise.count != 2 { fehler.append("Ausblenden hat Hinweise entfernt") }   // nur die Anzeige, nie die Befunde
            let ohneOffen = HauptAnsicht.ueberlagerungOffen(app)
            app.zeigeSyncDetails = true
            if !HauptAnsicht.ueberlagerungOffen(app) { fehler.append("Details-Sheet fehlt in `ueberlagerungOffen`") }
            app.zeigeSyncDetails = false
            app.sperrFrage = SperrFrage(frage: SyncSchutz.Frage(titel: "t", text: "x"))
            if !HauptAnsicht.ueberlagerungOffen(app) { fehler.append("Sperr-Frage fehlt in `ueberlagerungOffen`") }
            app.sperrFrage = nil
            if HauptAnsicht.ueberlagerungOffen(app) != ohneOffen { fehler.append("Überlagerung bleibt offen") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sync/UI: Sperr-Frage – genau eine Antwort (Knopf, Esc, zweite Frage), danach nichts mehr offen") {
            let app = kontext.app
            var fehler: [String] = []
            let frage = SyncSchutz.Frage(titel: "Frage", text: "Text")
            @MainActor func stelle() async -> Task<SyncSchutz.Antwort, Never> {
                let t = Task { await app.frageNachSperre(frage) }
                await Entwicklung.warte("Sperr-Frage", 5) { app.sperrFrage != nil }
                return t
            }
            var t = await stelle()
            app.beantworteSperrFrage(.trotzdem); app.beantworteSperrFrage(.abbrechen)   // die zweite Antwort darf nichts mehr ändern und nicht abstürzen
            if await t.value != .trotzdem { fehler.append("erste Antwort zählt nicht") }
            if app.sperrFrage != nil { fehler.append("Frage nach der Antwort noch offen") }
            t = await stelle()
            app.beantworteSperrFrage(.abbrechen)   // Esc/Schließen des Sheets ruft genau das
            if await t.value != .abbrechen { fehler.append("Abbrechen kommt nicht an") }
            t = await stelle()
            let zweite = Task { await app.frageNachSperre(frage) }
            if await t.value != .abbrechen { fehler.append("eine zweite Frage lässt die erste hängen oder bejaht sie") }
            app.beantworteSperrFrage(.trotzdem)
            if await zweite.value != .trotzdem { fehler.append("zweite Frage nicht beantwortbar") }
            app.beantworteSperrFrage(.abbrechen)   // ohne offene Frage: No-op
            if app.sperrFrage != nil { fehler.append("am Ende noch eine Frage offen") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sync/UI: „Abbrechen“ in der Sperr-Frage ändert nichts (Sammlung, Ort, Einstellungen, fremde Sperrdatei)") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil else { return uebersprungen("öffnet eine zweite Bibliothek: nur auf der Demo") }
            return await basisTestordner("sperre") { ordner in
                var fehler: [String] = []
                let lock = ordner.appendingPathComponent(Sperrdatei.dateiname)
                var s = fremdeSperre; s.herzschlag = Date()
                let bytes = Sperrdatei.kodiere(s)
                guard (try? bytes.write(to: lock)) != nil else { return "Sperrdatei nicht geschrieben" }
                let id = Bundle.main.bundleIdentifier ?? ""
                let gespeichertVorher = UserDefaults.standard.persistentDomain(forName: id)?["dbOrt"] as? String
                let ablageVorher = app.ablage, ortVorher = app.dbOrt, sitzungVorher = app.sync
                let t = Task { await app.waehleOrt(ordner) }
                await Entwicklung.warte("Sperr-Frage", 10) { app.sperrFrage != nil }
                guard let frage = app.sperrFrage?.frage else { t.cancel(); return "keine Sperr-Frage für eine frische fremde Sperre" }
                if !frage.text.contains("Test-Mac (Beispiel)") || !frage.text.contains("keine echte Sperre") { fehler.append("Fragetext: \(frage.text)") }
                if !HauptAnsicht.ueberlagerungOffen(app) { fehler.append("offene Frage zählt nicht als Überlagerung") }
                app.beantworteSperrFrage(.abbrechen)
                await t.value
                if app.ablage !== ablageVorher || app.dbOrt != ortVorher || !app.bereit { fehler.append("die bisherige Sammlung wurde angefasst") }
                if app.sync !== sitzungVorher { fehler.append("die Sync-Sitzung der bisherigen Sammlung wurde ersetzt") }
                if (try? Data(contentsOf: lock)) != bytes { fehler.append("fremde Sperrdatei verändert") }
                if (UserDefaults.standard.persistentDomain(forName: id)?["dbOrt"] as? String) != gespeichertVorher { fehler.append("gemerkter Ort (dbOrt) geändert") }
                if app.exportMeldung?.contains("nicht geöffnet") != true { fehler.append("keine Rückmeldung nach dem Abbrechen: \(String(describing: app.exportMeldung))") }
                if FileManager.default.fileExists(atPath: ordner.appendingPathComponent("Fundus.db").path) { fehler.append("im Zielordner entstand Fundus.db") }
                app.exportMeldung = nil
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("Sync/UI: nach dem Start – Sitzung läuft, eigene Sperrdatei liegt im Ordner, Status nennt den Journal-Modus") {
            let app = kontext.app
            var fehler: [String] = []
            guard app.sync != nil else { return "keine Sync-Sitzung nach dem Öffnen" }
            if !app.syncStatus.contains("Journal:") { fehler.append("Status: „\(app.syncStatus)“") }
            if app.syncBefund == nil { fehler.append("kein Befund der Ortserkennung") }
            let befund = SperrdateiWaechter(ordner: kontext.ort).pruefe()
            if befund != .eigene { fehler.append("Sperrdatei im Ordner: \(befund) statt .eigene") }
            if !FileManager.default.fileExists(atPath: kontext.ort.appendingPathComponent("Fundus.db").path) { fehler.append("Fundus.db fehlt") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Sync/UI: Texte – Cloud-Hinweis in Begrüßung und Ordnerwahl, Journal-Schalter, Ort-Hinweis") {
            var fehler: [String] = []
            let t = SyncAnzeige.cloudHinweis
            for pflicht in ["nicht für zwei Macs gleichzeitig", "dieselbe FUNDUS-Version", "Sicherung"] where !t.contains(pflicht) { fehler.append("Cloud-Hinweis ohne „\(pflicht)“") }
            if t.contains("Gern in einer Cloud") { fehler.append("alte Empfehlung noch im Text") }
            let kurz = SyncSchutz.JournalWahl.allCases.map(\.kurz)
            if Set(kurz).count != 3 || kurz.contains(where: \.isEmpty) { fehler.append("Schalter-Beschriftungen: \(kurz)") }
            if SyncAnzeige.ortHinweis(nil) != nil || SyncAnzeige.ortHinweis(SyncErkennung.Befund()) != nil { fehler.append("Ort-Hinweis für einen lokalen Ordner") }
            var b = SyncErkennung.Befund(); b.treffer = [SyncErkennung.Treffer(dienst: "Nextcloud", beleg: "Marker")]
            let o = SyncAnzeige.ortHinweis(b) ?? ""
            if !o.contains("Nextcloud") || !o.contains("einem einzigen Mac") || !o.contains("Sicherung") { fehler.append("Ort-Hinweis: „\(o)“") }
            if !SyncSchutz.JournalWahl.automatisch.erklaerung.contains("1.3") || !Sperrdatei.erklaerung.contains("keine echte Sperre") { fehler.append("Erklärtexte der Logik ohne Pflichtsätze") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}
#endif
