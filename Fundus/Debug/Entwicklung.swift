#if DEBUG
import AppKit
import Foundation
import SwiftUI

/// Test- und Screenshot-Werkbank (nur Debug-Builds). Doku: Werkzeuge/LIESMICH.md.
/// Startargumente (`-Name Wert`) liest UserDefaults aus der Argument-Domain.
/// Ablauf: AppModell.starteFallsMoeglich → vorStart → oeffne (→ startBoard) → nachStart.
@MainActor
enum Entwicklung {
    private static let d = UserDefaults.standard

    /// Läuft ein Szenario (irgendein -Fundus…-Argument)? Nur dann greifen Szenario-Haken und Argumentprüfung.
    static let aktiv = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-Fundus") }

    /// Die Dev-Variante (Bundle-ID de.dwbkd.fundus.dev…, auch die Strang-Varianten) steht immer unter dem Wächter – auch ohne
    /// Argumente und auch mit einem in ihren Einstellungen gespeicherten `dbOrt`. Ein normaler Xcode-Debug-Lauf bleibt frei.
    static let istDevVariante = Bundle.main.bundleIdentifier?.hasPrefix("de.dwbkd.fundus.dev") == true

    nonisolated static func logge(_ text: String) {
        FileHandle.standardError.write(Data("[Entwicklung] \(text)\n".utf8))
    }

    /// Ein Szenario hat nicht gegriffen (Tippfehler, nichts gefunden, Zeitüberschreitung …). `dev-run.sh` gibt jede so
    /// gemeldete Zeile aus und endet mit Exit 9 – das Präfix „WARNUNG: “ ist der Vertrag mit dem Skript.
    nonisolated static func warne(_ text: String) { logge("WARNUNG: " + text) }

    /// Alle `-Fundus…`-Schlüssel, die diese Werkbank kennt. Ein neues Szenario-Argument gehört HIER hinein, sonst meldet
    /// jeder Lauf damit „Unbekanntes Argument“ (so fallen Tippfehler auf). Werte prüft jeder Schlüssel selbst und meldet
    /// Fehler mit `warne` – nie stillschweigend ignorieren.
    private static let bekannt: Set<String> = [
        "FundusDemo", "FundusBereit", "FundusBeenden", "FundusFenster", "FundusSelbsttest",   // setzt dev-run.sh selbst
        "FundusBoard", "FundusAuswahl", "FundusSuche", "FundusZoom", "FundusEinpassen", "FundusSheet", "FundusEinstellungen",
        "FundusOhneGlas", "FundusRaster", "FundusKatalog", "FundusGestaltung",
        "FundusSeitenleiste", "FundusMarkierung", "FundusVerbinden", "FundusMeldung", "FundusSymbolfilter", "FundusFilter", "FundusReiter",
        "FundusHover", "FundusOnboarding", "FundusFoto", "FundusLangeNotiz",
        "FundusSammlung", "FundusSammlungEditor", "FundusHervorheben", "FundusAktivitaet", "FundusVersionenAuswahl",   // EntwicklungSammlungen.swift
        "FundusSemantik",   // EntwicklungSemantik.swift
        "FundusVorschlaege",   // EntwicklungVorschlaege.swift
        "FundusPraesentation", "FundusPraesentationZustand", "FundusPraesentationVollbild",   // EntwicklungPraesentation.swift
        "FundusHTMLExport", "FundusHTMLExportOptionen", "FundusHTMLExportPanel", "FundusHTMLExportZustand",   // EntwicklungHTMLExport.swift
        "FundusSperrdatei", "FundusSperrAntwort", "FundusKonfliktkopie", "FundusVorab",   // EntwicklungSync.swift
        "FundusSpotlight",   // EntwicklungSpotlight.swift
        "FundusViele", "FundusWache", "FundusStress",   // EntwicklungLast.swift
        "FundusKanban",   // EntwicklungKanban.swift
    ]

    // MARK: Vor dem Öffnen der Bibliothek

    static func vorStart(_ app: AppModell) async {
        guard aktiv || istDevVariante else { return }
        pruefeOrt(app.dbOrt)
        pruefeDatei("FundusSelbsttest", endung: ".json")
        pruefeDatei("FundusBereit", endung: ".bereit")
        pruefeDatei("FundusFoto", endung: ".png")
        pruefeDatei("FundusWache", endung: ".log")
        pruefeHTMLExportZiel()
        URLProtocol.registerClass(OfflineProtokoll.self)   // das Netz bleibt in Tests immer gesperrt
        guard aktiv else { return }   // Dev-App ohne Szenario-Argumente: nur die Wächter
        pruefeSchluessel()
        setzeRaster()
        setzeSeitenleiste()
        setzeSemantik()
        setzeVorschlaege()
        if let sek = d.string(forKey: "FundusBeenden").flatMap(Double.init) { beendeNach(sek) }
        ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                              reason: "FUNDUS Testlauf")
        await setzeFenster()
        if schalter("FundusOnboarding") { zeigeOnboarding(app); return }
        if d.bool(forKey: "FundusDemo"), let ort = app.dbOrt {
            do { try await DemoBibliothek.erzeugeFallsNoetig(in: ort) }
            catch DemoBibliothek.Fehler.fremdeBibliothek(let pfad) {
                logge("ABBRUCH: \(pfad) enthält schon eine Fundus.db ohne .fundus-demo – dort wird nie geschrieben.")
                exit(4)
            } catch {
                logge("ABBRUCH: Demo-Bibliothek ließ sich nicht erzeugen: \(error)")
                exit(1)
            }
        }
        await Last.fuelle(app)   // -FundusViele: vor dem Öffnen, in die frische Demo
        await vorbereiteSync(app)   // Sperrdatei, Konfliktkopie, Vorab-Sicherung: Dateien der Demo, bevor `oeffne` sie prüft
    }

    /// -FundusOhneGlas YES: Material statt Liquid Glass (macOS 26+), damit beide Pfade des `.paneel()`-Modifiers fotografierbar sind.
    /// Aus beliebigem Kontext lesbar (die Paneele fragen es beim ersten Zeichnen ab); ungültige Werte meldet `szenario` als Warnung.
    nonisolated static var ohneGlas: Bool { UserDefaults.standard.string(forKey: "FundusOhneGlas") == "YES" }

    /// -FundusRaster punkte|linien|aus: Rasterstil der Leinwand nur für diesen Lauf. Er geht in die Registrierungs-Domäne
    /// (flüchtig) – nichts wird in die Einstellungen der Dev-App geschrieben; ein dort gespeicherter Wert hätte Vorrang.
    private static func setzeRaster() {
        guard let wert = d.string(forKey: "FundusRaster") else { return }
        guard RasterStil(rawValue: wert) != nil else {
            warne("-FundusRaster „\(wert)“: erwartet \(RasterStil.allCases.map(\.rawValue).joined(separator: "|"))")
            return
        }
        UserDefaults.standard.register(defaults: ["rasterStil": wert])
    }

    /// -FundusSeitenleiste an|aus|bereiche|sammlungen|aktivitaet: Seitenleiste nur für diesen Lauf aus- oder eingeklappt bzw. offen
    /// mit dem Abschnitt. Wie `setzeRaster` über die Registrierungs-Domäne – gespeichert wird nichts (ein dort schon gespeicherter
    /// Wert hätte Vorrang). Die Sammlungs-Argumente (`-FundusSammlung` …) wählen ihren Abschnitt selbst, wenn dieses fehlt.
    private static func setzeSeitenleiste() {
        guard let wert = d.string(forKey: "FundusSeitenleiste") else {
            if let a = abschnittAusSammlungsArgumenten {
                UserDefaults.standard.register(defaults: ["seitenleisteOffen": true, "seitenleisteAbschnitt": a.rawValue])
            }
            return
        }
        if let a = SeitenleistenAbschnitt(rawValue: wert) {
            UserDefaults.standard.register(defaults: ["seitenleisteOffen": true, "seitenleisteAbschnitt": a.rawValue])
            return
        }
        guard wert == "an" || wert == "aus" else {
            warne("-FundusSeitenleiste „\(wert)“: erwartet an|aus|\(SeitenleistenAbschnitt.allCases.map(\.rawValue).joined(separator: "|"))"); return
        }
        UserDefaults.standard.register(defaults: ["seitenleisteOffen": wert == "an"])
    }

    /// Argumente, die neben `-FundusOnboarding` noch gelten (alles andere braucht eine geöffnete Bibliothek).
    private static let onboardingErlaubt: Set<String> = ["FundusOnboarding", "FundusDemo", "FundusBereit", "FundusBeenden", "FundusFenster",
                                                         "FundusOhneGlas", "FundusRaster", "FundusGestaltung"]

    /// -FundusOnboarding YES: zeigt die Begrüßung mit der Ordnerwahl statt der Bibliothek. Der Ort wird erst NACH der Prüfung des
    /// echten `-dbOrt` und nur im Speicher geleert (nie über `waehleOrt`, das in die Einstellungen schriebe); `starteFallsMoeglich`
    /// kehrt dann am `guard` zurück, öffnet nichts und legt keine Demo an. Weil dadurch weder `nachStart` noch `szenario` laufen,
    /// setzt diese Aufgabe das Bereit-Signal selbst.
    private static func zeigeOnboarding(_ app: AppModell) {
        app.dbOrt = nil
        for a in ProcessInfo.processInfo.arguments where a.hasPrefix("-Fundus") {
            let schluessel = String(a.dropFirst())
            if bekannt.contains(schluessel), !onboardingErlaubt.contains(schluessel) {
                warne("-\(schluessel) greift bei -FundusOnboarding nicht (die Bibliothek wird nicht geöffnet)")
            }
        }
        Task { @MainActor in
            await warte("Hauptfenster", 10) { hauptFenster() != nil }
            app.wendeErscheinungAn()
            await pause(1.0)   // Layout und Erscheinungsbild setzen lassen
            parkeZeiger()
            aktiviere()
            await pause(0.8)
            if let pfad = d.string(forKey: "FundusBereit") { FileManager.default.createFile(atPath: pfad, contents: Data()) }
        }
    }

    private static var katalogFenster: NSWindow?

    /// -FundusKatalog farben|komponenten: öffnet den Designsystem-Katalog (Fundus/Debug/DemoKatalog.swift) als zweites Fenster
    /// (`--fensternr 2`, kleiner als das Hauptfenster) – so lassen sich Tokens und Bausteine in Hell/Dunkel fotografieren.
    private static func oeffneKatalog(_ name: String) {
        guard let seite = KatalogSeite(rawValue: name) else {
            warne("-FundusKatalog „\(name)“: erwartet \(KatalogSeite.allCases.map(\.rawValue).joined(separator: "|"))"); return
        }
        let w = NSWindow(contentViewController: NSHostingController(rootView: DesignKatalog(seite: seite)))
        w.title = "Katalog – \(name)"
        w.isReleasedWhenClosed = false
        w.center()
        w.makeKeyAndOrderFront(nil)
        katalogFenster = w
    }

    /// Harte Sicherheitsregel: im Automatisierungsmodus nur in Test-Orten arbeiten – nie in der echten Bibliothek.
    private static func pruefeOrt(_ ort: URL?) {
        guard let ort else { abbruch("kein -dbOrt angegeben.") }
        guard erlaubt(ort.path) else { abbruch("\(ort.path) liegt nicht in einem erlaubten Testordner.") }
        if let name = symlinkIn(ort) { abbruch("\(name) in \(ort.path) ist ein Symlink (würde aus dem Testordner hinausführen).") }
    }

    /// Ergebnis- und Bereit-Datei (`-FundusSelbsttest`, `-FundusBereit`) schreibt die App selbst: gleiche Erlaubnisliste.
    private static func pruefeDatei(_ schluessel: String, endung: String) {
        guard let pfad = d.string(forKey: schluessel) else { return }
        guard istErlaubtesSchreibziel(pfad, endung: endung) else {
            abbruch("-\(schluessel) „\(pfad)“ ist kein erlaubtes Schreibziel (nur *\(endung) in einem Testordner, nie Fundus.db*).")
        }
    }

    /// Darf die App `pfad` selbst anlegen? Passende Endung, nie `Fundus.db*`, in einem Testordner und kein Symlink.
    static func istErlaubtesSchreibziel(_ pfad: String, endung: String) -> Bool {
        pfad.hasSuffix(endung) && !(pfad as NSString).lastPathComponent.hasPrefix("Fundus.db") && erlaubt(pfad) && !istSymlink(pfad)
    }

    /// Jedes `-Fundus…`-Argument muss in `bekannt` stehen (Tippfehler in Schlüsseln fallen sonst nie auf).
    private static func pruefeSchluessel() {
        for a in ProcessInfo.processInfo.arguments where a.hasPrefix("-Fundus") && !bekannt.contains(String(a.dropFirst())) {
            warne("Unbekanntes Argument „\(a)“ – Tippfehler? (Ein neues Szenario-Argument gehört in `Entwicklung.bekannt`, Fundus/Debug/Entwicklung.swift.) Bekannt: "
                + bekannt.sorted().map { "-" + $0 }.joined(separator: " "))
        }
    }

    private static func abbruch(_ grund: String) -> Never {
        logge("ABBRUCH: \(grund)")
        exit(5)
    }

    /// Wurzeln, unter denen die App im Testbetrieb schreiben darf. Ein anderer Cache-Ordner (`FUNDUS_DEV_CACHE`) zählt
    /// nur unterhalb von ~/Library/Caches – nie ein Nutzerordner (sonst wäre diese Sicherung nicht mehr unabhängig vom Skript).
    private static let erlaubteWurzeln: [String] = {
        var wurzeln = ["/private/tmp", "/private/var/folders", NSHomeDirectory() + "/Library/Caches/Fundus-Dev"]
        if let extra = ProcessInfo.processInfo.environment["FUNDUS_DEV_CACHE"].flatMap(echterPfad),
           let caches = echterPfad(NSHomeDirectory() + "/Library/Caches"), extra.hasPrefix(caches + "/") { wurzeln.append(extra) }
        return wurzeln.compactMap(echterPfad)
    }()

    /// Liegt `pfad` – auch wenn es ihn noch nicht gibt – unterhalb einer erlaubten Wurzel? Kein „..“ (wird nie aufgelöst);
    /// der vorhandene Teil wird per realpath aufgelöst (Symlinks!), der fehlende Rest unverändert angehängt.
    static func erlaubt(_ pfad: String) -> Bool {
        let teile = pfad.split(separator: "/").map(String.init)
        guard pfad.hasPrefix("/"), !teile.contains("..") else { return false }
        var vorhanden = teile, fehlend: [String] = []
        while !vorhanden.isEmpty, echterPfad("/" + vorhanden.joined(separator: "/")) == nil {
            fehlend.insert(vorhanden.removeLast(), at: 0)
        }
        guard let basis = echterPfad("/" + vorhanden.joined(separator: "/")) else { return false }
        let voll = ([basis] + fehlend).joined(separator: "/")
        return erlaubteWurzeln.contains { voll.hasPrefix($0 + "/") }
    }

    /// Erster Eintrag im Bibliotheksordner, der ein Symlink ist (nil = keiner). Die Reihenfolge zählt (Selbsttest).
    static func symlinkIn(_ ort: URL) -> String? {
        ["Fundus.db", "Fundus.db-wal", "Fundus.db-shm", ".fundus-demo", ".vorschau", ".erfasst", "Beispieldateien"]
            .first { istSymlink(ort.appendingPathComponent($0).path) }
    }

    private static func istSymlink(_ pfad: String) -> Bool {
        var st = stat()
        return lstat(pfad, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }

    nonisolated static func echterPfad(_ pfad: String) -> String? {
        guard let r = realpath(pfad, nil) else { return nil }
        defer { free(r) }
        return String(cString: r)
    }

    /// Notbremse: nach `sek` Sekunden harter Abbruch mit Exit 6 (kein 0 – ein Selbsttest darf so nie „bestehen"). Bewusst weder
    /// über die Haupt-Queue noch über `NSApp.terminate`: Aus einem Main-Queue-Block heraus käme die `.terminateLater`-Antwort
    /// der App nie an (ein verschachtelter Runloop leert die Haupt-Queue nicht) – der Prozess hinge für immer.
    private static func beendeNach(_ sek: Double) {
        DispatchQueue.global().asyncAfter(deadline: .now() + sek) {
            logge("Lebensdauer von \(sek) s abgelaufen – harter Abbruch (Exit 6).")
            _exit(6)
        }
    }

    // MARK: Fenster

    static func hauptFenster() -> NSWindow? {
        NSApp.windows.first { $0.title.contains("FUNDUS") && !$0.isSheet }
    }

    /// -FundusFenster BxH: Inhaltsgröße setzen, auf dem Hauptbildschirm zentrieren, nach vorn holen.
    static func setzeFenster() async {
        guard let wunsch = d.string(forKey: "FundusFenster") else { return }
        let teile = wunsch.lowercased().split(separator: "x").compactMap { Double($0) }
        guard teile.count == 2 else { warne("-FundusFenster erwartet BxH, nicht „\(wunsch)“"); return }
        await warte("Hauptfenster", 10) { hauptFenster() != nil }
        guard let w = hauptFenster() else { warne("Hauptfenster nicht gefunden"); return }
        w.setContentSize(NSSize(width: teile[0], height: teile[1]))
        // Hauptbildschirm = erster Eintrag (der Laptop-Schirm daneben ist kleiner und kann kippen).
        let vf = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let f = w.frame
        let y = f.height <= vf.height ? vf.midY - f.height / 2 : vf.maxY - f.height
        w.setFrameOrigin(NSPoint(x: vf.midX - f.width / 2, y: y))
        w.orderFrontRegardless()
    }

    /// Hover-Effekte hängen an der echten Mausposition (sonst sähe jede Aufnahme anders aus): liegt der Zeiger über dem
    /// Fenster, wird er in eine freie Bildschirmecke gesetzt.
    static func parkeZeiger() {
        guard let w = hauptFenster(), w.frame.contains(NSEvent.mouseLocation) else { return }
        let schirm = (w.screen ?? NSScreen.screens[0]).frame
        var ziel = NSPoint(x: schirm.minX + 4, y: schirm.minY + 4)
        if w.frame.contains(ziel) { ziel = NSPoint(x: schirm.maxX - 4, y: schirm.maxY - 4) }
        CGWarpMouseCursorPosition(CGPoint(x: ziel.x, y: NSScreen.screens[0].frame.height - ziel.y))
    }

    /// Aus dem Hintergrund gestartet bleibt die App inaktiv (graue Fensterknöpfe, graue Schalter);
    /// über Launch Services meldet sie sich wie bei einem Doppelklick als aktive App an.
    static func aktiviere() {
        let konfig = NSWorkspace.OpenConfiguration()
        konfig.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: konfig) { _, fehler in
            if let fehler { warne("Aktivieren fehlgeschlagen: \(fehler)") }
        }
    }

    // MARK: Nach dem Öffnen: Szenario, Bereit-Signal

    /// -FundusBoard n (1-basiert): Hook in AppModell.oeffne, damit das Board schon beim Laden gilt.
    static func startBoard(_ boards: [BoardInfo]) -> Int? {
        guard aktiv, let wert = d.string(forKey: "FundusBoard") else { return nil }
        guard let n = Int(wert), n >= 1, n <= boards.count else {
            warne("-FundusBoard „\(wert)“: erwartet eine ganze Zahl von 1 bis \(boards.count) (so viele Leinwände gibt es)")
            return nil
        }
        return boards[n - 1].id
    }

    static func nachStart(_ app: AppModell) {
        guard aktiv else { return }
        Task { @MainActor in await szenario(app) }
    }

    private static func szenario(_ app: AppModell) async {
        guard app.bereit else {
            logge("Bibliothek nicht geöffnet: \(app.fehler ?? "unbekannter Fehler")")
            exit(1)
        }
        await warte("Leinwandgröße", 10) { app.leinwandGroesse.width > 20 }
        await setzeFenster()
        await pause(1.5)   // Layout nach der Größenänderung setzen lassen
        app.wendeErscheinungAn()

        if let n = d.string(forKey: "FundusReiter") { await legeReiterAn(app, n) }
        if schalter("FundusLangeNotiz") { verlaengereNotizen(app) }
        if schalter("FundusEinpassen") { passeEin(app) }
        if let wert = d.string(forKey: "FundusZoom") { setzeZoom(app, wert) }
        if let name = d.string(forKey: "FundusAuswahl") { waehle(app, name) }
        if let name = d.string(forKey: "FundusMarkierung") { markiere(app, name) }
        if let name = d.string(forKey: "FundusHover") { erzwingeHover(app, name) }
        if let name = d.string(forKey: "FundusSymbolfilter") { app.symbolFilter = name }
        if let text = d.string(forKey: "FundusFilter") {
            app.suchtext = text
            await warte("Filter-Treffer", 5) { app.trefferIDs != nil }
        }
        if schalter("FundusVerbinden"), !app.verbindenModus { app.verbindungModusUmschalten() }
        await szenarioSammlungen(app)
        await szenarioSemantik(app)
        await szenarioVorschlaege(app)
        await szenarioSpotlight(app)
        if let w = d.string(forKey: "FundusKanban") { await szenarioKanban(app, w) }
        if let text = d.string(forKey: "FundusSuche") {
            app.oeffnePalette()
            app.paletteText = text
            // Eine Suche ohne Treffer ist erlaubt (so entsteht die Leerzustand-Aufnahme): kein Fehler, kostet aber die volle Wartezeit.
            let gefunden = await warte("Suchtreffer", 5, leise: true) { !app.paletteTreffer.isEmpty || !app.paletteBedeutung.isEmpty }
            if !gefunden { logge("Suche „\(text)“: keine Treffer (nach 5 s) – die Aufnahme zeigt den Leerzustand.") }
            if semantikAn, app.paletteBedeutung.isEmpty { warne("-FundusSemantik YES: „\(text)“ liefert nichts unter „Ähnliche Bedeutung“") }
        }
        switch d.string(forKey: "FundusSheet") {
        case "hilfe": app.zeigeHilfe = true
        case "neu": app.zeigeNeu = true   // „Neu in FUNDUS 1.5“, ohne den Merker der Einstellungen zu berühren
        case "gesundheit":
            app.gesundheit = nil
            app.zeigeGesundheit = true
            await warte("Gesundheits-Check", 10) { app.gesundheit?.linksGeprueft == true }
        case "kuerzel": app.zeigeKuerzel = true
        case "haftung": app.zeigeHaftung = true
        case "link": app.starteLinkEingabe()
        case "reparatur": app.reparaturMeldung = nil; app.zeigeReparatur = true
        case "sync": app.zeigeSyncDetails = true
        case "leinwandloeschen":   // die Rückfrage vor „Leinwand löschen“, für die zuletzt angelegte Leinwand
            if let id = app.boards.last?.id { app.frageLeinwandLoeschen(id) }
            if app.leinwandLoeschKandidat == nil { warne("-FundusSheet leinwandloeschen: keine zweite Leinwand zum Löschen") }
        case nil: break
        case let andere?: warne("Unbekanntes -FundusSheet „\(andere)“ (hilfe|neu|gesundheit|kuerzel|haftung|link|reparatur|sync|leinwandloeschen)")
        }
        if einstellungenGewuenscht() { app.einstellungenZiel = einstellungenSprung; oeffneEinstellungen() }   // derselbe Weg wie „Neu in FUNDUS 1.5“
        _ = schalter("FundusOhneGlas")   // meldet ungültige Werte; gelesen wird sie über `ohneGlas`
        if let name = d.string(forKey: "FundusKatalog") { oeffneKatalog(name) }

        await warteAufIndizierung(app)
        parkeZeiger()
        aktiviere()
        await szenarioHTMLExport(app)   // nach der Indizierung: der Export liest die Karten der Demo
        await szenarioPraesentation(app)   // nach der Indizierung: die Meldung „Lege Bereiche an …“ (2,8 s) soll auf dem Foto stehen
        // Der Toast verschwindet nach 2,8 s von selbst – darum erst jetzt setzen (Aufnahme: --warte 1 genügt).
        if let text = d.string(forKey: "FundusMeldung") { app.exportMeldung = text }
        await pause(0.6)   // SwiftUI nach den Zustandsänderungen zeichnen lassen
        if let pfad = d.string(forKey: "FundusFoto") { DemoFoto.schreibe(nach: pfad) }
        if let pfad = d.string(forKey: "FundusBereit") { FileManager.default.createFile(atPath: pfad, contents: Data()) }
        if let pfad = d.string(forKey: "FundusSelbsttest") { await Selbsttests.laufe(app, ergebnis: pfad) }
        await Last.stress(app)   // -FundusStress: beendet den Lauf selbst
    }

    /// Zu welcher Gruppe das Einstellungsfenster beim Öffnen scrollt (`-FundusEinstellungen intelligenz`); nil = ganz oben.
    static var einstellungenSprung: String?

    /// -FundusEinstellungen YES|NO|intelligenz|vorschlaege|ki|sync|spotlight|kurzbefehle: öffnet das Einstellungsfenster; „intelligenz“ scrollt außerdem zur Gruppe
    /// „Intelligenz & Datenschutz“ (sie liegt unterhalb des sichtbaren Teils des 640 pt hohen Fensters), „vorschlaege“ zu den
    /// Schlagwort-Vorschlägen aus Text, „ki“ zur KI-Kurzbeschreibung, „sync“ zu „Sync & Sicherung“, „spotlight“ zu „Spotlight & Kurzbefehle“
    /// , „kurzbefehle“ zum zweiten Schalter dieser Gruppe und „schnellablage“ zur Schnellablage.
    private static func einstellungenGewuenscht() -> Bool {
        switch d.string(forKey: "FundusEinstellungen") {
        case nil, "NO": return false
        case "YES": return true
        case "intelligenz", "vorschlaege", "ki", "sync", "spotlight", "kurzbefehle", "schnellablage": einstellungenSprung = d.string(forKey: "FundusEinstellungen"); return true
        case let anders?: warne("-FundusEinstellungen „\(anders)“: erwartet YES, NO, intelligenz, vorschlaege, ki, sync, spotlight oder kurzbefehle"); return false
        }
    }

    /// -Name YES|NO. Alles andere (z. B. „ja“) läse UserDefaults stillschweigend als NO.
    static func schalter(_ schluessel: String) -> Bool {
        switch d.string(forKey: schluessel) {
        case nil, "NO": return false
        case "YES": return true
        case let anders?: warne("-\(schluessel) „\(anders)“: erwartet YES oder NO"); return false
        }
    }

    /// -FundusZoom z (mit Dezimalpunkt, 1 = 100 %). Erreicht die App den Wert nicht (Grenzen 0.25 bis 4), ist das eine Warnung.
    private static func setzeZoom(_ app: AppModell, _ wert: String) {
        guard let z = Double(wert), z > 0 else { warne("-FundusZoom „\(wert)“ ist keine Zahl > 0 (Dezimalpunkt, z. B. 1.5)"); return }
        app.zoomStufe(z / app.zoom)
        if abs(app.zoom - z) > 0.0005 { warne("-FundusZoom \(wert) liegt außerhalb von 0.25 bis 4 – es gilt \(app.zoom)") }
    }

    /// Wie ⌘0, nur so, dass nichts unter den schwebenden Paneelen liegt (Kopfleiste oben, Seitenleiste links, Mini-Karte rechts,
    /// Dock unten – Maße aus `Chrome.freierBereich`). Der Zoom bleibt in 0.25 bis 4. Ist der Inhalt dafür zu groß, steht sein
    /// Anfang bündig am freien Bereich (nie unter der Seitenleiste); reicht er auch dann über das Fenster hinaus, wird das gemeldet.
    private static func passeEin(_ app: AppModell) {
        guard let r = app.inhaltRechteck() else { app.alleEinpassen(); return }
        let g = app.leinwandGroesse
        let offen = d.object(forKey: "seitenleisteOffen") as? Bool ?? true
        let frei = Chrome.freierBereich(leinwand: g, offen: offen, vorhanden: SeitenleistenAbschnitt.vorhanden(in: app))
        let z = min(max(min(frei.width / r.width, frei.height / r.height), 0.25), 4)
        app.zoom = z
        let x = z * r.width > frei.width ? frei.minX - r.minX * z : frei.midX - r.midX * z
        let y = z * r.height > frei.height ? frei.minY - r.minY * z : frei.midY - r.midY * z
        app.schwenk = CGSize(width: x, height: y)
        app.sichereKamera()
        if z * r.width > g.width - frei.minX || z * r.height > g.height - frei.minY {
            warne("Einpassen: Der Inhalt ist selbst bei \(Int(z * 100)) % größer als das Fenster – Rand abgeschnitten (größeres --fenster wählen).")
        }
    }

    /// -FundusReiter n (1 bis 20): n zusätzliche Leinwände, die zweite mit sehr langem Namen; aktiv ist danach die letzte. So lässt sich
    /// fotografieren, dass der Reiterstreifen bei vielen und langen Namen kürzt und scrollt, statt überzulaufen.
    private static func legeReiterAn(_ app: AppModell, _ wert: String) async {
        guard let n = Int(wert), (1...20).contains(n) else { warne("-FundusReiter „\(wert)“: erwartet eine ganze Zahl von 1 bis 20"); return }
        for i in 1...n {
            let vorher = app.boards.count
            app.neueLeinwand()
            guard await warte("neue Leinwand \(i)", 5, { app.boards.count > vorher }) else { return }
            if i == 2, let id = app.boards.last?.id {
                app.benenneLeinwand(id, "Kampagne Herbst 2026 – Abstimmung mit dem Kunden und Freigabe der Druckdaten")
            }
        }
        await pause(0.5)   // Inhalt der letzten Leinwand laden lassen
    }

    /// -FundusLangeNotiz YES: hängt jeder Notiz mit Text zehn Zeilen an – nur im Speicher, gespeichert wird nichts (die Lauf-Bibliothek
    /// ist ohnehin flüchtig). So lässt sich fotografieren, dass Zettel zu langen Text abschneiden, statt aus dem Blatt zu laufen.
    private static func verlaengereNotizen(_ app: AppModell) {
        for i in app.notizen.indices where !app.notizen[i].text.isEmpty {
            let liste = app.notizen[i].text.contains("- [")
            let zeilen = (1...10).map { liste ? "- [ ] Weiterer Punkt \($0) mit längerem Text" : "Weitere Zeile \($0) mit etwas längerem Text zum Umbrechen." }
            app.notizen[i].text += "\n" + zeilen.joined(separator: "\n")
        }
    }

    private static func norm(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// -FundusMarkierung Bereichsname: markiert alle Objekte im Bereich, dessen Name so beginnt – es erscheint die Ordnen-Leiste
    /// (Mehrfachauswahl braucht mindestens 2 Objekte).
    private static func markiere(_ app: AppModell, _ name: String) {
        guard let r = app.rahmenListe.first(where: { norm($0.name).hasPrefix(norm(name)) }) else {
            warne("-FundusMarkierung „\(name)“: kein Bereich, dessen Name so beginnt"); return
        }
        app.markiereBereich(CGRect(x: r.x, y: r.y, width: r.breite, height: r.hoehe))
        if app.markierung.count < 2 { warne("-FundusMarkierung „\(name)“: nur \(app.markierung.count) Objekt im Bereich – die Ordnen-Leiste braucht mindestens 2") }
    }

    /// Karte, deren Hover-Zustand `-FundusHover` erzwingt; `KarteAnsicht` liest sie (Schnellaktionen und Anheben sind sichtbar).
    static var hoverKarte: Int?

    /// -FundusHover Name: zeigt die Karte, deren Name so beginnt, im Hover-Zustand – ohne Maus (die bleibt geparkt). Ohne
    /// -FundusAuswahl wird sie zusätzlich in die Mitte geschwenkt; ausgewählt wird sie nie (so sieht man den reinen Hover).
    private static func erzwingeHover(_ app: AppModell, _ name: String) {
        let n = norm(name)
        guard let e = app.eintraege.first(where: { norm($0.name).hasPrefix(n) }) else {
            warne("-FundusHover „\(name)“: keine Karte, deren Name so beginnt"); return
        }
        if app.istVerborgen(e) { warne("-FundusHover „\(name)“: die Karte steckt in einer eingeklappten Mappe – ihr Hover bliebe unsichtbar"); return }
        hoverKarte = e.id
        if d.string(forKey: "FundusAuswahl") == nil { app.zentriereLeinwand(CGPoint(x: e.x + e.breite / 2, y: e.y + e.hoehe / 2)) }
        app.objectWillChange.send()
    }

    private static func waehle(_ app: AppModell, _ name: String) {
        let n = norm(name)
        if let e = app.eintraege.first(where: { norm($0.name).hasPrefix(n) }) { app.zentriere(e.id); return }
        let a: Auswahl? = app.ordnerListe.first(where: { norm($0.name).hasPrefix(n) }).map { .ordner($0.id) }
            ?? app.notizen.first(where: { norm($0.text).hasPrefix(n) }).map { .notiz($0.id) }
        guard let a else { warne("-FundusAuswahl „\(name)“: nichts gefunden (Karte, Mappe oder Notiz, deren Name bzw. Text so beginnt)"); return }
        app.einzelAuswahl(a)
        if let p = app.zentrum(a) { app.zentriereLeinwand(p) }
    }

    /// Das Einstellungsfenster ist eine SwiftUI-`Settings`-Szene. `showSettingsWindow:` ist von außen nicht mehr
    /// ansprechbar, darum wird der Menüpunkt mit ⌘, ausgelöst.
    private static func oeffneEinstellungen() {
        guard let menue = NSApp.mainMenu?.items.first?.submenu,
              let i = menue.items.firstIndex(where: { $0.keyEquivalent == "," }) else {
            warne("-FundusEinstellungen: Menüpunkt für ⌘, nicht gefunden"); return
        }
        menue.performActionForItem(at: i)
    }

    /// Wartet, bis Hintergrund-Indizierung (Vorschau + Volltext) fertig ist: alle Karten haben `indiziert=1`.
    static func warteAufIndizierung(_ app: AppModell) async {
        guard let ort = app.dbOrt else { return }
        let db = try? Datenbank(pfad: ort.appendingPathComponent("Fundus.db").path)
        await warte("Indizierung", 30) {
            (db?.lies("SELECT COUNT(*) FROM eintrag WHERE indiziert=0") { $0.ganz(0) }.first ?? 0) == 0
        }
    }

    /// Prüft alle 0,1 s, ob `bedingung` gilt; gibt nach spätestens `sekunden` auf (der Lauf geht dann ohne weiter, mit Warnung –
    /// außer `leise`, wenn das Ausbleiben ein gültiges Ergebnis ist).
    @discardableResult
    static func warte(_ worauf: String, _ sekunden: Double, leise: Bool = false, _ bedingung: () -> Bool) async -> Bool {
        let ende = Date().addingTimeInterval(sekunden)
        while !bedingung() {
            if Date() >= ende {
                if !leise { warne("Zeitüberschreitung nach \(sekunden) s beim Warten auf: \(worauf)") }
                return false
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return true
    }

    static func pause(_ sekunden: Double) async { try? await Task.sleep(nanoseconds: UInt64(sekunden * 1e9)) }
}

/// Ersetzt das Netz im Testbetrieb: alles antwortet „200, leer"; Hosts auf `.invalid` scheitern (tote Links).
final class OfflineProtokoll: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        ["http", "https"].contains(request.url?.scheme?.lowercased() ?? "")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        if url.host?.hasSuffix(".invalid") == true {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        } else if let antwort = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil) {
            client?.urlProtocol(self, didReceive: antwort, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}
#endif
