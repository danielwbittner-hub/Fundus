#if DEBUG
import AppKit
import Foundation

/// Szenario-Haken für Sammlungen, Aktivität und Versionen (Doku: Werkzeuge/LIESMICH.md, Abschnitt „Startargumente“):
///   -FundusSammlung Name           öffnet die Sammlung (eigene oder Vorlage, Name ohne Beachtung der Schreibweise) in der Seitenleiste
///   -FundusSammlungEditor Name|neu öffnet den Regel-Editor (bei „neu“ leer); das Sheet ist ein eigenes Fenster – `-FundusFoto` zeichnet nur das Hauptfenster
///   -FundusHervorheben YES         schaltet „Auf Leinwand hervorheben“ für die geöffnete Sammlung ein
///   -FundusAktivitaet Filter       zeigt den Abschnitt „Aktivität“ mit dem Filter geaendert|neu|unberuehrt|ohneMappe|ohneTags|fehlend
///   -FundusVersionenAuswahl YES    drückt „Ältere Versionen auswählen“ für die gewählte Karte (zusammen mit -FundusAuswahl)
/// Wer eines davon ohne `-FundusSeitenleiste` angibt, bekommt die Seitenleiste mit dem passenden Abschnitt (nur für diesen Lauf).
extension Entwicklung {
    static let sammlungenSchluessel: Set<String> = ["FundusSammlung", "FundusSammlungEditor", "FundusHervorheben", "FundusAktivitaet", "FundusVersionenAuswahl"]

    /// Abschnitt, den die Sammlungs-Argumente verlangen (für `setzeSeitenleiste`).
    static var abschnittAusSammlungsArgumenten: SeitenleistenAbschnitt? {
        let d = UserDefaults.standard
        if d.string(forKey: "FundusSammlung") != nil || d.string(forKey: "FundusSammlungEditor") != nil { return .sammlungen }
        if d.string(forKey: "FundusAktivitaet") != nil { return .aktivitaet }
        return nil
    }

    private static func ja(_ schluessel: String) -> Bool {
        switch UserDefaults.standard.string(forKey: schluessel) {
        case nil, "NO": return false
        case "YES": return true
        case let anders?: warne("-\(schluessel) „\(anders)“: erwartet YES oder NO"); return false
        }
    }

    /// Vier Sammlungen für Aufnahmen, darunter eine mit stillgelegter Bedingung („Ziel nicht mehr vorhanden“). Nur in der Demo und nur,
    /// wenn die Bibliothek noch keine Sammlung hat; die Demo selbst bleibt ohne (der Migrationstest der Logik setzt das voraus).
    private static func legeDemoSammlungenAn(_ app: AppModell) async {
        guard let ablage = app.ablage, DemoBibliothek.erwarteteZahlen(in: app.dbOrt ?? URL(fileURLWithPath: "/")) != nil,
              await ablage.sammlungen().isEmpty else { return }
        let stillgelegt = SammlungBedingung(.unbekannt(.objekt(["art": .text("leinwand~geloescht"), "zahl": .zahl(99)])))
        let sammlungen: [(String, String, SammlungAbfrage)] = [
            ("Kundenprojekte", "person.2", SammlungAbfrage(.alle, [.init(.tag("kunde"))])),
            ("Druckfreigabe", "printer", SammlungAbfrage(.alle, [.init(.tag("print")), .init(.tag("freigabe"))])),
            ("Konzept-Fassungen", "square.stack", SammlungAbfrage(.alle, [.init(.name("Konzept")), .init(.kategorie(["pdf"]))])),
            ("Alte Leinwand", "archivebox", SammlungAbfrage(.eine, [.init(.tag("archiv")), stillgelegt])),
        ]
        for (name, symbol, abfrage) in sammlungen where await ablage.legeSammlungAn(name: name, symbol: symbol, abfrage: abfrage) == nil {
            warne("Demo-Sammlung „\(name)“ nicht angelegt")
        }
    }

    static func szenarioSammlungen(_ app: AppModell) async {
        let d = UserDefaults.standard
        let sam = app.sam
        if abschnittAusSammlungsArgumenten != nil || d.string(forKey: "FundusSeitenleiste") == "sammlungen" { await legeDemoSammlungenAn(app) }
        if let name = d.string(forKey: "FundusAktivitaet") {
            let filter = AktivitaetsFilter.allCases.first { $0.rawValue == name }
            if let filter { sam.filter = filter } else {
                warne("-FundusAktivitaet „\(name)“: erwartet \(AktivitaetsFilter.allCases.map(\.rawValue).joined(separator: "|"))")
            }
            await sam.ladeAktivitaet()
        }
        if let name = d.string(forKey: "FundusSammlung") { await oeffneSammlung(app, name) }
        if ja("FundusHervorheben") {
            await sam.schalteHervorhebung()
            if app.hervorhebung == nil { warne("-FundusHervorheben: nichts hervorgehoben (keine geöffnete Sammlung oder keine Treffer auf dieser Leinwand)") }
        }
        if let name = d.string(forKey: "FundusSammlungEditor") {
            await sam.ladeListe()
            if name.lowercased() == "neu" { sam.neueSammlung() }
            else if let s = sam.gespeichert.first(where: { $0.name.lowercased() == name.lowercased() }) { sam.bearbeite(s) }
            else { warne("-FundusSammlungEditor „\(name)“: keine eigene Sammlung mit diesem Namen (oder „neu“)") }
        }
        if d.string(forKey: "FundusAuswahl") != nil || ja("FundusVersionenAuswahl") {
            // Die Versionsgruppen entstehen im Hintergrund nach dem Laden der Leinwand: ohne sie fehlt die Inspektor-Gruppe im Bild.
            await warte("Versionsgruppen", 5, leise: true) { !sam.versionen.gruppen.isEmpty }
        }
        if ja("FundusVersionenAuswahl") {
            guard case let .karte(id)? = app.auswahl else { warne("-FundusVersionenAuswahl braucht eine gewählte Karte (-FundusAuswahl Name)"); return }
            sam.waehleAeltere(von: id)
            if app.markierung.isEmpty { warne("-FundusVersionenAuswahl: keine älteren Versionen auf dieser Leinwand") }
        }
    }

    private static func oeffneSammlung(_ app: AppModell, _ name: String) async {
        let sam = app.sam
        await sam.ladeListe()
        let n = name.lowercased()
        let quelle: SammlungsQuelle? = sam.gespeichert.first { $0.name.lowercased() == n }.map { .gespeichert($0.id) }
            ?? SammlungVorlagen.alle.first { $0.name.lowercased() == n }.map { .vorlage($0.schluessel) }
        guard let quelle else { warne("-FundusSammlung „\(name)“: weder eine eigene Sammlung noch eine Vorlage"); return }
        sam.oeffne(quelle)
        let hat = await warte("Ergebnisse der Sammlung", 10, leise: true) { sam.ergebnisGesamt > 0 }
        if !hat { logge("Sammlung „\(name)“: keine Treffer – die Aufnahme zeigt den Leerzustand.") }
    }
}
#endif
