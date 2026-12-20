import SwiftUI
import AppKit

/// Der Zustand der App vor der Präsentation. `beendePraesentation` stellt ihn exakt wieder her (Kamera, Auswahl, Filter, Chrome …).
struct PraesentationMerker {
    var kamera: Praesentation.Kamera
    var auswahl: Auswahl?
    var markierung: Set<Auswahl>
    var aktiverRahmen: Int?
    var chromeSichtbar: Bool
    var suchtext: String
    var symbolFilter: String?
    var hervorhebung: Set<Int>?
    /// Hält Bildschirm und Mac wach, solange präsentiert wird (`ProcessInfo.beginActivity` legt dafür die Ruhezustands-Sperren von
    /// IOKit an und gibt sie mit `endActivity` frei).
    var ruhezustandSperre: NSObjectProtocol?
}

/// Wo das Vollbild steht – nur, wenn die Präsentation es selbst angestoßen hat. War das Fenster schon im Vollbild, bleibt es `keiner`
/// und die Präsentation lässt es beim Beenden dort.
enum PraesentationVollbild { case keiner, betritt, drin, verlaesst }

/// Was eine Taste während der Präsentation bewirkt: reine Entscheidung, der Tastenmonitor in `HauptAnsicht` und die Selbsttests lesen
/// dieselbe Tabelle. Die Rücktaste ist hier immer „zurück“ (oder Ziffer löschen) und erreicht nie den Löschzweig der Auswahl.
enum PraesentationEingabe {
    enum Aktion: Equatable {
        case befehl(Praesentation.Befehl)
        case hilfeZeigen, hilfeSchliessen
        case ziffer(Character), ziffernEntfernen, springe
        case ignoriert    // wird verbraucht, tut nichts (und verwirft angefangene Ziffern)
    }

    static func aktion(taste: UInt16, zeichen: String, umschalt: Bool, hilfeOffen: Bool, zahlOffen: Bool) -> Aktion {
        let z = zeichen.lowercased()
        if hilfeOffen { return taste == 53 || z == "?" ? .hilfeSchliessen : .ignoriert }
        if z == "?" { return .hilfeZeigen }
        if z.count == 1, let c = z.first, ("0"..."9").contains(c) { return .ziffer(c) }
        if zahlOffen, taste == 36 || taste == 76 { return .springe }        // Zahl + Return (Return und Enter)
        if zahlOffen, taste == 51 { return .ziffernEntfernen }
        if zahlOffen, taste == 53 { return .ignoriert }      // Esc verwirft nur die angefangene Zahl – ein Vertipper beendet nicht den Vortrag
        if let b = Praesentation.befehl(taste: taste, zeichen: z, umschalt: umschalt) { return .befehl(b) }
        return .ignoriert
    }

    /// Tasten mit ⌘, ⌃ oder ⌥: ⌘Q, ⌘H, ⌘M und ⌃⌘F bleiben beim System; ⌘W beendet nur die Präsentation (es schlösse sonst das einzige
    /// Fenster und damit die App); alles andere (⌘V, ⌘Z, ⌘⌫ …) wird verschluckt.
    enum Systemtaste { case system, beenden, verschlucken }

    static func systemtaste(zeichen: String, control: Bool) -> Systemtaste {
        let b = zeichen.lowercased()
        if b == "w" { return .beenden }
        return ["q", "h", "m"].contains(b) || (b == "f" && control) ? .system : .verschlucken
    }
}

extension AppModell {
    var praesentiert: Bool { praesentation != nil }

    /// Startet die Präsentation: Folgen aus den Bereichen der Leinwand, Chrome weg, Kamera auf die erste Folie (oder die des Bereichs
    /// `rahmenID`), Vollbild des Fensters, Ruhezustand gesperrt. `false` = nicht gestartet (läuft schon, ein Sheet ist offen, oder die
    /// Leinwand ist leer – dann erklärt eine Meldung, wie es geht). `vollbild: false` bleibt im Fenster (Aufnahmen, Selbsttests).
    @discardableResult
    func startePraesentation(ab rahmenID: Int? = nil, vollbild: Bool = true) -> Bool {
        guard praesentation == nil, bereit else { return false }
        let folgen = Praesentation.folgen(rahmen: rahmenListe, gesamt: inhaltRechteck())
        guard !folgen.isEmpty else {
            exportMeldung = "Lege Bereiche an – jeder Bereich wird eine Folie."
            return false
        }
        zeigePalette = false
        guard !HauptAnsicht.ueberlagerungOffen(self), loeschKandidat == nil, !loeschMehrere else { return false }
        if verbindenModus { verbindungAbbrechen() }   // erst nach der Prüfung: ein abgelehnter Start darf nichts abbrechen
        QuickLookVorschau.shared.schliesse()
        fensterBezug.fenster?.makeFirstResponder(nil)   // ein Textfeld mit Fokus ließe Tasten an sich durch

        // Stand vor der Schau sichern; eine ausstehende verzögerte Kamera-Sicherung würde sonst die Folienkamera speichern.
        kameraSpeicherAufgabe?.cancel()
        sichereKamera()
        praesentationMerker = PraesentationMerker(
            kamera: .init(zoom: zoom, schwenk: schwenk), auswahl: auswahl, markierung: markierung, aktiverRahmen: aktiverRahmen,
            chromeSichtbar: chromeSichtbar, suchtext: suchtext, symbolFilter: symbolFilter, hervorhebung: hervorhebung,
            ruhezustandSperre: ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                                                                    reason: "FUNDUS Präsentation"))
        // Nichts Gewähltes, kein Filter: Auswahlringe, aktiver Bereich und gedimmte Karten gehören nicht auf eine Folie.
        spaceAktiv = false; spaceGezogen = false
        auswahl = nil; markierung = []; aktiverRahmen = nil
        if !suchtext.isEmpty { suchtext = "" }
        hervorhebung = nil; symbolFilter = nil
        praesentationSchwarz = false; praesentationHilfe = false; praesentationZahl = ""
        chromeSichtbar = false
        praesentation = Praesentation.Lenkung(folien: folgen, beginnBei: rahmenID)
        if vollbild { betreteVollbild() }
        zeigeFolie(animiert: false)
        return true
    }

    /// Beendet die Präsentation und stellt Kamera, Auswahl, Filter, Chrome und Fensterzustand wieder her. Mehrfach aufrufbar.
    func beendePraesentation() {
        guard let m = praesentationMerker else { return }
        praesentationFahrt?.cancel(); praesentationFahrt = nil
        praesentation = nil
        praesentationSchwarz = false; praesentationHilfe = false; praesentationZahl = ""
        praesentationMerker = nil
        zoom = m.kamera.zoom; schwenk = m.kamera.schwenk   // gespeichert ist noch der alte Stand (die Fahrt speichert nie)
        auswahl = m.auswahl; markierung = m.markierung; aktiverRahmen = m.aktiverRahmen
        if !m.suchtext.isEmpty { suchtext = m.suchtext } else { hervorhebung = m.hervorhebung }
        symbolFilter = m.symbolFilter
        chromeSichtbar = m.chromeSichtbar
        if let s = m.ruhezustandSperre { ProcessInfo.processInfo.endActivity(s) }
        if praesentationVollbild == .drin, let w = fensterBezug.fenster {
            praesentationVollbild = .verlaesst
            w.toggleFullScreen(nil)
        }
    }

    /// Eine Taste der Präsentation (vom Tastenmonitor, auch vom Selbsttest gerufen). Verbraucht immer, solange präsentiert wird.
    @discardableResult
    func praesentationTaste(taste: UInt16, zeichen: String, umschalt: Bool) -> Bool {
        guard praesentation != nil else { return false }
        switch PraesentationEingabe.aktion(taste: taste, zeichen: zeichen, umschalt: umschalt,
                                           hilfeOffen: praesentationHilfe, zahlOffen: !praesentationZahl.isEmpty) {
        case .hilfeZeigen: praesentationZahl = ""; praesentationHilfe = true
        case .hilfeSchliessen: praesentationHilfe = false
        case .ziffer(let c): if praesentationZahl.count < 4 { praesentationZahl.append(c) }
        case .ziffernEntfernen: praesentationZahl.removeLast()
        case .springe:
            let n = Int(praesentationZahl) ?? 1
            praesentationZahl = ""
            praesentationWechsle { $0.springe(zu: n) }
        case .befehl(let b): praesentationZahl = ""; praesentationBefehl(b)
        case .ignoriert: praesentationZahl = ""
        }
        return true
    }

    func praesentationBefehl(_ befehl: Praesentation.Befehl) {
        guard praesentation != nil else { return }
        switch befehl {
        case .weiter: praesentationWechsle { $0.naechste() }
        case .zurueck: praesentationWechsle { $0.vorherige() }
        case .erste: praesentationWechsle { $0.springe(zu: 1) }
        case .letzte: praesentationWechsle { $0.springe(zu: Int.max) }
        case .schwarz: praesentationSchwarz.toggle()
        case .beenden: beendePraesentation()
        }
    }

    /// Wechselt die Folie (an den Enden bleibt es stehen) und fährt die Kamera dorthin. Jede Bewegung hebt „Bild schwarz“ auf.
    private func praesentationWechsle(_ aenderung: (inout Praesentation.Lenkung) -> Bool) {
        guard var l = praesentation else { return }
        praesentationSchwarz = false
        guard aenderung(&l) else { return }
        praesentation = l
        zeigeFolie(animiert: true)
    }

    /// Kamera auf die aktuelle Folie. Auch nach jeder Größenänderung der Leinwand (Vollbild, Bildschirmwechsel) mit `animiert: false`.
    /// Schreibt nur `zoom` und `schwenk`, nie über `einpassen`, `zoomStufe` & Co.: Die speichern die Kamera der Leinwand in die Datenbank.
    func zeigeFolie(animiert: Bool) {
        praesentationFahrt?.cancel(); praesentationFahrt = nil
        let viewport = CGRect(origin: .zero, size: leinwandGroesse)
        guard let folie = praesentation?.aktuell, let ziel = Praesentation.Kamera.einpassen(folie.rechteck, in: viewport) else { return }
        // „Bewegung reduzieren“ wird jedes Mal neu gelesen (der Nutzer kann es jederzeit ändern): dann ein harter Schnitt.
        let fahrt = Praesentation.Uebergang(von: .init(zoom: zoom, schwenk: schwenk), nach: ziel, viewport: viewport,
                                            reduziert: !animiert || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        guard fahrt.dauer > 0 else { zoom = ziel.zoom; schwenk = ziel.schwenk; return }
        let start = Date()
        praesentationFahrt = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let k = fahrt.kamera(nachSekunden: Date().timeIntervalSince(start))
                self.zoom = k.zoom; self.schwenk = k.schwenk
                if k == fahrt.nach { return }
                try? await Task.sleep(nanoseconds: 8_000_000)
            }
        }
    }

    // MARK: Vollbild des Fensters

    /// Natives Vollbild: Das System kümmert sich um Menüleiste, Dock, Spaces und den Bildschirm des Fensters. Schon im Vollbild: nichts tun.
    private func betreteVollbild() {
        guard let w = fensterBezug.fenster, !w.styleMask.contains(.fullScreen) else { return }
        w.collectionBehavior.insert(.fullScreenPrimary)
        praesentationVollbild = .betritt
        w.toggleFullScreen(nil)
    }

    /// `NSWindow.didEnterFullScreenNotification`. Menüleiste und Dock versteckt das System selbst (sie erscheinen nur am Bildschirmrand;
    /// `NSApp.presentationOptions` von Hand zu setzen brachte nichts – AppKit stellt „automatisch ausblenden“ gleich wieder ein).
    /// Endete die Präsentation schon während des Übergangs, geht das Fenster gleich zurück.
    func vollbildBetreten() {
        guard praesentationVollbild == .betritt else { return }
        guard praesentation != nil else {
            praesentationVollbild = .verlaesst
            fensterBezug.fenster?.toggleFullScreen(nil)
            return
        }
        praesentationVollbild = .drin
    }

    /// `NSWindow.didExitFullScreenNotification`: Verlässt der Nutzer das Vollbild von Hand (⌃⌘F, grüner Knopf), endet die Präsentation mit.
    func vollbildVerlassen() {
        praesentationVollbild = .keiner
        beendePraesentation()
    }
}
