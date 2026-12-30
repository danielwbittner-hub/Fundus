import SwiftUI

/// Anbindung von „Neu in FUNDUS 1.5.1“ (`NeuInVersion`, `NeuInVersionSheet`): einmaliger Hinweis nach dem Update, danach nur noch über das Hilfe-Menü.
extension AppModell {

    /// Zeigt die Seite genau einmal, wenn FUNDUS 1.5.1 zum ersten Mal mit einer offenen Sammlung läuft: nach einer Atempause und nur, wenn nichts
    /// anderes darüberliegt (sonst beim nächsten Start; nichts wird dann als gesehen gemerkt). Wird bei jedem Öffnen einer Sammlung gerufen.
    /// Die Parameter gibt es für die Selbsttests (eigene Einstellungen, keine Wartezeit, Werkbank aus); die App ruft sie ohne.
    func zeigeNeuFallsFaellig(einstellungen d: UserDefaults = .standard, wartezeit: UInt64 = 1_500_000_000, werkbank: Bool? = nil) async {
        #if DEBUG
        if werkbank ?? Entwicklung.aktiv { return }   // Werkbank: nie ein Sheet über Aufnahmen und Tests (`-FundusSheet neu` zeigt es gezielt)
        #endif
        guard bereit, NeuInVersion.faellig(gesehen: NeuInVersion.gesehen(in: d)) else { return }
        guard (try? await Task.sleep(nanoseconds: wartezeit)) != nil else { return }   // abgebrochen (Sammlung gewechselt): nicht zeigen
        guard bereit, !HauptAnsicht.ueberlagerungOffen(self) else { return }
        zeigeNeueSeite(einstellungen: d)
    }

    /// Öffnet die Seite und merkt sich, dass sie gezeigt wurde (auch über das Hilfe-Menü, dann ohne Wirkung auf den Merker).
    func zeigeNeueSeite(einstellungen d: UserDefaults = .standard) {
        NeuInVersion.merke(in: d)
        zeigeNeu = true
    }
}
