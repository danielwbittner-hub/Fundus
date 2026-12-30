import SwiftUI

/// Bausteine für Sheets, Einstellungen und die Begrüßung (Werte: `Design.swift`, Regeln: `Werkzeuge/DESIGN.md`).
/// Wie `Komponenten.swift`: Ansichten bauen aus diesen Teilen und zeichnen keine eigenen Knöpfe, Felder oder Kartenflächen.

// MARK: - Knopf

/// Knopfstil für Sheets, Einstellungen und Begrüßung: `.buttonStyle(.fundus(.primaer))`.
/// `.primaer` ist die eine Hauptaktion (Akzent-Füllung, weiße Schrift), `.sekundaer` der Standard (feine Fläche mit Kontur),
/// `.leise` eine Nebenaktion ohne Fläche. Ein `Button(role: .destructive)` färbt `.sekundaer` und `.leise` mit dem Fehlerton ein.
/// Kürzel (`.keyboardShortcut(.defaultAction)`) gehören an Sheet-Knöpfe, nie an Dock oder Kopfleiste.
struct FundusKnopfStil: ButtonStyle {
    enum Art { case primaer, sekundaer, leise }
    enum Groesse { case klein, normal, gross }

    var art: Art = .sekundaer
    var groesse: Groesse = .normal

    /// Deckkraft der Tönung unter einem Gefahr-Knopf (Fehlerton als Schrift auf seiner eigenen Tönung). Über 0.15 fällt der Kontrast
    /// unter 4.5:1 – der Selbsttest „Design: Kontrast …“ rechnet mit diesem Wert.
    static func gefahrTint(hover: Bool, gedrueckt: Bool) -> Double { gedrueckt ? 0.15 : (hover ? 0.12 : 0.10) }

    func makeBody(configuration: Configuration) -> some View {
        Huelle(art: art, groesse: groesse, gefahr: configuration.role == .destructive,
               gedrueckt: configuration.isPressed, label: configuration.label)
    }

    private struct Huelle: View {
        let art: Art
        let groesse: Groesse
        let gefahr: Bool
        let gedrueckt: Bool
        let label: ButtonStyleConfiguration.Label
        @State private var hover = false
        @Environment(\.isEnabled) private var aktivierbar

        private var form: RoundedRectangle { RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous) }
        private var tonFarbe: Color? { gefahr && art != .primaer ? Design.status.fehler : nil }

        private var schrift: Font {
            switch groesse {
            case .klein: return Design.schrift.klein.weight(.medium)
            case .normal: return Design.schrift.text.weight(.medium)
            case .gross: return Design.schrift.text.weight(.semibold)
            }
        }
        private var rand: (h: CGFloat, v: CGFloat) {
            switch groesse {
            case .klein: return (Design.abstand.m - 2, 5)
            case .normal: return (Design.abstand.l - 2, 6)
            case .gross: return (Design.abstand.xl - 4, 9)
            }
        }
        private var vorder: Color {
            if let t = tonFarbe { return t }
            switch art {
            case .primaer: return Design.text.aufFuellung
            case .sekundaer: return Design.text.primaer
            case .leise: return hover || gedrueckt ? Design.text.primaer : Design.text.sekundaer
            }
        }
        private var grund: Color {
            if let t = tonFarbe { return t.opacity(FundusKnopfStil.gefahrTint(hover: hover, gedrueckt: gedrueckt)) }
            switch art {
            case .primaer: return Design.akzentFuellung
            case .sekundaer: return gedrueckt || hover ? Design.druckFlaeche : Design.hoverFlaeche
            case .leise: return gedrueckt ? Design.druckFlaeche : (hover ? Design.hoverFlaeche : .clear)
            }
        }
        /// Der primäre Knopf hat keine zweite Tönung: Hover und Druck dunkeln die Füllung ab – so bleibt die weiße Schrift ≥ 4.5:1.
        private var helligkeit: Double { art == .primaer ? (gedrueckt ? -0.10 : (hover ? -0.05 : 0)) : 0 }

        var body: some View {
            label
                .font(schrift)
                .foregroundStyle(vorder)
                .padding(.horizontal, rand.h).padding(.vertical, rand.v)
                .background { form.fill(grund).brightness(helligkeit) }
                .overlay { if art == .sekundaer && tonFarbe == nil { form.strokeBorder(Design.kontur) } }
                .contentShape(form)
                .contentShape(.focusEffect, form)
                .opacity(aktivierbar ? 1 : 0.45)
                .scaleEffect(gedrueckt ? 0.97 : 1)
                .onHover { hover = $0 }
                .hoverAnimation(value: hover)
                .hoverAnimation(value: gedrueckt)
        }
    }
}

extension ButtonStyle where Self == FundusKnopfStil {
    /// `.buttonStyle(.fundus(.primaer))` · `.buttonStyle(.fundus(.leise, groesse: .klein))`
    static func fundus(_ art: FundusKnopfStil.Art = .sekundaer, groesse: FundusKnopfStil.Groesse = .normal) -> FundusKnopfStil {
        FundusKnopfStil(art: art, groesse: groesse)
    }
}

// MARK: - Eingabefelder

extension View {
    /// Eingelassene Fläche in Leinwandfarbe mit Innenkontur – für Felder und für Listen und Gruppen innerhalb von Sheets.
    func insetFlaeche(radius: CGFloat = Design.radius.control, kontur: Color = Design.kontur, breite: CGFloat = 1) -> some View {
        let form = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(form.fill(Design.leinwand)).overlay(form.strokeBorder(kontur, lineWidth: breite))
    }
}

/// Feldfläche; im Fokus zeichnet sie den Fokusring (`Design.fokus`).
private struct FeldRahmen: ViewModifier {
    let fokus: Bool
    var horizontal = Design.abstand.m
    var vertikal = Design.abstand.s

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, horizontal).padding(.vertical, vertikal)
            .insetFlaeche(kontur: fokus ? Design.fokus : Design.kontur, breite: fokus ? 2 : 1)
            .hoverAnimation(value: fokus)
    }
}

/// Einzeiliges Textfeld im Fundus-Stil. `autofokus` setzt den Cursor beim Erscheinen hinein; `beiEingabe` ist Return;
/// `beschriftung` ist der VoiceOver-Name (sonst der Platzhalter).
struct FundusTextFeld: View {
    let platzhalter: String
    @Binding var text: String
    var beschriftung: String? = nil
    var autofokus = false
    var beiEingabe: () -> Void = {}
    @FocusState private var fokus: Bool

    var body: some View {
        TextField(platzhalter, text: $text)
            .textFieldStyle(.plain)
            .font(Design.schrift.text)
            .focused($fokus)
            .onSubmit(beiEingabe)
            .accessibilityLabel(beschriftung ?? platzhalter)
            .modifier(FeldRahmen(fokus: fokus))
            .onAppear { if autofokus { DispatchQueue.main.async { fokus = true } } }
    }
}

/// Mehrzeiliges Textfeld im selben Stil (`TextEditor` bringt einen eigenen Innenabstand mit).
struct FundusTextEditor: View {
    @Binding var text: String
    var beschriftung: String
    var hoehe: CGFloat = 72
    @FocusState private var fokus: Bool

    var body: some View {
        TextEditor(text: $text)
            .font(Design.schrift.text)
            .scrollContentBackground(.hidden)
            .focused($fokus)
            .accessibilityLabel(beschriftung)
            .frame(height: hoehe)
            .modifier(FeldRahmen(fokus: fokus, horizontal: Design.abstand.s, vertikal: Design.abstand.xs))
    }
}

// MARK: - Sheet

/// Gemeinsamer Rahmen aller Sheets: Kopf mit Symbol-Kachel, Titel und Untertitel (rechts optional ein Zusatz), scrollbarer
/// Inhalt, Fuß mit den Aktionen. Gleiche Ränder (`abstand.xl`), gleiche Schrift, gleicher Grund (`Design.erhoeht`).
/// Feste Größe setzt der Aufrufer außen (`.frame(width:height:)`), sonst folgt die Höhe dem Inhalt, begrenzt durch `minHoehe`
/// (damit das Sheet nicht springt, wenn Inhalt nachlädt) und `maxHoehe` (darüber scrollt der Inhalt).
/// ```
/// SheetRahmen(symbol: "keyboard", titel: "Tastaturbefehle") { inhalt } fuss: { Spacer(); Button("Fertig") {} }
/// ```
/// Höhe des scrollbaren Sheet-Inhalts: so hoch, wie das Fenster es zulässt (Kopf, Fuß und Rand ≈ 230 pt), höchstens `hoechstens`, nie unter 260.
/// Feste 400 pt ließen bei 900 pt Fensterhöhe Hälften des Inhalts unter dem Falz („Gut zu wissen“, „zunächst ausgeschaltet“).
enum SheetHoehe {
    static func inhalt(fenster: CGSize, hoechstens: CGFloat) -> CGFloat { min(hoechstens, max(260, fenster.height - 230)) }
}

struct SheetRahmen<Zusatz: View, Inhalt: View, Fuss: View>: View {
    let symbol: String
    let titel: String
    var untertitel: String? = nil
    var maxHoehe: CGFloat? = nil
    var minHoehe: CGFloat? = nil
    @ViewBuilder let zusatz: () -> Zusatz
    @ViewBuilder let inhalt: () -> Inhalt
    @ViewBuilder let fuss: () -> Fuss

    var body: some View {
        VStack(spacing: 0) {
            kopf
            Trenner()
            ScrollView {
                inhalt()
                    .padding(Design.abstand.xl)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: minHoehe, maxHeight: maxHoehe)
            // Weicher Rand statt hartem Schnitt an den Trennlinien: das Polster (24 pt) hält den Inhalt in Ruhe außerhalb der
            // 16-pt-Verläufe, erst beim Scrollen blenden Zeilen am Rand aus.
            .mask(VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Design.abstand.l)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Design.abstand.l)
            })
            Trenner()
            HStack(spacing: Design.abstand.s) { fuss() }
                .padding(.horizontal, Design.abstand.xl).padding(.vertical, Design.abstand.l)
        }
        .background(Design.erhoeht)
        .presentationBackground(Design.erhoeht)
        .tint(Design.schalter)   // Schalter, Fokusringe und Auswahlfarben im Sheet wie in den Einstellungen (nicht Systemblau)
    }

    private var kopf: some View {
        HStack(spacing: Design.abstand.m) {
            Image(systemName: symbol)
                .font(Design.schrift.titel).foregroundStyle(Design.akzent)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(Design.akzentTint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(Design.schrift.titel).foregroundStyle(Design.text.primaer)
                    .accessibilityAddTraits(.isHeader)
                if let untertitel {
                    Text(untertitel).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                }
            }
            Spacer(minLength: Design.abstand.m)
            zusatz()
        }
        .padding(.horizontal, Design.abstand.xl).padding(.vertical, Design.abstand.l)
    }
}

extension SheetRahmen where Zusatz == EmptyView {
    init(symbol: String, titel: String, untertitel: String? = nil, maxHoehe: CGFloat? = nil, minHoehe: CGFloat? = nil,
         @ViewBuilder inhalt: @escaping () -> Inhalt, @ViewBuilder fuss: @escaping () -> Fuss) {
        self.init(symbol: symbol, titel: titel, untertitel: untertitel, maxHoehe: maxHoehe, minHoehe: minHoehe,
                  zusatz: { EmptyView() }, inhalt: inhalt, fuss: fuss)
    }
}

/// Kopf eines Abschnitts in Sheets und Listen: Satzschreibung, klein und sekundär; optional ein Symbol in Statusfarbe
/// (fehlend und tot = `status.warnung`, in Ordnung = `status.ok`) und ein Zähler.
struct AbschnittsKopf: View {
    let titel: String
    var symbol: String? = nil
    var farbe: Color = Design.text.sekundaer
    var zaehler: Int? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(farbe)
            }
            Text(titel).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
            if let zaehler { Chip.zaehler(zaehler, groesse: .klein) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Zeile einer Problemliste (Reparatur, Gesundheits-Check): Symbol in Statusfarbe, Name über dem Pfad, Aktionen rechts.
/// Mehrere Zeilen stehen in einer `insetFlaeche`, getrennt durch `Trenner()`.
struct ProblemZeile<Aktionen: View>: View {
    let symbol: String
    var farbe: Color = Design.status.warnung
    let titel: String
    let unter: String
    @ViewBuilder let aktionen: () -> Aktionen

    var body: some View {
        HStack(spacing: Design.abstand.m) {
            Image(systemName: symbol).font(Design.schrift.text).foregroundStyle(farbe).frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(titel).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                    .lineLimit(1).truncationMode(.middle)
                Text(unter).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                    .lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: Design.abstand.s)
            HStack(spacing: Design.abstand.xs) { aktionen() }
        }
        .padding(.horizontal, Design.abstand.m).padding(.vertical, Design.abstand.s)
    }
}

// MARK: - Einstellungen

/// Gruppe der Einstellungen: Kopf (Symbol + Titel) über einer Karte, darunter der Erklärtext. Weitere Gruppen („Intelligenz &
/// Datenschutz“, „Sync & Sicherung“ …) sind einfach ein weiterer Aufruf in `EinstellungenView` – kein Umbau nötig.
/// Zeilen sind `EinstellungsZeile`/`EinstellungsAktionen`, getrennt durch `EinstellungsTrenner()`.
struct EinstellungsAbschnitt<Inhalt: View>: View {
    let titel: String
    let symbol: String
    var fuss: String? = nil
    @ViewBuilder let inhalt: () -> Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: symbol).font(Design.schrift.text.weight(.medium))
                    .foregroundStyle(Design.akzent).frame(width: 18)
                Text(titel).font(Design.schrift.titel).foregroundStyle(Design.text.primaer)
            }
            .padding(.horizontal, Design.abstand.xs)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 0) { inhalt() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous).fill(Design.flaeche))
                .overlay(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous).strokeBorder(Design.kontur))
                .schatten(.ruhend)

            if let fuss {
                Text(fuss).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Design.abstand.xs)
            }
        }
    }
}

/// Eine Zeile in einer Einstellungsgruppe: Titel links, Steuerung rechts, darunter über die volle Breite der Erklärtext.
struct EinstellungsZeile<Steuerung: View>: View {
    let titel: String
    var detail: String? = nil
    @ViewBuilder let steuerung: () -> Steuerung

    var body: some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            HStack(spacing: Design.abstand.l) {
                Text(titel).font(Design.schrift.text).foregroundStyle(Design.text.primaer)
                Spacer(minLength: 0)   // der Abstand der Zeile reicht; mehr brach „Journal“ neben dem Dreifach-Schalter um
                steuerung()
            }
            if let detail {
                Text(detail).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Zeile aus Knöpfen (links beginnend) – für „Anlegen / Öffnen“, „Jetzt sichern“ und Ähnliches.
struct EinstellungsAktionen<Inhalt: View>: View {
    @ViewBuilder let inhalt: () -> Inhalt

    var body: some View {
        HStack(spacing: Design.abstand.s) { inhalt() }
            .lineLimit(1)   // eine Knopfzeile bricht nie in zwei Zeilen um (lieber kurze Beschriftungen)
            .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.m)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Feine Linie zwischen zwei Zeilen einer Gruppe, links eingerückt wie die Texte.
struct EinstellungsTrenner: View {
    var body: some View { Trenner().padding(.leading, Design.abstand.l) }
}

/// Segmentierter Schalter für wenige Optionen (Erscheinungsbild, Raster): die Spur ist eine feine Fläche, der gewählte Wert
/// gleitet als Akzent-Kapsel mit Feder hinein (wie `SegmentReiter`). Tastatur: Tab durch die Segmente, Leertaste wählt.
struct SegmentSchalter<ID: Hashable>: View {
    let titel: String
    let eintraege: [SegmentReiter<ID>.Eintrag]
    @Binding var auswahl: ID

    var body: some View {
        SegmentReiter(eintraege, auswahl: $auswahl, minBreite: 52)   // gleich breite Segmente: alle Schalter wirken gleich lang
            .padding(3)
            .background(Kapsel().fill(Design.hoverFlaeche))
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(titel)
    }
}
