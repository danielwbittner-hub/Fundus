import SwiftUI

// Die Seitenleisten-Abschnitte „Sammlungen“ und „Aktivität“ (Zustand: `SammlungenModell`). Alles schmal gehalten: die Leiste ist
// `Chrome.seitenleisteBreite` breit, Listen scrollen mit weichem Rand, lange Listen laden ihre Zeilen erst beim Sichtbarwerden.

/// Eine Karte in einer Ergebnisliste oder der Zeitleiste: Miniatur, Name, darunter Leinwand und Typ. Klick springt zur Karte.
struct SammlungsKartenZeile: View {
    @EnvironmentObject var app: AppModell
    let karte: SammlungKarte
    let vorschau: String?
    @State private var hover = false

    private var kategorie: Kategorie { Kategorie(rawValue: karte.kategorie) ?? .sonstiges }
    private var typ: String { karte.endung.isEmpty ? kategorie.kurzname : karte.endung.uppercased() }
    private var untertitel: String { karte.leinwand.isEmpty ? typ : "\(karte.leinwand) · \(typ)" }

    var body: some View {
        Button { app.sam.springe(karte) } label: {
            HStack(spacing: Design.abstand.s) {
                miniatur
                VStack(alignment: .leading, spacing: 1) {
                    Text(karte.name).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.text.primaer)
                        .lineLimit(1).truncationMode(.middle)
                    Text(untertitel).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                        .lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 0)
                if karte.defekt {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(Design.status.warnung)
                        .accessibilityLabel("Datei fehlt")
                }
            }
            .padding(.horizontal, Design.abstand.xs).frame(height: Chrome.kartenZeileHoehe)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(hover ? Design.hoverFlaeche : Color.clear))
            .contentShape(Rectangle())
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .help("Zur Karte springen")
        .accessibilityLabel("\(karte.name), \(untertitel)")
        .accessibilityHint("Springt zur Karte")
    }

    @ViewBuilder private var miniatur: some View {
        let form = RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous)
        Group {
            if let vo = app.vorschauOrdner, let v = vorschau, let bild = VorschauCache.shared.bild(ordner: vo, name: v) {
                Image(nsImage: bild).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: kategorie.symbol).font(.system(size: 12)).foregroundStyle(Design.text.sekundaer)
            }
        }
        .frame(width: Chrome.miniaturKante, height: Chrome.miniaturKante)
        .background(Design.hoverFlaeche)
        .clipShape(form)
        .overlay(form.strokeBorder(Design.kontur, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

// MARK: - Sammlungen

/// Abschnitt „Sammlungen“: die Liste (eigene und Vorlagen) – oder, nach einem Klick, die Ergebnisse einer Sammlung.
struct SammlungenAbschnitt: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var sam: SammlungenModell

    var body: some View {
        Group {
            if let q = sam.offen, let d = sam.beschreibung(q) { SammlungsErgebnis(sam: sam, beschreibung: d) } else { liste }
        }
        .task(id: sam.stand) { await sam.ladeListe(); await sam.ladeErgebnis() }
    }

    private var liste: some View {
        VStack(alignment: .leading, spacing: 2) {
            if sam.gespeichert.isEmpty {
                VStack(alignment: .leading, spacing: Design.abstand.xs) {
                    Text("Noch keine eigene Sammlung. Lege eine an oder übernimm eine Vorlage.")
                        .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                        .fixedSize(horizontal: false, vertical: true)
                    // Untereinander: die Seitenleiste ist schmal, nebeneinander würde der erste Knopf zur hohen Säule
                    Button { sam.neueSammlung() } label: { Label("Neue Sammlung …", systemImage: "plus").lineLimit(1) }
                        .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                    Menu("Vorlage übernehmen") {
                        ForEach(SammlungVorlagen.alle) { v in Button(v.name) { sam.uebernimm(v) } }
                    }
                    .menuStyle(.button).fixedSize()
                    .help("Legt eine der mitgelieferten Vorlagen als eigene Sammlung an; du kannst sie danach ändern")
                }
                .padding(.horizontal, Design.abstand.s).padding(.vertical, Design.abstand.xs)
            } else {
                ForEach(sam.gespeichert) { s in
                    SammlungsZeile(symbol: s.symbol, name: s.name, anzahl: sam.zaehler[SammlungsQuelle.gespeichert(s.id).id],
                                   unlesbar: s.abfrage == .trifftNie, aktion: { sam.oeffne(.gespeichert(s.id)) }, menue: { menue(s) })
                        .contextMenu { menue(s) }
                }
            }
            AbschnittsKopf(titel: "Vorlagen").padding(.horizontal, Design.abstand.s).padding(.top, Design.abstand.xs)
            ForEach(SammlungVorlagen.alle) { v in
                SammlungsZeile(symbol: v.symbol, name: v.name, anzahl: sam.zaehler[SammlungsQuelle.vorlage(v.schluessel).id],
                               aktion: { sam.oeffne(.vorlage(v.schluessel)) },
                               menue: { Button("Als eigene Sammlung übernehmen") { sam.uebernimm(v) } })
                    .contextMenu { Button("Als eigene Sammlung übernehmen") { sam.uebernimm(v) } }
            }
        }
    }

    @ViewBuilder private func menue(_ s: Sammlung) -> some View {
        Button("Bearbeiten …") { sam.bearbeite(s) }
        Button("Duplizieren") { sam.dupliziere(s) }
            .disabled(s.abfrage == .trifftNie)
        Divider()
        Button("Nach oben") { sam.verschiebe(s, um: -1) }.disabled(sam.gespeichert.first?.id == s.id)
        Button("Nach unten") { sam.verschiebe(s, um: 1) }.disabled(sam.gespeichert.last?.id == s.id)
        Divider()
        Button("Löschen …", role: .destructive) { app.sammlungLoeschKandidat = s }
    }
}

/// Eine Zeile der Sammlungen-Liste: Symbol, Name, Trefferzähler.
private struct SammlungsZeile<Menue: View>: View {
    let symbol: String
    let name: String
    let anzahl: Int?
    var unlesbar = false
    let aktion: () -> Void
    @ViewBuilder let menue: () -> Menue   // dieselben Befehle wie im Kontextmenü, beim Überfahren als „⋯“ sichtbar (auch ohne Rechtsklick auffindbar)
    @State private var hover = false

    var body: some View {
        Button(action: aktion) {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: symbol.isEmpty ? "tray.full" : symbol).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Design.text.sekundaer).frame(width: 16)
                Text(name).font(Design.schrift.text).foregroundStyle(Design.text.primaer).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if unlesbar {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(Design.status.warnung)
                        .help("Die Regel dieser Sammlung ist nicht lesbar – sie trifft keine Karte.")
                } else if let anzahl {
                    Text("\(anzahl)").font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)   // schlicht: die Kapsel kostet Platz für den Namen
                        .opacity(hover ? 0 : 1)
                }
            }
            .padding(.horizontal, Design.abstand.s).frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(hover ? Design.hoverFlaeche : Color.clear))
            .contentShape(Rectangle())
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if hover {
                Menu { menue() } label: { Image(systemName: "ellipsis").font(.system(size: 11, weight: .semibold)).foregroundStyle(Design.text.sekundaer).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .padding(.trailing, Design.abstand.xs)
                    .help("Mehr: bearbeiten, duplizieren, sortieren, löschen (bei Vorlagen: als eigene Sammlung übernehmen)")
                    .accessibilityLabel("Mehr zu „\(name)“")
            }
        }
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
        .help(name)
        .accessibilityLabel(anzahl.map { "\(name), \(SammlungenModell.kartenText($0))" } ?? name)
    }
}

/// Ergebnisse einer Sammlung: Kopf mit Zurück, Name und Zähler, die Aktion „Auf Leinwand hervorheben“ und die Kartenliste.
private struct SammlungsErgebnis: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var sam: SammlungenModell
    let beschreibung: SammlungenModell.Beschreibung

    var body: some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            HStack(spacing: Design.abstand.xs) {
                IconKnopf(symbol: "chevron.left", titel: "Zurück zu den Sammlungen", groesse: .klein) { sam.oeffne(nil) }
                Text(beschreibung.name).font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                    .lineLimit(1).truncationMode(.tail).help(beschreibung.name)
                Spacer(minLength: 0)
                Chip.zaehler(sam.ergebnisGesamt, groesse: .klein)
            }
            Button { Task { await sam.schalteHervorhebung() } } label: {
                Label(app.hervorhebung == nil ? "Hervorheben" : "Hervorhebung beenden", systemImage: "scope")
                    .lineLimit(1).frame(maxWidth: .infinity)
            }
            .buttonStyle(.fundus(.sekundaer, groesse: .klein))
            .disabled(sam.ergebnisGesamt == 0 && app.hervorhebung == nil)
            .help(app.hervorhebung == nil ? "Auf Leinwand hervorheben: Die übrigen Karten dieser Leinwand werden abgedunkelt (Esc beendet das)" : "Hervorhebung beenden (Esc)")
            .accessibilityLabel(app.hervorhebung == nil ? "Auf Leinwand hervorheben" : "Hervorhebung beenden")
            if sam.ergebnis.isEmpty {
                LeerZustand(symbole: [beschreibung.symbol.isEmpty ? "tray.full" : beschreibung.symbol], titel: "Keine Karten",
                            hinweis: "Zu dieser Sammlung passt noch nichts.", groesse: .kompakt)
                    .frame(maxWidth: .infinity).padding(.top, Design.abstand.l)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 2) {
                        ForEach(sam.ergebnis) { k in SammlungsKartenZeile(karte: k, vorschau: sam.vorschauNamen[k.id]) }
                        if sam.ergebnisGesamt > sam.ergebnis.count {
                            Text("… und \(sam.ergebnisGesamt - sam.ergebnis.count) weitere")
                                .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                                .padding(.horizontal, Design.abstand.s).padding(.vertical, Design.abstand.xs)
                        }
                    }
                    .padding(.vertical, Design.abstand.s)
                }
                .kantenAusblendung(.vertical, breite: Design.abstand.s)
            }
        }
    }
}

/// Die Pille in der Kontextzeile, solange die Leinwand hervorhebt (teilt sich den Platz mit der Filter-Pille).
struct HervorhebungsPille: View {
    @EnvironmentObject var app: AppModell
    let anzahl: Int
    var anderswo = 0

    var body: some View {
        Button { app.hervorhebung = nil } label: {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: "scope").font(.system(size: 12, weight: .semibold)).foregroundStyle(Design.akzent)
                Text("\(SammlungenModell.kartenText(anzahl)) hervorgehoben" + (anderswo > 0 ? " · \(anderswo) auf anderen Leinwänden" : ""))
                    .font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer).lineLimit(1)
                Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Design.text.sekundaer)
            }
            .padding(.horizontal, Design.abstand.l).frame(height: Chrome.pilleHoehe)
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
        }
        .buttonStyle(.plain)
        .paneel(in: Capsule(), dicht: true)
        .help("Hervorhebung beenden (Esc)")
        .accessibilityLabel("Hervorhebung beenden")
        .chromeFlaeche("hervorhebung")
    }
}

// MARK: - Aktivität

/// Abschnitt „Aktivität“: Filter-Chips und darunter die Zeitleiste (Heute, Gestern, Diese Woche …).
struct AktivitaetsAnsicht: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var sam: SammlungenModell

    var body: some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            FlussLayout(abstand: 4) {
                ForEach(AktivitaetsFilter.allCases) { f in
                    Button { sam.filter = f } label: { Chip(f.titel, stil: sam.filter == f ? .akzent : .neutral, groesse: .klein) }
                        .buttonStyle(.plain)
                        .help(f.erklaerung)
                        .accessibilityHint(f.erklaerung)
                        .accessibilityAddTraits(sam.filter == f ? .isSelected : [])
                }
            }
            .padding(.horizontal, Design.abstand.xs)
            if sam.zeitleiste.isEmpty {
                LeerZustand(symbole: ["clock"], titel: "Nichts gefunden", hinweis: "Zu diesem Filter gibt es keine Karten.", groesse: .kompakt)
                    .frame(maxWidth: .infinity).padding(.top, Design.abstand.l)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(sam.zeitleiste, id: \.art) { a in
                            AbschnittsKopf(titel: a.titel, zaehler: a.anzahl)
                                .padding(.horizontal, Design.abstand.xs).padding(.top, Design.abstand.s)
                            ForEach(a.eintraege) { k in SammlungsKartenZeile(karte: k, vorschau: sam.vorschauNamen[k.id]) }
                        }
                        if sam.zeitleisteGesamt > sam.zeitleiste.reduce(0, { $0 + $1.anzahl }) {
                            Text("Die jüngsten Karten – insgesamt \(sam.zeitleisteGesamt)")
                                .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                                .padding(.horizontal, Design.abstand.xs).padding(.top, Design.abstand.xs)
                        }
                    }
                    .padding(.bottom, Design.abstand.s)
                }
                .kantenAusblendung(.vertical, breite: Design.abstand.s)
            }
        }
        .task(id: "\(sam.stand) \(sam.filter.rawValue)") { await sam.ladeAktivitaet() }
    }
}

/// Bricht seine Kinder wie Text in Zeilen um (für die Filter-Chips in der schmalen Seitenleiste).
private struct FlussLayout: Layout {
    var abstand: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        zeilen(proposal.width ?? .infinity, subviews).groesse
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in zeilen(bounds.width, subviews).orte.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }

    private func zeilen(_ breite: CGFloat, _ subviews: Subviews) -> (groesse: CGSize, orte: [CGPoint]) {
        var orte: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, hoehe: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > 0, x + g.width > breite { x = 0; y += hoehe + abstand; hoehe = 0 }
            orte.append(CGPoint(x: x, y: y))
            x += g.width + abstand; hoehe = max(hoehe, g.height); maxX = max(maxX, x - abstand)
        }
        return (CGSize(width: maxX, height: y + hoehe), orte)
    }
}

// MARK: - Versionen (Inspektor)

/// Inspektor-Gruppe „Versionen“ – nur für Karten, die zu einer erkannten Versionsgruppe gehören: je Fassung ein Chip (die aktuelle
/// hervorgehoben, der Tooltip nennt die Begründung), ein Klick springt zur Karte. „Ältere Versionen auswählen“ markiert nur – es löscht
/// und verschiebt nichts.
struct VersionenGruppe: View {
    @ObservedObject var sam: SammlungenModell
    let id: Int
    private static let maxChips = 5

    var body: some View {
        if let g = sam.gruppe(fuer: id) {
            HStack(alignment: .bottom, spacing: Design.abstand.m) {
                Trenner(.vertical, laenge: 28)
                InspektorGruppe(titel: "Versionen") {
                    ForEach(Array(g.mitglieder.prefix(Self.maxChips)), id: \.id) { m in
                        Button { sam.springeZuVersion(m.id) } label: {
                            Chip(Self.kurz(m), symbol: m.id == id ? "smallcircle.filled.circle" : nil,
                                 stil: m.id == g.aktuell.id ? .akzent : .neutral)
                                .fixedSize()   // sonst quetscht der Inspektor die Chips zu „…“, statt zu scrollen
                        }
                        .buttonStyle(.plain)
                        .help((m.id == id ? "Diese Karte – " : "") + (m.id == g.aktuell.id ? "Aktuelle Fassung – " : "") + m.begruendung)
                        .accessibilityLabel("\(Self.kurz(m))\(m.id == g.aktuell.id ? ", aktuelle Fassung" : "")")
                        .accessibilityHint("Springt zu dieser Fassung")
                    }
                    if g.mitglieder.count > Self.maxChips {
                        Menu {
                            ForEach(Array(g.mitglieder.dropFirst(Self.maxChips)), id: \.id) { m in
                                Button(Self.kurz(m) + (m.id == g.aktuell.id ? " (aktuell)" : "")) { sam.springeZuVersion(m.id) }
                            }
                        } label: { Chip("+\(g.mitglieder.count - Self.maxChips)").fixedSize() }
                            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                            .help("Weitere Fassungen: Auswahl springt zur Karte")
                            .accessibilityLabel("Weitere \(g.mitglieder.count - Self.maxChips) Fassungen")
                    }
                    Button { sam.waehleAeltere(von: id) } label: { Text("Ältere wählen").lineLimit(1).fixedSize() }
                        .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                        .help("Wählt die älteren Fassungen auf der Leinwand aus (markiert sie nur). Es wird nichts gelöscht.")
                        .accessibilityLabel("Ältere Versionen auswählen")
                }
            }
        }
    }

    /// „v2“, „final“ … – die Marken der Fassung; ohne Marke ist es die Ausgangsdatei.
    static func kurz(_ m: VersionsMitglied) -> String {
        let t = m.marken.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "()[] "))
        return t.isEmpty ? "Original" : t
    }
}

/// Kleines Zeichen neben dem Typ-Badge einer Karte: Es gibt eine neuere Fassung (nur bei sicher erkannter Reihenfolge, siehe
/// `VersionsAuswertung.sichereNeuere`). Dezent: ein Kreis im Ton des Typ-Badges.
struct NeuereVersionAbzeichen: View {
    let aktuell: String

    var body: some View {
        Image(systemName: "arrow.up").font(.system(size: 8, weight: .bold))
            .foregroundStyle(Design.text.aufFuellung)
            .frame(width: 16, height: 16)
            .background(Circle().fill(Color.black.opacity(0.75)))   // wie das Typ-Badge: dicht genug über jedem Vorschaubild
            .help("Neuere Version vorhanden: \(aktuell)")
            .accessibilityLabel("Neuere Version vorhanden: \(aktuell)")
    }
}
