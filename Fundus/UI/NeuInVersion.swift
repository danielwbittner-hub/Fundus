import SwiftUI

/// „Neu in FUNDUS 1.4“: eine kurze Seite, die ein Nutzer, der FUNDUS schon kennt, nach dem Update genau einmal sieht (Merker
/// `neuInVersionGesehen` in den Einstellungen; neu installierte Apps setzen ihn beim ersten Start gleich). Sie sperrt nichts: Sie erscheint erst,
/// wenn eine Sammlung offen ist und kein anderes Sheet im Weg steht, und lässt sich jederzeit über Hilfe → „Neu in FUNDUS 1.4“ wieder öffnen.
/// Eine neue Version bekommt eine neue `seite` und neue Punkte.
enum NeuInVersion {
    static let seite = "1.4"
    static let schluessel = "neuInVersionGesehen"

    /// Soll die Seite jetzt erscheinen? Ja, solange der gemerkte Stand nicht die aktuelle Seite ist.
    static func faellig(gesehen: String?) -> Bool { gesehen != seite }

    static func gesehen(in d: UserDefaults = .standard) -> String? { d.string(forKey: schluessel) }
    static func merke(in d: UserDefaults = .standard) { d.set(seite, forKey: schluessel) }

    /// Gruppe der Einstellungen, zu der ein Punkt springt. Der Wert ist die `.id(…)` der Gruppe in `EinstellungenView`.
    enum Ziel: String, CaseIterable {
        case sync, intelligenz, spotlight
        var titel: String {
            switch self {
            case .sync: return "Sync & Sicherung"
            case .intelligenz: return "Intelligenz & Datenschutz"
            case .spotlight: return "Spotlight & Kurzbefehle"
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
        Punkt(symbol: "rectangle.split.3x1", titel: "Kanban-Boards",
              text: "Spalten und Karten mit Labels, Fälligkeit und Archiv, offline in deiner Bibliothek. Neues Board: das Plus neben den Reitern."),
        Punkt(symbol: "folder", titel: "Ordner und Dateien am Board",
              text: "Projektordner und Dateien an ein Board oder eine Karte hängen. FUNDUS ändert an den Dateien nichts."),
        Punkt(symbol: "rectangle.on.rectangle", titel: "Von der Leinwand aufs Board",
              text: "Rechtsklick auf Datei, Zettel oder Mappe → „Auf Board setzen“. Über das Dock legst du ein Board auch als Objekt auf die Leinwand."),
        Punkt(symbol: "square.and.arrow.up", titel: "Stand weitergeben",
              text: "Im Board oben rechts „…“: die Übersicht als Text kopieren oder die Termine als Kalenderdatei sichern."),
        Punkt(symbol: "link", titel: "Umbenannte Dateien",
              text: "Karten finden Dateien wieder, die du im Finder umbenannt hast."),
        Punkt(symbol: "externaldrive", titel: "Zwei Macs: beide aktualisieren",
              text: "Öffne eine Bibliothek nie auf zwei Macs zugleich; beide brauchen FUNDUS \(seite). "
                  + "Ältere Fassungen zeigen ein Board auf der Leinwand als defekte Dateikarte (dort nicht „Reparieren“).",
              ziel: .sync),
    ]

    /// Seit 1.3, vom Nutzer erst einzuschalten (Standard AUS, rechnet und speichert nur auf diesem Mac).
    static let optIn: [Punkt] = [
        Punkt(symbol: "brain.head.profile", titel: "Bedeutungssuche und Vorschläge",
              text: "Findet Karten mit ähnlicher Bedeutung und schlägt Schlagworte und Kurzbeschreibungen vor. Rechnet nur auf diesem Mac.",
              ziel: .intelligenz),
        Punkt(symbol: "magnifyingglass.circle", titel: "Spotlight und Kurzbefehle",
              text: "Karten und Leinwände in der Spotlight-Suche, Aktionen für Kurzbefehle und Siri. Die Einstellungen nennen genau, was übergeben wird.",
              ziel: .spotlight),
    ]
}

/// Das Sheet „Neu in FUNDUS 1.4“ (Wurzel, `app.zeigeNeu`).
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
