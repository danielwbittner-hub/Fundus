import Foundation
import Darwin
import CryptoKit

// Sperrdatei „Fundus.lock“: Hinweis „Sammlung ist gerade auf einem anderen Mac geöffnet“.
// Sie ist ein HINWEIS, kein Mutex: Sync-Latenz und gleichzeitiges Öffnen lassen sich damit nicht verhindern.
// Regel: Die Sperrdatei darf nie zu Datenverlust führen – Fehler hier sind nur Warnungen, Fundus.db wird nie angefasst.
// Reine Entscheidungslogik (`bewerte`, `herzschlagAktion`, `darfEntfernen`, Texte) plus dünne Systemabfragen und der Wächter
// (Timer, atomares Schreiben). Alles injizierbar (`Umgebung`). Doku: Werkzeuge/logik/p2-sync.md
enum Sperrdatei {
    static let dateiname = "Fundus.lock"
    static let herzschlagIntervall: TimeInterval = 20
    static let veraltetNach: TimeInterval = 90
    /// Ein Prozess, der erst NACH dem letzten Herzschlag gestartet wurde, hat die Sperre nicht geschrieben (PID-Wiederverwendung).
    static let startToleranz: TimeInterval = 5

    /// Inhalt von „Fundus.lock“ (JSON), liegt neben Fundus.db im Sammlungsordner: wer hat die Sammlung geöffnet, seit wann, letztes Lebenszeichen.
    struct Inhalt: Codable, Equatable {
        var sitzung: String     // UUID dieser App-Sitzung
        var host: String        // Computername, nur zur Anzeige (Namen können doppelt vorkommen!)
        var geraet: String?     // Kennung des Macs (Hash der Hardware-UUID, `geraetekennung()`): entscheidet „gleicher Mac?“; fehlt → Vergleich über host
        var benutzer: String    // bleibt aus Formatgründen im JSON, wird aber leer geschrieben: kein Kontoname in einem Sync-Ordner, den andere sehen
        var pid: Int32
        var appVersion: String
        var start: Date
        var herzschlag: Date
    }

    enum ProzessStatus: Equatable { case tot; case lebt(start: Date?) }

    enum Befund: Equatable {
        case frei                       // keine Sperrdatei
        case unlesbar                   // Datei da, aber kein gültiges JSON (halb synchronisiert, defekt) → wie frei, nur melden
        case eigene                     // diese Sitzung (oder dieser Prozess)
        case eigenerAbsturz(Inhalt)     // gleicher Mac, Prozess existiert nicht mehr → still übernehmen
        case andererProzess(Inhalt)     // gleicher Mac, Prozess lebt, andere Sitzung (2. Instanz, Dev-Build) → fragen
        case fremdFrisch(Inhalt)        // anderer Mac, Herzschlag jünger als 90 s (oder in der Zukunft) → fragen
        case fremdVeraltet(Inhalt)      // anderer Mac, Herzschlag ≥ 90 s alt → übernehmen, Hinweis „nicht sauber beendet“
    }

    enum Aktion: Equatable { case schreiben; case warnen(Inhalt) }

    /// Alles, was Entscheidungen von außen brauchen – injizierbar, damit die Logik ohne System testbar bleibt.
    /// Standard: jeder Wächter (= jede geöffnete Sammlung) bekommt eine eigene Sitzungs-ID; nur Tests ersetzen Felder.
    struct Umgebung {
        var sitzung = UUID().uuidString
        var host = Sperrdatei.computername()
        var geraet: String? = Sperrdatei.geraetekennung()
        var pid = getpid()
        var appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        var jetzt: () -> Date = { Date() }
        var prozess: (Int32) -> ProzessStatus = Sperrdatei.prozessStatus
    }

    // MARK: Reine Logik

    static func bewerte(_ daten: Data?, _ u: Umgebung) -> Befund {
        guard let daten else { return .frei }
        guard let s = dekodiere(daten) else { return .unlesbar }
        if s.sitzung == u.sitzung { return .eigene }
        // „Gleicher Mac“ nie über den Namen allein: nur wenn beide Seiten keine Geräte-ID haben, zählt der Name.
        let gleicherMac = (s.geraet != nil && u.geraet != nil) ? s.geraet == u.geraet : s.host == u.host
        if gleicherMac {
            if s.pid == u.pid { return .eigene }              // derselbe Prozess (Sammlung neu geöffnet)
            switch u.prozess(s.pid) {
            case .tot: return .eigenerAbsturz(s)
            case .lebt(let start):
                if let start, start > s.herzschlag.addingTimeInterval(startToleranz) { return .eigenerAbsturz(s) }
                return .andererProzess(s)
            }
        }
        // Alter < 0 (Herzschlag liegt in der Zukunft, Uhr des anderen Macs geht vor) zählt als frisch.
        return u.jetzt().timeIntervalSince(s.herzschlag) < veraltetNach ? .fremdFrisch(s) : .fremdVeraltet(s)
    }

    /// Beim Herzschlag nie eine fremde, lebende Sperre überschreiben – nur warnen.
    static func herzschlagAktion(_ b: Befund) -> Aktion {
        switch b {
        case .frei, .unlesbar, .eigene, .eigenerAbsturz, .fremdVeraltet: return .schreiben
        case .andererProzess(let s), .fremdFrisch(let s): return .warnen(s)
        }
    }

    /// Beim Beenden die Datei nur löschen, wenn sie noch unsere ist.
    static func darfEntfernen(_ b: Befund) -> Bool { b == .eigene }

    static func neu(_ u: Umgebung, start: Date) -> Inhalt {
        Inhalt(sitzung: u.sitzung, host: u.host, geraet: u.geraet, benutzer: "", pid: u.pid,
               appVersion: u.appVersion, start: start, herzschlag: u.jetzt())
    }

    static func kodiere(_ s: Inhalt) -> Data {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys, .prettyPrinted]
        return (try? e.encode(s)) ?? Data()
    }

    static func dekodiere(_ d: Data) -> Inhalt? {
        let j = JSONDecoder(); j.dateDecodingStrategy = .iso8601
        return try? j.decode(Inhalt.self, from: d)
    }

    /// Mehr als das liest FUNDUS nie aus einer Sperrdatei (eine echte hat unter 1 KB): Der Herzschlag liest sie alle 20 Sekunden aus einem
    /// Ordner, in den auch andere schreiben dürfen; eine riesige Datei dieses Namens würde sonst ganz in den Speicher geladen.
    static let maxBytes = 64 * 1024

    /// Der Inhalt der Datei, höchstens `maxBytes`; eine größere Datei liefert leere Daten (= unlesbar), eine nicht lesbare nil.
    static func lies(_ url: URL) -> Data? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let d = try? h.read(upToCount: maxBytes + 1) else { return nil }
        return d.count <= maxBytes ? d : Data()
    }

    // MARK: Texte als Daten (Oberflächenbegriff ist „Bibliothek“)

    /// Eine Erklärung für Einstellungen/Hilfe: was die Sperrdatei kann und was nicht.
    static let erklaerung = "Die Sperrdatei ist ein Hinweis, keine echte Sperre: Solange die Synchronisation sie noch nicht geliefert hat (oder wenn ein Mac schläft), "
        + "lässt sich nicht verhindern, dass die Bibliothek auf zwei Macs gleichzeitig geöffnet wird. "
        + "FUNDUS legt dafür neben der Datenbank die Datei „\(dateiname)“ ab. Sie nennt den Mac, auf dem die Bibliothek geöffnet ist (Computername, "
        + "eine daraus abgeleitete Gerätekennung und FUNDUS-Version, aber keinen Kontonamen), und wird alle \(Int(herzschlagIntervall)) Sekunden aktualisiert. "
        + "Öffnest du dieselbe Bibliothek auf einem anderen Mac, fragt FUNDUS vorher nach. In einem Cloud-Ordner sehen auch die anderen Teilnehmer der Freigabe diese Angaben."

    private static let keinMutex = "Die Sperrdatei ist nur ein Hinweis, keine echte Sperre: Ist sie bei einem Mac noch nicht angekommen, lässt sich gleichzeitiges Öffnen nicht verhindern."

    /// „gerade eben“ / „vor 20 Sekunden“ / „vor 3 Minuten“ – deutsch, unabhängig von der Systemsprache.
    static func vorZeit(_ d: Date, jetzt: Date) -> String {
        if jetzt.timeIntervalSince(d) < 5 { return "gerade eben" }   // auch Zeitstempel in der Zukunft
        let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "de_DE"); f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: jetzt)
    }

    /// Dialog beim Öffnen – nur bei lebender fremder Sperre (`herzschlagAktion == .warnen`), sonst nil.
    static func frage(_ b: Befund, jetzt: Date) -> SyncSchutz.Frage? {
        switch b {
        case .fremdFrisch(let s):
            return SyncSchutz.Frage(
                titel: "Die Bibliothek ist gerade auf einem anderen Mac geöffnet",
                text: "„\(s.host)“ (FUNDUS \(s.appVersion)) hat sie \(vorZeit(s.herzschlag, jetzt: jetzt)) als geöffnet gemeldet. "
                    + "Ändern beide Macs gleichzeitig, entstehen Konfliktkopien oder Änderungen gehen verloren. "
                    + "„Trotzdem öffnen“ nur, wenn FUNDUS dort wirklich nicht mehr läuft. " + keinMutex)
        case .andererProzess(let s):
            return SyncSchutz.Frage(
                titel: "Die Bibliothek ist bereits in einem anderen FUNDUS geöffnet",
                text: "Auf diesem Mac läuft schon ein FUNDUS (Prozess \(s.pid), gestartet \(vorZeit(s.start, jetzt: jetzt))) mit dieser Bibliothek. "
                    + "Zwei gleichzeitig geöffnete Instanzen können sich gegenseitig blockieren. " + keinMutex)
        default: return nil
        }
    }

    /// Hinweis beim Öffnen, wenn die Sperre eines anderen Macs veraltet ist (nicht sauber beendet).
    static func veraltetText(_ s: Inhalt, jetzt: Date) -> String {
        "Zuletzt \(vorZeit(s.herzschlag, jetzt: jetzt)) geöffnet, auf „\(s.host)“, und dort nicht sauber beendet. "
            + "Warten dort noch Änderungen auf die Synchronisation, können Konfliktkopien entstehen."
    }

    /// Warnung, wenn WÄHREND der Sitzung eine fremde lebende Sperre auftaucht (anderer Mac hat „Trotzdem öffnen“ gewählt).
    static func fremdeSperreText(_ s: Inhalt, jetzt: Date) -> String {
        "„\(s.host)“ hat diese Bibliothek ebenfalls geöffnet (\(vorZeit(s.herzschlag, jetzt: jetzt))). Beide Macs ändern jetzt dieselbe Bibliothek. "
            + "Beende FUNDUS auf einem der beiden Macs, bevor du weiterarbeitest."
    }

    // MARK: Systemabfragen (dünn)

    /// kill(pid, 0) sendet kein Signal. EPERM = Prozess existiert (anderer Benutzer). pid ≤ 1 ist nie Fundus
    /// (0/−1 würden Prozessgruppen meinen). Der Startzeitpunkt entlarvt wiederverwendete PIDs.
    static func prozessStatus(_ pid: Int32) -> ProzessStatus {
        guard pid > 1 else { return .tot }
        if kill(pid, 0) != 0 && errno != EPERM { return .tot }
        var info = kinfo_proc(); var groesse = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &groesse, nil, 0) == 0, groesse > 0, info.kp_proc.p_pid == pid else { return .lebt(start: nil) }
        let tv = info.kp_proc.p_un.__p_starttime
        return .lebt(start: Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1e6))
    }

    /// Stabile Kennung dieses Macs: Hash der Hardware-UUID (0,1 ms, kein DNS). Die rohe UUID gehört nicht in einen geteilten Ordner.
    static func geraetekennung() -> String? {
        var u: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var warte = timespec(tv_sec: 1, tv_nsec: 0)
        guard gethostuuid(&u, &warte) == 0 else { return nil }
        let roh = withUnsafeBytes(of: &u) { Data($0) }
        return SHA256.hash(data: Data("de.dwbkd.fundus.sperrdatei|".utf8) + roh).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Anzeigename des Macs. Bewusst NICHT Host.current().name / ProcessInfo.hostName (DNS-Abfrage, 7–14 ms gemessen).
    static func computername() -> String {
        if let n = Host.current().localizedName, !n.isEmpty { return n }
        var puffer = [UInt8](repeating: 0, count: 256)
        _ = puffer.withUnsafeMutableBytes { gethostname($0.baseAddress!.assumingMemoryBound(to: CChar.self), 255) }
        return String(decoding: puffer.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// Dünne Hülle um Datei und Timer. Wirft nie: Fehler landen in `fehler` (Warnung), die Sammlung bleibt unberührt.
/// shortcut: @unchecked Sendable – `timer` wird nur vom aufrufenden (Main-)Thread berührt, alles andere läuft über `queue`.
final class SperrdateiWaechter: @unchecked Sendable {
    let url: URL
    private let u: Sperrdatei.Umgebung
    private let queue = DispatchQueue(label: "de.dwbkd.fundus.sperrdatei", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var start: Date?
    private let fehlerSchloss = NSLock()
    private var _fehler: String?
    private var gemeldet: String?
    private var beiFremderSperre: ((Sperrdatei.Inhalt) -> Void)?

    /// Letzter Schreib-/Entfernen-Fehler (nil = alles gut). Eigenes Schloss: blockiert nie hinter einem langsamen Dateizugriff der Queue.
    var fehler: String? { fehlerSchloss.lock(); defer { fehlerSchloss.unlock() }; return _fehler }
    private func setzeFehler(_ f: String?) { fehlerSchloss.lock(); _fehler = f; fehlerSchloss.unlock() }

    init(ordner: URL, umgebung: Sperrdatei.Umgebung = Sperrdatei.Umgebung()) {
        url = ordner.appendingPathComponent(Sperrdatei.dateiname)
        u = umgebung
    }

    /// Lesen + Bewerten, ohne etwas zu schreiben (für die Entscheidung vor dem Öffnen). Dateizugriff: abseits des Main-Threads aufrufen.
    func pruefe() -> Sperrdatei.Befund { queue.sync { befund() } }

    /// Eigene Sperre schreiben und den Herzschlag starten (nach erfolgreichem Öffnen). „Trotzdem öffnen“ ersetzt eine fremde Sperre
    /// bewusst: Der andere Mac findet beim nächsten Herzschlag eine fremde lebende Sperre und warnt.
    /// `beiFremderSperre` läuft im Hintergrund, wenn der Herzschlag eine fremde lebende Sperre findet (einmal je Fremdsitzung);
    /// die Oberfläche muss selbst auf den Main-Thread wechseln. Alle Methoden vom Main-Thread aus aufrufen.
    func uebernehme(intervall: TimeInterval = Sperrdatei.herzschlagIntervall, beiFremderSperre: ((Sperrdatei.Inhalt) -> Void)? = nil) {
        timer?.cancel()
        queue.sync { start = u.jetzt(); gemeldet = nil; self.beiFremderSperre = beiFremderSperre; schreibe() }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + intervall, repeating: intervall, leeway: .seconds(1))
        t.setEventHandler { [weak self] in self?.schlageIntern() }
        t.resume()
        timer = t
    }

    /// Ein Herzschlag-Schritt (auch nach dem Aufwachen aus dem Ruhezustand aufrufen).
    func schlage() { queue.sync { schlageIntern() } }

    /// Löscht die Sperrdatei, aber nur wenn sie noch unsere ist (≈ 1 ms, synchron – auch im Beenden-Pfad).
    /// Danach schreibt der Wächter nichts mehr (bis zum nächsten `uebernehme`): Ein verspäteter Herzschlag, etwa der Aufwachen-Task,
    /// würde sonst die gelöschte Sperre (Befund `frei`) neu anlegen und dem anderen Mac 90 s lang eine offene Sammlung vortäuschen.
    func beende() {
        timer?.cancel(); timer = nil
        queue.sync {
            defer { start = nil }
            guard start != nil, Sperrdatei.darfEntfernen(befund()) else { return }
            do { try FileManager.default.removeItem(at: url) } catch { setzeFehler("Sperrdatei ließ sich nicht entfernen: \(error.localizedDescription)") }
        }
    }

    // MARK: intern (immer auf `queue`)

    private func befund() -> Sperrdatei.Befund {
        let daten: Data? = FileManager.default.fileExists(atPath: url.path) ? (Sperrdatei.lies(url) ?? Data()) : nil
        return Sperrdatei.bewerte(daten, u)
    }

    private func schlageIntern() {
        guard start != nil else { return }
        switch Sperrdatei.herzschlagAktion(befund()) {
        case .schreiben: schreibe()
        case .warnen(let s):
            if gemeldet != s.sitzung { gemeldet = s.sitzung; beiFremderSperre?(s) }
        }
    }

    private func schreibe() {
        guard let start else { return }
        do { try Sperrdatei.kodiere(Sperrdatei.neu(u, start: start)).write(to: url, options: .atomic); setzeFehler(nil) }
        catch { setzeFehler("Sperrdatei ließ sich nicht schreiben: \(error.localizedDescription)") }
    }
}
