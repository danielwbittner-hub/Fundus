import SwiftUI

/// Zustand der Funktionen unter „Intelligenz & Datenschutz“ (Einstellungen). Eigenes Objekt statt `@Published` an `AppModell`:
/// Der Fortschritt der Hintergrundpflege ändert sich minutenlang mehrmals je Sekunde und darf nicht die Leinwand neu zeichnen
/// lassen; beobachtet wird er nur von den Einstellungen, der Schnellsuche und dem Inspektor. Die Tag-Vorschläge (U3) haben ihre Felder
/// ebenfalls hier (Logik: `AppModell+Tags.swift`).
@MainActor
final class IntelligenzModell: ObservableObject {
    @Published var semantikAktiv = false
    @Published var semantikFortschritt = SemantikFortschritt(erfasst: 0, gesamt: 0, laeuft: false)
    /// Liegt das Sprachmodell auf diesem Mac? nil = noch nicht geprüft.
    @Published var semantikModellDa: Bool?

    /// Die drei Stufen der Tag-Vorschläge (Spiegel der Schalter; gesetzt wird nur über `AppModell.setzeTagsStufe`).
    @Published var tagsText = false
    @Published var tagsBild = false
    @Published var tagsKI = false
    @Published var tagsFortschritt = TagFortschritt.leer
    /// Warum die KI-Kurzbeschreibung auf diesem Mac nicht geht (Klartext); nil = bereit.
    @Published var tagsKIGrund: String?
    /// Zählt hoch, wenn zur gezeigten Karte neue Vorschläge da sind oder sich ein Schalter ändert: der Inspektor lädt dann neu.
    @Published var tagsStand = 0

    private var letzteMeldung: ContinuousClock.Instant?

    /// Höchstens zwei Meldungen je Sekunde erreichen die Oberfläche; die letzte (`laeuft == false`) kommt immer durch.
    func melde(_ f: SemantikFortschritt) {
        let jetzt = ContinuousClock.now
        guard IntelligenzModell.durchlassen(f, letzte: letzteMeldung, jetzt: jetzt) else { return }
        letzteMeldung = jetzt
        semantikFortschritt = f
    }

    nonisolated static func durchlassen(_ f: SemantikFortschritt, letzte: ContinuousClock.Instant?, jetzt: ContinuousClock.Instant) -> Bool {
        !f.laeuft || letzte.map { jetzt - $0 >= .milliseconds(500) } ?? true
    }

    /// Statuszeile der Einstellungen („n von m Karten erfasst“); nil = nichts zu melden (Funktion aus und keine Daten).
    nonisolated static func statusText(aktiv: Bool, modellDa: Bool?, fortschritt f: SemantikFortschritt) -> String? {
        if aktiv, modellDa != true { return nil }   // ungeprüft: noch nichts; fehlt es: dort steht der Hinweis „Sprachmodell nicht installiert“
        if aktiv {
            if f.gesamt == 0, !f.laeuft { return "Noch keine Karte mit genug Text zum Erfassen" }
            // Steht die Pflege still, obwohl Karten fehlen (nach „Alle Bedeutungsdaten löschen“): sagen, wie es weitergeht – beim nächsten Start geschieht es von selbst.
            return "\(f.erfasst) von \(f.gesamt) Karten erfasst" + (f.laeuft ? " …" : f.erfasst < f.gesamt ? " – „Neu berechnen“ holt den Rest nach" : "")
        }
        return f.erfasst > 0 ? "\(f.erfasst) Karten haben noch Bedeutungsdaten (Funktion ist aus)" : nil
    }

    /// Kurzer Hinweis unter der Schnellsuche, solange die Funktion an ist, aber noch nicht (vollständig) arbeitet.
    nonisolated static func suchHinweis(aktiv: Bool, modellDa: Bool?, fortschritt f: SemantikFortschritt) -> String? {
        guard aktiv else { return nil }
        if modellDa == false { return "Bedeutungssuche nicht verfügbar – Suche nur nach Wörtern" }
        return f.laeuft ? "Bedeutungssuche erfasst noch Karten (\(f.erfasst) von \(f.gesamt))" : nil
    }
}

extension AppModell {
    /// Nach dem Öffnen einer Sammlung: Dienst anlegen (je Sammlung einer), Fortschritt anbinden, Pflege starten, solange die Funktion
    /// an ist (aus: tut nichts, lädt kein Modell, ändert nichts). Wiederholbar: Die Pflege der vorigen Sammlung wird zuerst beendet –
    /// nie `setzeAktiviert(false)`, das schaltete die Einstellung des Nutzers aus.
    func starteBedeutungssuche(fuer ablage: Ablage) async {
        await semantik?.stoppeSemantikPflege()
        await semantik?.beobachteFortschritt(nil)
        var einbettung = SemantikEinbettung.geteilt
        #if DEBUG
        if Entwicklung.semantikOhneModell { einbettung = SemantikEinbettung(sprache: .hebrew) }   // Sprache ohne Modell
        #endif
        let s = Bedeutungssuche(ablage: ablage, einbettung: einbettung)
        semantik = s
        intelligenz.semantikAktiv = s.aktiviert    // nicht im `init` lesen: Dort gilt eine Registrierung des Debug-Laufs noch nicht
        intelligenz.semantikFortschritt = SemantikFortschritt(erfasst: 0, gesamt: 0, laeuft: false)
        intelligenz.semantikModellDa = nil
        let modell = intelligenz
        // Reihenfolge erhalten (die letzte Meldung „laeuft: false“ darf nie von einer älteren überholt werden): eine Warteschlange, kein Task je Meldung.
        await s.beobachteFortschritt { f in DispatchQueue.main.async { MainActor.assumeIsolated { modell.melde(f) } } }
        await s.starteSemantikPflege()
        if s.aktiviert { Task { await aktualisiereSemantikStatus() } }
    }

    /// Schalter in den Einstellungen. Immer über den Dienst: Nur `@AppStorage` startete beim Einschalten keine Pflege und
    /// entlüde beim Ausschalten das Modell nicht.
    func setzeSemantikAktiv(_ an: Bool) {
        intelligenz.semantikAktiv = an
        guard let semantik else { UserDefaults.standard.set(an, forKey: Bedeutungssuche.schluesselAktiv); return }
        Task { await semantik.setzeAktiviert(an); await aktualisiereSemantikStatus() }
    }

    /// Modellstand und Zähler holen (beim Erscheinen der Einstellungen, nach Einschalten und Löschen). Nie im `body` rufen:
    /// Bei „an“ lädt `verfuegbar()` das Modell (50–650 ms).
    func aktualisiereSemantikStatus() async {
        guard let semantik else {
            intelligenz.semantikModellDa = await SemantikEinbettung.geteilt.assetsVorhanden()
            return
        }
        intelligenz.semantikModellDa = await semantik.verfuegbar()
        let laeuft = await semantik.laeuft   // vor dem Zählen lesen: „läuft nicht“ heißt dann, der Zähler ist endgültig
        let z = await semantik.zaehler()
        // Läuft die Pflege, kommen die Stände von ihr (ein älterer Zähler dürfte die letzte Meldung nicht überschreiben); nur der allererste Stand fehlt noch.
        let f = intelligenz.semantikFortschritt
        if !laeuft || (f.gesamt == 0 && !f.laeuft) {
            intelligenz.semantikFortschritt = SemantikFortschritt(erfasst: z.erfasst, gesamt: z.gesamt, laeuft: laeuft)
        }
    }

    func semantikNeuBerechnen() {
        guard let semantik else { return }
        Task { await semantik.berechneNeu(); await aktualisiereSemantikStatus() }
    }

    func semantikLoeschen() {
        guard let semantik else { return }
        Task { await semantik.loescheAlles(); await aktualisiereSemantikStatus() }
    }

    /// Der Abschnitt „Ähnliche Bedeutung“ der Schnellsuche: höchstens 8 Karten, rangbasiert, ohne die Treffer der gewöhnlichen Suche.
    /// Leer, wenn die Funktion aus ist oder nicht arbeiten kann (kein Modell, noch keine Vektoren): die Schnellsuche bleibt dann wie bisher.
    /// Auch leer bei weniger als drei Buchstaben: Die Suche ist rangbasiert und kennt keinen Schwellenwert, sie lieferte sonst für „K“ oder „§“
    /// acht beliebige Karten (ein Unsinnswort mit drei oder mehr Buchstaben bekommt weiterhin die acht nächsten – das ist die Natur der Rangliste).
    static func bedeutungsTreffer(_ text: String, ablage: Ablage, semantik: Bedeutungssuche?, ausser: Set<Int>) async -> [GlobalTreffer] {
        guard let semantik, semantik.aktiviert, text.filter(\.isLetter).count >= 3,
              let gefunden = await semantik.suche(text, limit: 8, ausser: ausser), !gefunden.isEmpty else { return [] }
        return await ablage.semantikTreffer(gefunden.map(\.eintragID))
    }
}
