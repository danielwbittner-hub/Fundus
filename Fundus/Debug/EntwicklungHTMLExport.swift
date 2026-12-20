#if DEBUG
import AppKit
import Foundation

/// Szenario-Haken des HTML-Exports (Doku: Werkzeuge/LIESMICH.md, Abschnitt „Startargumente“). Alles nur auf der Demo-Bibliothek: Der Export
/// kopiert die Dateien der Karten, und das sollen nie die echten sein.
///   -FundusHTMLExport <Ordner>        führt den ECHTEN Export aller Leinwände der Demo in <Ordner> aus (der Ordner muss in einem Testordner
///                                     liegen, sonst Exit 5; fehlt er, wird er angelegt), wartet auf das Ende und schreibt den Pfad der
///                                     index.html ins Log („HTML-Export: …“). Der Toast „fertig“ bleibt stehen; kein Finder, kein Browser.
///   -FundusHTMLExportOptionen a,b     zu -FundusHTMLExport: zip · kommentare · einzeldatei (Standard: Paket, ohne ZIP, ohne Kommentare)
///   -FundusHTMLExportPanel w          öffnet das Export-Panel: YES (Zielordner „Freigaben“ gewählt) · ohneZiel · zip · kommentare ·
///                                     einzeldatei · auswahl (zwei Karten gewählt) · alle · fehler (Ziel ist ein schreibgeschützter Ordner;
///                                     Exportieren gesperrt) · leer (mit -FundusBoard 3: „nichts zu exportieren“)
///   -FundusHTMLExportZustand z        pinnt den Toast: laeuft (Fortschritt mit „Abbrechen“; ein Export der Demo ist zu schnell zum Fotografieren)
///                                     oder fehler (ECHTER Export in einen schreibgeschützten Ordner – der Fehlertext ist der echte)
extension Entwicklung {
    /// `-FundusHTMLExport` prüft schon vor dem Öffnen der Bibliothek: nur Testordner (Exit 5).
    static func pruefeHTMLExportZiel() {
        guard let pfad = UserDefaults.standard.string(forKey: "FundusHTMLExport") else { return }
        guard erlaubt(pfad) else {
            logge("ABBRUCH: -FundusHTMLExport „\(pfad)“ liegt nicht in einem erlaubten Testordner.")
            exit(5)
        }
    }

    /// Ein Ordner in der Demo-Bibliothek (sie wird nach dem Lauf gelöscht); `nurLesen` = Rechte 555.
    private static func ordnerInDemo(_ app: AppModell, _ name: String, nurLesen: Bool = false) -> URL? {
        guard let ort = app.dbOrt else { return nil }
        let u = ort.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
            if nurLesen { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: u.path) }
            return u
        } catch {
            warne("Ordner „\(name)“ ließ sich nicht anlegen: \(error.localizedDescription)")
            return nil
        }
    }

    static func szenarioHTMLExport(_ app: AppModell) async {
        let d = UserDefaults.standard
        let pfad = d.string(forKey: "FundusHTMLExport"), panel = d.string(forKey: "FundusHTMLExportPanel"), zustand = d.string(forKey: "FundusHTMLExportZustand")
        guard pfad != nil || panel != nil || zustand != nil else {
            if d.string(forKey: "FundusHTMLExportOptionen") != nil { warne("-FundusHTMLExportOptionen greift nur zusammen mit -FundusHTMLExport") }
            return
        }
        guard let ort = app.dbOrt, DemoBibliothek.erwarteteZahlen(in: ort) != nil else {
            warne("-FundusHTMLExport…: nur auf der Demo-Bibliothek (der Export kopiert Dateien)"); return
        }

        if let pfad {
            let ziel = URL(fileURLWithPath: pfad, isDirectory: true)
            try? FileManager.default.createDirectory(at: ziel, withIntermediateDirectories: true)
            var e = HTMLExportEntwurf(umfang: .alle)
            for o in (d.string(forKey: "FundusHTMLExportOptionen") ?? "").split(separator: ",").map(String.init) {
                switch o {
                case "zip": e.alsZip = true
                case "kommentare": e.mitKommentaren = true
                case "einzeldatei": e.mitDateien = false
                default: warne("-FundusHTMLExportOptionen „\(o)“: erwartet zip, kommentare oder einzeldatei")
                }
            }
            app.starteHTMLExport(e, ziel: ziel)
            await app.htmlExportAufgabe?.value
            switch app.htmlExportStatus {
            case .fertig(let erg)?:
                logge("HTML-Export: \(erg.index.path) – \(erg.zusammenfassung)\(erg.mitZip ? ", ZIP: \(erg.zeigen.path)" : "")")
                for w in erg.warnungen { logge("HTML-Export Hinweis: \(w)") }
            case .fehler(let text)?: warne("-FundusHTMLExport: \(text)")
            default: warne("-FundusHTMLExport: kein Ergebnis")
            }
        }

        switch zustand {
        case nil: break
        case "laeuft": app.htmlExportStatus = .laeuft(karten: app.eintraege.count, bricht: false)
        case "fehler":
            guard let nurLesen = ordnerInDemo(app, "nur-lesen", nurLesen: true) else { break }
            app.starteHTMLExport(HTMLExportEntwurf(), ziel: nurLesen)
            await app.htmlExportAufgabe?.value
            if case .fehler? = app.htmlExportStatus {} else { warne("-FundusHTMLExportZustand fehler: der Export scheiterte nicht (Rechte des Ordners?)") }
        case let anders?: warne("-FundusHTMLExportZustand „\(anders)“: erwartet laeuft oder fehler")
        }

        if let panel {
            var e = HTMLExportEntwurf()
            app.htmlExportZiel = nil
            switch panel {
            case "YES": break
            case "ohneZiel", "leer": break
            case "zip": e.alsZip = true
            case "kommentare": e.mitKommentaren = true
            case "einzeldatei": e.mitDateien = false
            case "alle": e.umfang = .alle
            case "auswahl":
                if app.htmlExportAuswahl.isEmpty { app.markierung = Set(app.eintraege.prefix(2).map { .karte($0.id) }) }
                e.umfang = .auswahl
            case "fehler": break
            default: warne("-FundusHTMLExportPanel „\(panel)“: erwartet YES, ohneZiel, zip, kommentare, einzeldatei, auswahl, alle, fehler oder leer")
            }
            if panel == "fehler" { app.htmlExportZiel = ordnerInDemo(app, "nur-lesen", nurLesen: true) }
            else if panel != "ohneZiel" && panel != "leer" { app.htmlExportZiel = ordnerInDemo(app, "Freigaben") }
            app.htmlExportEntwurf = e
            guard !HauptAnsicht.ueberlagerungOffen(app) else { warne("-FundusHTMLExportPanel: ein anderes Sheet ist schon offen"); return }
            app.zeigeHTMLPanel = true   // bewusst nicht über oeffneHTMLExport(): das setzt die Wahl zurück
            await pause(1.0)            // das Panel zählt die Karten im Hintergrund
        }
    }
}
#endif
