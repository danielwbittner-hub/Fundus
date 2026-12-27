import SwiftUI
import AppKit

/// Die Wahl im Export-Panel. `mitKommentaren` beginnt bei JEDEM Öffnen AUS (Kommentare an Karten sind oft intern gemeint).
struct HTMLExportEntwurf: Equatable {
    var umfang = HTMLExportPlan.Umfang.aktuell
    /// Kopien der Dateien im Ordner „dateien“ (Paket) – aus: nur die Ansicht als eine einzelne HTML-Datei.
    var mitDateien = true
    var alsZip = false
    var mitKommentaren = false
}

/// Was der Toast über dem Dock zeigt.
enum HTMLExportStatus: Equatable {
    /// `karten` ist nil, solange die Leinwände noch geladen werden; `bricht` = Abbrechen ist gedrückt, die laufende Datei wird noch fertig kopiert.
    case laeuft(karten: Int?, bricht: Bool)
    case fertig(HTMLExportErgebnis)
    case fehler(String)

    /// Satz für VoiceOver beim Wechsel des Zustands.
    var ansage: String {
        switch self {
        case .laeuft: return "HTML-Export läuft."
        case .fertig(let e): return "\(e.titel). \(e.zusammenfassung)"
        case .fehler(let text): return "HTML-Export fehlgeschlagen. \(text)"
        }
    }
}

struct HTMLExportErgebnis: Equatable {
    /// Was „Im Finder zeigen“ markiert: das ZIP, der neue Ordner oder die einzelne HTML-Datei.
    var zeigen: URL
    /// Die Datei für „Im Browser öffnen“.
    var index: URL
    var karten: Int
    var dateien: Int
    var ohneDatei: Int
    var einzeldatei: Bool
    var mitZip: Bool
    var warnungen: [String]

    var titel: String { einzeldatei ? "HTML-Datei fertig" : (mitZip ? "HTML-Paket und ZIP fertig" : "HTML-Paket fertig") }
    var zusammenfassung: String {
        var teile = [karten == 1 ? "1 Karte" : "\(karten) Karten"]
        if !einzeldatei { teile.append(dateien == 1 ? "1 Datei" : "\(dateien) Dateien") }
        if ohneDatei > 0 { teile.append(ohneDatei == 1 ? "1 Karte ohne Datei" : "\(ohneDatei) Karten ohne Datei") }
        return teile.joined(separator: ", ")
    }
}

extension Color {
    /// „#RRGGBB“ der Farbe im hellen und im dunklen Erscheinungsbild (dynamische Farben liefern je Erscheinung ihren Wert).
    var hexPaar: HTMLExport.FarbPaar {
        func hex(_ schema: ColorScheme) -> String {
            var umgebung = EnvironmentValues()
            umgebung.colorScheme = schema
            let r = resolve(in: umgebung)
            func k(_ v: Float) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
            return String(format: "#%02X%02X%02X", k(r.red), k(r.green), k(r.blue))
        }
        return (hex(.light), hex(.dark))
    }
}

extension AppModell {
    var htmlExportLaeuft: Bool { if case .laeuft = htmlExportStatus { return true }; return false }

    /// Objekte, die im Moment gewählt sind (Mehrfachauswahl, sonst die einzelne Auswahl).
    var htmlExportAuswahl: Set<Auswahl> { markierung.isEmpty ? (auswahl.map { [$0] } ?? []) : markierung }

    /// Das Export-Panel öffnen. Nicht während der Präsentation, nicht bei laufendem Export und nicht unter einem anderen Sheet.
    func oeffneHTMLExport() {
        guard bereit, !praesentiert, !htmlExportLaeuft, !HauptAnsicht.ueberlagerungOffen(self) else { return }
        htmlExportEntwurf = HTMLExportEntwurf()
        zeigeHTMLPanel = true
    }

    /// Die Leinwände eines Umfangs als Quellen für `HTMLExport`: die aktive aus dem Speicher (enthält, was noch nicht in der Datenbank
    /// steht), die übrigen aus der Datenbank. `auswahl` ist nur bei `.auswahl` gesetzt (IDs der aktiven Leinwand).
    func htmlExportQuellen(_ umfang: HTMLExportPlan.Umfang) async -> (quellen: [HTMLExport.Quelle], auswahl: Set<Auswahl>?) {
        let aktiv = aktivBoard
        let live = BoardInhalt(eintraege: eintraege, ordner: ordnerListe, notizen: notizen, verbindungen: verbindungen, rahmen: rahmenListe,
                               zoom: zoom, schwenkX: schwenk.width, schwenkY: schwenk.height)
        let infos = umfang == .alle ? boards : boards.filter { $0.id == aktiv }
        let gewaehlt = htmlExportAuswahl
        var quellen: [HTMLExport.Quelle] = []
        for b in infos {
            if Task.isCancelled { break }
            let inhalt = b.id == aktiv ? live : await ablage?.ladeBoard(b.id)
            // Boards auf der Leinwand bleiben draußen (keine Datei; der Betrachter kennt keine Boards).
            if let inhalt { quellen.append(.init(info: b, inhalt: inhalt.ohneBoards, vorschauOrdner: vorschauOrdner)) }
        }
        return (quellen, umfang == .auswahl ? gewaehlt : nil)
    }

    /// Farben und Schrift der App für den Betrachter. Die Farben werden HIER (Hauptthread) zu Hex-Paaren aufgelöst; `HTMLExport` ruft
    /// die Funktion später im Hintergrund auf und schlägt nur nach. Hell und dunkel sind echte Paare (der Betrachter hat beide Themen).
    private func htmlDarstellung(_ quellen: [HTMLExport.Quelle]) -> HTMLExport.Darstellung {
        var hexe = Set<String>()
        for q in quellen {
            for h in q.inhalt.eintraege.compactMap(\.farbhex) + q.inhalt.ordner.compactMap(\.farbhex) + q.inhalt.notizen.compactMap(\.farbhex)
            where !h.isEmpty { hexe.insert(h) }
        }
        let objektHex = Dictionary(uniqueKeysWithValues: hexe.map { ($0, Design.farbe(index: 0, hex: $0).hexPaar) })
        let textHex = Dictionary(uniqueKeysWithValues: hexe.map { ($0, Design.notizTextFarbe(farbe: 0, hex: $0).hexPaar) })
        let objekt = (0..<Design.objektFarben.count).map { Design.objektFarbe($0).hexPaar }
        let text = (0..<Design.textPastell.count).map { Design.textPastellFarbe($0).hexPaar }
        var d = HTMLExport.Darstellung(schrift: .init(text: szText, h1: szH1, h2: szH2, h3: szH3, mappenTitel: szOrdnerTitel, dateiname: szDateiname))
        d.farbe = { rolle, index, hex in
            if let h = hex, !h.isEmpty { return (rolle == .objekt ? objektHex : textHex)[h] ?? (h, h) }
            if rolle == .text && index == 0 { return nil }          // Standardtext: der Betrachter nimmt die Farbe seines Themas
            let liste = rolle == .objekt ? objekt : text
            return liste[((index % liste.count) + liste.count) % liste.count]
        }
        return d
    }

    /// Startet den Export im Hintergrund (Oberfläche bleibt bedienbar, Abbrechen möglich). Der Fortschritt ist unbestimmt: `HTMLExport`
    /// meldet keinen. Öffnet NIE selbst Finder oder Browser – das tun nur die Knöpfe im Toast.
    func starteHTMLExport(_ e: HTMLExportEntwurf, ziel: URL) {
        guard bereit, htmlExportAufgabe == nil else { return }
        htmlExportZiel = ziel
        htmlExportStatus = .laeuft(karten: nil, bricht: false)
        let aktiv = aktivBoard
        htmlExportAufgabe = Task {
            defer { htmlExportAufgabe = nil }
            do {
                let (quellen, auswahl) = await htmlExportQuellen(e.umfang)
                try Task.checkCancellation()
                let zahlen = HTMLExportPlan.zahlen(quellen, auswahl: auswahl)
                guard !zahlen.leer else { throw HTMLExport.Fehler.keineLeinwand }
                htmlExportStatus = .laeuft(karten: zahlen.karten, bricht: false)
                var o = HTMLExport.Optionen()
                o.modus = e.mitDateien ? .paket : .einzeldatei
                o.alsZip = e.mitDateien && e.alsZip
                o.mitKommentaren = e.mitKommentaren
                let erg = try await HTMLExport.exportiere(quellen, aktiv: aktiv, auswahl: auswahl, optionen: o,
                                                          darstellung: htmlDarstellung(quellen), nach: ziel,
                                                          name: HTMLExportPlan.name(umfang: e.umfang, boards: boards, aktiv: aktiv))
                htmlExportStatus = .fertig(HTMLExportErgebnis(
                    zeigen: erg.zip ?? (o.modus == .paket ? erg.ordner : erg.index), index: erg.index, karten: erg.zahlen.karten,
                    dateien: erg.zahlen.dateien, ohneDatei: erg.zahlen.ohneDatei, einzeldatei: o.modus == .einzeldatei,
                    mitZip: erg.zip != nil, warnungen: erg.warnungen))
            } catch is CancellationError {
                htmlExportStatus = nil
                exportMeldung = "HTML-Export abgebrochen."
            } catch {
                htmlExportStatus = .fehler(HTMLExportPlan.fehlertext(error))
            }
        }
    }

    func brecheHTMLExportAb() {
        guard let aufgabe = htmlExportAufgabe else { return }
        if case .laeuft(let karten, _) = htmlExportStatus { htmlExportStatus = .laeuft(karten: karten, bricht: true) }
        aufgabe.cancel()
    }

    // MARK: Aktionen des Toasts

    func zeigeHTMLImFinder(_ e: HTMLExportErgebnis) {
        guard FileManager.default.fileExists(atPath: e.zeigen.path) else { exportMeldung = "Der Export liegt nicht mehr am Ziel."; return }
        NSWorkspace.shared.activateFileViewerSelecting([e.zeigen])
    }

    /// Öffnet nur die lokale `index.html` (nie eine Adresse) im Standardbrowser.
    func oeffneHTMLImBrowser(_ e: HTMLExportErgebnis) {
        guard e.index.isFileURL, FileManager.default.fileExists(atPath: e.index.path) else { exportMeldung = "Der Export liegt nicht mehr am Ziel."; return }
        let ws = NSWorkspace.shared
        if let browser = ws.urlForApplication(toOpen: URL(string: "https://example.org")!) {   // nur die Suche nach dem Standardbrowser, es wird nichts geladen
            ws.open([e.index], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
        } else {
            ws.open(e.index)
        }
    }
}
