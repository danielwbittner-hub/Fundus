import Foundation

// Erkennt Konfliktkopien von Fundus.db (und der Nebendateien) im Ordner der Sammlung. Nur WARNEN, nie automatisch handeln.
// Nur die Ebene des Sammlungsordners wird betrachtet (Namen, kein Inhalt). Doku: Werkzeuge/logik/p2-sync.md
enum KonfliktKopien {
    enum Art: String { case datenbank, wal, shm, journal, sperre }
    /// belegt = Muster im Programm des Dienstes nachgewiesen; unsicher = aus Dokumentation/Erfahrung, hier nicht prüfbar.
    enum Sicherheit: String { case belegt, unsicher }

    struct Treffer: Equatable {
        let name: String
        let dienst: String
        let art: Art
        let sicherheit: Sicherheit
    }

    // Erweiterung hinter der Markierung: Nextcloud setzt sie vor die LETZTE Endung, „Fundus.db-wal“ hat die Endung „.db-wal“.
    // Eigene Hilfsdateien (Fundus.db.vor-1.3, Fundus.db.vor-1.3.part, Fundus.lock.sb-…) passen auf kein Muster: alle sind auf
    // „Fundus“ + Marke + genau diese Endungen verankert.
    private static let endung = #"\.(db|db-wal|db-shm|db-journal|lock)"#
    private static let datum = #"\d{4}-\d{2}-\d{2}"#

    // Reihenfolge = Priorität (erstes passendes Muster gewinnt).
    private static let muster: [(dienst: String, sicherheit: Sicherheit, regex: NSRegularExpression)] = [
        // Nextcloud-Client 33.0.2: Strings " (conflicted copy " + "yyyy-MM-dd hhmmss" im Programm; Marker in keiner der 128 Übersetzungen ⇒ nicht lokalisiert.
        // Optionaler Benutzername zwischen „copy “ und Datum: aus dem Quellcode des Clients bekannt, im Binary nicht einzeln belegt.
        ("Nextcloud", .belegt, rx(#"^Fundus \(conflicted copy (?:[^()]+ )?\#(datum) \d{6}\)\#(endung)$"#)),
        // Ältere ownCloud/Nextcloud-Clients (der Client erkennt „_conflict-“ weiterhin, String im Programm belegt; Datumsformat yyyyMMdd-hhmmss belegt).
        ("Nextcloud (alt)", .belegt, rx(#"^Fundus_conflict-\d{8}-\d{6}\#(endung)$"#)),
        // Dropbox/Box: „(<Name>s conflicted copy YYYY-MM-DD)“ (englisch); deutsche Fassungen enthalten „Konflikt“ (Wortlaut nicht bekannt) → unsicher.
        ("Dropbox", .unsicher, rx(#"^Fundus \([^()]*(?:conflicted copy|Konflikt)[^()]*\)\#(endung)$"#)),
        // Seafile: „name (SFConflict <Konto> YYYY-MM-DD-hh-mm-ss).ext“ (Dokumentation).
        ("Seafile", .unsicher, rx(#"^Fundus \(SFConflict [^()]*\)\#(endung)$"#)),
        // Syncthing: „<name>.sync-conflict-YYYYMMDD-HHMMSS-<GerätekürzelID>.<endung>“ (Syncthing-Dokumentation).
        ("Syncthing", .unsicher, rx(#"^Fundus\.sync-conflict-\d{8}-\d{6}-[A-Z0-9]{7}\#(endung)$"#)),
        // iCloud Drive: „Name 2.ext“ (Erfahrung; echte Dokument-Konflikte laufen über NSFileVersion, nicht über Dateinamen).
        ("iCloud Drive", .unsicher, rx(#"^Fundus \d{1,3}\#(endung)$"#)),
        // Windows/Cloud-Dienste hängen gern „(1)“ an.
        ("Cloud-Dienst (Duplikat)", .unsicher, rx(#"^Fundus \(\d{1,3}\)\#(endung)$"#)),
        // OneDrive: „Name-<COMPUTERNAME>.ext“ (Microsoft-Dokumentation) – Fehlalarme möglich (z. B. „Fundus-Backup.db“).
        ("OneDrive", .unsicher, rx(#"^Fundus-[^.\s/][^./]*\#(endung)$"#)),
    ]

    private static func rx(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s) }

    static func finde(in namen: [String]) -> [Treffer] {
        namen.compactMap { n -> Treffer? in
            let r = NSRange(n.startIndex..., in: n)
            for m in muster where m.regex.firstMatch(in: n, range: r) != nil {
                return Treffer(name: n, dienst: m.dienst, art: art(n), sicherheit: m.sicherheit)
            }
            return nil
        }.sorted { $0.name < $1.name }
    }

    /// Liest nur die Namen im Sammlungsordner (Dateizugriff: abseits des Main-Threads aufrufen).
    static func finde(in ordner: URL) -> [Treffer] {
        finde(in: (try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? [])
    }

    private static func art(_ n: String) -> Art {
        if n.hasSuffix("-wal") { return .wal }
        if n.hasSuffix("-shm") { return .shm }
        if n.hasSuffix("-journal") { return .journal }
        if n.hasSuffix(".lock") { return .sperre }
        return .datenbank
    }

    /// Text für Banner/Gesundheits-Panel.
    static func warntext(_ t: [Treffer]) -> String? {
        guard !t.isEmpty else { return nil }
        let liste = t.map { "„\($0.name)“" }.joined(separator: ", ")
        let unsicher = t.allSatisfy { $0.sicherheit == .unsicher }
        var s: String
        if t.contains(where: { [.wal, .shm, .journal].contains($0.art) }) {
            s = "Im Ordner der Bibliothek liegen Konfliktkopien von Datenbank-Nebendateien (\(liste)). Das deutet darauf hin, dass die Bibliothek auf zwei Macs gleichzeitig geändert wurde. Beende FUNDUS auf allen Macs, warte, bis die Synchronisation durch ist, und prüfe die Bibliothek vor dem Weiterarbeiten."
        } else if t.contains(where: { $0.art == .datenbank }) {
            s = "Im Ordner der Bibliothek liegt eine Konfliktkopie der Datenbank (\(liste)). Sie entsteht, wenn die Bibliothek auf zwei Macs gleichzeitig oder vor Ende der Synchronisation geändert wurde. FUNDUS führt Bibliotheken nicht zusammen: Entscheide, welche Version gelten soll, und sichere die andere, bevor du sie löschst."
        } else {
            s = "Im Ordner der Bibliothek liegt eine Konfliktkopie der Sperrdatei (\(liste)). Die Bibliothek war vermutlich auf zwei Macs gleichzeitig geöffnet."
        }
        if unsicher { s += " (Erkennung nur anhand des Dateinamens – möglicherweise ein Fehlalarm.)" }
        return s
    }
}
