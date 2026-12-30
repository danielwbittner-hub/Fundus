import SwiftUI

/// Ein Kanban-Board: Kopfzeile (Name, Zähler, Filter, Archiv), darunter die Spalten, rechts die offene Karte. Karten bewegt eine
/// eigene Ziehgeste (kein Text-Drag: die Leinwand dahinter nähme Text an, und das Board auf der Leinwand braucht später dieselbe).
/// shortcut: beim Ziehen scrollt nichts mit; nachrüsten, sobald Spalten oder Boards regelmäßig größer als das Fenster sind.
struct KanbanAnsicht: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var kanban: KanbanModell
    @State private var zug: Zug?
    @State private var archivOffen = false
    @State private var umbenennen = false
    @State private var entwurf = ""
    @FocusState private var nameFokus: Bool

    static let raum = "kanban"
    static let spaltenBreite: CGFloat = 268
    static let spaltenGrund = Color.dynamisch(hell: 0xECEBE5, dunkel: 0x1E1E21)

    struct Zug: Equatable {
        let karte: String
        let griff: CGSize       // vom Zeiger zur linken oberen Ecke der Karte
        let breite: CGFloat
        var punkt: CGPoint
        var ziel: KanbanZiel?
    }

    var body: some View {
        Group {
            if let board = kanban.board {
                VStack(alignment: .leading, spacing: Design.abstand.m) {
                    kopf(board)   // über die ganze Breite: neben der offenen Karte würde der Name abgeschnitten
                    HStack(alignment: .top, spacing: Design.abstand.s) {
                        spalten(board)
                        if let id = kanban.offeneKarte, let karte = board.karte(id) {
                            KanbanDetail(kanban: kanban, board: board, karte: karte).id(id)
                                .padding(.trailing, Chrome.rand)
                        }
                    }
                }
                // Der Sync-Hinweis steht an derselben Stelle wie die Kopfzeile: ihm Platz lassen.
                .padding(.top, Chrome.kontextOben + (app.syncMeldungen.isEmpty ? 0 : Chrome.bannerHoehe + Chrome.abstand))
                .padding(.leading, KanbanSeitenleiste.platz(app))
                .padding(.bottom, Chrome.untenFrei)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .topLeading) { geist(board) }
                .coordinateSpace(name: Self.raum)
                .meldeRahmen("board", in: .global)   // Ursprung des Boards im Fenster (Selbsttest „Ziehen“)
                .onPreferenceChange(KanbanRahmen.self) { kanban.rahmen = $0 }
                .task(id: board.alleVerweise) { kanban.sehNach(board.alleVerweise) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    kanban.sehNach(kanban.board?.alleVerweise ?? [])
                }
            }
        }
        .background(Design.leinwand.ignoresSafeArea())
        .onChange(of: kanban.aktiv) { _, _ in zug = nil; umbenennen = false; archivOffen = false }
    }

    // MARK: Kopfzeile

    private func kopf(_ board: KanbanBoard) -> some View {
        ViewThatFits(in: .horizontal) {
            kopfZeile(board, mitVerweisen: true)
            VStack(alignment: .leading, spacing: Design.abstand.s) {
                kopfZeile(board, mitVerweisen: false)
                KanbanKopfVerweise(kanban: kanban, board: board)
            }
        }
        .padding(.horizontal, Chrome.rand)
    }

    private func kopfZeile(_ board: KanbanBoard, mitVerweisen: Bool) -> some View {
        let ueber = board.ueberfaellige()
        return HStack(spacing: Design.abstand.s) {
            if umbenennen {
                TextField("Name", text: $entwurf).textFieldStyle(.plain).font(Design.schrift.ueberschrift)
                    .focused($nameFokus).frame(width: 260)
                    .onSubmit { app.benenneKanban(board.id, entwurf); umbenennen = false }
                    .onExitCommand { umbenennen = false }
            } else {
                Text(board.name).font(Design.schrift.ueberschrift).foregroundStyle(Design.text.primaer).lineLimit(1)
                    .onTapGesture(count: 2) { entwurf = board.name; umbenennen = true; DispatchQueue.main.async { nameFokus = true } }
                    .help("Doppelklick: umbenennen")
                    .accessibilityAddTraits(.isHeader)
            }
            Chip("\(board.offeneKarten) offen")
            if ueber > 0 { Chip("\(ueber) überfällig", stil: .fehler) }
            if mitVerweisen { KanbanKopfVerweise(kanban: kanban, board: board) }
            Spacer(minLength: Design.abstand.m)
            filter(board)
            let archiviert = board.spalten.flatMap(\.karten).filter(\.archiviert).count
            IconKnopf(symbol: "archivebox", titel: "Archiv (\(archiviert))", aktiv: archivOffen) { archivOffen.toggle() }
                .popover(isPresented: $archivOffen, arrowEdge: .bottom) { KanbanArchiv(kanban: kanban) }
            MenueKnopf(symbol: "ellipsis", titel: "Board „\(board.name)“") { KanbanBoardAktionen(app: app, board: board) }
        }
    }

    private func filter(_ board: KanbanBoard) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease").font(.system(size: 11, weight: .semibold)).foregroundStyle(Design.text.sekundaer)
            TextField("Filtern …", text: $kanban.filterText).textFieldStyle(.plain).font(Design.schrift.text)
                .frame(minWidth: 60, idealWidth: 150, maxWidth: 150)   // im schmalen Fenster gibt das Feld nach, bevor der Name gekürzt wird
                .onExitCommand { kanban.filterText = "" }
            if !board.labels.isEmpty {
                Menu {
                    Picker("Label", selection: $kanban.filterLabel) {
                        Text("Alle Labels").tag(String?.none)
                        ForEach(board.labels) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                } label: {
                    Text(board.labels.first { $0.id == kanban.filterLabel }?.name ?? "Alle Labels").font(Design.schrift.klein)
                }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel("Nach Label filtern")
            }
        }
        .padding(.horizontal, Design.abstand.m).frame(height: 30)
        .background(Kapsel().fill(Design.hoverFlaeche))
    }

    // MARK: Spalten

    private func spalten(_ board: KanbanBoard) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Design.abstand.m) {
                ForEach(board.spalten) { s in
                    KanbanSpaltenAnsicht(kanban: kanban, board: board, spalte: s, zug: zug,
                                         ziehe: ziehe, lasseLos: lasseLos)
                }
                neueSpalte
            }
            .padding(.horizontal, Chrome.rand).padding(.bottom, 2)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .meldeRahmen("sicht")   // sichtbarer Ausschnitt: nur darin gibt es ein Ziel
    }

    @ViewBuilder private var neueSpalte: some View {
        if kanban.eingabe == .spalte {
            KanbanEingabeFeld(platzhalter: "Name der Spalte", fertig: { kanban.eingabe = nil }) { name in
                kanban.aendere { $0.spalten.append(KanbanSpalte(name: name)) }
                kanban.eingabe = nil
            }
            .frame(width: Self.spaltenBreite)
        } else {
            Button { kanban.eingabe = .spalte } label: {
                Label("Spalte", systemImage: "plus").font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                    .padding(.horizontal, Design.abstand.l).frame(height: 36)
                    .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                        .strokeBorder(Design.kontur, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Neue Spalte")
        }
    }

    // MARK: Ziehen

    private func ziehe(_ karte: String, _ wert: DragGesture.Value) {
        if zug?.karte != karte {
            guard let r = kanban.rahmen[karte] else { return }
            zug = Zug(karte: karte, griff: CGSize(width: r.minX - wert.startLocation.x, height: r.minY - wert.startLocation.y),
                      breite: r.width, punkt: wert.location)
        }
        zug?.punkt = wert.location
        zug?.ziel = kanban.board?.zugZiel(wert.location, ohne: karte, rahmen: kanban.rahmen, passt: kanban.passt)
    }

    private func lasseLos() {
        if let z = zug, let ziel = z.ziel { kanban.aendere { $0.verschiebe(karte: z.karte, nach: ziel.spalte, vor: ziel.vor) } }
        zug = nil
    }

    @ViewBuilder private func geist(_ board: KanbanBoard) -> some View {
        if let z = zug, let karte = board.karte(z.karte) {
            KanbanKartenInhalt(karte: karte, board: board, erledigt: false)
                .frame(width: z.breite)
                .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                .rotationEffect(.degrees(1.5))
                .offset(x: z.punkt.x + z.griff.width, y: z.punkt.y + z.griff.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Rahmen der Spalten und Karten

struct KanbanRahmen: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

private extension View {
    func meldeRahmen(_ id: String, in raum: CoordinateSpace = .named(KanbanAnsicht.raum)) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: KanbanRahmen.self, value: [id: g.frame(in: raum)])
        })
    }
}

// MARK: - Spalte

private struct KanbanSpaltenAnsicht: View {
    @ObservedObject var kanban: KanbanModell
    let board: KanbanBoard
    let spalte: KanbanSpalte
    let zug: KanbanAnsicht.Zug?
    let ziehe: (String, DragGesture.Value) -> Void
    let lasseLos: () -> Void
    @EnvironmentObject private var app: AppModell
    @State private var umbenennen = false
    @State private var entwurf = ""
    @State private var loeschFrage = false
    @FocusState private var fokus: Bool

    var body: some View {
        let karten = spalte.sichtbare.filter(kanban.passt)
        let ziel = zug?.ziel?.spalte == spalte.id ? zug?.ziel : nil
        let dateiZiel = kanban.ablageZiel == .spalte(spalte.id)
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            kopf(karten.count)
            if kanban.eingabe == .karte(spalte: spalte.id) {
                KanbanEingabeFeld(platzhalter: "Neue Karte", fertig: { kanban.eingabe = nil }) { titel in
                    kanban.neueKarte(titel, in: spalte.id)
                }
            }
            ScrollView(.vertical) {
                VStack(spacing: 6) {
                    ForEach(karten) { k in
                        if ziel?.vor == k.id { luecke }
                        karte(k)
                    }
                    if ziel != nil, ziel?.vor == nil { luecke }
                    if dateiZiel {
                        luecke.overlay(Text("Neue Karte").font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent))
                    }
                }
                .padding(.bottom, 2)
            }
        }
        .padding(Design.abstand.s)
        .frame(width: KanbanAnsicht.spaltenBreite)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous).fill(KanbanAnsicht.spaltenGrund))
        .overlay(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous)
            .strokeBorder(ziel != nil || dateiZiel ? Design.akzent : Design.kontur, lineWidth: dateiZiel ? 2 : 1))
        .meldeRahmen("s" + spalte.id)
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url], isTargeted: kanban.schwebt(ueber: .spalte(spalte.id))) { app.kanbanNimm($0, an: .spalte(spalte.id)) }
        .alert("Spalte löschen?", isPresented: $loeschFrage) {
            Button("Löschen", role: .destructive) { loesche() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            let archiviert = spalte.karten.filter(\.archiviert).count
            Text("„\(spalte.name)“ enthält \(spalte.karten.count == 1 ? "1 Karte" : "\(spalte.karten.count) Karten")"
                 + (archiviert > 0 ? " (davon \(archiviert) archiviert)" : "")
                 + ". Spalte und Karten werden gelöscht. Mit ⌘Z holst du sie zurück, solange das Board geöffnet bleibt.")
        }
    }

    private func loesche() { kanban.aendere { $0.spalten.removeAll { $0.id == spalte.id } } }

    private var luecke: some View {
        RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
            .fill(Design.akzentTint)
            .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                .strokeBorder(Design.akzent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
            .frame(height: 36)
            .accessibilityHidden(true)
    }

    private func karte(_ k: KanbanKarte) -> some View {
        let dateiZiel = kanban.ablageZiel == .karte(k.id)
        return KanbanKartenInhalt(karte: k, board: board, erledigt: spalte.erledigt, ablegen: dateiZiel)
            .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                .strokeBorder(kanban.offeneKarte == k.id || dateiZiel ? Design.akzent : .clear, lineWidth: dateiZiel ? 2.5 : 1.5))
            .opacity(zug?.karte == k.id ? 0.35 : 1)
            .meldeRahmen(k.id)
            .contentShape(Rectangle())
            .onDrop(of: [.fileURL, .url], isTargeted: kanban.schwebt(ueber: .karte(k.id))) { app.kanbanNimm($0, an: .karte(k.id)) }
            .onTapGesture { kanban.offeneKarte = k.id }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(KanbanAnsicht.raum))
                .onChanged { ziehe(k.id, $0) }
                .onEnded { _ in lasseLos() })
            .contextMenu {
                Button("Öffnen") { kanban.offeneKarte = k.id }
                Menu("Verschieben nach") {
                    ForEach(board.spalten.filter { $0.id != spalte.id }) { s in
                        Button(s.name) { kanban.aendere { $0.verschiebe(karte: k.id, nach: s.id, vor: s.karten.first?.id) } }
                    }
                }
                KanbanKartenAktionen(kanban: kanban, board: board, karte: k)
                Divider()
                Button("Archivieren") { kanban.aendere { $0.aendere(karte: k.id) { $0.archiviert = true } } }
                Button("Löschen", role: .destructive) { kanban.aendere { $0.entferne(karte: k.id) } }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { kanban.offeneKarte = k.id }
    }

    private func kopf(_ anzahl: Int) -> some View {
        HStack(spacing: 2) {
            if umbenennen {
                TextField("Name", text: $entwurf).textFieldStyle(.plain).font(Design.schrift.text.weight(.semibold))
                    .focused($fokus)
                    .onSubmit { benenne() }
                    .onExitCommand { umbenennen = false }
            } else {
                Text(spalte.name).font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer).lineLimit(1)
                    .onTapGesture(count: 2) { starte() }
                    .accessibilityAddTraits(.isHeader)
                Text("\(anzahl)").font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer).padding(.leading, 4)
            }
            Spacer(minLength: 0)
            IconKnopf(symbol: "plus", titel: "Neue Karte in „\(spalte.name)“") { kanban.eingabe = .karte(spalte: spalte.id) }
            MenueKnopf(symbol: "ellipsis", titel: "Spalte „\(spalte.name)“") {
                Button("Umbenennen") { starte() }
                Menu("Sortieren") {
                    ForEach(KanbanSortierung.allCases) { art in
                        Button(art.titel) { kanban.aendere { $0.sortiere(spalte: spalte.id, nach: art) } }
                    }
                }
                Button("Nach links") { kanban.aendere { $0.verschiebe(spalte: spalte.id, um: -1) } }
                    .disabled(board.spalten.first?.id == spalte.id)
                Button("Nach rechts") { kanban.aendere { $0.verschiebe(spalte: spalte.id, um: 1) } }
                    .disabled(board.spalten.last?.id == spalte.id)
                Toggle("Fertig-Spalte (gedimmt)", isOn: Binding(get: { spalte.erledigt }, set: { an in
                    kanban.aendere { b in
                        if let i = b.spalten.firstIndex(where: { $0.id == spalte.id }) { b.spalten[i].erledigt = an }
                    }
                }))
                Divider()
                // Auch eine leer aussehende Spalte kann archivierte Karten enthalten.
                Button(spalte.karten.isEmpty ? "Spalte löschen" : "Spalte löschen …", role: .destructive) {
                    if spalte.karten.isEmpty { loesche() } else { loeschFrage = true }
                }
            }
        }
        .padding(.leading, 4)
    }

    private func starte() {
        entwurf = spalte.name
        umbenennen = true
        DispatchQueue.main.async { fokus = true }
    }

    private func benenne() {
        let name = entwurf.trimmingCharacters(in: .whitespacesAndNewlines)
        umbenennen = false
        guard !name.isEmpty else { return }
        kanban.aendere { b in
            if let i = b.spalten.firstIndex(where: { $0.id == spalte.id }) { b.spalten[i].name = name }
        }
    }
}

// MARK: - Eingabefeld

/// Feld für eine neue Karte oder Spalte: Return legt an und lässt es offen (mehrere nacheinander), Esc oder leeres Return schließt.
private struct KanbanEingabeFeld: View {
    let platzhalter: String
    let fertig: () -> Void
    let anlegen: (String) -> Void
    @State private var text = ""
    @FocusState private var fokus: Bool

    var body: some View {
        TextField(platzhalter, text: $text).textFieldStyle(.plain).font(Design.schrift.text)
            .padding(Design.abstand.s)
            .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(Design.erhoeht))
            .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).strokeBorder(Design.fokus))
            .focused($fokus)
            .onAppear { DispatchQueue.main.async { fokus = true } }
            .onSubmit {
                let sauber = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if sauber.isEmpty { return fertig() }
                anlegen(sauber)
                text = ""
                DispatchQueue.main.async { fokus = true }
            }
            .onExitCommand(perform: fertig)
    }
}

// MARK: - Karte

struct KanbanKartenInhalt: View {
    let karte: KanbanKarte
    let board: KanbanBoard
    let erledigt: Bool
    var ablegen = false   // Dateien aus dem Finder schweben darüber

    var body: some View {
        let dateien = karte.verweise.filter { !$0.istOrdner }.count
        let labels = board.labels.filter { karte.labels.contains($0.id) }
        let check = karte.checkliste
        VStack(alignment: .leading, spacing: 6) {
            if !labels.isEmpty {
                FlussLayout(abstand: 4) {
                    ForEach(labels) { Chip($0.name, stil: .farbe(Design.objektFarbe($0.farbe)), groesse: .klein) }
                }
            }
            Text(karte.titel.isEmpty ? "Ohne Titel" : karte.titel)
                .font(Design.schrift.text)
                .foregroundStyle(erledigt || karte.titel.isEmpty ? Design.text.sekundaer : Design.text.primaer)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            KanbanKartenVerweise(karte: karte)
            if ablegen {
                Label("Ordner oder Datei hier ablegen", systemImage: "folder.badge.plus")
                    .font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Design.abstand.s)
                    .background(RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous).fill(Design.akzentTint))
                    .overlay(RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous)
                        .strokeBorder(Design.akzent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
            }
            if karte.faellig != nil || check.gesamt > 0 || !karte.notiz.isEmpty || dateien > 0 {
                HStack(spacing: 6) {
                    if let tag = karte.faellig {
                        Chip(KanbanFaellig.kurz(tag), symbol: "calendar", stil: stil(tag), groesse: .klein)
                    }
                    if check.gesamt > 0 {
                        Chip("\(check.fertig)/\(check.gesamt)", symbol: "checklist",
                             stil: check.fertig == check.gesamt ? .ok : .neutral, groesse: .klein)
                    } else if !karte.notiz.isEmpty {
                        Image(systemName: "text.alignleft").font(.system(size: 10)).foregroundStyle(Design.text.sekundaer)
                            .accessibilityLabel("Hat eine Notiz")
                    }
                    if dateien > 0 {
                        HStack(spacing: 3) { Image(systemName: "doc"); Text("\(dateien)") }
                            .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(dateien == 1 ? "1 Datei" : "\(dateien) Dateien")
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, Design.abstand.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(Design.erhoeht))
        .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).strokeBorder(Design.kontur))
        .opacity(erledigt ? 0.75 : 1)
    }

    private func stil(_ tag: String) -> Chip.Stil {
        if erledigt { return .neutral }
        switch KanbanFaellig.status(tag) {
        case .ueberfaellig: return .fehler
        case .bald: return .warnung
        default: return .neutral
        }
    }
}

// MARK: - Dock

/// Ersetzt im Board das Werkzeug-Dock der Leinwand: Karte, Spalte │ Widerrufen, Wiederholen.
struct KanbanDock: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel
    @ObservedObject var kanban: KanbanModell

    var body: some View {
        let zurueck = kuerzel.kuerzel(.widerrufen), vor = kuerzel.kuerzel(.wiederholen)
        HStack(spacing: Chrome.dockAbstand) {
            IconKnopf(symbol: "plus.rectangle", titel: "Neue Karte", groesse: Chrome.dockKnopf) {
                if let s = kanban.board?.spalten.first { kanban.eingabe = .karte(spalte: s.id) }
            }
            .disabled(kanban.board?.spalten.isEmpty ?? true)
            IconKnopf(symbol: "rectangle.split.3x1", titel: "Neue Spalte", groesse: Chrome.dockKnopf) { kanban.eingabe = .spalte }
            IconKnopf(symbol: "folder.badge.plus", titel: "Ordner verknüpfen", groesse: Chrome.dockKnopf) {
                app.waehleKanbanVerweise(ordner: true, an: .board)
            }
            Trenner(.vertical, laenge: 20).frame(width: Chrome.dockTrenner)
            IconKnopf(symbol: Werkzeugbefehl.widerrufen.symbol, titel: Werkzeugbefehl.widerrufen.titel,
                      kuerzel: zurueck.belegt ? zurueck.anzeige : "", groesse: Chrome.dockKnopf) { app.rueckgaengig() }
                .disabled(!kanban.kannUndo)
            IconKnopf(symbol: Werkzeugbefehl.wiederholen.symbol, titel: Werkzeugbefehl.wiederholen.titel,
                      kuerzel: vor.belegt ? vor.anzeige : "", groesse: Chrome.dockKnopf) { app.wiederherstellen() }
                .disabled(!kanban.kannRedo)
        }
        .padding(Chrome.dockPadding)
        .paneel(in: Kapsel(), dicht: true)
        .chromeFlaeche("dock")
    }
}
