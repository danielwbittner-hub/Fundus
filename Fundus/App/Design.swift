import SwiftUI
import AppKit

/// Designsystem von FUNDUS 1.3: ruhige Arbeitsfläche, ein Akzent, Ebenen statt Rahmen.
///
/// Jede Farbe hier ist **dynamisch** (Hell/Dunkel getrennt kalibriert) und folgt dem Erscheinungsbild des
/// Fensters bzw. `.environment(\.colorScheme, …)` – es gibt keine `dunkel:`-Flags mehr. Die Kontrastwerte
/// (Text ≥ 4.5:1, Symbole ≥ 3:1) prüft der Selbsttest `Design: Kontrast` gegen die echten Werte.
/// Referenz mit Beispielen und Regeln: `Werkzeuge/DESIGN.md`; Bausteine: `Fundus/UI/Komponenten.swift`.
///
/// Namensräume (klein geschrieben, damit sie wie Werte gelesen werden): `Design.text`, `.status`, `.schrift`,
/// `.radius`, `.abstand`, `.bewegung`. Die alten Namen (`neonCyan`, `papier`, `tinte`, `serife` …) gibt es nicht mehr.
enum Design {
    // MARK: Flächenebenen

    /// Grund der Leinwand: warmes Papier (hell) bzw. Anthrazit (dunkel), flächig ohne Verlauf.
    static let leinwand = Color(nsColor: leinwandNS)
    /// Dieselbe Farbe für AppKit (Fensterhintergrund): ein echter dynamischer `NSColor`, kein Schnappschuss wie `NSColor(Color)`.
    static let leinwandNS = NSColor.dynamisch(hell: 0xF6F5F2, dunkel: 0x161618)
    /// Karten, Sheets, Eingabeflächen.
    static let flaeche = Color.dynamisch(hell: 0xFFFFFF, dunkel: 0x1E1E21)
    /// Was über einer Fläche liegt (Popover, Menüs, Hover-Karten).
    static let erhoeht = Color.dynamisch(hell: 0xFFFFFF, dunkel: 0x26262A)
    /// Hover-Fläche (Icon-Knöpfe, Zeilen, Reiter) – ein Hauch Text-Farbe über dem Grund.
    static let hoverFlaeche = Color.dynamisch(hell: 0x1B1A18, dunkel: 0xF1F0ED, alphaHell: 0.06, alphaDunkel: 0.08)
    /// Gedrückte Fläche (etwas kräftiger als Hover).
    static let druckFlaeche = Color.dynamisch(hell: 0x1B1A18, dunkel: 0xF1F0ED, alphaHell: 0.10, alphaDunkel: 0.13)
    /// Feine Innenkontur (1 pt) und Trennlinie: schwarz 8 % (hell) / weiß 10 % (dunkel).
    static let kontur = Color.dynamisch(hell: 0x000000, dunkel: 0xFFFFFF, alphaHell: 0.08, alphaDunkel: 0.10)
    /// Verbindungslinien, ihr Startpunkt und die Pfeilspitze (≥ 3:1 zur Leinwand): im Hellen dunkle Tinte, im Dunkeln das
    /// Nebentext-Grau – je mit 55 %. Ein eigenes Paar, weil dieselbe Deckkraft auf Hell nur 2.3:1 ergibt.
    static let linie = Color.dynamisch(hell: 0x1B1A18, dunkel: 0xA8A6A1, alphaHell: 0.55, alphaDunkel: 0.55)
    /// Rasterpunkte/-linien der Leinwand (sehr dezent).
    static let raster = Color.dynamisch(hell: 0x1B1A18, dunkel: 0xFFFFFF, alphaHell: 0.10, alphaDunkel: 0.06)
    /// Grund hinter Vorschauen mit durchsichtigen Stellen (Logos, Symbole): im Dunkeln ein mittleres Grau, damit dunkle Logos
    /// lesbar bleiben (Zettel-Tinte ≥ 4.5:1, Selbsttest). Im Hellen ein Hauch dunkler als die Leinwand, damit die Karte sich abhebt.
    static let vorschauGrund = Color.dynamisch(hell: 0xECEBE5, dunkel: 0xA8A7A3)
    /// Grund hinter deckenden Vorschauen (Dokumentseiten, Fotos – die meisten): im Dunkeln nur eine Stufe über der Kartenfläche
    /// (≈ 1.2:1), damit die Matte nicht die lauteste Fläche des Dunkelmodus ist und die helle Seite trotzdem klar absticht.
    /// Welche der beiden gilt, entscheidet `VorschauMatte` am Bild.
    static let vorschauGrundDeckend = Color.dynamisch(hell: 0xECEBE5, dunkel: 0x303035)
    /// Abdunkelung hinter modalen Überlagerungen (Schnellsuche): im Hellen sanft, im Dunkeln kräftiger.
    static let scrim = Color.dynamisch(hell: 0x1B1A18, dunkel: 0x000000, alphaHell: 0.20, alphaDunkel: 0.45)

    // MARK: Text

    enum text {
        /// Standardtext und Titel.
        static let primaer = Color.dynamisch(hell: 0x1B1A18, dunkel: 0xF1F0ED)
        /// Nebentext, Metadaten, Symbole im Ruhezustand (≥ 4.5:1).
        static let sekundaer = Color.dynamisch(hell: 0x5E5C57, dunkel: 0xA8A6A1)
        /// Platzhalter, Deko-Symbole, Deaktiviertes (≥ 3:1) – nie für Fließtext.
        static let tertiaer = Color.dynamisch(hell: 0x8A8882, dunkel: 0x7C7A75)
        /// Schrift auf Akzent- und Status-Füllungen (`akzentFuellung`, `status.…Fuellung`).
        static let aufFuellung = Color.white
    }

    // MARK: Akzent (ein Primärakzent: Auswahl, Fokus, primäre Aktion)

    private static let akzentHell: UInt32 = 0x5156E0
    private static let akzentDunkel: UInt32 = 0x8F92FF

    /// Akzent für Text, Symbole, Auswahlringe und Linien (≥ 4.5:1 auf Leinwand und Fläche).
    static let akzent = Color.dynamisch(hell: akzentHell, dunkel: akzentDunkel)
    /// Füllung unter weißer Schrift (primärer Knopf, aktiver Schalter) – in beiden Modi ≥ 4.5:1 zu Weiß.
    static let akzentFuellung = Color.dynamisch(hell: akzentHell, dunkel: 0x5A5EE6)
    /// Getönter Grund für Aktives (ausgewählter Reiter, Chip): Akzent mit wenig Deckkraft.
    static let akzentTint = Color.dynamisch(hell: akzentHell, dunkel: akzentDunkel, alphaHell: 0.09, alphaDunkel: 0.12)
    /// Fokusring von Eingabefeldern und Tastaturfokus (≥ 3:1 zu Leinwand, Fläche und Sheet-Grund).
    static let fokus = Color.dynamisch(hell: akzentHell, dunkel: akzentDunkel, alphaHell: 0.75, alphaDunkel: 0.70)

    /// Marken-Verlauf (Cyan → Violett → Fuchsia): **nur** Logo, Onboarding und dünne Indikatoren –
    /// nie flächig und nie auf Standard-Knöpfen.
    static var marke: LinearGradient {
        LinearGradient(colors: [Color(red: 0.18, green: 0.90, blue: 0.94), Color(red: 0.54, green: 0.42, blue: 1.0),
                                Color(red: 0.88, green: 0.29, blue: 0.94)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: Status (gedeckt; als Text/Symbol ≥ 4.5:1, mit Tint ebenfalls)

    enum status {
        static let ok = Color.dynamisch(hell: 0x26704B, dunkel: 0x62C597)
        static let warnung = Color.dynamisch(hell: 0x824B00, dunkel: 0xE6A94C)   // Hell dunkel genug für den Chip auf dem Material-Fallback (Paneelgrund ≥ #E4E4E2)
        static let fehler = Color.dynamisch(hell: 0xB0302A, dunkel: 0xF28279)
    }

    // MARK: Objektfarben (Mappen, Bereiche, Zettel, Markierungen)

    /// Sechs gedämpfte, aufeinander abgestimmte Töne (≥ 3:1 zur Leinwand). **Die Reihenfolge ist gespeichert**
    /// (Index 0–4 stammen aus der alten Palette: Violett, Cyan→Petrol, Grün, Bernstein, Fuchsia→Rose) – neue Töne nur hinten anhängen.
    private static let objektPaare: [(hell: UInt32, dunkel: UInt32)] = [
        (0x6B5CD9, 0xA094F7),   // 0 Violett
        (0x0E8793, 0x50C4CE),   // 1 Petrol
        (0x3F8F52, 0x7ECB92),   // 2 Grün
        (0xB87510, 0xE9B24E),   // 3 Bernstein
        (0xC4476F, 0xF28FAE),   // 4 Rose
        (0x3A74D4, 0x7FAEF4),   // 5 Blau
    ]
    static let objektFarben: [Color] = objektPaare.map { .dynamisch(hell: $0.hell, dunkel: $0.dunkel) }
    /// Namen für Tooltips/VoiceOver der Farbwähler (gleiche Reihenfolge wie `objektFarben`).
    static let objektNamen = ["Violett", "Petrol", "Grün", "Bernstein", "Rose", "Blau"]

    static func objektFarbe(_ i: Int) -> Color {
        let n = objektFarben.count
        return objektFarben[((i % n) + n) % n]
    }

    /// Farbe eines Objekts: eigener Hex-Wert hat Vorrang vor der Palette. Ein gespeicherter Hex-Wert, der eine Palettenfarbe
    /// meint (Hell-/Dunkel-Variante oder die alte Neon-Palette – der Farbwähler speichert Hex statt Index), wird auf den
    /// dynamischen Palettenton abgebildet; das Datenformat bleibt unverändert.
    static func farbe(index: Int, hex: String?) -> Color {
        guard let h = hex, !h.isEmpty else { return objektFarbe(index) }
        if let i = paletteIndex(h, objektTabelle) { return objektFarbe(i) }
        return Color(hex: h)
    }

    /// Akzentfarbe eines Web-Links: eigener Hex-Wert, sonst Petrol (Index 1 – wie bisher der Cyan-Ton, damit der Farbwähler
    /// im Inspektor bei Standard-Links weiter den Petrol-Kreis markiert).
    static func linkFarbe(hex: String?) -> Color { farbe(index: 1, hex: hex) }

    /// Weiche Pastellvariante einer Farbe – für Zettel-Flächen. Basis ist immer der kräftige Hell-Ton; je Erscheinungsbild
    /// mehr (hell 70 %) oder weniger (dunkel 60 %) Weiß. Dunkle Zettel-Tinte darauf: ≥ 4.5:1 (Selbsttest).
    /// `tiefe` mischt den deckenden Ton mit Zettel-Tinte (0 … 0.3) – für Papierschatten und das Eselsohr. Bewusst als deckende
    /// Farbe statt als Verlauf mit Alpha: Der PDF-Export zeichnet Verläufe mit durchsichtigen Stützstellen schwarz.
    static func pastell(_ c: Color, tiefe: Float = 0) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            var umgebung = EnvironmentValues()
            umgebung.colorScheme = .light
            let r = c.resolve(in: umgebung)
            let weiss: Float = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.60 : 0.70
            func m(_ v: Float, _ tinte: Double) -> CGFloat { CGFloat((v * (1 - weiss) + weiss) * (1 - tiefe) + Float(tinte) * tiefe) }
            return NSColor(srgbRed: m(r.red, tinteRGB.r), green: m(r.green, tinteRGB.g), blue: m(r.blue, tinteRGB.b), alpha: 1)
        })
    }

    private static let tinteRGB: (r: Double, g: Double, b: Double) = (0.17, 0.15, 0.11)
    /// Tinte auf Zettel-Flächen (`pastell(…)`): in beiden Modi dunkel.
    static let zettelTinte = Color(red: tinteRGB.r, green: tinteRGB.g, blue: tinteRGB.b)

    // MARK: Textfarben für Textfelder und Überschriften auf der Leinwand

    /// Index 0 = Standard (`text.primaer`), 1–5 getönt. Hell tiefe Töne, dunkel helle Pastelle – je ≥ 4.5:1 zur Leinwand.
    private static let textPaare: [(hell: UInt32, dunkel: UInt32)] = [
        (0x1B1A18, 0xF1F0ED),   // 0 Standard
        (0x0A6F7A, 0x86D6DE),   // 1 Cyan
        (0x2A7440, 0x9BDAAE),   // 2 Mint
        (0x85580A, 0xEBD38D),   // 3 Gelb
        (0xB03360, 0xF4A8C0),   // 4 Rosa
        (0x5B4BC2, 0xBDB4F8),   // 5 Flieder
    ]
    static let textPastell: [Color] = textPaare.map { .dynamisch(hell: $0.hell, dunkel: $0.dunkel) }
    /// Namen für Tooltips/VoiceOver (gleiche Reihenfolge wie `textPastell`).
    static let textNamen = ["Standard", "Cyan", "Mint", "Gelb", "Rosa", "Flieder"]

    static func textPastellFarbe(_ i: Int) -> Color {
        let n = textPastell.count
        return textPastell[((i % n) + n) % n]
    }

    /// Textfarbe eines freien Textfelds/einer Überschrift: eigener Hex-Wert hat Vorrang (auch hier werden gespeicherte
    /// Palettenwerte – neue und alte – auf den dynamischen Ton abgebildet), sonst `textPastell[farbe]`.
    static func notizTextFarbe(farbe: Int, hex: String?) -> Color {
        guard let h = hex, !h.isEmpty else { return textPastellFarbe(farbe) }
        if let i = paletteIndex(h, textTabelle) { return textPastellFarbe(i) }
        return Color(hex: h)
    }

    // MARK: Hex ↔ Palette (nur für die Anzeige gespeicherter Werte)

    /// Die alte Neon-Palette – nur zum Wiedererkennen gespeicherter Hex-Werte, nicht zum Zeichnen.
    private static let altObjektFarben: [String] = [
        Color(red: 0.54, green: 0.42, blue: 1.0), Color(red: 0.18, green: 0.90, blue: 0.94),
        Color(red: 0.30, green: 0.85, blue: 0.52), Color(red: 1.00, green: 0.74, blue: 0.24),
        Color(red: 0.88, green: 0.29, blue: 0.94),
    ].map(\.hexString)
    private static let altTextPastell: [String] = [
        Color(red: 0.96, green: 0.97, blue: 0.99), Color(red: 0.62, green: 0.90, blue: 0.95),
        Color(red: 0.70, green: 0.93, blue: 0.78), Color(red: 0.99, green: 0.90, blue: 0.62),
        Color(red: 0.99, green: 0.74, blue: 0.83), Color(red: 0.82, green: 0.76, blue: 0.99),
    ].map(\.hexString)

    /// „#RRGGBB“ (Großbuchstaben) → Palettenindex; die neue Palette hat bei Gleichheit Vorrang vor der alten.
    private static func tabelle(_ paare: [(hell: UInt32, dunkel: UInt32)], alt: [String]) -> [String: Int] {
        var t: [String: Int] = [:]
        for (i, h) in alt.enumerated() { t[h] = i }
        for (i, p) in paare.enumerated() {
            t[String(format: "#%06X", p.hell)] = i
            t[String(format: "#%06X", p.dunkel)] = i
        }
        return t
    }
    private static let objektTabelle = tabelle(objektPaare, alt: altObjektFarben)
    private static let textTabelle = tabelle(textPaare, alt: altTextPastell)

    private static func paletteIndex(_ hex: String, _ tabelle: [String: Int]) -> Int? {
        tabelle["#" + hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()]
    }

    // MARK: Schrift (SF Pro, klare Skala; Gewichte regular/medium/semibold über `.weight(_:)`)

    /// `Font.system` in der Skala des Leitbilds. Die frei einstellbaren Canvas-Schriftgrößen (`szText`, `szH1` …
    /// in `AppModell`) bleiben davon unberührt. Zahlen (Zoom %, Zähler, Größen) immer mit `zahl`/`monospacedDigit`.
    enum schrift {
        static let mikro = Font.system(size: 10.5)
        static let klein = Font.system(size: 11.5)
        static let text = Font.system(size: 13)
        static let titel = Font.system(size: 15, weight: .semibold)
        static let ueberschrift = Font.system(size: 20, weight: .semibold)
        static let display = Font.system(size: 28, weight: .semibold)
        /// Zahlen mit gleich breiten Ziffern (Zoom, Zähler, Dateigrößen).
        static let zahl = Font.system(size: 11.5, weight: .medium).monospacedDigit()
    }

    // MARK: Maße

    /// Eckenradien: Chip · Control (Knöpfe, Felder) · Karte & Paneel · Sheet.
    enum radius {
        static let chip: CGFloat = 6
        static let control: CGFloat = 10
        static let karte: CGFloat = 14
        static let sheet: CGFloat = 20
    }

    /// Abstände auf dem 4-pt-Raster.
    enum abstand {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    // MARK: Bewegung

    /// Hover 120–160 ms easeOut; Ablegen/Auswahl mit Feder. Mit „Bewegung reduzieren“ entfallen beide:
    /// in Ansichten `.hoverAnimation(value:)`/`.federAnimation(value:)` (Komponenten.swift) statt `.animation`.
    enum bewegung {
        static let hover = Animation.easeOut(duration: 0.14)
        static let feder = Animation.spring(response: 0.35, dampingFraction: 0.8)
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        if s.count == 6 {
            self = Color(red: Double((v >> 16) & 0xff) / 255,
                         green: Double((v >> 8) & 0xff) / 255,
                         blue: Double(v & 0xff) / 255)
        } else {
            self = Color(red: 0.5, green: 0.5, blue: 1.0)
        }
    }

    /// „#RRGGBB" im sRGB-Raum (bei dynamischen Farben: die Variante des gerade aktiven Erscheinungsbilds).
    var hexString: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.gray
        return String(format: "#%02X%02X%02X",
                      Int(round(ns.redComponent * 255)),
                      Int(round(ns.greenComponent * 255)),
                      Int(round(ns.blueComponent * 255)))
    }

    /// Farbe mit je einem Wert (0xRRGGBB, optional mit Deckkraft) für Hell und Dunkel; folgt Fenster, Umgebung und System.
    static func dynamisch(hell: UInt32, dunkel: UInt32, alphaHell: Double = 1, alphaDunkel: Double = 1) -> Color {
        Color(nsColor: NSColor.dynamisch(hell: hell, dunkel: dunkel, alphaHell: alphaHell, alphaDunkel: alphaDunkel))
    }
}

extension NSColor {
    /// Wie `Color.dynamisch`, als `NSColor` (für AppKit-Eigenschaften wie `NSWindow.backgroundColor`).
    static func dynamisch(hell: UInt32, dunkel: UInt32, alphaHell: Double = 1, alphaDunkel: Double = 1) -> NSColor {
        func ns(_ rgb: UInt32, _ alpha: Double) -> NSColor {
            NSColor(srgbRed: CGFloat((rgb >> 16) & 0xff) / 255, green: CGFloat((rgb >> 8) & 0xff) / 255,
                    blue: CGFloat(rgb & 0xff) / 255, alpha: alpha)
        }
        return NSColor(name: nil) { a in
            a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dunkel, alphaDunkel) : ns(hell, alphaHell)
        }
    }
}

// MARK: - Leinwand-Raster

/// Raster der Leinwand: Punkte, Linien oder aus (Einstellungen → Darstellung, gespeichert unter „rasterStil“).
enum RasterStil: String, CaseIterable, Identifiable {
    case punkte, linien, aus
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .punkte: return "Punkte"
        case .linien: return "Linien"
        case .aus: return "Aus"
        }
    }
}

/// Raster hinter der Leinwand in der eingestellten Form; macht Schwenk und Zoom mit.
struct RasterHintergrund: View {
    let zoom: Double
    let schwenk: CGSize
    @AppStorage("rasterStil") private var stil: RasterStil = .punkte

    var body: some View { RasterZeichnung(stil: stil, zoom: zoom, schwenk: schwenk) }
}

/// Die reine Zeichnung (ohne Einstellung) – für Vorschauen und den Katalog.
struct RasterZeichnung: View {
    let stil: RasterStil
    let zoom: Double
    let schwenk: CGSize

    var body: some View {
        Canvas { ctx, size in
            let s = 42.0 * zoom
            guard stil != .aus, s > (stil == .punkte ? 7 : 14) else { return }
            let ox = schwenk.width.truncatingRemainder(dividingBy: s)
            let oy = schwenk.height.truncatingRemainder(dividingBy: s)
            switch stil {
            case .punkte:
                // Eine Kachel mit einem Punkt, von der Grafikkarte wiederholt. Einzeln gezeichnet waren es weit herausgezoomt
                // Zehntausende Punkte je Bild – der größte Bremser beim Schwenken.
                let farbe = Design.raster.resolve(in: ctx.environment).cgColor
                guard let kachel = Self.punktKachel(abstand: s, radius: max(1.0, 1.4 * zoom), farbe: farbe) else { return }
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .tiledImage(Image(decorative: kachel, scale: 1), origin: CGPoint(x: ox - s / 2, y: oy - s / 2),
                                           scale: s / Double(kachel.width)))
            case .linien:
                var pfad = Path()   // alles in EINEN Pfad sammeln und einmal zeichnen
                var y = oy - s
                var x = ox - s
                while x < size.width + s { pfad.move(to: CGPoint(x: x, y: 0)); pfad.addLine(to: CGPoint(x: x, y: size.height)); x += s }
                while y < size.height + s { pfad.move(to: CGPoint(x: 0, y: y)); pfad.addLine(to: CGPoint(x: size.width, y: y)); y += s }
                ctx.stroke(pfad, with: .color(Design.raster.opacity(0.7)), lineWidth: 0.5)
            case .aus:
                break
            }
        }
        .allowsHitTesting(false)
    }

    /// Ein Rasterfeld mit dem Punkt in der Mitte, in doppelter Auflösung; `tiledImage(scale:)` streckt es exakt auf den Abstand.
    static func punktKachel(abstand: Double, radius: Double, farbe: CGColor) -> CGImage? {
        let pixel = Int((abstand * 2).rounded(.up))
        guard pixel > 0, let c = CGContext(data: nil, width: pixel, height: pixel, bitsPerComponent: 8, bytesPerRow: 0,
                                           space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = radius * Double(pixel) / abstand, mitte = Double(pixel) / 2
        c.setFillColor(farbe)
        c.fillEllipse(in: CGRect(x: mitte - r, y: mitte - r, width: r * 2, height: r * 2))
        return c.makeImage()
    }
}
