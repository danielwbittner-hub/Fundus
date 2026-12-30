import SwiftUI

/// Gesundheits-Check einer Leinwand: fehlende Dateien, nicht erreichbare
/// Web-Links und Dubletten (mehrfach referenzierte Dateien). Prüft beim Öffnen.
struct GesundheitsPanel: View {
    @EnvironmentObject var app: AppModell

    private var bericht: GesundheitsBericht? { app.gesundheit }

    var body: some View {
        SheetRahmen(symbol: "stethoscope", titel: "Gesundheits-Check", maxHoehe: 454, minHoehe: 200) {   // Sheet ≈ 330 bis 580 pt hoch
            summe
        } inhalt: {
            VStack(alignment: .leading, spacing: Design.abstand.xl) {
                if let b = bericht {
                    if b.allesInOrdnung && b.ohneLesezeichen == 0 {
                        LeerZustand(symbole: ["checkmark.seal"], titel: "Alles in Ordnung",
                                    hinweis: "Keine fehlenden Dateien, toten Links oder Dubletten.", ton: Design.status.ok)
                            .frame(maxWidth: .infinity).padding(.vertical, Design.abstand.xl)
                    }
                    if b.ohneLesezeichen > 0 { absichern(b.ohneLesezeichen) }
                    if !b.fehlende.isEmpty { fehlendeAbschnitt(b.fehlende) }
                    linkAbschnitt(b)
                    if !b.dubletten.isEmpty { dublettenAbschnitt(b.dubletten) }
                } else {
                    LeerZustand(symbole: ["stethoscope"], titel: "Prüfung läuft …", groesse: .kompakt)
                        .frame(maxWidth: .infinity).padding(.vertical, Design.abstand.xl)
                }
            }
        } fuss: {
            Button { app.starteGesundheitsCheck() } label: {
                Label("Erneut prüfen", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.fundus(.sekundaer))
            if app.gesundheitLaeuft { ProgressView().controlSize(.small).padding(.leading, Design.abstand.xs) }
            Spacer()
            Button("Fertig") { app.zeigeGesundheit = false }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 560)
        .onAppear { if app.gesundheit == nil { app.starteGesundheitsCheck() } }
    }

    /// Kopf-Zusatz: je ein Chip für fehlende Dateien, tote Links und Dubletten (Warnton, sobald etwas gefunden wurde).
    @ViewBuilder private var summe: some View {
        if let b = bericht {
            HStack(spacing: Design.abstand.xs) {
                Chip("\(b.fehlende.count) fehlend", stil: b.fehlende.isEmpty ? .neutral : .warnung)
                Chip("\(b.linksGeprueft ? "\(b.toteLinks.count)" : "…") \(b.linksGeprueft && b.toteLinks.count == 1 ? "toter Link" : "tote Links")",
                     stil: b.linksGeprueft && !b.toteLinks.isEmpty ? .warnung : .neutral)
                Chip("\(b.dubletten.count) \(b.dubletten.count == 1 ? "Dublette" : "Dubletten")", stil: b.dubletten.isEmpty ? .neutral : .warnung)
            }
        }
    }

    // MARK: Lesezeichen absichern

    private func absichern(_ anzahl: Int) -> some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            AbschnittsKopf(titel: "Referenzen absichern", symbol: "square.and.arrow.down.on.square")
            HStack(spacing: Design.abstand.m) {
                Text("\(anzahl) Karte(n) haben noch kein Lesezeichen. Damit übersteht die "
                     + "Verknüpfung ein Verschieben oder Umbenennen der Datei.")
                    .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Design.abstand.s)
                Button("Jetzt absichern") { app.sichereAlleLesezeichen() }
                    .buttonStyle(.fundus(.sekundaer, groesse: .klein))
            }
            .padding(Design.abstand.m)
            .insetFlaeche()
        }
    }

    // MARK: Fehlende Dateien

    private func fehlendeAbschnitt(_ liste: [Eintrag]) -> some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            AbschnittsKopf(titel: "Fehlende Dateien", symbol: "exclamationmark.triangle.fill",
                           farbe: Design.status.warnung, zaehler: liste.count)
            VStack(spacing: 0) {
                ForEach(Array(liste.enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Trenner() }
                    ProblemZeile(symbol: e.istOrdnerRef ? "folder.badge.questionmark" : "doc.badge.ellipsis",
                                 titel: e.name, unter: e.pfad) {
                        Button("Neu wählen …") {
                            if let url = Dateiauswahl.neuesZiel(ordner: e.istOrdnerRef) { app.neuVerknuepfe(e, mit: url) }
                        }
                        .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                        springKnopf(e.id)
                    }
                }
            }
            .insetFlaeche()
        }
    }

    // MARK: Tote Links

    @ViewBuilder private func linkAbschnitt(_ b: GesundheitsBericht) -> some View {
        if !b.linksGeprueft {
            HStack(spacing: Design.abstand.s) {
                ProgressView().controlSize(.small)
                Text("Web-Links werden geprüft … (dafür werden die Websites kurz angefragt)").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if !b.toteLinks.isEmpty || b.ungeprueft > 0 {
            VStack(alignment: .leading, spacing: Design.abstand.s) {
                if b.ungeprueft > 0 {
                    Text("\(b.ungeprueft) Adresse(n) mit http:// ließen sich nicht prüfen – macOS lässt unverschlüsselte Abfragen nicht zu.")
                        .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).fixedSize(horizontal: false, vertical: true)
                }
                if !b.toteLinks.isEmpty {
                AbschnittsKopf(titel: "Nicht erreichbare Links", symbol: "globe.badge.chevron.backward",
                               farbe: Design.status.warnung, zaehler: b.toteLinks.count)
                VStack(spacing: 0) {
                    ForEach(Array(b.toteLinks.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Trenner() }
                        ProblemZeile(symbol: "globe", titel: e.name, unter: e.pfad) {
                            Button("Öffnen") { app.oeffne(e) }
                                .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                            Button("Bearbeiten …") { app.springeZuKarte(e.id); app.starteLinkBearbeiten(e.id) }
                                .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                            springKnopf(e.id)
                        }
                    }
                }
                .insetFlaeche()
                }
            }
        }
    }

    // MARK: Dubletten

    private func dublettenAbschnitt(_ gruppen: [[Eintrag]]) -> some View {
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            AbschnittsKopf(titel: "Dubletten", symbol: "doc.on.doc", zaehler: gruppen.count)
            ForEach(Array(gruppen.enumerated()), id: \.offset) { _, gruppe in
                VStack(alignment: .leading, spacing: Design.abstand.xs) {
                    Text(gruppe.first?.name ?? "")
                        .font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                        .lineLimit(1).truncationMode(.middle)
                    Text("\(gruppe.count)× dieselbe Datei referenziert")
                        .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                    ForEach(Array(gruppe.enumerated()), id: \.element.id) { i, e in
                        HStack(spacing: Design.abstand.s) {
                            Image(systemName: i == 0 ? "1.circle" : "doc.on.doc.fill")
                                .font(Design.schrift.klein).foregroundStyle(i == 0 ? Design.akzent : Design.text.sekundaer)
                                .frame(width: 18).accessibilityHidden(true)
                            Text(e.pfad).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer)
                                .lineLimit(1).truncationMode(.head)
                            Spacer(minLength: Design.abstand.s)
                            springKnopf(e.id)
                            if i > 0 {
                                Button("Entfernen", role: .destructive) { app.entferne(e) }
                                    .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                            }
                        }
                    }
                }
                .padding(Design.abstand.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .insetFlaeche()
            }
        }
    }

    // MARK: Bausteine

    private func springKnopf(_ id: Int) -> some View {
        IconKnopf(symbol: "scope", titel: "Auf der Leinwand zeigen", groesse: .klein) { app.springeZuKarte(id) }
    }
}
