import SwiftUI

/// Die offene Karte rechts neben den Spalten: Titel, Spalte, Fälligkeit, Labels, Checkliste, Notiz, Archivieren/Löschen.
/// Jede Eingabe geht sofort ins Modell (beim Beenden ginge sonst verloren, was noch im Feld steht).
struct KanbanDetail: View {
    @ObservedObject var kanban: KanbanModell
    let board: KanbanBoard
    let karte: KanbanKarte
    @EnvironmentObject private var app: AppModell
    @State private var neuerPunkt = ""
    @State private var labelName = ""
    @State private var labelFarbe = 0
    @FocusState private var feld: Feld?
    private enum Feld { case titel, notiz }

    static let breite: CGFloat = 300

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                HStack(alignment: .top) {
                    TextField("Titel", text: text("titel", \.titel), axis: .vertical)
                        .textFieldStyle(.plain).font(Design.schrift.titel).foregroundStyle(Design.text.primaer)
                        .focused($feld, equals: .titel)
                    IconKnopf(symbol: "xmark", titel: "Schließen", kuerzel: "Esc") { kanban.offeneKarte = nil }
                }
                gruppe("Spalte") {
                    Picker("Spalte", selection: spalte) { ForEach(board.spalten) { Text($0.name).tag($0.id) } }
                        .labelsHidden()
                }
                faelligkeit
                labels
                checkliste
                gruppe("Notiz") {
                    RichNotizEditor(text: text("notiz", \.notiz), befehl: .constant(nil), groesse: 13, farbe: .labelColor,
                                    fokusBeiStart: false, onEnde: { kanban.beendeTextSchritt() },
                                    dateien: { urls in Task { await app.kanbanVerknuepfe(urls, board: board.id, an: .karte(karte.id)) } },
                                    dateiSchwebt: { kanban.schwebt(ueber: .karte(karte.id)).wrappedValue = $0 })
                        .id(karte.id)   // je Karte ein eigenes Feld (mit eigenem Widerrufen)
                        .frame(height: 130)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(Design.hoverFlaeche))
                        .accessibilityLabel("Notiz")
                    ForEach(links(karte.notiz), id: \.self) { l in   // im Feld getippt oder hineingezogen: hier anklickbar
                        Link(l.absoluteString, destination: l).font(Design.schrift.klein).lineLimit(1).truncationMode(.middle)
                    }
                }
                KanbanDetailVerweise(kanban: kanban, karte: karte)
                HStack {
                    Button("Archivieren") {
                        kanban.aendere { $0.aendere(karte: karte.id) { $0.archiviert = true } }
                        kanban.offeneKarte = nil
                    }
                    Spacer()
                    Button("Löschen", role: .destructive) {
                        kanban.aendere { $0.entferne(karte: karte.id) }
                        kanban.offeneKarte = nil
                    }
                }
            }
            .padding(Design.abstand.l)
        }
        .frame(width: Self.breite)
        .frame(maxHeight: .infinity)
        .paneel(dicht: true)
        .overlay(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous)
            .strokeBorder(kanban.ablageZiel == .karte(karte.id) ? Design.akzent : .clear, lineWidth: 2)
            .allowsHitTesting(false))
        .onDrop(of: [.fileURL, .url], isTargeted: kanban.schwebt(ueber: .karte(karte.id))) { app.kanbanNimm($0, an: .karte(karte.id)) }
        .onChange(of: feld) { _, _ in kanban.beendeTextSchritt() }
    }

    private func links(_ text: String) -> [URL] {
        guard text.contains("://"), let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let gefunden = d.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
        return Array(NSOrderedSet(array: gefunden.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") })) as? [URL] ?? []
    }

    private func gruppe<Inhalt: View>(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titel).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
            inhalt()
        }
    }

    private func aendere(_ arbeit: @escaping (inout KanbanKarte) -> Void) {
        kanban.aendere { $0.aendere(karte: karte.id, arbeit) }
    }

    private func text(_ name: String, _ pfad: WritableKeyPath<KanbanKarte, String>) -> Binding<String> {
        Binding(get: { kanban.board?.karte(karte.id)?[keyPath: pfad] ?? "" },
                set: { neu in
                    kanban.aendere(textSchritt: karte.id + "/" + name) { $0.aendere(karte: karte.id) { $0[keyPath: pfad] = neu } }
                })
    }

    private var spalte: Binding<String> {
        Binding(get: { board.ort(karte.id).map { board.spalten[$0.spalte].id } ?? "" },
                set: { neu in
                    kanban.aendere { b in
                        b.verschiebe(karte: karte.id, nach: neu, vor: b.spalten.first { $0.id == neu }?.karten.first?.id)
                    }
                })
    }

    private var faelligkeit: some View {
        gruppe("Fällig") {
            if let tag = karte.faellig {
                HStack {
                    DatePicker("Fällig", selection: Binding(get: { KanbanFaellig.datum(tag) ?? Date() },
                                                            set: { d in aendere { $0.faellig = KanbanFaellig.tag(d) } }),
                               displayedComponents: .date)
                        .labelsHidden()
                    Button("Entfernen") { aendere { $0.faellig = nil } }
                }
            } else {
                Button("Datum setzen") { aendere { $0.faellig = KanbanFaellig.tag(Date()) } }
            }
        }
    }

    private var labels: some View {
        gruppe("Labels") {
            if !board.labels.isEmpty {
                FlussLayout(abstand: 6) {
                    ForEach(board.labels) { l in
                        let an = karte.labels.contains(l.id)
                        Button { aendere { if an { $0.labels.remove(l.id) } else { $0.labels.insert(l.id) } } } label: {
                            Chip(l.name, symbol: an ? "checkmark" : nil,
                                 stil: an ? .farbe(Design.objektFarbe(l.farbe)) : .neutral)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(an ? .isSelected : [])
                        .contextMenu { Button("Label „\(l.name)“ löschen", role: .destructive) { kanban.aendere { $0.entferne(label: l.id) } } }
                    }
                }
            }
            HStack(spacing: 4) {
                TextField("Neues Label", text: $labelName).textFieldStyle(.roundedBorder).font(Design.schrift.klein)
                    .onSubmit(neuesLabel)
                ForEach(Design.objektFarben.indices, id: \.self) { i in
                    Button { labelFarbe = i } label: {
                        Circle().fill(Design.objektFarbe(i)).frame(width: 13, height: 13)
                            .overlay(Circle().strokeBorder(Design.text.primaer, lineWidth: labelFarbe == i ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .help(Design.objektNamen[i])
                    .accessibilityLabel(Design.objektNamen[i])
                    .accessibilityAddTraits(labelFarbe == i ? .isSelected : [])
                }
            }
        }
    }

    private func neuesLabel() {
        let name = labelName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let label = KanbanLabel(name: name, farbe: labelFarbe)
        kanban.aendere { $0.labels.append(label); $0.aendere(karte: karte.id) { $0.labels.insert(label.id) } }
        labelName = ""
    }

    private var checkliste: some View {
        gruppe("Checkliste") {
            ForEach(Array(karte.notiz.components(separatedBy: "\n").enumerated()), id: \.offset) { i, zeile in
                if let (an, rest) = NotizInhalt.checkliste(zeile) {
                    Button { if let neu = NotizInhalt.abgehakt(karte.notiz, zeile: i) { aendere { $0.notiz = neu } } } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Image(systemName: an ? "checkmark.square.fill" : "square").foregroundStyle(an ? Design.akzent : Design.text.sekundaer)
                            Text(rest).strikethrough(an).font(Design.schrift.text).foregroundStyle(Design.text.primaer)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(an ? "erledigt" : "offen")
                }
            }
            TextField("Punkt hinzufügen", text: $neuerPunkt).textFieldStyle(.roundedBorder).font(Design.schrift.klein)
                .onSubmit {
                    let punkt = neuerPunkt.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !punkt.isEmpty else { return }
                    aendere { $0.notiz += ($0.notiz.isEmpty || $0.notiz.hasSuffix("\n") ? "" : "\n") + "- [ ] " + punkt }
                    neuerPunkt = ""
                }
        }
    }
}

/// Alle archivierten Karten des Boards: zurückholen oder endgültig entfernen (beides widerrufbar, solange das Board offen ist).
struct KanbanArchiv: View {
    @ObservedObject var kanban: KanbanModell

    var body: some View {
        let karten = (kanban.board?.spalten ?? []).flatMap { s in s.karten.filter(\.archiviert).map { (s.name, $0) } }
        Group {
            if karten.isEmpty {
                LeerZustand(symbole: ["archivebox"], titel: "Archiv ist leer",
                            hinweis: "Archivierte Karten dieses Boards stehen hier.", groesse: .kompakt)
                    .padding(Design.abstand.l)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Design.abstand.s) {
                        ForEach(karten, id: \.1.id) { spalte, k in
                            HStack(spacing: Design.abstand.s) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(k.titel).font(Design.schrift.text).foregroundStyle(Design.text.primaer).lineLimit(2)
                                    Text(spalte).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                                }
                                Spacer(minLength: 0)
                                IconKnopf(symbol: "arrow.uturn.backward", titel: "Zurückholen") {
                                    kanban.aendere { $0.aendere(karte: k.id) { $0.archiviert = false } }
                                }
                                IconKnopf(symbol: "trash", titel: "Löschen") { kanban.aendere { $0.entferne(karte: k.id) } }
                            }
                        }
                    }
                    .padding(Design.abstand.m)
                }
                .frame(maxHeight: 360)
            }
        }
        .frame(width: 320)
    }
}
