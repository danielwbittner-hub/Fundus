import SwiftUI

/// „Neu in FUNDUS 1.5.1“: eine kurze Seite, die ein Nutzer, der FUNDUS schon kennt, nach dem Update genau einmal sieht (Merker
/// `neuInVersionGesehen` in den Einstellungen; neu installierte Apps setzen ihn beim ersten Start gleich). Sie sperrt nichts: Sie erscheint erst,
/// wenn eine Sammlung offen ist und kein anderes Sheet im Weg steht, und lässt sich jederzeit über Hilfe → „Neu in FUNDUS 1.5.1“ wieder öffnen.
/// Eine neue Version bekommt eine neue `seite` und neue Punkte.
enum NeuInVersion {
    static let seite = "1.5.1"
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
        Punkt(symbol: "doc.badge.plus", titel: "Dateien hinzufügen",
              text: "Ohne Ziehen: ⌘O, das Menü „Ablage“, das neue Symbol im Dock oder der Knopf auf der leeren Leinwand. Mehrere Dateien liegen nebeneinander."),
        Punkt(symbol: "text.bubble", titel: "Kommentare an Dateikarten",
              text: "Karte wählen, auf die Sprechblase klicken, ↩ sichert. Der Kommentar steht auf der Karte und wird bei der Suche gefunden."),
        Punkt(symbol: "magnifyingglass", titel: "⌘K findet mehr",
              text: "Die Schnellsuche durchsucht jetzt auch Notizzettel, Textfelder und Kommentare. Treffer im Namen stehen vorn."),
        Punkt(symbol: "hare", titel: "Schneller ziehen",
              text: "Viele markierte Karten folgen der Maus jetzt flüssig. ⌘A markiert alles, bei einer Textsuche nur die Treffer."),
        Punkt(symbol: "externaldrive", titel: "Sicherung zurückspielen",
              text: "Geht jetzt direkt in den Einstellungen. An zwei Macs gilt weiter: nie gleichzeitig öffnen, beide brauchen FUNDUS 1.5 oder neuer.",
              ziel: .sync),
        Punkt(symbol: "envelope", titel: "Aus 1.5",
              text: "Mails auf die Leinwand, Links auf Leinwände und Bereiche, Wiedervorlage und die Gestaltung „Schlicht“.",
              ziel: .darstellung),
    ]

    /// Vom Nutzer erst einzuschalten (Standard AUS).
    static let optIn: [Punkt] = [
        Punkt(symbol: "tray.and.arrow.down", titel: "Schnellablage",
              text: "⌃⌥⌘F legt markierte Mails oder die offene Seite aus Safari und Chrome auf die Leinwand. Einschalten in den Einstellungen; macOS fragt nach der Erlaubnis.",
              ziel: .schnellablage),
    ]
}

/// Das Sheet „Neu in FUNDUS 1.5.1“ (Wurzel, `app.zeigeNeu`).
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
