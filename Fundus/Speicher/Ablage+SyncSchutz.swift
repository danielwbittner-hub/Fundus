import Foundation

// Zugänge der Ablage für den Sync-Schutz (Fundus/Logik/SyncSchutz). Alles im Actor: serialisiert mit eigenen Schreibvorgängen,
// darum fällt keine Messung in einen eigenen Commit.
extension Ablage {
    /// Tatsächlicher Journal-Modus (weicht vom gewünschten ab, wenn die Umstellung scheiterte, z. B. weil die Datei anderswo offen ist).
    func journalModus() -> Datenbank.Journal { db.journal }

    /// Zeitpunkt der letzten Änderung durch diese Sitzung (Schreiben oder Checkpoint).
    func letzteAenderung() -> Date { db.letzteAenderung }

    /// Beenden: letzter Checkpoint, danach liegt nur Fundus.db im Ordner. Endgültig – spätere Aufrufe der Ablage tun nichts.
    func schliesse() { db.schliesse() }

    /// Ein Wartungsschritt (alle paar Sekunden): Ruhe-Checkpoint, dann Dateiwache und Nebendateien messen.
    /// `vorher` = Messung des letzten Schritts (nil beim ersten).
    func syncWartung(vorher: SyncSchutz.DateiStand?, ruhe: TimeInterval = 5) -> SyncSchutz.Wartung {
        db.checkpointFallsRuhig(nach: ruhe)
        let neu = SyncSchutz.DateiStand.lies(dbURL)
        let datei = vorher.map { SyncSchutz.Wache.vergleiche(alt: $0, neu: neu, eigeneAenderung: db.letzteAenderung) }
        return SyncSchutz.Wartung(stand: neu, datei: datei, nebendateien: SyncSchutz.Nebendateien.lies(dbURL: dbURL), journal: db.journal)
    }
}
