#if DEBUG
import AppKit
import UniformTypeIdentifiers

/// Beispieldateien der Demo-Bibliothek: fiktive Agentur „Atelier Kranich", fiktiver Kunde „Modehaus Fernblick".
/// Alles wird beim Start gezeichnet (kein Netz, keine Fremdbilder); die PDFs tragen echten, auslesbaren Text.
enum DemoDateien {
    typealias Z = DemoZeichnen

    static let motive = ["Blatt_01.jpg", "Blatt_02.jpg", "Nebelwald.jpg", "Kuerbis.jpg", "Schal_Detail.jpg"]

    /// Legt alle Dateien in `ordner` an (und den Unterordner `Motive_Herbst`).
    static func erzeuge(in ordner: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: ordner.appendingPathComponent("Motive_Herbst"), withIntermediateDirectories: true)
        func u(_ n: String) -> URL { ordner.appendingPathComponent(n) }

        try konzeptReihe(u)
        try briefing(u("Briefing_Kunde.pdf"))
        try plakat(u("Plakat_A3.pdf"))
        try angebot(u("Angebot_Modehaus.pdf"), nummer: "2026-0417", datum: "02.09.2026",
                    titel: "Angebot Herbst-Kampagne 2026",
                    positionen: [("Konzeption Herbst-Kampagne", 1, 2400), ("Gestaltung Plakat A3 und Anzeige", 1, 1850),
                                 ("Schaufenster-Entwurf", 1, 980), ("Social-Media-Kacheln (12 Motive)", 12, 38)])
        try angebot(u("Altes_Angebot_2024.pdf"), nummer: "2024-0211", datum: "11.03.2024",
                    titel: "Angebot Schaufensterdekoration Frühjahr",
                    positionen: [("Entwurf Schaufensterdekoration", 1, 750), ("Material und Aufbau", 1, 640)])
        try dokument(u("Layout_Variante_B.pdf"), kopf: Z.kupfer, titel: "Layout Variante B", untertitel: "Anzeige im Regionalmagazin",
                     stempel: "VARIANTE B", abschnitte: [("Idee", "Großes Motiv, Headline links unten, Logo rechts oben. Weniger Text als in Variante A.")])

        try herbstmotiv(u("Herbstmotiv.jpg"))
        try schaufenster(u("Foto_Schaufenster.jpg"))
        try moodboard(u("Moodboard.png"))
        try logo(u("Logo_Entwurf.png"))
        try titel(u("titel_final.tif"))
        try banner(u("banner_web.png"))
        for (i, n) in motive.enumerated() { try motiv(ordner.appendingPathComponent("Motive_Herbst/\(n)"), nr: i) }

        try kickoff.write(to: u("Notizen_Kickoff.txt"), atomically: true, encoding: .utf8)
        try webtexte.write(to: u("Texte_Webseite.md"), atomically: true, encoding: .utf8)
    }

    // MARK: Texte

    private static let ausgangslage = "Das Modehaus Fernblick bringt Ende Oktober seine Herbst-Kollektion in die Läden. Bisher wirken Plakat, Schaufenster und Website wie drei getrennte Kampagnen. Ziel ist ein gemeinsamer Auftritt, der Wärme und Qualität auf einen Blick sichtbar macht."
    private static let idee = "Wärme in Schichten: Jede Ebene eines Outfits wird zur Bildebene der Kampagne – vom Schal bis zum Mantel. Die Motive arbeiten mit Herbstlicht, weichen Verläufen und einer ruhigen, großzügigen Typografie."
    private static let zielgruppe = "Frauen und Männer zwischen 30 und 55, stadtnah und qualitätsbewusst. Sie informieren sich online, kaufen aber am liebsten im Laden und lassen sich dort beraten."
    private static let kanaele = "Plakat A3 im Schaufenster, Anzeige im Regionalmagazin, Newsletter, Social-Media-Kacheln und eine Landingpage mit Lookbook."
    private static let kernbotschaft = "Der Herbst fühlt sich warm an – nicht grau. Alle Motive und Texte folgen diesem einen Satz."
    private static let medienplan = "KW 41: Motive final · KW 42: Druckfreigabe · KW 43: Aufbau Schaufenster · KW 44: Launch in Laden, Print und Web."
    private static let freigabe = "Die Freigabe durch das Modehaus erfolgt bis Freitag. Danach gehen Plakat und Anzeige in den Druck, die Landingpage wird live geschaltet."

    private static let kickoff = """
    Kickoff Herbst-Kampagne 2026
    Termin: Dienstag, 10 Uhr, im Modehaus
    Teilnehmer: Frau Brandt (Modehaus Fernblick), Herr Okafor (Atelier Kranich), Mia (Gestaltung)

    Beschlossen
    - Konzept bis Ende KW 40 abstimmen
    - Launch in KW 44, Aufbau Schaufenster in KW 43
    - Plakat A3 und Anzeige, dazu Social-Media-Kacheln und Landingpage
    - Keine Rabatt-Optik: Qualität und Wärme stehen im Vordergrund

    Offen
    - Fotograf buchen oder Bildarchiv nutzen?
    - Schriftvorschlag Lora für Headlines prüfen
    - Freigabeweg: Kundenportal oder per Mail an Frau Brandt?

    """

    private static let webtexte = """
    # Herbst-Kollektion

    ## Wärme in Schichten

    Der Herbst fühlt sich warm an – nicht grau. Entdecken Sie Schals, Strick und Mäntel in Farben von Waldgrün bis Kupfer.

    ## Neu im Laden

    - Strick in drei Längen
    - Mäntel aus recycelter Wolle
    - Schals in Handarbeit

    **Ab 24. Oktober** in unseren Häusern und online.

    """

    // MARK: PDF

    private static func konzeptReihe(_ u: (String) -> URL) throws {
        let stufen: [(datei: String, farbe: String, stempel: String, abschnitte: [(String, String)])] = [
            ("Konzept_v1.pdf", "#6B7A8F", "ENTWURF 1",
             [("Ausgangslage", ausgangslage), ("Idee", idee), ("Zielgruppe", zielgruppe)]),
            ("Konzept_v2.pdf", "#2F7F86", "ENTWURF 2",
             [("Ausgangslage", ausgangslage), ("Idee", idee), ("Kernbotschaft", kernbotschaft), ("Zielgruppe", zielgruppe), ("Kanäle", kanaele)]),
            ("Konzept_v3.pdf", "#2C6E63", "ENTWURF 3",
             [("Ausgangslage", ausgangslage), ("Idee", idee), ("Kernbotschaft", kernbotschaft), ("Zielgruppe", zielgruppe), ("Kanäle", kanaele), ("Medienplan", medienplan)]),
            ("Konzept_final.pdf", "#1F4D3A", "FINAL",
             [("Ausgangslage", ausgangslage), ("Idee", idee), ("Kernbotschaft", kernbotschaft), ("Zielgruppe", zielgruppe), ("Kanäle", kanaele), ("Medienplan", medienplan), ("Freigabe", freigabe)])
        ]
        for s in stufen {
            try dokument(u(s.datei), kopf: Z.hex(s.farbe), titel: "Herbst-Kampagne 2026", untertitel: "Konzept · Modehaus Fernblick",
                         stempel: s.stempel, abschnitte: s.abschnitte)
        }
    }

    private static func briefing(_ url: URL) throws {
        try dokument(url, kopf: Z.nachtblau, titel: "Briefing Herbst-Kampagne", untertitel: "Modehaus Fernblick · Kunden-Briefing", stempel: nil, abschnitte: [
            ("Ziele", "• Herbst-Kollektion sichtbar machen\n• Frequenz im Laden steigern\n• Neukunden über Social Media erreichen"),
            ("Zielgruppe", zielgruppe),
            ("Rahmen", "Budget 18.000 Euro netto · Launch in KW 44 · Schaufenster in zwei Häusern · Freigaben beim Modehaus (Frau Brandt)."),
            ("Wichtig", "Keine Rabatt-Optik. Das Logo bleibt unverändert. Fotos mit echten Kundinnen sind nicht erwünscht.")
        ])
    }

    /// Kopfband, Titel, Abschnitte mit Überschrift – so sieht eine Konzept-Seite aus.
    private static func dokument(_ url: URL, kopf: NSColor, titel: String, untertitel: String, stempel: String?,
                                 abschnitte: [(String, String)]) throws {
        try Z.pdf(url, groesse: CGSize(width: 595, height: 842), titel: "\(titel) – \(untertitel)") { ctx, g in
            Z.fuelle(ctx, CGRect(x: 0, y: g.height - 170, width: g.width, height: 170), kopf)
            Z.text(titel, CGRect(x: 40, y: g.height - 105, width: 515, height: 44), groesse: 30, farbe: .white, fett: true)
            Z.text(untertitel, CGRect(x: 40, y: g.height - 140, width: 515, height: 24), groesse: 14,
                   farbe: NSColor.white.withAlphaComponent(0.85))
            if let stempel {
                ctx.saveGState()
                ctx.translateBy(x: g.width - 130, y: g.height - 128)
                ctx.rotate(by: -0.12)
                let r = CGRect(x: -70, y: -17, width: 140, height: 34)
                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.setLineWidth(2)
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil))
                ctx.strokePath()
                Z.text(stempel, CGRect(x: r.minX, y: r.minY + 7, width: r.width, height: 20), groesse: 13, farbe: .white,
                       fett: true, ausrichtung: .center)
                ctx.restoreGState()
            }
            var y = g.height - 215
            for (kopfzeile, absatz) in abschnitte {
                let h = Z.texthoehe(absatz, breite: 515, groesse: 11, zeilenabstand: 3)
                guard y - h - 30 > 70 else { break }
                Z.text(kopfzeile, CGRect(x: 40, y: y - 18, width: 515, height: 20), groesse: 13, farbe: kopf, fett: true)
                Z.text(absatz, CGRect(x: 40, y: y - 24 - h, width: 515, height: h + 2), groesse: 11,
                       farbe: NSColor(white: 0.18, alpha: 1), zeilenabstand: 3)
                y -= h + 54
            }
            Z.fuelle(ctx, CGRect(x: 40, y: 52, width: g.width - 80, height: 0.8), NSColor(white: 0.8, alpha: 1))
            Z.text("Atelier Kranich · Herbst-Kampagne 2026 · Seite 1", CGRect(x: 40, y: 34, width: 400, height: 14),
                   groesse: 8.5, farbe: NSColor(white: 0.5, alpha: 1))
        }
    }

    private static func plakat(_ url: URL) throws {
        try Z.pdf(url, groesse: CGSize(width: 842, height: 1191), titel: "Plakat A3 – Herbst-Kollektion") { ctx, g in
            Z.fuelle(ctx, CGRect(origin: .zero, size: g), Z.waldgruen)
            Z.kreis(ctx, CGPoint(x: 600, y: 820), 400, Z.kupfer)
            Z.kreis(ctx, CGPoint(x: 150, y: 300), 95, Z.senf)
            Z.text("HERBST", CGRect(x: 56, y: 600, width: 760, height: 190), groesse: 150, farbe: Z.sand, fett: true, serif: true)
            Z.text("Wärme in Schichten", CGRect(x: 64, y: 480, width: 700, height: 70), groesse: 54, farbe: Z.sand, serif: true)
            Z.text("Bis zu 30 Prozent auf ausgewählte Stücke der neuen Kollektion", CGRect(x: 64, y: 390, width: 520, height: 70),
                   groesse: 26, farbe: .white)
            Z.text("Modehaus Fernblick · Hauptstraße 12 · ab 24. Oktober", CGRect(x: 64, y: 90, width: 700, height: 30),
                   groesse: 20, farbe: Z.sand)
        }
    }

    private static func angebot(_ url: URL, nummer: String, datum: String, titel: String,
                                positionen: [(String, Int, Double)]) throws {
        let euro = NumberFormatter()
        euro.locale = Locale(identifier: "de_DE")
        euro.numberStyle = .currency
        euro.currencyCode = "EUR"
        func f(_ w: Double) -> String { euro.string(from: NSNumber(value: w)) ?? "\(w)" }
        try Z.pdf(url, groesse: CGSize(width: 595, height: 842), titel: titel) { ctx, g in
            Z.text("Atelier Kranich", CGRect(x: 40, y: g.height - 70, width: 300, height: 26), groesse: 20, farbe: Z.waldgruen, fett: true)
            Z.text("Kommunikationsdesign · Musterweg 3 · 00000 Beispielstadt", CGRect(x: 40, y: g.height - 90, width: 400, height: 14),
                   groesse: 8.5, farbe: NSColor(white: 0.45, alpha: 1))
            Z.text("Modehaus Fernblick\nz. Hd. Frau Brandt\nHauptstraße 12", CGRect(x: 40, y: g.height - 190, width: 260, height: 54), groesse: 11)
            Z.text("Angebot Nr. \(nummer)\nDatum: \(datum)", CGRect(x: 380, y: g.height - 190, width: 175, height: 40), groesse: 11, ausrichtung: .right)
            Z.text(titel, CGRect(x: 40, y: g.height - 250, width: 515, height: 28), groesse: 18, farbe: Z.waldgruen, fett: true)
            var y = g.height - 300
            Z.fuelle(ctx, CGRect(x: 40, y: y - 4, width: 515, height: 20), Z.sand)
            for (x, t, br, a) in [(46.0, "Position", 280.0, NSTextAlignment.left), (330.0, "Menge", 50.0, .right),
                                  (390.0, "Einzel", 70.0, .right), (470.0, "Gesamt", 80.0, .right)] as [(CGFloat, String, CGFloat, NSTextAlignment)] {
                Z.text(t, CGRect(x: x, y: y, width: br, height: 14), groesse: 10, fett: true, ausrichtung: a)
            }
            y -= 28
            var netto = 0.0
            for (name, menge, preis) in positionen {
                let summe = Double(menge) * preis
                netto += summe
                Z.text(name, CGRect(x: 46, y: y, width: 280, height: 14), groesse: 10.5)
                Z.text("\(menge)", CGRect(x: 330, y: y, width: 50, height: 14), groesse: 10.5, ausrichtung: .right)
                Z.text(f(preis), CGRect(x: 390, y: y, width: 70, height: 14), groesse: 10.5, ausrichtung: .right)
                Z.text(f(summe), CGRect(x: 470, y: y, width: 80, height: 14), groesse: 10.5, ausrichtung: .right)
                y -= 24
            }
            y -= 10
            Z.fuelle(ctx, CGRect(x: 330, y: y + 16, width: 225, height: 0.8), NSColor(white: 0.6, alpha: 1))
            for (zeile, wert, fett) in [("Summe netto", netto, false), ("19 % MwSt.", netto * 0.19, false), ("Gesamt brutto", netto * 1.19, true)] {
                Z.text(zeile, CGRect(x: 330, y: y, width: 130, height: 14), groesse: 10.5, fett: fett)
                Z.text(f(wert), CGRect(x: 470, y: y, width: 80, height: 14), groesse: 10.5, fett: fett, ausrichtung: .right)
                y -= 20
            }
            Z.text("Dieses Angebot ist 30 Tage gültig. Es handelt sich um fiktive Demo-Daten.", CGRect(x: 40, y: 50, width: 515, height: 14),
                   groesse: 8.5, farbe: NSColor(white: 0.5, alpha: 1))
        }
    }

    // MARK: Bilder

    private static func herbstmotiv(_ url: URL) throws {
        try Z.bild(url, 1600, 1000, typ: .jpeg) { ctx, g in
            let r = CGRect(origin: .zero, size: g)
            Z.verlauf(ctx, r, von: Z.hex("#F6DDB0"), bis: Z.hex("#E58F4E"))
            Z.kreis(ctx, CGPoint(x: 1120, y: 640), 190, Z.hex("#FFF3D2"))
            Z.huegel(ctx, breite: g.width, basis: 330, hub: 60, welle: 190, phase: 0.6, Z.hex("#9A5430"))
            Z.huegel(ctx, breite: g.width, basis: 230, hub: 50, welle: 140, phase: 2.0, Z.hex("#6B3A24"))
            Z.huegel(ctx, breite: g.width, basis: 120, hub: 40, welle: 110, phase: 4.1, Z.hex("#3A2318"))
            Z.blaetter(ctx, g, anzahl: 46, farben: [Z.kupfer, Z.senf, Z.hex("#B5452B"), Z.hex("#D9822B")], laenge: 36...78, saat: 7)
        }
    }

    private static func schaufenster(_ url: URL) throws {
        try Z.bild(url, 1400, 1000, typ: .jpeg) { ctx, g in
            Z.fuelle(ctx, CGRect(origin: .zero, size: g), Z.nachtblau)
            Z.fuelle(ctx, CGRect(x: 110, y: 120, width: 1180, height: 680), Z.hex("#10192A"))
            Z.verlauf(ctx, CGRect(x: 140, y: 150, width: 1120, height: 620), von: Z.hex("#FFD9A0"), bis: Z.hex("#B8693A"))
            for (i, farbe) in [Z.waldgruen, Z.beere, Z.nachtblau].enumerated() {
                let x = 330 + CGFloat(i) * 370
                Z.kreis(ctx, CGPoint(x: x, y: 600), 46, Z.sand)
                Z.fuelle(ctx, CGRect(x: x - 78, y: 190, width: 156, height: 330), farbe, rundung: 40)
                Z.fuelle(ctx, CGRect(x: x - 52, y: 452, width: 104, height: 36), Z.senf, rundung: 14)
            }
            Z.fuelle(ctx, CGRect(x: 110, y: 120, width: 1180, height: 26), Z.hex("#0A0F1A"))
            Z.text("FERNBLICK", CGRect(x: 110, y: 850, width: 1180, height: 90), groesse: 70, farbe: Z.sand, fett: true,
                   ausrichtung: .center)
        }
    }

    private static func moodboard(_ url: URL) throws {
        let kacheln: [(String, String, NSColor)] = [("Waldgrün", "#1F4D3A", Z.waldgruen), ("Kupfer", "#C0713A", Z.kupfer),
                                                    ("Sand", "#EBDDC2", Z.sand), ("Nachtblau", "#1B2A41", Z.nachtblau),
                                                    ("Beere", "#7A2E4A", Z.beere), ("Senf", "#E0A431", Z.senf)]
        try Z.bild(url, 1400, 1000) { ctx, g in
            Z.fuelle(ctx, CGRect(origin: .zero, size: g), Z.hex("#F6F3EC"))
            Z.text("Moodboard Herbst 2026", CGRect(x: 60, y: 900, width: 900, height: 70), groesse: 52, farbe: Z.nachtblau, fett: true, serif: true)
            for (i, k) in kacheln.enumerated() {
                let r = CGRect(x: 60 + CGFloat(i % 3) * 440, y: 70 + CGFloat(1 - i / 3) * 400, width: 400, height: 370)
                Z.fuelle(ctx, r, k.2, rundung: 14)
                let hell = k.0 == "Sand" || k.0 == "Senf"
                Z.text(k.0, CGRect(x: r.minX + 24, y: r.minY + 62, width: 340, height: 48), groesse: 36, farbe: hell ? Z.nachtblau : .white, fett: true)
                Z.text(k.1, CGRect(x: r.minX + 24, y: r.minY + 24, width: 340, height: 30), groesse: 22,
                       farbe: hell ? Z.nachtblau : NSColor.white.withAlphaComponent(0.85))
            }
        }
    }

    private static func logo(_ url: URL) throws {
        try Z.bild(url, 1200, 600) { ctx, g in
            Z.fuelle(ctx, CGRect(origin: .zero, size: g), .white)
            ctx.setFillColor(Z.waldgruen.cgColor)
            ctx.move(to: CGPoint(x: 120, y: 190)); ctx.addLine(to: CGPoint(x: 260, y: 430)); ctx.addLine(to: CGPoint(x: 400, y: 190)); ctx.fillPath()
            ctx.setFillColor(Z.kupfer.cgColor)
            ctx.move(to: CGPoint(x: 250, y: 190)); ctx.addLine(to: CGPoint(x: 345, y: 350)); ctx.addLine(to: CGPoint(x: 440, y: 190)); ctx.fillPath()
            Z.kreis(ctx, CGPoint(x: 330, y: 470), 28, Z.senf)
            Z.text("fernblick", CGRect(x: 470, y: 250, width: 700, height: 170), groesse: 140, farbe: Z.waldgruen, fett: true, serif: true)
            Z.text("Mode mit Weitblick", CGRect(x: 480, y: 190, width: 600, height: 50), groesse: 38, farbe: Z.kupfer)
        }
    }

    private static func titel(_ url: URL) throws {
        try Z.bild(url, 1600, 800, typ: .tiff) { ctx, g in
            Z.verlauf(ctx, CGRect(origin: .zero, size: g), von: Z.hex("#2A6A50"), bis: Z.waldgruen)
            Z.kreis(ctx, CGPoint(x: 1280, y: 520), 230, Z.kupfer)
            Z.blaetter(ctx, g, anzahl: 24, farben: [Z.senf, Z.sand, Z.kupfer], laenge: 40...90, saat: 11)
            Z.text("Herbst 2026", CGRect(x: 90, y: 360, width: 1100, height: 200), groesse: 170, farbe: Z.sand, fett: true, serif: true)
            Z.text("Die neue Kollektion ist da", CGRect(x: 100, y: 270, width: 900, height: 60), groesse: 44, farbe: .white)
        }
    }

    private static func banner(_ url: URL) throws {
        try Z.bild(url, 1200, 300) { ctx, g in
            Z.fuelle(ctx, CGRect(origin: .zero, size: g), Z.sand)
            Z.fuelle(ctx, CGRect(x: 780, y: 0, width: 420, height: 300), Z.kupfer)
            Z.kreis(ctx, CGPoint(x: 1010, y: 150), 110, Z.senf)
            Z.text("Jetzt neu:\nHerbst-Kollektion", CGRect(x: 50, y: 100, width: 700, height: 150), groesse: 62, farbe: Z.waldgruen, fett: true, serif: true)
            Z.fuelle(ctx, CGRect(x: 50, y: 34, width: 230, height: 50), Z.waldgruen, rundung: 25)
            Z.text("Entdecken", CGRect(x: 50, y: 46, width: 230, height: 30), groesse: 24, farbe: .white, fett: true, ausrichtung: .center)
        }
    }

    private static func motiv(_ url: URL, nr: Int) throws {
        let himmel = [("#F8E3BB", "#E8A25C"), ("#F3D3A4", "#D77D45"), ("#DCE3E1", "#9DB3AE"), ("#F6C98E", "#C4552B"), ("#E9D6C2", "#8C5A44")][nr]
        try Z.bild(url, 1200, 800, typ: .jpeg) { ctx, g in
            Z.verlauf(ctx, CGRect(origin: .zero, size: g), von: Z.hex(himmel.0), bis: Z.hex(himmel.1))
            Z.huegel(ctx, breite: g.width, basis: 220, hub: 50, welle: 160, phase: CGFloat(nr), Z.hex("#5B3626"))
            Z.blaetter(ctx, g, anzahl: 30 + nr * 6, farben: [Z.kupfer, Z.senf, Z.hex("#B5452B"), Z.waldgruen], laenge: 30...90, saat: UInt64(21 + nr))
        }
    }
}

#endif
