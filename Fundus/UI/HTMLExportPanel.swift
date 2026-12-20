import SwiftUI
import AppKit

/// Sheet „Als HTML-Paket exportieren“: Umfang, Optionen, Zielordner und klare Hinweise, was im Paket steckt und wie man es weitergibt.
/// Bedienung und Zahlen kommen aus `HTMLExportPlan`, der Export selbst aus `AppModell.starteHTMLExport`. Kommentare beginnen bei jedem
/// Öffnen AUS (`AppModell.oeffneHTMLExport`). Die Wahl wird nicht gemerkt, nur der Zielordner lebt bis zum Beenden der App.
struct HTMLExportPanel: View {
    @EnvironmentObject var app: AppModell
    @State private var e: HTMLExportEntwurf
    @State private var ziel: URL?
    @State private var zahlen: HTMLExportPlan.Zahlen?

    init(entwurf: HTMLExportEntwurf, ziel: URL?) {
        _e = State(initialValue: entwurf)
        _ziel = State(initialValue: ziel)
    }

    private var zielStatus: HTMLExportPlan.Ziel { HTMLExportPlan.pruefeZiel(ziel) }
    private var bedarf: Int64? { zahlen.map { HTMLExportPlan.bedarf($0, mitDateien: e.mitDateien, alsZip: e.alsZip) } }
    private var kannExportieren: Bool { zielStatus.brauchbar && zahlen.map { !$0.leer } == true }

    /// Auswahl nur, wenn etwas gewählt ist; „Alle Leinwände“ nur, wenn es mehrere gibt (sonst wäre es dasselbe wie „Diese Leinwand“).
    private var umfaenge: [HTMLExportPlan.Umfang] {
        [.aktuell] + (app.htmlExportAuswahl.isEmpty ? [] : [.auswahl]) + (app.boards.count > 1 ? [.alle] : [])
    }

    private func titel(_ u: HTMLExportPlan.Umfang) -> String {
        switch u {
        case .aktuell: return "Diese Leinwand"
        case .auswahl: return "Auswahl (\(app.htmlExportAuswahl.count))"
        case .alle: return "Alle Leinwände (\(app.boards.count))"
        }
    }

    var body: some View {
        SheetRahmen(symbol: "globe", titel: "Als HTML-Paket exportieren",
                    untertitel: "Eine Ansicht nur zum Ansehen: öffnet sich in jedem Browser, ohne FUNDUS und ohne Internet."
                        + (e.mitDateien ? " Gib den Ordner als Ganzes weiter." : ""),
                    maxHoehe: SheetHoehe.inhalt(fenster: app.leinwandGroesse, hoechstens: 720)) {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                feld("Was soll exportiert werden?") { umfangBereich }
                feld("Zielordner") { zielBereich }
                feld("Optionen") { optionen }
                feld("Gut zu wissen") { hinweise }
            }
        } fuss: {
            if let b = bedarf, zahlen?.leer == false { Chip("etwa \(HTMLExportPlan.groesse(b))", symbol: "internaldrive", stil: .neutral) }
            Spacer()
            Button("Abbrechen") { app.zeigeHTMLPanel = false }
                .buttonStyle(.fundus(.sekundaer)).keyboardShortcut(.cancelAction)
            Button("Exportieren") { starte() }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction).disabled(!kannExportieren)
        }
        .frame(width: 540)
        .task(id: e.umfang) {
            zahlen = nil
            let (quellen, auswahl) = await app.htmlExportQuellen(e.umfang)
            if !Task.isCancelled { zahlen = HTMLExportPlan.zahlen(quellen, auswahl: auswahl) }
        }
    }

    private func starte() {
        guard let ziel, kannExportieren else { return }
        app.zeigeHTMLPanel = false
        app.starteHTMLExport(e, ziel: ziel)
    }

    private func feld<Inhalt: View>(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            AbschnittsKopf(titel: titel).padding(.leading, Design.abstand.xs)
            inhalt()
        }
    }

    // MARK: Umfang

    private var umfangBereich: some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            if umfaenge.count > 1 {
                SegmentSchalter(titel: "Umfang", eintraege: umfaenge.map { .init(id: $0, titel: titel($0)) }, auswahl: $e.umfang)
            }
            if let z = zahlen {
                if z.leer {
                    Label("Hier gibt es nichts zu exportieren.", systemImage: "exclamationmark.triangle.fill")
                        .font(Design.schrift.text).foregroundStyle(Design.status.warnung)
                } else {
                    Text(zusammenfassung(z)).font(Design.schrift.text).foregroundStyle(Design.text.primaer)
                }
            } else {
                HStack(spacing: Design.abstand.s) {
                    ProgressView().controlSize(.small)
                    Text("Wird gezählt …").font(Design.schrift.text).foregroundStyle(Design.text.sekundaer)
                }
            }
            if e.umfang == .auswahl {
                Text("Bei einer Auswahl entfallen die Bereiche. Verbindungen bleiben nur, wenn beide Enden dabei sind.")
                    .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func zusammenfassung(_ z: HTMLExportPlan.Zahlen) -> String {
        var t = [z.karten == 1 ? "1 Karte" : "\(z.karten) Karten"]
        if z.notizen > 0 { t.append(z.notizen == 1 ? "1 Notiz" : "\(z.notizen) Notizen") }
        if z.mappen > 0 { t.append(z.mappen == 1 ? "1 Mappe" : "\(z.mappen) Mappen") }
        if z.bereiche > 0 && e.umfang != .auswahl { t.append(z.bereiche == 1 ? "1 Bereich" : "\(z.bereiche) Bereiche") }
        return t.joined(separator: ", ") + (z.leinwaende > 1 ? " auf \(z.leinwaende) Leinwänden" : "")
    }

    // MARK: Optionen

    private var optionen: some View {
        VStack(spacing: 0) {
            EinstellungsZeile(titel: "Dateien mitgeben",
                              detail: e.mitDateien ? "Kopien im Ordner „dateien“, damit sich Dateien aus dem Betrachter öffnen lassen."
                                                   : "Nur eine einzelne HTML-Datei, ohne Dateilinks.") {
                Toggle("Dateien mitgeben", isOn: $e.mitDateien).labelsHidden().toggleStyle(.switch)
            }
            EinstellungsTrenner()
            EinstellungsZeile(titel: "Kommentare einbeziehen",
                              detail: "Kommentare an Karten sind oft intern gemeint („Preis zu hoch“). Zunächst aus.") {
                Toggle("Kommentare einbeziehen", isOn: $e.mitKommentaren).labelsHidden().toggleStyle(.switch)
            }
            EinstellungsTrenner()
            EinstellungsZeile(titel: "ZIP-Datei erstellen",
                              detail: e.mitDateien ? "Zusätzlich eine ZIP-Datei zum Weitergeben. Braucht noch einmal so viel Platz."
                                                   : "Ein ZIP gibt es nur zusammen mit den Dateien.") {
                Toggle("ZIP-Datei erstellen", isOn: $e.alsZip).labelsHidden().toggleStyle(.switch).disabled(!e.mitDateien)
            }
        }
        .insetFlaeche()
    }

    // MARK: Zielordner

    private var vorschlagName: String {
        let name = HTMLExport.plattformsicher(HTMLExportPlan.name(umfang: e.umfang, boards: app.boards, aktiv: app.aktivBoard))
        return name.lastIndex(of: "_").map { String(name[..<$0]) + "_…" } ?? name   // die Uhrzeit steht erst beim Export fest
    }

    private var zielBereich: some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            HStack(spacing: Design.abstand.m) {
                Image(systemName: "folder").font(Design.schrift.text).foregroundStyle(Design.text.sekundaer).accessibilityHidden(true)
                Text(ziel?.lastPathComponent ?? "Noch kein Ordner gewählt")
                    .font(Design.schrift.text).foregroundStyle(ziel == nil ? Design.text.sekundaer : Design.text.primaer)
                    .lineLimit(1).truncationMode(.middle)
                    .help(ziel?.path ?? "")
                Spacer(minLength: Design.abstand.s)
                Button(ziel == nil ? "Ordner wählen …" : "Ändern …") { waehle() }
                    .buttonStyle(.fundus(.sekundaer, groesse: .klein))
            }
            .padding(.horizontal, Design.abstand.m).padding(.vertical, Design.abstand.s)
            .insetFlaeche()
            .accessibilityElement(children: .combine)

            if let problem = zielStatus.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(Design.schrift.klein).foregroundStyle(Design.status.fehler)
                    .fixedSize(horizontal: false, vertical: true)
            } else if case .ok(let frei) = zielStatus {
                Text("Dort entsteht ein neuer Ordner „\(vorschlagName)“. Vorhandene Ordner und Dateien werden nie überschrieben; bei gleichem Namen hängt FUNDUS „-2“ an.")
                    .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).fixedSize(horizontal: false, vertical: true)
                if let frei, let b = bedarf, frei < b {
                    Label("Auf diesem Laufwerk sind nur \(HTMLExportPlan.groesse(frei)) frei, der Export braucht etwa \(HTMLExportPlan.groesse(b)).",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(Design.schrift.klein).foregroundStyle(Design.status.warnung).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func waehle() {
        if let u = Dateiauswahl.htmlZielordner(start: ziel) { ziel = u }
    }

    // MARK: Hinweise

    private var hinweise: some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            fakt("lock.shield", "Nie im Paket: Dateipfade auf diesem Mac und die Bibliothek selbst. Ordner-Verweise werden nicht kopiert, es stehen nur Dateinamen darin.")
            fakt("rectangle.stack", "Enthalten: Namen, Dateitypen und -größen, Schlagworte, Verbindungen, Beschriftungen von Leinwänden, Mappen und Verbindungen, Bereiche und verkleinerte Vorschaubilder, die lesbaren Text zeigen können. Notiz- und Zetteltexte gehen immer mit.")
            if e.mitDateien {
                fakt("folder", "Dazu Kopien der Dateien\(zahlen.map { $0.dateien > 0 ? " (\($0.dateien), etwa \(HTMLExportPlan.groesse($0.dateiBytes)))" : "" } ?? "") im Ordner „dateien“. Deine Originale bleiben unverändert.")
                fakt("shippingbox", "Gib den Ordner als Ganzes weiter (oder die ZIP-Datei): Die Datei index.html allein hat keine Dateilinks.")
            }
            fakt("link", "Web-Adressen stehen vollständig im Paket, ohne Benutzername und Passwort. Ein Zugangsschlüssel in der Adresse („?token=…“) bleibt stehen.")
            if e.mitDateien {
                fakt("globe", "Stelle das Paket nur auf eine Adresse ohne Anmeldung und ohne Cookies, wenn es HTML- oder SVG-Dateien enthält. Der Betrachter bietet sie zum Speichern an.")
            }
            fakt("shippingbox.and.arrow.backward", "Anders als „Paket exportieren“ (intern) enthält dieses Paket keine Dateipfade und Kommentare nur auf Wunsch.")
        }
        .padding(Design.abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .insetFlaeche()
    }

    private func fakt(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Design.abstand.m) {
            Image(systemName: symbol).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                .frame(width: 16).accessibilityHidden(true)
            Text(text).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Dateiauswahl {
    /// Ordner für den HTML-Export (Ordnerwahl mit „Neuer Ordner“). Der Export legt darin selbst einen neuen Ordner an.
    @MainActor static func htmlZielordner(start: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Wählen"
        panel.message = "Ordner wählen, in dem der neue Export-Ordner entstehen soll."
        if let start { panel.directoryURL = start }
        return panel.runModal() == .OK ? panel.url : nil
    }
}

// MARK: - Toast über dem Dock

/// Zustand des HTML-Exports über dem Dock: läuft (unbestimmter Fortschritt, Abbrechen), fertig (Im Finder zeigen, Im Browser öffnen,
/// Hinweise) oder fehlgeschlagen (Grund, Erneut versuchen). Bleibt stehen, bis man ihn schließt – er trägt Knöpfe, die man sonst
/// nicht erreichen könnte. Reine Ansicht (Zustand und Aktionen von außen), damit Selbsttests die Höhe messen können.
struct HTMLExportToast: View {
    let status: HTMLExportStatus
    var abbrechen: () -> Void = {}
    var imFinder: (HTMLExportErgebnis) -> Void = { _ in }
    var imBrowser: (HTMLExportErgebnis) -> Void = { _ in }
    var erneut: () -> Void = {}
    var schliessen: () -> Void = {}
    @State private var hinweiseOffen = false

    var body: some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            switch status {
            case .laeuft(let karten, let bricht): laeuft(karten: karten, bricht: bricht)
            case .fertig(let erg): fertig(erg)
            case .fehler(let text): fehler(text)
            }
        }
        .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.s + 2)
        .frame(maxWidth: Chrome.toastBreite)
        .fixedSize(horizontal: false, vertical: true)
        .paneel(radius: Design.radius.karte, dicht: true)
        .chromeFlaeche("htmlExport")
        .accessibilityElement(children: .contain)
    }

    private func laeuft(karten: Int?, bricht: Bool) -> some View {
        HStack(spacing: Design.abstand.s) {
            ProgressView().controlSize(.small).frame(width: 16)
            Text(bricht ? "Wird abgebrochen …" : "HTML-Paket wird erstellt …")
                .font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
            if let karten, !bricht {
                Text(karten == 1 ? "1 Karte" : "\(karten) Karten").font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)
            }
            Spacer(minLength: Design.abstand.s)
            Button("Abbrechen", action: abbrechen)
                .buttonStyle(.fundus(.sekundaer, groesse: .klein)).disabled(bricht)
        }
    }

    private func fertig(_ erg: HTMLExportErgebnis) -> some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Design.status.ok).frame(width: 16).accessibilityHidden(true)
                Text(erg.titel).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer).lineLimit(1)
                Text(erg.zusammenfassung).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).lineLimit(1)
                Spacer(minLength: Design.abstand.s)
                IconKnopf(symbol: "xmark", titel: "Schließen", groesse: .klein, aktion: schliessen)
            }
            HStack(spacing: Design.abstand.s) {
                Button("Im Finder zeigen") { imFinder(erg) }.buttonStyle(.fundus(.sekundaer, groesse: .klein))
                Button("Im Browser öffnen") { imBrowser(erg) }.buttonStyle(.fundus(.sekundaer, groesse: .klein))
                if !erg.warnungen.isEmpty {
                    Button { hinweiseOffen.toggle() } label: {
                        Label(erg.warnungen.count == 1 ? "1 Hinweis" : "\(erg.warnungen.count) Hinweise", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Design.status.warnung)
                    }
                    .buttonStyle(.fundus(.leise, groesse: .klein))
                    .popover(isPresented: $hinweiseOffen, arrowEdge: .top) { hinweise(erg.warnungen) }
                }
            }
        }
    }

    private func fehler(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Design.status.fehler).frame(width: 16).accessibilityHidden(true)
                Text("Export fehlgeschlagen").font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer).lineLimit(1)
                Spacer(minLength: Design.abstand.s)
                // „Erneut versuchen“ öffnete das Panel von vorn und versprach mehr, als es tat: der Knopf sagt, was passiert.
                Button("Anderer Ordner …", action: erneut).buttonStyle(.fundus(.sekundaer, groesse: .klein))
                    .help("Öffnet die Export-Einstellungen, um einen anderen Ordner zu wählen")
                IconKnopf(symbol: "xmark", titel: "Schließen", groesse: .klein, aktion: schliessen)
            }
            Text(text).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.leading, 16 + Design.abstand.s)
        }
    }

    private func hinweise(_ liste: [String]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.abstand.s) {
                ForEach(Array(liste.enumerated()), id: \.offset) { _, w in
                    HStack(alignment: .firstTextBaseline, spacing: Design.abstand.s) {
                        Image(systemName: "exclamationmark.triangle.fill").font(Design.schrift.klein).foregroundStyle(Design.status.warnung)
                            .accessibilityHidden(true)
                        Text(w).font(Design.schrift.klein).foregroundStyle(Design.text.primaer).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(Design.abstand.m).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 340).frame(maxHeight: 260)
    }
}
