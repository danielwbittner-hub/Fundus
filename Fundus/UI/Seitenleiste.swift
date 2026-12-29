import SwiftUI

/// Abschnitte der Seitenleiste: „Bereiche“, „Sammlungen“ und „Aktivität“. Ein weiterer Abschnitt ist ein neuer Fall: Titel, Symbol,
/// `hatInhalt` und der `switch` in `Seitenleiste.liste` sind die einzigen Stellen, die mitwachsen. Mit mehr als einem Abschnitt
/// erscheint oben der Umschalter; der gewählte Abschnitt wird gemerkt (`seitenleisteAbschnitt`).
enum SeitenleistenAbschnitt: String, CaseIterable, Identifiable {
    case bereiche, sammlungen, aktivitaet

    var id: String { rawValue }
    var titel: String {
        switch self {
        case .bereiche: return "Bereiche"
        case .sammlungen: return "Sammlungen"
        case .aktivitaet: return "Aktivität"
        }
    }
    var symbol: String {
        switch self {
        case .bereiche: return "rectangle.stack"
        case .sammlungen: return "tray.full"
        case .aktivitaet: return "clock"
        }
    }
    /// Ein Abschnitt ohne Inhalt wird nicht angeboten; ohne jeden Abschnitt verschwindet die ganze Leiste. „Bereiche“ gibt es
    /// immer: ohne Bereiche zeigt er seinen Leerzustand mit dem Weg zum ersten Bereich (die Leiste ist einklappbar).
    @MainActor func hatInhalt(_ app: AppModell) -> Bool {
        switch self { case .bereiche, .sammlungen, .aktivitaet: return true }
    }
    /// Gibt es irgendeinen Abschnitt mit Inhalt? (Sonst lässt `HauptAnsicht` die Spalte samt Abstand weg.)
    @MainActor static func vorhanden(in app: AppModell) -> Bool { allCases.contains { $0.hatInhalt(app) } }
}

/// Einklappbare Seitenleiste links unter der Kopfleiste. Eingeklappt bleibt nur ein schmaler Griff; der Zustand wird gemerkt
/// (`seitenleisteOffen`). „Bereiche“ springt zu Bereichen der Leinwand („+“ legt einen an), „Sammlungen“ zeigt gespeicherte Abfragen
/// und ihre Treffer, „Aktivität“ die Zeitleiste der Karten.
struct Seitenleiste: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel
    @ObservedObject var sam: SammlungenModell
    @AppStorage("seitenleisteOffen") private var offen = true
    @AppStorage("seitenleisteAbschnitt") private var abschnittRoh = SeitenleistenAbschnitt.bereiche.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduziert

    private var gewaehlt: SeitenleistenAbschnitt { SeitenleistenAbschnitt(rawValue: abschnittRoh) ?? .bereiche }

    private var abschnitte: [SeitenleistenAbschnitt] { SeitenleistenAbschnitt.allCases.filter { $0.hatInhalt(app) } }

    var body: some View {
        if let aktuell = abschnitte.contains(gewaehlt) ? gewaehlt : abschnitte.first {
            Group { if offen { leiste(aktuell) } else { griff(aktuell) } }
                .chromeFlaeche("seitenleiste")
        }
    }

    private func schalte() {
        withAnimation(reduziert ? nil : Design.bewegung.feder) { offen.toggle() }
    }

    private func leiste(_ aktuell: SeitenleistenAbschnitt) -> some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            kopf(aktuell)
            if aktuell == .aktivitaet || (aktuell == .sammlungen && sam.offen != nil) {
                liste(aktuell)   // lange Listen: scrollen selbst und laden ihre Zeilen erst beim Sichtbarwerden (kein Messen aller Zeilen)
            } else {
                // Scrollt nur, wenn die Zeilen nicht mehr in die freie Höhe passen (sonst misst sich die Leiste am Inhalt).
                ViewThatFits(in: .vertical) {
                    liste(aktuell)
                    // Weicher Rand statt Bildlaufleiste: das Polster hält die erste und letzte Zeile in Ruhe außerhalb der Verläufe.
                    ScrollView(.vertical, showsIndicators: false) { liste(aktuell).padding(.vertical, Design.abstand.s) }
                        .kantenAusblendung(.vertical, breite: Design.abstand.s)
                }
            }
        }
        .padding(Design.abstand.s)
        .frame(width: Chrome.seitenleisteBreite)
        .paneel(radius: Design.radius.karte, dicht: true)
    }

    private func kuerzelText(_ a: SeitenleistenAbschnitt) -> String {
        let k = kuerzel.kuerzel(Werkzeugbefehl.abschnitt(a))
        return k.belegt ? k.anzeige : ""
    }

    private func kopf(_ aktuell: SeitenleistenAbschnitt) -> some View {
        HStack(spacing: Design.abstand.xs) {
            if abschnitte.count > 1 {
                ForEach(abschnitte) { a in
                    IconKnopf(symbol: a.symbol, titel: a.titel, kuerzel: kuerzelText(a), groesse: .klein, aktiv: a == aktuell) { abschnittRoh = a.rawValue }
                }
            } else {
                Image(systemName: aktuell.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Design.text.sekundaer)
                Text(aktuell.titel).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.primaer)
            }
            Spacer(minLength: Design.abstand.xs)
            switch aktuell {
            case .bereiche: IconKnopf(symbol: "plus", titel: "Neuen Bereich anlegen", groesse: .klein) { app.neuerRahmen() }
            case .sammlungen: IconKnopf(symbol: "plus", titel: "Neue Sammlung anlegen", groesse: .klein) { sam.neueSammlung() }
            case .aktivitaet: EmptyView()
            }
            IconKnopf(symbol: "sidebar.left", titel: "Seitenleiste einklappen", groesse: .klein) { schalte() }
        }
        .padding(.leading, 6)
    }

    @ViewBuilder private func liste(_ aktuell: SeitenleistenAbschnitt) -> some View {
        switch aktuell {
        case .bereiche:
            VStack(spacing: 0) {   // EINE Ansicht: `ViewThatFits` nähme mehrere sonst als Alternativen
                WiedervorlagenAbschnitt()
                if app.rahmenListe.isEmpty {
                    // Leise: Die Leinwand zeigt den eigentlichen Leerzustand, die Seitenleiste nur einen Satz und den Weg zum ersten Bereich.
                    VStack(alignment: .leading, spacing: Design.abstand.xs) {
                        Text("Noch keine Bereiche").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                        Button("Bereich anlegen") { app.neuerRahmen() }
                            .buttonStyle(.plain).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent)
                            .help("Neuen Bereich anlegen")
                    }
                    .padding(.horizontal, Design.abstand.s).padding(.vertical, Design.abstand.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 2) { ForEach(app.rahmenListe) { r in BereichsZeile(r: r) } }
                }
            }
        case .sammlungen: SammlungenAbschnitt(sam: sam)
        case .aktivitaet: AktivitaetsAnsicht(sam: sam)
        }
    }

    private func griff(_ aktuell: SeitenleistenAbschnitt) -> some View {
        Button { schalte() } label: {
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Design.text.sekundaer)
                .frame(width: Chrome.griffBreite, height: Chrome.griffHoehe)
                .contentShape(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
                .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .paneel(radius: Design.radius.control)
        .chromeFlaeche("griff")
        .help("\(aktuell.titel) einblenden")
        .accessibilityLabel("\(aktuell.titel) einblenden")
    }
}

/// Eine Zeile der Bereichs-Liste: Klick fährt die Kamera auf den Bereich; der aktive Bereich ist getönt.
struct BereichsZeile: View {
    @EnvironmentObject var app: AppModell
    let r: Rahmen
    @State private var hover = false
    private var aktiv: Bool { app.aktiverRahmen == r.id }

    var body: some View {
        Button { app.springeZuRahmen(r.id) } label: {
            HStack(spacing: Design.abstand.s) {
                Circle().fill(Design.objektFarbe(r.farbe)).frame(width: 9, height: 9)
                Text(r.name).font(Design.schrift.text.weight(aktiv ? .semibold : .regular))
                    .foregroundStyle(aktiv ? Design.text.primaer : Design.text.sekundaer)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Design.abstand.s).frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                .fill(aktiv ? Design.akzentTint : (hover ? Design.hoverFlaeche : Color.clear)))
            .contentShape(Rectangle())
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .accessibilityAddTraits(aktiv ? .isSelected : [])
        .contextMenu {
            Button("Hierher springen") { app.springeZuRahmen(r.id) }
            Button("Ab hier präsentieren") { app.startePraesentation(ab: r.id) }
            Button("Link kopieren") { app.kopiereBereichLink(r.id) }
            Divider()
            Button("Bereich löschen", role: .destructive) { app.loescheRahmen(r.id) }
        }
    }
}
