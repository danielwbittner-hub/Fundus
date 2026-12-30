import SwiftUI

/// Werkzeug-Dock unten mittig: Dateien · Textfeld · Notizzettel · Link · Mappe · Bereich │ Verbinden │ Widerrufen · Wiederholen.
/// Reihenfolge und Befehle stehen in `Chrome.dockBefehle`; Tooltip (Name + Kürzel) und Symbol kommen aus `Werkzeugbefehl`, das
/// Kürzel aus `Tastenkuerzel` (frei belegbar) – die Kürzel selbst gehören den Menübefehlen (`FundusApp`), nie diesen Knöpfen.
struct WerkzeugDock: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel

    var body: some View {
        HStack(spacing: Chrome.dockAbstand) {
            ForEach(Chrome.dockObjekte) { b in
                if b == .board { BoardKnopf() } else { knopf(b) }
            }
            trenner
            knopf(.verbinden)
            trenner
            knopf(.widerrufen)
            knopf(.wiederholen)
        }
        .padding(Chrome.dockPadding)
        .paneel(in: Kapsel(), dicht: true)   // wie die Kopfleiste: Karten dahinter sollen nicht als Geisterbild durch die Werkzeuge scheinen
        .chromeFlaeche("dock")
    }

    private var trenner: some View {
        Trenner(.vertical, laenge: 20).frame(width: Chrome.dockTrenner)
    }

    private func knopf(_ b: Werkzeugbefehl) -> some View {
        let k = kuerzel.kuerzel(b)
        let modus = b == .verbinden && app.verbindenModus
        return IconKnopf(symbol: b.symbol, titel: titel(b), kuerzel: k.belegt ? k.anzeige : "",
                         groesse: Chrome.dockKnopf, modus: modus) { ausfuehren(b) }
            .disabled((b == .widerrufen && !app.kannUndo) || (b == .wiederholen && !app.kannRedo))
    }

    /// Während „Verbinden“ läuft, nennt der Tooltip den nächsten Schritt (wie die frühere Werkzeugleiste).
    private func titel(_ b: Werkzeugbefehl) -> String {
        guard b == .verbinden, app.verbindenModus else { return b.titel }
        return app.verbindeVon == nil ? "1. Element wählen" : "2. Element wählen"
    }

    private func ausfuehren(_ b: Werkzeugbefehl) {
        switch b {
        case .dateien: app.waehleDateien()
        case .textfeld: app.neueNotiz()
        case .zettel: app.neuerZettel()
        case .link: app.starteLinkEingabe()
        case .ordner: app.neuerOrdner()
        case .bereich: app.neuerRahmen()
        case .board: app.zeigeBoardWahl = true
        case .verbinden: app.verbindungModusUmschalten()
        case .widerrufen: app.rueckgaengig()
        case .wiederholen: app.wiederherstellen()
        default: break
        }
    }
}

/// „Board“: legt ein Kanban-Board auf die Leinwand. Die Wahl öffnet sich auch vom Menü „Objekt“ bzw. per Kürzel (`zeigeBoardWahl`).
private struct BoardKnopf: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel
    @State private var hover = false

    var body: some View {
        let k = kuerzel.kuerzel(.board)
        let form = RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
        return Button { app.zeigeBoardWahl.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: Werkzeugbefehl.board.symbol).font(.system(size: 14, weight: .medium))
                Text("Board").font(Design.schrift.text.weight(.medium))
            }
            .foregroundStyle(app.zeigeBoardWahl ? Design.akzent : (hover ? Design.text.primaer : Design.text.sekundaer))
            .frame(width: Chrome.dockBoardBreite, height: Chrome.dockKnopf.kante)
            .background(form.fill(app.zeigeBoardWahl ? Design.akzentTint : (hover ? Design.hoverFlaeche : Color.clear)))
            .contentShape(form)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .help("Kanban-Board auf die Leinwand legen" + (k.belegt ? "  (\(k.anzeige))" : ""))
        .accessibilityLabel("Kanban-Board auf die Leinwand legen")
        // Das Dock weicht (Board-Ansicht): Die Wahl darf nicht unsichtbar „offen“ bleiben und die Tastatur sperren.
        .onDisappear { app.zeigeBoardWahl = false }
        .popover(isPresented: $app.zeigeBoardWahl, arrowEdge: .top) { BoardWahl(kanban: app.kanban) }
    }
}

private struct BoardWahl: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var kanban: KanbanModell

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if kanban.boards.count > 10 { ScrollView { boardZeilen }.frame(height: 320) } else { boardZeilen }
            if !kanban.boards.isEmpty { Trenner().padding(.vertical, 4) }
            zeile("Neues Board", "plus", "") { lege(kanban.neuesBoard(.einfach)) }
        }
        .padding(8)
        .frame(width: 240)
    }

    private var boardZeilen: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(kanban.boards) { b in zeile(b.name, Kategorie.kanban.symbol, "\(b.offeneKarten) offen") { lege(b.id) } }
        }
    }

    private func lege(_ id: String) {
        app.zeigeBoardWahl = false
        app.legeBoardAufLeinwand(id)
    }

    private func zeile(_ name: String, _ symbol: String, _ zusatz: String, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: symbol).foregroundStyle(Design.text.sekundaer).frame(width: 18)
                Text(name).foregroundStyle(Design.text.primaer).lineLimit(1)
                Spacer(minLength: Design.abstand.s)
                Text(zusatz).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
            }
            .font(Design.schrift.text)
            .padding(.horizontal, 6).frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Kurze Rückmeldung nach Export/Senden/… über dem Dock (verschwindet nach 2,8 s, siehe `HauptAnsicht`).
struct ExportToast: View {
    let meldung: String

    var body: some View {
        HStack(spacing: Design.abstand.s) {
            Image(systemName: "square.and.arrow.up.circle.fill").foregroundStyle(Design.akzent)
            Text(meldung).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                .lineLimit(2).multilineTextAlignment(.leading)
        }
        .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.s)
        .frame(minHeight: Chrome.toastHoehe)
        .frame(maxWidth: Chrome.toastBreite)
        .fixedSize(horizontal: false, vertical: true)
        .paneel(radius: Chrome.toastHoehe / 2, dicht: true)
        .chromeFlaeche("toast")
        .accessibilityElement(children: .combine)
    }
}

/// Solange „Verbinden“ läuft: sichtbarer Hinweis auf den nächsten Schritt (der Dock-Knopf ist zusätzlich gefüllt).
struct VerbindenHinweis: View {
    @EnvironmentObject var app: AppModell

    private var schritt: String { app.verbindeVon == nil ? "1. Element wählen" : "2. Element wählen" }

    var body: some View {
        HStack(spacing: Design.abstand.s) {
            Image(systemName: Werkzeugbefehl.verbinden.symbol).foregroundStyle(Design.akzent)
            Text(schritt).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
            Text("Esc beendet").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
        }
        .padding(.horizontal, Design.abstand.l).frame(height: Chrome.toastHoehe)
        .paneel(in: Kapsel(), dicht: true)
        .chromeFlaeche("hinweis")
        .task(id: schritt) { AccessibilityNotification.Announcement(schritt).post() }   // VoiceOver sagt jeden Schritt an
    }
}
