import Foundation

/// Spielt eine Sicherung in den (geschlossenen) Bibliotheksordner zurück. Die Sicherung selbst wird nie verändert, und vor dem
/// Ersetzen entsteht eine Kopie des bisherigen Stands im Bibliotheksordner.
enum Wiederherstellung {
    struct Quelle {
        let db: URL
        let vorschau: URL?    // nur in Wochen-Sicherungen
        let erfasst: [URL]    // eingefügte Bilder: Ordner der Wochen-Sicherung und der gemeinsame Ordner der regulären
    }

    struct Fehler: LocalizedError { let errorDescription: String? }

    /// Datei `Fundus-….db` (regulär) oder Ordner einer Wochen-Sicherung. nil = keins von beidem.
    static func quelle(_ url: URL) -> Quelle? {
        let fm = FileManager.default
        var istOrdner: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &istOrdner) else { return nil }
        let db = istOrdner.boolValue ? url.appendingPathComponent("Fundus.db") : url
        guard db.pathExtension == "db", fm.fileExists(atPath: db.path) else { return nil }
        let gemeinsam = url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("erfasst")
        return Quelle(db: db, vorschau: istOrdner.boolValue ? url.appendingPathComponent(".vorschau") : nil,
                      erfasst: (istOrdner.boolValue ? [url.appendingPathComponent(".erfasst")] : []) + [gemeinsam])
    }

    /// Prüft eine Kopie der Datenbank: unbeschädigt und eine FUNDUS-Bibliothek. nil = in Ordnung, sonst der Grund.
    private static func pruefe(_ kopie: URL) -> String? {
        guard let db = try? Datenbank(pfad: kopie.path) else { return "Die Sicherung lässt sich nicht öffnen." }
        defer { db.schliesse() }
        if db.lies("PRAGMA integrity_check", [], { $0.text(0) }) != ["ok"] { return "Die Sicherung ist beschädigt." }
        let tabellen = db.lies("SELECT name FROM sqlite_master WHERE type='table' AND name IN ('board','eintrag')", [], { $0.text(0) })
        return tabellen.count == 2 ? nil : "Die Datei ist keine FUNDUS-Sicherung."
    }

    /// Ersetzt `ordner/Fundus.db` durch die Sicherung. Die Bibliothek muss geschlossen sein. Wirft, ohne die Bibliothek zu ändern,
    /// wenn die Sicherung nicht taugt oder sich der bisherige Stand nicht aufheben lässt.
    /// `fehlend` = eingefügte Bilder oder Vorschauen, die sich nicht zurückkopieren ließen.
    static func spieleZurueck(_ q: Quelle, in ordner: URL) throws -> (sicherheit: URL?, fehlend: Int) {
        let fm = FileManager.default
        let ziel = ordner.appendingPathComponent("Fundus.db")
        let neu = ordner.appendingPathComponent("Fundus.db.neu")
        try? fm.removeItem(at: neu)
        defer { try? fm.removeItem(at: neu) }
        try fm.copyItem(at: q.db, to: neu)
        if let grund = pruefe(neu) { throw Fehler(errorDescription: grund) }

        var sicherheit: URL?
        if fm.fileExists(atPath: ziel.path) {
            var belegt = Set(((try? fm.contentsOfDirectory(atPath: ordner.path)) ?? []).map { $0.lowercased() })
            let kopie = ordner.appendingPathComponent(Paket.eindeutig("Fundus.db.vor-wiederherstellung-\(Sicherung.zeitstempel())", benutzt: &belegt))
            let alt = try? Datenbank(pfad: ziel.path)
            let ok = alt?.schreibe("VACUUM INTO ?", [.text(kopie.path)]) ?? false
            alt?.schliesse()
            if !ok {   // auch eine beschädigte Bibliothek muss man ersetzen können: dann die Dateien, wie sie liegen
                try? fm.removeItem(at: kopie)
                try fm.copyItem(at: ziel, to: kopie)
                if fm.fileExists(atPath: ziel.path + "-wal") { try fm.copyItem(atPath: ziel.path + "-wal", toPath: kopie.path + "-wal") }
            }
            sicherheit = kopie
        }
        // Nebendateien gehören zur alten Datei (ihr Inhalt steckt in der Sicherheitskopie) und verfälschten die neue.
        for rest in ["-wal", "-shm", "-journal"] where fm.fileExists(atPath: ziel.path + rest) { try fm.removeItem(atPath: ziel.path + rest) }
        if fm.fileExists(atPath: ziel.path) { _ = try fm.replaceItemAt(ziel, withItemAt: neu) }
        else { try fm.moveItem(at: neu, to: ziel) }

        var fehlend = 0
        for eo in q.erfasst { fehlend += Sicherung.kopiereFehlende(von: eo, nach: ordner.appendingPathComponent(".erfasst")) }
        if let vo = q.vorschau, let namen = try? fm.contentsOfDirectory(atPath: vo.path) {
            // Vorschauen heißen nach der Kartennummer: Der gesicherte Stand gehört zur gesicherten Datenbank und ersetzt den jetzigen.
            let zielOrdner = ordner.appendingPathComponent(".vorschau")
            try? fm.createDirectory(at: zielOrdner, withIntermediateDirectories: true)
            for n in namen where n != ".DS_Store" {
                let z = zielOrdner.appendingPathComponent(n)
                try? fm.removeItem(at: z)
                if (try? fm.copyItem(at: vo.appendingPathComponent(n), to: z)) == nil { fehlend += 1 }
            }
        }
        return (sicherheit, fehlend)
    }
}
