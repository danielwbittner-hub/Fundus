#if DEBUG
import Foundation

/// Wächter-Tests der Werkbank, Teil 2 (Teil 1 steht in `Selbsttests.grundlagen()`): die Bedingungen, mit denen die App ihre
/// eigenen Schreibziele prüft, der Symlink-Alarm für `Beispieldateien` und die Bindung des Wächters an die Dev-Bundle-ID.
/// Anmelden: eine Zeile `gruppeWaechter()` in `Selbsttests.sammle()` (bzw. in einer Hook-Funktion).
extension Selbsttests {
    static func gruppeWaechter() {
        registriere("Werkbank: Schreibziele der App, Beispieldateien-Symlink, Dev-Variante") {
            let fm = FileManager.default
            let ordner = URL(fileURLWithPath: "/private/tmp/fundus-waechter2-\(getpid())")
            defer { try? fm.removeItem(at: ordner) }
            let lauf = ordner.appendingPathComponent("lauf")
            try? fm.createDirectory(at: lauf, withIntermediateDirectories: true)
            let ziel = ordner.appendingPathComponent("ziel.txt")
            let link = ordner.appendingPathComponent("link.json")   // Symlink INNERHALB des Testordners: nur der Symlink-Test greift
            try? Data("x".utf8).write(to: ziel)
            try? fm.createSymbolicLink(at: link, withDestinationURL: ziel)
            let faelle: [(pfad: String, endung: String, erlaubt: Bool)] = [
                (ordner.path + "/neu/e.json", ".json", true),
                (ordner.path + "/e.bereit", ".bereit", true),
                (ordner.path + "/Fundus.db.json", ".json", false),           // Name beginnt mit Fundus.db
                (ordner.path + "/e.txt", ".json", false),                    // falsche Endung
                (NSHomeDirectory() + "/Desktop/e.json", ".json", false),     // Nutzerordner
                (link.path, ".json", false),                                  // Symlink
            ]
            var fehler = faelle.filter { Entwicklung.istErlaubtesSchreibziel($0.pfad, endung: $0.endung) != $0.erlaubt }
                .map { "„\($0.pfad)“ (\($0.endung)) falsch beurteilt" }
            try? fm.createSymbolicLink(at: lauf.appendingPathComponent("Beispieldateien"), withDestinationURL: URL(fileURLWithPath: "/usr"))
            if Entwicklung.symlinkIn(lauf) != "Beispieldateien" { fehler.append("untergeschobenes Beispieldateien nicht erkannt") }
            if !Entwicklung.istDevVariante { fehler.append("Dev-Variante nicht erkannt (Bundle-ID \(Bundle.main.bundleIdentifier ?? "–"))") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }
    }
}
#endif
