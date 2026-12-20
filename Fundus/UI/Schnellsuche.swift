import SwiftUI

/// ⌘K-Schnellsuche: findet Objekte über ALLE Leinwände hinweg und springt
/// direkt dorthin (wechselt bei Bedarf die Leinwand und zentriert die Karte).
/// Die Ergebnisse stehen in benannten Abschnitten („Karten“, „Sammlungen“, „Ähnliche Bedeutung“) – ein neuer
/// Abschnitt ist ein weiterer Aufruf in `liste` samt Eintrag in `treffer(an:)`, die Pfeiltasten laufen über alle Abschnitte.
/// „Ähnliche Bedeutung“ gibt es nur bei eingeschalteter Bedeutungssuche (Einstellungen → Intelligenz & Datenschutz): Karten, die
/// dem Sinn nach passen, auch ohne gleiche Wörter – rangbasiert, ohne Prozentwerte, als letzter Abschnitt.
/// „Auf Leinwand filtern“ übernimmt den Suchtext als Filter der aktuellen Leinwand (Pille unter der Kopfleiste).
struct Schnellsuche: View {
    @EnvironmentObject var app: AppModell
    @FocusState private var fokus: Bool
    @State private var markiert = 0   // hervorgehobener Treffer (Pfeiltasten)
    @State private var leerZeigen = false   // „Keine Treffer“ erst nach der Such-Verzögerung, sonst blitzt es beim Tippen auf
    @Environment(\.accessibilityReduceMotion) private var reduziert
    @AppStorage("seitenleisteOffen") private var seitenleisteOffen = true            // „Sammlungen“-Treffer öffnen die Seitenleiste
    @AppStorage("seitenleisteAbschnitt") private var seitenleisteAbschnitt = SeitenleistenAbschnitt.bereiche.rawValue
    @ObservedObject private var intelligenz: IntelligenzModell
    @ObservedObject private var suche: PaletteSuche   // Text und Treffer: ein Anschlag wertet nur die Schnellsuche neu aus, nicht die Leinwand dahinter
    @ObservedObject private var sam: SammlungenModell   // die Sammlungs-Treffer folgen der Liste, auch wenn sie erst nach dem Öffnen geladen ist

    init(intelligenz: IntelligenzModell, suche: PaletteSuche, sam: SammlungenModell) {
        _intelligenz = ObservedObject(wrappedValue: intelligenz)
        _suche = ObservedObject(wrappedValue: suche)
        _sam = ObservedObject(wrappedValue: sam)
    }

    private var treffer: [GlobalTreffer] { app.paletteTreffer }
    private var aehnliche: [GlobalTreffer] { app.paletteBedeutung }
    /// Sammlungen (eigene und Vorlagen), deren Name den Suchtext enthält; sie stehen hinter den Karten, damit die Eingabetaste
    /// weiterhin die erste Karte öffnet.
    private var sammlungsTreffer: [SammlungsTreffer] {
        let q = app.paletteText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let eigene = sam.gespeichert.map { SammlungsTreffer(quelle: .gespeichert($0.id), name: $0.name, symbol: $0.symbol) }
        let vorlagen = SammlungVorlagen.alle.map { SammlungsTreffer(quelle: .vorlage($0.schluessel), name: $0.name, symbol: $0.symbol) }
        return (eigene + vorlagen).filter { $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
    private var gesamt: Int { treffer.count + sammlungsTreffer.count + aehnliche.count }
    private var hinweis: String? {
        IntelligenzModell.suchHinweis(aktiv: intelligenz.semantikAktiv, modellDa: intelligenz.semantikModellDa, fortschritt: intelligenz.semantikFortschritt)
    }
    private var hatText: Bool { !app.paletteText.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack(alignment: .top) {
            // Abdunkeln – Klick daneben schließt.
            Design.scrim.ignoresSafeArea()
                .onTapGesture { app.zeigePalette = false }

            VStack(spacing: 0) {
                feld
                if gesamt > 0 {
                    Trenner()
                    liste
                } else if hatText && leerZeigen {
                    LeerZustand(symbole: ["magnifyingglass"], titel: "Keine Treffer",
                                hinweis: intelligenz.semantikAktiv && intelligenz.semantikModellDa != false
                                    ? "Gesucht wird in Namen, Inhalten und Schlagworten aller Leinwände – auch nach ähnlicher Bedeutung."
                                    : "Gesucht wird in Namen, Inhalten und Schlagworten aller Leinwände.", groesse: .kompakt)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, Design.abstand.xl).padding(.vertical, Design.abstand.xl)
                        .transition(.opacity)
                }
                if hatText {
                    Trenner()
                    fuss
                }
            }
            .frame(width: 560)
            .paneel(radius: Design.radius.sheet, dicht: true, schatten: .sheet)
            .padding(.top, Chrome.paletteOben)
        }
        .onAppear { markiert = 0; DispatchQueue.main.async { fokus = true }; Task { await app.sam.ladeListe() } }
        .onChange(of: app.paletteTreffer) { _, _ in markiert = 0 }
        .onChange(of: app.paletteBedeutung) { _, _ in markiert = 0 }
        .task(id: app.paletteText) {
            leerZeigen = false
            try? await Task.sleep(nanoseconds: 450_000_000)   // die Suche entprellt 150 ms und braucht danach ihre Zeit
            guard !Task.isCancelled else { return }            // abgebrochen (weiter getippt): der Leerzustand blitzt nicht auf
            leerZeigen = true
        }
        .hoverAnimation(value: leerZeigen)
    }

    private var feld: some View {
        HStack(spacing: Design.abstand.m) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
                .foregroundStyle(Design.text.sekundaer)
            TextField("Über alle Leinwände finden – Name, Inhalt, Schlagwort …", text: Binding(get: { app.paletteText }, set: { app.paletteText = $0 }))
                .textFieldStyle(.plain).font(.system(size: 17))
                .focused($fokus)
                .onSubmit { waehleMarkierten() }
                .onKeyPress(.downArrow) { markiert = min(markiert + 1, max(0, gesamt - 1)); return .handled }
                .onKeyPress(.upArrow) { markiert = max(markiert - 1, 0); return .handled }
                .onKeyPress(.escape) { app.zeigePalette = false; return .handled }
            if !app.paletteText.isEmpty {
                Button { app.paletteText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Design.text.sekundaer)
                }
                .buttonStyle(.plain).help("Eingabe löschen").accessibilityLabel("Eingabe löschen")
            }
        }
        .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.l)
    }

    private var liste: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    if !treffer.isEmpty { abschnitt("Karten", treffer, ab: 0) }
                    if !sammlungsTreffer.isEmpty { sammlungsAbschnitt(ab: treffer.count) }
                    if !aehnliche.isEmpty {
                        abschnitt("Ähnliche Bedeutung", aehnliche, ab: treffer.count + sammlungsTreffer.count,
                                  hilfe: "Karten, die dem Sinn nach passen – auch ohne gleiche Wörter")
                    }
                }
            }
            .frame(maxHeight: min(CGFloat(gesamt) * 50 + 34 * CGFloat([!treffer.isEmpty, !sammlungsTreffer.isEmpty, !aehnliche.isEmpty].filter { $0 }.count), 400))
            .onChange(of: markiert) { _, neu in withAnimation(reduziert ? nil : Design.bewegung.hover) { proxy.scrollTo(neu, anchor: .center) } }
        }
    }

    /// Ein benannter Abschnitt der Ergebnisliste; `ab` ist die laufende Nummer des ersten Treffers (für Pfeiltasten und Markierung).
    private func abschnitt(_ titel: String, _ eintraege: [GlobalTreffer], ab: Int, hilfe: String? = nil) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(titel).font(Design.schrift.mikro.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
                Chip.zaehler(eintraege.count, groesse: .klein)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Design.abstand.l).padding(.top, Design.abstand.s).padding(.bottom, Design.abstand.xs)
            .help(hilfe ?? "")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(eintraege.enumerated()), id: \.element.id) { i, t in
                zeile(t, hervor: ab + i == markiert)
                    .id(ab + i)
                    .onTapGesture { app.springeZu(t) }
                    .onHover { if $0 { markiert = ab + i } }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(ab + i == markiert ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    /// Treffer „Sammlungen“: ein Klick zeigt die Seitenleiste mit den Ergebnissen der Sammlung.
    private func sammlungsAbschnitt(ab: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Sammlungen").font(Design.schrift.mikro.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
                Chip.zaehler(sammlungsTreffer.count, groesse: .klein)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Design.abstand.l).padding(.top, Design.abstand.s).padding(.bottom, Design.abstand.xs)
            ForEach(Array(sammlungsTreffer.enumerated()), id: \.element.quelle) { i, t in
                sammlungsZeile(t, hervor: ab + i == markiert)
                    .id(ab + i)
                    .onTapGesture { oeffneSammlung(t) }
                    .onHover { if $0 { markiert = ab + i } }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(ab + i == markiert ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private func sammlungsZeile(_ t: SammlungsTreffer, hervor: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: t.symbol.isEmpty ? "tray.full" : t.symbol).font(.system(size: 14, weight: .medium))
                .foregroundStyle(Design.text.sekundaer).frame(width: 22)
            Text(t.name).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            if let n = app.sam.zaehler[t.quelle.id] { Chip.zaehler(n, groesse: .klein) }
            Image(systemName: "return").font(.system(size: 11)).foregroundStyle(Design.akzent).opacity(hervor ? 1 : 0)
        }
        .padding(.horizontal, Design.abstand.s).padding(.vertical, Design.abstand.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(hervor ? Design.akzentTint : Color.clear))
        .padding(.horizontal, Design.abstand.s)
        .contentShape(Rectangle())
    }

    private func oeffneSammlung(_ t: SammlungsTreffer) {
        app.zeigePalette = false
        seitenleisteOffen = true
        seitenleisteAbschnitt = SeitenleistenAbschnitt.sammlungen.rawValue
        app.sam.oeffne(t.quelle)
    }

    private func zeile(_ t: GlobalTreffer, hervor: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(t)).font(.system(size: 14, weight: .medium))
                .foregroundStyle(Design.text.sekundaer).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                    .lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Image(systemName: "square.stack.3d.up").font(.system(size: 9))
                    Text(t.boardName).lineLimit(1)
                    if !t.tags.isEmpty {
                        Text("· \(t.tags)").lineLimit(1).truncationMode(.tail)
                    }
                }
                .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
            }
            Spacer(minLength: 0)
            if t.boardID != app.aktivBoard {
                Chip("wechseln", stil: .akzent, groesse: .klein)
            }
            Image(systemName: "return").font(.system(size: 11))
                .foregroundStyle(Design.akzent).opacity(hervor ? 1 : 0)
        }
        .padding(.horizontal, Design.abstand.s).padding(.vertical, Design.abstand.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(hervor ? Design.akzentTint : Color.clear))
        .padding(.horizontal, Design.abstand.s)   // außen 8 + innen 8 = 16 wie die Abschnittsköpfe; die Markierung rückt ein und ist rund
        .contentShape(Rectangle())
    }

    /// Fußzeile: Tastenhinweise und – für den Suchtext – der Weg zurück auf die Leinwand (ausblenden, was nicht passt).
    private var fuss: some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            if let hinweis {   // Bedeutungssuche an, aber noch nicht (voll) einsatzbereit: sagen, warum „Ähnliche Bedeutung“ fehlt oder dünn ist
                Label(hinweis, systemImage: "info.circle").font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
            }
            HStack(spacing: Design.abstand.l) {
                Text("↑↓ wählen   ↩ springen   esc schließen")
                    .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                Spacer(minLength: 8)
                if !(treffer.isEmpty && !aehnliche.isEmpty) {   // der Filter kennt nur Wörter: bei reinen Bedeutungstreffern bliebe die Leinwand leer
                    Button { app.suchtext = app.paletteText; app.zeigePalette = false } label: {
                        Label("Auf Leinwand filtern", systemImage: "line.3.horizontal.decrease")
                            .font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent)
                    }
                    .buttonStyle(.plain)
                    .help("Nicht passende Karten der aktuellen Leinwand ausblenden (nur nach Wörtern, nicht nach Bedeutung)")
                }
            }
        }
        .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.s)
    }

    private func symbol(_ t: GlobalTreffer) -> String {
        switch t.kategorie {
        case .weblink: return "globe"
        case .ordnerExtern: return "folder.fill"
        default: return t.kategorie.symbol
        }
    }

    private func waehleMarkierten() {
        if markiert >= treffer.count, markiert - treffer.count < sammlungsTreffer.count {
            oeffneSammlung(sammlungsTreffer[markiert - treffer.count]); return
        }
        let ab = treffer.count + sammlungsTreffer.count
        if markiert >= ab, markiert - ab < aehnliche.count { app.springeZu(aehnliche[markiert - ab]); return }
        guard markiert < treffer.count else {
            if let erste = treffer.first { app.springeZu(erste) }
            return
        }
        app.springeZu(treffer[markiert])
    }
}

/// Ein Treffer des Abschnitts „Sammlungen“ der Schnellsuche.
private struct SammlungsTreffer {
    var quelle: SammlungsQuelle
    var name: String
    var symbol: String
}
