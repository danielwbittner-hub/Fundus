import SwiftUI
import AppKit
import Quartz   // QLPreviewPanel (Tastenmonitor)
import CoreSpotlight

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keine zusammengeführten Fenster-Tabs.
        NSWindow.allowsAutomaticWindowTabbing = false
        // System-Dienst „An Fundus senden" bereitstellen.
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        Schnellablage.gleiche()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    /// Vor dem Beenden den aktuellen Stand sichern (Datenverlust vermeiden), dann
    /// das Beenden freigeben.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app = AppModell.shared, app.bereit else { return .terminateNow }
        Task {
            await app.sichereBeimBeenden()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Klick auf einen Spotlight-Treffer (`CSSearchableItemActionType`); kommt auch beim Kaltstart hier an. Der zweite Weg zum selben
    /// Einstieg ist `.onContinueUserActivity` an der `Wurzel` – die Fassade verschluckt den doppelten Klick.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        SpotlightEingang.verarbeite(userActivity)
    }

    /// Link auf eine Leinwand (`fundus://leinwand/…`, z. B. aus Things). Beim Kaltstart kann er vor dem App-Modell ankommen.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in
            for _ in 0..<100 where AppModell.shared == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
            await AppModell.shared?.oeffneLeinwandLink(url)
        }
    }

    /// Dienst „An Fundus senden": nimmt Dateien, Links oder Text aus einer anderen
    /// App entgegen und legt sie auf der aktuellen Leinwand ab.
    @objc func anFundusSenden(_ pboard: NSPasteboard, userData: String?,
                              error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        let kopie = pboard.fundusKopie()   // sofort lesen: die Ablage gehört der sendenden App
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            for _ in 0..<100 where AppModell.shared == nil { try? await Task.sleep(nanoseconds: 100_000_000) }   // Kaltstart
            AppModell.shared?.legeAbSobaldMoeglich(kopie)
        }
    }
}

extension NSPasteboard {
    /// Eigene Kopie aller Einträge: Die Ablage eines Dienstes gehört der sendenden App und kann danach neu beschrieben werden.
    func fundusKopie() -> NSPasteboard {
        let kopie = NSPasteboard.withUniqueName()
        kopie.writeObjects((pasteboardItems ?? []).map { alt in
            let neu = NSPasteboardItem()
            for typ in alt.types { if let d = alt.data(forType: typ) { neu.setData(d, forType: typ) } }
            return neu
        })
        return kopie
    }
}

@main
struct FundusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegat
    @StateObject private var app = AppModell()
    @StateObject private var kuerzel = Tastenkuerzel()
    @AppStorage("seitenleisteOffen") private var seitenleisteOffen = true
    @AppStorage("seitenleisteAbschnitt") private var seitenleisteAbschnitt = SeitenleistenAbschnitt.bereiche.rawValue

    /// Steht der Cursor in einem Textfeld (Notiz-Editor, Eingabefeld in einem Sheet), gilt ⌘Z dem Text – wie überall am Mac –, nicht der
    /// Leinwand dahinter. true = das Feld hat den Befehl übernommen.
    private static func textBearbeitung(_ befehl: String) -> Bool {
        guard NSApp.keyWindow?.firstResponder is NSText else { return false }
        return NSApp.sendAction(Selector(befehl), to: nil, from: nil)
    }

    /// Menü „Ansicht“ → Seitenleiste: zeigt sie und wählt den Abschnitt.
    private func zeigeAbschnitt(_ a: SeitenleistenAbschnitt) {
        seitenleisteOffen = true
        seitenleisteAbschnitt = a.rawValue
    }

    var body: some Scene {
        // Einzelfenster (kein WindowGroup) → keine doppelten Fenster/Tabs.
        // Titelzeile trägt die lange Form; Dock/Menü zeigen „FUNDUS" (CFBundleDisplayName).
        Window("FUNDUS by dwbkd.de", id: "fundus") {
            Wurzel()
                .environmentObject(app)
                .environmentObject(kuerzel)
                .frame(minWidth: 900, minHeight: 600)
                .task { await app.starteFallsMoeglich() }
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Dateien hinzufügen …") { app.waehleDateien() }
                    .kuerzel(kuerzel.kuerzel(.dateien)).disabled(app.praesentiert || app.kanbanAktiv)
            }
            CommandGroup(after: .importExport) {   // Ablage → Exportieren und Drucken (Mac-Gewohnheit)
                Menu("Exportieren") {
                    Group {
                        Button("Leinwand als Bild …") { app.exportiereLeinwand(alsPDF: false) }
                            .keyboardShortcut("e", modifiers: .command)
                        Button("Leinwand als PDF …") { app.exportiereLeinwand(alsPDF: true) }
                            .keyboardShortcut("e", modifiers: [.command, .shift])
                        Button("Als Paket …") { app.exportierePaket(nurAuswahl: false) }
                    }
                    .disabled(app.praesentiert || app.kanbanAktiv)
                    Button("Als HTML-Paket …") { app.oeffneHTMLExport() }
                        .disabled(app.praesentiert || app.htmlExportLaeuft || app.kanbanAktiv)
                    if app.htmlExportLaeuft { Button("HTML-Export abbrechen") { app.brecheHTMLExportAb() }.disabled(app.praesentiert) }
                }
                Button("Leinwand drucken …") { app.druckeLeinwand() }
                    .keyboardShortcut("p", modifiers: .command).disabled(app.praesentiert || app.kanbanAktiv)
            }
            CommandGroup(replacing: .appInfo) {
                Button("Über FUNDUS") { app.zeigeUeber() }.disabled(app.praesentiert)
            }
            CommandGroup(replacing: .help) {
                Button("FUNDUS-Hilfe") { app.zeigeHilfe = true }
                    .keyboardShortcut("?", modifiers: .command).disabled(app.praesentiert || app.sperrFrage != nil || app.zeigeNeu)   // zwei Sheets an einer Ansicht: die Sperr-Frage darf nie verdeckt hängen, „Neu“ und Hilfe nie zugleich
                Button("Neu in FUNDUS \(NeuInVersion.seite)") { app.zeigeNeueSeite() }
                    .disabled(app.praesentiert || app.sperrFrage != nil || !app.bereit || HauptAnsicht.ueberlagerungOffen(app))   // nie über ein offenes Sheet (die Menüleiste sperrt kein Sheet)
                Divider()
                Link("Neueste Version auf GitHub …", destination: URL(string: "https://github.com/danielwbittner-hub/Fundus/releases/latest")!)
            }
            // Während der Präsentation ändert kein Menübefehl die Leinwand: Im Vollbild ist die Menüleiste versteckt, im Fenster
            // (Aufnahmen, Selbsttests) erreichbar – darum sind alle Befehle außer „Präsentation“ dann gesperrt.
            CommandMenu("Finden") {
                Group {
                    Button("Schnell finden …") { app.oeffnePalette() }
                        .kuerzel(kuerzel.kuerzel(.schnellsuche))
                    Button("Gesundheits-Check …") { app.gesundheit = nil; app.zeigeGesundheit = true }   // nie ein alter Bericht
                        .kuerzel(kuerzel.kuerzel(.gesundheit))
                }
                .disabled(app.praesentiert)
            }
            CommandGroup(replacing: .undoRedo) {
                // Nur in der Präsentation gesperrt: Ein leerer Schritt-Stapel der Leinwand darf ⌘Z in einem Textfeld nicht sperren
                // (das Menü kennt den Fokus beim Zeichnen nicht); `rueckgaengig()`/`wiederherstellen()` tun bei leerem Stapel nichts.
                Button("Widerrufen") { if !Self.textBearbeitung("undo:") { app.rueckgaengig() } }
                    .kuerzel(kuerzel.kuerzel(.widerrufen)).disabled(app.praesentiert)
                Button("Wiederholen") { if !Self.textBearbeitung("redo:") { app.wiederherstellen() } }
                    .kuerzel(kuerzel.kuerzel(.wiederholen)).disabled(app.praesentiert)
            }
            CommandMenu("Objekt") {
                Group {
                    Button("Textfeld") { app.neueNotiz() }.kuerzel(kuerzel.kuerzel(.textfeld))
                    Button("Notizzettel") { app.neuerZettel() }.kuerzel(kuerzel.kuerzel(.zettel))
                    Button("Website-Link…") { app.starteLinkEingabe() }.kuerzel(kuerzel.kuerzel(.link))
                    Button("Mappe") { app.neuerOrdner() }.kuerzel(kuerzel.kuerzel(.ordner))
                    Button("Bereich") { app.neuerRahmen() }.kuerzel(kuerzel.kuerzel(.bereich))
                    Button("Kanban-Board…") { app.zeigeBoardWahl = app.bereit }.kuerzel(kuerzel.kuerzel(.board))
                    Divider()
                    Button(app.verbindenModus ? "Verbinden beenden" : "Verbinden") { app.verbindungModusUmschalten() }
                        .kuerzel(kuerzel.kuerzel(.verbinden))
                }
                .disabled(app.praesentiert || app.kanbanAktiv)
                Divider()
                Button("Neue Leinwand") { app.neueLeinwand() }.kuerzel(kuerzel.kuerzel(.neueLeinwand)).disabled(app.praesentiert)
                Menu("Neues Board") {
                    ForEach(KanbanVorlage.allCases) { v in Button(v.titel) { app.neuesKanban(v) } }
                }
                .disabled(app.praesentiert)
            }
            CommandMenu("Ansicht") {
                Button("Präsentation starten") { app.startePraesentation() }
                    .kuerzel(kuerzel.kuerzel(.praesentation)).disabled(app.praesentiert || app.kanbanAktiv)
                Button("Präsentation ab gewähltem Bereich") { app.startePraesentation(ab: app.aktiverRahmen) }
                    .kuerzel(kuerzel.kuerzel(.praesentationAbBereich)).disabled(app.praesentiert || app.kanbanAktiv || app.aktiverRahmen == nil)
                Button("Präsentation beenden") { app.beendePraesentation() }.disabled(!app.praesentiert)   // Esc und ⌘W beenden im Tastenmonitor
                Divider()
                Button(seitenleisteOffen ? "Seitenleiste ausblenden" : "Seitenleiste einblenden") {
                    seitenleisteOffen.toggle()
                    app.objectWillChange.send()   // die Board-Ansicht liest die Breite, beobachtet den Schlüssel aber nicht
                }
                .kuerzel(kuerzel.kuerzel(.seitenleiste)).disabled(app.praesentiert)
                Group {
                    ForEach(SeitenleistenAbschnitt.allCases) { a in
                        Button(a.titel) { zeigeAbschnitt(a) }.kuerzel(kuerzel.kuerzel(Werkzeugbefehl.abschnitt(a)))
                    }
                    Divider()
                    Button("Vergrößern") { app.zoomStufe(1.25) }.kuerzel(kuerzel.kuerzel(.vergroessern))
                    Button("Verkleinern") { app.zoomStufe(0.8) }.kuerzel(kuerzel.kuerzel(.verkleinern))
                    Button("Alles einpassen") { app.alleEinpassen() }.kuerzel(kuerzel.kuerzel(.einpassen))
                    Button("Zoom zurücksetzen (100 %)") { app.zoomZuruecksetzen() }.kuerzel(kuerzel.kuerzel(.zoomReset))
                }
                .disabled(app.praesentiert || app.kanbanAktiv)
                Divider()
                Button("Tastaturbefehle…") { app.zeigeKuerzel = true }.kuerzel(kuerzel.kuerzel(.uebersicht)).disabled(app.praesentiert)
            }
        }

        Settings {
            EinstellungenView().environmentObject(app)
        }
    }
}

/// Entscheidet: Datenbank schon geöffnet → Pinnwand, sonst Begrüßung/Ordnerwahl. Solange der Start noch die gemerkte Sammlung
/// öffnet, steht nur der Grund da – die Begrüßung soll bei jedem normalen Start nicht kurz aufblitzen.
struct Wurzel: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        Group {
            if app.bereit {
                HauptAnsicht()
            } else if !app.startet {
                OnboardingView()
            }
        }
        .background(Design.leinwand)
        .background(FensterStil())
        .id(app.gestaltung)   // Wechsel der Gestaltung baut das Fenster neu auf: Farben, Schrift und Ecken liest jede Ansicht beim Zeichnen
        .toolbarBackground(.hidden, for: .windowToolbar)   // durchsichtige Titelleiste (siehe `FensterStil`)
        .onAppear { app.wendeErscheinungAn() }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.willTerminateNotification)) { _ in app.beende() }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in app.pruefeSicherung(); app.syncAktualisiere() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didWakeNotification)) { _ in app.syncAufgewacht() }
        .onContinueUserActivity(CSSearchableItemActionType) { SpotlightEingang.verarbeite($0) }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didResignActiveNotification)) { _ in SpotlightDienst.gemeinsam.appVerlaesst() }   // Änderungen an Spotlight geben, sobald man FUNDUS verlässt (bei AUS: nichts)
        .sheet(isPresented: $app.zeigeHaftung) { HaftungAnsicht().environmentObject(app) }
        .sheet(isPresented: $app.zeigeHilfe) { HilfeAnsicht().environmentObject(app) }
        .sheet(isPresented: $app.zeigeNeu) { NeuInVersionSheet().environmentObject(app) }
        .task(id: app.bereit) { await app.zeigeNeuFallsFaellig() }   // einmalig nach dem Update, nie vor der offenen Sammlung
        // Esc oder Schließen ohne Knopf zählt als „Abbrechen“ (die Fortsetzung der Frage darf nie hängen bleiben).
        .sheet(item: Binding(get: { app.sperrFrage }, set: { if $0 == nil { app.beantworteSperrFrage(.abbrechen) } })) { f in
            SperrFrageSheet(frage: f.frage).environmentObject(app)
        }
        // Außen, damit auch die Sheets sie erben.
        .font(Design.schlicht ? Design.font(13) : nil)
        .tint(Design.schlicht ? Design.schalter : nil)
    }
}

struct HauptAnsicht: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel
    @State private var tastenWacht: Any?
    private var fensterBezug: FensterBezug { app.fensterBezug }   // das Fenster der Leinwand (Monitor, Vollbild der Präsentation)
    @AppStorage("seitenleisteOffen") private var seitenleisteOffen = true   // gelesen hier, geschrieben von `Seitenleiste`

    /// Basistaste aus einem Tastaturereignis (für die Kürzel-Aufnahme).
    private static func basisTaste(_ ev: NSEvent) -> String? {
        guard let ch = ev.charactersIgnoringModifiers?.lowercased(), let erste = ch.first else { return nil }
        if erste.isLetter || erste.isNumber { return String(erste) }
        if "+-/=.,;".contains(erste) { return String(erste) }
        return nil
    }

    /// Liegt gerade ein Sheet, die Schnellsuche oder die Präsentation über der Leinwand?
    @MainActor static func ueberlagerungOffen(_ app: AppModell) -> Bool {
        app.praesentation != nil || app.zeigePalette || app.zeigeKuerzel || app.zeigeHilfe || app.zeigeNeu || app.zeigeGesundheit
            || app.zeigeReparatur || app.linkSheet || app.zeigeHaftung || app.zeigeHTMLPanel
            || app.sammlungEditor != nil || app.sammlungLoeschKandidat != nil || app.alleVorschlaegeFrage != nil
            || app.zeigeSyncDetails || app.sperrFrage != nil || app.leinwandLoeschKandidat != nil || app.kanbanLoeschKandidat != nil
            || app.zeigeBoardWahl
    }

    private var loeschBinding: Binding<Bool> {
        Binding(get: { app.loeschKandidat != nil },
                set: { if !$0 { app.loeschKandidat = nil } })
    }
    private var mehrBinding: Binding<Bool> {
        Binding(get: { app.loeschMehrere }, set: { app.loeschMehrere = $0 })
    }

    /// Echter AppKit-Tasten-Monitor: Backspace (keyCode 51) löscht die Auswahl –
    /// aber nur, wenn gerade kein Textfeld bearbeitet wird.
    private func installiereTastenWacht() {
        guard tastenWacht == nil else { return }
        let bezug = fensterBezug
        tastenWacht = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .scrollWheel]) { ev in
            if ev.type == .flagsChanged {            // ⌥ live verfolgen (Bereichsrahmen verschieben)
                let opt = ev.modifierFlags.contains(.option)
                MainActor.assumeIsolated { app.optionAktiv = opt && app.praesentation == nil }   // ⌥ färbt die Bereiche: nicht auf Folien
                return ev
            }
            if ev.type == .scrollWheel {
                // Nur Wischen auf dem Leinwand-Fenster gehört der Leinwand – nicht Einstellungen oder Popovern.
                if let f = bezug.fenster, ev.window !== f { return ev }
                var board = false
                MainActor.assumeIsolated { board = app.kanbanAktiv }
                if board { return ev }   // Kanban-Board: Wischen und Mausrad scrollen das Board, die Leinwand dahinter bleibt stehen
                var praesentiert = false
                MainActor.assumeIsolated { praesentiert = app.praesentation != nil }
                if praesentiert { return nil }   // Präsentation: Schwenken und ⌘+Scroll-Zoom gesperrt (beides speicherte die Folienkamera)
                if ev.modifierFlags.contains(.command) {   // ⌘+Scroll → Zoom zum Mauszeiger
                    let d = ev.scrollingDeltaY
                    guard d != 0 else { return nil }
                    let schritt = d * (ev.hasPreciseScrollingDeltas ? 0.004 : 0.03)
                    MainActor.assumeIsolated { app.zoomAnPunkt(exp(schritt), punkt: app.mausPunkt) }
                    return nil
                }
                // Zwei-Finger-Wischen (oder Mausrad) → Leinwand schwenken.
                let dx = ev.scrollingDeltaX, dy = ev.scrollingDeltaY
                if dx == 0, dy == 0 { return ev }
                var schwenken = false
                MainActor.assumeIsolated {
                    // Über einem schwebenden Paneel (Reiter, Dock, Seitenleiste …) scrollt das Paneel, die Leinwand bleibt stehen.
                    schwenken = schwenkErlaubt(bereit: app.bereit, overlay: HauptAnsicht.ueberlagerungOffen(app),
                                               imText: NSApp.keyWindow?.firstResponder is NSText, ueberPaneel: ChromeHover.istDarueber)
                }
                guard schwenken else { return ev }
                let f = ev.hasPreciseScrollingDeltas ? 1.0 : 16.0
                MainActor.assumeIsolated { app.schwenkeUm(dx: dx * f, dy: dy * f) }
                return nil
            }
            // Präsentation: alles Tippen im Leinwand-Fenster gehört ihr – auch das Loslassen der Leertaste (sonst öffnete es Quick Look),
            // die Rücktaste (sonst fragte sie nach dem Löschen der Auswahl) und ⌘V/⌘Z & Co. (sonst änderten sie die Leinwand).
            var praesentiert = false
            MainActor.assumeIsolated { praesentiert = app.praesentation != nil }
            if praesentiert, bezug.fenster.map({ ev.window === $0 }) ?? true {
                let f = ev.modifierFlags.intersection(.deviceIndependentFlagsMask)
                let zeichen = ev.charactersIgnoringModifiers ?? ""
                if !f.isDisjoint(with: [.command, .control, .option]) {
                    switch PraesentationEingabe.systemtaste(zeichen: zeichen, control: f.contains(.control)) {
                    case .system: return ev
                    case .beenden: if ev.type == .keyDown, !ev.isARepeat { MainActor.assumeIsolated { app.beendePraesentation() } }
                    case .verschlucken: break
                    }
                } else if ev.type == .keyDown, !ev.isARepeat {   // eine gehaltene Pfeiltaste blättert nicht durch die ganze Folge
                    MainActor.assumeIsolated { _ = app.praesentationTaste(taste: ev.keyCode, zeichen: zeichen, umschalt: f.contains(.shift)) }
                }
                return nil
            }
            let imText = NSApp.keyWindow?.firstResponder is NSText
            // Leinwand-Tasten (Leertaste, Rücktaste, ⌘V) gelten nur dem Leinwand-Fenster: im Sheet-Fenster oder in den Einstellungen
            // löschten sie sonst die Auswahl dahinter bzw. legten Dateien auf der Leinwand ab, und die Leertaste ließe sich dort nicht
            // mehr tippen. Dasselbe gilt, solange ein Overlay (Schnellsuche, Hilfe, Sheet …) darüber liegt. Das Vorschau-Panel (Leertaste
            // auf einer Datei) bleibt Teil der Leinwand – dort galten die Tasten schon immer.
            let imLeinwandFenster = bezug.fenster.map { ev.window === $0 } ?? true
                || (QuickLookVorschau.shared.sichtbar && ev.window is QLPreviewPanel)
            var ueberlagert = false
            MainActor.assumeIsolated { ueberlagert = HauptAnsicht.ueberlagerungOffen(app) }
            var board = false
            MainActor.assumeIsolated { board = app.kanbanAktiv }
            // Esc schließt im Board die offene Karte.
            if board, ev.type == .keyDown, ev.keyCode == 53, imLeinwandFenster, !ueberlagert, !imText {
                var zu = false
                MainActor.assumeIsolated { if app.kanban.offeneKarte != nil { app.kanban.offeneKarte = nil; zu = true } }
                if zu { return nil }
            }
            let kontextLeinwand = imLeinwandFenster && !ueberlagert && !imText && !board
            // Leertaste loslassen: Schwenk-Modus beenden (immer – sonst bliebe er hängen, wenn die Taste in einem Sheet losgelassen
            // wird); war es nur ein Tippen (kein Schwenken), QuickLook der gewählten Karte zeigen.
            if ev.type == .keyUp {
                if ev.keyCode == 49, !imText {
                    MainActor.assumeIsolated {
                        let gezogen = app.spaceGezogen
                        app.spaceAktiv = false
                        app.spaceGezogen = false
                        if kontextLeinwand, !gezogen, !QuickLookVorschau.shared.sichtbar,
                           case let .karte(id)? = app.auswahl,
                           let e = app.eintraege.first(where: { $0.id == id }), e.istDatei,
                           FileManager.default.fileExists(atPath: e.pfad) {
                            QuickLookVorschau.shared.zeige([e.url])
                        }
                    }
                    return kontextLeinwand ? nil : ev
                }
                return ev
            }
            // Kürzel-Aufnahme: nächsten Tastendruck als neues Kürzel übernehmen.
            var aufnahmeLaeuft = false
            MainActor.assumeIsolated {
                guard let b = kuerzel.aufnahme else { return }
                aufnahmeLaeuft = true
                if ev.keyCode == 53 { kuerzel.aufnahme = nil; return }   // Esc = Abbruch
                if let t = HauptAnsicht.basisTaste(ev) {
                    let f = ev.modifierFlags
                    kuerzel.setze(b, Kuerzel(taste: t,
                        command: f.contains(.command), shift: f.contains(.shift),
                        option: f.contains(.option), control: f.contains(.control)))
                    kuerzel.aufnahme = nil
                }
                // unbrauchbare Taste → verschlucken, Aufnahme bleibt aktiv
            }
            if aufnahmeLaeuft { return nil }
            if ev.modifierFlags.contains(.command), kontextLeinwand,                     // ⌘V → Zwischenablage ablegen
               ev.charactersIgnoringModifiers?.lowercased() == "v" {
                MainActor.assumeIsolated { app.fuegeAusZwischenablage() }
                return nil
            }
            if ev.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, kontextLeinwand,   // ⌘A → alles
               ev.charactersIgnoringModifiers?.lowercased() == "a" {
                MainActor.assumeIsolated { app.markiereAlles() }
                return nil
            }
            if ev.keyCode == 49, kontextLeinwand {   // Leertaste gedrückt halten → Schwenken
                if ev.isARepeat { return nil }
                // Offenes QuickLook-Panel schließt sich bei Leertaste selbst – dann
                // NICHT in den Schwenk-Modus wechseln (und beim Loslassen nicht neu öffnen).
                if QuickLookVorschau.shared.sichtbar {
                    MainActor.assumeIsolated { app.spaceAktiv = false; app.spaceGezogen = true }
                    return ev
                }
                MainActor.assumeIsolated { app.spaceAktiv = true; app.spaceGezogen = false }
                return nil
            }
            if ev.keyCode == 53, !board {            // Esc → Verbinden-Modus beenden, sonst den Filter der Leinwand aufheben
                var verbraucht = false
                MainActor.assumeIsolated {
                    if app.verbindenModus, imLeinwandFenster, !ueberlagert { app.verbindungAbbrechen(); verbraucht = true }
                    else if !imText, !app.suchtext.isEmpty, !ueberlagert, ev.window === bezug.fenster {
                        app.suchtext = ""; verbraucht = true
                    } else if !imText, app.hervorhebung != nil, !ueberlagert, ev.window === bezug.fenster {
                        app.hervorhebung = nil; verbraucht = true   // „Auf Leinwand hervorheben“ beenden
                    }
                }
                if verbraucht { return nil }
            }
            if ev.keyCode == 51, kontextLeinwand {           // Backspace/Delete
                var verbraucht = false
                MainActor.assumeIsolated {
                    if app.markierung.count > 1 { app.loeschMehrere = true; verbraucht = true }
                    else if app.auswahl != nil { app.loeschKandidat = app.auswahl; verbraucht = true }
                }
                return verbraucht ? nil : ev
            }
            return ev
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            LeinwandView()   // beginnt unter der (durchsichtigen) Titelleiste, so wie die Chrome-Ebene
                .allowsHitTesting(app.praesentation == nil && !app.kanbanAktiv)   // Präsentation und Board: nichts verschieben, nichts markieren
                .accessibilityHidden(app.kanbanAktiv)
            // Das Board deckt die Leinwand zu; sie bleibt darunter bestehen (sie misst die Fenstergröße, ihre Kamera bleibt stehen).
            if app.kanbanAktiv { KanbanAnsicht(kanban: app.kanban) } else { leerHinweis }
            if app.chromeSichtbar { chrome.transition(.opacity) }
            if app.praesentation != nil { PraesentationEbene().transition(.opacity).zIndex(20) }
            if app.zeigePalette {
                Schnellsuche(intelligenz: app.intelligenz, suche: app.paletteSuche, sam: app.sam)
                    .environmentObject(app)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .zIndex(10)
            }
        }
        .background(FensterMerker(bezug: fensterBezug))
        .hoverAnimation(value: app.zeigePalette)
        .hoverAnimation(value: app.chromeSichtbar)
        .onAppear { installiereTastenWacht() }
        .onDisappear {
            if let m = tastenWacht { NSEvent.removeMonitor(m); tastenWacht = nil }
            app.beendePraesentation()   // Fenster zu: keine Präsentation ohne Tastenmonitor und Ebene zurücklassen
        }
        // Präsentation: Größenänderung (Vollbild, Bildschirmwechsel) fährt die aktuelle Folie als harten Schnitt neu ein; verlässt der
        // Nutzer das Vollbild von Hand (⌃⌘F, grüner Knopf), endet die Präsentation.
        .onChange(of: app.leinwandGroesse) { _, _ in if app.praesentation != nil { app.zeigeFolie(animiert: false) } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { n in
            if (n.object as? NSWindow) === fensterBezug.fenster { app.vollbildBetreten() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { n in
            if (n.object as? NSWindow) === fensterBezug.fenster { app.vollbildVerlassen() }
        }
        .alert("Entfernen?", isPresented: loeschBinding, presenting: app.loeschKandidat) { _ in
            Button("Entfernen", role: .destructive) { app.entferneKandidaten() }
            Button("Abbrechen", role: .cancel) { app.loeschKandidat = nil }
        } message: { kandidat in
            switch kandidat {
            case .ordner:
                Text("Die Mappe „\(app.kandidatName)“ wird aufgelöst – die Karten bleiben erhalten.")
            case .karte(let id):
                if app.eintraege.first(where: { $0.id == id })?.istKanban == true {
                    Text("„\(app.kandidatName)“ wird von der Leinwand entfernt. Das Board selbst und seine Karten bleiben erhalten. Mit ⌘Z holst du es zurück.")
                } else {
                    Text("„\(app.kandidatName)“ wird von der Leinwand entfernt. Die Originaldatei bleibt erhalten. Mit ⌘Z holst du die Karte zurück; in älteren Sicherungen steht sie weiter.")
                }
            case .notiz:
                Text("Das Textfeld wird gelöscht.")
            }
        }
        .alert("Objekte entfernen?", isPresented: mehrBinding) {
            Button("Entfernen", role: .destructive) { app.entferneMarkierung() }
            Button("Abbrechen", role: .cancel) { app.loeschMehrere = false }
        } message: {
            Text("\(app.markierung.count) Objekte werden entfernt. Originaldateien bleiben erhalten. Mit ⌘Z holst du sie zurück; die Bibliotheksdatei wird erst später kleiner, und ältere Sicherungen behalten die Objekte.")
        }
        .alert("Sammlung löschen?", isPresented: Binding(get: { app.sammlungLoeschKandidat != nil },
                                                           set: { if !$0 { app.sammlungLoeschKandidat = nil } }),
               presenting: app.sammlungLoeschKandidat) { s in
            Button("Löschen", role: .destructive) { app.sam.loesche(s); app.sammlungLoeschKandidat = nil }
            Button("Abbrechen", role: .cancel) { app.sammlungLoeschKandidat = nil }
        } message: { s in
            Text("„\(s.name)“ wird gelöscht. Die Karten selbst bleiben unverändert.")
        }
        .alert("Leinwand löschen?", isPresented: Binding(get: { app.leinwandLoeschKandidat != nil },
                                                         set: { if !$0 { app.leinwandLoeschKandidat = nil } }),
               presenting: app.leinwandLoeschKandidat) { _ in
            Button("Löschen", role: .destructive) { app.bestaetigeLeinwandLoeschen() }
            Button("Abbrechen", role: .cancel) { app.leinwandLoeschKandidat = nil }
        } message: { b in
            Text("Die Leinwand „\(b.name)“ wird mit allen Karten, Textfeldern, Mappen, Bereichen und Verbindungen gelöscht. Die Originaldateien bleiben erhalten. Das lässt sich nicht widerrufen.")
        }
        .alert("Alle Vorschläge übernehmen?", isPresented: Binding(get: { app.alleVorschlaegeFrage != nil },
                                                                   set: { if !$0 { app.alleVorschlaegeFrage = nil } }),
               presenting: app.alleVorschlaegeFrage) { _ in
            Button("Übernehmen") { app.bestaetigeAlleVorschlaege() }
            Button("Abbrechen", role: .cancel) { app.alleVorschlaegeFrage = nil }
        } message: { f in
            Text("\(f.tags.count) Schlagworte werden zu „\(f.name)“ hinzugefügt: \(f.tags.joined(separator: ", ")). Mit ⌘Z lässt sich das rückgängig machen.")
        }
        .alert("Board löschen?", isPresented: Binding(get: { app.kanbanLoeschKandidat != nil },
                                                      set: { if !$0 { app.kanbanLoeschKandidat = nil } }),
               presenting: app.kanbanLoeschKandidat) { _ in
            Button("Löschen", role: .destructive) { app.bestaetigeKanbanLoeschen() }
            Button("Abbrechen", role: .cancel) { app.kanbanLoeschKandidat = nil }
        } message: { b in
            Text("Das Board „\(b.name)“ wird mit allen Spalten und Karten gelöscht. Das lässt sich nicht widerrufen.")
        }
        .sheet(item: $app.sammlungEditor) { e in
            SammlungEditor(entwurf: e).environmentObject(app)
        }
        .sheet(isPresented: $app.linkSheet) {
            LinkEingabe().environmentObject(app)
        }
        .sheet(isPresented: $app.zeigeHTMLPanel) {
            HTMLExportPanel(entwurf: app.htmlExportEntwurf, ziel: app.htmlExportZiel).environmentObject(app)
        }
        .sheet(isPresented: $app.zeigeKuerzel) {
            KuerzelUebersicht().environmentObject(app).environmentObject(kuerzel)
        }
        .sheet(isPresented: $app.zeigeReparatur) {
            ReparaturPanel().environmentObject(app)
        }
        .sheet(isPresented: $app.zeigeGesundheit) {
            GesundheitsPanel().environmentObject(app)
        }
        .sheet(isPresented: $app.zeigeSyncDetails) {
            SyncDetailsSheet().environmentObject(app)
        }
    }

    /// Keine Karten, Notizen, Mappen und Bereiche: die Leinwand zeigt dann ihren Leerzustand.
    private var leereLeinwand: Bool {
        app.eintraege.isEmpty && app.notizen.isEmpty && app.ordnerListe.isEmpty && app.rahmenListe.isEmpty
    }

    /// Leerzustand mittig im freien Bereich zwischen den schwebenden Paneelen (Maße: `Chrome`); Klicks gehen zur Leinwand durch.
    /// Beide Seiten halten gleich viel frei (das größere Maß) – so steht der Hinweis auf der Mittelachse des Fensters, über dem Dock.
    private var leerHinweis: some View {
        ZStack {
            if leereLeinwand {
                let seite = max(Chrome.kontextLinks(offen: seitenleisteOffen, vorhanden: SeitenleistenAbschnitt.vorhanden(in: app)),
                                Chrome.rand + Chrome.miniBreite + Chrome.abstand)
                VStack(spacing: Design.abstand.l) {
                    LeerZustand(symbole: ["photo", "arrow.down.doc", "link"], titel: "Diese Leinwand ist noch leer",
                                hinweis: "Zieh Dateien oder Ordner hierher oder drücke ⌘V.\nDie Originale bleiben, wo sie sind.")
                        .allowsHitTesting(false)
                    Button("Dateien wählen …") { app.waehleDateien() }
                        .buttonStyle(.fundus(.primaer))
                        // Wer genau auf den Knopf zieht, soll nicht ins Leere ziehen.
                        .onDrop(of: [.fileURL, .url, .plainText], delegate: AblegeZiel(app: app) { _ in
                            CGPoint(x: (app.leinwandGroesse.width / 2 - app.schwenk.width) / app.zoom,
                                    y: (app.leinwandGroesse.height / 2 - app.schwenk.height) / app.zoom)
                        })
                }
                    .padding(.horizontal, seite)
                    .padding(.top, Chrome.kontextOben)
                    .padding(.bottom, Chrome.untenFrei + Chrome.abstand)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        .hoverAnimation(value: leereLeinwand)   // die Animation gilt nur dem Hinweis, nicht der Leinwand darunter
    }

    /// Das schwebende Chrome (Maße: `Chrome`): Kopfleiste oben, darunter links die Seitenleiste und daneben die Kontextzeile,
    /// unten mittig das Dock samt Toast, unten rechts die Mini-Karte. Leere Flächen lassen Klicks zur Leinwand durch.
    private var chrome: some View {
        VStack(spacing: 0) {
            Kopfleiste().padding(.top, Chrome.kopfOben)
            HStack(alignment: .top, spacing: Chrome.abstand) {
                if app.kanbanAktiv { KanbanSeitenleiste(kanban: app.kanban) }
                else if SeitenleistenAbschnitt.vorhanden(in: app) { Seitenleiste(sam: app.sam) }
                kontextZeile
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, Chrome.kontextAbstand)
            .padding(.bottom, Chrome.untenFrei)
        }
        .padding(.horizontal, Chrome.rand)
        .overlay(alignment: .bottom) { untenStapel.padding(.bottom, Chrome.rand) }
        .overlay(alignment: .bottomTrailing) { if !app.kanbanAktiv { MiniKarte().padding(Chrome.rand) } }
    }

    /// Sync-Banner, Filter-Pillen und Inspektor, mittig neben der Seitenleiste.
    private var kontextZeile: some View {
        let meldungen = app.syncMeldungen
        return VStack(spacing: Chrome.abstand) {
            if let m = meldungen.first {   // oberste Zeile: Chrome.kontextHoehe rechnet mit ihr (Chrome.bannerHoehe)
                SyncBanner(meldung: m, weitere: meldungen.count - 1).transition(.move(edge: .top).combined(with: .opacity))
            }
            if app.kanbanAktiv {
                EmptyView()   // im Board nur der Sync-Hinweis: Filter und Inspektor gehören zur Leinwand
            } else {
            if let s = app.symbolFilter {
                SymbolfilterPille(symbol: s).transition(.move(edge: .top).combined(with: .opacity))
            }
            if !app.suchtext.isEmpty {
                FilterPille().transition(.move(edge: .top).combined(with: .opacity))
            } else if let h = app.hervorhebung {   // teilt sich den Platz der Filter-Pille (Chrome.kontextHoehe rechnet mit zwei Pillen)
                HervorhebungsPille(anzahl: h.count, anderswo: app.hervorhebungAnderswo).transition(.move(edge: .top).combined(with: .opacity))
            }
            InspektorLeiste()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.trailing, Chrome.kontextRechts(fensterBreite: app.leinwandGroesse.width, offen: seitenleisteOffen,
                                                 vorhanden: SeitenleistenAbschnitt.vorhanden(in: app)) - Chrome.rand)
        .hoverAnimation(value: meldungen.first?.schluessel)
        .hoverAnimation(value: app.symbolFilter)
        .hoverAnimation(value: app.suchtext.isEmpty)
        .hoverAnimation(value: app.hervorhebung == nil)
        .federAnimation(value: app.auswahl)
    }

    /// Über dem Dock: Export-Toast (verschwindet nach 2,8 s), der Stand des HTML-Exports (bleibt, bis man ihn schließt) und der Verbinden-Hinweis.
    private var untenStapel: some View {
        VStack(spacing: Chrome.abstand) {
            if let m = app.exportMeldung {
                ExportToast(meldung: m)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: m) {
                        AccessibilityNotification.Announcement(m).post()   // VoiceOver sagt die Rückmeldung an, bevor sie verschwindet
                        // Bei Abbruch (neue Meldung, Ansicht weg) nichts löschen: sonst räumte die alte Aufgabe die neue Meldung ab.
                        do { try await Task.sleep(nanoseconds: 2_800_000_000) } catch { return }
                        app.exportMeldung = nil
                    }
            }
            if let s = app.htmlExportStatus {
                HTMLExportToast(status: s, abbrechen: { app.brecheHTMLExportAb() },
                                imFinder: { app.zeigeHTMLImFinder($0) }, imBrowser: { app.oeffneHTMLImBrowser($0) },
                                erneut: { app.htmlExportStatus = nil; app.oeffneHTMLExport() }, schliessen: { app.htmlExportStatus = nil })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: s) { AccessibilityNotification.Announcement(s.ansage).post() }   // läuft, fertig, fehlgeschlagen: VoiceOver sagt es an
            }
            if app.verbindenModus {
                VerbindenHinweis().transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if app.kanbanAktiv { KanbanDock(kanban: app.kanban) } else { WerkzeugDock() }
        }
        .hoverAnimation(value: app.exportMeldung)
        .hoverAnimation(value: app.htmlExportStatus)
        .hoverAnimation(value: app.verbindenModus)
    }
}

/// Zentrale Helfer für die Ordner-/Datei-Auswahl (NSOpenPanel).
enum Dateiauswahl {
    /// Eine neue Sammlung anlegen: Ort + Name wählen – Fundus legt DORT einen
    /// eigenen Ordner an und packt die Datenbank hinein (statt die Dateien in
    /// einen fremden Ordner zu streuen).
    static func neueDatenbank() -> URL? {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.title = "Neue FUNDUS-Bibliothek anlegen"
        panel.prompt = "Anlegen"
        panel.nameFieldLabel = "Name der Bibliothek:"
        panel.nameFieldStringValue = "Fundus-Bibliothek"
        panel.message = "Ort und Namen wählen – FUNDUS legt dort einen eigenen Ordner mit der "
            + "Datenbank an. " + SyncAnzeige.cloudHinweis
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Eine bestehende Sammlung öffnen: den Ordner wählen, der bereits `Fundus.db` enthält.
    static func ordner() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Öffnen"
        panel.message = "Den Ordner einer bestehenden Fundus-Bibliothek wählen (enthält „Fundus.db“)."
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func datei() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Verknüpfen"
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Neues Ziel für eine defekte Karte wählen – Datei oder Ordner.
    static func neuesZiel(ordner: Bool) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = ordner
        panel.canChooseFiles = !ordner
        panel.allowsMultipleSelection = false
        panel.prompt = "Verknüpfen"
        panel.message = ordner ? "Verschobenen Ordner wählen." : "Verschobene Datei wählen."
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func sicherungsOrdner() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Hierhin sichern"
        panel.message = "Ordner für die Backups wählen – gern auf einem externen oder "
            + "gemounteten Netzlaufwerk. Fundus legt dort einen Ordner „Fundus-Sicherung“ an."
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func paketOrdner() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Hierhin exportieren"
        panel.message = "Zielordner für das FUNDUS-Paket wählen – die referenzierten Dateien "
            + "werden hierhin kopiert, zusammen mit einem Manifest."
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func reparaturOrdner() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Hier suchen"
        panel.message = "Ordner wählen – FUNDUS sucht darin (auch in Unterordnern) nach "
            + "gleichnamigen Dateien für die defekten Karten."
        return panel.runModal() == .OK ? panel.url : nil
    }
}
