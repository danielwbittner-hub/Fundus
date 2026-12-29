import SwiftUI

/// „Neu in FUNDUS 1.5“: eine kurze Seite, die ein Nutzer, der FUNDUS schon kennt, nach dem Update genau einmal sieht (Merker
/// `neuInVersionGesehen` in den Einstellungen; neu installierte Apps setzen ihn beim ersten Start gleich). Sie sperrt nichts: Sie erscheint erst,
/// wenn eine Sammlung offen ist und kein anderes Sheet im Weg steht, und lässt sich jederzeit über Hilfe → „Neu in FUNDUS 1.5“ wieder öffnen.
/// Eine neue Version bekommt eine neue `seite` und neue Punkte.
enum NeuInVersion {
    static let seite = "1.5"
    static let schluessel = "neuInVersionGesehen"

    /// Soll die Seite jetzt erscheinen? Ja, solange der gemerkte Stand nicht die aktuelle Seite ist.
    static func faellig(gesehen: String?) -> Bool { gesehen != seite }

    static func gesehen(in d: UserDefaults = .standard) -> String? { d.string(forKey: schluessel) }
    static func merke(in d: UserDefaults = .standard) { d.set(seite, forKey: schluessel) }

    /// Gruppe der Einstellungen, zu der ein Punkt springt. Der Wert ist die `.id(…)` der Gruppe in `EinstellungenView`.
    enum Ziel: String, CaseIterable {
        case sync, darstellung, schnellablage
        var titel: String {
            switch self {
            case .sync: return "Sync & Sicherung"
            case .darstellung: return "Darstellung"
            case .schnellablage: return "Schnellablage"
            }
        }
    }

    struct Punkt: Identifiable {
        let symbol: String
        let titel: String
        let text: String
        var ziel: Ziel? = nil
        var id: String { titel }
    }

    static let neu: [Punkt] = [
        Punkt(symbol: "envelope", titel: "Mails auf die Leinwand",
              text: "Eine Mail aus Apple Mail auf die Leinwand ziehen: Die E-Mail-Karte findet sie auch dann, wenn du sie in ein anderes Postfach legst."),
        Punkt(symbol: "link", titel: "Links auf Leinwände und Bereiche",
              text: "Rechtsklick auf einen Leinwand-Reiter oder Bereich → „Link kopieren“. In Things oder anderswo eingefügt, springt ein Klick genau dorthin."),
        Punkt(symbol: "bell", titel: "Wiedervorlage",
              text: "Rechtsklick auf eine Karte → „Wiedervorlage“. Die Seitenleisten zeigen, was wann wieder ansteht."),
        Punkt(symbol: "paintbrush", titel: "Gestaltung „Schlicht“",
              text: "Papierweiß, Space Grotesk, eckig, feine Linien, wie dwbkd.de. Du schaltest sie in den Einstellungen unter „Darstellung“ ein.",
              ziel: .darstellung),
        Punkt(symbol: "externaldrive", titel: "Zwei Macs: beide aktualisieren",
              text: "Öffne eine Bibliothek nie auf zwei Macs zugleich; beide brauchen FUNDUS \(seite), sonst fehlen auf dem einen Wiedervorlagen und Links.",
              ziel: .sync),
    ]

    /// Vom Nutzer erst einzuschalten (Standard AUS).
    static let optIn: [Punkt] = [
        Punkt(symbol: "tray.and.arrow.down", titel: "Schnellablage",
              text: "⌃⌥⌘F legt markierte Mails oder die offene Seite aus Safari und Chrome auf die Leinwand. Einschalten in den Einstellungen; macOS fragt nach der Erlaubnis.",
              ziel: .schnellablage),
    ]
}

/// Das Sheet „Neu in FUNDUS 1.5“ (Wurzel, `app.zeigeNeu`).
struct NeuInVersionSheet: View {
    @EnvironmentObject var app: AppModell
    @Environment(\.openSettings) private var oeffneEinstellungen

    var body: some View {
        SheetRahmen(symbol: "sparkles", titel: "Neu in FUNDUS \(NeuInVersion.seite)",
                    untertitel: "Das Wichtigste in Kürze.",
                    maxHoehe: SheetHoehe.inhalt(fenster: app.leinwandGroesse, hoechstens: 640)) {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                ForEach(NeuInVersion.neu) { zeile($0) }
                AbschnittsKopf(titel: "Ausgeschaltet, bis du sie einschaltest").padding(.top, Design.abstand.xs)
                ForEach(NeuInVersion.optIn) { zeile($0) }
            }
        } fuss: {
            Text("Später wiederfinden: Menü Hilfe → Neu in FUNDUS \(NeuInVersion.seite).")
                .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
            Spacer()
            Button("Fertig") { app.zeigeNeu = false }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 560)
    }

    private func zeile(_ p: NeuInVersion.Punkt) -> some View {
        InfoZeile(symbol: p.symbol, titel: p.titel, text: p.text) {
            if let z = p.ziel {
                Button {
                    app.einstellungenZiel = z.rawValue
                    oeffneEinstellungen()
                } label: {
                    Label("Einstellungen: \(z.titel)", systemImage: "gearshape")
                }
                .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                .help("Öffnet die Einstellungen bei „\(z.titel)“")
                .padding(.top, Design.abstand.xs)
            }
        }
    }
}
