#if DEBUG
import AppKit
import SwiftUI
import Foundation

/// Selbsttests der HTML-Export-Oberfläche (Paket U5): Planung und Fehlertexte (rein), der echte Export auf der Demo über denselben Weg wie
/// der Dialog (`starteHTMLExport`: Paket, ZIP, ohne Pfade und ohne Kommentare, mit Kommentaren nur auf Wunsch), Abbruch, schreibgeschützter
/// Zielordner, die Vorgaben des Dialogs (Kommentare beginnen immer AUS), der Toast (Höhe im Chrome-Budget) und der Menüeintrag.
/// Angemeldet in `gruppenIntegration()`. Alles mit der geöffneten Bibliothek läuft nur auf der Demo (der Export kopiert Dateien; nie mit
/// `--bibliothek-kopie`). Finder und Browser öffnet kein Test, und es wird nichts in UserDefaults geschrieben.
extension Selbsttests {
    /// Setzt Export-Zustand und Meldungen der App nach einem Test zurück.
    @MainActor private static func raeumeHTMLExportAuf() {
        let app = kontext.app
        app.htmlExportStatus = nil
        app.zeigeHTMLPanel = false
        app.exportMeldung = nil
        app.htmlExportEntwurf = HTMLExportEntwurf()
        app.htmlExportZiel = nil
    }

    /// Startet einen Export wie der Dialog und wartet auf sein Ende.
    @MainActor private static func exportiere(_ e: HTMLExportEntwurf, nach ziel: URL) async -> HTMLExportStatus? {
        let app = kontext.app
        app.starteHTMLExport(e, ziel: ziel)
        await app.htmlExportAufgabe?.value
        return app.htmlExportStatus
    }

    /// Inhalt der HTML-Datei und Ordner des Pakets in `ziel` (genau ein neuer Eintrag erwartet).
    private static func paketIn(_ ziel: URL) -> (ordner: URL, html: String)? {
        let eintraege = (try? FileManager.default.contentsOfDirectory(at: ziel, includingPropertiesForKeys: nil)) ?? []
        guard let ordner = eintraege.first(where: { $0.hasDirectoryPath }),
              let html = try? String(contentsOf: ordner.appendingPathComponent("index.html"), encoding: .utf8) else { return nil }
        return (ordner, html)
    }

    static func gruppeHTMLExportUI() {
        registriere("HTML-Export/UI: Planung – Zielprüfung, Platzbedarf, Ordnername, deutsche Fehlertexte") {
            await basisTestordner("htmlplan") { ordner in
                var fehler: [String] = []
                func erwarte(_ ok: Bool, _ was: String) { if !ok { fehler.append(was) } }
                typealias P = HTMLExportPlan

                erwarte(P.pruefeZiel(nil) == .keins, "kein Ordner gewählt → .keins")
                erwarte(P.pruefeZiel(ordner.appendingPathComponent("gibtsnicht")) == .fehlt, "fehlender Ordner → .fehlt")
                let datei = ordner.appendingPathComponent("datei.txt")
                try? Data("x".utf8).write(to: datei)
                erwarte(P.pruefeZiel(datei) == .keinOrdner, "Datei statt Ordner → .keinOrdner")
                erwarte(P.pruefeZiel(ordner).brauchbar, "schreibbarer Ordner → .ok")
                let nurLesen = ordner.appendingPathComponent("nur-lesen", isDirectory: true)
                try? FileManager.default.createDirectory(at: nurLesen, withIntermediateDirectories: true)
                try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: nurLesen.path)
                defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: nurLesen.path) }
                erwarte(P.pruefeZiel(nurLesen) == .nichtBeschreibbar, "Ordner mit Rechten 555 → .nichtBeschreibbar")
                for z in [P.Ziel.fehlt, .keinOrdner, .nichtBeschreibbar] { erwarte(z.problem?.isEmpty == false && !z.brauchbar, "\(z): Satz fehlt oder brauchbar") }
                erwarte(P.Ziel.keins.problem == nil && P.Ziel.ok(frei: 1).problem == nil, "keins/ok haben keinen Problemsatz")

                var z = P.Zahlen(); z.karten = 10; z.dateien = 8; z.dateiBytes = 1_000_000
                erwarte(P.bedarf(z, mitDateien: true, alsZip: true) == 2 * P.bedarf(z, mitDateien: true, alsZip: false), "ZIP braucht doppelt so viel Platz")
                erwarte(P.bedarf(z, mitDateien: false, alsZip: true) == P.bedarf(z, mitDateien: false, alsZip: false), "ohne Dateien gibt es kein ZIP")
                erwarte(P.bedarf(z, mitDateien: true, alsZip: false) == P.bedarf(z, mitDateien: false, alsZip: false) + 1_000_000, "Dateien zählen zum Bedarf")
                erwarte(P.Zahlen().leer, "leere Zahlen sind leer"); erwarte(!z.leer, "Zahlen mit Karten sind nicht leer")

                let zwei = [BoardInfo(id: 1, name: "Pinnwand"), BoardInfo(id: 2, name: "Kampagne")]
                erwarte(P.name(umfang: .alle, boards: zwei, aktiv: 1).hasPrefix("Fundus-Alle Leinwände-"), "alle Leinwände: Ordnername „Fundus-Alle Leinwände-…“")
                erwarte(P.name(umfang: .aktuell, boards: zwei, aktiv: 2).hasPrefix("Fundus-Kampagne-"), "aktuelle Leinwand: Name der Leinwand")
                erwarte(P.name(umfang: .alle, boards: [zwei[0]], aktiv: 1).hasPrefix("Fundus-Pinnwand-"), "alle bei nur einer Leinwand: deren Name")

                func text(_ f: Error) -> String { P.fehlertext(f) }
                erwarte(text(HTMLExport.Fehler.zielFehlt) == "Der Zielordner existiert nicht.", "Fehler.zielFehlt")
                for (f, teil) in [(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)), "nichts schreiben"),
                                  (NSError(domain: NSPOSIXErrorDomain, code: Int(EROFS)), "schreibgeschützt"),
                                  (NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)), "nicht genug Platz"),
                                  (NSError(domain: NSPOSIXErrorDomain, code: Int(EDQUOT)), "nicht genug Platz"),
                                  (NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue), "nichts schreiben"),
                                  (NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteVolumeReadOnly.rawValue), "schreibgeschützt"),
                                  (NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteOutOfSpace.rawValue), "nicht genug Platz"),
                                  (NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileNoSuchFile.rawValue,
                                           userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))]), "existiert nicht"),
                                  (NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue,
                                           userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))]), "nichts schreiben")] as [(NSError, String)]
                where !text(f).contains(teil) { fehler.append("Fehlertext zu \(f.domain)/\(f.code): „\(text(f))“ ohne „\(teil)“") }
                erwarte(text(NSError(domain: "X", code: 1)).hasPrefix("Der Export ist fehlgeschlagen"), "unbekannter Fehler: Auffangsatz")
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("HTML-Export/UI: Ende zu Ende auf der Demo – Paket und ZIP über den Dialogweg, ohne Pfade, Kommentare nur auf Wunsch, Finder/Browser bleiben zu") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil, app.bereit, app.boards.count > 1 else { return ueberspringe("keine Demo-Bibliothek") }
            return await basisTestordner("htmlexport") { ordner in
                var fehler: [String] = []
                func erwarte(_ ok: Bool, _ was: String) { if !ok { fehler.append(was) } }
                let kommentar = "Mit Frau Brandt abgestimmt"   // Kommentar einer Demo-Karte (Pinnwand)
                guard app.eintraege.contains(where: { $0.kommentar.contains(kommentar) }) else { return ueberspringe("Demo ohne den erwarteten Kommentar (andere Leinwand aktiv?)") }

                // 1) Standard: aktuelle Leinwand, mit Dateien, ohne ZIP, ohne Kommentare
                let a = ordner.appendingPathComponent("a", isDirectory: true)
                try? FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
                let sa = await exportiere(HTMLExportEntwurf(), nach: a)
                guard case .fertig(let erg)? = sa else { raeumeHTMLExportAuf(); return "Standard-Export: \(String(describing: sa))" }
                let karten = app.eintraege.count
                erwarte(erg.karten == karten, "Karten im Ergebnis \(erg.karten) statt \(karten)")
                erwarte(!erg.einzeldatei && !erg.mitZip && erg.zeigen.hasDirectoryPath, "Standard ist Paket ohne ZIP, „Im Finder zeigen“ zeigt den Ordner")
                erwarte(erg.index.lastPathComponent == "index.html" && erg.index.isFileURL, "Browser öffnet die lokale index.html")
                if let p = paketIn(a) {
                    erwarte(!p.html.contains(NSHomeDirectory()) && !p.html.contains(kontext.ort.path) && !p.html.contains("/Users/"), "Pfade des Macs stehen im HTML")
                    erwarte(!p.html.contains(kommentar), "Kommentar ohne Option im HTML")
                    let dateien = (try? FileManager.default.contentsOfDirectory(atPath: p.ordner.appendingPathComponent("dateien").path)) ?? []
                    erwarte(dateien.count == erg.dateien && erg.dateien > 0, "Dateien im Ordner \(dateien.count) statt \(erg.dateien)")
                } else { fehler.append("kein Paketordner mit index.html") }
                erwarte(app.exportMeldung == nil, "der Export hat eine Meldung gesetzt (Toast statt Meldung)")
                raeumeHTMLExportAuf()

                // 2) Alle Leinwände + Kommentare + ZIP
                let b = ordner.appendingPathComponent("b", isDirectory: true)
                try? FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
                var e = HTMLExportEntwurf(umfang: .alle); e.mitKommentaren = true; e.alsZip = true
                guard case .fertig(let erg2)? = await exportiere(e, nach: b) else { raeumeHTMLExportAuf(); return "Export mit ZIP fehlgeschlagen" }
                erwarte(erg2.mitZip && erg2.zeigen.pathExtension == "zip" && FileManager.default.fileExists(atPath: erg2.zeigen.path), "ZIP fehlt")
                // Hinweise (Popover im Toast): die Demo hat eine fehlende Datei und einen Ordner-Verweis – beides muss ankommen, auf Deutsch und ohne Pfade
                erwarte(erg2.ohneDatei > 0 && erg2.zusammenfassung.contains("ohne Datei"), "Karten ohne Datei fehlen in der Zusammenfassung")
                erwarte(erg2.warnungen.contains { $0.contains("ohne Datei") } && erg2.warnungen.contains { $0.contains("Ordner-Verweise") }, "Hinweise zu fehlender Datei/Ordner-Verweis fehlen: \(erg2.warnungen)")
                for w in erg2.warnungen where w.isEmpty || w.contains(NSHomeDirectory()) || w.contains(kontext.ort.path) || w.contains("/Users/") { fehler.append("Hinweis mit Pfad oder leer: „\(w)“") }
                erwarte(erg2.karten > erg.karten, "alle Leinwände haben mehr Karten (\(erg2.karten) vs. \(erg.karten))")
                if let p = paketIn(b) {
                    erwarte(p.html.contains(kommentar), "Kommentar mit Option fehlt im HTML")
                    erwarte(p.ordner.lastPathComponent.hasPrefix("Fundus-Alle Leinwände-"), "Ordnername „\(p.ordner.lastPathComponent)“")
                    erwarte(!p.html.contains(NSHomeDirectory()), "Pfade des Macs im HTML (mit Kommentaren)")
                } else { fehler.append("Paket mit ZIP: kein Ordner") }
                raeumeHTMLExportAuf()

                // 3) Einzeldatei: keine Dateien, kein ZIP (auch wenn gewünscht)
                let c = ordner.appendingPathComponent("c", isDirectory: true)
                try? FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
                var e3 = HTMLExportEntwurf(); e3.mitDateien = false; e3.alsZip = true
                if case .fertig(let erg3)? = await exportiere(e3, nach: c) {
                    erwarte(erg3.einzeldatei && !erg3.mitZip && erg3.zeigen.pathExtension == "html", "Einzeldatei ist eine HTML-Datei ohne ZIP")
                    erwarte(!FileManager.default.fileExists(atPath: c.appendingPathComponent("dateien").path), "Einzeldatei hat keinen Ordner „dateien“")
                } else { fehler.append("Einzeldatei-Export fehlgeschlagen") }
                raeumeHTMLExportAuf()
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("HTML-Export/UI: Abbruch hinterlässt nichts; schreibgeschützter Zielordner → deutscher Fehler ohne Reste; Zustand läuft/bricht") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil, app.bereit else { return ueberspringe("keine Demo-Bibliothek") }
            return await basisTestordner("htmlabbruch") { ordner in
                var fehler: [String] = []
                func erwarte(_ ok: Bool, _ was: String) { if !ok { fehler.append(was) } }

                // Abbruch, bevor der Export loslegt (die Aufgabe läuft auf dem Hauptthread und startet erst nach dem nächsten Warten)
                let a = ordner.appendingPathComponent("a", isDirectory: true)
                try? FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
                app.starteHTMLExport(HTMLExportEntwurf(umfang: .alle), ziel: a)
                erwarte(app.htmlExportLaeuft, "Status „läuft“ direkt nach dem Start")
                app.brecheHTMLExportAb()
                if case .laeuft(_, let bricht)? = app.htmlExportStatus { erwarte(bricht, "Abbrechen setzt „wird abgebrochen“") } else { fehler.append("Status nach Abbrechen nicht „läuft“") }
                await app.htmlExportAufgabe?.value
                erwarte(app.htmlExportStatus == nil, "nach dem Abbruch bleibt kein Toast stehen")
                erwarte(app.exportMeldung == "HTML-Export abgebrochen.", "Meldung „abgebrochen“ fehlt")
                erwarte(((try? FileManager.default.contentsOfDirectory(atPath: a.path)) ?? ["?"]).isEmpty, "der Abbruch hat Dateien hinterlassen")
                raeumeHTMLExportAuf()

                // Zielordner ohne Schreibrecht
                let nurLesen = ordner.appendingPathComponent("nur-lesen", isDirectory: true)
                try? FileManager.default.createDirectory(at: nurLesen, withIntermediateDirectories: true)
                try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: nurLesen.path)
                defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: nurLesen.path) }
                let status = await exportiere(HTMLExportEntwurf(), nach: nurLesen)
                if case .fehler(let text)? = status {
                    erwarte(text.contains("nichts schreiben"), "Fehlertext: „\(text)“")
                    erwarte(!text.contains("NSCocoa") && !text.contains("Error Domain"), "Fehlertext zeigt Systemtext: „\(text)“")
                } else { fehler.append("schreibgeschützter Ordner: \(String(describing: status)) statt Fehler") }
                erwarte(((try? FileManager.default.contentsOfDirectory(atPath: nurLesen.path)) ?? ["?"]).isEmpty, "Reste im schreibgeschützten Ordner")
                erwarte(!kontext.app.htmlExportLaeuft, "Fehlerstatus gilt nicht als „läuft“")
                raeumeHTMLExportAuf()
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("HTML-Export/UI: Dialog – Kommentare beginnen bei jedem Öffnen AUS, ZIP aus; offenes Panel zählt als Überlagerung; nicht während Export/Präsentation") {
            do {
                let app = kontext.app
                guard app.bereit else { return ueberspringe("App nicht bereit") }
                defer { raeumeHTMLExportAuf() }
                var fehler: [String] = []
                func erwarte(_ ok: Bool, _ was: String) { if !ok { fehler.append(was) } }
                if HauptAnsicht.ueberlagerungOffen(app) { return ueberspringe("ein anderes Sheet ist offen") }

                let e0 = HTMLExportEntwurf()
                erwarte(!e0.mitKommentaren && !e0.alsZip && e0.mitDateien && e0.umfang == .aktuell, "Standardwerte des Entwurfs")
                app.htmlExportEntwurf.mitKommentaren = true; app.htmlExportEntwurf.alsZip = true; app.htmlExportEntwurf.umfang = .alle
                app.oeffneHTMLExport()
                erwarte(app.zeigeHTMLPanel, "Panel öffnet nicht")
                erwarte(app.htmlExportEntwurf == e0, "Panel öffnet mit der Wahl des letzten Mals statt mit den Standardwerten: \(app.htmlExportEntwurf)")
                erwarte(HauptAnsicht.ueberlagerungOffen(app), "offenes Export-Panel fehlt in `ueberlagerungOffen`")
                app.zeigeHTMLPanel = false
                erwarte(!HauptAnsicht.ueberlagerungOffen(app), "Panel zu, Überlagerung bleibt offen")

                app.htmlExportStatus = .laeuft(karten: 3, bricht: false)
                app.oeffneHTMLExport()
                erwarte(!app.zeigeHTMLPanel, "Panel öffnet bei laufendem Export")
                app.htmlExportStatus = nil
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("HTML-Export/UI: Toast – jede Form bleibt im Chrome-Budget (Höhe ≤ \(Int(Chrome.exportStatusHoehe)) pt, Breite ≤ \(Int(Chrome.toastBreite)) pt), Ansagetexte, Ergebnis-Zusammenfassung") {
            do {
                var fehler: [String] = []
                let lang = String(repeating: "Auf dem Ziellaufwerk ist nicht genug Platz. ", count: 6)
                let url = URL(fileURLWithPath: "/private/tmp/x/index.html")
                func erg(_ w: [String], zip: Bool = false, einzeln: Bool = false) -> HTMLExportErgebnis {
                    HTMLExportErgebnis(zeigen: url, index: url, karten: 28, dateien: 16, ohneDatei: 1, einzeldatei: einzeln, mitZip: zip, warnungen: w)
                }
                let faelle: [(String, HTMLExportStatus)] = [
                    ("läuft", .laeuft(karten: nil, bricht: false)), ("läuft mit Zahl", .laeuft(karten: 28, bricht: false)), ("bricht ab", .laeuft(karten: 28, bricht: true)),
                    ("fertig", .fertig(erg([]))), ("fertig mit Hinweisen", .fertig(erg(["a", "b"], zip: true))),
                    ("fehler kurz", .fehler("Auf dem Ziellaufwerk ist nicht genug Platz.")), ("fehler lang", .fehler(lang)),
                ]
                for (name, s) in faelle {
                    let host = NSHostingView(rootView: HTMLExportToast(status: s).frame(width: Chrome.toastBreite))
                    host.layoutSubtreeIfNeeded()
                    let g = host.fittingSize
                    if g.height > Chrome.exportStatusHoehe + 0.5 { fehler.append("\(name): \(Int(g.height)) pt hoch") }
                    if g.width > Chrome.toastBreite + 0.5 { fehler.append("\(name): \(Int(g.width)) pt breit") }
                    if g.height < 20 { fehler.append("\(name): Ansicht leer (\(Int(g.height)) pt)") }
                    if s.ansage.isEmpty { fehler.append("\(name): keine Ansage für VoiceOver") }
                }
                if erg([]).titel != "HTML-Paket fertig" || erg([], zip: true).titel != "HTML-Paket und ZIP fertig" || erg([], einzeln: true).titel != "HTML-Datei fertig" {
                    fehler.append("Titel des Ergebnisses")
                }
                if erg([]).zusammenfassung != "28 Karten, 16 Dateien, 1 Karte ohne Datei" { fehler.append("Zusammenfassung: „\(erg([]).zusammenfassung)“") }
                if erg([], einzeln: true).zusammenfassung != "28 Karten, 1 Karte ohne Datei" { fehler.append("Zusammenfassung Einzeldatei: „\(erg([], einzeln: true).zusammenfassung)“") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }

        registriere("HTML-Export/UI: Menü „Als HTML-Paket …“ vorhanden; Farbpaare hell/dunkel werden getrennt aufgelöst") {
            do {
                var fehler: [String] = []
                func suche(_ menue: NSMenu?, _ titel: String) -> NSMenuItem? {
                    for i in menue?.items ?? [] {
                        if i.title == titel { return i }
                        if let t = suche(i.submenu, titel) { return t }
                    }
                    return nil
                }
                if suche(NSApp.mainMenu, "Als HTML-Paket …") == nil { fehler.append("Menüeintrag „Als HTML-Paket …“ fehlt im Hauptmenü") }
                if suche(NSApp.mainMenu, "Exportieren") == nil { fehler.append("Untermenü „Exportieren“ fehlt im Hauptmenü") }

                let paar = Design.objektFarbe(1).hexPaar
                let muster = try! NSRegularExpression(pattern: "^#[0-9A-F]{6}$")
                for h in [paar.hell, paar.dunkel] where muster.firstMatch(in: h, range: NSRange(h.startIndex..., in: h)) == nil { fehler.append("Hex „\(h)“ ungültig") }
                if paar.hell == paar.dunkel { fehler.append("Objektfarbe 1 ist hell und dunkel gleich (\(paar.hell)): Paar nicht getrennt aufgelöst") }
                let text = Design.textPastellFarbe(1).hexPaar
                if text.hell == text.dunkel { fehler.append("Textfarbe 1 ist hell und dunkel gleich") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }
}
#endif
