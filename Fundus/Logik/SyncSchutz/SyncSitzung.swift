import Foundation
import Combine

/// Begleitet eine geöffnete Sammlung: Sperrdatei (Herzschlag), Ruhe-Checkpoint, Dateiwache und die Hinweise fürs Banner.
/// Keine Oberfläche: `hinweise` ist @Published (schwerstes zuerst). Alle Methoden auf dem Main-Thread. Anbindung: Werkzeuge/logik/p2-sync.md
@MainActor
final class SyncSitzung: ObservableObject {
    @Published private(set) var hinweise: [SyncSchutz.Hinweis] = []
    let plan: SyncSchutz.Plan
    private let ablage: Ablage
    private let waechter: SperrdateiWaechter
    private var journalIst: Datenbank.Journal
    private var stand: SyncSchutz.DateiStand?
    private var schleife: Task<Void, Never>?
    // Zwei Töpfe je Art: „dauerhaft“ bleibt bis zum Neuöffnen (Fremdsperre, ersetzte Datei …), „aktuell“ wird bei jeder Messung neu bestimmt.
    private var dauerhaft: [SyncSchutz.Hinweis.Art: SyncSchutz.Hinweis] = [:]
    private var aktuell: [SyncSchutz.Hinweis.Art: SyncSchutz.Hinweis] = [:]

    /// `ablage` ist mit `plan.journal` geöffnet, `waechter` gehört zum Ordner der Sammlung (beide aus `SyncSchutz.pruefeVorOeffnen`).
    init(ablage: Ablage, waechter: SperrdateiWaechter, plan: SyncSchutz.Plan) {
        self.ablage = ablage; self.waechter = waechter; self.plan = plan; journalIst = plan.journal
    }

    var statusText: String { SyncSchutz.statusText(sync: plan.sync, journal: journalIst) }

    /// Nach erfolgreichem Öffnen: Sperrdatei übernehmen, erste Messung, Wartungsschleife starten.
    func beginne(intervall: TimeInterval = 5) async {
        for h in plan.hinweise { if h.art == .konfliktkopien { aktuell[h.art] = h } else { dauerhaft[h.art] = h } }
        journalIst = await ablage.journalModus()
        if journalIst != plan.journal { dauerhaft[.modusNichtUmgestellt] = .modusNichtUmgestellt(gewuenscht: plan.journal, tatsaechlich: journalIst) }
        waechter.uebernehme(beiFremderSperre: { [weak self] s in Task { @MainActor in self?.fremdeSperre(s) } })
        stand = await ablage.syncWartung(vorher: nil).stand
        veroeffentliche()
        schleife = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(intervall * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                await self.wartung()
            }
        }
    }

    /// Ein Wartungsschritt (die Schleife ruft ihn alle `intervall` Sekunden; Tests rufen ihn selbst).
    func wartung() async {
        let w = await ablage.syncWartung(vorher: stand)
        if let neu = w.stand { stand = neu }   // „fehlt“: alte Messung behalten
        let h = SyncSchutz.hinweise(w)
        for x in h where x.art != .nebendateien { dauerhaft[x.art] = x }
        aktuell[.nebendateien] = h.first { $0.art == .nebendateien }
        aktuell[.sperrdateiFehler] = waechter.fehler.map(SyncSchutz.Hinweis.sperrdateiFehler)
        veroeffentliche()
    }

    /// Konfliktkopien neu suchen (z. B. wenn die App wieder aktiv wird). Der Ordner wird abseits des Main-Threads gelesen.
    func aktualisiereKonflikte() async {
        let ordner = ablage.dbURL.deletingLastPathComponent()
        let treffer = await Task.detached { KonfliktKopien.finde(in: ordner) }.value
        aktuell[.konfliktkopien] = SyncSchutz.Hinweis.konfliktkopien(treffer)
        veroeffentliche()
    }

    /// Nach dem Ruhezustand: Sperre sofort prüfen (ein anderer Mac kann die Sammlung inzwischen übernommen haben).
    /// Läuft abseits des Main-Threads: Netzvolumes antworten direkt nach dem Aufwachen oft erst spät.
    func aufgewacht() {
        let w = waechter
        Task.detached { w.schlage() }
    }

    /// Beenden: Schleife stoppen, eigene Sperre löschen, Datenbank sauber schließen (nur Fundus.db bleibt im Ordner).
    /// Danach tut die Ablage nichts mehr: Inhalte vorher speichern.
    func beende() async {
        schleife?.cancel(); schleife = nil
        waechter.beende()
        await ablage.schliesse()
    }

    /// Nur für „App wird beendet“, wo kein `await` mehr sicher zu Ende läuft: Sperre sofort und synchron freigeben (≈ 1 ms).
    /// Danach, wenn Zeit bleibt, `beende()`. Mehrfach aufrufbar.
    func gibSperreFrei() {
        schleife?.cancel()
        waechter.beende()
    }

    private func fremdeSperre(_ s: Sperrdatei.Inhalt) {
        dauerhaft[.fremdeSperre] = .fremdeSperre(s, jetzt: Date())
        veroeffentliche()
    }

    private func veroeffentliche() {
        let neu = SyncSchutz.sortiere(Array(dauerhaft.merging(aktuell) { _, n in n }.values))
        if neu != hinweise { hinweise = neu }
    }
}
