#if DEBUG
import AppKit
import Foundation

/// Szenario-Haken der Präsentation (Doku: Werkzeuge/LIESMICH.md, Abschnitt „Startargumente“):
///   -FundusPraesentation n            startet die Präsentation bei Folie n (1 = erste) – IM FENSTER, ohne Vollbild: Der Mac des
///                                     Nutzers wechselt in keinen Vollbild-Space, und die Aufnahme hat die Fenstergröße
///   -FundusPraesentationZustand z     was die Aufnahme zeigt (nur zusammen mit -FundusPraesentation):
///                                     anzeige (Standard: Fortschritt „3 / 12“ bleibt stehen), ruhig (Anzeige weg, wie nach 2 s),
///                                     hilfe (Tastenübersicht), schwarz (Bild schwarz), zahl (Sprungzahl „12“ getippt),
///                                     auto (wie im Betrieb: die Anzeige blendet nach 2 s aus – dann `--warte` unter 2 s oder darüber wählen)
///   -FundusPraesentationVollbild YES  nutzt dazu das ECHTE Vollbild des Fensters (ändert den Bildschirm des Nutzers – nur bewusst, kurz)
/// Startet die Präsentation nicht (keine Bereiche, Zahl zu groß), steht das als Warnung im Log und – wie im Betrieb – als Meldung im Fenster.
extension Entwicklung {
    /// nil = Anzeige wie im Betrieb (2 s, dann weg); true = bleibt stehen; false = bleibt weg. `PraesentationEbene` liest es.
    static var praesentationAnzeigeFest: Bool?

    /// Echtes Vollbild: wartet auf den Übergang, meldet den Zustand ins Log (Fensterstil, Darstellungsoptionen, Größe der Leinwand), hält
    /// 4 s (`pmset -g assertions` zeigt „FUNDUS Präsentation“) und beendet dann selbst – das Fenster muss danach wieder im Fenster stehen.
    private static func pruefeVollbild(_ app: AppModell) async {
        guard await warte("Vollbild", 8, { app.praesentationVollbild == .drin }) else { return }
        let w = app.fensterBezug.fenster
        logge("Vollbild: Fenster im Vollbild = \(w?.styleMask.contains(.fullScreen) ?? false), Darstellung = \(NSApp.presentationOptions.rawValue), Leinwand = \(app.leinwandGroesse), Bildschirm = \(w?.screen?.frame.size ?? .zero)")
        await pause(4)
        app.beendePraesentation()
        await warte("Vollbild verlassen", 8) { app.praesentationVollbild == .keiner }
        await pause(1)
        logge("Vollbild beendet: im Vollbild = \(w?.styleMask.contains(.fullScreen) ?? true), Darstellung = \(NSApp.presentationOptions.rawValue), Zustand = \(app.praesentationVollbild), Chrome = \(app.chromeSichtbar)")
    }

    static func szenarioPraesentation(_ app: AppModell) async {
        let d = UserDefaults.standard
        let zustand = d.string(forKey: "FundusPraesentationZustand")
        guard let wert = d.string(forKey: "FundusPraesentation") else {
            if zustand != nil { warne("-FundusPraesentationZustand greift nur zusammen mit -FundusPraesentation n") }
            return
        }
        guard let n = Int(wert), n >= 1 else { warne("-FundusPraesentation „\(wert)“: erwartet die Nummer der Folie (ganze Zahl ab 1)"); return }
        let folgen = Praesentation.folgen(rahmen: app.rahmenListe, gesamt: app.inhaltRechteck())
        if folgen.count < n, !folgen.isEmpty { warne("-FundusPraesentation \(n): es gibt nur \(folgen.count) Folien"); return }
        let vollbild: Bool
        switch d.string(forKey: "FundusPraesentationVollbild") {
        case nil, "NO": vollbild = false
        case "YES": vollbild = true
        case let anders?: warne("-FundusPraesentationVollbild „\(anders)“: erwartet YES oder NO"); vollbild = false
        }
        switch zustand {
        case nil, "anzeige", "hilfe", "schwarz", "zahl": praesentationAnzeigeFest = true
        case "ruhig": praesentationAnzeigeFest = false
        case "auto": praesentationAnzeigeFest = nil
        case let anders?:
            warne("-FundusPraesentationZustand „\(anders)“: erwartet anzeige, ruhig, hilfe, schwarz, zahl oder auto")
            praesentationAnzeigeFest = true
        }
        guard app.startePraesentation(ab: folgen.isEmpty ? nil : folgen[n - 1].rahmenID, vollbild: vollbild) else {
            if folgen.isEmpty { logge("Präsentation: keine Bereiche – die Meldung „Lege Bereiche an …“ steht im Fenster.") }
            else { warne("-FundusPraesentation: die Präsentation startete nicht (läuft schon, oder ein Sheet ist offen)") }
            return
        }
        if vollbild { await pruefeVollbild(app) }
        switch zustand {
        case "hilfe": app.praesentationHilfe = true
        case "schwarz": app.praesentationSchwarz = true
        case "zahl": app.praesentationZahl = "12"
        default: break
        }
    }
}
#endif
