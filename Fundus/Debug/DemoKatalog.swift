#if DEBUG
import SwiftUI

/// Katalog des Designsystems (nur Debug): zeigt alle Tokens und Bausteine in einem Fenster, damit sie sich in Hell und Dunkel
/// fotografieren lassen. Start: `Werkzeuge/dev-run.sh --fensternr 2 [--hell] --out x.png -- -FundusKatalog farben|komponenten|formulare`
/// (`-FundusOhneGlas YES` zeigt den Material-Pfad der Paneele). Neue Bausteine gehören hier hinein, bevor sie in Ansichten wandern.
enum KatalogSeite: String, CaseIterable { case farben, komponenten, formulare }

struct DesignKatalog: View {
    let seite: KatalogSeite
    @Environment(\.colorScheme) private var schema
    @State private var reiter = 1
    @State private var feldText = "Konzept"
    @State private var darstellung = 1

    var body: some View {
        ZStack {
            Design.leinwand
            RasterZeichnung(stil: .punkte, zoom: 1, schwenk: .zero)
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                HStack {
                    Text(seite == .farben ? "Farben, Schrift, Raster" : (seite == .komponenten ? "Bausteine" : "Knöpfe, Felder, Leerzustände")).font(Design.schrift.ueberschrift)
                    Spacer()
                    Text("\(schema == .dark ? "Dunkel" : "Hell") · Paneel: \(Glas.aktiv ? "Liquid Glass" : "Material")")
                        .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                }
                .foregroundStyle(Design.text.primaer)
                switch seite {
                case .farben: farben
                case .komponenten: komponenten
                case .formulare: formulare
                }
                Spacer(minLength: 0)
            }
            .padding(Design.abstand.xl)
        }
        .frame(width: 1100, height: seite == .farben ? 690 : (seite == .komponenten ? 640 : 560))
    }

    private func kopf(_ t: String) -> some View {
        Text(t).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
    }

    // MARK: Seite 1 – Farben, Schrift, Raster

    private var farben: some View {
        VStack(alignment: .leading, spacing: Design.abstand.l) {
            HStack(alignment: .top, spacing: Design.abstand.l) {
                ForEach([("leinwand", Design.leinwand), ("flaeche", Design.flaeche), ("erhoeht", Design.erhoeht)], id: \.0) { n, f in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(n).font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                        Text("Text sekundär – Metadaten").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                        Text("Text tertiär – Platzhalter").font(Design.schrift.klein).foregroundStyle(Design.text.tertiaer)
                        Text("Akzent – Auswahl").font(Design.schrift.klein).foregroundStyle(Design.akzent)
                    }
                    .padding(Design.abstand.m).frame(width: 200, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous).fill(f))
                    .overlay(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous).strokeBorder(Design.kontur))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Primärer Knopf").font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.aufFuellung)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(Design.akzentFuellung))
                    Text("Aktiver Reiter").font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.akzent)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(Design.akzentTint))
                    Capsule().fill(Design.marke).frame(width: 120, height: 3)
                    Text("Marken-Verlauf nur als Indikator").font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                kopf("Status")
                HStack(spacing: Design.abstand.m) {
                    Chip("OK", symbol: "checkmark.circle.fill", stil: .ok)
                    Chip("Warnung", symbol: "exclamationmark.triangle.fill", stil: .warnung)
                    Chip("Fehler", symbol: "xmark.octagon.fill", stil: .fehler)
                    Text("Status als Text").font(Design.schrift.text).foregroundStyle(Design.status.ok)
                    Text("Status als Text").font(Design.schrift.text).foregroundStyle(Design.status.warnung)
                    Text("Status als Text").font(Design.schrift.text).foregroundStyle(Design.status.fehler)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                kopf("Objektfarben · Mappe (Tint + gestrichelter Rahmen) · Zettel (Pastell + Tinte)")
                HStack(spacing: Design.abstand.m) {
                    ForEach(0..<Design.objektFarben.count, id: \.self) { i in
                        let f = Design.objektFarbe(i)
                        VStack(spacing: 6) {
                            HStack(spacing: 5) {
                                Circle().fill(f).frame(width: 12, height: 12)
                                Text(Design.objektNamen[i]).font(Design.schrift.klein).foregroundStyle(Design.text.primaer)
                            }
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(f.opacity(0.10))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(f.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])))
                                .frame(width: 130, height: 46)
                            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Design.pastell(f))
                                .overlay(Text("Zettel-Text").font(Design.schrift.text).foregroundStyle(Design.zettelTinte))
                                .frame(width: 130, height: 46)
                                .schatten(.ruhend)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                kopf("Textfarben auf der Leinwand (0 = Standard)")
                HStack(spacing: Design.abstand.l) {
                    ForEach(0..<Design.textPastell.count, id: \.self) { i in
                        Text(i == 0 ? "Standard" : "Farbe \(i)").font(Design.schrift.titel).foregroundStyle(Design.textPastellFarbe(i))
                    }
                }
            }
            HStack(alignment: .top, spacing: Design.abstand.xl) {
                VStack(alignment: .leading, spacing: 4) {
                    kopf("Schrift")
                    Text("Display 28").font(Design.schrift.display)
                    Text("Überschrift 20").font(Design.schrift.ueberschrift)
                    Text("Titel 15").font(Design.schrift.titel)
                    Text("Text 13 – Dateiname, Eintrag").font(Design.schrift.text)
                    Text("Klein 11.5 – Meta · 23 KB").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    Text("Mikro 10.5 – Badge  100 % 1 234 56").font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                    Text("Zahl 11.5: 100 % · 1 234 · 0 815").font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)
                }
                .foregroundStyle(Design.text.primaer)
                VStack(alignment: .leading, spacing: 6) {
                    kopf("Raster · Punkte · Linien · Aus · Punkte im erzwungenen Dunkel (Onboarding, Export)")
                    HStack(spacing: Design.abstand.m) {
                        ForEach(RasterStil.allCases) { st in rasterProbe(st, titel: st.titel) }
                        rasterProbe(.punkte, titel: "Dunkel erzwungen").environment(\.colorScheme, .dark)
                    }
                }
            }
        }
    }

    private func rasterProbe(_ stil: RasterStil, titel: String) -> some View {
        VStack(spacing: 4) {
            RasterZeichnung(stil: stil, zoom: 1, schwenk: .zero)
                .frame(width: 150, height: 110)
                .background(Design.leinwand)
                .clipShape(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).strokeBorder(Design.kontur))
            Text(titel).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
        }
    }

    // MARK: Seite 2 – Bausteine

    private var komponenten: some View {
        VStack(alignment: .leading, spacing: Design.abstand.l) {
            // Paneele über unruhigem Grund: so zeigt sich, ob Glas/Material lesbar bleibt.
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(0..<Design.objektFarben.count, id: \.self) { i in Design.objektFarbe(i) }
                }
                .frame(height: 150)
                HStack(spacing: Design.abstand.l) {
                    HStack(spacing: 2) {
                        ForEach(["character.textbox", "note.text", "globe", "folder.badge.plus", "rectangle.dashed"], id: \.self) { s in
                            IconKnopfDarstellung(symbol: s, zustand: s == "globe" ? .hover : .ruhend)
                        }
                        Trenner(.vertical, laenge: 16).padding(.horizontal, 4)
                        IconKnopfDarstellung(symbol: "point.topleft.down.to.point.bottomright.curvepath", zustand: .aktiv)
                        Trenner(.vertical, laenge: 16).padding(.horizontal, 4)
                        IconKnopfDarstellung(symbol: "arrow.uturn.backward", zustand: .ruhend)
                        IconKnopfDarstellung(symbol: "arrow.uturn.forward", zustand: .deaktiviert)
                    }
                    .padding(6)
                    .paneel(in: Capsule())
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Paneel (Karte, 14 pt)").font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                        Text("Text sekundär auf Material").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    }
                    .padding(Design.abstand.m)
                    .paneel()
                }
                .padding(Design.abstand.l)
            }
            .clipShape(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))

            HStack(alignment: .top, spacing: Design.abstand.xl) {
                VStack(alignment: .leading, spacing: Design.abstand.s) {
                    kopf("IconKnopf · ruhend · Hover · gedrückt · aktiv · Modus · deaktiviert")
                    HStack(spacing: 4) {
                        ForEach([KnopfZustand.ruhend, .hover, .gedrueckt, .aktiv, .modus, .deaktiviert], id: \.self) { z in
                            IconKnopfDarstellung(symbol: "pencil", zustand: z)
                        }
                    }
                    kopf("Größen klein · normal · groß · echter Knopf (Tooltip)")
                    HStack(spacing: 4) {
                        IconKnopfDarstellung(symbol: "plus", groesse: .klein)
                        IconKnopfDarstellung(symbol: "plus")
                        IconKnopfDarstellung(symbol: "plus", groesse: .gross)
                        IconKnopf(symbol: "square.and.arrow.up", titel: "Exportieren", kuerzel: "⌘E") {}
                        MenueKnopf(symbol: "ellipsis", titel: "Mehr") { Button("Eintrag") {} }
                    }
                    kopf("Chips")
                    HStack(spacing: 6) {
                        Chip("entwurf"); Chip("kunde", stil: .akzent); Chip.zaehler(12); Chip.zaehler(3, stil: .akzent, groesse: .klein)
                        Chip("Bernstein", stil: .farbe(Design.objektFarbe(3)))
                    }
                    HStack(spacing: 6) {
                        Chip("Defekt", symbol: "exclamationmark.triangle.fill", stil: .warnung)
                        Chip("Fehlt", symbol: "xmark.octagon.fill", stil: .fehler, groesse: .klein)
                        Chip("Geprüft", symbol: "checkmark.circle.fill", stil: .ok)
                    }
                    kopf("Trenner")
                    HStack(spacing: Design.abstand.m) {
                        Trenner().frame(width: 120)
                        Trenner(.vertical, laenge: 20)
                        Text("fein").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    }
                }
                VStack(alignment: .leading, spacing: Design.abstand.s) {
                    kopf("TypBadge auf Vorschau (hell / dunkel) und auf Fläche")
                    HStack(spacing: 6) {
                        ForEach([Kategorie.pdf, .bild, .vektor, .indesign, .text], id: \.self) { k in
                            TypBadge(kategorie: k, endung: k == .pdf ? "pdf" : (k == .bild ? "jpeg" : ""))
                                .padding(6).background(Color(white: 0.93), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach([Kategorie.office, .sonstiges, .ordnerExtern, .weblink, .idml], id: \.self) { k in
                            TypBadge(kategorie: k, endung: k == .office ? "xlsx" : "")
                                .padding(6).background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    HStack(spacing: 6) {
                        TypBadge(kategorie: .pdf, endung: "pdf", auf: .flaeche)
                        TypBadge(kategorie: .bild, endung: "png", auf: .flaeche)
                    }
                    kopf("SegmentReiter (aktiver Reiter gefüllt, langer Name gekürzt)")
                    SegmentReiter([.init(id: 1, titel: "Pinnwand"), .init(id: 2, titel: "Kampagne"),
                                   .init(id: 3, titel: "Eine Leinwand mit einem sehr langen Namen"),
                                   .init(id: 4, titel: "Neu", symbol: "plus")], auswahl: $reiter)
                    kopf("Anheben: ruhend · angehoben")
                    HStack(spacing: Design.abstand.l) {
                        ForEach([0, 1], id: \.self) { i in
                            RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous)
                                .fill(Design.flaeche).frame(width: 110, height: 64)
                                .overlay(RoundedRectangle(cornerRadius: Design.radius.karte, style: .continuous).strokeBorder(Design.kontur))
                                .overlay(Text(["ruhend", "angehoben"][i]).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer))
                                .modifier(KatalogLift(art: i))
                        }
                    }
                }
            }
        }
    }

    // MARK: Seite 3 – Knöpfe, Felder, Leerzustände (Formulare.swift)

    private var formulare: some View {
        HStack(alignment: .top, spacing: Design.abstand.xl) {
            VStack(alignment: .leading, spacing: Design.abstand.m) {
                kopf("Knopfstil · primär · sekundär · leise · Gefahr (je klein · normal · groß)")
                ForEach([FundusKnopfStil.Groesse.klein, .normal, .gross], id: \.self) { g in
                    HStack(spacing: Design.abstand.s) {
                        Button("Fertig") {}.buttonStyle(.fundus(.primaer, groesse: g))
                        Button("Abbrechen") {}.buttonStyle(.fundus(.sekundaer, groesse: g))
                        Button("Später") {}.buttonStyle(.fundus(.leise, groesse: g))
                        Button("Löschen", role: .destructive) {}.buttonStyle(.fundus(.sekundaer, groesse: g))
                    }
                }
                kopf("Textfeld (Fokus: Ring) · Segmentschalter")
                FundusTextFeld(platzhalter: "Name", text: $feldText).frame(width: 260)
                SegmentSchalter(titel: "Erscheinungsbild",
                                eintraege: [.init(id: 0, titel: "System"), .init(id: 1, titel: "Hell"), .init(id: 2, titel: "Dunkel")],
                                auswahl: $darstellung)
                kopf("Abschnittskopf · Problemzeilen in einer eingelassenen Fläche")
                AbschnittsKopf(titel: "Fehlende Dateien", symbol: "exclamationmark.triangle.fill", farbe: Design.status.warnung, zaehler: 2)
                VStack(spacing: 0) {
                    ProblemZeile(symbol: "doc.badge.ellipsis", titel: "Layout_Variante_B.indd", unter: "~/Projekte/Modehaus/Layout_Variante_B.indd") {
                        Button("Suchen …") {}.buttonStyle(.fundus(.leise, groesse: .klein))
                    }
                    Trenner()
                    ProblemZeile(symbol: "link", titel: "Altes Wiki", unter: "https://wiki.example.de/alt") {
                        Button("Entfernen", role: .destructive) {}.buttonStyle(.fundus(.leise, groesse: .klein))
                    }
                }
                .insetFlaeche().frame(width: 420)
            }
            VStack(alignment: .leading, spacing: Design.abstand.m) {
                kopf("Leerzustand groß · kompakt")
                HStack(alignment: .top, spacing: Design.abstand.xl) {
                    LeerZustand(symbole: ["photo", "arrow.down.doc", "link"], titel: "Diese Leinwand ist noch leer",
                                hinweis: "Zieh Dateien hierher oder drücke ⌘V.")
                    LeerZustand(symbole: ["magnifyingglass"], titel: "Keine Treffer", hinweis: "Ändere den Suchbegriff.", groesse: .kompakt)
                }
                kopf("Einstellungsgruppe")
                EinstellungsAbschnitt(titel: "Darstellung", symbol: "paintpalette") {
                    EinstellungsZeile(titel: "Erscheinungsbild", detail: "Folgt dem System oder bleibt fest hell bzw. dunkel.") {
                        SegmentSchalter(titel: "Erscheinungsbild",
                                        eintraege: [.init(id: 0, titel: "System"), .init(id: 1, titel: "Hell"), .init(id: 2, titel: "Dunkel")],
                                        auswahl: $darstellung)
                    }
                    EinstellungsTrenner()
                    EinstellungsAktionen {
                        Button("Anlegen …") {}.buttonStyle(.fundus())
                        Button("Öffnen") {}.buttonStyle(.fundus(.leise))
                    }
                }
                .frame(width: 440)
            }
        }
    }
}

private struct KatalogLift: ViewModifier {
    let art: Int
    func body(content: Content) -> some View {
        content.angehoben(art == 1)
    }
}
#endif
