import SwiftUI

/// ⌘K-Schnellsuche: findet Objekte über ALLE Leinwände und die Karten aller Boards und springt
/// direkt dorthin (wechselt bei Bedarf Leinwand oder Board).
/// Die Ergebnisse stehen in benannten Abschnitten („Karten“, „Board-Karten“, „Sammlungen“, „Ähnliche Bedeutung“). Alle Treffer
/// bilden EINE Reihe (`abschnitte(…)`): Markierung, Pfeiltasten und Eingabetaste zählen darin – ein neuer Abschnitt ist ein Eintrag dort.
/// „Ähnliche Bedeutung“ gibt es nur bei eingeschalteter Bedeutungssuche (Einstellungen → Intelligenz & Datenschutz): Karten, die
/// dem Sinn nach passen, auch ohne gleiche Wörter – rangbasiert, ohne Prozentwerte, als letzter Abschnitt.
/// „Auf Leinwand filtern“ übernimmt den Suchtext als Filter der aktuellen Leinwand (Pille unter der Kopfleiste).
struct Schnellsuche: View {
    @EnvironmentObject var app: AppModell
    @FocusState private var fokus: Bool
    @State private var markiert = 0   // hervorgehobener Treffer (Pfeiltasten)
    @State private var leerZeigen = false   // „Keine Treffer“ erst nach der Such-Verzögerung, sonst blitzt es beim Tippen auf
    @State private var boardTreffer: [KanbanFundstelle] = []   // im Takt der Karten-Suche gerechnet, nicht bei jedem Hover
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
    static func abschnitte(imBoard: Bool, karten: [GlobalTreffer], boardKarten: [KanbanFundstelle], sammlungen: [SammlungsTreffer],
                           aehnliche: [GlobalTreffer], notizen: [NotizTreffer] = []) -> [SuchAbschnitt] {
        let leinwand = SuchAbschnitt(titel: "Karten", ziele: karten.map(SuchZiel.karte))
        let zettel = SuchAbschnitt(titel: "Notizen", ziele: notizen.map(SuchZiel.notiz))
        let brett = SuchAbschnitt(titel: "Board-Karten", ziele: boardKarten.map(SuchZiel.boardKarte))
        // Vorn steht, was man gerade vor sich hat: Dort öffnet die Eingabetaste dann die erste Karte.
        return ((imBoard ? [brett, leinwand, zettel] : [leinwand, zettel, brett]) + [
            SuchAbschnitt(titel: "Sammlungen", ziele: sammlungen.map(SuchZiel.sammlung)),
            SuchAbschnitt(titel: "Ähnliche Bedeutung", hilfe: "Karten, die dem Sinn nach passen – auch ohne gleiche Wörter",
                          ziele: aehnliche.map(SuchZiel.aehnlich)),
        ]).filter { !$0.ziele.isEmpty }
    }
    private var abschnitte: [SuchAbschnitt] {
        Self.abschnitte(imBoard: app.kanbanAktiv, karten: treffer, boardKarten: boardTreffer, sammlungen: sammlungsTreffer, aehnliche: aehnliche,
                        notizen: app.paletteNotizen)
    }
    private var ziele: [SuchZiel] { abschnitte.flatMap(\.ziele) }
    private var gesamt: Int { ziele.count }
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
                                hinweis: "Gesucht wird in Namen, Inhalten, Schlagworten und Notizen aller Leinwände"
                                    + (app.kanban.boards.isEmpty ? "" : " und in den Karten aller Boards")
                                    + (intelligenz.semantikAktiv && intelligenz.semantikModellDa != false ? " – auch nach ähnlicher Bedeutung." : "."),
                                groesse: .kompakt)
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
        .onChange(of: app.paletteNotizen) { _, _ in markiert = 0 }
        .task(id: app.paletteText) {
            leerZeigen = false
            if !hatText { zeigeBoardTreffer([]) }
            try? await Task.sleep(nanoseconds: 150_000_000)   // entprellt wie die Karten-Suche: beide Listen erscheinen zusammen
            guard !Task.isCancelled else { return }
            zeigeBoardTreffer(app.kanban.boards.sucheKarten(app.paletteText))
            try? await Task.sleep(nanoseconds: 300_000_000)   // zusammen 450 ms: die Karten-Suche braucht nach dem Entprellen ihre Zeit
            guard !Task.isCancelled else { return }            // abgebrochen (weiter getippt): der Leerzustand blitzt nicht auf
            leerZeigen = true
        }
        .hoverAnimation(value: leerZeigen)
    }

    private var feld: some View {
        HStack(spacing: Design.abstand.m) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
                .foregroundStyle(Design.text.sekundaer)
            TextField(app.kanban.boards.isEmpty ? "Über alle Leinwände finden – Name, Inhalt, Schlagwort …" : "Leinwände und Boards durchsuchen …",
                      text: Binding(get: { app.paletteText }, set: { app.paletteText = $0 }))
                .textFieldStyle(.plain).font(Design.font(17))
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
        let abschnitte = self.abschnitte
        let anzahl = abschnitte.reduce(0) { $0 + $1.ziele.count }
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    ForEach(Array(abschnitte.enumerated()), id: \.element.titel) { nr, a in
                        abschnitt(a, ab: abschnitte.prefix(nr).reduce(0) { $0 + $1.ziele.count })
                    }
                }
            }
            .frame(maxHeight: min(CGFloat(anzahl) * 50 + 34 * CGFloat(abschnitte.count), 400))
            .onChange(of: markiert) { _, neu in withAnimation(reduziert ? nil : Design.bewegung.hover) { proxy.scrollTo(neu, anchor: .center) } }
        }
    }

    /// Ein benannter Abschnitt der Ergebnisliste; `ab` ist die laufende Nummer des ersten Treffers (für Pfeiltasten und Markierung).
    private func abschnitt(_ a: SuchAbschnitt, ab: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(a.titel).font(Design.schrift.mikro.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
                Chip.zaehler(a.ziele.count, groesse: .klein)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Design.abstand.l).padding(.top, Design.abstand.s).padding(.bottom, Design.abstand.xs)
            .help(a.hilfe)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(a.ziele.enumerated()), id: \.element.id) { i, ziel in
                zeile(ziel, hervor: ab + i == markiert)
                    .id(ab + i)
                    .onTapGesture { oeffne(ziel) }
                    .onHover { if $0 { markiert = ab + i } }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(ab + i == markiert ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    @ViewBuilder private func zeile(_ ziel: SuchZiel, hervor: Bool) -> some View {
        switch ziel {
        case .karte(let t), .aehnlich(let t):   // von einem Board aus ist jede Leinwand ein Wechsel
            ergebnisZeile(symbol: symbol(t), name: t.name, ortSymbol: "square.stack.3d.up", ort: t.boardName, zusatz: t.tags,
                          wechsel: app.kanbanAktiv || t.boardID != app.aktivBoard, hervor: hervor)
        case .notiz(let n):
            ergebnisZeile(symbol: n.zettel ? "note.text" : "textformat", name: n.titel, ortSymbol: "square.stack.3d.up", ort: n.boardName,
                          zusatz: n.fundzeile(app.paletteText), wechsel: app.kanbanAktiv || n.boardID != app.aktivBoard, hervor: hervor)
        case .boardKarte(let f):
            ergebnisZeile(symbol: "rectangle.split.3x1", name: f.karte.titel.isEmpty ? "Ohne Titel" : f.karte.titel,
                          ortSymbol: nil, ort: f.boardName, zusatz: f.spalte, wechsel: f.board != app.aktivesKanban, hervor: hervor)
        case .sammlung(let t):
            sammlungsZeile(t, hervor: hervor)
        }
    }

    private func oeffne(_ ziel: SuchZiel) {
        switch ziel {
        case .karte(let t), .aehnlich(let t): app.springeZu(t)
        case .notiz(let n): app.springeZu(n)
        case .boardKarte(let f):
            app.zeigePalette = false
            app.zeigeKarte(board: f.board, karte: f.karte.id)
        case .sammlung(let t): oeffneSammlung(t)
        }
    }

    private func zeigeBoardTreffer(_ neu: [KanbanFundstelle]) {
        guard neu != boardTreffer else { return }
        boardTreffer = neu
        markiert = 0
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
        app.verlasseKanban()   // Sammlungen gehören zur Leinwand: sonst öffnete sie sich unsichtbar hinter dem Board
        seitenleisteOffen = true
        seitenleisteAbschnitt = SeitenleistenAbschnitt.sammlungen.rawValue
        app.sam.oeffne(t.quelle)
    }

    private func ergebnisZeile(symbol: String, name: String, ortSymbol: String?, ort: String, zusatz: String, wechsel: Bool,
                               hervor: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .foregroundStyle(Design.text.sekundaer).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                    .lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    if let ortSymbol { Image(systemName: ortSymbol).font(.system(size: 9)) }
                    Text(ort).lineLimit(1)
                    if !zusatz.isEmpty {
                        Text("· \(zusatz)").lineLimit(1).truncationMode(.tail)
                    }
                }
                .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
            }
            Spacer(minLength: 0)
            if wechsel {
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
                // Der Filter kennt nur Wörter der Leinwand: bei reinen Bedeutungs- oder Board-Treffern bliebe sie leer, und im Board
                // änderte er unsichtbar die verdeckte Leinwand.
                if !app.kanbanAktiv && !(treffer.isEmpty && !(aehnliche.isEmpty && boardTreffer.isEmpty)) {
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
        case .weblink: return Eintrag.istMailAdresse(t.pfad) ? "envelope" : "globe"
        case .ordnerExtern: return "folder.fill"
        default: return t.kategorie.symbol
        }
    }

    private func waehleMarkierten() {
        let alle = ziele
        guard !alle.isEmpty else { return }
        oeffne(alle[alle.indices.contains(markiert) ? markiert : 0])
    }
}

/// Ein wählbares Ziel der Schnellsuche.
enum SuchZiel: Identifiable {
    case karte(GlobalTreffer), aehnlich(GlobalTreffer), boardKarte(KanbanFundstelle), sammlung(SammlungsTreffer), notiz(NotizTreffer)
    var id: String {
        switch self {
        case .karte(let t): return "k\(t.id)"
        case .aehnlich(let t): return "a\(t.id)"
        case .boardKarte(let f): return "b" + f.id
        case .sammlung(let t): return "s" + t.quelle.id
        case .notiz(let n): return "n\(n.id)"
        }
    }
}

struct SuchAbschnitt {
    let titel: String
    var hilfe = ""
    let ziele: [SuchZiel]
}

/// Ein Treffer des Abschnitts „Sammlungen“ der Schnellsuche.
struct SammlungsTreffer {
    var quelle: SammlungsQuelle
    var name: String
    var symbol: String
}
