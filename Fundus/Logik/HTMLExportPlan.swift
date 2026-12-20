import Foundation

/// Reine Hilfen für den Dialog „Als HTML-Paket exportieren“: Umfang zählen, Platz abschätzen, den Zielordner prüfen und Fehler in
/// verständliches Deutsch übersetzen. Ohne Oberfläche und ohne Datenbank, damit sich alles testen lässt (Selbsttest `HTML-Export/UI`).
enum HTMLExportPlan {
    enum Umfang: String, CaseIterable { case aktuell, auswahl, alle }

    /// Was ein Export mitnimmt.
    struct Zahlen: Equatable {
        var leinwaende = 0, karten = 0, notizen = 0, mappen = 0, bereiche = 0
        /// Datei-Karten, die im Paket als Kopie liegen (ohne Web-Links, Ordner-Verweise und Karten, deren Datei fehlt) und ihre Größe.
        var dateien = 0
        var dateiBytes: Int64 = 0
        /// Nichts, was sich zeigen ließe (nur Bereiche zählen nicht: wie in `HTMLExport.Quelle.leer`).
        var leer: Bool { karten == 0 && notizen == 0 && mappen == 0 }
    }

    /// Zählt `quellen`, bei `auswahl` nur die gewählten Objekte (so wie `HTMLExport.exportiere` sie filtert).
    static func zahlen(_ quellen: [HTMLExport.Quelle], auswahl: Set<Auswahl>? = nil) -> Zahlen {
        var z = Zahlen()
        for roh in quellen {
            guard let q = auswahl.map({ HTMLExport.filtere(roh, auswahl: $0) }) ?? roh else { continue }
            let c = q.inhalt
            z.leinwaende += 1
            z.karten += c.eintraege.count; z.notizen += c.notizen.count; z.mappen += c.ordner.count; z.bereiche += c.rahmen.count
            for e in c.eintraege where e.istDatei && !e.defekt { z.dateien += 1; z.dateiBytes += Int64(max(0, e.groesse)) }
        }
        return z
    }

    /// Grober Platzbedarf in Bytes: die HTML-Datei (Schätzung der Logik) plus die kopierten Dateien; ein ZIP braucht noch einmal alles.
    /// Ohne Dateien gibt es kein ZIP.
    static func bedarf(_ z: Zahlen, mitDateien: Bool, alsZip: Bool) -> Int64 {
        let ordner = Int64(HTMLExport.geschaetzteBytes(karten: z.karten)) + (mitDateien ? z.dateiBytes : 0)
        return mitDateien && alsZip ? 2 * ordner : ordner
    }

    /// Name des neuen Ordners (oder der Datei ohne Endung): „Fundus-<Leinwand>-<Datum>_<Uhrzeit>“; bei mehreren Leinwänden „Alle Leinwände“.
    static func name(umfang: Umfang, boards: [BoardInfo], aktiv: Int) -> String {
        let titel = umfang == .alle && boards.count > 1 ? "Alle Leinwände" : (boards.first { $0.id == aktiv }?.name ?? "Fundus")
        return HTMLExport.dateiname(leinwand: titel, endung: nil)
    }

    static func groesse(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    // MARK: Zielordner

    enum Ziel: Equatable {
        case keins, fehlt, keinOrdner, nichtBeschreibbar
        /// Brauchbar; `frei` = freier Platz auf dem Laufwerk (nil = unbekannt).
        case ok(frei: Int64?)

        var brauchbar: Bool { if case .ok = self { return true }; return false }
        /// Satz für die Anzeige, wenn der Ordner nicht taugt (nil bei `keins` und `ok`: dort ist nichts falsch).
        var problem: String? {
            switch self {
            case .keins, .ok: return nil
            case .fehlt: return "Dieser Ordner existiert nicht mehr."
            case .keinOrdner: return "Das ist kein Ordner."
            case .nichtBeschreibbar: return "In diesen Ordner darf FUNDUS nichts schreiben. Wähle einen anderen Ordner."
            }
        }
    }

    static func pruefeZiel(_ url: URL?) -> Ziel {
        guard let url else { return .keins }
        let fm = FileManager.default
        var istOrdner: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &istOrdner) else { return .fehlt }
        guard istOrdner.boolValue else { return .keinOrdner }
        guard fm.isWritableFile(atPath: url.path) else { return .nichtBeschreibbar }
        let frei = (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        return .ok(frei: frei)
    }

    // MARK: Fehlertexte

    /// Verständlicher deutscher Satz zu einem Fehler des Exports. Dateisystemfehler kommen vom System und können englisch sein
    /// (`localizedDescription`), darum werden die häufigen Fälle hier selbst benannt.
    static func fehlertext(_ fehler: Error) -> String {
        if let f = fehler as? HTMLExport.Fehler { return f.errorDescription ?? "Der Export ist fehlgeschlagen." }
        let ns = fehler as NSError
        var posix: Int32?
        if ns.domain == NSPOSIXErrorDomain { posix = Int32(ns.code) }
        else if let u = ns.userInfo[NSUnderlyingErrorKey] as? NSError, u.domain == NSPOSIXErrorDomain { posix = Int32(u.code) }
        switch posix {
        case EACCES?, EPERM?: return "FUNDUS darf in diesen Ordner nichts schreiben. Wähle einen anderen Ordner."
        case EROFS?: return "Das Ziellaufwerk ist schreibgeschützt. Wähle einen anderen Ordner."
        case ENOSPC?, EDQUOT?: return "Auf dem Ziellaufwerk ist nicht genug Platz."
        case ENOENT?: return "Der Zielordner existiert nicht (mehr)."
        default: break
        }
        if ns.domain == NSCocoaErrorDomain {
            switch CocoaError.Code(rawValue: ns.code) {
            case .fileWriteNoPermission, .fileReadNoPermission: return "FUNDUS darf in diesen Ordner nichts schreiben. Wähle einen anderen Ordner."
            case .fileWriteVolumeReadOnly: return "Das Ziellaufwerk ist schreibgeschützt. Wähle einen anderen Ordner."
            case .fileWriteOutOfSpace: return "Auf dem Ziellaufwerk ist nicht genug Platz."
            case .fileNoSuchFile, .fileWriteInvalidFileName: return "Der Zielordner existiert nicht (mehr)."
            case .fileWriteFileExists: return "Im Zielordner gibt es schon zu viele Exporte mit diesem Namen."
            default: break
            }
        }
        return "Der Export ist fehlgeschlagen (\(fehler.localizedDescription))."
    }
}
