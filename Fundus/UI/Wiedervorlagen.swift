import SwiftUI

/// Untermenü „Wiedervorlage“ im Rechtsklick einer Karte.
struct WiedervorlageMenue: View {
    let app: AppModell
    let e: Eintrag

    var body: some View {
        Menu("Wiedervorlage") { WiedervorlageWahl(app: app, ids: [e.id], mitDatum: e.wiedervorlage != nil) }
    }
}

/// Die Einträge dieses Menüs – für eine Karte oder alle markierten.
struct WiedervorlageWahl: View {
    let app: AppModell
    let ids: [Int]
    let mitDatum: Bool

    var body: some View {
        Button("Morgen") { app.setzeWiedervorlage(ids, in: DateComponents(day: 1)) }
        Button("In 3 Tagen") { app.setzeWiedervorlage(ids, in: DateComponents(day: 3)) }
        Button("In 1 Woche") { app.setzeWiedervorlage(ids, in: DateComponents(day: 7)) }
        Button("In 2 Wochen") { app.setzeWiedervorlage(ids, in: DateComponents(day: 14)) }
        Button("In 1 Monat") { app.setzeWiedervorlage(ids, in: DateComponents(month: 1)) }
        Button("Datum wählen…") { app.waehleWiedervorlage(ids) }
        if mitDatum {
            Divider()
            Button("Erledigt (Datum entfernen)") { app.setzeWiedervorlage(ids, nil) }
        }
    }
}

private func wiedervorlageFarbe(_ tag: String, heute: Date) -> Color {
    switch KanbanFaellig.status(tag, heute: heute) {
    case .ueberfaellig: return Design.status.fehler
    case .bald: return Design.status.warnung
    default: return Design.status.ok
    }
}

/// Datumsschild unten an der Karte.
struct WiedervorlageSchild: View {
    let tag: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "bell.fill").foregroundStyle(wiedervorlageFarbe(tag, heute: Date()))
            Text(KanbanFaellig.tagMonat(tag, heute: Date())).foregroundStyle(Design.text.primaer)
        }
        .font(Design.schrift.mikro.weight(.semibold))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Kapsel().fill(Design.flaeche))
        .overlay(Kapsel().strokeBorder(wiedervorlageFarbe(tag, heute: Date()), lineWidth: 1))
        .fixedSize()
        .help("Wiedervorlage am \(KanbanFaellig.kurz(tag))")
    }
}

/// Wiedervorlagen als Abschnitt einer Seitenleiste: die fälligen offen, die späteren auf Klick. Ohne Daten unsichtbar.
struct WiedervorlagenAbschnitt: View {
    @EnvironmentObject var app: AppModell
    var titel = "Wiedervorlage"
    var heute = Date()
    @State private var spaetereOffen = false

    var body: some View {
        let alle = app.alleWiedervorlagen()
        let bis = KanbanFaellig.horizont(heute: heute)
        let faellig = alle.filter { $0.tag <= bis }, spaeter = alle.filter { $0.tag > bis }
        if !alle.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(Design.schrift.mikro.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
                    .padding(.horizontal, Design.abstand.s).padding(.top, Design.abstand.xs)
                    .accessibilityAddTraits(.isHeader)
                ForEach(faellig) { w in zeile(w) }
                if !spaeter.isEmpty {
                    Button { spaetereOffen.toggle() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: spaetereOffen ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                            Text("Später (\(spaeter.count))")
                        }
                        .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                        .padding(.horizontal, Design.abstand.s).padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Spätere Wiedervorlagen, \(spaeter.count)")
                    .accessibilityValue(spaetereOffen ? "aufgeklappt" : "zugeklappt")
                    if spaetereOffen { ForEach(spaeter) { w in zeile(w) } }
                }
            }
            .padding(.bottom, Design.abstand.s)
        }
    }

    private func zeile(_ w: Wiedervorlage) -> some View {
        let datum = (KanbanFaellig.status(w.tag, heute: heute) == .ueberfaellig ? "seit " : "") + KanbanFaellig.tagMonat(w.tag, heute: heute)
        let leinwand = app.boards.first { $0.id == w.board }?.name ?? ""
        return KanbanLeistenZeile(aktion: { app.springeZu(karte: w.id, board: w.board) }) {
            HStack(alignment: .top, spacing: Design.abstand.s) {
                Circle().fill(wiedervorlageFarbe(w.tag, heute: heute)).frame(width: 9, height: 9).padding(.top, 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.name).font(Design.schrift.text).foregroundStyle(Design.text.primaer).lineLimit(1).truncationMode(.tail)
                    HStack(spacing: 0) {
                        Text(leinwand).lineLimit(1).truncationMode(.tail)
                        Text(" · \(datum)").lineLimit(1).fixedSize()
                    }
                    .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                }
                Spacer(minLength: 0)
            }
        }
        .help("\(w.name) – \(leinwand)")
        .accessibilityLabel("Wiedervorlage \(w.name), \(leinwand), \(datum)")
    }
}
