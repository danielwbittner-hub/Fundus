#if DEBUG
import Foundation

/// Szenario-Haken der Bedeutungssuche (Doku: Werkzeuge/LIESMICH.md, Abschnitt „Startargumente“):
///   -FundusSemantik YES         schaltet die Bedeutungssuche NUR für diesen Lauf ein (Registrierungs-Domäne, nichts wird gespeichert) und
///                               wartet vor dem Szenario, bis alle Karten der Demo erfasst sind (sonst fände `-FundusSuche` nichts)
///   -FundusSemantik ohneModell  simuliert einen Mac ohne Sprachmodell (die Bedeutungssuche bekommt eine Sprache ohne Modell): die
///                               Einstellungen zeigen den Hinweis und sperren den Schalter, die Suche bleibt wie bisher
///   -FundusSemantik ohneModellAn wie ohneModell, aber die Funktion ist (nur für diesen Lauf) eingeschaltet – der Zustand nach einem
///                               macOS-Update, das das Modell entfernt: Hinweis in den Einstellungen und unter der Schnellsuche
///   -FundusSemantik NO          wie ohne das Argument (aus)
/// Ohne dieses Argument bleibt die Funktion aus – auch in jedem Selbsttest.
extension Entwicklung {
    /// `-FundusSemantik ohneModell`: `AppModell.starteBedeutungssuche` nimmt dann ein Einbettungsmodell ohne Sprachdaten.
    static var semantikOhneModell = false

    static var semantikAn: Bool { UserDefaults.standard.string(forKey: "FundusSemantik") == "YES" }

    static func setzeSemantik() {
        switch UserDefaults.standard.string(forKey: "FundusSemantik") {
        case nil, "NO": break
        case "YES": UserDefaults.standard.register(defaults: [Bedeutungssuche.schluesselAktiv: true])   // flüchtig: ein gespeicherter Wert hätte Vorrang
        case "ohneModell": semantikOhneModell = true
        case "ohneModellAn":
            semantikOhneModell = true
            UserDefaults.standard.register(defaults: [Bedeutungssuche.schluesselAktiv: true])
        case let anders?: warne("-FundusSemantik „\(anders)“: erwartet YES, NO, ohneModell oder ohneModellAn")
        }
    }

    static func szenarioSemantik(_ app: AppModell) async {
        guard semantikAn, let semantik = app.semantik else { return }
        // Die Demo-Texte stehen beim Öffnen schon da; zwei Läufe der Pflege holen auch Karten nach, die erst jetzt Text bekamen.
        await warteAufIndizierung(app)
        for _ in 0..<2 {
            await semantik.starteSemantikPflege()
            await semantik.warteAufPflege()
        }
        await app.aktualisiereSemantikStatus()
        let z = await semantik.zaehler()
        if z.erfasst == 0 { warne("-FundusSemantik YES: keine Karte erfasst (kein Sprachmodell auf diesem Mac oder keine Karte mit Text)") }
        else if z.erfasst < z.gesamt { warne("-FundusSemantik YES: nur \(z.erfasst) von \(z.gesamt) Karten erfasst") }
    }
}
#endif
