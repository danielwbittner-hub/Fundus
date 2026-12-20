#if DEBUG
import Foundation

/// Szenario-Haken von „Spotlight & Kurzbefehle“ (Doku: Werkzeuge/LIESMICH.md, Abschnitt „Startargumente“):
///   -FundusSpotlight an          Spotlight AN (ohne Vorschaubild), Kurzbefehle aus
///   -FundusSpotlight vorschau    Spotlight AN mit Vorschaubild, Kurzbefehle AN
///   -FundusSpotlight kurzbefehle nur die Kurzbefehle AN
///   -FundusSpotlight aus         wie ohne das Argument
/// Nur für diesen Lauf und nie in den Einstellungen der Dev-App: Die Einstellungen zeigen eine Ersatz-Instanz des Dienstes
/// (`SpotlightDienst.ersatz`) mit eigener Einstellungs-Suite, eigener Domain-Wurzel und eigenem Merker in einem Temp-Ordner.
/// `an`/`vorschau` bauen den Index wirklich im Spotlight der Dev-App auf (nur Demo-Karten), warten, bis die Zahl „n Einträge indexiert“
/// steht, und räumen den Index danach SOFORT wieder auf: Nach dem Lauf liegt nichts im System.
extension Entwicklung {
    static func szenarioSpotlight(_ app: AppModell) async {
        guard let wert = UserDefaults.standard.string(forKey: "FundusSpotlight"), wert != "aus" else { return }
        guard ["an", "vorschau", "kurzbefehle"].contains(wert) else {
            warne("-FundusSpotlight „\(wert)“: erwartet an, vorschau, kurzbefehle oder aus"); return
        }
        guard let ablage = app.ablage, let ort = app.dbOrt, DemoBibliothek.erwarteteZahlen(in: ort) != nil else {
            warne("-FundusSpotlight läuft nur mit der Demo-Bibliothek"); return
        }
        let ordner = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("fundus-spotlight-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let suite = ordner.appendingPathComponent("einstellungen").path     // absoluter Pfad: keine .plist in ~/Library/Preferences
        guard let defaults = UserDefaults(suiteName: suite) else { warne("-FundusSpotlight: Einstellungen nicht anlegbar"); return }
        defaults.removePersistentDomain(forName: suite)
        let index = SpotlightIndex(wurzel: "fundustest" + UUID().uuidString.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(10))
        let dienst = SpotlightDienst(defaults: defaults, index: index, merker: SpotlightMerker(ordner: ordner.appendingPathComponent("merker")))
        dienst.zugangSuche = { nil }; dienst.zuletztBenutzterOrt = { nil }
        dienst.entprellSekunden = 3600       // nach dem Aufräumen soll nichts mehr in den Index nachlaufen
        dienst.zugangErsatz = app
        SpotlightDienst.ersatz = dienst
        dienst.sammlungGeoeffnet(ablage: ablage)
        if wert == "kurzbefehle" || wert == "vorschau" { dienst.setzeIntentsAktiv(true) }
        guard wert != "kurzbefehle" else { return }
        if wert == "vorschau" { dienst.setzeVorschauenAktiv(true) }     // zuerst: ein einziger Aufbau, mit Bildern
        dienst.setzeSpotlightAktiv(true)
        await dienst.warteAufPflege()
        if dienst.status?.hasSuffix("indexiert.") != true { warne("-FundusSpotlight \(wert): kein Abschluss („\(dienst.status ?? "nil")“)") }
        try? await index.entferneAlles()     // der Stand der Oberfläche bleibt, der System-Index ist wieder leer
    }
}
#endif
