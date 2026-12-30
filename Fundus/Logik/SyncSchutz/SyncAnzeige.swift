import Foundation

/// Der Sync-Schutz als DATEN für die Oberfläche (Banner, Details, Vorab-Hinweis, Texte der Einstellungen) – ohne Ansicht, damit sich
/// Auswahl, Reihenfolge und Wortlaut testen lassen. Die Hinweistexte selbst stehen in `SyncSchutz`/`Sperrdatei`/`KonfliktKopien` und
/// werden hier nie gekürzt: Das Banner zeigt nur eine Überschrift, den Volltext liefern „Details“, der Tooltip und VoiceOver.
enum SyncAnzeige {
    /// Eine Zeile des Banners. `id` ist die Art des Hinweises (oder „vorab“); `schluessel` = id + Text: Ändert sich der Text
    /// (neuer Befund), erscheint ein verborgener Hinweis wieder.
    struct Meldung: Equatable, Identifiable {
        let id: String
        let schwere: SyncSchutz.Hinweis.Schwere
        let titel: String
        let text: String
        var schluessel: String { id + "|" + text }
    }

    /// Kurze Überschrift je Art (eine Zeile im Banner).
    static func titel(_ h: SyncSchutz.Hinweis) -> String {
        switch h.art {
        case .sperreVeraltet: return "Zuletzt nicht sauber beendet"
        case .fremdeSperre: return "Auch auf einem anderen Mac geöffnet"
        case .sperrdateiFehler: return "Sperrdatei nicht verfügbar"
        case .konfliktkopien: return h.schwere == .kritisch ? "Konfliktkopie der Datenbank gefunden" : "Mögliche Konfliktkopie gefunden"
        case .nebendateien: return "Nebendateien neben der Datenbank"
        case .dateiErsetzt: return "Datenbankdatei wurde ersetzt"
        case .dateiFehlt: return "Datenbankdatei fehlt"
        case .dateiGeaendert: return "Datenbankdatei von außen geändert"
        case .modusNichtUmgestellt: return "Journal-Modus nicht umgestellt"
        }
    }

    /// Der einmalige Hinweis nach der Vorab-Sicherung (`Fundus.db.vor-1.3`). `.vorhanden`/`.nichtNoetig` sagen dem Nutzer nichts Neues.
    static func vorab(_ e: Vorabsicherung.Ergebnis?) -> Meldung? {
        switch e {
        case .angelegt(let url)?:
            return Meldung(id: "vorab", schwere: .info, titel: "Sicherung angelegt",
                           text: "Beim ersten Öffnen mit FUNDUS 1.3 wurde eine Kopie der Datenbank angelegt: „\(url.lastPathComponent)“ im Ordner der Bibliothek. "
                               + "Sie hält den Stand vor der Umstellung fest und bleibt unverändert dort liegen; du kannst sie löschen, sobald du sicher bist, dass alles stimmt.")
        case .fehlgeschlagen(let grund)?:
            return Meldung(id: "vorab", schwere: .warnung, titel: "Sicherung nicht angelegt",
                           text: "Vor dem ersten Öffnen mit FUNDUS 1.3 ließ sich keine Kopie der Datenbank anlegen (\(grund)). Die Bibliothek ist trotzdem geöffnet. "
                               + "Willst du den bisherigen Stand sichern, kopiere „Fundus.db“ am besten bei beendetem FUNDUS von Hand. Beim nächsten Öffnen versucht FUNDUS es noch einmal.")
        default:
            return nil
        }
    }

    /// Banner-Zeilen, schwerste zuerst (bei gleicher Schwere bleibt die Reihenfolge der Hinweise), ohne die verborgenen.
    static func meldungen(hinweise: [SyncSchutz.Hinweis], vorab e: Vorabsicherung.Ergebnis?, verborgen: Set<String>) -> [Meldung] {
        var alle = hinweise.map { Meldung(id: $0.art.rawValue, schwere: $0.schwere, titel: titel($0), text: $0.text) }
        if let v = vorab(e) { alle.append(v) }
        return alle.enumerated()
            .sorted { $0.element.schwere != $1.element.schwere ? $0.element.schwere > $1.element.schwere : $0.offset < $1.offset }
            .map(\.element)
            .filter { !verborgen.contains($0.schluessel) }
    }

    /// Der Satz zur Cloud-Ablage in Begrüßung und Ordnerwahl (eine Quelle für beide): möglich, aber nicht für zwei Macs gleichzeitig.
    static let cloudHinweis = "Ein Cloud-Ordner (Nextcloud, iCloud …) ist möglich, aber nicht für zwei Macs gleichzeitig: "
        + "Öffne die Bibliothek immer nur auf einem Mac, und auf allen Macs sollte dieselbe FUNDUS-Version laufen. "
        + "Vor Verlust schützt eine Sicherung auf ein Laufwerk (Einstellungen) besser."

    /// Einstellungen: Zustand des Ortes der Sammlung in einem Satz samt Empfehlung. nil = lokaler Ordner, nichts zu sagen.
    static func ortHinweis(_ b: SyncErkennung.Befund?) -> String? {
        guard let b, b.istGeteilt else { return nil }
        let wo = b.istSync ? "in einem Sync-Ordner (\(b.namen))" : (b.netzlaufwerk ? "auf einem Netzlaufwerk (\(b.dateisystem))" : "als Platzhalter nur in der Cloud")
        return "Diese Bibliothek liegt \(wo). Das geht nur, solange sie immer auf einem einzigen Mac geöffnet ist: Beende FUNDUS dort, bevor du sie auf einem anderen Mac öffnest, und warte ab, bis die Synchronisation durch ist. "
            + "Sicherer ist es, die Bibliothek lokal abzulegen und die automatische Sicherung (unten) in die Cloud oder auf ein Laufwerk legen zu lassen."
    }
}

extension Vorabsicherung {
    /// Die Vorab-Sicherung über eine eigene, kurze Verbindung (ohne `journal:`: der Modus der Datei bleibt unberührt) – für den Aufruf
    /// abseits des Main-Threads vor `Ablage.init`, das bei großen Dateien sonst das Fenster einfrieren ließe. Danach steht `user_version` auf 13,
    /// `Ablage.init` findet nichts mehr zu tun. nil = die Datei gibt es nicht oder sie ließ sich nicht öffnen; dann entscheidet `Ablage.init`.
    static func pruefeEigenstaendig(dbURL: URL) -> Ergebnis? {
        guard FileManager.default.fileExists(atPath: dbURL.path), let db = try? Datenbank(pfad: dbURL.path) else { return nil }
        defer { db.schliesse() }   // vor dem Moduswechsel der Ablage schließen: er braucht exklusiven Zugriff
        return pruefe(db, dbURL: dbURL)
    }
}

extension SyncSchutz.JournalWahl {
    /// Beschriftung im Schalter der Einstellungen (die lange Fassung `titel` passt nicht in ein Segment; die Erklärung steht darunter).
    var kurz: String {
        switch self {
        case .automatisch: return "Automatisch"
        case .immerWAL: return "Schnell (WAL)"
        case .immerDELETE: return "Ohne Nebendateien"
        }
    }
}
