import SwiftUI
import AppKit

/// Maße eines Boards auf der Leinwand (Leinwandpunkte, reine Rechnung). Anzeige UND Trefferflächen entstehen daraus: Nichts wird
/// gemessen, nichts hängt am Zoom, und der Bild-Export (ein Durchlauf) sieht dasselbe. Die Lage gehört dem Objekt, nie
/// `kanban.rahmen` (die Leinwand bleibt unter der Board-Ansicht montiert, und dasselbe Board kann zweimal liegen).
enum BoardMass {
    static let kopf: CGFloat = 40
    static let rand: CGFloat = 8
    static let luecke: CGFloat = 8
    static let spaltenKopf: CGFloat = 30
    static let abstand: CGFloat = 6
    static let mehrZeile: CGFloat = 20
    static let wunschSpalte: CGFloat = 176
    static let schmalsteSpalte: CGFloat = 92
    static let kleinsteHoehe: CGFloat = 112
    static let schrift: CGFloat = 11.5

    struct Spalte {
        let spalte: KanbanSpalte
        let rahmen: CGRect
        let karten: [(karte: KanbanKarte, rahmen: CGRect)]
        /// Karten, für die die Höhe nicht reicht („+ n weitere“).
        let verdeckt: [KanbanKarte]
    }

    static func spaltenBreite(_ spalten: Int, breite: CGFloat) -> CGFloat {
        let n = CGFloat(max(spalten, 1))
        return (breite - 2 * rand - (n - 1) * luecke) / n
    }

    /// Zu klein für Spalten: Es bleibt die Pille „Name · n offen“.
    static func istPille(spalten: Int, groesse: CGSize) -> Bool {
        groesse.height < kleinsteHoehe || spaltenBreite(spalten, breite: groesse.width) < schmalsteSpalte
    }

    /// Eine oder zwei Zeilen Titel.
    static func kartenHoehe(_ titel: String, breite: CGFloat) -> CGFloat {
        let text = (titel as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: schrift)]).width
        return text > breite - 31 ? 42 : 27
    }

    static func lage(_ b: KanbanBoard, groesse: CGSize) -> [Spalte] {
        let w = spaltenBreite(b.spalten.count, breite: groesse.width)
        let oben = kopf + rand, hoehe = max(groesse.height - oben - rand, 0)
        return b.spalten.enumerated().map { i, s in
            let r = CGRect(x: rand + CGFloat(i) * (w + luecke), y: oben, width: w, height: hoehe)
            let sichtbar = s.sichtbare
            let hoehen = sichtbar.map { kartenHoehe($0.titel, breite: w - 12) }
            let alles = spaltenKopf + hoehen.reduce(0) { $0 + $1 + abstand } <= hoehe
            let grenze = r.maxY - (alles ? abstand : mehrZeile)   // „+ n weitere“ braucht selbst Platz
            var y = r.minY + spaltenKopf
            var karten: [(karte: KanbanKarte, rahmen: CGRect)] = []
            for (k, h) in zip(sichtbar, hoehen) {
                guard y + h <= grenze else { break }
                karten.append((k, CGRect(x: r.minX + 6, y: y, width: w - 12, height: h)))
                y += h + abstand
            }
            return Spalte(spalte: s, rahmen: r, karten: karten, verdeckt: Array(sichtbar.dropFirst(karten.count)))
        }
    }

    /// Größe beim Ablegen: so breit wie die Spalten, so hoch wie die vollste (plus Platz für eine weitere Karte).
    static func startgroesse(_ b: KanbanBoard) -> CGSize {
        let n = CGFloat(b.spalten.isEmpty ? 3 : b.spalten.count)   // leer: Platz für die Spalten, die noch kommen
        let hoechste = b.spalten.map { s in
            s.sichtbare.reduce(0) { $0 + kartenHoehe($1.titel, breite: wunschSpalte - 12) + abstand }
        }.max() ?? 0
        return CGSize(width: 2 * rand + n * wunschSpalte + (n - 1) * luecke,
                      height: min(max(kopf + 2 * rand + spaltenKopf + hoechste + 44, 200), 640))
    }

    /// Ziel eines Zugs; nil = außerhalb des Objekts. Unter der letzten sichtbaren Karte heißt „vor die erste verdeckte“, nicht ans Ende.
    static func ziel(_ p: CGPoint, karte: String, board: KanbanBoard, groesse: CGSize) -> KanbanZiel? {
        guard CGRect(origin: .zero, size: groesse).insetBy(dx: -12, dy: -12).contains(p) else { return nil }
        let spalten = lage(board, groesse: groesse)
        var rahmen: [String: CGRect] = [:]
        for s in spalten {
            rahmen["s" + s.spalte.id] = s.rahmen
            for k in s.karten { rahmen[k.karte.id] = k.rahmen }
        }
        guard let z = board.zugZiel(p, ohne: karte, rahmen: rahmen) else { return nil }
        if z.vor == nil, let v = spalten.first(where: { $0.spalte.id == z.spalte })?.verdeckt.first(where: { $0.id != karte }) {
            return KanbanZiel(spalte: z.spalte, vor: v.id)
        }
        return z
    }
}

/// Ein Kanban-Board als Objekt auf der Leinwand (Inhalt der Karte; Verschieben, Größe und Auswahl kommen von `KarteAnsicht`).
/// Nur diese Ansicht beobachtet die Boards – eine Board-Änderung zeichnet die übrige Leinwand nicht neu.
struct BoardObjekt: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var kanban: KanbanModell
    let e: Eintrag
    @Environment(\.leinwandStatisch) private var statisch
    @State private var zug: Zug?
    @State private var ueberKopf = false

    private struct Zug {
        var karte: String
        var groesse: CGSize
        var griff: CGSize   // Zeiger relativ zur linken oberen Ecke der Karte
        var ort: CGPoint
        var ziel: KanbanZiel?
    }

    private struct Zeile: Identifiable {
        let karte: KanbanKarte
        let rahmen: CGRect
        let spalte: KanbanSpalte
        var id: String { karte.id }
    }

    #if DEBUG
    /// Lage je Objekt im Fenster (SwiftUI `.global`) – für die Selbsttests und `-FundusKanban platz-ziehen`.
    static var lageImFenster: [Int: CGRect] = [:]
    #endif

    private var raum: String { "board-\(e.id)" }
    private var groesse: CGSize { CGSize(width: e.breite, height: e.hoehe) }

    var body: some View {
        Group {
            if let board = kanban.boards.first(where: { $0.id == e.kanbanID }) {
                if BoardMass.istPille(spalten: board.spalten.count, groesse: groesse) { pille(board) } else { ganz(board) }
            } else {
                fehlt
            }
        }
        .frame(width: e.breite, height: e.hoehe, alignment: .topLeading)
        .coordinateSpace(name: raum)
        #if DEBUG
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { Self.lageImFenster[e.id] = $0 }
        #endif
    }

    // MARK: Darstellung

    private func ganz(_ board: KanbanBoard) -> some View {
        var sicht = board   // während des Zugs liegt die Karte schon am Ziel (als Lücke)
        if let z = zug, let ziel = z.ziel { sicht.verschiebe(karte: z.karte, nach: ziel.spalte, vor: ziel.vor) }
        let spalten = BoardMass.lage(sicht, groesse: groesse)
        var zeilen = spalten.flatMap { s in s.karten.map { Zeile(karte: $0.karte, rahmen: $0.rahmen, spalte: s.spalte) } }
        let luecke = zug.flatMap { z in zeilen.first { $0.id == z.karte }?.rahmen }
        // Die gezogene Karte behält ihre Ansicht, auch wenn sie am Ziel verdeckt wäre – sonst endete die Geste mitten im Zug.
        if let z = zug, !zeilen.contains(where: { $0.id == z.karte }), let k = sicht.karte(z.karte), let s = sicht.spalten.first {
            zeilen.append(Zeile(karte: k, rahmen: .zero, spalte: s))
        }
        return ZStack(alignment: .topLeading) {
            kopf(board)
            ForEach(spalten, id: \.spalte.id) { s in
                spaltenGrund(s)
                    .frame(width: s.rahmen.width, height: s.rahmen.height, alignment: .topLeading)
                    .offset(x: s.rahmen.minX, y: s.rahmen.minY)
            }
            if let r = luecke {
                RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                    .fill(Design.akzentTint)
                    .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                        .strokeBorder(Design.akzent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
            }
            // Eine flache Liste über alle Spalten: Die Karte behält beim Spaltenwechsel ihre Identität (und damit ihre Geste).
            ForEach(zeilen) { z in
                karte(z.karte, erledigt: z.spalte.erledigt)
                    .frame(width: max(z.rahmen.width, 1), height: max(z.rahmen.height, 1))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { app.zeigeKarte(board: board.id, karte: z.id) }
                    .highPriorityGesture(ziehen(z.karte, board: board), including: app.verbindenModus ? .subviews : .all)
                    .opacity(zug?.karte == z.id ? 0 : 1)
                    .offset(x: z.rahmen.minX, y: z.rahmen.minY)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(z.karte.titel), Spalte \(z.spalte.name)")
                    .accessibilityAction(named: "Öffnen") { app.zeigeKarte(board: board.id, karte: z.id) }
            }
            if let z = zug, let k = board.karte(z.karte) {
                karte(k, erledigt: false)
                    .frame(width: z.groesse.width, height: z.groesse.height)
                    .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).strokeBorder(Design.akzent, lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                    .rotationEffect(.degrees(2))
                    .offset(x: z.ort.x - z.griff.width, y: z.ort.y - z.griff.height)
                    .allowsHitTesting(false)
            }
        }
    }

    private func kopf(_ board: KanbanBoard) -> some View {
        let offen = board.offeneKarten, ueberfaellig = board.ueberfaellige()
        func titel(chips: Bool, knopf: Bool) -> some View {
            HStack(spacing: Design.abstand.s) {
                if ueberKopf {
                    Image(systemName: "circle.grid.2x3.fill").font(.system(size: 9)).foregroundStyle(Design.text.tertiaer)
                        .accessibilityHidden(true)
                }
                Image(systemName: Kategorie.kanban.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Design.text.sekundaer)
                Text(board.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Design.text.primaer).lineLimit(1)
                if chips {
                    Chip("\(offen) offen", groesse: .klein).fixedSize()
                    if ueberfaellig > 0 { Chip("\(ueberfaellig) überfällig", stil: .fehler, groesse: .klein).fixedSize() }
                }
                Spacer(minLength: 0)
                if knopf, !statisch, app.praesentation == nil {   // im Bild und auf Folien gibt es nichts zu klicken
                    Button("Board öffnen") { app.zeigeKanban(board.id) }
                        .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                        .fixedSize()
                }
            }
        }
        return ViewThatFits(in: .horizontal) {
            titel(chips: true, knopf: true)
            titel(chips: true, knopf: false)
            titel(chips: false, knopf: false)
        }
        .padding(.horizontal, Design.abstand.m)
        .frame(width: e.breite, height: BoardMass.kopf)
        .contentShape(Rectangle())
        .onHover { ueberKopf = $0 }
        .overlay(alignment: .bottom) { Trenner() }
    }

    private func spaltenGrund(_ s: BoardMass.Spalte) -> some View {
        let form = RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
        let ziel = zug?.ziel?.spalte == s.spalte.id
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(s.spalte.name).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.primaer).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(s.spalte.sichtbare.count)").font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
            }
            .padding(.horizontal, 10).frame(height: BoardMass.spaltenKopf)
            Spacer(minLength: 0)
            if !s.verdeckt.isEmpty {
                Text("+ \(s.verdeckt.count) weitere").font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                    .frame(height: BoardMass.mehrZeile)
            }
        }
        .background(form.fill(KanbanAnsicht.spaltenGrund))
        .background(form.fill(ziel ? Design.akzentTint : Color.clear))
        .overlay(form.strokeBorder(ziel ? Design.akzent : Design.kontur))
    }

    private func karte(_ k: KanbanKarte, erledigt: Bool) -> some View {
        let form = RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
        return HStack(alignment: .top, spacing: 6) {
            Circle().fill(punkt(k, erledigt: erledigt)).frame(width: 7, height: 7).padding(.top, 4)
            Text(k.titel.isEmpty ? "Ohne Titel" : k.titel)
                .font(.system(size: BoardMass.schrift))
                .foregroundStyle(erledigt || k.titel.isEmpty ? Design.text.sekundaer : Design.text.primaer)
                .lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(form.fill(Design.erhoeht))
        .overlay(form.strokeBorder(Design.kontur))
        .opacity(erledigt ? 0.65 : 1)
    }

    /// Punkt nach Fälligkeit; in Fertig-Spalten zählt sie nicht mehr.
    private func punkt(_ k: KanbanKarte, erledigt: Bool) -> Color {
        switch erledigt ? nil : KanbanFaellig.status(k.faellig) {
        case .ueberfaellig: return Design.status.fehler
        case .bald: return Design.status.warnung
        case .spaeter: return Design.status.ok
        case nil: return Design.text.tertiaer
        }
    }

    private func pille(_ board: KanbanBoard) -> some View {
        HStack(spacing: 7) {
            Image(systemName: Kategorie.kanban.symbol).foregroundStyle(Design.text.sekundaer)
            Text(board.name).fontWeight(.semibold).foregroundStyle(Design.text.primaer).lineLimit(1)
            Text("\(board.offeneKarten) offen").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).fixedSize()
        }
        .font(Design.schrift.text)
        .padding(.horizontal, 12)
        .frame(width: e.breite, height: e.hoehe)
    }

    private var fehlt: some View {
        let klein = e.hoehe < BoardMass.kleinsteHoehe   // Pille: Symbol neben den Text, sonst ist er abgeschnitten
        let lage = klein ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 6))
        return lage {
            Image(systemName: Kategorie.kanban.symbol).font(.system(size: klein ? 12 : 18))
            Text("Board nicht mehr vorhanden").font(Design.schrift.text).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Design.text.sekundaer)
        .padding(.horizontal, 8).padding(.vertical, klein ? 2 : 8)
        .frame(width: e.breite, height: e.hoehe)
    }

    // MARK: Ziehen

    private func ziehen(_ k: KanbanKarte, board: KanbanBoard) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(raum))
            .onChanged { g in
                var sicht = board
                if let z = zug, let ziel = z.ziel { sicht.verschiebe(karte: z.karte, nach: ziel.spalte, vor: ziel.vor) }
                var z: Zug
                if let laeuft = zug { z = laeuft } else {
                    guard let r = BoardMass.lage(board, groesse: groesse).flatMap(\.karten).first(where: { $0.karte.id == k.id })?.rahmen
                    else { return }
                    z = Zug(karte: k.id, groesse: r.size,
                            griff: CGSize(width: g.startLocation.x - r.minX, height: g.startLocation.y - r.minY), ort: g.location)
                }
                z.ort = g.location
                z.ziel = BoardMass.ziel(g.location, karte: z.karte, board: sicht, groesse: groesse)
                zug = z
            }
            .onEnded { _ in
                if let z = zug, let ziel = z.ziel { app.verschiebeBoardKarte(board: board.id, karte: z.karte, nach: ziel) }
                zug = nil
            }
    }
}

/// Wahr im statischen Abbild der Leinwand (Bild, PDF, Druck): ohne Bedienknöpfe.
private struct LeinwandStatischKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var leinwandStatisch: Bool {
        get { self[LeinwandStatischKey.self] }
        set { self[LeinwandStatischKey.self] = newValue }
    }
}
