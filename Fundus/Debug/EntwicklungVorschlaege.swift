#if DEBUG
import Foundation

/// Szenario-Haken der Tag-Vorschläge (Doku: Werkzeuge/LIESMICH.md, Abschnitt „Startargumente“):
///   -FundusVorschlaege YES       schaltet „Schlagwort-Vorschläge aus Text“ und „Motive und Farben in Bildern“ NUR für diesen Lauf ein
///                                (Registrierungs-Domäne, nichts wird gespeichert) und wartet vor der Aufnahme, bis die Analyse steht
///   -FundusVorschlaege ki        zusätzlich die KI-Kurzbeschreibung – SYNTHETISCH: ein Ersatz-Erzeuger liefert einen festen deutschen Satz,
///                                das echte Systemmodell wird nie gerufen (Aufnahmen mit dem Hinweis „KI-generiert – bitte prüfen“)
///   -FundusVorschlaege kiUebernommen  wie ki, und die Beschreibung der gewählten Karte ist schon als Kommentar übernommen (Zeile im Kartenfuß)
///   -FundusVorschlaege kiGesperrt wie YES, aber die KI-Kurzbeschreibung meldet „nicht verfügbar“ (Schalter gesperrt, Grund sichtbar)
///   -FundusVorschlaege NO        wie ohne das Argument (alles aus)
/// Ohne dieses Argument bleibt alles aus – auch in jedem Selbsttest.
extension Entwicklung {
    private enum KIErsatz { case echt, synthetisch, gesperrt }
    private static var kiErsatz = KIErsatz.echt

    static var vorschlaegeAn: Bool { ["YES", "ki", "kiUebernommen", "kiGesperrt"].contains(UserDefaults.standard.string(forKey: "FundusVorschlaege") ?? "") }

    static func setzeVorschlaege() {
        let d = UserDefaults.standard
        func an(_ stufen: Tagassistent.Stufe...) { d.register(defaults: Dictionary(uniqueKeysWithValues: stufen.map { ($0.schluessel, true) })) }   // flüchtig
        switch d.string(forKey: "FundusVorschlaege") {
        case nil, "NO": break
        case "YES": an(.text, .bild)
        case "ki", "kiUebernommen": an(.text, .bild, .ki); kiErsatz = .synthetisch
        case "kiGesperrt": an(.text, .bild); kiErsatz = .gesperrt
        case let anders?: warne("-FundusVorschlaege „\(anders)“: erwartet YES, NO, ki, kiUebernommen oder kiGesperrt")
        }
    }

    /// Der Dienst der Sammlung: nur für die synthetischen KI-Varianten ein anderer als der gewöhnliche (sonst nil).
    static func tagsAssistent(fuer ablage: Ablage) -> Tagassistent? {
        switch kiErsatz {
        case .echt: return nil
        case .synthetisch:
            return Tagassistent(ablage: ablage, kiBeschreibung: { _ in "Fasst Ziele, Zielgruppe und Zeitplan der Herbst-Kampagne in wenigen Sätzen zusammen." },
                                kiZustand: { .bereit })
        case .gesperrt:
            return Tagassistent(ablage: ablage, kiBeschreibung: { _ in nil },
                                kiZustand: { .nichtVerfuegbar(grund: "Apple Intelligence ist in den Systemeinstellungen ausgeschaltet.") })
        }
    }

    static func szenarioVorschlaege(_ app: AppModell) async {
        guard vorschlaegeAn, let tags = app.tags else { return }
        await warteAufIndizierung(app)
        for _ in 0..<2 {   // der zweite Lauf holt nach, was beim ersten noch ohne Vektor/Text war
            await tags.starteTagPflege()
            await tags.warteAufPflege()
        }
        await app.aktualisiereTagsStatus()
        app.intelligenz.tagsStand += 1
        guard case .karte(let id)? = app.auswahl, let e = app.eintraege.first(where: { $0.id == id }) else { return }
        if UserDefaults.standard.string(forKey: "FundusVorschlaege") == "kiUebernommen" {
            if let b = await tags.beschreibung(fuer: id) { app.setzeKartenKommentar(id, b.text) }
            else { warne("-FundusVorschlaege kiUebernommen: „\(e.name)“ hat keine Beschreibung") }
        }
        let v = await tags.vorschlaege(fuer: id, vorhanden: e.tagListe)
        let b = await tags.beschreibung(fuer: id)
        if v.isEmpty, b == nil { warne("-FundusVorschlaege: „\(e.name)“ hat weder Vorschläge noch Beschreibung (andere Karte wählen?)") }
    }
}
#endif
