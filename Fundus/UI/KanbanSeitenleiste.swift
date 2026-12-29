import SwiftUI

/// Seitenleiste der Board-Ansicht: Boards, Fälliges über alle Boards, verknüpfte Ordner des gezeigten Boards. Breite, Paneel und
/// Einklappen wie die Seitenleiste der Leinwand; beide teilen sich den gemerkten Zustand (`seitenleisteOffen`).
struct KanbanSeitenleiste: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var kanban: KanbanModell
    @AppStorage("seitenleisteOffen") private var offen = true
    @Environment(\.accessibilityReduceMotion) private var reduziert
    @State private var heute = Date()   // neu bei Tageswechsel, sonst bliebe „Fällig“ von gestern stehen

    var body: some View {
        Group { if offen { leiste } else { griff } }
            .chromeFlaeche("seitenleiste")
            .onAppear { heute = Date() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in heute = Date() }
    }

    /// So viel Platz braucht sie links von den Spalten (deren eigener Rand kommt noch dazu).
    static func platz(_ app: AppModell) -> CGFloat {
        let offen = UserDefaults.standard.object(forKey: "seitenleisteOffen") as? Bool ?? true
        return Chrome.seitenspalte(offen: offen, vorhanden: true) + Chrome.abstand
    }

    /// Verknüpfte Ordner des Boards und seiner (nicht archivierten) Karten, jeder Pfad einmal – mit allen Verknüpfungen auf ihn,
    /// weil der Stand („fehlt“, Anzahl) je Verknüpfung bekannt wird.
    static func ordner(_ board: KanbanBoard) -> [[KanbanVerweis]] {
        let alle = (board.verweise + board.spalten.flatMap(\.sichtbare).flatMap(\.verweise)).filter(\.istOrdner)
        var pfade: [String] = [], gruppen: [String: [KanbanVerweis]] = [:]
        for v in alle {
            if gruppen[v.pfad] == nil { pfade.append(v.pfad) }
            gruppen[v.pfad, default: []].append(v)
        }
        return pfade.compactMap { gruppen[$0] }
    }

    /// Wo der Ordner jetzt liegt – dieselbe Suche wie bei Kopf und Karte (Pfad, sonst Lesezeichen).
    static func ort(_ v: KanbanVerweis) -> URL? { v.fundort().map { URL(fileURLWithPath: $0, isDirectory: true) } }

    private func schalte() {
        withAnimation(reduziert ? nil : Design.bewegung.feder) {
            offen.toggle()
            app.objectWillChange.send()   // `KanbanAnsicht` liest `platz`, beobachtet den Schlüssel aber nicht selbst
        }
    }

    private var leiste: some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            kopf
            // Scrollt nur, wenn die Zeilen nicht mehr in die freie Höhe passen (wie die Seitenleiste der Leinwand).
            ViewThatFits(in: .vertical) {
                inhalt
                ScrollView(.vertical, showsIndicators: false) { inhalt.padding(.vertical, Design.abstand.s) }
                    .kantenAusblendung(.vertical, breite: Design.abstand.s)
            }
        }
        .padding(Design.abstand.s)
        .frame(width: Chrome.seitenleisteBreite)
        .paneel(radius: Design.radius.karte, dicht: true)
    }

    private var kopf: some View {
        HStack(spacing: Design.abstand.xs) {
            Image(systemName: "rectangle.split.3x1").font(.system(size: 11, weight: .semibold)).foregroundStyle(Design.text.sekundaer)
                .accessibilityHidden(true)
            Text("Boards").font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.primaer)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Design.abstand.xs)
            MenueKnopf(symbol: "plus", titel: "Neues Board", groesse: .klein) {
                ForEach(KanbanVorlage.allCases) { v in Button(v.titel) { app.neuesKanban(v) } }
                Button("Board mit Projektordner …") { app.boardMitProjektordner() }
            }
            IconKnopf(symbol: "sidebar.left", titel: "Seitenleiste einklappen", groesse: .klein) { schalte() }
        }
        .padding(.leading, 6)
    }

    private var inhalt: some View {
        VStack(alignment: .leading, spacing: 2) {
            boards
            faellig
            WiedervorlagenAbschnitt(titel: "Wiedervorlage – Leinwände", heute: heute)
            verknuepfteOrdner
        }
    }

    private func ueberschrift(_ titel: String) -> some View {
        Text(titel).font(Design.schrift.mikro.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Design.abstand.s).padding(.top, Design.abstand.m).padding(.bottom, Design.abstand.xs)
            .accessibilityAddTraits(.isHeader)
    }

    private var boards: some View {
        ForEach(Array(kanban.boards.enumerated()), id: \.element.id) { i, b in
            KanbanLeistenZeile(aktiv: b.id == kanban.aktiv, aktion: { app.zeigeKanban(b.id) }) {
                HStack(spacing: Design.abstand.s) {
                    // shortcut: Farbe nach Reihenfolge (Boards haben kein Farbfeld); eigenes Feld, sobald die Farbe wählbar sein soll.
                    Circle().fill(Design.objektFarbe(i)).frame(width: 9, height: 9)
                    Text(b.name).font(Design.schrift.text.weight(b.id == kanban.aktiv ? .semibold : .regular))
                        .foregroundStyle(Design.text.primaer).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text("\(b.offeneKarten)").font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)
                }
            }
            .help(b.name)
            .accessibilityLabel("Board \(b.name), \(b.offeneKarten) offen")
        }
    }

    @ViewBuilder private var faellig: some View {
        let karten = kanban.boards.faelligeKarten(heute: heute)
        ueberschrift("Fällig bis \(KanbanFaellig.tagMonat(KanbanFaellig.horizont(heute: heute), heute: heute)) – alle Boards")
        if karten.isEmpty {
            Text("Nichts fällig").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                .padding(.horizontal, Design.abstand.s)
        }
        ForEach(karten) { f in faelligZeile(f) }
    }

    private func faelligZeile(_ f: KanbanFundstelle) -> some View {
        let tag = f.karte.faellig ?? ""
        let status = KanbanFaellig.status(tag, heute: heute)
        let datum = (status == .ueberfaellig ? "seit " : "") + KanbanFaellig.tagMonat(tag, heute: heute)
        let titel = f.karte.titel.isEmpty ? "Ohne Titel" : f.karte.titel
        return KanbanLeistenZeile(aktion: { app.zeigeKarte(board: f.board, karte: f.karte.id) }) {
            HStack(alignment: .top, spacing: Design.abstand.s) {
                Circle().fill(punkt(status)).frame(width: 9, height: 9).padding(.top, 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titel).font(Design.schrift.text).foregroundStyle(Design.text.primaer).lineLimit(1).truncationMode(.tail)
                    HStack(spacing: 0) {
                        Text(f.boardName).lineLimit(1).truncationMode(.tail)
                        Text(" · \(datum)").lineLimit(1).fixedSize()   // gekürzt wird der Board-Name, nie das Datum
                    }
                    .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                }
                Spacer(minLength: 0)
            }
        }
        .help("\(titel) – \(f.boardName)")
        .accessibilityLabel("\(titel), \(f.boardName), \(status == .ueberfaellig ? "überfällig " : "fällig ")\(datum)")
    }

    private func punkt(_ status: KanbanFaellig?) -> Color {
        switch status {
        case .ueberfaellig: return Design.status.fehler
        case .bald: return Design.status.warnung
        default: return Design.status.ok
        }
    }

    @ViewBuilder private var verknuepfteOrdner: some View {
        let gruppen = kanban.board.map(Self.ordner) ?? []
        if !gruppen.isEmpty {
            ueberschrift("Verknüpfte Ordner")
            ForEach(gruppen, id: \.first?.pfad) { gruppe in
                if let v = gruppe.first { ordnerZeile(v, stand: gruppe.compactMap { kanban.verweisStand[$0.id] }) }
            }
        }
    }

    private func ordnerZeile(_ v: KanbanVerweis, stand: [KanbanVerweisStand]) -> some View {
        let fehlt = stand.contains { $0.fehlt }
        let anzahl = stand.compactMap(\.anzahl).first
        return KanbanLeistenZeile(aktion: { zeigeImFinder(v) }) {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: fehlt ? "exclamationmark.triangle" : "folder.fill").font(.system(size: 11))
                    .foregroundStyle(fehlt ? Design.status.warnung : Design.objektFarbe(3)).frame(width: 13)
                Text(v.name).font(Design.schrift.text).foregroundStyle(Design.text.primaer).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if fehlt {
                    Text("fehlt").font(Design.schrift.klein).foregroundStyle(Design.status.warnung)
                } else if let anzahl {
                    Text("\(anzahl)").font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)
                }
            }
        }
        .help("Im Finder zeigen: \(v.pfad)")
        .accessibilityLabel("Ordner \(v.name)" + (fehlt ? ", fehlt" : anzahl.map { ", \($0) Objekte" } ?? ""))
        .accessibilityHint("Zeigt den Ordner im Finder")
    }

    private func zeigeImFinder(_ v: KanbanVerweis) {
        guard let url = Self.ort(v) else { app.exportMeldung = "„\(v.name)“ wurde nicht gefunden."; return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private var griff: some View {
        Button { schalte() } label: {
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Design.text.sekundaer)
                .frame(width: Chrome.griffBreite, height: Chrome.griffHoehe)
                .contentShape(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
                .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .paneel(radius: Design.radius.control)
        .chromeFlaeche("griff")
        .help("Boards einblenden")
        .accessibilityLabel("Boards einblenden")
    }
}

/// Eine klickbare Zeile der Seitenleiste; die aktive ist getönt.
struct KanbanLeistenZeile<Inhalt: View>: View {
    var aktiv = false
    let aktion: () -> Void
    @ViewBuilder let inhalt: () -> Inhalt
    @State private var hover = false

    var body: some View {
        Button(action: aktion) {
            inhalt()
                .padding(.horizontal, Design.abstand.s).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                    .fill(aktiv ? Design.akzentTint : (hover ? Design.hoverFlaeche : Color.clear)))
                .contentShape(Rectangle())
                .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .accessibilityAddTraits(aktiv ? .isSelected : [])
    }
}
