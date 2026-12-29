import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Leinwand { static let raum = "leinwand" }

/// Eine der vier Ecken (fürs Skalieren).
enum Ecke: CaseIterable {
    case obenLinks, obenRechts, untenLinks, untenRechts
    var rechts: Bool { self == .obenRechts || self == .untenRechts }
    var unten: Bool { self == .untenLinks || self == .untenRechts }
    var ausrichtung: Alignment {
        switch self {
        case .obenLinks: return .topLeading
        case .obenRechts: return .topTrailing
        case .untenLinks: return .bottomLeading
        case .untenRechts: return .bottomTrailing
        }
    }

    /// Neues Rechteck: die gegenüberliegende Ecke bleibt fest.
    func rechteck(start: CGRect, dx: Double, dy: Double,
                  minB: Double, minH: Double, verh: Double?) -> CGRect {
        var w = rechts ? start.width + dx : start.width - dx
        var h = unten ? start.height + dy : start.height - dy
        w = max(minB, w)
        if let verh, verh > 0 {
            h = w / verh
            if h < minH { h = minH; w = h * verh }
        } else {
            h = max(minH, h)
        }
        let ankerX = rechts ? start.minX : start.maxX
        let ankerY = unten ? start.minY : start.maxY
        let x = rechts ? ankerX : ankerX - w
        let y = unten ? ankerY : ankerY - h
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Vier Eck-Griffe zum Skalieren über alle Ecken. `verh != nil` hält das Seitenverhältnis (für Karten).
/// Kleine Punkte in Flächenfarbe mit Ring in `farbe` (10 pt sichtbar, 22 pt greifbar – gegen den Zoom skaliert, bis 33 % herunter
/// bleibt das so). Sie sitzen auf der gerundeten Ecke und lassen den Inhalt (Tags, erster Buchstabe) frei; unter 100 % Zoom rücken
/// sie bis 50 % um 5 pt weiter hinaus, weil der Inhalt der kleiner gezeichneten Karte sonst unter ihnen liegt. `ruhig`: für Bereiche,
/// die ihre Griffe immer tragen – sie sind abgeblendet, bis man sie überfährt oder zieht.
struct EckGriffe: View {
    @EnvironmentObject var app: AppModell
    var farbe: Color = Design.akzentFuellung
    var verh: Double?
    var minB: Double
    var minH: Double
    var ruhig = false
    /// Welche Ecken Griffe bekommen (z. B. bei Mappen ohne oben links, damit der Zuklapp-Pfeil frei bleibt).
    var ecken: [Ecke] = Ecke.allCases
    let rechteck: () -> CGRect
    let beginn: () -> Void
    let aktualisiere: (CGRect) -> Void
    let ende: () -> Void
    @State private var start: CGRect?
    @State private var ueber: Ecke?

    var body: some View {
        KameraLeser {
            let faktor = skala, weg = versatz   // als Werte einfangen (Regel: `KameraLeser`)
            ZStack {
                ForEach(ecken, id: \.self) { ecke in
                    knopf(ecke)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: ecke.ausrichtung)
                        .offset(x: (ecke.rechts ? weg : -weg) * faktor, y: (ecke.unten ? weg : -weg) * faktor)   // aus der Ecke (Mitte 11) auf die Rundung (Mitte 4)
                }
            }
        }
    }

    /// Die Griffe messen in Leinwandpunkten (sie liegen im skalierten Container); der Kehrwert des Zooms hält sie auf dem Bildschirm gleich groß.
    private var skala: CGFloat { CGFloat(min(1 / app.zoom, 3)) }
    /// Bildschirmpunkte, um die ein Griff aus der Ecke rückt: 7 ab 100 % Zoom, bis 50 % stetig auf 12.
    private var versatz: CGFloat { 7 + 10 * CGFloat(min(max(1 - app.zoom, 0), 0.5)) }

    private func knopf(_ ecke: Ecke) -> some View {
        let aktiv = ueber == ecke || start != nil
        return Circle()
            .fill(ruhig ? Design.erhoeht : Color.white)   // weiß wie üblich: trennt sich von dunklen Flächen, der Ring von hellen
            .overlay(Circle().strokeBorder(farbe, lineWidth: 1.5 * skala))
            .frame(width: 10 * skala, height: 10 * skala)
            .opacity(ruhig && !aktiv ? 0.3 : 1)
            .padding(6 * skala)
            .contentShape(Rectangle())
            .onHover { ueber = $0 ? ecke : (ueber == ecke ? nil : ueber) }
            .hoverAnimation(value: aktiv)
            .help("Größe ändern").accessibilityLabel("Größe ändern")
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(Leinwand.raum))
                    .onChanged { g in
                        let s = start ?? rechteck()
                        if start == nil { beginn(); start = s }
                        let dx = g.translation.width / app.zoom
                        let dy = g.translation.height / app.zoom
                        aktualisiere(ecke.rechteck(start: s, dx: dx, dy: dy,
                                                   minB: minB, minH: minH, verh: verh))
                    }
                    .onEnded { _ in start = nil; ende() }
            )
    }
}

/// Freies Canvas: Karten & Ordner liegen in Leinwand-Koordinaten,
/// Schwenk + Zoom bilden sie auf den Bildschirm ab.
///   Bildschirm = Leinwand · zoom + schwenk
struct LeinwandView: View {
    @EnvironmentObject var app: AppModell
    @State private var panStart: CGSize?
    @State private var zoomStart: Double?
    @State private var istPan = false
    @State private var markierRahmen: CGRect?   // Markier-Rechteck (Container-Koordinaten)
    @State private var aktiveVerbindung: Int?   // Verbindung, deren Beschriftung überfahren wird (ihre Linie färbt sich)

    var body: some View { KameraLeser { flaeche } }

    private var flaeche: some View {
        let zoom = app.zoom, schwenk = app.schwenk   // als Werte einfangen (Regel: `KameraLeser`); Gesten und Drop lesen weiter live
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Design.leinwand
                    .contentShape(Rectangle())
                    .onTapGesture { app.leereAuswahl() }   // Deselektieren nur im Leeren
                RasterHintergrund(zoom: zoom, schwenk: schwenk)
                // Verbindungslinien in Bildschirm-Koordinaten (Vektor, bei jedem
                // Zoom gestochen scharf – keine Pixelung durch scaleEffect).
                VerbindungenCanvas(hervorgehoben: aktiveVerbindung)

                // Sichtbereichs-Auswahl: nur Objekte nahe am Ausschnitt (und alles Gewählte) bekommen eine Ansicht (Logik/Leinwand/Sichtbereich.swift).
                // Der Ausschnitt ist gerastert: Beim Schwenken ändert sich bis zur nächsten Stufe nur der Versatz unten.
                ObjektEbene(sicht: Sichtbereich.gerastert(fenster: geo.size, zoom: zoom, schwenk: schwenk), zoom: zoom,
                            hover: aktiveVerbindung, aktiv: $aktiveVerbindung)
                .equatable()
                .frame(width: 1, height: 1, alignment: .topLeading)
                // Höhere Rasterauflösung beim Hineinzoomen → Schrift/Icons bleiben
                // scharf. Auf 4× gedeckelt und quantisiert (nur an ganzen Stufen),
                // damit der Backing-Store nicht unnötig groß wird / bei jedem Tick springt.
                .environment(\.displayScale, min(4, max(2, zoom.rounded(.up))))
                .scaleEffect(zoom, anchor: .topLeading)
                .offset(schwenk)

                // Andock-Hilfslinien (über den Objekten, in Bildschirmkoordinaten)
                HilfslinienCanvas()

                // Markier-Rechteck
                if let r = markierRahmen {
                    Rectangle().fill(Design.akzentTint)
                        .overlay(Rectangle().strokeBorder(Design.akzent, lineWidth: 1))
                        .frame(width: r.width, height: r.height)
                        .position(x: r.midX, y: r.midY)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(leinwandGeste)
            .simultaneousGesture(zoomGeste)
            .onDrop(of: [UTType.fileURL, UTType.url, UTType.plainText], delegate: AblegeZiel(app: app) { punkt in
                CGPoint(x: (punkt.x - app.schwenk.width) / app.zoom,
                        y: (punkt.y - app.schwenk.height) / app.zoom)
            })
            .clipped()
            // Stabiler Bezugsrahmen für alle Drags – verhindert das „Wackeln",
            // weil die Translation nicht relativ zum mitbewegten Objekt gemessen wird.
            .coordinateSpace(name: Leinwand.raum)
            .onAppear { app.leinwandGroesse = geo.size }
            .onChange(of: geo.size) { _, neu in app.leinwandGroesse = neu }
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case let .active(p) = phase { app.mausPunkt = p }
            }
        }
    }

    /// Ziehen auf leerer Fläche = Rahmenauswahl. Leertaste halten + Ziehen = Schwenken.
    private var leinwandGeste: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Leinwand.raum))
            .onChanged { g in
                if panStart == nil && markierRahmen == nil {
                    istPan = app.spaceAktiv
                }
                if istPan {
                    let s = panStart ?? app.schwenk
                    if panStart == nil { panStart = s }
                    app.spaceGezogen = true
                    app.schwenk = CGSize(width: s.width + g.translation.width,
                                         height: s.height + g.translation.height)
                } else {
                    // Rechteck in Container-Koordinaten (für die Anzeige)
                    markierRahmen = CGRect(
                        x: min(g.startLocation.x, g.location.x),
                        y: min(g.startLocation.y, g.location.y),
                        width: abs(g.location.x - g.startLocation.x),
                        height: abs(g.location.y - g.startLocation.y))
                    // Rechteck in Leinwand-Koordinaten (für die Treffer)
                    let a = CGPoint(x: (g.startLocation.x - app.schwenk.width) / app.zoom,
                                    y: (g.startLocation.y - app.schwenk.height) / app.zoom)
                    let b = CGPoint(x: (g.location.x - app.schwenk.width) / app.zoom,
                                    y: (g.location.y - app.schwenk.height) / app.zoom)
                    app.markiereBereich(CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                               width: abs(a.x - b.x), height: abs(a.y - b.y)))
                }
            }
            .onEnded { _ in
                if istPan { panStart = nil; app.sichereKamera() }
                markierRahmen = nil
                istPan = false
            }
    }

    private var zoomGeste: some Gesture {
        MagnificationGesture()
            .onChanged { v in
                guard app.praesentation == nil else { return }   // Präsentation: Pinch gesperrt (er speicherte die Folienkamera)
                let z = zoomStart ?? app.zoom
                if zoomStart == nil { zoomStart = z }
                app.zoom = min(max(z * v, 0.25), 4)
            }
            .onEnded { _ in zoomStart = nil; if app.praesentation == nil { app.sichereKamera() } }
    }
}

/// Alle Objekte der Leinwand in Leinwandkoordinaten. Eigene Ansicht, die bei gleichem Ausschnitt und Zoom nicht neu ausgewertet wird:
/// Sonst rechnete SwiftUI bei jedem Schwenkschritt alle Objekte neu (bei 2000 Karten rund 100 ms je Schritt). Änderungen am Inhalt
/// erreichen sie weiter über `app`. Darum hier nie `app.zoom`/`app.schwenk` lesen – sie bliebe auf dem alten Stand stehen.
struct ObjektEbene: View, Equatable {
    @EnvironmentObject var app: AppModell
    let sicht: CGRect?
    let zoom: Double
    let hover: Int?
    @Binding var aktiv: Int?

    nonisolated static func == (a: ObjektEbene, b: ObjektEbene) -> Bool { a.sicht == b.sicht && a.zoom == b.zoom && a.hover == b.hover }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Übergeordnete Bereiche ganz hinten
            ForEach(app.rahmenListe.filter { Sichtbereich.beruehrt(sicht, CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.hoehe)) }) { r in
                RahmenAnsicht(r: r).equatable().offset(x: r.x, y: r.y)
            }
            // Ordner hinten
            ForEach(app.ordnerListe.filter {
                app.istMarkiert(.ordner($0.id)) || Sichtbereich.beruehrt(sicht, CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.hoehe))
            }) { o in
                OrdnerAnsicht(o: o).equatable().offset(x: o.x, y: o.y)
                    .opacity(app.passtO(o) ? 1 : 0.16)
            }
            // Karten (in eingeklappten Ordnern verborgen)
            ForEach(app.eintraege.filter {
                !app.istVerborgen($0) && (app.istMarkiert(.karte($0.id)) || Sichtbereich.beruehrt(sicht, CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.hoehe)))
            }) { e in
                KarteAnsicht(e: e).equatable()
                    .frame(width: e.breite, height: e.hoehe, alignment: .topLeading)
                    .offset(x: e.x, y: e.y)
                    .opacity(app.passt(e) ? 1 : 0.16)
            }
            // Notizen ganz vorne – liegen über den Elementen
            // (in eingeklappten Ordnern verborgen)
            ForEach(app.notizen.filter {
                !app.istVerborgenN($0) && (app.istMarkiert(.notiz($0.id)) || Sichtbereich.beruehrt(sicht, CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.hoehe)))
            }) { n in
                NotizAnsicht(n: n).equatable()
                    .frame(width: n.breite, height: n.hoehe, alignment: .topLeading)
                    .offset(x: n.x, y: n.y)
                    .opacity(app.passtN(n) ? 1 : 0.16)
            }
            // Beschriftungen und Lösch-Punkte der Verbindungen (ganz vorne, anklickbar)
            ForEach(app.verbindungen) { v in VerbindungPunkt(v: v, zoom: zoom, hover: hover == v.id, aktiv: $aktiv).equatable() }
        }
    }
}

// MARK: - Karte

/// Maße der Schnellleiste einer Karte (reine Rechnung, vom Selbsttest geprüft). Die Leiste bleibt beim Herauszoomen in
/// Bildschirmgröße (Gegenskala, bis Zoom ⅓) – und nicht breiter als die Karte: Reicht die Breite nicht, fallen zuerst „Im Finder
/// zeigen“ und „Vorschau“ weg (beides auch im Kontextmenü bzw. auf der Leertaste); erst wenn selbst die kurze Leiste nicht passt,
/// wird sie kleiner.
enum Schnellleiste {
    /// Knopf 24 + Abstand 2 je Knopf, Innenrand 2 × 3 – bei Skala 1.
    static func breite(knoepfe: Int) -> Double { Double(knoepfe * 26 + 12) }
    /// Öffnen, Schlagwort, Ziehen – die Knöpfe, die auch auf schmalen Karten bleiben.
    static let kurz = 3
    /// Rand zur Karte in Kartenpunkten (View und Rechnung lesen dieselben Zahlen): oben und links 8, rechts 24 – dort bleibt der
    /// Eck-Griff frei (seine Greiffläche reicht bei Zoom ⅓ höchstens 30 pt hinein, sichtbar ist er kleiner).
    static let randOben = 8.0, randLinks = 8.0, randRechts = 24.0

    static func mass(volle: Int, kartenbreite: Double, zoom: Double) -> (knoepfe: Int, skala: Double) {
        let wunsch = min(1 / zoom, 3)
        let platz = kartenbreite - randLinks - randRechts
        if breite(knoepfe: volle) * wunsch <= platz { return (volle, wunsch) }
        let n = min(volle, kurz)
        return (n, min(wunsch, platz / breite(knoepfe: n)))
    }
}

/// Datei-, Link- und Ordner-Karte. Leistung: keine Materialien; je Karte die zwei Schattenlagen von `.ruhend` (angehoben:
/// `.angehoben`), bei Auswahl zusätzlich der Akzent-Schein (ein weiterer Schatten – bei 300+ Karten noch ungemessen, DESIGN.md §8).
/// Hover und Auswahl wirken nur an der betroffenen Karte. Der Hover-Zustand bleibt lokal (`@State`) – jede Karte beobachtet `app`,
/// ein veröffentlichter Hover ließe bei jeder Mausbewegung alle Karten neu zeichnen.
struct KarteAnsicht: View, Equatable {
    @EnvironmentObject var app: AppModell
    let e: Eintrag
    /// Gleich, solange das Objekt gleich ist: Ein Schwenk- oder Zoomschritt der Leinwand wertet die Ansicht nicht neu aus (ihre eigenen Zustände tun es weiter).
    nonisolated static func == (a: KarteAnsicht, b: KarteAnsicht) -> Bool { a.e == b.e }
    @State private var start: CGPoint?
    @State private var letzteTrans: CGSize = .zero
    @State private var hover = false
    @GestureState private var zieht = false   // gerade am Ziehen: die Karte hebt sich ab und federt beim Ablegen zurück
    @Environment(\.leinwandStatisch) private var statisch
    @State private var ordnerInhalt: [OrdnerInhalt.Eintrag] = []
    @State private var ordnerGeladen = false   // der Export startet keine Aufgaben: dort bleibt der Inhalt ungelesen
    @State private var ordnerAnzahl = 0
    @State private var vorschauDurchsichtig = false   // Vorschau mit durchsichtigen Stellen (Logo): hellere Matte, s. `VorschauMatte`
    @State private var badgeWeicht = false   // die Schnellleiste reicht über das Typ-Badge (sie rechnet mit dem Zoom und setzt das hier)

    private var markiert: Bool { app.istMarkiert(.karte(e.id)) }
    private var einzeln: Bool { app.auswahl == .karte(e.id) }
    private var form: RoundedRectangle {
        // Ein klein gezogenes Board ist eine Pille.
        let pille = e.istKanban && e.hoehe < BoardMass.kleinsteHoehe
        return RoundedRectangle(cornerRadius: pille ? e.hoehe / 2 : Design.radius.karte, style: .continuous)
    }
    private var matte: Color { vorschauDurchsichtig ? Design.vorschauGrund : Design.vorschauGrundDeckend }
    /// Auf der Leinwand zeigt die Karte alles; in der Präsentation nur Vorschau und Namen: Kommentare, Schlagworte, Größe, Typ-Badge und
    /// Status sind oft intern gemeint und gehören nicht auf eine Folie vor Publikum.
    private var intern: Bool { app.praesentation == nil }

    /// Maus darüber – in Debug-Läufen auch erzwungen (`-FundusHover Name`).
    private var hoverAn: Bool {
        #if DEBUG
        if Entwicklung.hoverKarte == e.id { return true }
        #endif
        return hover
    }

    /// Beim Skalieren: Links und Finder-Ordner lassen sich frei in Breite/Höhe
    /// ziehen; Dateien (Bild, PDF, Grafik …) behalten ihr Seitenverhältnis.
    private var griffVerhaeltnis: Double? {
        e.istDatei ? e.seitenverhaeltnis : nil
    }

    var body: some View {
        kern
            .background(Design.flaeche)
            .clipShape(form)
            .overlay { kontur }
            // Auswahl: weicher Glow um den Akzentring; sonst nur der ruhende bzw. angehobene Schatten
            .shadow(color: Design.akzent.opacity(markiert ? 0.32 : 0), radius: markiert ? 10 : 0)
            .federAnimation(value: markiert)
            .angehoben(hoverAn || markiert || zieht, skala: zieht ? 1.03 : 1.01)
            .federAnimation(value: zieht)
            .overlay {
                if hoverAn || einzeln {
                    EckGriffe(verh: griffVerhaeltnis, minB: e.istKanban ? 140 : 120, minH: e.istKanban ? 40 : 72,
                              ecken: e.symbol.isEmpty ? Ecke.allCases : [.obenRechts, .untenLinks, .untenRechts],
                              rechteck: { CGRect(x: e.x, y: e.y, width: e.breite, height: e.hoehe) },
                              beginn: { app.beginneAktion() },
                              aktualisiere: { app.formeKarte(e.id, $0) },
                              ende: { app.sichereKarteRahmen(e.id) })
                }
            }
            .overlay(alignment: .topLeading) {
                if intern, !e.symbol.isEmpty {
                    Button { app.filtereNachSymbol(e.symbol) } label: {
                        SymbolAbzeichen(symbol: e.symbol, farbe: Design.linkFarbe(hex: e.farbhex))
                    }
                    .buttonStyle(.plain)
                    .offset(x: -13, y: -13)   // ragt weit genug hinaus, dass das Typ-Badge seinen normalen Rand (8) behält
                    .help("Nach diesem Symbol filtern").accessibilityLabel("Nach diesem Symbol filtern")
                }
            }
            .overlay(alignment: .topTrailing) {
                if hoverAn, !e.istKanban {   // das Board hat oben rechts „Board öffnen“
                    KameraLeser {
                        schnellleiste
                            .onChange(of: leisteDecktBadge, initial: true) { _, neu in badgeWeicht = neu }
                            .onDisappear { badgeWeicht = false }
                    }
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .bottomLeading) {   // in der Ecke: in der Mitte der Kante enden die Verbindungslinien
                if intern, !statisch, let tag = e.wiedervorlage { WiedervorlageSchild(tag: tag).offset(x: 14, y: 10) }   // nie auf Folien oder im Export
            }
            .hoverAnimation(value: hoverAn)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .task(id: e.pfad) { await ladeOrdnerInhalt() }
            .task(id: e.vorschau) {
                guard let vo = app.vorschauOrdner, let v = e.vorschau else { vorschauDurchsichtig = false; return }
                vorschauDurchsichtig = await VorschauMatte.hatTransparenz(vo.appendingPathComponent(v))
            }
            .gesture(ziehGeste)
            .onTapGesture(count: 2) { app.oeffne(e) }
            .onTapGesture(count: 1) { app.objektGetippt(.karte(e.id)) }
            .contextMenu { menue }
            .help(e.istKanban ? "" : e.pfad)
            .modifier(KarteZugaenglichkeit(e: e, markiert: markiert))
    }

    /// Feine Innenkontur; Auswahl = 2-pt-Akzentring, fehlende Datei = dezente Warnkontur.
    @ViewBuilder private var kontur: some View {
        if markiert { form.strokeBorder(Design.akzent, lineWidth: 2) }
        else if e.defekt { form.strokeBorder(Design.status.warnung.opacity(0.65), lineWidth: 1) }
        else { form.strokeBorder(Design.kontur, lineWidth: 1) }
    }

    // MARK: Schnellaktionen

    /// Material-Leiste oben rechts beim Überfahren: die bestehenden Aktionen der Karte, ohne Umweg über das Kontextmenü.
    /// Größe und Knopfzahl bestimmt `Schnellleiste.mass`: bei jedem Zoom in Bildschirmgröße bedienbar, nie breiter als die Karte.
    private var schnellleiste: some View {
        let m = leistenMass
        return HStack(spacing: 2) {
            if !e.defekt {
                IconKnopf(symbol: e.istMail ? "envelope" : (e.istWeblink ? "safari" : "arrow.up.forward.app"),
                          titel: e.istMail ? "In Mail öffnen" : (e.istWeblink ? "Im Browser öffnen" : (e.istOrdnerRef ? "Im Finder öffnen" : "Öffnen")),
                          groesse: .klein) { app.oeffne(e) }
                if e.istDatei, m.knoepfe > Schnellleiste.kurz {
                    IconKnopf(symbol: "folder", titel: "Im Finder zeigen", groesse: .klein) { app.zeigeImFinder(e) }
                    IconKnopf(symbol: "eye", titel: "Vorschau", kuerzel: "Leertaste", groesse: .klein) { zeigeVorschau() }
                }
            }
            IconKnopf(symbol: "tag", titel: "Schlagwort hinzufügen", groesse: .klein) {
                app.einzelAuswahl(.karte(e.id))
                app.fokusSchlagwort = e.id
            }
            if !e.defekt { ZiehGriff(weblink: e.istWeblink) { ziehAnbieter() } }
        }
        .padding(3)
        .background(Kapsel().fill(Design.flaeche.opacity(0.74)))   // hält die Symbole über jedem Vorschaubild lesbar
        .background(.regularMaterial, in: Kapsel())
        .overlay(Kapsel().strokeBorder(Design.kontur, lineWidth: 1))
        .shadow(color: .black.opacity(Design.schlicht ? 0 : 0.14), radius: 4, y: 1)
        .scaleEffect(m.skala, anchor: .topTrailing)
        .padding(.top, Schnellleiste.randOben).padding(.trailing, Schnellleiste.randRechts)
    }

    private var leistenMass: (knoepfe: Int, skala: CGFloat) {
        let m = Schnellleiste.mass(volle: e.defekt ? 1 : (e.istDatei ? 5 : 3), kartenbreite: e.breite, zoom: app.zoom)
        return (m.knoepfe, CGFloat(m.skala))
    }
    /// Reicht die Leiste (rechtsbündig) bis über das Typ-Badge oben links, weicht das Badge ihr.
    private var leisteDecktBadge: Bool {
        let m = leistenMass
        return e.breite - Schnellleiste.randRechts - CGFloat(Schnellleiste.breite(knoepfe: m.knoepfe)) * m.skala < (app.neuereVersion[e.id] == nil ? 96 : 120)
    }

    private func zeigeVorschau() {
        guard FileManager.default.fileExists(atPath: e.pfad) else { return }
        QuickLookVorschau.shared.zeige([e.url])
    }

    private func ziehAnbieter() -> NSItemProvider {
        if e.istWeblink {
            if let u = e.webURL { return NSItemProvider(object: u as NSURL) }
            return NSItemProvider(object: e.pfad as NSString)
        }
        if FileManager.default.fileExists(atPath: e.pfad) {
            return NSItemProvider(contentsOf: e.url) ?? NSItemProvider(object: e.url as NSURL)
        }
        return NSItemProvider(object: e.url as NSURL)
    }

    // MARK: Inhalt

    @ViewBuilder private var kern: some View {
        switch e.kategorie {
        case .ordnerExtern: ordnerKarte
        case .weblink:      linkKarte
        case .kanban:       BoardObjekt(kanban: app.kanban, e: e)
        default:
            VStack(spacing: 0) {
                vorschauFlaeche
                fuss
            }
        }
    }

    private func ladeOrdnerInhalt() async {
        guard e.istOrdnerRef else { return }
        let url = e.url
        let paar = await Task.detached(priority: .utility) {
            OrdnerInhalt.uebersicht(url, maximal: 40)
        }.value
        ordnerInhalt = paar.liste
        ordnerAnzahl = paar.anzahl
        ordnerGeladen = true
    }

    /// Eigene Farbe des Objekts (nur wenn gesetzt) – erscheint als kleiner Punkt vor dem Namen.
    private var markierungsFarbe: Color? {
        guard let h = e.farbhex, !h.isEmpty else { return nil }
        return Design.linkFarbe(hex: h)
    }

    // MARK: Externer Finder-Ordner (zeigt seinen Inhalt)

    private var ordnerFarbe: Color { Design.objektFarbe(3) }   // Bernstein – hebt sich vom Akzent ab

    private var sichtbareZeilen: Int { max(3, Int((e.hoehe - 104) / 16.5)) }

    private var ordnerKarte: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: e.defekt ? "folder.badge.questionmark" : "folder.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(e.defekt ? Design.status.warnung : ordnerFarbe)
                Text(e.name)
                    .font(Design.font(app.szOrdnerTitel, .semibold)).foregroundStyle(Design.text.primaer)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .background(ordnerFarbe.opacity(0.12))

            VStack(alignment: .leading, spacing: 3) {
                if e.defekt {
                    Chip("Ordner fehlt", symbol: "exclamationmark.triangle.fill", stil: .warnung, groesse: .klein)
                } else if !ordnerGeladen {
                    EmptyView()   // lieber nichts als ein falsches „leer“
                } else if ordnerInhalt.isEmpty {
                    Text("leer").font(Design.font(app.szOrdnerInhalt)).foregroundStyle(Design.text.sekundaer)
                } else {
                    ForEach(ordnerInhalt.prefix(sichtbareZeilen)) { kind in
                        OrdnerInhaltZeile(e: e, kind: kind, farbe: ordnerFarbe)
                    }
                    if ordnerAnzahl > sichtbareZeilen {
                        Text("+ \(ordnerAnzahl - sichtbareZeilen) weitere")
                            .font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                            .padding(.leading, 5)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack(spacing: 5) {
                Image(systemName: "externaldrive").font(.system(size: 9)).foregroundStyle(Design.text.tertiaer)
                // Schmale Karte: lieber die kurze Fassung als ein Umbruch hinter dem Punkt
                ViewThatFits(in: .horizontal) {
                    Text(ordnerGeladen ? "\(ordnerAnzahl) Objekte · Finder-Ordner" : "Finder-Ordner")
                    Text(ordnerGeladen ? "\(ordnerAnzahl) Objekte" : "Finder-Ordner")
                }
                .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer).lineLimit(1)
            }
            .padding(.horizontal, 11).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Trenner() }
        }
    }

    // MARK: Weblink

    private var linkAkzent: Color { Design.linkFarbe(hex: e.farbhex) }

    /// Das hinterlegte Vorschaubild (og:image oder Icon) der Link-Karte.
    private var linkVorschauBild: NSImage? {
        guard let vo = app.vorschauOrdner, let v = e.vorschau else { return nil }
        return VorschauCache.shared.bild(ordner: vo, name: v)
    }
    /// Echtes Vorschaubild (og:image) → als Kopfbild darstellen. Kleine Icons
    /// (Favicon/apple-touch) bleiben als Mini-Symbol neben dem Host.
    private var istBannerBild: Bool {
        (e.vorschau ?? "").hasPrefix("linkbild") && linkVorschauBild != nil
    }
    private var bannerHoehe: CGFloat {
        guard let b = linkVorschauBild, b.size.width > 0 else { return 90 }
        return min(150, e.breite * min(b.size.height / b.size.width, 0.62))
    }

    private var linkKarte: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Kopfbanner: Vorschaubild der Seite (randlos, auf Kartenbreite).
            if istBannerBild, let bild = linkVorschauBild {
                Image(nsImage: bild)
                    .resizable().aspectRatio(contentMode: .fit)   // ganzes Bild zeigen (auch Hochformat)
                    .frame(maxWidth: .infinity)
                    .frame(height: bannerHoehe)
                    .background(matte)
                    .clipped()
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if !istBannerBild {
                        if let bild = linkVorschauBild {
                            Image(nsImage: bild).resizable().aspectRatio(contentMode: .fit)
                                .frame(width: 15, height: 15)
                                .clipShape(RoundedRectangle(cornerRadius: Design.schlicht ? 0 : 3))
                        } else {
                            Image(systemName: e.istMail ? "envelope" : "globe").font(.system(size: 13, weight: .medium))
                                .foregroundStyle(linkAkzent)
                        }
                    }
                    Text(e.webHost).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.forward").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Design.text.tertiaer)
                }
                Text(e.name)
                    .font(Design.font(app.szDateiname, .medium)).foregroundStyle(Design.text.primaer)
                    .lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                if intern, !e.kommentar.isEmpty {
                    Text(e.kommentar)
                        .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                        .lineLimit(3).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if intern, !e.tagListe.isEmpty { TagChips(tags: e.tagListe) }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .leading) {
            Rectangle().fill(linkAkzent).frame(width: 3)   // dezente Objektfarbe: schmaler Streifen am linken Rand
        }
    }

    // MARK: Datei

    /// Vorschaufläche mit Typ-Badge oben links. Fehlende Dateien erscheinen blass und entfärbt.
    private var vorschauFlaeche: some View {
        vorschau
            .opacity(e.defekt ? 0.4 : 1)
            .saturation(e.defekt ? 0 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(matte)
            .clipped()
            .overlay(alignment: .topLeading) { statusSlot }
    }

    /// Slot oben links auf der Vorschau: das Typ-Badge – hier kommen später weitere kleine Statussymbole hinzu
    /// („neuere Version vorhanden“). Er weicht der Schnellleiste, sobald sich beide berühren würden.
    private var statusSlot: some View {
        HStack(spacing: 4) {
            if intern {
                TypBadge(kategorie: e.kategorie, endung: e.endung)
                if let aktuell = app.neuereVersion[e.id] { NeuereVersionAbzeichen(aktuell: aktuell) }
            }
        }
        .padding(.leading, 8).padding(.top, 8)
        .opacity(hoverAn && badgeWeicht ? 0 : 1)
    }

    @ViewBuilder private var vorschau: some View {
        if let vo = app.vorschauOrdner, let v = e.vorschau,
           let bild = VorschauCache.shared.bild(ordner: vo, name: v) {
            Image(nsImage: bild).resizable().aspectRatio(contentMode: .fit).padding(4)
        } else {
            Image(nsImage: VorschauCache.shared.icon(pfad: e.pfad))
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 72, height: 72)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var fuss: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if intern, let m = markierungsFarbe { Circle().fill(m).frame(width: 7, height: 7) }
                // Umbruchstellen (Zero-Width-Space) hinter „_“ und „-“: lange Namen brechen dort, nicht mitten in der Endung.
                Text(e.name.replacingOccurrences(of: "_", with: "_\u{200B}").replacingOccurrences(of: "-", with: "-\u{200B}"))
                    .font(Design.font(app.szDateiname, .medium))
                    .foregroundStyle(Design.text.primaer)
                    .lineLimit(2).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(e.name)
            }
            if intern, e.defekt {
                Chip("Datei fehlt", symbol: "exclamationmark.triangle.fill", stil: .warnung, groesse: .klein)
            } else if intern, !e.groesseText.isEmpty {
                Text(e.groesseText).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
            }
            // Zweite Kurzzeile: nur ein Kommentar, den der Nutzer selbst gesetzt oder aus einer Beschreibung übernommen hat – nie ein ungeprüfter KI-Text.
            if intern, !e.kommentar.isEmpty {
                Text(e.kommentar).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if intern, !e.tagListe.isEmpty { TagChips(tags: e.tagListe).padding(.top, 2) }
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var ziehGeste: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Leinwand.raum))
            .updating($zieht) { _, ziehend, _ in ziehend = true }
            .onChanged { g in
                if app.markierung.count > 1 && app.istMarkiert(.karte(e.id)) {
                    if letzteTrans == .zero { app.beginneAktion() }
                    let dx = (g.translation.width - letzteTrans.width) / app.zoom
                    let dy = (g.translation.height - letzteTrans.height) / app.zoom
                    app.verschiebeMarkierung(dx: dx, dy: dy)
                    letzteTrans = g.translation
                } else {
                    let s = start ?? CGPoint(x: e.x, y: e.y)
                    if start == nil {
                        app.beginneAktion(); start = s
                        if app.optionAktiv { app.dupliziereKarteAnOrt(e.id) }   // ⌥ → Kopie bleibt zurück
                        app.einzelAuswahl(.karte(e.id))
                    }
                    let roh = CGPoint(x: s.x + g.translation.width / app.zoom,
                                      y: s.y + g.translation.height / app.zoom)
                    let p = app.andockPunkt(.karte(e.id), roh: roh,
                                            groesse: CGSize(width: e.breite, height: e.hoehe))
                    app.verschiebe(e.id, x: p.x, y: p.y)
                    app.aktualisiereZiel(CGPoint(x: p.x + e.breite / 2, y: p.y + e.hoehe / 2))
                }
            }
            .onEnded { _ in
                app.loescheHilfslinien()
                if letzteTrans != .zero { letzteTrans = .zero; app.sichereMarkierung() }
                else { start = nil; app.sichereKarte(e.id) }
            }
    }

    @ViewBuilder private var menue: some View {
        if e.istKanban {
            Button("Board öffnen") { app.oeffne(e) }
            Divider()
            Button("Von der Pinnwand entfernen", role: .destructive) { app.frageLoeschen(.karte(e.id)) }
        } else if e.istWeblink {
            Button(e.istMail ? "In Mail öffnen" : "Im Browser öffnen") { app.oeffne(e) }
            Button("Adresse kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(e.pfad, forType: .string)
            }
            Button("Link bearbeiten…") { app.starteLinkBearbeiten(e.id) }
            if !e.istMail { Button("Vorschau neu laden") { app.ladeLinkVorschauNeu(e.id) } }
            WiedervorlageMenue(app: app, e: e)
            AufBoardMenue(app: app, element: .karte(e.id))
            Divider()
            Button("Entfernen", role: .destructive) { app.frageLoeschen(.karte(e.id)) }
        } else if e.istOrdnerRef {
            Button("Im Finder öffnen") { app.oeffne(e) }
            Button("Inhalt neu einlesen") { app.neuIndiziere(e.id); Task { await ladeOrdnerInhalt() } }
            pfadMenue
            WiedervorlageMenue(app: app, e: e)
            AufBoardMenue(app: app, element: .karte(e.id))
            Divider()
            Button("Von der Pinnwand entfernen", role: .destructive) { app.frageLoeschen(.karte(e.id)) }
        } else {
            Button("Öffnen") { app.oeffne(e) }
            Button("Im Finder anzeigen") { app.zeigeImFinder(e) }
            Button("Öffnen mit…") { app.oeffneMit(e) }
            pfadMenue
            WiedervorlageMenue(app: app, e: e)
            AufBoardMenue(app: app, element: .karte(e.id))
            Divider()
            Button("Neu verknüpfen…") {
                if let url = Dateiauswahl.datei() { app.neuVerknuepfe(e, mit: url) }
            }
            Button("Vorschau neu erzeugen") { app.neuIndiziere(e.id) }
            if e.kategorie == .indesign && InDesignRender.verfuegbar {
                Button("Seitenvorschau mit InDesign rendern") { app.rendereInDesign(e.id) }
            }
            Button("Von der Pinnwand entfernen", role: .destructive) {
                app.frageLoeschen(.karte(e.id))
            }
        }
    }

    @ViewBuilder private var pfadMenue: some View {
        Menu("Pfad kopieren") {
            Button("macOS-Pfad (/)") { app.kopierePfad(e, windows: false) }
            Button("Windows-Pfad (\\)") { app.kopierePfad(e, windows: true) }
        }
    }
}

/// Eine Karte ist für VoiceOver EIN Element („Name, Typ“, gewählt) mit den Aktionen der Schnellleiste. Ohne das wird jede Karte samt Vorschau,
/// Schriften, Chips und Knöpfen zu einem eigenen Zugänglichkeitsbaum – bei einigen hundert Karten steht die Oberfläche dann sekundenlang still.
private struct KarteZugaenglichkeit: ViewModifier {
    @EnvironmentObject var app: AppModell
    let e: Eintrag
    let markiert: Bool

    private var art: String { e.istMail ? "E-Mail" : e.istWeblink ? "Link" : (e.istOrdnerRef ? "Finder-Ordner" : e.endung.uppercased()) }

    @ViewBuilder func body(content: Content) -> some View {
        if e.istKanban {   // die Karten im Board und „Board öffnen“ bleiben einzeln erreichbar
            content
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Board \(e.name)")
                .accessibilityAddTraits(markiert ? .isSelected : [])
                .accessibilityAction(named: "Board öffnen") { app.oeffne(e) }
                .accessibilityAction(named: "Schlagwort hinzufügen") { app.einzelAuswahl(.karte(e.id)); app.fokusSchlagwort = e.id }
        } else {
            datei(content)
        }
    }

    private func datei(_ content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((e.defekt ? "\(e.name), \(art), Datei fehlt" : "\(e.name), \(art)")
                                + (e.wiedervorlage.map { ", Wiedervorlage \(KanbanFaellig.kurz($0))" } ?? ""))
            .accessibilityAddTraits(markiert ? .isSelected : [])
            .accessibilityAction(named: e.istMail ? "In Mail öffnen" : e.istWeblink ? "Im Browser öffnen" : "Öffnen") { app.oeffne(e) }
            .accessibilityAction(named: "Im Finder zeigen") { if e.istDatei { app.zeigeImFinder(e) } }
            .accessibilityAction(named: "Schlagwort hinzufügen") { app.einzelAuswahl(.karte(e.id)); app.fokusSchlagwort = e.id }
    }
}

/// Griff in der Schnellleiste zum Herausziehen der Datei (bzw. des Links) in den Finder oder eine andere App.
private struct ZiehGriff: View {
    let weblink: Bool
    let anbieter: () -> NSItemProvider
    @State private var hover = false

    var body: some View {
        IconKnopfDarstellung(symbol: weblink ? "link" : "square.and.arrow.up", groesse: .klein, zustand: hover ? .hover : .ruhend)
            .onHover { hover = $0 }
            .hoverAnimation(value: hover)
            .onDrag(anbieter)
            .help(weblink ? "Link in eine andere App ziehen" : "In den Finder oder eine andere App ziehen (kopiert die Datei)")
            .accessibilityLabel(weblink ? "Link ziehen" : "In den Finder ziehen")
    }
}

/// Eine anklickbare Zeile im Inhalt eines referenzierten Finder-Ordners.
/// Ein Klick öffnet das Element direkt, ⌥-Klick zeigt es im Finder. Als echter
/// Button (statt Tap-Geste) reagiert er zuverlässig – auch in der skalierten
/// Leinwand. Die Karte selbst wählt/zieht man über ihre Titelzeile.
struct OrdnerInhaltZeile: View {
    @EnvironmentObject var app: AppModell
    let e: Eintrag
    let kind: OrdnerInhalt.Eintrag
    let farbe: Color
    @State private var hover = false

    var body: some View {
        Button {
            let imFinderZeigen = NSEvent.modifierFlags.contains(.option)
            app.oeffneOrdnerKind(e, kind, reveal: imFinderZeigen)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: kind.istOrdner ? "folder" : "doc")
                    .font(.system(size: CGFloat(app.szOrdnerInhalt) * 0.86))
                    .foregroundStyle(kind.istOrdner ? farbe : Design.text.sekundaer)
                Text(kind.name).font(Design.font(app.szOrdnerInhalt)).foregroundStyle(Design.text.primaer)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Image(systemName: kind.istOrdner ? "arrow.up.forward.square" : "arrow.up.forward.app")
                    .font(.system(size: CGFloat(app.szOrdnerInhalt) * 0.92, weight: .semibold))
                    .foregroundStyle(Design.text.sekundaer)
                    .opacity(hover ? 1 : 0)
            }
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous)
                .fill(hover ? Design.hoverFlaeche : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Klick öffnet „\(kind.name)“ · ⌥-Klick zeigt es im Finder")
    }
}

// MARK: - Ordner (Container)

/// Maße der eingeklappten Mappe: eine schmale Kapsel, deren Breite dem Namen folgt. `AppModell.rechteck` rechnet mit denselben
/// Maßen, damit Verbindungen an der sichtbaren Kante andocken (nicht an der – viel breiteren – ausgeklappten Mappe).
enum OrdnerKapsel {
    /// Höhe des Rahmens, in dem die Kapsel mittig sitzt (so hoch war die Kachel schon für Verbinden und Andocken gerechnet).
    static let hoehe: CGFloat = 46
    static let kapselHoehe: CGFloat = 36

    static func breite(name: String, symbol: Bool, zaehler: Int, schriftgroesse: Double) -> CGFloat {
        let schrift = Design.nsFont(CGFloat(schriftgroesse), .semibold)
        let text = min(ceil((name as NSString).size(withAttributes: [.font: schrift]).width), 240)
        let ziffern = CGFloat(String(zaehler).count)
        // Ränder 2 × 12 · Pfeil 8 · Ordner 17 oder gewähltes Symbol 20 · Name · Zähler-Chip (2 × 6 + Ziffern) · 3 Abstände 8 · Reserve 8
        return 24 + 8 + (symbol ? 20 : 17) + text + 12 + ziffern * 6.5 + 8 * 3 + 8
    }
}

/// Mappe: ausgeklappt ein ruhiger Rahmen in der Mappenfarbe mit Kopfzeile (Pfeil, Ordner, Symbol, Titel, Zähler-Chip),
/// eingeklappt eine schmale Kapsel.
struct OrdnerAnsicht: View, Equatable {
    @EnvironmentObject var app: AppModell
    let o: Ordner
    /// Gleich, solange das Objekt gleich ist: Ein Schwenk- oder Zoomschritt der Leinwand wertet die Ansicht nicht neu aus (ihre eigenen Zustände tun es weiter).
    nonisolated static func == (a: OrdnerAnsicht, b: OrdnerAnsicht) -> Bool { a.o == b.o }
    @State private var letzteTrans: CGSize = .zero
    @State private var bearbeite = false
    @State private var nameEntwurf = ""
    @FocusState private var fokus: Bool

    private var markiert: Bool { app.istMarkiert(.ordner(o.id)) }
    private var einzeln: Bool { app.auswahl == .ordner(o.id) }
    private var farbe: Color { Design.farbe(index: o.farbe, hex: o.farbhex) }
    private var zielAktiv: Bool { app.zielOrdner == o.id }
    private var form: RoundedRectangle { RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous) }

    var body: some View {
        Group { if o.eingeklappt { kompakt } else { ausgeklappt } }
            .contextMenu {
                Button(o.eingeklappt ? "Ausklappen" : "Einklappen") { app.klappeOrdner(o.id) }
                Button("Umbenennen") { starteBearbeiten() }
                Button("Inhalt als Gitter anordnen") { app.ordneMappeAlsRaster(o.id) }
                AufBoardMenue(app: app, element: .ordner(o.id))
                Divider()
                Button("Mappe auflösen", role: .destructive) { app.frageLoeschen(.ordner(o.id)) }
            }
    }

    // Ausgeklappt: Rahmen mit Kopfzeile. Ablegen einer Karte (zielAktiv) färbt die Fläche kräftiger und lässt sie leuchten.
    private var ausgeklappt: some View {
        VStack(spacing: 0) {
            titelleiste
            Spacer(minLength: 0)
        }
        .frame(width: o.breite, height: o.hoehe, alignment: .top)
        .background(form.fill(farbe.opacity(zielAktiv ? 0.16 : 0.06)))
        .contentShape(Rectangle())
        .onTapGesture { app.objektGetippt(.ordner(o.id)) }   // ganze Fläche wählbar/verbindbar
        .overlay(
            form.strokeBorder(zielAktiv ? farbe : (markiert ? Design.akzent : farbe.opacity(0.35)),
                              lineWidth: (zielAktiv || markiert) ? 2 : 1)
                .allowsHitTesting(false)
        )
        .shadow(color: farbe.opacity(zielAktiv ? 0.4 : 0), radius: zielAktiv ? 12 : 0)
        .shadow(color: Design.akzent.opacity(markiert ? 0.28 : 0), radius: markiert ? 10 : 0)
        .federAnimation(value: zielAktiv)   // eine Karte über der Mappe: Fläche und Rand federn auf
        .federAnimation(value: markiert)
        .overlay {
            if einzeln {
                EckGriffe(farbe: farbe, verh: nil, minB: 180, minH: 130,
                          ecken: [.obenRechts, .untenLinks, .untenRechts],
                          rechteck: { CGRect(x: o.x, y: o.y, width: o.breite, height: o.hoehe) },
                          beginn: { app.beginneAktion() },
                          aktualisiere: { app.formeOrdner(o.id, $0) },
                          ende: { app.sichereOrdner(o.id) })
            }
        }
    }

    private var titelleiste: some View {
        HStack(spacing: 8) {
            pfeil("chevron.down", "Mappe einklappen")
            kennzeichen(groesse: 12)

            if bearbeite {
                TextField("Name", text: $nameEntwurf)
                    .textFieldStyle(.plain).font(Design.font(app.szOrdnerTitel, .semibold))
                    .foregroundStyle(Design.text.primaer).focused($fokus)
                    .onSubmit(commitName)
                    .frame(maxWidth: 180)
            } else {
                Text(o.name).font(Design.font(app.szOrdnerTitel, .semibold)).foregroundStyle(Design.text.primaer)
                    .lineLimit(1).truncationMode(.tail)   // bricht nie mitten im Wort um; die Kopfzeile bleibt eine Zeile
                    .onTapGesture(count: 2) { starteBearbeiten() }
                    .help(o.name)
            }

            Chip.zaehler(app.mitgliederZahl(o.id), stil: .farbe(farbe), groesse: .klein)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(farbe.opacity(0.10))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Design.schlicht ? 0 : 16, topTrailingRadius: Design.schlicht ? 0 : 16))
        .overlay(alignment: .bottom) { Rectangle().fill(farbe.opacity(0.18)).frame(height: 1) }
        .contentShape(Rectangle())
        .gesture(ziehGeste)   // Titel ziehen = Ordner verschieben
    }

    // Eingeklappt: schmale Kapsel (Breite aus `OrdnerKapsel`, mittig in dem 46 pt hohen Rahmen der Verbindungs-Geometrie)
    private var kompakt: some View {
        let breite = OrdnerKapsel.breite(name: o.name, symbol: !o.symbol.isEmpty, zaehler: app.mitgliederZahl(o.id),
                                         schriftgroesse: app.szOrdnerTitel)
        return HStack(spacing: 8) {
            pfeil("chevron.right", "Mappe ausklappen")
            kennzeichen(groesse: 13)
            Text(o.name).font(Design.font(app.szOrdnerTitel, .semibold)).foregroundStyle(Design.text.primaer)
                .lineLimit(1)
            Chip.zaehler(app.mitgliederZahl(o.id), stil: .farbe(farbe), groesse: .klein)
        }
        .padding(.horizontal, 12)
        .frame(width: breite, height: OrdnerKapsel.kapselHoehe)
        .background(Kapsel().fill(Design.flaeche))
        .overlay(Kapsel().strokeBorder(markiert ? Design.akzent : farbe.opacity(0.5), lineWidth: markiert ? 2 : 1))
        .shadow(color: Design.akzent.opacity(markiert ? 0.28 : 0), radius: markiert ? 9 : 0)
        .schatten(.ruhend)
        .federAnimation(value: markiert)
        .frame(height: OrdnerKapsel.hoehe)
        .contentShape(Rectangle())
        .onTapGesture { app.objektGetippt(.ordner(o.id)) }
        .gesture(ziehGeste)
    }

    /// Die Greiffläche wächst beim Herauszoomen mit (wie bei `EckGriffe`): auf dem Bildschirm bleibt sie bis Zoom ⅓ so groß wie bei 100 %.
    private func pfeil(_ symbol: String, _ titel: String) -> some View {
        KameraLeser {
            let mehr = 7 * max(0, CGFloat(min(1 / app.zoom, 3)) - 1)
            Button { app.klappeOrdner(o.id) } label: {
                Image(systemName: symbol).font(.system(size: 10, weight: .bold))
                    .frame(width: 14, height: 20).contentShape(Rectangle().inset(by: -mehr))
            }
            .buttonStyle(.plain).foregroundStyle(farbe)
            .help(titel).accessibilityLabel(titel)
        }
    }

    /// Das gewählte Symbol ersetzt das Mappen-Zeichen (beides nebeneinander war doppelt gemeint).
    @ViewBuilder private func kennzeichen(groesse: CGFloat) -> some View {
        if o.symbol.isEmpty { Image(systemName: "folder.fill").font(.system(size: groesse)).foregroundStyle(farbe) } else { symbolAbzeichen }
    }

    @ViewBuilder private var symbolAbzeichen: some View {
        if !o.symbol.isEmpty {
            Button { app.filtereNachSymbol(o.symbol) } label: {
                SymbolAbzeichen(symbol: o.symbol, farbe: farbe, groesse: 20, flach: true)
            }
            .buttonStyle(.plain)
            .help("Klick filtert nach diesem Symbol").accessibilityLabel("Nach diesem Symbol filtern")
        }
    }

    /// Titelleiste ziehen → Ordner + Mitglieder verschieben (oder ganze Markierung).
    private var ziehGeste: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Leinwand.raum))
            .onChanged { g in
                let multi = app.markierung.count > 1 && app.istMarkiert(.ordner(o.id))
                if letzteTrans == .zero { app.beginneAktion() }
                if letzteTrans == .zero && !multi { app.einzelAuswahl(.ordner(o.id)) }
                let dx = (g.translation.width - letzteTrans.width) / app.zoom
                let dy = (g.translation.height - letzteTrans.height) / app.zoom
                if multi { app.verschiebeMarkierung(dx: dx, dy: dy) }
                else { app.verschiebeOrdner(o.id, dx: dx, dy: dy) }
                letzteTrans = g.translation
            }
            .onEnded { _ in
                let multi = app.markierung.count > 1 && app.istMarkiert(.ordner(o.id))
                letzteTrans = .zero
                if multi { app.sichereMarkierung() } else { app.sichereOrdner(o.id) }
            }
    }

    private func starteBearbeiten() {
        nameEntwurf = o.name
        bearbeite = true
        DispatchQueue.main.async { fokus = true }
    }
    private func commitName() {
        app.benenneOrdner(o.id, nameEntwurf)
        bearbeite = false
    }
}

// MARK: - Übergeordneter Rahmen / Bereich

/// Fläche eines Bereichs: weicher, fein gestrichelter Rahmen in der Bereichsfarbe. In der App und im Export dieselbe Zeichnung.
struct BereichsFlaeche: View {
    let farbe: Color
    var aktiv = false          // in der Bereichs-Navigation hervorgehoben
    var optionAktiv = false    // ⌥ gedrückt: die ganze Fläche ist greifbar

    private var form: RoundedRectangle { RoundedRectangle(cornerRadius: Design.radius.sheet, style: .continuous) }

    var body: some View {
        form.fill(farbe.opacity(aktiv ? 0.09 : (optionAktiv ? 0.10 : 0.045)))
            .overlay(form.strokeBorder(farbe.opacity(aktiv ? 0.75 : (optionAktiv ? 0.6 : 0.3)),
                                       style: StrokeStyle(lineWidth: aktiv ? 2 : 1.25, lineCap: .round, dash: [9, 8])))
    }
}

/// Titelkapsel eines Bereichs oben links: Symbol in der Bereichsfarbe, Name in der Textfarbe (Eingabefeld beim Umbenennen).
struct BereichsTitel<Inhalt: View>: View {
    let farbe: Color
    @ViewBuilder let inhalt: () -> Inhalt

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "rectangle.dashed").font(.system(size: 11, weight: .semibold)).foregroundStyle(farbe)
            inhalt()
        }
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Kapsel().fill(Design.flaeche))
        .overlay(Kapsel().strokeBorder(Design.kontur, lineWidth: 1))
        .schatten(.ruhend)
    }
}

struct RahmenAnsicht: View, Equatable {
    @EnvironmentObject var app: AppModell
    let r: Rahmen
    /// Gleich, solange das Objekt gleich ist: Ein Schwenk- oder Zoomschritt der Leinwand wertet die Ansicht nicht neu aus (ihre eigenen Zustände tun es weiter).
    nonisolated static func == (a: RahmenAnsicht, b: RahmenAnsicht) -> Bool { a.r == b.r }
    @State private var letzteTrans: CGSize = .zero
    @State private var bearbeite = false
    @State private var entwurf = ""
    @FocusState private var fokus: Bool

    private var farbe: Color { Design.objektFarbe(r.farbe) }
    private var aktiv: Bool { app.aktiverRahmen == r.id }

    var body: some View {
        BereichsFlaeche(farbe: farbe, aktiv: aktiv, optionAktiv: app.optionAktiv)
            .hoverAnimation(value: aktiv)
            .frame(width: r.breite, height: r.hoehe)
            .allowsHitTesting(false)                 // Fläche durchklickbar – Objekte bleiben bedienbar
            // ⌥ gedrückt → ganze Fläche greifbar zum Verschieben.
            .overlay {
                if app.optionAktiv {
                    RoundedRectangle(cornerRadius: Design.radius.sheet, style: .continuous)
                        .fill(farbe.opacity(0.001))
                        .contentShape(RoundedRectangle(cornerRadius: Design.radius.sheet, style: .continuous))
                        .gesture(ziehGeste)
                }
            }
            // Auf einer Folie weder Titelchip noch Eck-Griffe (die „ruhigen“ Griffe stehen sonst in jeder Ecke); der Titel steht in der Anzeige.
            .overlay(alignment: .topLeading) { if app.praesentation == nil { titelChip.padding(12) } }
            .overlay {
                if app.praesentation == nil {
                    EckGriffe(farbe: farbe, verh: nil, minB: 400, minH: 280, ruhig: true,
                              rechteck: { CGRect(x: r.x, y: r.y, width: r.breite, height: r.hoehe) },
                              beginn: { app.beginneAktion(); app.aktiverRahmen = r.id },
                              aktualisiere: { app.formeRahmenObjekt(r.id, $0) },
                              ende: { app.sichereRahmen(r.id) })
                }
            }
    }

    private var titelChip: some View {
        BereichsTitel(farbe: farbe) {
            if bearbeite {
                TextField("Bereich", text: $entwurf)
                    .textFieldStyle(.plain).font(Design.schrift.text.weight(.semibold))
                    .foregroundStyle(Design.text.primaer).focused($fokus).frame(maxWidth: 200)
                    .onSubmit(commit)
            } else {
                Text(r.name).font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                    .onTapGesture(count: 2) { starteBearbeiten() }
            }
        }
        .contentShape(Kapsel())
        .gesture(ziehGeste)
        .onTapGesture { app.aktiverRahmen = r.id }
        .help("Ziehen verschiebt den Bereich · ⌥ (Option) halten, um ihn an der ganzen Fläche zu fassen")
        .contextMenu {
            Button("Hierher springen") { app.springeZuRahmen(r.id) }
            Button("Ab hier präsentieren") { app.startePraesentation(ab: r.id) }
            Button("Link kopieren") { app.kopiereBereichLink(r.id) }
            Button("Umbenennen") { starteBearbeiten() }
            Menu("Farbe") {
                ForEach(0..<Design.objektFarben.count, id: \.self) { i in
                    Button(Design.objektNamen[i]) { app.setzeRahmenFarbe(r.id, i) }
                }
            }
            Divider()
            Button("Bereich löschen", role: .destructive) { app.loescheRahmen(r.id) }
        }
    }

    private var ziehGeste: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Leinwand.raum))
            .onChanged { g in
                if letzteTrans == .zero { app.beginneAktion(); app.aktiverRahmen = r.id }
                let dx = (g.translation.width - letzteTrans.width) / app.zoom
                let dy = (g.translation.height - letzteTrans.height) / app.zoom
                app.verschiebeRahmen(r.id, dx: dx, dy: dy)
                letzteTrans = g.translation
            }
            .onEnded { _ in letzteTrans = .zero; app.sichereRahmen(r.id) }
    }

    private func starteBearbeiten() {
        entwurf = r.name; bearbeite = true
        DispatchQueue.main.async { fokus = true }
    }
    private func commit() { app.benenneRahmen(r.id, entwurf); bearbeite = false }
}

// MARK: - Notiz (Textfeld)

/// Umriss eines Notizzettels: weich abgerundet, unten rechts die umgeknickte Ecke abgeschnitten.
struct ZettelForm: Shape {
    static let ecke: CGFloat = 14
    var radius: CGFloat = Design.schlicht ? 0 : 6

    func path(in r: CGRect) -> Path {
        let e = Self.ecke
        var p = Path()
        p.move(to: CGPoint(x: r.minX + radius, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + radius), radius: radius)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - e))
        p.addLine(to: CGPoint(x: r.maxX - e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + radius, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - radius), radius: radius)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + radius, y: r.minY), radius: radius)
        p.closeSubpath()
        return p
    }
}

struct NotizAnsicht: View, Equatable {
    @EnvironmentObject var app: AppModell
    let n: Notiz
    /// Gleich, solange das Objekt gleich ist: Ein Schwenk- oder Zoomschritt der Leinwand wertet die Ansicht nicht neu aus (ihre eigenen Zustände tun es weiter).
    nonisolated static func == (a: NotizAnsicht, b: NotizAnsicht) -> Bool { a.n == b.n }
    @State private var start: CGPoint?
    @State private var letzteTrans: CGSize = .zero
    @State private var bearbeite = false
    @State private var entwurf = ""
    @GestureState private var zieht = false   // gerade am Ziehen: der Zettel hebt sich ab und federt beim Ablegen zurück

    private var markiert: Bool { app.istMarkiert(.notiz(n.id)) }
    private var einzeln: Bool { app.auswahl == .notiz(n.id) }
    private var istZettel: Bool { n.zettel }
    /// Grundfarbe eines Zettels (Palette/Hex); die Fläche ist ihr Pastell, die Schrift die dunkle Zettel-Tinte.
    private var zettelFarbe: Color { Design.farbe(index: n.farbe, hex: n.farbhex) }
    private var textFarbe: Color {
        istZettel ? Design.zettelTinte : Design.notizTextFarbe(farbe: n.farbe, hex: n.farbhex)
    }
    /// Farbe für das Symbol-Abzeichen: beim Zettel seine Grundfarbe, sonst die Textfarbe.
    private var akzent: Color { istZettel ? zettelFarbe : textFarbe }
    /// Schriftgröße nach Stil – individuell in den Einstellungen festgelegt.
    private var schriftGroesse: CGFloat { CGFloat(app.notizGroesse(n.stil)) }
    private var schriftGewicht: Font.Weight {
        switch n.stil {
        case 2: return .bold         // Überschrift 1
        case 1: return .semibold     // Überschrift 2
        case 3: return .semibold     // Überschrift 3
        default: return .regular     // Text
        }
    }
    private var schrift: Font { Design.font(schriftGroesse, schriftGewicht) }

    var body: some View {
        // Post-it: immer als Papier gefüllt, mit weichem Schatten. Freier Text: rahmenlos, Fläche und Ring nur bei Auswahl.
        let blatt = inhalt
            .frame(width: n.breite, height: n.hoehe, alignment: .topLeading)
            .clipShape(blattForm)   // zu langer Text endet am Blatt statt darunter auf der Leinwand zu hängen
            .background(hintergrund)
            .overlay(rand)
            .overlay(alignment: .bottomTrailing) { if istZettel { eselsohr } }
        Group {
            if istZettel { blatt.schatten(zieht ? .angehoben : .zettel).scaleEffect(zieht ? 1.03 : 1) } else { blatt }
        }
        .shadow(color: Design.akzent.opacity(markiert ? 0.3 : 0), radius: markiert ? 9 : 0)
        .federAnimation(value: markiert)
        .federAnimation(value: zieht)
        .contentShape(Rectangle())
        .overlay(alignment: .topLeading) {
            if app.praesentation == nil, !n.symbol.isEmpty {   // Status-Symbole sind intern: nicht auf eine Folie
                Button { app.filtereNachSymbol(n.symbol) } label: {
                    SymbolAbzeichen(symbol: n.symbol, farbe: akzent)
                }
                .buttonStyle(.plain)
                .offset(x: -9, y: -9)
                .help("Nach diesem Symbol filtern").accessibilityLabel("Nach diesem Symbol filtern")
            }
        }
        .overlay {
            if einzeln || bearbeite {
                EckGriffe(verh: nil, minB: max(120, mindestmass.breite), minH: max(54, mindestmass.hoehe),
                          ecken: n.symbol.isEmpty ? Ecke.allCases : [.obenRechts, .untenLinks, .untenRechts],
                          rechteck: { CGRect(x: n.x, y: n.y, width: n.breite, height: n.hoehe) },
                          beginn: { app.beginneAktion() },
                          aktualisiere: { app.formeNotiz(n.id, $0) },
                          ende: { app.sichereNotizRahmen(n.id) })
            }
        }
        .gesture(ziehGeste, including: bearbeite ? .subviews : .all)
        .onTapGesture(count: 2) { starte() }
        .onTapGesture(count: 1) { app.objektGetippt(.notiz(n.id)) }
        .onAppear { if app.fokusNotiz == n.id { app.fokusNotiz = nil; starte() } }
        .onChange(of: app.notizBearbeiten) { _, v in
            if v == n.id { app.notizBearbeiten = nil; starte() }
        }
        .onChange(of: app.auswahl) { _, neu in
            if bearbeite && neu != .notiz(n.id) { beendeBearbeiten() }
        }
        .contextMenu { menue }
    }

    /// Umriss des Blatts (Zettel mit abgeschnittener Ecke, freier Text mit Auswahlfläche) – daran wird der Text abgeschnitten.
    private var blattForm: AnyShape {
        istZettel ? AnyShape(ZettelForm()) : AnyShape(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
    }
    private var mindestmass: (breite: Double, hoehe: Double) { app.notizMinimum(n.stil) }

    @ViewBuilder private var hintergrund: some View {
        if istZettel {
            // Papier: Pastell der Zettelfarbe, nach unten einen Hauch tiefer (deckende Stützstellen, siehe `Design.pastell`).
            ZettelForm().fill(LinearGradient(colors: [Design.pastell(zettelFarbe), Design.pastell(zettelFarbe, tiefe: 0.06)],
                                             startPoint: .top, endPoint: .bottom))
        } else {
            RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                .fill((markiert || bearbeite) ? Design.hoverFlaeche : Color.clear)
        }
    }

    /// Umgeknickte Ecke unten rechts – das klassische Post-it-Signal: die Rückseite des Blatts, etwas dunkler als das Papier.
    private var eselsohr: some View {
        let s = ZettelForm.ecke
        return ZStack {
            Path { p in
                p.move(to: CGPoint(x: s, y: 0))
                p.addLine(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 0, y: s))
                p.closeSubpath()
            }
            .fill(LinearGradient(colors: [Design.pastell(zettelFarbe, tiefe: 0.08), Design.pastell(zettelFarbe, tiefe: 0.24)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            Path { p in
                p.move(to: CGPoint(x: s, y: 0))
                p.addLine(to: CGPoint(x: 0, y: s))
            }
            .stroke(Design.zettelTinte.opacity(0.16), lineWidth: 0.75)
        }
        .frame(width: s, height: s)
    }

    @ViewBuilder private var rand: some View {
        if istZettel {
            if markiert { ZettelForm().stroke(Design.akzent, lineWidth: 2) }
        } else {
            RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                .strokeBorder(Design.akzent, lineWidth: 1.5)
                .opacity((markiert || bearbeite) ? 1 : 0)
        }
    }

    @ViewBuilder private var inhalt: some View {
        if bearbeite {
            RichNotizEditor(text: $entwurf, befehl: $app.notizFormat,
                            groesse: schriftGroesse, farbe: NSColor(textFarbe),
                            onEnde: { beendeBearbeiten() })
                .padding(5)
                .onChange(of: entwurf) { _, neu in app.setzeNotizText(n.id, neu) }
        } else {
            NotizInhalt(text: n.text, font: schrift, farbe: textFarbe,
                        platzhalter: istZettel ? "Zettel…" : "Text…",
                        toggle: { app.toggleNotizCheckliste(n.id, zeile: $0) })
                .padding(istZettel ? 11 : 9)
        }
    }

    private var ziehGeste: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Leinwand.raum))
            .updating($zieht) { _, ziehend, _ in ziehend = true }
            .onChanged { g in
                if app.markierung.count > 1 && app.istMarkiert(.notiz(n.id)) {
                    if letzteTrans == .zero { app.beginneAktion() }
                    let dx = (g.translation.width - letzteTrans.width) / app.zoom
                    let dy = (g.translation.height - letzteTrans.height) / app.zoom
                    app.verschiebeMarkierung(dx: dx, dy: dy)
                    letzteTrans = g.translation
                } else {
                    let s = start ?? CGPoint(x: n.x, y: n.y)
                    if start == nil {
                        app.beginneAktion(); start = s
                        if app.optionAktiv { app.dupliziereNotizAnOrt(n.id) }   // ⌥ → Kopie bleibt zurück
                        app.einzelAuswahl(.notiz(n.id))
                    }
                    let roh = CGPoint(x: s.x + g.translation.width / app.zoom,
                                      y: s.y + g.translation.height / app.zoom)
                    let p = app.andockPunkt(.notiz(n.id), roh: roh,
                                            groesse: CGSize(width: n.breite, height: n.hoehe))
                    app.verschiebeNotiz(n.id, x: p.x, y: p.y)
                    app.aktualisiereZiel(CGPoint(x: p.x + n.breite / 2, y: p.y + n.hoehe / 2))
                }
            }
            .onEnded { _ in
                app.loescheHilfslinien()
                if letzteTrans != .zero { letzteTrans = .zero; app.sichereMarkierung() }
                else { start = nil; app.sichereNotizRahmen(n.id) }
            }
    }

    @ViewBuilder private var menue: some View {
        Button("Bearbeiten") { starte() }
        AufBoardMenue(app: app, element: .notiz(n.id))
        Divider()
        Button("Textfeld löschen", role: .destructive) { app.frageLoeschen(.notiz(n.id)) }
    }

    private func starte() {
        entwurf = n.text
        app.einzelAuswahl(.notiz(n.id))
        bearbeite = true
    }

    private func beendeBearbeiten() {
        guard bearbeite else { return }
        bearbeite = false
        app.setzeNotizText(n.id, entwurf)
        app.beendeNotizText()
        app.wachseNotiz(n.id, auf: noetigeHoehe(fuer: entwurf))   // der Editor scrollt, die Anzeige nicht: das Blatt wächst mit dem Text
    }

    /// Höhe, die der angezeigte Text bei der Breite des Blatts braucht (samt Rand) – mit derselben Ansicht gemessen wie die Anzeige.
    private func noetigeHoehe(fuer text: String) -> Double {
        let anzeige = NotizInhalt(text: text, font: schrift, farbe: textFarbe, toggle: { _ in })
            .padding(istZettel ? 11 : 9)
            .frame(width: n.breite)
            .fixedSize(horizontal: false, vertical: true)
        return Double(NSHostingView(rootView: anzeige).fittingSize.height)
    }
}

// MARK: - Ablegeziel (Drag & Drop von Dateien)

struct AblegeZiel: DropDelegate {
    let app: AppModell
    let nachLeinwand: (CGPoint) -> CGPoint

    init(app: AppModell, nachLeinwand: @escaping (CGPoint) -> CGPoint) {
        self.app = app
        self.nachLeinwand = nachLeinwand
    }

    func validateDrop(info: DropInfo) -> Bool {
        app.praesentation == nil && !app.kanbanAktiv && info.hasItemsConforming(to: [UTType.fileURL, UTType.url, UTType.plainText])
    }

    func performDrop(info: DropInfo) -> Bool {
        // Dateien/Ordner und Web-Links getrennt sammeln – ein Datei-Objekt meldet
        // beide Typen, deshalb wandern Nicht-Datei-URLs in die Weblink-Liste.
        let dateiAnbieter = info.itemProviders(for: [UTType.fileURL])
        let urlAnbieter = info.itemProviders(for: [UTType.url])
        let textAnbieter = info.itemProviders(for: [UTType.plainText])
        guard !dateiAnbieter.isEmpty || !urlAnbieter.isEmpty || !textAnbieter.isEmpty else { return false }
        let basis = nachLeinwand(info.location)
        // Mail aus Apple Mail: Adresse und Betreff stehen in der Zieh-Ablage; die mitgebotene .eml und der Text bleiben außen vor.
        if app.legeMailsAb(NSPasteboard(name: .drag), an: basis) { return true }

        let dateien = URLSammler()
        let links = URLSammler()
        let texte = TextSammler()
        let gruppe = DispatchGroup()
        for p in dateiAnbieter {
            gruppe.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { dateien.fuege(url) }
                gruppe.leave()
            }
        }
        for p in urlAnbieter {
            gruppe.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url, !url.isFileURL { links.fuege(url) }
                gruppe.leave()
            }
        }
        for p in textAnbieter {
            gruppe.enter()
            _ = p.loadObject(ofClass: NSString.self) { s, _ in
                if let s = s as? String { texte.fuege(s) }
                gruppe.leave()
            }
        }
        gruppe.notify(queue: .main) {
            let urls = dateien.alle
            if !urls.isEmpty {
                let punkte = urls.enumerated().map { (i, _) in
                    CGPoint(x: basis.x + Double(i) * 26, y: basis.y + Double(i) * 26)
                }
                app.importiere(urls, an: punkte)
            }
            for (i, link) in links.alle.enumerated() {
                app.legeWeblinkAb(link.absoluteString,
                                  an: CGPoint(x: basis.x + Double(urls.count + i) * 26,
                                              y: basis.y + Double(urls.count + i) * 26))
            }
            // Reinen Text nur als Notiz ablegen, wenn keine Datei/kein Link dabei war
            // (ein gezogener Link liefert zusätzlich seinen Text mit).
            if urls.isEmpty, links.alle.isEmpty {
                let t = texte.alle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { app.erstelleNotizMitText(t, an: basis) }
            }
        }
        return true
    }
}

private final class TextSammler {
    private let sperre = NSLock()
    private var teile: [String] = []
    func fuege(_ s: String) { sperre.lock(); teile.append(s); sperre.unlock() }
    var alle: String { sperre.lock(); defer { sperre.unlock() }; return teile.joined(separator: "\n") }
}

private final class URLSammler {
    private let sperre = NSLock()
    private var liste: [URL] = []
    func fuege(_ u: URL) { sperre.lock(); liste.append(u); sperre.unlock() }
    var alle: [URL] { sperre.lock(); defer { sperre.unlock() }; return liste }
}
