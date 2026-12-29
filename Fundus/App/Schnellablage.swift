import AppKit
import SwiftUI
import Carbon.HIToolbox

/// Schnellablage (Opt-in, zunächst AUS): ⌃⌥⌘F legt die in Mail markierten Nachrichten oder die offene Seite aus Safari bzw. Chrome auf die
/// aktuelle Leinwand. macOS fragt beim ersten Mal je Programm um Erlaubnis („Automation“). Gelesen werden nur Adresse und Titel.
@MainActor enum Schnellablage {
    static let schluessel = "schnellablage"
    // shortcut: feste Tastenkombination; über `Tastenkuerzel` wählbar machen, sobald sie mit etwas anderem kollidiert.
    static let anzeige = "⌃⌥⌘F"

    enum Quelle: String {
        case mail = "com.apple.mail", safari = "com.apple.Safari", chrome = "com.google.Chrome"

        /// Ergebnis je Fund zwei Zeilen: Kennung bzw. Adresse, dann Betreff bzw. Seitentitel.
        var skript: String {
            switch self {
            case .mail: return """
                tell application id "com.apple.mail"
                    set zeilen to {}
                    set auswahl to (get selection)
                    repeat with i from 1 to (count of auswahl)
                        if i > 20 then exit repeat
                        set m to item i of auswahl
                        set end of zeilen to (message id of m) & linefeed & (subject of m)
                    end repeat
                end tell
                set AppleScript's text item delimiters to linefeed
                return zeilen as text
                """
            case .safari: return """
                tell application id "com.apple.Safari" to return (URL of current tab of front window) & linefeed & (name of current tab of front window)
                """
            case .chrome: return """
                tell application id "com.google.Chrome" to return (URL of active tab of front window) & linefeed & (title of active tab of front window)
                """
            }
        }
    }

    /// Dieselbe Form wie beim Ziehen aus Mail: `message:%3C…%3E`.
    nonisolated static func mailAdresse(_ messageID: String) -> String? {
        let id = messageID.trimmingCharacters(in: CharacterSet(charactersIn: "<> \n\t"))
        guard !id.isEmpty, let k = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return "message:%3C\(k)%3E"
    }

    /// Ausgabe des Skripts → Funde. Bei Webseiten nur http/https (leere Tabs und interne Seiten fallen weg).
    nonisolated static func funde(_ ausgabe: String, aus quelle: Quelle) -> [(adresse: String, titel: String)] {
        var zeilen = ausgabe.components(separatedBy: "\n")
        if zeilen.last == "" { zeilen.removeLast() }   // osascript hängt einen Umbruch an
        return stride(from: 0, to: zeilen.count, by: 2).compactMap { i in
            let titel = (i + 1 < zeilen.count ? zeilen[i + 1] : "").trimmingCharacters(in: .whitespacesAndNewlines)
            let roh = zeilen[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if quelle == .mail { return mailAdresse(roh).map { ($0, titel.isEmpty ? "E-Mail" : titel) } }
            guard let u = URL(string: roh), u.scheme == "http" || u.scheme == "https", u.host != nil else { return nil }
            return (roh, titel.isEmpty ? (u.host ?? roh) : titel)
        }
    }

    // MARK: Tastenkombination

    private static var taste: EventHotKeyRef?
    private static var behandlerDa = false
    private static var laeuft = false

    /// Meldet die Kombination passend zum Schalter an oder ab (beim Start und bei jedem Umschalten).
    static func gleiche() {
        if !UserDefaults.standard.bool(forKey: schluessel) {
            if let t = taste { UnregisterEventHotKey(t); taste = nil }
            return
        }
        guard taste == nil else { return }
        if !behandlerDa {
            var art = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                Task { @MainActor in await Schnellablage.loese() }
                return noErr
            }, 1, &art, nil, nil)
            behandlerDa = true
        }
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_F), UInt32(controlKey | optionKey | cmdKey),
                                         EventHotKeyID(signature: 0x46554E44, id: 1), GetApplicationEventTarget(), 0, &taste)
        if status != noErr { Kurzhinweis.zeige("\(anzeige) lässt sich nicht belegen.") }
    }

    private static func loese() async {
        guard !laeuft else { return }   // ein zweiter Tastendruck, während die Erlaubnisfrage offen ist
        laeuft = true
        defer { laeuft = false }
        guard let quelle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier.flatMap({ Quelle(rawValue: $0) }) else {
            return Kurzhinweis.zeige("Die Schnellablage kennt nur Mail, Safari und Chrome.")
        }
        let (ok, ausgabe, fehler) = await Task.detached { fuehreAus(quelle.skript) }.value
        guard ok else {
            return Kurzhinweis.zeige(fehler.contains("-1743")
                ? "macOS erlaubt das noch nicht: Systemeinstellungen → Datenschutz & Sicherheit → Automation → FUNDUS."
                : "Das Ablegen hat nicht geklappt.")
        }
        let gefunden = funde(ausgabe, aus: quelle)
        guard !gefunden.isEmpty else {
            return Kurzhinweis.zeige(quelle == .mail ? "In Mail ist keine Nachricht markiert." : "Keine Webseite geöffnet.")
        }
        guard let app = AppModell.shared else { return }
        Kurzhinweis.zeige(app.legeSchnellAb(gefunden))
    }

    /// Wartet lange genug, dass man die Erlaubnisfrage von macOS in Ruhe beantworten kann.
    private nonisolated static func fuehreAus(_ skript: String) -> (Bool, String, String) {
        let p = Process(), aus = Pipe(), fehler = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", skript]
        p.standardOutput = aus
        p.standardError = fehler
        let ok = Prozesslauf.fuehre(p, frist: 120)
        guard !p.isRunning else { return (false, "", "") }
        func lies(_ r: Pipe) -> String { String(decoding: r.fileHandleForReading.availableData, as: UTF8.self) }
        return (ok, lies(aus), lies(fehler))
    }
}

extension AppModell {
    /// Legt die Funde auf die aktuelle Leinwand (Blickmitte, gestapelt) und sagt, was passiert ist.
    func legeSchnellAb(_ funde: [(adresse: String, titel: String)]) -> String {
        guard bereit, praesentation == nil else { return "FUNDUS kann gerade nichts ablegen." }
        verlasseKanban()
        var p = CGPoint(x: (leinwandGroesse.width / 2 - schwenk.width) / zoom, y: (leinwandGroesse.height / 2 - schwenk.height) / zoom)
        for f in funde {
            while eintraege.contains(where: { abs($0.x - p.x) < 10 && abs($0.y - p.y) < 10 }) { p.x += 26; p.y += 26 }
            legeWeblinkAb(f.adresse, an: p, titel: f.titel)
            p.x += 26; p.y += 26
        }
        let leinwand = boards.first { $0.id == aktivBoard }?.name ?? "Leinwand"
        return funde.count == 1 ? "„\(funde[0].titel)“ liegt auf „\(leinwand)“." : "\(funde.count) Funde liegen auf „\(leinwand)“."
    }
}

/// Kleine Einblendung oben am Bildschirm, ohne FUNDUS nach vorn zu holen.
@MainActor enum Kurzhinweis {
    private static var fenster: NSPanel?

    static func zeige(_ text: String) {
        fenster?.close()
        let inhalt = NSHostingView(rootView: Text(text).font(Design.font(14, .medium)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).frame(width: 360).padding(.horizontal, 18).padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Design.schlicht ? 0 : 12)))
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.contentView = inhalt
        let g = inhalt.fittingSize
        if let s = NSScreen.main?.visibleFrame {
            p.setFrame(NSRect(x: s.midX - g.width / 2, y: s.maxY - g.height - 24, width: g.width, height: g.height), display: true)
        }
        p.orderFrontRegardless()
        fenster = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak p] in p?.close() }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

/// Einstellungsgruppe „Schnellablage“.
struct SchnellablageAbschnitt: View {
    @AppStorage(Schnellablage.schluessel) private var an = false

    var body: some View {
        EinstellungsAbschnitt(titel: "Schnellablage", symbol: "tray.and.arrow.down",
                              fuss: "Zunächst ausgeschaltet. FUNDUS liest dabei nur Adresse und Titel; macOS fragt beim ersten Mal je Programm um Erlaubnis.") {
            EinstellungsZeile(titel: "Mit \(Schnellablage.anzeige) ablegen",
                              detail: "Die in Mail markierte Nachricht oder die offene Seite in Safari bzw. Chrome landet auf der aktuellen Leinwand. "
                                    + "FUNDUS muss dafür laufen.") {
                Toggle("Schnellablage", isOn: $an).labelsHidden().toggleStyle(.switch)
            }
        }
        .onChange(of: an) { _, _ in Schnellablage.gleiche() }
    }
}
