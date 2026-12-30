import SwiftUI
import AppKit
import Combine

/// Rückfrage „Die Sammlung ist laut Sperrdatei woanders geöffnet“ – das Sheet in `Wurzel` zeigt sie (`SperrFrageSheet`).
struct SperrFrage: Identifiable, Equatable {
    let id = UUID()
    let frage: SyncSchutz.Frage
}

/// Anbindung des Sync-Schutzes (Logik: `Fundus/Logik/SyncSchutz`, Doku: `Werkzeuge/logik/p2-sync.md`): Sperr-Frage, Sitzung mit Hinweisen,
/// Banner-Zeilen, Journal-Wahl, Ereignisse. Das Öffnen selbst (`oeffne(ort:)`) steht in `AppModell.swift`.
extension AppModell {

    // MARK: Sperr-Frage

    /// Stellt die Frage und wartet auf die Antwort. Die Fortsetzung wird genau einmal bedient: Knopf, Esc oder Schließen des Sheets.
    func frageNachSperre(_ f: SyncSchutz.Frage) async -> SyncSchutz.Antwort {
        fensterBezug.fenster?.makeKeyAndOrderFront(nil)   // die Frage gehört dem Hauptfenster, auch wenn sie aus den Einstellungen kommt
        if let alt = sperrAntwort { sperrAntwort = nil; alt.resume(returning: .abbrechen) }   // nie zwei offene Fragen (Fortsetzung hinge sonst ewig)
        return await withCheckedContinuation { c in
            sperrAntwort = c
            sperrFrage = SperrFrage(frage: f)
        }
    }

    /// Antwort auf die Sperr-Frage; ohne offene Frage ein No-op (das Sheet ruft sie auch beim Schließen mit Esc).
    func beantworteSperrFrage(_ a: SyncSchutz.Antwort) {
        sperrFrage = nil
        guard let c = sperrAntwort else { return }
        sperrAntwort = nil
        c.resume(returning: a)
    }

    /// Nach „Abbrechen“: sagt, dass nichts geöffnet wurde (laufende Sammlung: Toast; Start: Hinweis unter der Begrüßung).
    func meldeNichtGeoeffnet() {
        if bereit { exportMeldung = "Die andere Bibliothek wurde nicht geöffnet – die bisherige bleibt geöffnet." }
        else { fehler = "Die Bibliothek wurde nicht geöffnet, weil sie laut Sperrdatei noch woanders geöffnet ist. Beende FUNDUS dort oder öffne sie mit „Trotzdem öffnen“." }
    }

    // MARK: Sitzung

    /// Nach dem erfolgreichen Öffnen: Sperrdatei übernehmen, Wartung starten, Hinweise und Vorab-Ergebnis für das Banner bereitstellen.
    func starteSync(ablage neu: Ablage, waechter: SperrdateiWaechter, plan: SyncSchutz.Plan,
                    vorab: Vorabsicherung.Ergebnis?, kopieDa: Bool) async {
        let s = SyncSitzung(ablage: neu, waechter: waechter, plan: plan)
        await s.beginne()
        sync = s
        syncBefund = plan.sync
        syncStatus = s.statusText
        vorabErgebnis = vorab
        vorabKopieDa = kopieDa
        syncBeobachter = s.$hinweise.sink { [weak self] in self?.syncHinweise = $0 }
    }

    /// Bisherige Sitzung beenden: Schleife stoppen, eigene Sperre löschen, Datenbank schließen. Danach tut die alte Ablage nichts mehr.
    func beendeSync() async {
        let s = sync
        sync = nil; syncBeobachter = nil
        syncHinweise = []; syncStatus = ""; syncBefund = nil; syncVerborgen = []
        vorabErgebnis = nil; vorabKopieDa = false
        await s?.beende()
    }

    /// Hintergrund-Pflegen (Bedeutung, Tag-Vorschläge) schreiben in dieselbe Datei: vor dem Schließen der Sammlung anhalten.
    func stoppePflegen() async {
        await semantik?.stoppeSemantikPflege()
        await tags?.stoppeTagPflege()
    }

    // MARK: Ereignisse

    /// Nach dem Ruhezustand: Sperre sofort prüfen (ein anderer Mac kann die Sammlung inzwischen übernommen haben).
    func syncAufgewacht() { sync?.aufgewacht() }

    /// App wird wieder aktiv: Konfliktkopien neu suchen (der Sync-Dienst hat inzwischen vielleicht eine abgelegt).
    func syncAktualisiere() {
        guard let s = sync else { return }
        Task { await s.aktualisiereKonflikte() }
    }

    // MARK: Banner und Einstellungen

    /// Banner-Zeilen: schwerste zuerst, ohne die in dieser Sitzung geschlossenen. Nichts wird dadurch gelöscht oder behoben.
    var syncMeldungen: [SyncAnzeige.Meldung] {
        var alle = SyncAnzeige.meldungen(hinweise: syncHinweise, vorab: vorabErgebnis, verborgen: syncVerborgen)
        if schreibfehler {
            alle.insert(SyncAnzeige.Meldung(id: "schreibfehler", schwere: .kritisch, titel: "Änderung nicht gespeichert",
                                            text: "Die Bibliothek nahm eine Änderung nicht an. Prüfe Speicherplatz und Schreibrechte – nach einem Neustart zeigt FUNDUS den gespeicherten Stand."), at: 0)
        }
        if let text = backupProbleme[true] ?? backupProbleme[false] {
            let m = SyncAnzeige.Meldung(id: "sicherung", schwere: .warnung, titel: "Sicherung nicht vollständig", text: text)
            if !syncVerborgen.contains(m.schluessel) { alle.insert(m, at: alle.first?.schwere == .kritisch ? 1 : 0) }
        }
        return alle
    }

    func verbergeSyncMeldung(_ m: SyncAnzeige.Meldung) {
        // Ein Schreibfehler ist ein Ereignis: Wird er weggeklickt, meldet sich der nächste wieder.
        if m.id == "schreibfehler" { schreibfehler = false } else { syncVerborgen.insert(m.schluessel) }
    }

    /// Zeigt `Fundus.db` (bzw. die Vorab-Kopie) im Finder – nur auf Knopfdruck, nie von selbst.
    func zeigeImFinder(_ m: SyncAnzeige.Meldung? = nil) {
        if m?.id == "vorab", zeigeVorabKopie() { return }
        guard let db = ablage?.dbURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([db])
    }

    /// `Fundus.db.vor-1.3` im Finder; false, wenn es sie nicht gibt.
    @discardableResult
    func zeigeVorabKopie() -> Bool {
        guard let db = ablage?.dbURL else { return false }
        let kopie = Vorabsicherung.ziel(fuer: db)
        guard FileManager.default.fileExists(atPath: kopie.path) else { return false }
        NSWorkspace.shared.activateFileViewerSelecting([kopie])
        return true
    }

    /// Journal-Modus der Einstellungen ändern (gilt ab dem nächsten Öffnen).
    func setzeJournalWahl(_ w: SyncSchutz.JournalWahl) {
        journalWahl = w
        w.speichere()
    }
}
