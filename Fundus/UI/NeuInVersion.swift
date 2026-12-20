import SwiftUI

/// „Neu in FUNDUS 1.3“: eine kurze Seite, die ein Nutzer, der FUNDUS schon kennt, nach dem Update genau einmal sieht (Merker
/// `neuInVersionGesehen` in den Einstellungen; neu installierte Apps setzen ihn beim ersten Start gleich). Sie sperrt nichts: Sie erscheint erst,
/// wenn eine Sammlung offen ist und kein anderes Sheet im Weg steht, und lässt sich jederzeit über Hilfe → „Neu in FUNDUS 1.3“ wieder öffnen.
/// Eine neue Version bekommt eine neue `seite` und neue Punkte.
enum NeuInVersion {
    static let seite = "1.3"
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
        Punkt(symbol: "circle.lefthalf.filled", titel: "Neue Oberfläche",
              text: "Ruhige Arbeitsfläche in Hell und Dunkel, Werkzeug-Dock unten, einklappbare Seitenleiste (⌃⌘S)."),
        Punkt(symbol: "tray.full", titel: "Sammlungen, Aktivität und Versionen",
              text: "Regeln wie „Schlagwort kunde, länger als ein Jahr unberührt“ sammeln Karten über alle Leinwände; dazu Aktivität "
                  + "und Fassungen wie v1, v2, final (⌘1 bis ⌘3)."),
        Punkt(symbol: "play.rectangle", titel: "Präsentation",
              text: "Die Bereiche einer Leinwand als Folien im Vollbild: Ansicht → Präsentation starten (⌘⌥P). Mit „?“ zeigt sie ihre Tasten."),
        Punkt(symbol: "square.and.arrow.up", titel: "HTML-Paket zum Weitergeben",
              text: "Eine Leinwand als Ordner mit einem Betrachter, der in jedem Browser läuft, auch ohne FUNDUS: Datei → Exportieren → Als HTML-Paket."),
        Punkt(symbol: "externaldrive", titel: "Sync-Schutz",
              text: "FUNDUS warnt bei Konfliktkopien und bei einer Bibliothek, die auf einem anderen Mac offen ist. "
                  + "Öffne sie nie auf zwei Macs zugleich; beide brauchen FUNDUS \(seite). Die Sperrdatei nennt nur den Computernamen, keinen Kontonamen.",
              ziel: .sync),
    ]

    /// Neu, aber vom Nutzer erst einzuschalten (Standard AUS, rechnet und speichert nur auf diesem Mac).
    static let optIn: [Punkt] = [
        Punkt(symbol: "brain.head.profile", titel: "Bedeutungssuche und Vorschläge",
              text: "Findet Karten mit ähnlicher Bedeutung und schlägt Schlagworte und Kurzbeschreibungen vor. Rechnet nur auf diesem Mac.",
              ziel: .intelligenz),
        Punkt(symbol: "magnifyingglass.circle", titel: "Spotlight und Kurzbefehle",
              text: "Karten und Leinwände in der Spotlight-Suche, Aktionen für Kurzbefehle und Siri. Die Einstellungen nennen genau, was übergeben wird.",
              ziel: .spotlight),
    ]
}

/// Das Sheet „Neu in FUNDUS 1.3“ (Wurzel, `app.zeigeNeu`).
struct NeuInVersionSheet: View {
    @EnvironmentObject var app: AppModell
    @Environment(\.openSettings) private var oeffneEinstellungen

    var body: some View {
        SheetRahmen(symbol: "sparkles", titel: "Neu in FUNDUS \(NeuInVersion.seite)",
                    untertitel: "Das Wichtigste in Kürze. Zwei Funktionen sind noch ausgeschaltet.",
                    maxHoehe: SheetHoehe.inhalt(fenster: app.leinwandGroesse, hoechstens: 640)) {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                ForEach(NeuInVersion.neu) { zeile($0) }
                AbschnittsKopf(titel: "Neu, aber zunächst ausgeschaltet").padding(.top, Design.abstand.xs)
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
