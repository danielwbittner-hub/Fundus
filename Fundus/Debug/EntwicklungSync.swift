#if DEBUG
import AppKit
import Foundation

/// Szenario-Haken des Sync-Schutzes (Doku: Werkzeuge/LIESMICH.md, Abschnitt „Startargumente“). Alles nur auf der Demo-Bibliothek
/// (`-FundusDemo YES`): Die Dateien entstehen VOR dem Öffnen im Ordner der Demo, der nach dem Lauf gelöscht wird – nie in einer echten Sammlung.
///   -FundusSperrdatei fremd       eine Sperrdatei „Fundus.lock“ von einem ANDEREN Mac (synthetischer Name), Herzschlag vor 4 s
///                                 → die Sperr-Frage (Sheet) steht offen; das Bereit-Signal und -FundusFoto kommen mit dem offenen Dialog
///   -FundusSperrdatei frisch      Sperre dieses Macs von einem anderen LEBENDEN Prozess (der Elternprozess, Fallback Prozess 1) →
///                                 Frage „bereits in einem anderen FUNDUS geöffnet“
///   -FundusSperrdatei verwaist    Sperre eines anderen Macs, letzter Herzschlag vor 10 Minuten → keine Frage, das Banner meldet
///                                 „nicht sauber beendet“ (die Übernahme ist still)
///   -FundusSperrAntwort a         nur mit fremd/frisch: beantwortet die Frage selbst – trotzdem (öffnet und ersetzt die Sperrdatei durch die eigene; die
///                                 künstliche Gegenseite schreibt nie wieder, es erscheint also auch später kein Banner) oder abbrechen
///                                 (die Aufnahme zeigt die Begrüßung mit dem Hinweis, dass nichts geöffnet wurde)
///   -FundusKonfliktkopie YES      legt „Fundus (conflicted copy 2026-12-18 093012).db“ (leer) in den Ordner → Banner „Konfliktkopie“
///   -FundusVorab YES              setzt in der Demo `user_version` auf 0, wie bei einer Sammlung aus Version 1.2: Das Öffnen legt
///                                 „Fundus.db.vor-1.3“ an (echter Pfad der Vorab-Sicherung) und das Banner meldet es
/// Jeder Fall wird per `SperrdateiWaechter.pruefe()` gegengeprüft; weicht der Befund ab, steht das als Warnung im Log.
extension Entwicklung {
    private static let fremderMac = (name: "Atelier-iMac (Beispiel)", geraet: "demo-fremder-mac", benutzer: "beispiel")

    static func vorbereiteSync(_ app: AppModell) async {
        let d = UserDefaults.standard
        let art = d.string(forKey: "FundusSperrdatei")
        let konflikt = schalter("FundusKonfliktkopie"), vorab = schalter("FundusVorab")
        guard art != nil || konflikt || vorab else { return }
        guard let ort = app.dbOrt, DemoBibliothek.erwarteteZahlen(in: ort) != nil else {
            warne("-FundusSperrdatei/-FundusKonfliktkopie/-FundusVorab: nur auf der Demo-Bibliothek (-FundusDemo YES) – sonst entstünden Dateien in einer echten Sammlung")
            return
        }
        if konflikt {
            let datei = ort.appendingPathComponent("Fundus (conflicted copy 2026-12-18 093012).db")
            if !FileManager.default.createFile(atPath: datei.path, contents: Data()) { warne("-FundusKonfliktkopie: Datei ließ sich nicht anlegen") }
        }
        if vorab { setzeVersionNull(ort) }
        if let a = d.string(forKey: "FundusSperrAntwort"), !["trotzdem", "abbrechen"].contains(a) || !["fremd", "frisch"].contains(art ?? "") {
            warne("-FundusSperrAntwort „\(a)“: erwartet trotzdem oder abbrechen, und nur zusammen mit -FundusSperrdatei fremd oder frisch")
        }
        if let art { schreibeSperre(art, in: ort, app: app) }
    }

    /// Wie eine Sammlung aus Version 1.2 (`user_version` 0): Das nächste Öffnen sichert sie vorab.
    private static func setzeVersionNull(_ ort: URL) {
        let db = ort.appendingPathComponent("Fundus.db")
        guard let v = try? Datenbank(pfad: db.path) else { warne("-FundusVorab: Demo-Datenbank ließ sich nicht öffnen"); return }
        defer { v.schliesse() }
        try? FileManager.default.removeItem(at: Vorabsicherung.ziel(fuer: db))
        if !v.exec("PRAGMA user_version=0;") { warne("-FundusVorab: user_version ließ sich nicht setzen") }
    }

    private static func schreibeSperre(_ art: String, in ort: URL, app: AppModell) {
        let jetzt = Date()
        var s = Sperrdatei.Inhalt(sitzung: UUID().uuidString, host: fremderMac.name, geraet: fremderMac.geraet, benutzer: fremderMac.benutzer,
                                  pid: 4242, appVersion: "1.3", start: jetzt.addingTimeInterval(-3600), herzschlag: jetzt.addingTimeInterval(-4))
        let erwartet: String
        switch art {
        case "fremd": erwartet = "fremdFrisch"
        case "verwaist": s.herzschlag = jetzt.addingTimeInterval(-600); erwartet = "fremdVeraltet"
        case "frisch":
            s.host = Sperrdatei.computername(); s.geraet = Sperrdatei.geraetekennung()
            s.pid = getppid() > 1 ? getppid() : 1          // ein lebender Prozess, nicht dieser
            s.start = jetzt.addingTimeInterval(-600)
            erwartet = "andererProzess"
        default:
            warne("-FundusSperrdatei „\(art)“: erwartet fremd, frisch oder verwaist"); return
        }
        let url = ort.appendingPathComponent(Sperrdatei.dateiname)
        do { try Sperrdatei.kodiere(s).write(to: url, options: .atomic) } catch { warne("-FundusSperrdatei: Datei ließ sich nicht schreiben: \(error)"); return }
        let befund = "\(SperrdateiWaechter(ordner: ort).pruefe())"
        logge("Sperrdatei „\(art)“ angelegt, Befund: \(befund.prefix(40))…")
        if !befund.hasPrefix(erwartet) { warne("-FundusSperrdatei \(art): erwartet Befund „\(erwartet)“, die Prüfung liefert „\(befund.prefix(40))“") }
        if art != "verwaist" { begleiteSperrFrage(app: app) }
    }

    /// Die Frage hält `starteFallsMoeglich` an: `nachStart` und damit Foto und Bereit-Signal kämen nie. Diese Aufgabe wartet auf das offene
    /// Sheet, richtet das Fenster her und setzt die Signale selbst (wie bei `-FundusOnboarding`).
    private static func begleiteSperrFrage(app: AppModell) {
        Task { @MainActor in
            guard await warte("Sperr-Frage", 20, { app.sperrFrage != nil }) else { return }
            await warte("Hauptfenster", 10) { hauptFenster() != nil }
            await setzeFenster()
            await pause(1.0)   // Layout und Erscheinungsbild setzen lassen
            app.wendeErscheinungAn()
            await pause(1.0)
            parkeZeiger()
            aktiviere()
            await pause(0.8)
            switch UserDefaults.standard.string(forKey: "FundusSperrAntwort") {
            case "trotzdem": app.beantworteSperrFrage(.trotzdem); return   // das Öffnen läuft weiter: `nachStart` gibt Foto und Bereit-Signal
            case "abbrechen": app.beantworteSperrFrage(.abbrechen); await pause(1.2)   // die Begrüßung mit dem Hinweis erscheint
            default: break
            }
            if let pfad = UserDefaults.standard.string(forKey: "FundusFoto") { DemoFoto.schreibe(nach: pfad) }
            if let pfad = UserDefaults.standard.string(forKey: "FundusBereit") { FileManager.default.createFile(atPath: pfad, contents: Data()) }
        }
    }
}
#endif
