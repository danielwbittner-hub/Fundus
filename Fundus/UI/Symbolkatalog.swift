import SwiftUI

/// Kuratierter Katalog von SF-Symbolen, die man Karten, Notizen und Mappen
/// zuordnen kann – thematisch gruppiert, mit deutschen Suchbegriffen.
enum Symbolkatalog {
    struct Eintrag: Identifiable, Hashable {
        let name: String        // SF-Symbol-Name
        let worte: [String]     // deutsche Suchbegriffe
        var id: String { name }
    }
    struct Gruppe: Identifiable {
        let titel: String
        let symbole: [Eintrag]
        var id: String { titel }
    }

    static let gruppen: [Gruppe] = [
        Gruppe(titel: "Status", symbole: [
            Eintrag(name: "checkmark.circle.fill", worte: ["haken", "erledigt", "ok", "fertig"]),
            Eintrag(name: "star.fill", worte: ["stern", "wichtig", "favorit"]),
            Eintrag(name: "flag.fill", worte: ["flagge", "fahne", "markierung"]),
            Eintrag(name: "exclamationmark.triangle.fill", worte: ["achtung", "warnung", "wichtig"]),
            Eintrag(name: "clock.fill", worte: ["uhr", "zeit", "wartet", "später"]),
            Eintrag(name: "lock.fill", worte: ["schloss", "gesperrt", "fest"]),
            Eintrag(name: "hand.thumbsup.fill", worte: ["daumen", "gut", "freigabe"]),
            Eintrag(name: "bolt.fill", worte: ["blitz", "dringend", "schnell"]),
            Eintrag(name: "hourglass", worte: ["sanduhr", "läuft", "offen"]),
            Eintrag(name: "xmark.octagon.fill", worte: ["stopp", "nein", "abgelehnt"]),
        ]),
        Gruppe(titel: "Arbeit", symbole: [
            Eintrag(name: "doc.fill", worte: ["dokument", "datei", "blatt"]),
            Eintrag(name: "pencil", worte: ["stift", "bearbeiten", "entwurf"]),
            Eintrag(name: "camera.fill", worte: ["kamera", "foto", "bild"]),
            Eintrag(name: "paintpalette.fill", worte: ["palette", "farbe", "design"]),
            Eintrag(name: "printer.fill", worte: ["drucker", "druck", "druckbogen"]),
            Eintrag(name: "scissors", worte: ["schere", "schneiden", "cut"]),
            Eintrag(name: "ruler.fill", worte: ["lineal", "maß", "layout"]),
            Eintrag(name: "briefcase.fill", worte: ["koffer", "arbeit", "projekt"]),
            Eintrag(name: "lightbulb.fill", worte: ["idee", "glühbirne", "einfall"]),
            Eintrag(name: "wrench.and.screwdriver.fill", worte: ["werkzeug", "technik", "reparatur"]),
        ]),
        Gruppe(titel: "Ordnung", symbole: [
            Eintrag(name: "tag.fill", worte: ["etikett", "schild", "label", "kategorie"]),
            Eintrag(name: "bookmark.fill", worte: ["lesezeichen", "merken"]),
            Eintrag(name: "heart.fill", worte: ["herz", "liebling", "favorit"]),
            Eintrag(name: "pin.fill", worte: ["pin", "stecknadel", "fest"]),
            Eintrag(name: "mappin", worte: ["ort", "nadel", "stelle"]),
            Eintrag(name: "tray.fill", worte: ["ablage", "eingang", "korb"]),
            Eintrag(name: "archivebox.fill", worte: ["archiv", "ablage", "kiste"]),
            Eintrag(name: "paperclip", worte: ["büroklammer", "anhang", "klammer"]),
            Eintrag(name: "list.bullet", worte: ["liste", "aufzählung", "punkte"]),
            Eintrag(name: "folder.fill", worte: ["ordner", "mappe", "sammlung"]),
        ]),
        Gruppe(titel: "Kommunikation", symbole: [
            Eintrag(name: "bubble.left.fill", worte: ["sprechblase", "kommentar", "notiz"]),
            Eintrag(name: "envelope.fill", worte: ["brief", "mail", "umschlag"]),
            Eintrag(name: "phone.fill", worte: ["telefon", "anruf"]),
            Eintrag(name: "person.fill", worte: ["person", "kontakt", "kunde"]),
            Eintrag(name: "person.2.fill", worte: ["personen", "team", "gruppe"]),
            Eintrag(name: "megaphone.fill", worte: ["megafon", "ankündigung", "werbung"]),
            Eintrag(name: "calendar", worte: ["kalender", "termin", "datum"]),
            Eintrag(name: "link", worte: ["link", "verknüpfung", "kette"]),
        ]),
        Gruppe(titel: "Orte & Pfeile", symbole: [
            Eintrag(name: "globe", worte: ["globus", "welt", "web", "internet"]),
            Eintrag(name: "map.fill", worte: ["karte", "landkarte"]),
            Eintrag(name: "house.fill", worte: ["haus", "zuhause", "start"]),
            Eintrag(name: "building.2.fill", worte: ["gebäude", "firma", "büro"]),
            Eintrag(name: "car.fill", worte: ["auto", "fahrt", "wagen"]),
            Eintrag(name: "location.fill", worte: ["standort", "position", "ort"]),
            Eintrag(name: "arrow.right", worte: ["pfeil", "rechts", "weiter"]),
            Eintrag(name: "arrow.up.right", worte: ["pfeil", "hoch", "export"]),
        ]),
        Gruppe(titel: "Marker", symbole: [
            Eintrag(name: "circle.fill", worte: ["kreis", "punkt", "marker"]),
            Eintrag(name: "square.fill", worte: ["quadrat", "kasten"]),
            Eintrag(name: "triangle.fill", worte: ["dreieck"]),
            Eintrag(name: "diamond.fill", worte: ["raute", "diamant"]),
            Eintrag(name: "seal.fill", worte: ["siegel", "plakette", "abzeichen"]),
            Eintrag(name: "number", worte: ["raute", "nummer", "hashtag"]),
            Eintrag(name: "questionmark.circle.fill", worte: ["frage", "unklar"]),
            Eintrag(name: "info.circle.fill", worte: ["info", "hinweis"]),
        ]),
    ]

    /// Alle Symbole flach (für die Suche).
    static let alle: [Eintrag] = gruppen.flatMap { $0.symbole }

    /// Symbole, die zum Suchtext passen (Name oder deutsche Begriffe).
    static func treffer(_ text: String) -> [Eintrag] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return alle }
        return alle.filter { e in
            e.name.lowercased().contains(q) || e.worte.contains { $0.contains(q) }
        }
    }
}

/// Rundes Symbol-Abzeichen auf einem Objekt (klickbar → nach Symbol filtern). Das Symbol wählt selbst Weiß oder dunkle Tinte,
/// je nachdem, was auf der Füllfarbe in der gerade aktiven Erscheinung mehr Kontrast hat. Auf Karten und Zetteln ragt es mit
/// einem Ring in Flächenfarbe und einem leichten Schatten über die Ecke; `flach` (Kopfzeile einer Mappe) lässt beides weg.
struct SymbolAbzeichen: View {
    let symbol: String
    let farbe: Color
    var groesse: CGFloat = 22
    var flach = false
    @Environment(\.colorScheme) private var schema

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: groesse * 0.5, weight: .bold))
            .foregroundStyle(glyphe)
            .frame(width: groesse, height: groesse)
            .background(Circle().fill(farbe))
            .overlay { if !flach { Circle().strokeBorder(Design.flaeche, lineWidth: 1.5) } }
            .shadow(color: .black.opacity(flach ? 0 : 0.2), radius: flach ? 0 : 2.5, y: flach ? 0 : 1)
    }

    private var glyphe: Color { Self.glyphenfarbe(auf: farbe, schema: schema) }

    /// Weiß oder Tinte: der Kontrast zur aufgelösten Füllfarbe entscheidet (WCAG-Leuchtdichte).
    static func glyphenfarbe(auf farbe: Color, schema: ColorScheme) -> Color {
        var umgebung = EnvironmentValues()
        umgebung.colorScheme = schema
        let c = farbe.resolve(in: umgebung)
        func l(_ v: Float) -> Double { let x = Double(v); return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let fuellung = 0.2126 * l(c.red) + 0.7152 * l(c.green) + 0.0722 * l(c.blue)
        let tinte = 0.022   // Leuchtdichte von `Design.zettelTinte`
        return (1.05 / (fuellung + 0.05)) >= ((fuellung + 0.05) / (tinte + 0.05)) ? Design.text.aufFuellung : Design.zettelTinte
    }
}

/// Knopf in der Inspektor-Leiste: zeigt das aktuelle Symbol und öffnet den Katalog.
struct SymbolSteuer: View {
    let symbol: String
    let farbe: Color
    let setzen: (String) -> Void
    @State private var offen = false
    @Environment(\.colorScheme) private var schema

    var body: some View {
        Button { offen = true } label: {
            Image(systemName: symbol.isEmpty ? "square.grid.2x2" : symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(symbol.isEmpty ? Design.text.sekundaer : SymbolAbzeichen.glyphenfarbe(auf: farbe, schema: schema))
                .frame(width: 28, height: 28)
                .background(Circle().fill(symbol.isEmpty ? Design.hoverFlaeche : farbe))
                .overlay(Circle().strokeBorder(Design.kontur, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Symbol zuordnen")
        .accessibilityLabel("Symbol zuordnen")
        .popover(isPresented: $offen, arrowEdge: .bottom) {
            SymbolWaehler(aktuell: symbol, farbe: farbe, setzen: setzen)
        }
    }
}

/// Popover-Inhalt zum Auswählen eines Symbols aus dem Katalog.
struct SymbolWaehler: View {
    let aktuell: String
    let farbe: Color
    let setzen: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var schema
    @State private var suche = ""

    private let spalten = Array(repeating: GridItem(.fixed(34), spacing: 8), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Design.text.sekundaer)
                TextField("Symbol suchen – z. B. Stern, Haken, Ordner …", text: $suche)
                    .textFieldStyle(.plain).font(Design.schrift.text)
                if !aktuell.isEmpty {
                    Button { setzen(""); dismiss() } label: {
                        Label("Keins", systemImage: "nosign").font(Design.schrift.klein)
                    }.buttonStyle(.plain).foregroundStyle(Design.text.sekundaer)
                        .help("Symbol entfernen")
                }
            }
            .padding(.horizontal, Design.abstand.m).padding(.vertical, Design.abstand.s)
            .background(Design.hoverFlaeche, in: Capsule())

            ScrollView {
                if suche.isEmpty {
                    ForEach(Symbolkatalog.gruppen) { g in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(g.titel)
                                .font(Design.schrift.mikro.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
                            raster(g.symbole)
                        }.padding(.bottom, 4)
                    }
                } else {
                    let t = Symbolkatalog.treffer(suche)
                    if t.isEmpty {
                        LeerZustand(symbole: ["magnifyingglass"], titel: "Kein Symbol gefunden",
                                    hinweis: "Versuch ein anderes Wort, z. B. „Stern“ oder „Haken“.", groesse: .kompakt)
                            .frame(maxWidth: .infinity).padding(.vertical, Design.abstand.xl)
                    } else {
                        raster(t)
                    }
                }
            }
            .frame(height: 300)
        }
        .padding(Design.abstand.l)
        .frame(width: 322)
    }

    private func raster(_ symbole: [Symbolkatalog.Eintrag]) -> some View {
        LazyVGrid(columns: spalten, spacing: 8) {
            ForEach(symbole) { e in
                Button { setzen(e.name); dismiss() } label: {
                    Image(systemName: e.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(e.name == aktuell ? SymbolAbzeichen.glyphenfarbe(auf: farbe, schema: schema) : Design.text.primaer)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                                .fill(e.name == aktuell ? AnyShapeStyle(farbe) : AnyShapeStyle(Design.hoverFlaeche))
                        )
                }
                .buttonStyle(.plain)
                .help(e.worte.first ?? e.name)
                .accessibilityLabel(e.worte.first ?? e.name)
                .accessibilityAddTraits(e.name == aktuell ? .isSelected : [])
            }
        }
    }
}
