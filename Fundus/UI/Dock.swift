import SwiftUI

/// Werkzeug-Dock unten mittig: Textfeld · Notizzettel · Link · Mappe · Bereich │ Verbinden │ Widerrufen · Wiederholen.
/// Reihenfolge und Befehle stehen in `Chrome.dockBefehle`; Tooltip (Name + Kürzel) und Symbol kommen aus `Werkzeugbefehl`, das
/// Kürzel aus `Tastenkuerzel` (frei belegbar) – die Kürzel selbst gehören den Menübefehlen (`FundusApp`), nie diesen Knöpfen.
struct WerkzeugDock: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel

    var body: some View {
        HStack(spacing: Chrome.dockAbstand) {
            ForEach(Chrome.dockObjekte) { b in knopf(b) }
            trenner
            knopf(.verbinden)
            trenner
            knopf(.widerrufen)
            knopf(.wiederholen)
        }
        .padding(Chrome.dockPadding)
        .paneel(in: Capsule(), dicht: true)   // wie die Kopfleiste: Karten dahinter sollen nicht als Geisterbild durch die Werkzeuge scheinen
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
        case .textfeld: app.neueNotiz()
        case .zettel: app.neuerZettel()
        case .link: app.starteLinkEingabe()
        case .ordner: app.neuerOrdner()
        case .bereich: app.neuerRahmen()
        case .verbinden: app.verbindungModusUmschalten()
        case .widerrufen: app.rueckgaengig()
        case .wiederholen: app.wiederherstellen()
        default: break
        }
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
        .paneel(in: Capsule(), dicht: true)
        .chromeFlaeche("hinweis")
        .task(id: schritt) { AccessibilityNotification.Announcement(schritt).post() }   // VoiceOver sagt jeden Schritt an
    }
}
