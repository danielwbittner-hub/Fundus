import SwiftUI
import ImageIO

/// Wiederverwendbare Bausteine des Designsystems (Werte: `Design.swift`, Regeln: `Werkzeuge/DESIGN.md`).
/// Neue Ansichten bauen aus diesen Teilen – keine eigenen Hintergründe, Schatten oder Hover-Flächen.

// MARK: - Schatten

/// Zweilagiger weicher Schatten (nah + weit). Presets: `.ruhend` (Karten), `.paneel` (schwebende Leisten),
/// `.angehoben` (Hover), `.sheet`, `.zettel` (Notizzettel). Anwenden mit `.schatten(.paneel)`; im Dunkeln etwas kräftiger.
struct Schatten: Equatable {
    struct Lage: Equatable { var alpha: Double; var radius: CGFloat; var y: CGFloat }
    var nah: Lage
    var weit: Lage

    static let ruhend = Schatten(nah: Lage(alpha: 0.06, radius: 2, y: 1), weit: Lage(alpha: 0.08, radius: 8, y: 3))
    static let paneel = Schatten(nah: Lage(alpha: 0.08, radius: 2, y: 1), weit: Lage(alpha: 0.18, radius: 24, y: 8))
    static let angehoben = Schatten(nah: Lage(alpha: 0.10, radius: 3, y: 1), weit: Lage(alpha: 0.20, radius: 18, y: 8))
    static let sheet = Schatten(nah: Lage(alpha: 0.12, radius: 4, y: 1), weit: Lage(alpha: 0.28, radius: 40, y: 16))
    /// Notizzettel: wie ein aufliegendes Blatt – nah und kurz, dazu ein weicher Wurf nach unten.
    static let zettel = Schatten(nah: Lage(alpha: 0.10, radius: 2, y: 1), weit: Lage(alpha: 0.14, radius: 10, y: 5))
}

private struct SchattenStil: ViewModifier {
    let schatten: Schatten
    @Environment(\.colorScheme) private var schema

    func body(content: Content) -> some View {
        let f = schema == .dark ? 1.8 : 1.0
        if Design.schlicht {   // Ebenen nur über Linien
            content
        } else {
            content
                .shadow(color: .black.opacity(min(1, schatten.nah.alpha * f)), radius: schatten.nah.radius, y: schatten.nah.y)
                .shadow(color: .black.opacity(min(1, schatten.weit.alpha * f)), radius: schatten.weit.radius, y: schatten.weit.y)
        }
    }
}

// MARK: - Bewegung

private struct BewegungStil<W: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduziert
    let art: Animation
    let wert: W

    func body(content: Content) -> some View { content.animation(reduziert ? nil : art, value: wert) }
}

extension View {
    /// Schatten aus den Presets von `Schatten`.
    func schatten(_ s: Schatten = .paneel) -> some View { modifier(SchattenStil(schatten: s)) }

    /// Hover-Kurve (easeOut 140 ms) für Änderungen von `value`; entfällt bei „Bewegung reduzieren“.
    func hoverAnimation<W: Equatable>(value: W) -> some View { modifier(BewegungStil(art: Design.bewegung.hover, wert: value)) }

    /// Feder (response 0.35, damping 0.8) für Ablegen und Auswahl; entfällt bei „Bewegung reduzieren“.
    func federAnimation<W: Equatable>(value: W) -> some View { modifier(BewegungStil(art: Design.bewegung.feder, wert: value)) }

    /// Leichtes Anheben (Skalierung ≤ 1.01 und kräftigerer Schatten) – reine Darstellung; den Hover-Zustand hält die Ansicht selbst.
    func angehoben(_ an: Bool, skala: CGFloat = 1.01) -> some View {
        scaleEffect(an ? skala : 1)
            .schatten(an ? .angehoben : .ruhend)
            .hoverAnimation(value: an)
    }

    /// Weicher Rand statt hartem Schnitt an den Enden eines scrollenden Bereichs (Verlauf über `breite`): zeigt, dass dahinter
    /// mehr liegt. `anfang: false` blendet nur das Ende aus. Der Inhalt braucht ein Polster in gleicher Breite, damit er in Ruhe
    /// außerhalb der Verläufe steht und erst beim Scrollen am Rand ausblendet.
    func kantenAusblendung(_ achse: Axis, anfang: Bool = true, breite: CGFloat = Design.abstand.l) -> some View {
        let (von, bis): (UnitPoint, UnitPoint) = achse == .vertical ? (.top, .bottom) : (.leading, .trailing)
        func rand(_ a: Color, _ b: Color) -> some View {
            LinearGradient(colors: [a, b], startPoint: von, endPoint: bis)
                .frame(width: achse == .horizontal ? breite : nil, height: achse == .vertical ? breite : nil)
        }
        return mask {
            (achse == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))) {
                if anfang { rand(.clear, .black) }
                Color.black
                rand(.black, .clear)
            }
        }
    }
}

// MARK: - Paneel

/// Liquid Glass gibt es ab macOS 26. Das Startargument `-FundusOhneGlas YES` (nur Debug) erzwingt den Material-Fallback,
/// damit sich beide Pfade fotografieren lassen.
enum Glas {
    static let aktiv: Bool = {
        #if DEBUG
        if Entwicklung.ohneGlas { return false }
        #endif
        if #available(macOS 26.0, *) { return true }
        return false
    }()
}

private struct PaneelStil<Form: InsettableShape>: ViewModifier {
    let form: Form
    let material: Material
    let dicht: Bool
    let schatten: Schatten

    /// Deckkraft des Leinwand-Tints: leichte Paneele (Symbole) 0,66, dichte (Text, Felder) 0,92 – darunter scheinen Karten als
    /// Geisterbild durch die Kopfleiste.
    static func tint(dicht: Bool) -> Double { dicht ? 0.92 : 0.66 }

    @ViewBuilder func body(content: Content) -> some View {
        if Design.schlicht {   // deckend mit feiner Linie, kein Glas
            content
                .background(Design.erhoeht, in: form)
                .overlay(form.strokeBorder(Design.kontur, lineWidth: 1))
        } else if #available(macOS 26.0, *), Glas.aktiv {
            // Glas bleibt auf hellen Karten im Dunkeln durchsichtig – der Tint in Leinwandfarbe hält die Schrift lesbar, bei viel
            // Text und Bedienelementen (`dicht`) deckt er so stark, dass Karten dahinter nicht mehr durchscheinen.
            content.glassEffect(.regular.tint(Design.leinwand.opacity(Self.tint(dicht: dicht))), in: form).schatten(.ruhend)
        } else {
            // Material-Pfad (macOS 14/15): dieselbe Tönung in Leinwandfarbe VOR dem Material (der Hintergrund weiter hinten
            // steht zuerst) – sonst wirken die Paneele kühl blaugrau auf dem warmen Grund.
            content
                .background(Design.leinwand.opacity(Self.tint(dicht: dicht)), in: form)
                .background(dicht ? .regularMaterial : material, in: form)
                .overlay(form.strokeBorder(Design.kontur, lineWidth: 1))
                .schatten(schatten)
        }
    }
}

extension View {
    /// Schwebendes Paneel (Leisten, Dock, Mini-Karte): Material (ab macOS 26 Liquid Glass), 1-pt-Innenkontur und
    /// zweilagiger Schatten. Inhalt mit semantischen Farben (`Design.text.…`) – nie `.white`. Kein Paneel pro Karte
    /// (Leistung): Karten halten ihren Hover als lokalen `@State` (`.angehoben(…)`) und tragen eine flache `Design.flaeche`.
    /// Paneele mit Text oder Feldern (Reiter, Suche, Pillen, Seitenleiste, Inspektor, Schnellsuche, Toast) setzen `dicht: true` –
    /// dichteres Material bzw. deckenderes Glas, damit nichts von den Karten dahinter die Schrift stört. Reine Symbolpaneele
    /// (Dock, Mini-Karte) bleiben leichter.
    func paneel(radius: CGFloat = Design.radius.karte, material: Material = .ultraThinMaterial, dicht: Bool = false,
                schatten: Schatten = .paneel) -> some View {
        modifier(PaneelStil(form: RoundedRectangle(cornerRadius: radius, style: .continuous), material: material, dicht: dicht, schatten: schatten))
    }

    /// Wie `paneel(radius:)`, aber mit eigener Form (z. B. `Kapsel()`).
    func paneel<Form: InsettableShape>(in form: Form, material: Material = .ultraThinMaterial, dicht: Bool = false,
                                       schatten: Schatten = .paneel) -> some View {
        modifier(PaneelStil(form: form, material: material, dicht: dicht, schatten: schatten))
    }
}

// MARK: - IconKnopf

/// Zustand eines Icon-Knopfs (die Darstellung ist davon allein abhängig – so lässt sie sich im Katalog zeigen).
/// `.aktiv` = hervorgehoben (Akzent-Tint, z. B. Filter an); `.modus` = ein Modus läuft (Akzent-Füllung, weißes Symbol – z. B. „Verbinden“).
enum KnopfZustand { case ruhend, hover, gedrueckt, aktiv, modus, deaktiviert }

enum KnopfGroesse {
    case klein, normal, gross
    var kante: CGFloat { self == .klein ? 24 : (self == .normal ? 28 : 34) }
    var symbol: CGFloat { self == .klein ? 12 : (self == .normal ? 14 : 17) }
}

/// Reine Darstellung eines Icon-Knopfs. `IconKnopf` (mit Aktion, Tooltip, VoiceOver) baut darauf auf.
struct IconKnopfDarstellung: View {
    let symbol: String
    var groesse: KnopfGroesse = .normal
    var zustand: KnopfZustand = .ruhend

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: groesse.symbol, weight: .medium))
            .foregroundStyle(vorder)
            .frame(width: groesse.kante, height: groesse.kante)
            .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(flaeche))
            .contentShape(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))   // Tastaturfokus: Ring folgt der Rundung, nicht dem Rechteck
            .opacity(zustand == .deaktiviert ? 0.45 : 1)
            .scaleEffect(zustand == .gedrueckt ? 0.94 : 1)
    }

    private var vorder: Color {
        switch zustand {
        case .modus: return Design.text.aufFuellung
        case .aktiv: return Design.akzent
        case .ruhend, .deaktiviert: return Design.text.sekundaer
        case .hover, .gedrueckt: return Design.text.primaer
        }
    }

    private var flaeche: Color {
        switch zustand {
        case .ruhend, .deaktiviert: return .clear
        case .hover: return Design.hoverFlaeche
        case .gedrueckt: return Design.druckFlaeche
        case .aktiv: return Design.akzentTint
        case .modus: return Design.akzentFuellung
        }
    }
}

private struct IconKnopfStil: ButtonStyle {
    let symbol: String
    let groesse: KnopfGroesse
    let aktiv: Bool
    let modus: Bool

    func makeBody(configuration: Configuration) -> some View {
        Huelle(symbol: symbol, groesse: groesse, aktiv: aktiv, modus: modus, gedrueckt: configuration.isPressed)
    }

    private struct Huelle: View {
        let symbol: String
        let groesse: KnopfGroesse
        let aktiv: Bool
        let modus: Bool
        let gedrueckt: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var aktivierbar

        private var zustand: KnopfZustand {
            if !aktivierbar { return .deaktiviert }
            if gedrueckt { return .gedrueckt }
            if modus { return .modus }
            if aktiv { return .aktiv }
            return hover ? .hover : .ruhend
        }

        var body: some View {
            IconKnopfDarstellung(symbol: symbol, groesse: groesse, zustand: zustand)
                .onHover { hover = $0 }
                .hoverAnimation(value: zustand)
        }
    }
}

/// Symbol-Knopf (28 × 28): Hover-Fläche, aktiver Zustand (Akzent-Tint), Tooltip mit Kürzel, VoiceOver-Name.
/// `IconKnopf(symbol: "arrow.uturn.backward", titel: "Widerrufen", kuerzel: "⌘Z") { app.rueckgaengig() }`
/// `aktiv: true` hebt einen Schalter hervor (Tint); `modus: true` zeigt einen laufenden Modus deutlich (Akzent-Füllung, z. B.
/// „Verbinden“). Abschalten (Widerrufen ohne Verlauf) mit `.disabled(…)` – `aktiv` heißt NICHT „aktiviert“.
struct IconKnopf: View {
    let symbol: String
    let titel: String
    var kuerzel: String = ""
    var groesse: KnopfGroesse = .normal
    var aktiv: Bool = false
    var modus: Bool = false
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) { EmptyView() }
            .buttonStyle(IconKnopfStil(symbol: symbol, groesse: groesse, aktiv: aktiv, modus: modus))
            .help(kuerzel.isEmpty ? titel : "\(titel)  (\(kuerzel))")
            .accessibilityLabel(titel)
            .accessibilityAddTraits(aktiv || modus ? .isSelected : [])
    }
}

/// Symbol-Knopf, der ein Menü öffnet (Mehr-Menü): gleiche Darstellung wie `IconKnopf` (Hover-Fläche, Tooltip, VoiceOver).
struct MenueKnopf<Inhalt: View>: View {
    let symbol: String
    let titel: String
    var groesse: KnopfGroesse = .normal
    @ViewBuilder let inhalt: () -> Inhalt
    @State private var hover = false

    var body: some View {
        Menu(content: inhalt) {
            IconKnopfDarstellung(symbol: symbol, groesse: groesse, zustand: hover ? .hover : .ruhend)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .help(titel)
        .accessibilityLabel(titel)
    }
}

// MARK: - Chip

/// Kleine Kapsel für Tags, Zähler und Badges.
/// `Chip("entwurf")` · `Chip.zaehler(12, stil: .akzent)` · `Chip("Defekt", symbol: "exclamationmark.triangle.fill", stil: .warnung)`
struct Chip: View {
    enum Stil { case neutral, akzent, ok, warnung, fehler, farbe(Color) }
    enum Groesse { case klein, normal }

    let text: String
    var symbol: String? = nil
    var stil: Stil = .neutral
    var groesse: Groesse = .normal
    var ziffern = false

    init(_ text: String, symbol: String? = nil, stil: Stil = .neutral, groesse: Groesse = .normal) {
        self.text = text; self.symbol = symbol; self.stil = stil; self.groesse = groesse
    }

    /// Zähler: gleich breite Ziffern, damit sich die Kapsel beim Hochzählen nicht verformt.
    static func zaehler(_ n: Int, stil: Stil = .neutral, groesse: Groesse = .normal) -> Chip {
        var c = Chip(String(n), stil: stil, groesse: groesse)
        c.ziffern = true
        return c
    }

    private var schrift: Font {
        let f = groesse == .klein ? Design.schrift.mikro : Design.schrift.klein
        return (ziffern ? f.monospacedDigit() : f).weight(.medium)
    }
    private var vorder: Color {
        switch stil {
        case .neutral: return Design.text.sekundaer
        case .akzent: return Design.akzent
        case .ok: return Design.status.ok
        case .warnung: return Design.status.warnung
        case .fehler: return Design.status.fehler
        case .farbe: return Design.text.primaer
        }
    }
    private var grund: Color {
        switch stil {
        case .neutral: return Design.hoverFlaeche
        case .akzent: return Design.akzentTint
        case .ok: return Design.status.ok.opacity(0.12)
        case .warnung: return Design.status.warnung.opacity(0.12)
        case .fehler: return Design.status.fehler.opacity(0.12)
        case .farbe(let c): return c.opacity(0.20)
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).font(.system(size: groesse == .klein ? 8.5 : 9.5, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(schrift)
        .foregroundStyle(vorder)
        .padding(.horizontal, groesse == .klein ? 6 : 8)
        .padding(.vertical, groesse == .klein ? 1.5 : 2.5)
        .background(Kapsel().fill(grund))
    }
}

// MARK: - TypBadge

extension Kategorie {
    /// Kurzname für Badges und Listen, wenn es keine Dateiendung gibt.
    var kurzname: String {
        switch self {
        case .pdf: return "PDF"
        case .bild: return "Bild"
        case .vektor: return "Vektor"
        case .indesign: return "INDD"
        case .idml: return "IDML"
        case .text: return "Text"
        case .office: return "Office"
        case .sonstiges: return "Datei"
        case .ordnerExtern: return "Ordner"
        case .weblink: return "Link"
        case .kanban: return "Board"
        }
    }
}

/// Dateityp-Badge: SF-Symbol der Kategorie + Dateiendung (sonst Kurzname) in einer kleinen Kapsel.
/// `.vorschau` liegt halbtransparent auf dem Vorschaubild (bewusst unabhängig vom Erscheinungsbild: dunkler Grund,
/// weiße Schrift – so ist es auf hellen und dunklen Bildern lesbar); `.flaeche` ist die neutrale Variante für Listen.
/// Die Karte reserviert den Slot oben links für weitere Statussymbole (z. B. „neuere Version vorhanden“).
struct TypBadge: View {
    enum Auf { case vorschau, flaeche }

    let kategorie: Kategorie
    var endung: String = ""
    var auf: Auf = .vorschau

    private var kurztext: String {
        let e = endung.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).uppercased()
        return e.isEmpty || e.count > 5 ? kategorie.kurzname : e
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: kategorie.symbol).font(.system(size: 9, weight: .semibold))
            Text(kurztext).lineLimit(1)
        }
        .font(Design.schrift.mikro.weight(.semibold))
        .foregroundStyle(auf == .vorschau ? Color.white : Design.text.sekundaer)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Kapsel().fill(auf == .vorschau ? Color.black.opacity(0.75) : Design.hoverFlaeche))   // dicht genug, dass der Titel des Vorschaubilds nicht durchscheint
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Dateityp \(kurztext)")
    }
}

// MARK: - Vorschau-Matte

/// Welcher Grund hinter einer Karten-Vorschau liegt: deckende Vorschauen (Dokumentseiten, Fotos) auf `Design.vorschauGrundDeckend`,
/// Vorschauen mit durchsichtigen Stellen (Logos) auf `Design.vorschauGrund` – im Dunkeln bleibt so die Matte ruhig und dunkle
/// Logos trotzdem lesbar. Entschieden wird an den Bildpunkten, nicht am Format: QuickLook liefert fast immer RGBA, auch für
/// undurchsichtige Seiten. Die Probe läuft im Hintergrund und wird je Datei (samt Änderungsdatum) gemerkt; bis sie da ist, gilt
/// „deckend“ – der Export (`ImageRenderer` startet keine Aufgaben) zeichnet ohnehin hell, wo beide Töne gleich sind.
enum VorschauMatte {
    private static let gemerkt = NSCache<NSString, NSNumber>()

    static func hatTransparenz(_ url: URL) async -> Bool {
        let datum = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let schluessel = "\(url.lastPathComponent)#\(datum)" as NSString
        if let b = gemerkt.object(forKey: schluessel) { return b.boolValue }
        let ergebnis = await Task.detached(priority: .utility) { probe(url) }.value
        gemerkt.setObject(NSNumber(value: ergebnis), forKey: schluessel)
        return ergebnis
    }

    nonisolated static func probe(_ url: URL) -> Bool {
        guard let quelle = CGImageSourceCreateWithURL(url as CFURL, nil),
              let bild = CGImageSourceCreateThumbnailAtIndex(quelle, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                         kCGImageSourceThumbnailMaxPixelSize: 32] as CFDictionary)
        else { return false }
        return hatTransparenz(bild)
    }

    /// Mehr als 1 % der Punkte einer 32×32-Probe sind nicht (ganz) deckend.
    nonisolated static func hatTransparenz(_ bild: CGImage) -> Bool {
        let n = 32
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(bild, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let daten = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        let durchsichtig = (0..<(n * n)).reduce(0) { $0 + (daten[$1 * 4 + 3] < 250 ? 1 : 0) }
        return durchsichtig * 100 > n * n
    }
}

// MARK: - Trenner

/// Feine Trennlinie (1 Gerätepixel). Senkrecht braucht eine Länge: `Trenner(.vertical, laenge: 16)`.
struct Trenner: View {
    let achse: Axis
    let laenge: CGFloat?
    @Environment(\.displayScale) private var skala

    init(_ achse: Axis = .horizontal, laenge: CGFloat? = nil) { self.achse = achse; self.laenge = laenge }

    var body: some View {
        Rectangle().fill(Design.kontur)
            .frame(width: achse == .vertical ? 1 / skala : laenge, height: achse == .horizontal ? 1 / skala : laenge)
            .accessibilityHidden(true)
    }
}

// MARK: - Reiter

/// Eine Reiter-Kapsel: aktiv = Akzent-Tint, Hover = feine Fläche. Der Inhalt misst sich selbst (kein Textüberlauf);
/// lange Namen kürzt der Aufrufer (`.lineLimit(1)` + `.frame(maxWidth:)`, siehe `SegmentReiter`).
struct ReiterKapsel<Inhalt: View>: View {
    let aktiv: Bool
    var raum: Namespace.ID? = nil
    let aktion: () -> Void
    @ViewBuilder let inhalt: () -> Inhalt
    @State private var hover = false

    var body: some View {
        Button(action: aktion) {
            inhalt()
                .font(Design.schrift.text.weight(.medium))   // gleiche Stärke: die Breite springt beim Wechsel nicht
                .foregroundStyle(aktiv ? Design.text.primaer : Design.text.sekundaer)
                .padding(.horizontal, Design.abstand.m).padding(.vertical, 6)
                .background { grund }
                .contentShape(Kapsel())
                .contentShape(.focusEffect, Kapsel())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .accessibilityAddTraits(aktiv ? .isSelected : [])
    }

    @ViewBuilder private var grund: some View {
        if aktiv, Design.schlicht {   // wie die Navigation der Website: nur eine Linie unter dem Wort
            Rectangle().fill(Design.akzent).frame(height: 1.5).frame(maxHeight: .infinity, alignment: .bottom).padding(.horizontal, Design.abstand.m)
        } else if aktiv {
            if let raum { Kapsel().fill(Design.akzentTint).matchedGeometryEffect(id: "aktiverReiter", in: raum) }
            else { Kapsel().fill(Design.akzentTint) }
        } else if hover {
            Kapsel().fill(Design.hoverFlaeche)
        }
    }
}

/// Segmentierte Reiter (Leinwand-Reiter): der aktive ist mit Akzent-Tint gefüllt und gleitet beim Wechsel mit Feder.
/// Jeder Reiter misst sich am Titel, Namen über `maxBreite` werden hinten gekürzt.
/// `SegmentReiter(app.boards.map { .init(id: $0.id, titel: $0.name) }, auswahl: $gewaehlt)`
struct SegmentReiter<ID: Hashable>: View {
    struct Eintrag: Identifiable {
        let id: ID
        var titel: String
        var symbol: String? = nil
    }

    let eintraege: [Eintrag]
    @Binding var auswahl: ID
    var maxBreite: CGFloat = 160
    /// Gleiche Mindestbreite aller Segmente: Schalter mit gleich vielen Segmenten messen dann gleich viel (Einstellungen).
    var minBreite: CGFloat = 0
    @Namespace private var raum
    @Environment(\.accessibilityReduceMotion) private var reduziert

    init(_ eintraege: [Eintrag], auswahl: Binding<ID>, maxBreite: CGFloat = 160, minBreite: CGFloat = 0) {
        self.eintraege = eintraege; self._auswahl = auswahl; self.maxBreite = maxBreite; self.minBreite = minBreite
    }

    var body: some View {
        HStack(spacing: Design.abstand.xs) {
            ForEach(eintraege) { e in
                ReiterKapsel(aktiv: e.id == auswahl, raum: raum, aktion: {
                    withAnimation(reduziert ? nil : Design.bewegung.feder) { auswahl = e.id }
                }) {
                    HStack(spacing: 5) {
                        if let s = e.symbol { Image(systemName: s).font(.system(size: 11, weight: .medium)) }
                        Text(e.titel).lineLimit(1).truncationMode(.tail)
                    }
                    .frame(minWidth: minBreite, maxWidth: maxBreite)
                    .fixedSize(horizontal: true, vertical: false)   // Kapsel misst sich am Text, begrenzt auf maxBreite
                }
            }
        }
    }
}

// MARK: - Leerzustand

/// Freundlicher Leerzustand: eine kleine Komposition aus SF-Symbolen, Titel und Hinweis. Ein Symbol steht allein, zwei oder drei
/// fächern sich als Kacheln auf (das vorderste in Akzent, die hinteren als Deko). `.gross` für flächige Leere (Leinwand, Suche),
/// `.kompakt` für Popover, Seitenleiste und Listen. Der Aufrufer steuert Ein- und Ausblenden (`.transition(.opacity)`).
/// `LeerZustand(symbole: ["photo", "arrow.down.doc", "link"], titel: "Diese Leinwand ist noch leer", hinweis: "…")`
struct LeerZustand: View {
    enum Groesse { case kompakt, gross }

    let symbole: [String]
    let titel: String
    var hinweis: String? = nil
    var groesse: Groesse = .gross
    /// Farbe des vorderen Symbols (Standard: Akzent bei `.gross`, sonst sekundär) – z. B. `status.ok` für „alles in Ordnung“.
    var ton: Color? = nil

    private var gross: Bool { groesse == .gross }
    private var anzahl: Int { min(max(symbole.count, 1), 3) }
    /// Die vordere Kachel: bei drei Symbolen die mittlere, sonst die letzte.
    private var vorn: Int { anzahl == 3 ? 1 : anzahl - 1 }

    var body: some View {
        VStack(spacing: gross ? Design.abstand.l : Design.abstand.s) {
            komposition
            VStack(spacing: Design.abstand.xs) {
                Text(titel)
                    .font(gross ? Design.schrift.titel : Design.schrift.text.weight(.medium))
                    .foregroundStyle(Design.text.primaer)
                if let hinweis {
                    Text(hinweis)
                        .font(gross ? Design.schrift.text : Design.schrift.klein)
                        .foregroundStyle(Design.text.sekundaer)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: gross ? 340 : 240)
        }
        .accessibilityElement(children: .combine)
    }

    /// Winkel und Versatz der Kacheln je Anzahl (von links nach rechts).
    private var lage: [(winkel: Double, x: CGFloat, y: CGFloat)] {
        let a: CGFloat = gross ? 1 : 0.6
        switch anzahl {
        case 3: return [(-9, -42 * a, 5 * a), (0, 0, 0), (9, 42 * a, 5 * a)]   // weit genug außen: die Symbole der Seitenkacheln bleiben frei
        case 2: return [(-7, -14 * a, 3 * a), (5, 14 * a, 0)]
        default: return [(0, 0, 0)]
        }
    }

    private var komposition: some View {
        let kante: CGFloat = gross ? 56 : 36
        let reihenfolge = (0..<anzahl).filter { $0 != vorn } + [vorn]   // die vordere zuletzt zeichnen
        return ZStack {
            ForEach(reihenfolge, id: \.self) { i in
                kachel(symbole[i], kante: kante, vordere: i == vorn)
                    .rotationEffect(.degrees(lage[i].winkel))
                    .offset(x: lage[i].x, y: lage[i].y)
            }
        }
        .frame(height: kante * 1.15)
    }

    private func kachel(_ symbol: String, kante: CGFloat, vordere: Bool) -> some View {
        let form = RoundedRectangle(cornerRadius: gross ? Design.radius.karte : Design.radius.control, style: .continuous)
        return Image(systemName: symbol)
            .font(.system(size: kante * 0.42, weight: .medium))
            .foregroundStyle(vordere ? (ton ?? (gross ? Design.akzent : Design.text.sekundaer)) : Design.text.tertiaer)
            .frame(width: kante, height: kante * 1.15)
            .background(form.fill(Design.flaeche))
            .overlay(form.strokeBorder(Design.kontur))
            .schatten(.ruhend)
    }
}
