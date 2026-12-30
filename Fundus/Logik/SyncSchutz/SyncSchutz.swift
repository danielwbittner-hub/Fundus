import Foundation
import Darwin

// Entscheidungen des Sync-Schutzes als reine Funktionen mit DATEN als Ergebnis – ohne Oberfläche, Timer und Dialog:
// Journal-Modus (Einstellung + Erkennung), Öffnen-Dialog (Frage/Antwort), Hinweise für ein Banner, Nebendateien, Dateiwache.
// Oberflächen holen sich Fälle und Texte hier ab (Anbindung: Werkzeuge/logik/p2-sync.md).
enum SyncSchutz {

    // MARK: Journal-Wahl

    /// Einstellung „Journal-Modus“ (UserDefaults, Standard automatisch). Wirkt ab dem nächsten Öffnen der Sammlung.
    enum JournalWahl: String, CaseIterable, Identifiable {
        case automatisch, immerWAL, immerDELETE

        static let schluessel = "journalModus"
        static let standard = JournalWahl.automatisch
        var id: String { rawValue }

        /// Fehlende oder unbekannte Werte ergeben den Standard, nie einen Fehler.
        static func gespeichert(_ defaults: UserDefaults = .standard) -> JournalWahl {
            JournalWahl(rawValue: defaults.string(forKey: schluessel) ?? "") ?? standard
        }

        func speichere(in defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: JournalWahl.schluessel) }

        var titel: String {
            switch self {
            case .automatisch: return "Automatisch (empfohlen)"
            case .immerWAL: return "Schnell, mit Nebendateien (WAL)"
            case .immerDELETE: return "Ohne Nebendateien (DELETE)"
            }
        }

        var erklaerung: String {
            switch self {
            case .automatisch:
                return "In Sync-Ordnern (Nextcloud, iCloud Drive, Dropbox …), auf Netzlaufwerken und bei Cloud-Platzhaltern arbeitet FUNDUS ohne Nebendateien (DELETE); "
                    + "in lokalen Ordnern schneller mit WAL, das beim Beenden aufräumt. " + SyncSchutz.versionsHinweis
            case .immerWAL:
                return "Schnell (WAL): schnell, aber neben Fundus.db liegen im laufenden Betrieb zwei Nebendateien (-wal und -shm). Ein Sync-Dienst kann sie in unpassendem Moment übertragen und die Bibliothek beschädigen. " + SyncSchutz.versionsHinweis
            case .immerDELETE:
                return "Ohne Nebendateien (DELETE): jeder Schritt steht sofort in Fundus.db; etwas langsamer beim Speichern vieler Einzeländerungen. " + SyncSchutz.versionsHinweis
            }
        }
    }

    /// Version 1.2 setzt die Datei bei jedem Öffnen wieder auf WAL – kein Fehler, aber dann liegen die Nebendateien wieder im Ordner.
    static let versionsHinweis = "Gilt ab dem nächsten Öffnen. Auf allen Macs mit dieser Bibliothek muss mindestens FUNDUS 1.3 laufen: Version 1.2 stellt die Datei bei jedem Öffnen wieder auf WAL um."

    /// Automatisch: Sync-Ordner, Netzlaufwerk oder Cloud-Platzhalter → DELETE (keine -wal/-shm im Ordner), sonst WAL.
    static func journal(sync: SyncErkennung.Befund, wahl: JournalWahl) -> Datenbank.Journal {
        switch wahl {
        case .immerWAL: return .wal
        case .immerDELETE: return .delete
        case .automatisch: return sync.istGeteilt ? .delete : .wal
        }
    }

    // MARK: Dialog beim Öffnen

    struct Frage: Equatable {
        let titel: String
        let text: String
    }

    /// Knöpfe von links nach rechts; `abbrechen` ist der Standardknopf (Return). Ein Lese-Modus ist bewusst nicht vorgesehen.
    enum Antwort: CaseIterable {
        case abbrechen, trotzdem
        var beschriftung: String { self == .abbrechen ? "Abbrechen" : "Trotzdem öffnen" }
    }

    // MARK: Hinweise (Banner)

    /// Ein Eintrag für ein Banner oder Gesundheits-Panel. `id` = Art: je Art höchstens ein Eintrag.
    struct Hinweis: Equatable, Identifiable {
        enum Art: String {
            case sperreVeraltet, fremdeSperre, sperrdateiFehler, konfliktkopien, nebendateien
            case dateiErsetzt, dateiFehlt, dateiGeaendert, modusNichtUmgestellt
        }
        enum Schwere: Int, Comparable {
            case info, warnung, kritisch
            static func < (a: Schwere, b: Schwere) -> Bool { a.rawValue < b.rawValue }
        }
        let art: Art
        let schwere: Schwere
        let text: String
        var id: String { art.rawValue }
    }

    /// Schwerstes zuerst, bei gleicher Schwere nach Art (stabile Reihenfolge, kein Flackern).
    static func sortiere(_ h: [Hinweis]) -> [Hinweis] {
        h.sorted { $0.schwere != $1.schwere ? $0.schwere > $1.schwere : $0.art.rawValue < $1.art.rawValue }
    }

    // MARK: Nebendateien

    /// Nebendateien neben Fundus.db. Wer die Sammlung schreibend öffnet, bekommt WAL und Journal von SQLite selbst wiederhergestellt –
    /// ein Hinweis lohnt nur dort, wo sie nicht zur Datei daneben passen müssen: im Sync-/Netzordner (gemischte Herkunft,
    /// Recherche E13 b1/b2: still gemischter Stand, `integrity_check` ok) oder wenn sie im Betrieb von einem anderen Schreiber auftauchen.
    enum Nebendateien {
        /// Größen in Bytes, nil = Datei fehlt. Der Inhalt zählt: leeres -wal und -shm bleiben nach WAL-Sitzungen (Version 1.2) normal liegen.
        struct Stand: Equatable {
            var wal: Int64? = nil
            var shm: Int64? = nil
            var journal: Int64? = nil
        }

        /// Nur drei Metadaten-Abfragen, kein Verzeichnislisting.
        static func lies(dbURL: URL) -> Stand {
            func groesse(_ endung: String) -> Int64? {
                var st = stat()
                return stat(dbURL.path + endung, &st) == 0 ? Int64(st.st_size) : nil
            }
            return Stand(wal: groesse("-wal"), shm: groesse("-shm"), journal: groesse("-journal"))
        }

        /// VOR dem Öffnen. Journal mit Inhalt = unterbrochene Änderung; WAL mit Inhalt zählt nur, wenn danach DELETE gilt (im WAL-Modus normal).
        static func vorDemOeffnen(_ s: Stand, zielmodus: Datenbank.Journal, geteilt: Bool) -> Hinweis? {
            guard geteilt else { return nil }
            let journal = (s.journal ?? 0) > 0, wal = zielmodus == .delete && (s.wal ?? 0) > 0
            guard journal || wal else { return nil }
            let was = journal ? "ein Journal einer unterbrochenen Änderung (Fundus.db-journal)" : "ein WAL mit noch nicht übernommenen Änderungen (Fundus.db-wal)"
            let wie = journal ? "den Stand vor der unterbrochenen Änderung wieder her" : "die Änderungen in die Datenbank und arbeitet danach ohne Nebendateien"
            return Hinweis(art: .nebendateien, schwere: .warnung,
                           text: "Neben Fundus.db liegt \(was). Entweder wurde FUNDUS auf einem Mac nicht sauber beendet, oder die Synchronisation ist noch nicht fertig. "
                               + "FUNDUS stellt beim Öffnen \(wie). Gehört die Nebendatei nicht zur Datenbank daneben (nur eine der Dateien ist schon angekommen), "
                               + "kann dabei still ein gemischter Stand entstehen: Warte, bis die Synchronisation durch ist, und prüfe die Bibliothek.")
        }

        /// WÄHREND der Sitzung (im Actor der Ablage, nie mitten in einem eigenen Commit): Journal mit Inhalt oder – im DELETE-Modus –
        /// ein WAL mit Inhalt kann nur ein anderer Schreiber angelegt haben (anderer Mac mit Version 1.2, zweite Instanz, anderes Programm).
        static func imLauf(_ s: Stand, modus: Datenbank.Journal) -> Hinweis? {
            let journal = (s.journal ?? 0) > 0, wal = modus == .delete && (s.wal ?? 0) > 0
            guard journal || wal else { return nil }
            return Hinweis(art: .nebendateien, schwere: .kritisch,
                           text: "Neben Fundus.db sind Datenbank-Nebendateien mit Inhalt aufgetaucht (\(journal ? "Fundus.db-journal" : "Fundus.db-wal")), obwohl FUNDUS ohne sie arbeitet. "
                               + "Vermutlich schreibt ein anderer Mac (z. B. mit FUNDUS 1.2) oder ein anderes Programm in dieselbe Bibliothek. "
                               + "Beende FUNDUS dort, bevor du weiterarbeitest.")
        }
    }

    // MARK: Dateiwache

    /// Messung der Datenbankdatei (Gerät + Inode + Größe + Änderungszeit) samt Zeitpunkt der Messung.
    struct DateiStand: Equatable {
        let geraet: Int32
        let inode: UInt64
        let groesse: Int64
        let geaendert: Date
        let gelesen: Date

        static func lies(_ datei: URL, jetzt: Date = Date()) -> DateiStand? {
            var st = stat()
            guard stat(datei.path, &st) == 0 else { return nil }
            let m = st.st_mtimespec
            return DateiStand(geraet: st.st_dev, inode: st.st_ino, groesse: Int64(st.st_size),
                              geaendert: Date(timeIntervalSince1970: Double(m.tv_sec) + Double(m.tv_nsec) / 1e9), gelesen: jetzt)
        }
    }

    enum Wache {
        enum Ergebnis: Equatable { case unveraendert, eigeneAenderung, ersetzt, vonAussenGeaendert, fehlt }

        /// Eine andere Datei unter demselben Namen (Gerät/Inode anders) ist immer `ersetzt`: Das ist der gefährliche Fall – im WAL-Modus
        /// schreibt FUNDUS danach still in die ausgehängte Datei (Recherche E10). Größe und Änderungszeit ändern sich dagegen bei jedem
        /// eigenen Commit; sie zählen nur, wenn die Sitzung seit der letzten Messung selbst nichts geschrieben hat (`eigeneAenderung`
        /// = Datenbank.letzteAenderung).
        /// shortcut: Schreibt die Sitzung im selben Intervall, bleibt eine gleichzeitige Fremdänderung derselben Datei unbemerkt –
        /// ein Austausch (Inode) fällt trotzdem auf; genauer geht es nur mit Inhaltsprüfung.
        static func vergleiche(alt: DateiStand, neu: DateiStand?, eigeneAenderung: Date) -> Ergebnis {
            guard let neu else { return .fehlt }
            if neu.geraet != alt.geraet || neu.inode != alt.inode { return .ersetzt }
            if neu.groesse == alt.groesse && neu.geaendert == alt.geaendert { return .unveraendert }
            return eigeneAenderung > alt.gelesen ? .eigeneAenderung : .vonAussenGeaendert
        }
    }

    /// Ergebnis eines Wartungsschritts (Ablage.syncWartung): alles im Actor gemessen, damit es nie in einen eigenen Commit fällt.
    struct Wartung: Equatable {
        var stand: DateiStand?
        var datei: Wache.Ergebnis?          // nil = keine frühere Messung zum Vergleichen
        var nebendateien: Nebendateien.Stand
        var journal: Datenbank.Journal
    }

    /// Hinweise, die sich aus einem Wartungsschritt ergeben (Dateiwache und Nebendateien).
    static func hinweise(_ w: Wartung) -> [Hinweis] {
        var h: [Hinweis] = []
        switch w.datei {
        case .ersetzt?: h.append(.dateiErsetzt())
        case .fehlt?: h.append(.dateiFehlt())
        case .vonAussenGeaendert?: h.append(.dateiGeaendert())
        default: break
        }
        if let n = Nebendateien.imLauf(w.nebendateien, modus: w.journal) { h.append(n) }
        return h
    }

    // MARK: Entscheidung beim Öffnen

    /// Was feststeht, wenn die Sammlung geöffnet wird: Journal-Modus, Sync-Befund und die schon bekannten Hinweise.
    struct Plan: Equatable {
        let journal: Datenbank.Journal
        let sync: SyncErkennung.Befund
        let hinweise: [Hinweis]
    }

    enum Entscheidung: Equatable {
        case oeffnen(Plan)
        /// Dialog zeigen. `.trotzdem` → Plan gilt; `.abbrechen` → NICHTS ändern (bisherige Sammlung, ihre Sperre und der gespeicherte Ort bleiben).
        case fragen(Frage, trotzdem: Plan)
    }

    /// Reine Entscheidung aus den Befunden (ohne Dateizugriff).
    static func entscheide(sync: SyncErkennung.Befund, sperre: Sperrdatei.Befund, konflikte: [KonfliktKopien.Treffer],
                           nebendateien: Nebendateien.Stand, wahl: JournalWahl, jetzt: Date = Date()) -> Entscheidung {
        let journal = journal(sync: sync, wahl: wahl)
        var h: [Hinweis] = []
        switch sperre {
        case .fremdVeraltet(let s): h.append(.sperreVeraltet(s, jetzt: jetzt))
        case .unlesbar: h.append(.sperrdateiFehler("Die Sperrdatei „\(Sperrdatei.dateiname)“ ist nicht lesbar (vermutlich noch nicht fertig synchronisiert) und wird ersetzt. Ob die Bibliothek gerade auf einem anderen Mac geöffnet ist, lässt sich daher nicht prüfen."))
        default: break
        }
        if let k = Hinweis.konfliktkopien(konflikte) { h.append(k) }
        if let n = Nebendateien.vorDemOeffnen(nebendateien, zielmodus: journal, geteilt: sync.istGeteilt) { h.append(n) }
        let plan = Plan(journal: journal, sync: sync, hinweise: sortiere(h))
        if let f = Sperrdatei.frage(sperre, jetzt: jetzt) { return .fragen(f, trotzdem: plan) }
        return .oeffnen(plan)
    }

    /// Sammelt alle Befunde zu `ordner` und entscheidet. Dateizugriff (Metadaten, Namen, Sperrdatei lesen): abseits des Main-Threads
    /// aufrufen – auf Netzlaufwerken und bei Cloud-Platzhaltern kann er hängen. Schreibt nichts.
    static func pruefeVorOeffnen(ordner: URL, waechter: SperrdateiWaechter, wahl: JournalWahl,
                                 home: String = NSHomeDirectory(), jetzt: Date = Date()) -> Entscheidung {
        entscheide(sync: SyncErkennung.pruefe(ordner: ordner, home: home), sperre: waechter.pruefe(),
                   konflikte: KonfliktKopien.finde(in: ordner),
                   nebendateien: Nebendateien.lies(dbURL: ordner.appendingPathComponent("Fundus.db")), wahl: wahl, jetzt: jetzt)
    }

    /// Eine Zeile für Einstellungen / Gesundheits-Panel.
    static func statusText(sync: SyncErkennung.Befund, journal: Datenbank.Journal?) -> String {
        var teile = [sync.istSync ? "Sync-Ordner: \(sync.namen)" : (sync.netzlaufwerk ? "Netzlaufwerk (\(sync.dateisystem))" : "Lokaler Ordner")]
        if sync.nurInCloud { teile.append("Datei nur in der Cloud") }
        if let journal { teile.append("Journal: " + (journal == .wal ? "WAL" : "DELETE")) }
        return teile.joined(separator: " · ")
    }
}

// MARK: Hinweis-Texte

extension SyncSchutz.Hinweis {
    static func sperreVeraltet(_ s: Sperrdatei.Inhalt, jetzt: Date) -> Self {
        Self(art: .sperreVeraltet, schwere: .warnung, text: Sperrdatei.veraltetText(s, jetzt: jetzt))
    }

    /// Während der Sitzung: ein anderer Mac hat „Trotzdem öffnen“ gewählt, beide ändern jetzt dieselbe Sammlung.
    static func fremdeSperre(_ s: Sperrdatei.Inhalt, jetzt: Date) -> Self {
        Self(art: .fremdeSperre, schwere: .kritisch, text: Sperrdatei.fremdeSperreText(s, jetzt: jetzt))
    }

    static func sperrdateiFehler(_ text: String) -> Self { Self(art: .sperrdateiFehler, schwere: .info, text: text) }

    /// nil = keine Konfliktkopien. Belegte Muster (Nextcloud) sind ein echter Konflikt, bloße Namensmuster nur ein Verdacht.
    static func konfliktkopien(_ t: [KonfliktKopien.Treffer]) -> Self? {
        guard let text = KonfliktKopien.warntext(t) else { return nil }
        return Self(art: .konfliktkopien, schwere: t.contains { $0.sicherheit == .belegt } ? .kritisch : .warnung, text: text)
    }

    static func dateiErsetzt() -> Self {
        Self(art: .dateiErsetzt, schwere: .kritisch,
             text: "Die Datei „Fundus.db“ wurde seit dem Öffnen durch eine andere Datei ersetzt (vermutlich von der Synchronisation). "
                 + "FUNDUS arbeitet noch mit der alten Datei: Was du jetzt änderst, kann verloren gehen. Beende FUNDUS und öffne die Bibliothek neu.")
    }

    static func dateiFehlt() -> Self {
        Self(art: .dateiFehlt, schwere: .kritisch,
             text: "Die Datei „Fundus.db“ liegt nicht mehr im Ordner der Bibliothek (verschoben, gelöscht oder von der Synchronisation entfernt). "
                 + "Was du jetzt änderst, wird nicht mehr in diesem Ordner gespeichert. Beende FUNDUS und prüfe den Ordner.")
    }

    static func dateiGeaendert() -> Self {
        Self(art: .dateiGeaendert, schwere: .warnung,
             text: "Die Datenbankdatei „Fundus.db“ wurde außerhalb dieser FUNDUS-Sitzung verändert (anderer Mac, anderes Programm oder Synchronisation), während die Bibliothek geöffnet ist. "
                 + "Beende FUNDUS auf anderen Macs und öffne die Bibliothek hier neu, bevor du weiterarbeitest.")
    }

    /// Der gewünschte Modus ließ sich nicht einstellen (die Umstellung braucht exklusiven Zugriff: ein anderes Programm hält die Datei offen).
    static func modusNichtUmgestellt(gewuenscht: Datenbank.Journal, tatsaechlich: Datenbank.Journal) -> Self {
        func name(_ j: Datenbank.Journal) -> String { j == .wal ? "WAL" : "DELETE" }
        let folge = tatsaechlich == .wal
            ? "Im Betrieb liegen deshalb Fundus.db-wal und -shm neben der Datenbank; in einem Sync-Ordner können sie Schaden anrichten."
            : "Das Speichern ist dadurch etwas langsamer, sonst bleibt es folgenlos."
        return Self(art: .modusNichtUmgestellt, schwere: tatsaechlich == .wal ? .warnung : .info,
                    text: "Der Journal-Modus \(name(gewuenscht)) ließ sich nicht einstellen, die Bibliothek läuft im Modus \(name(tatsaechlich)). "
                        + "Meist hält ein anderes Programm oder eine zweite FUNDUS-Instanz die Datei offen. \(folge)")
    }
}
