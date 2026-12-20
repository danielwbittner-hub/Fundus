import SwiftUI

/// Regel-Editor einer Sammlung (Sheet): Name, Symbol, Bedingungen mit „alle/eine“ und ein Trefferzähler, der live mitzählt.
/// Bedingungen, die diese Version nicht (mehr) kennt, stehen als graue Zeile da, bleiben beim Sichern unverändert und lassen sich nur entfernen.
struct SammlungEditor: View {
    @EnvironmentObject var app: AppModell
    @State private var entwurf: SammlungsEntwurf
    @State private var treffer: Int?
    @State private var sichert = false

    init(entwurf: SammlungsEntwurf) { _entwurf = State(initialValue: entwurf) }

    private var bedingungen: [SammlungBedingung] { entwurf.abfrage.bedingungen }
    private var istNeu: Bool { entwurf.sammlungID == nil }

    /// Ein Textfeld ohne Text (Name enthält „“) wäre eine Bedingung ohne Sinn.
    private var unvollstaendig: Bool {
        bedingungen.contains {
            switch $0.art {
            case .name(let t), .tag(let t): return t.trimmingCharacters(in: .whitespaces).isEmpty
            case .endung(let w): return w.isEmpty
            default: return false
            }
        }
    }
    private var kannSichern: Bool {
        !entwurf.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sichert
            && (entwurf.unlesbar || (!bedingungen.isEmpty && !unvollstaendig))
    }

    var body: some View {
        SheetRahmen(symbol: entwurf.symbol.isEmpty ? "tray.full" : entwurf.symbol, titel: istNeu ? "Neue Sammlung" : "Sammlung bearbeiten",
                    untertitel: "Eine Sammlung zeigt alle Karten, auf die ihre Regel zutrifft.", maxHoehe: 420) {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                feld("Name und Symbol") {
                    HStack(spacing: Design.abstand.s) {
                        FundusTextFeld(platzhalter: "z. B. Kundenprojekte", text: $entwurf.name, beschriftung: "Name", autofokus: istNeu)
                        SymbolSteuer(symbol: entwurf.symbol, farbe: Design.akzent) { entwurf.symbol = $0 }
                    }
                }
                feld("Regel") {
                    if entwurf.unlesbar {
                        Text("Die gespeicherte Regel ist nicht lesbar. Name und Symbol lassen sich ändern, die Regel bleibt unverändert.")
                            .font(Design.schrift.klein).foregroundStyle(Design.status.warnung)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        regel
                    }
                }
            }
        } fuss: {
            Group {
                if let t = treffer, !entwurf.unlesbar { Chip(SammlungenModell.kartenText(t) + " passen", symbol: "number", stil: .neutral) }
            }
            Spacer()
            Button("Abbrechen") { app.sammlungEditor = nil }
                .buttonStyle(.fundus(.sekundaer)).keyboardShortcut(.cancelAction)
            Button(istNeu ? "Anlegen" : "Sichern") { sichere() }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction).disabled(!kannSichern)
        }
        .frame(width: 520)
        .task(id: entwurf.abfrage) {
            guard !entwurf.unlesbar, !bedingungen.isEmpty else { treffer = nil; return }
            try? await Task.sleep(nanoseconds: 250_000_000)   // entprellt: nur die letzte Eingabe zählt
            if Task.isCancelled { return }
            treffer = await app.ablage?.sammlungAnzahl(entwurf.abfrage)
        }
    }

    private func sichere() {
        sichert = true
        Task {
            if await app.sam.sichere(entwurf) { app.sammlungEditor = nil }
            sichert = false
        }
    }

    // MARK: Regel

    private var regel: some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            HStack(spacing: Design.abstand.xs) {
                Text("Eine Karte gehört dazu, wenn").font(Design.schrift.text).foregroundStyle(Design.text.sekundaer)
                Menu(entwurf.abfrage.kombinator == .alle ? "alle Bedingungen zutreffen" : "mindestens eine Bedingung zutrifft") {
                    Button("alle Bedingungen zutreffen") { aendere { $0.kombinator = .alle } }
                    Button("mindestens eine Bedingung zutrifft") { aendere { $0.kombinator = .eine } }
                }
                .menuStyle(.button).fixedSize().accessibilityLabel("Verknüpfung der Bedingungen")
            }
            VStack(spacing: 0) {
                ForEach(Array(bedingungen.enumerated()), id: \.offset) { i, b in
                    if i > 0 { Trenner() }
                    zeile(i, b)
                }
                if bedingungen.isEmpty {
                    Text("Noch keine Bedingung. Füge unten eine hinzu.").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(Design.abstand.m)
                }
            }
            .insetFlaeche()
            Menu {
                ForEach(neueArten, id: \.0) { titel, art in
                    Button(titel) { aendere { $0.bedingungen.append(SammlungBedingung(art)) } }
                }
            } label: { Label("Bedingung hinzufügen", systemImage: "plus") }
                .menuStyle(.button).fixedSize()
        }
    }

    /// Was sich neu anlegen lässt (Bedingungen, die schon in der Regel stehen, zeigt `zeile` je nach Art bearbeitbar oder nur lesbar).
    private var neueArten: [(String, SammlungBedingung.Art)] {
        [("Dateityp", .kategorie(["pdf"])), ("Name enthält", .name("")), ("Schlagwort", .tag("")), ("Hat Schlagworte", .tagsVorhanden),
         ("Hat einen Kommentar", .kommentarVorhanden), ("Hat eine Farbe", .farbe(.irgendeine)), ("Datei fehlt", .defekt),
         ("Hinzugefügt", .hinzugefuegt(.innerhalb(tage: 30))), ("Geändert", .geaendert(.innerhalb(tage: 30))),
         ("Leinwand", .leinwand(app.aktivBoard)), ("In einer Mappe", .mappe(nil)), ("In einem Bereich", .bereich(nil))]
    }

    private func aendere(_ f: (inout SammlungAbfrage) -> Void) {
        f(&entwurf.abfrage)
        entwurf.abfrageGeaendert = true
    }

    private func setze(_ i: Int, _ art: SammlungBedingung.Art) {
        guard bedingungen.indices.contains(i) else { return }
        aendere { $0.bedingungen[i].art = art }
    }

    private func zeile(_ i: Int, _ b: SammlungBedingung) -> some View {
        var gedaempft = false
        if case .unbekannt = b.art { gedaempft = true }
        return HStack(spacing: Design.abstand.s) {
            if !gedaempft {   // eine unbekannte Bedingung lässt sich nicht umkehren: gar kein Schalter statt eines grauen
                Menu(b.nicht ? "gilt nicht" : "gilt") {
                    Button("gilt") { aendere { $0.bedingungen[i].nicht = false } }
                    Button("gilt nicht") { aendere { $0.bedingungen[i].nicht = true } }
                }
                .menuStyle(.button).buttonStyle(.plain).fixedSize()
                .font(Design.schrift.klein.weight(b.nicht ? .semibold : .regular))
                .foregroundStyle(b.nicht ? Design.akzent : Design.text.sekundaer)   // „gilt nicht“ ist deutlich: „gilt nicht: Dateityp PDF“
                .help("„gilt nicht“ kehrt die Bedingung um: „gilt nicht“ + Dateityp PDF trifft alles außer PDFs")
                .accessibilityLabel("Bedingung umkehren")
                .accessibilityValue(b.nicht ? "gilt nicht" : "gilt")
            }
            inhalt(i, b)
            Spacer(minLength: 0)
            IconKnopf(symbol: "minus.circle", titel: "Bedingung entfernen", groesse: .klein) {
                aendere { $0.bedingungen.remove(at: i) }
            }
        }
        .padding(.horizontal, Design.abstand.m).padding(.vertical, Design.abstand.xs)
        .opacity(gedaempft ? 0.7 : 1)
    }

    @ViewBuilder private func inhalt(_ i: Int, _ b: SammlungBedingung) -> some View {
        switch b.art {
        case .unbekannt(let roh):
            Label(Self.unbekanntText(roh), systemImage: "questionmark.circle").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                .help("Eine Leinwand, Mappe oder ein Bereich, auf die sich diese Bedingung bezieht, gibt es nicht mehr – oder sie stammt aus einer neueren Version. Mit „−“ lässt sie sich entfernen; sie trifft nie eine Karte.")
        case .kategorie(let w):
            beschriftung("Dateityp")
            Menu(Kategorie(rawValue: w.first ?? "")?.kurzname ?? "Auswahl") {
                ForEach(["pdf", "bild", "vektor", "indesign", "idml", "text", "office", "sonstiges", "weblink", "ordnerExtern"], id: \.self) { k in
                    Button(Kategorie(rawValue: k)?.kurzname ?? k) { setze(i, .kategorie([k])) }
                }
            }.menuStyle(.button).fixedSize()
        case .endung(let w):
            beschriftung("Endung")
            FundusTextFeld(platzhalter: "pdf, jpg", text: Binding(get: { w.joined(separator: ", ") },
                set: { t in setze(i, .endung(t.split(whereSeparator: { ", ".contains($0) }).map(String.init))) }), beschriftung: "Endungen")
        case .name(let t):
            beschriftung("Name enthält")
            FundusTextFeld(platzhalter: "Text", text: Binding(get: { t }, set: { setze(i, .name($0)) }), beschriftung: "Name enthält")
        case .tag(let t):
            beschriftung("Schlagwort")
            FundusTextFeld(platzhalter: "kunde", text: Binding(get: { t }, set: { setze(i, .tag($0)) }), beschriftung: "Schlagwort")
        case .tagsVorhanden: beschriftung("hat Schlagworte")
        case .kommentarVorhanden: beschriftung("hat einen Kommentar")
        case .lesezeichenVorhanden: beschriftung("hat ein Datei-Lesezeichen")
        case .defekt: beschriftung("Datei fehlt")
        case .farbe(let f):
            switch f {
            case .irgendeine: beschriftung("hat eine Farbe")
            case .palette(let n): beschriftung("hat Farbe Nr. \(n)")
            case .hex(let h): beschriftung("hat die Farbe #\(h)")
            }
        case .geaendert(let z): zeit("Geändert", z) { setze(i, .geaendert($0)) }
        case .hinzugefuegt(let z): zeit("Hinzugefügt", z) { setze(i, .hinzugefuegt($0)) }
        case .aktivitaet(let z): zeit("Aktivität", z) { setze(i, .aktivitaet($0)) }
        case .leinwand(let id):
            beschriftung("Leinwand")
            Menu(app.boards.first { $0.id == id }?.name ?? "Leinwand \(id)") {
                ForEach(app.boards) { bo in Button(bo.name) { setze(i, .leinwand(bo.id)) } }
            }.menuStyle(.button).fixedSize()
        case .mappe(let id): beschriftung(id == nil ? "ist in einer Mappe" : "ist in einer bestimmten Mappe")
        case .bereich(let id): beschriftung(id == nil ? "liegt in einem Bereich" : "liegt in einem bestimmten Bereich")
        }
    }

    private func beschriftung(_ text: String) -> some View {
        Text(text).font(Design.schrift.text).foregroundStyle(Design.text.primaer).lineLimit(1)
    }

    /// „Geändert [in den letzten ▾] [30] Tagen“ – bzw. „vor mehr als“.
    @ViewBuilder private func zeit(_ titel: String, _ z: SammlungBedingung.Zeit, setze: @escaping (SammlungBedingung.Zeit) -> Void) -> some View {
        beschriftung(titel)
        switch z {
        case .unbekannt: beschriftung("Datum unbekannt")
        case .innerhalb(let t), .vor(let t):
            let innerhalb: Bool = { if case .innerhalb = z { return true }; return false }()
            Menu(innerhalb ? "in den letzten" : "vor mehr als") {
                Button("in den letzten") { setze(.innerhalb(tage: t)) }
                Button("vor mehr als") { setze(.vor(tage: t)) }
            }.menuStyle(.button).fixedSize()
            TextField("Tage", value: Binding(get: { t }, set: { n in let n = max(1, min(n, 36500)); setze(innerhalb ? .innerhalb(tage: n) : .vor(tage: n)) }),
                      format: .number)
                .textFieldStyle(.plain).font(Design.schrift.text).multilineTextAlignment(.trailing)
                .frame(width: 44).accessibilityLabel("Anzahl Tage")
            beschriftung("Tagen")
        }
    }

    private func feld<Inhalt: View>(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titel).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.text.sekundaer)
            inhalt()
        }
    }

    /// Die graue Zeile für eine Bedingung, die es nicht mehr oder noch nicht gibt: stillgelegt (Ziel gelöscht) oder aus einer neueren Version.
    nonisolated static func unbekanntText(_ roh: SammlungJSON) -> String {
        if case .objekt(let o) = roh, case .text(let art)? = o["art"], art.hasSuffix("~geloescht") { return "Ziel nicht mehr vorhanden" }
        return "Von einer neueren Version"
    }
}
