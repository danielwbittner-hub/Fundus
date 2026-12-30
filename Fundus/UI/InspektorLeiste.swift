import SwiftUI

/// Schwebender Inspektor – erscheint unter der Kopfleiste, sobald Objekte ausgewählt sind. Der Inhalt steht in Gruppen mit
/// kleinem Abschnittskopf (`InspektorGruppe`): Format, Farbe, Schlagworte, Symbol … Neue Gruppen („Vorschläge“, „Beschreibung“,
/// „Versionen“) hängen sich einfach als weitere `InspektorGruppe` in die jeweilige Leiste ein.
struct InspektorLeiste: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        Group {
            if app.markierung.count > 1 {
                OrdnenLeiste()
            } else {
                switch app.auswahl {
                case .notiz(let id): notizLeiste(id)
                case .ordner(let id): ordnerLeiste(id)
                case .karte(let id): karteLeiste(id)
                default: EmptyView()
                }
            }
        }
    }

    @ViewBuilder private func karteLeiste(_ id: Int) -> some View {
        if let e = app.eintraege.first(where: { $0.id == id }) {
            InspektorRahmen(unten: { VorschlagsZeile(modell: app.intelligenz, karte: e) }) {
                InspektorGruppe(titel: "Schlagworte") { TagWerkstatt(id: id, tags: e.tagListe) }
                // Web-Links lassen sich zusätzlich einfärben.
                if e.istWeblink {
                    Trenner(.vertical, laenge: 28)
                    InspektorGruppe(titel: "Farbe") {
                        FarbWahl(aktuell: Design.linkFarbe(hex: e.farbhex)) { app.setzeKarteFarbhex(id, $0) }
                    }
                }
                Trenner(.vertical, laenge: 28)
                // Kommentar und Symbol in einer Gruppe: eine eigene schöbe bei 900 pt Fensterbreite „Versionen“ aus dem Bild.
                // Web-Links haben ihren Kommentar in „Link bearbeiten“, Kanban-Karten keinen.
                let mitKommentar = !e.istWeblink && !e.istKanban
                InspektorGruppe(titel: mitKommentar ? "Karte" : "Symbol") {
                    HStack(spacing: Design.abstand.xs) {
                        if mitKommentar { KommentarKnopf(id: id, kommentar: e.kommentar).id(id) }
                        SymbolSteuer(symbol: e.symbol, farbe: Design.linkFarbe(hex: e.farbhex)) { app.setzeKarteSymbol(id, $0) }
                    }
                }
                VersionenGruppe(sam: app.sam, id: id)
            }
        }
    }

    @ViewBuilder private func notizLeiste(_ id: Int) -> some View {
        if let n = app.notizen.first(where: { $0.id == id }) {
            InspektorRahmen {
                InspektorGruppe(titel: "Stil") { StilWahl(stil: n.stil) { app.setzeNotizStil(id, $0) } }
                Trenner(.vertical, laenge: 28)
                InspektorGruppe(titel: "Format") { FormatWahl() }
                Trenner(.vertical, laenge: 28)
                if n.zettel {
                    // Zettel: kräftige Füllfarbe (+ eigener Wähler).
                    InspektorGruppe(titel: "Farbe") {
                        FarbWahl(palette: Design.objektFarben, aktuell: Design.farbe(index: n.farbe, hex: n.farbhex)) {
                            app.setzeNotizFarbhex(id, $0)
                        }
                    }
                } else {
                    // Freies Textfeld/Überschrift: nur Textfarben, die in Hell und Dunkel lesbar bleiben.
                    InspektorGruppe(titel: "Textfarbe") {
                        FarbWahl(palette: Design.textPastell, namen: Design.textNamen, eigeneFarbe: false,
                                 aktuell: Design.notizTextFarbe(farbe: n.farbe, hex: n.farbhex)) {
                            app.setzeNotizFarbhex(id, $0)
                        }
                    }
                }
                Trenner(.vertical, laenge: 28)
                InspektorGruppe(titel: "Symbol") {
                    SymbolSteuer(symbol: n.symbol,
                                 farbe: n.zettel ? Design.farbe(index: n.farbe, hex: n.farbhex) : Design.akzent) {
                        app.setzeNotizSymbol(id, $0)
                    }
                }
            }
        }
    }

    @ViewBuilder private func ordnerLeiste(_ id: Int) -> some View {
        if let o = app.ordnerListe.first(where: { $0.id == id }) {
            InspektorRahmen {
                InspektorGruppe(titel: "Mappenfarbe") {
                    FarbWahl(aktuell: Design.farbe(index: o.farbe, hex: o.farbhex)) { app.setzeOrdnerFarbhex(id, $0) }
                }
                Trenner(.vertical, laenge: 28)
                InspektorGruppe(titel: "Symbol") {
                    SymbolSteuer(symbol: o.symbol, farbe: Design.farbe(index: o.farbe, hex: o.farbhex)) {
                        app.setzeOrdnerSymbol(id, $0)
                    }
                }
            }
        }
    }
}

/// Gemeinsamer Rahmen aller Inspektor-Varianten: ein schwebendes Paneel (dichtes Material, damit Text und Felder gut lesbar
/// bleiben); die Gruppen stehen nebeneinander, getrennt durch feine Linien. Das Paneel misst sich am Inhalt, höchstens `Chrome.inspektorBreite`.
private struct InspektorRahmen<Inhalt: View, Unten: View>: View {
    @ViewBuilder let unten: () -> Unten
    @ViewBuilder let inhalt: () -> Inhalt

    init(@ViewBuilder unten: @escaping () -> Unten, @ViewBuilder inhalt: @escaping () -> Inhalt) {
        self.unten = unten; self.inhalt = inhalt
    }

    var body: some View {
        let zeile = HStack(alignment: .bottom, spacing: Design.abstand.m) { inhalt() }
            .padding(.horizontal, Design.abstand.m).padding(.vertical, Design.abstand.s)
        // Reicht die Breite nicht (viele Schlagworte, schmales Fenster), scrollt die Zeile – das Paneel wird nie breiter als der Platz.
        // `unten`: eine zweite Zeile im selben Paneel (Vorschläge, Beschreibung), die nur erscheint, wenn sie etwas zeigt.
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                zeile
                // Der weiche Rand (so breit wie das Polster der Zeile) zeigt, dass es weitergeht – eine Bildlaufleiste gibt es hier nicht.
                ScrollView(.horizontal, showsIndicators: false) { zeile }
                    .kantenAusblendung(.horizontal, breite: Design.abstand.m)
            }
            unten()
        }
            .paneel(radius: Design.radius.karte, dicht: true)
            .chromeFlaeche("inspektor")
            .frame(maxWidth: Chrome.inspektorBreite)   // erst nach dem Paneel: es schmiegt sich an den Inhalt, nur die Obergrenze gilt
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

extension InspektorRahmen where Unten == EmptyView {
    init(@ViewBuilder inhalt: @escaping () -> Inhalt) { self.init(unten: { EmptyView() }, inhalt: inhalt) }
}

/// Farbkreise (+ optional eigener Farbwähler). Der gewählte Kreis trägt einen Ring in Textfarbe (in Hell und Dunkel sichtbar).
struct FarbWahl: View {
    var palette: [Color] = Design.objektFarben
    /// Namen zu `palette` (Tooltip, VoiceOver) – gleiche Reihenfolge.
    var namen: [String] = Design.objektNamen
    var eigeneFarbe: Bool = true
    let aktuell: Color
    let setzen: (String) -> Void
    @State private var eigen: Color = .white

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(palette.enumerated()), id: \.offset) { i, c in
                let gewaehlt = c.hexString == aktuell.hexString
                Button { setzen(c.hexString) } label: {   // ein echter Knopf: per Tab erreichbar (nicht nur per Klick)
                    Circle()
                        .fill(c)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(Design.kontur, lineWidth: 1))
                        .padding(3)
                        .overlay(Circle().strokeBorder(Design.text.primaer, lineWidth: 1.5).opacity(gewaehlt ? 1 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .contentShape(.focusEffect, Circle())
                .help(name(i))
                .accessibilityLabel(name(i))
                .accessibilityAddTraits(gewaehlt ? .isSelected : [])
            }
            if eigeneFarbe {
                Trenner(.vertical, laenge: 18).padding(.horizontal, 2)
                ColorPicker("Eigene Farbe", selection: $eigen, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()   // die Pille des Systems misst sich selbst; ein fester Rahmen griff nicht
                    // `onAppear` setzt `eigen` auf die aktuelle Farbe – das darf nichts speichern (gemessen: schrieb beim bloßen Öffnen
                    // des Inspektors `farbhex` in die Datenbank und legte einen Undo-Schritt an).
                    .onChange(of: eigen) { _, c in if c.hexString != aktuell.hexString { setzen(c.hexString) } }
                    .help("Eigene Farbe")
            }
        }
        .onAppear { eigen = aktuell }
        // Anderes Objekt gewählt: der Wähler zeigt dessen Farbe, nicht die des vorigen (schreibt nichts – s. o.).
        .onChange(of: aktuell.hexString) { _, neu in if eigen.hexString != neu { eigen = aktuell } }   // nur bei fremder Farbe: eigenes Ziehen im Farbfeld bliebe sonst nicht stetig
    }

    private func name(_ i: Int) -> String { i < namen.count ? namen[i] : "Farbe \(i + 1)" }
}

/// Mehrfachauswahl: die „Ordnen“-Leiste – In Mappe fassen, Ausrichten, Verteilen, Raster, Paket.
struct OrdnenLeiste: View {
    @EnvironmentObject var app: AppModell

    private var anzahl: Int { app.markierung.count }
    private var karten: [Int] { app.markierung.compactMap { if case .karte(let id) = $0 { return id }; return nil } }
    @State private var schlagwort = ""

    var body: some View {
        InspektorRahmen {
            InspektorGruppe(titel: "Auswahl") {
                Chip.zaehler(anzahl, stil: .akzent).padding(.horizontal, 2)
                knopf("rectangle.3.group", "In Mappe fassen") { app.markierungInMappe() }
            }
            if !karten.isEmpty {
                Trenner(.vertical, laenge: 28)
                InspektorGruppe(titel: "Karten") {
                    TextField("+ Schlagwort", text: $schlagwort)
                        .textFieldStyle(.plain).font(Design.schrift.text)
                        .onSubmit {
                            app.fuegeTags(Eintrag.zerlegeTags(schlagwort), an: karten)
                            schlagwort = ""
                        }
                        .padding(.horizontal, Design.abstand.m).frame(width: 118, height: 28)
                        .background(Kapsel().fill(Design.hoverFlaeche))
                        .help("Schlagwort an alle markierten Karten hängen (↩)")
                        .accessibilityLabel("Schlagwort an alle markierten Karten")
                    MenueKnopf(symbol: "bell", titel: "Wiedervorlage für alle markierten Karten") {
                        WiedervorlageWahl(app: app, ids: karten, mitDatum: app.eintraege.contains { karten.contains($0.id) && $0.wiedervorlage != nil })
                    }
                }
            }
            Trenner(.vertical, laenge: 28)
            InspektorGruppe(titel: "Ausrichten") {
                knopf("align.horizontal.left", "Links ausrichten") { app.richteAus(.links) }
                knopf("align.horizontal.center", "Horizontal zentrieren") { app.richteAus(.mitteH) }
                knopf("align.horizontal.right", "Rechts ausrichten") { app.richteAus(.rechts) }
                knopf("align.vertical.top", "Oben ausrichten") { app.richteAus(.oben) }
                knopf("align.vertical.center", "Vertikal zentrieren") { app.richteAus(.mitteV) }
                knopf("align.vertical.bottom", "Unten ausrichten") { app.richteAus(.unten) }
            }
            Trenner(.vertical, laenge: 28)
            InspektorGruppe(titel: "Verteilen") {
                knopf("arrow.left.and.right", "Waagerecht verteilen", aus: anzahl < 3) { app.verteile(waagerecht: true) }
                knopf("arrow.up.and.down", "Senkrecht verteilen", aus: anzahl < 3) { app.verteile(waagerecht: false) }
            }
            Trenner(.vertical, laenge: 28)
            InspektorGruppe(titel: "Raster") {
                knopf("grid", "Am Raster einrasten") { app.raste() }
                knopf("square.grid.3x3", "Als Gitter anordnen") { app.ordneMarkierungAlsRaster() }
            }
            Trenner(.vertical, laenge: 28)
            InspektorGruppe(titel: "Export") {
                knopf("shippingbox", "Auswahl als Paket exportieren …") { app.exportierePaket(nurAuswahl: true) }
            }
        }
    }

    private func knopf(_ symbol: String, _ titel: String, aus: Bool = false, _ aktion: @escaping () -> Void) -> some View {
        IconKnopf(symbol: symbol, titel: titel, aktion: aktion).disabled(aus)
    }
}

/// Schlagwort-Editor für eine Karte: vorhandene Tags als entfernbare Chips plus ein Feld zum Hinzufügen. Klick auf einen
/// Chip filtert die Leinwand danach. Viele Tags scrollen waagerecht (die Leiste bleibt in ihrer Breite).
struct TagWerkstatt: View {
    @EnvironmentObject var app: AppModell
    let id: Int
    let tags: [String]
    @State private var entwurf = ""
    @State private var chipsGroesse = CGSize.zero
    @FocusState private var fokus: Bool

    var body: some View {
        HStack(spacing: Design.abstand.xs) {
            if !tags.isEmpty {
                // Die Chips bestimmen die Breite (höchstens 260), darüber scrollt die Reihe.
                ScrollView(.horizontal, showsIndicators: false) { chips.misst($chipsGroesse) }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: chipsGroesse.width > 0 ? min(chipsGroesse.width, 260) : nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("+ Schlagwort", text: $entwurf)
                .textFieldStyle(.plain).font(Design.schrift.text)
                .focused($fokus).onSubmit(hinzufuegen)
                .padding(.horizontal, Design.abstand.m).frame(width: 106, height: 28)
                .background(Kapsel().fill(Design.hoverFlaeche))
                .accessibilityLabel("Schlagwort hinzufügen")
        }
        // Schnellaktion „Tag“ auf der Karte: wählt sie aus (der Inspektor erscheint) und setzt den Cursor in dieses Feld.
        .onAppear(perform: fokussiere)
        .onChange(of: app.fokusSchlagwort) { _, _ in fokussiere() }
        .onChange(of: id) { _, _ in entwurf = "" }   // eine halb getippte Eingabe gehört zur vorigen Karte
    }

    private func fokussiere() {
        guard app.fokusSchlagwort == id else { return }
        app.fokusSchlagwort = nil
        DispatchQueue.main.async { fokus = true }
    }

    private var chips: some View {
        HStack(spacing: Design.abstand.xs) {
            ForEach(tags, id: \.self) { t in
                HStack(spacing: 0) {
                    Button { app.filtereNachTag(t) } label: {
                        Text(t).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent)
                    }
                    .buttonStyle(.plain)
                    Button { app.entferneTag(id, t) } label: {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Design.akzent)
                            .frame(width: 20, height: 24).contentShape(Rectangle())   // die Glyphe ist 8 pt klein, getroffen wird eine 20 × 24-Fläche
                    }
                    .buttonStyle(.plain).accessibilityLabel("Schlagwort „\(t)“ entfernen")
                }
                .padding(.leading, Design.abstand.s).padding(.trailing, 2).frame(height: 24)
                .background(Kapsel().fill(Design.akzentTint))
                .fixedSize()
                .help("Klick filtert nach „\(t)“ · ✕ entfernt")
            }
        }
    }

    private func hinzufuegen() {
        let neu = Eintrag.zerlegeTags(entwurf)
        if !neu.isEmpty { app.gebuendelt { for t in neu { app.fuegeTag(id, t) } } }   // „a b c“ ist ein Schritt, nicht drei
        entwurf = ""
        fokus = true
    }
}

/// Eigener Kommentar einer Karte: steht unter ihrem Namen und wird bei der Suche gefunden. In der Leiste nur ein Knopf – ein festes
/// Feld schob „Versionen“ aus dem Bild; das Schreibfeld hat dafür mehrere Zeilen. `.id(id)` am Aufrufer: je Karte ein eigener Knopf.
struct KommentarKnopf: View {
    @EnvironmentObject var app: AppModell
    let id: Int
    let kommentar: String
    @State private var offen = false

    var body: some View {
        IconKnopf(symbol: kommentar.isEmpty ? "text.bubble" : "text.bubble.fill",
                  titel: kommentar.isEmpty ? "Kommentar schreiben" : kommentar) { offen.toggle() }
            .accessibilityLabel("Kommentar der Karte")
            .popover(isPresented: $offen, arrowEdge: .bottom) {
                KommentarEditor(id: id, kommentar: kommentar) { offen = false }.environmentObject(app)
            }
            // macOS setzt die Tastatur nach dem Schließen ins Schlagwort-Feld, ⌘Z liefe dort ins Leere. Nur dann geben wir sie frei –
            // wer in die Suche, einen Zettel oder selbst in das Feld geklickt hat, behält sie.
            .onChange(of: offen) { _, auf in
                guard !auf else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    guard let f = app.fensterBezug.fenster,
                          let feld = (f.firstResponder as? NSTextView)?.delegate as? NSTextField,
                          (feld.placeholderString ?? feld.placeholderAttributedString?.string) == "+ Schlagwort",
                          !feld.bounds.contains(feld.convert(f.mouseLocationOutsideOfEventStream, from: nil))
                    else { return }
                    f.makeFirstResponder(nil)
                }
            }
    }
}

/// Gesichert bei ↩ und beim Schließen – nur selbst Getipptes, sonst schriebe ein veraltetes Feld über einen neueren Kommentar.
private struct KommentarEditor: View {
    @EnvironmentObject var app: AppModell
    let id: Int
    let kommentar: String
    let fertig: () -> Void
    @State private var entwurf = ""
    @State private var geaendert = false
    @FocusState private var fokus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            TextField("Kommentar …", text: Binding(get: { entwurf }, set: { entwurf = $0; geaendert = true }), axis: .vertical)
                .lineLimit(3...8).textFieldStyle(.roundedBorder).font(Design.schrift.text)
                .focused($fokus)
                .onSubmit { sichere(); fertig() }
                .accessibilityLabel("Kommentar der Karte")
            Text("Steht unter dem Namen der Karte und wird bei der Suche gefunden. ↩ sichert, ⌥↩ neue Zeile.")
                .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Design.abstand.m).frame(width: 300)
        .onAppear { entwurf = kommentar; fokus = true }
        .onDisappear(perform: sichere)
    }

    private func sichere() {
        guard geaendert else { return }
        geaendert = false
        app.setzeKartenKommentar(id, entwurf.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Kompakte, nicht-editierbare Tag-Chips (auf den Karten). Klick filtert. Reicht die Breite nicht, zeigt die Reihe weniger Chips
/// (der Rest als „+N“) statt einen Chip bis auf zwei Buchstaben zu kürzen; erst der einzelne Chip darf mit „…“ kürzen.
struct TagChips: View {
    @EnvironmentObject var app: AppModell
    let tags: [String]
    var maximal = 3

    var body: some View {
        ViewThatFits(in: .horizontal) {
            reihe(min(maximal, tags.count), kuerzbar: false)
            reihe(min(2, maximal, tags.count), kuerzbar: false)
            reihe(1, kuerzbar: true)
        }
    }

    private func reihe(_ k: Int, kuerzbar: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(tags.prefix(k), id: \.self) { t in
                Chip(t, stil: .akzent, groesse: .klein)
                    .fixedSize(horizontal: !kuerzbar, vertical: false)
                    .onTapGesture { app.filtereNachTag(t) }
                    .help("Nach „\(t)“ filtern")
            }
            if tags.count > k {
                Text("+\(tags.count - k)")
                    .font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                    .fixedSize()
            }
        }
    }
}

/// Formatierung für Notiztexte: Fett, Kursiv, Aufzählung, Checkliste.
/// Setzt die Notiz in den Bearbeiten-Modus und reicht den Befehl an den Editor.
struct FormatWahl: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        HStack(spacing: 2) {
            knopf("bold", "Fett  (**…**)", .fett)
            knopf("italic", "Kursiv  (*…*)", .kursiv)
            knopf("list.bullet", "Aufzählung", .liste)
            knopf("checklist", "Checkliste zum Abhaken", .checkliste)
        }
    }

    private func knopf(_ symbol: String, _ hilfe: String, _ f: NotizFormat) -> some View {
        IconKnopf(symbol: symbol, titel: hilfe) { app.formatiereNotiz(f) }
    }
}

/// Überschriften-Stile H1 / H2 / H3 / Text: segmentiert, der gewählte Stil trägt den Akzent-Tint.
struct StilWahl: View {
    let stil: Int
    let setzen: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            knopf("H1", "Überschrift 1", 2)
            knopf("H2", "Überschrift 2", 1)
            knopf("H3", "Überschrift 3", 3)
            knopf("Text", "Fließtext", 0)
        }
    }

    private func knopf(_ titel: String, _ hilfe: String, _ wert: Int) -> some View {
        StilKnopf(titel: titel, hilfe: hilfe, aktiv: stil == wert) { setzen(wert) }
    }
}

private struct StilKnopf: View {
    let titel: String
    let hilfe: String
    let aktiv: Bool
    let aktion: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: aktion) {
            Text(titel)
                .font(Design.schrift.text.weight(.semibold))
                .foregroundStyle(aktiv ? Design.akzent : (hover ? Design.text.primaer : Design.text.sekundaer))
                .padding(.horizontal, Design.abstand.s).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
                    .fill(aktiv ? Design.akzentTint : (hover ? Design.hoverFlaeche : Color.clear)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .help(hilfe)
        .accessibilityLabel(hilfe)
        .accessibilityAddTraits(aktiv ? .isSelected : [])
    }
}
