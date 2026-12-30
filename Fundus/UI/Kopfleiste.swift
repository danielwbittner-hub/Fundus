import SwiftUI

/// Kopfleiste über der Leinwand: links die Leinwand-Reiter, rechts Suche, Zoom und Mehr. Jede Gruppe ist ein eigenes schwebendes
/// Paneel; die Zwischenräume lassen die Leinwand durch. Maße: `Chrome`. Unter 1000 pt Fensterbreite schrumpft die Suche zur Lupe.
struct Kopfleiste: View {
    @EnvironmentObject var app: AppModell
    @State private var rechts: CGSize = .zero   // gemessen: Defekt-Chip + Suche + Zoom-Gruppe; der Rest gehört den Reitern

    var body: some View {
        let masse = Chrome.kopfMasse(fensterBreite: app.leinwandGroesse.width, rechts: rechts.width)
        HStack(spacing: Chrome.abstand) {
            ReiterLeiste(kanban: app.kanban, maxBreite: masse.reiterMax)
            Spacer(minLength: 0)
            HStack(spacing: Chrome.abstand) {
                if !app.kanbanAktiv, !app.defekteEintraege.isEmpty { DefektChip() }   // gilt nur der Leinwand
                SuchKapsel(kompakt: masse.kompakt)
                AnsichtGruppe()
            }
            .misst($rechts)
        }
        .frame(height: Chrome.kopfHoehe)
    }
}

// MARK: - Reiter

/// Die Leinwand-Reiter als segmentierte Kapseln plus „+“. Die Kapsel misst sich am Inhalt und scrollt erst, wenn die Reiter
/// breiter sind als der Platz neben der rechten Gruppe (`maxBreite`); der aktive Reiter rückt dann ins Bild.
struct ReiterLeiste: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel
    @ObservedObject var kanban: KanbanModell
    let maxBreite: CGFloat
    @State private var inhalt: CGSize = .zero
    @Namespace private var raum

    var body: some View {
        let k = kuerzel.kuerzel(.neueLeinwand)
        HStack(spacing: 2) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Design.abstand.xs) {
                        ForEach(app.boards) { b in ReiterAnsicht(b: b, raum: raum).id(b.id) }
                        if !kanban.boards.isEmpty { Trenner(.vertical, laenge: 16).padding(.horizontal, 2) }
                        ForEach(kanban.boards) { b in KanbanReiter(b: b, raum: raum).id(b.id) }
                    }
                    .misst($inhalt)
                }
                .frame(width: inhalt.width > 0 ? min(inhalt.width, maxBreite) : nil)
                .fixedSize(horizontal: false, vertical: true)
                // Erst nach dem Layout rücken: Beim Anlegen einer Leinwand gibt es den neuen Reiter und seine Breite noch nicht.
                .onChange(of: app.aktivBoard) { _, _ in zeigeAktiven(proxy) }
                .onChange(of: app.aktivesKanban) { _, _ in zeigeAktiven(proxy) }
                .onChange(of: inhalt.width) { _, _ in zeigeAktiven(proxy) }
                .onChange(of: maxBreite) { _, _ in zeigeAktiven(proxy) }
                .onAppear { zeigeAktiven(proxy) }
            }
            MenueKnopf(symbol: "plus", titel: "Neue Leinwand oder neues Board") {
                Button(k.belegt ? "Neue Leinwand  (\(k.anzeige))" : "Neue Leinwand") { app.neueLeinwand() }
                Section("Neues Board") {
                    ForEach(KanbanVorlage.allCases) { v in Button(v.titel) { app.neuesKanban(v) } }
                    Button("Board mit Projektordner …") { app.boardMitProjektordner() }
                }
            }
        }
        .padding(4)
        .federAnimation(value: app.aktivBoard)
        .federAnimation(value: app.aktivesKanban)
        .paneel(in: Kapsel(), dicht: true)
        .chromeFlaeche("reiter")
    }

    /// Rückt den aktiven Reiter ins Bild – zweimal: gleich nach dem Layout und noch einmal, wenn die Feder des Reiterwechsels
    /// ausgeschwungen ist (mittendrin kennt der Streifen die Endbreite noch nicht und blieb sonst ein Stück zu kurz).
    private func zeigeAktiven(_ proxy: ScrollViewProxy) {
        for verzug in [0.0, 0.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + verzug) {
                if let id = app.aktivesKanban { proxy.scrollTo(id, anchor: .center) } else { proxy.scrollTo(app.aktivBoard, anchor: .center) }
            }
        }
    }
}

/// Ein Leinwand-Reiter: Klick wechselt, Doppelklick benennt um, Kontextmenü dupliziert/löscht. Lange Namen werden hinten
/// gekürzt (Tooltip zeigt den vollen Namen); der Reiter misst sich am Text, nichts läuft über die Kapsel hinaus.
struct ReiterAnsicht: View {
    @EnvironmentObject var app: AppModell
    let b: BoardInfo
    let raum: Namespace.ID
    @State private var bearbeite = false
    @State private var entwurf = ""
    @FocusState private var fokus: Bool

    var body: some View {
        if bearbeite {
            // Das Textfeld liegt bewusst außerhalb des Knopfs (ein Button verschluckt Klicks und Tasten im Feld).
            TextField("Name", text: $entwurf)
                .textFieldStyle(.plain).font(Design.schrift.text.weight(.medium))
                .focused($fokus).frame(width: 120)
                .onSubmit(commit)
                .padding(.horizontal, Design.abstand.m).padding(.vertical, 6)
                .background(Kapsel().fill(Design.akzentTint))
        } else {
            ReiterKapsel(aktiv: app.aktivBoard == b.id && !app.kanbanAktiv, raum: raum, aktion: { app.wechsleBoard(b.id) }) {
                Text(b.name).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: 160)
                    .fixedSize(horizontal: true, vertical: false)   // Kapsel misst sich am Text, begrenzt auf 160 pt
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded { starte() })
            .contextMenu {
                Button("Umbenennen") { starte() }
                Button("Duplizieren") { app.dupliziereLeinwand(b.id) }
                Button("Link kopieren") { app.kopiereLeinwandLink(b.id) }
                if app.boards.count > 1 {
                    Divider()
                    Button("Leinwand löschen …", role: .destructive) { app.frageLeinwandLoeschen(b.id) }
                }
            }
            .help(b.name)
        }
    }

    private func starte() {
        entwurf = b.name
        bearbeite = true
        DispatchQueue.main.async { fokus = true }
    }
    private func commit() {
        app.benenneLeinwand(b.id, entwurf)
        bearbeite = false
    }
}

/// Reiter eines Kanban-Boards (mit Board-Symbol): Klick zeigt es, Doppelklick benennt um, Kontextmenü löscht (mit Rückfrage).
private struct KanbanReiter: View {
    @EnvironmentObject var app: AppModell
    let b: KanbanBoard
    let raum: Namespace.ID
    @State private var bearbeite = false
    @State private var entwurf = ""
    @FocusState private var fokus: Bool

    var body: some View {
        if bearbeite {
            TextField("Name", text: $entwurf)
                .textFieldStyle(.plain).font(Design.schrift.text.weight(.medium))
                .focused($fokus).frame(width: 120)
                .onSubmit { app.benenneKanban(b.id, entwurf); bearbeite = false }
                .onExitCommand { bearbeite = false }
                .padding(.horizontal, Design.abstand.m).padding(.vertical, 6)
                .background(Kapsel().fill(Design.akzentTint))
        } else {
            ReiterKapsel(aktiv: app.aktivesKanban == b.id, raum: raum, aktion: { app.zeigeKanban(b.id) }) {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.split.3x1").font(.system(size: 11, weight: .medium))
                    Text(b.name).lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: 160)
                .fixedSize(horizontal: true, vertical: false)
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded { starte() })
            .contextMenu {
                Button("Umbenennen") { starte() }
                KanbanBoardAktionen(app: app, board: b)
                Divider()
                Button("Board löschen …", role: .destructive) { app.kanbanLoeschKandidat = b }
            }
            .help("Board „\(b.name)“")
            .accessibilityLabel("Board \(b.name)")
        }
    }

    private func starte() {
        entwurf = b.name
        bearbeite = true
        DispatchQueue.main.async { fokus = true }
    }
}

// MARK: - Suche, Defekt-Chip, Ansicht

/// Suche als ⌘K-Kapsel: öffnet die Schnellsuche. Auf der Leinwand „Suchen …“ samt dezenter Zahl der Karten, im Board „Karten und
/// Dateien suchen …“; dazu das Kürzel. Unter 1000 pt Fensterbreite nur die Lupe.
private struct SuchKapsel: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel
    let kompakt: Bool
    @State private var hover = false

    var body: some View {
        let k = kuerzel.kuerzel(.schnellsuche)
        let taste = k.belegt ? k.anzeige : ""
        let n = app.eintraege.count
        let imBoard = app.kanbanAktiv
        let zahlHilfe = imBoard ? "" : n == 1 ? "1 Karte auf dieser Leinwand" : "\(n) Karten auf dieser Leinwand"
        Button { app.oeffnePalette() } label: {
            Group {
                if kompakt {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium))
                        .frame(width: Chrome.kopfHoehe, height: Chrome.kopfHoehe)
                } else {
                    HStack(spacing: Design.abstand.s) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium))
                        Text(imBoard ? "Karten und Dateien suchen …" : "Suchen …").font(Design.schrift.text).lineLimit(1)
                        Spacer(minLength: 0)
                        if !imBoard { Text("\(n)").font(Design.schrift.zahl).help(zahlHilfe) }   // kein Chip: ⌘K bleibt die einzige Kapsel
                        if !taste.isEmpty { Chip(taste, groesse: .klein) }
                    }
                    .padding(.horizontal, Design.abstand.m)
                    .frame(width: imBoard ? Chrome.sucheBreite + 40 : Chrome.sucheBreite, height: Chrome.kopfHoehe)   // der längere Text braucht Platz
                }
            }
            .foregroundStyle(hover ? Design.text.primaer : Design.text.sekundaer)
            .contentShape(Kapsel())
            .contentShape(.focusEffect, Kapsel())
        }
        .buttonStyle(.plain)
        .paneel(in: Kapsel(), dicht: true)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .chromeFlaeche("suche")
        .help(taste.isEmpty ? "Schnell finden" : "Schnell finden  (\(taste))")
        .accessibilityLabel(imBoard ? "Karten und Dateien suchen" : "Suchen")   // so heißt der sichtbare Text (Sprachsteuerung sagt, was sie liest)
        .accessibilityValue(zahlHilfe)
        .accessibilityHint(app.kanban.boards.isEmpty ? "Öffnet die Schnellsuche über alle Leinwände"
                                                     : "Öffnet die Schnellsuche über alle Leinwände und Boards")
    }
}

/// Zahl defekter Verknüpfungen – der einzige Weg ins Reparatur-Fenster.
private struct DefektChip: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        let n = app.defekteEintraege.count
        Button { app.reparaturMeldung = nil; app.zeigeReparatur = true } label: {
            Chip("\(n)", symbol: "exclamationmark.triangle.fill", stil: .warnung)
                .padding(.horizontal, Design.abstand.s)
                .frame(height: Chrome.kopfHoehe)
                .contentShape(Kapsel())
                .contentShape(.focusEffect, Kapsel())
        }
        .buttonStyle(.plain)
        .paneel(in: Kapsel(), dicht: true)
        .help("Defekte Verknüpfungen reparieren")
        .accessibilityLabel("\(n) defekte Verknüpfungen reparieren")
        .chromeFlaeche("defekt")
    }
}

/// Zoom-Menü: zeigt „100 %“ und öffnet die Voreinstellungen. Zoomt um die Fenstermitte (wie das Menü „Ansicht“).
private struct ZoomMenue: View {
    @EnvironmentObject var app: AppModell
    @State private var hover = false

    var body: some View { KameraLeser { menue } }   // die Zoomzahl folgt der Kamera, die übrige Kopfleiste nicht

    private var menue: some View {
        Menu {
            Button("Alles einpassen") { app.alleEinpassen() }
            Divider()
            ForEach([0.5, 1.0, 2.0], id: \.self) { z in
                Toggle("\(Int(z * 100)) %", isOn: Binding(get: { abs(app.zoom - z) < 0.005 }, set: { _ in app.zoomStufe(z / app.zoom) }))
            }
            Divider()
            Button("Vergrößern") { app.zoomStufe(1.25) }
            Button("Verkleinern") { app.zoomStufe(0.8) }
            Divider()
            Button("Ansicht zurücksetzen") { app.zoomZuruecksetzen() }
        } label: {
            HStack(spacing: 3) {
                Text("\(Int((app.zoom * 100).rounded())) %").font(Design.schrift.zahl).lineLimit(1)
                    .frame(width: Chrome.zoomZahlBreite, alignment: .trailing)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(hover ? Design.text.primaer : Design.text.sekundaer)
            .frame(width: Chrome.zoomBreite, height: 28)
            .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(hover ? Design.hoverFlaeche : Color.clear))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .help("Zoom")
        .accessibilityLabel("Zoom")
        .accessibilityValue("\(Int((app.zoom * 100).rounded())) Prozent")
    }
}

/// Kompakte Gruppe oben rechts: Zoom-Menü, Erscheinungs-Umschalter, Gesundheits-Check, Mehr-Menü (nach Gruppen: Export ·
/// Teilen · Ansicht · Hilfe – weitere Einträge wie „Als HTML-Paket exportieren …“ oder „Präsentation starten“ gehören dort hinein).
private struct AnsichtGruppe: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel
    @Environment(\.colorScheme) private var schema   // die tatsächlich dargestellte Erscheinung (auch bei „System“, wenn das Betriebssystem wechselt)

    var body: some View {
        let k = kuerzel.kuerzel(.gesundheit)
        let dunkel = schema == .dark
        HStack(spacing: 2) {
            if !app.kanbanAktiv {
                ZoomMenue()
                Trenner(.vertical, laenge: 16).padding(.horizontal, 2)
            }
            IconKnopf(symbol: dunkel ? "sun.max" : "moon", titel: dunkel ? "Heller Modus" : "Dunkler Modus") {
                app.wechsleErscheinung()
            }
            IconKnopf(symbol: Werkzeugbefehl.gesundheit.symbol, titel: Werkzeugbefehl.gesundheit.titel,
                      kuerzel: k.belegt ? k.anzeige : "") { app.gesundheit = nil; app.zeigeGesundheit = true }
            MenueKnopf(symbol: "ellipsis", titel: "Mehr") { mehrMenue }
        }
        .padding(4)
        .paneel(in: Kapsel(), dicht: true)
        .chromeFlaeche("ansicht")
    }

    @ViewBuilder private var mehrMenue: some View {
        if !app.kanbanAktiv { leinwandMenue }
        Button("Hilfe / kurze Anleitung") { app.zeigeHilfe = true }
        Button("Tastaturbefehle …") { app.zeigeKuerzel = true }
        Button("Bibliothek wechseln …") {
            if let u = Dateiauswahl.ordner() { Task { await app.waehleOrt(u) } }
        }
        SettingsLink { Text("Einstellungen …") }
    }

    @ViewBuilder private var leinwandMenue: some View {
        Button("Als Bild (PNG)") { app.exportiereLeinwand(alsPDF: false) }
        Button("Als PDF") { app.exportiereLeinwand(alsPDF: true) }
        Button("Drucken …") { app.druckeLeinwand() }
        Divider()
        Button("Paket exportieren (alle Dateien + Manifest) …") { app.exportierePaket(nurAuswahl: false) }
        Button("Auswahl als Paket exportieren …") { app.exportierePaket(nurAuswahl: true) }
            .disabled(app.auswahl == nil && app.markierung.isEmpty)
        Button("Als HTML-Paket exportieren (zum Weitergeben) …") { app.oeffneHTMLExport() }.disabled(app.htmlExportLaeuft)
        if app.htmlExportLaeuft { Button("HTML-Export abbrechen") { app.brecheHTMLExportAb() } }
        Divider()
        Toggle("Andocken & Ausrichten", isOn: $app.andocken)
        Button("Präsentation starten") { app.startePraesentation() }
        Button("Präsentation ab gewähltem Bereich") { app.startePraesentation(ab: app.aktiverRahmen) }
            .disabled(app.aktiverRahmen == nil)
        Divider()
    }
}

// MARK: - Filter-Pillen (Kontextzeile)

/// Aktiver Filter auf der Leinwand (Suchtext oder angeklicktes Schlagwort): Text, Trefferzahl, ✕ zum Aufheben; ein Klick auf
/// den Text öffnet die Trefferliste, ein Klick auf einen Treffer rückt ihn in die Mitte.
struct FilterPille: View {
    @EnvironmentObject var app: AppModell
    @State private var liste = false

    var body: some View {
        HStack(spacing: Design.abstand.s) {
            Button { liste.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 11, weight: .semibold)).foregroundStyle(Design.akzent)
                    Text("„\(app.suchtext)“").font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                        .lineLimit(1).truncationMode(.tail).frame(maxWidth: 200).fixedSize(horizontal: true, vertical: false)
                    Text(app.trefferIDs == nil ? "…" : "\(app.sucheTreffer.count) Treffer")
                        .font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $liste, arrowEdge: .bottom) { TrefferListe().environmentObject(app) }
            .help("Trefferliste")
            Button { app.suchtext = "" } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Design.text.sekundaer)
            }
            .buttonStyle(.plain).help("Filter aufheben").accessibilityLabel("Filter aufheben")
        }
        .padding(.horizontal, Design.abstand.l).frame(height: Chrome.pilleHoehe)
        .paneel(in: Kapsel(), dicht: true)
        .chromeFlaeche("filter")
    }
}

/// „Nur dieses Symbol“: ein Klick hebt den Symbolfilter auf.
struct SymbolfilterPille: View {
    @EnvironmentObject var app: AppModell
    let symbol: String

    var body: some View {
        Button { app.symbolFilterAus() } label: {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Design.akzent)
                Text("Nur dieses Symbol").font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Design.text.sekundaer)
            }
            .padding(.horizontal, Design.abstand.l).frame(height: Chrome.pilleHoehe)
            .contentShape(Kapsel())
            .contentShape(.focusEffect, Kapsel())
        }
        .buttonStyle(.plain)
        .paneel(in: Kapsel(), dicht: true)
        .help("Symbolfilter aufheben")
        .accessibilityLabel("Symbolfilter aufheben")
        .chromeFlaeche("symbolfilter")
    }
}

private struct TrefferListe: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        let treffer = app.sucheTreffer
        Group {
            if treffer.isEmpty {
                LeerZustand(symbole: ["magnifyingglass"], titel: "Keine Treffer",
                            hinweis: "Ändere den Suchbegriff oder hebe den Filter auf.", groesse: .kompakt)
                    .frame(maxWidth: .infinity).padding(Design.abstand.l)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 0) { ForEach(treffer) { e in ErgebnisZeile(e: e) } }
                }
                .frame(maxHeight: min(CGFloat(treffer.count) * 46 + 4, 300))
            }
        }
        .frame(width: 340)
        .padding(.vertical, 4)
    }
}

/// Eine Zeile der Trefferliste. Klick schiebt das Objekt in die Mitte.
struct ErgebnisZeile: View {
    @EnvironmentObject var app: AppModell
    let e: Eintrag
    @State private var hover = false

    private var symbol: String {
        if e.istWeblink { return e.istMail ? "envelope" : "globe" }
        if e.istOrdnerRef { return "folder.fill" }
        return e.kategorie.symbol
    }
    private var unter: String {
        if e.istWeblink { return e.webHost }
        if e.istOrdnerRef { return "Finder-Ordner" }
        return e.groesseText.isEmpty ? e.endung.uppercased() : e.groesseText
    }

    var body: some View {
        Button { app.zentriere(e.id) } label: {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Design.text.sekundaer).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.name).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                        .lineLimit(1).truncationMode(.middle)
                    Text(unter).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "scope").font(.system(size: 11))
                    .foregroundStyle(Design.akzent).opacity(hover ? 1 : 0)
            }
            .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hover ? Design.hoverFlaeche : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .help("In die Mitte rücken")
    }
}
