#if DEBUG
import Foundation

extension Selbsttests {
    static func gruppeVersionen() {
        versionenNamen()
        versionenAusgabe()
        versionenLeistung()
    }

    /// Ein Fall: Dateinamen in Eingabereihenfolge (IDs 1, 2, 3 …) und die erwarteten Gruppen, je Gruppe die Namen aktuellste zuerst.
    private typealias VersionsFall = (titel: String, namen: [String], gruppen: [[String]])

    private static var versionsFaelle: [VersionsFall] {
        [
            // Erwartet: eine Gruppe
            ("v1 bis v3", ["Konzept_v1.pdf", "Konzept_v2.pdf", "Konzept_v3.pdf"], [["Konzept_v3.pdf", "Konzept_v2.pdf", "Konzept_v1.pdf"]]),
            ("final schlägt Versionen, final2 schlägt final", ["Plakat A3 final2.indd", "Plakat A3 v1.indd", "Plakat A3 final.indd", "Plakat A3 v2.indd"],
             [["Plakat A3 final2.indd", "Plakat A3 final.indd", "Plakat A3 v2.indd", "Plakat A3 v1.indd"]]),
            ("Kopie-Nummern in Klammern", ["Angebot Müller (3).pdf", "Angebot Müller.pdf", "Angebot Müller (2).pdf"], [["Angebot Müller.pdf", "Angebot Müller (2).pdf", "Angebot Müller (3).pdf"]]),
            ("v10 vor v4 vor v2 (Zahl, nicht Text)", ["Flyer_v4.pdf", "Flyer_v10.pdf", "Flyer_v2.pdf"], [["Flyer_v10.pdf", "Flyer_v4.pdf", "Flyer_v2.pdf"]]),
            ("endgueltig, Ausgangsdatei, alt", ["Broschüre.pdf", "Broschüre_alt.pdf", "Broschüre_endgueltig.pdf"], [["Broschüre_endgueltig.pdf", "Broschüre.pdf", "Broschüre_alt.pdf"]]),
            ("Datum ISO", ["Logo_2024-03-01.ai", "Logo_2024-05-17.ai"], [["Logo_2024-05-17.ai", "Logo_2024-03-01.ai"]]),
            ("Datum kompakt", ["Katalog 20240415.pdf", "Katalog 20240301.pdf"], [["Katalog 20240415.pdf", "Katalog 20240301.pdf"]]),
            ("Datum deutsch, Ausgangsdatei zuletzt", ["Preisliste 01.03.2024.pdf", "Preisliste.pdf", "Preisliste 15.06.2024.pdf"],
             [["Preisliste 15.06.2024.pdf", "Preisliste 01.03.2024.pdf", "Preisliste.pdf"]]),
            ("Kopie ohne Datum: das Original vorn", ["Einladung.pdf", "Einladung Kopie.pdf"], [["Einladung.pdf", "Einladung Kopie.pdf"]]),
            ("copy mit Zahl", ["Einladung copy 2.pdf", "Einladung.pdf", "Einladung copy.pdf"], [["Einladung.pdf", "Einladung copy.pdf", "Einladung copy 2.pdf"]]),
            ("Kopie von … am Anfang", ["Speisekarte.pdf", "Kopie von Speisekarte.pdf"], [["Speisekarte.pdf", "Kopie von Speisekarte.pdf"]]),
            ("Version N ausgeschrieben", ["Konzept Version 2.pdf", "Konzept Version 3.pdf", "Konzept Version 1.pdf"], [["Konzept Version 3.pdf", "Konzept Version 2.pdf", "Konzept Version 1.pdf"]]),
            ("V02 mit Nullen", ["Layout_V01.indd", "Layout_V02.indd"], [["Layout_V02.indd", "Layout_V01.indd"]]),
            ("v1.10 nach v1.9 nach v1.2", ["Handbuch v1.2.pdf", "Handbuch v1.10.pdf", "Handbuch v1.9.pdf"], [["Handbuch v1.10.pdf", "Handbuch v1.9.pdf", "Handbuch v1.2.pdf"]]),
            ("jpg und jpeg sind eine Familie", ["Foto Strand.jpg", "Foto Strand_neu.jpeg"], [["Foto Strand_neu.jpeg", "Foto Strand.jpg"]]),
            ("final und final_v2", ["Plakat_final.pdf", "Plakat_final_v2.pdf"], [["Plakat_final_v2.pdf", "Plakat_final.pdf"]]),
            ("Entwurf vor final", ["Satzung_final.docx", "Satzung_Entwurf.docx"], [["Satzung_final.docx", "Satzung_Entwurf.docx"]]),
            ("doc und docx sind eine Familie", ["Satzung.doc", "Satzung_neu.docx"], [["Satzung_neu.docx", "Satzung.doc"]]),
            ("(final) in Klammern", ["Rechnung.pdf", "Rechnung (final).pdf"], [["Rechnung (final).pdf", "Rechnung.pdf"]]),
            ("[alt] in eckigen Klammern", ["Rechnung [alt].pdf", "Rechnung.pdf"], [["Rechnung.pdf", "Rechnung [alt].pdf"]]),
            ("Halbgeviertstrich als Trenner", ["Bericht – final.pdf", "Bericht – v2.pdf"], [["Bericht – final.pdf", "Bericht – v2.pdf"]]),
            ("korrektur und korrektur2", ["Konzept_korrektur2.pdf", "Konzept.pdf", "Konzept_korrektur.pdf"], [["Konzept_korrektur2.pdf", "Konzept_korrektur.pdf", "Konzept.pdf"]]),
            ("zerlegter und zusammengesetzter Umlaut", ["Men\u{FC}karte_v1.pdf", "Menu\u{308}karte_v2.pdf"], [["Menu\u{308}karte_v2.pdf", "Men\u{FC}karte_v1.pdf"]]),
            ("Zahl in der Wurzel bleibt", ["Jahresbericht 2023 v2.pdf", "Jahresbericht 2023 v1.pdf"], [["Jahresbericht 2023 v2.pdf", "Jahresbericht 2023 v1.pdf"]]),
            ("Großbuchstaben und Endung PDF", ["ANGEBOT_FINAL.PDF", "Angebot.pdf"], [["ANGEBOT_FINAL.PDF", "Angebot.pdf"]]),
            ("v2 und v2_final", ["Konzept_v2.pdf", "Konzept_v2_final.pdf"], [["Konzept_v2_final.pdf", "Konzept_v2.pdf"]]),
            ("A5 gehört zur Wurzel", ["Flyer A5 v1.pdf", "Flyer A5 v2.pdf"], [["Flyer A5 v2.pdf", "Flyer A5 v1.pdf"]]),
            ("endgültig mit Umlaut", ["Titel.pdf", "Titel_endgültig.pdf"], [["Titel_endgültig.pdf", "Titel.pdf"]]),
            ("Stand vor dem Datum", ["Skript_Stand 01.09.2024.pdf", "Skript_Stand 01.03.2024.pdf"], [["Skript_Stand 01.09.2024.pdf", "Skript_Stand 01.03.2024.pdf"]]),
            ("Kopie (2) hinter Jahreszahl", ["Rechnung 2024.pdf", "Rechnung 2024 (2).pdf"], [["Rechnung 2024.pdf", "Rechnung 2024 (2).pdf"]]),
            ("Datum mit Punkten und Unterstrichen", ["Plan_2024.03.01.pdf", "Plan_2024_04_01.pdf"], [["Plan_2024_04_01.pdf", "Plan_2024.03.01.pdf"]]),
            ("zweistelliges Jahr", ["Termine 01.03.24.pdf", "Termine 01.04.24.pdf"], [["Termine 01.04.24.pdf", "Termine 01.03.24.pdf"]]),
            ("gemischte Trenner", ["Konzept-v1.pdf", "Konzept v2.pdf", "Konzept_v3.pdf"], [["Konzept_v3.pdf", "Konzept v2.pdf", "Konzept-v1.pdf"]]),
            ("Wurzel besteht nur aus einem Markenwort", ["Kopie.pdf", "Kopie_v2.pdf"], [["Kopie_v2.pdf", "Kopie.pdf"]]),
            ("Demo: Konzept v1 v2 v3 final", ["Konzept_v1.pdf", "Konzept_v2.pdf", "Konzept_v3.pdf", "Konzept_final.pdf"],
             [["Konzept_final.pdf", "Konzept_v3.pdf", "Konzept_v2.pdf", "Konzept_v1.pdf"]]),
            // Erwartet: keine Gruppe („lieber eine zu wenig als eine falsche“)
            ("nackte Zahlen: Seite 1 2 3", ["Seite 1.pdf", "Seite 2.pdf", "Seite 3.pdf"], []),
            ("Jahreszahl allein", ["Plakat 2024.pdf", "Plakat 2025.pdf"], []),
            ("Formatangabe A5/A4", ["Flyer A5.pdf", "Flyer A4.pdf"], []),
            ("verschiedene Dateitypen", ["Konzept_v2.pdf", "Konzept_v3.indd"], []),
            ("Marke steht nicht am Ende", ["Final Fantasy.pdf", "Fantasy.pdf"], []),
            ("zwei gleiche Namen", ["Bericht.pdf", "Bericht.pdf"], []),
            ("nur ein Markenwort", ["Final.pdf"], []),
            ("Skizze 1 2 3", ["Skizze 1.png", "Skizze 2.png", "Skizze 3.png"], []),
            ("Farben sind keine Marken", ["Logo_rot.ai", "Logo_blau.ai"], []),
            ("final bei verschiedenen Kapiteln", ["Kapitel 1 final.pdf", "Kapitel 2 final.pdf"], []),
            ("Demo-Namen ohne Fassungen", ["Plakat_A3.pdf", "Briefing_Kunde.pdf", "Altes_Angebot_2024.pdf", "Layout_Variante_B.pdf", "Angebot_Modehaus.pdf"], []),
            ("Version 3 / Version 2 ganz allein", ["Version 3.pdf", "Version 2.pdf"], []),
            ("v2 / v3 ganz allein", ["v2.pdf", "v3.pdf"], []),
            ("ein einzelnes Datum", ["Protokoll 2024-03-01.pdf"], []),
            ("nummerierte Scans", ["Scan_001.pdf", "Scan_002.pdf"], []),
            ("Web-Links ohne Endung", ["Angebot v2", "Angebot v3"], []),
            ("ungültiges Datum", ["Plan 2024-13-45.pdf", "Plan.pdf"], []),
            ("dreiteilige Versionsnummer", ["Konzept_v1.2.3.pdf", "Konzept_v1.2.4.pdf"], []),
            ("Wurzel mit nur einem Zeichen", ["A_v1.pdf", "A_v2.pdf"], []),
            ("ähnliche Wörter", ["Neustadt.pdf", "Neu.pdf"], []),
            ("dreistellige Zahl hinter final", ["Plakat final 123.pdf", "Plakat final.pdf"], []),
            ("Zahl ohne Marke und Datum ohne Wurzel", ["2024-03-01.pdf", "2024-04-01.pdf"], []),
            // Uhrzeiten sind keine Daten (zweistelliges Jahr): Bildschirmfotos desselben Tages sind keine Fassungen voneinander
            ("Bildschirmfotos deutsch (um)", ["Bildschirmfoto 2024-03-01 um 09.05.10.png", "Bildschirmfoto 2024-03-01 um 10.11.12.png", "Bildschirmfoto 2024-03-01 um 09.07.08.png"], []),
            ("Screenshots englisch (at)", ["Screenshot 2024-03-01 at 09.05.10.png", "Screenshot 2024-03-01 at 09.07.11.png"], []),
            ("Screenshots mit Bindestrichen", ["Screenshot_2024-03-01-09-05-10.png", "Screenshot_2024-03-01-09-07-11.png"], []),
            ("Uhrzeit hinter vollem Datum", ["Aufnahme 2024-03-01 09.05.10.m4a", "Aufnahme 2024-03-01 11.22.10.m4a"], []),
            ("Stand und vom mit zweistelligem Jahr gelten weiter", ["Preis vom 1.3.24.pdf", "Preis vom 1.4.24.pdf"], [["Preis vom 1.4.24.pdf", "Preis vom 1.3.24.pdf"]]),
            // Wortgrenzen und Datumsgrenzen
            ("Rev2 ist keine Version (v ohne Wortgrenze)", ["Rev2.pdf", "Rev3.pdf"], []),
            ("Gestalt ist nicht „alt“", ["Gestalt.pdf", "Gest.pdf"], []),
            ("31.02. gibt es nicht", ["Plan 31.02.2024.pdf", "Plan.pdf"], []),
            ("29.02.2023 gibt es nicht", ["Plan 29.02.2023.pdf", "Plan.pdf"], []),
            ("29.02.2024 gibt es (Schaltjahr)", ["Plan.pdf", "Plan 29.02.2024.pdf"], [["Plan 29.02.2024.pdf", "Plan.pdf"]]),
            ("Jahr vor 1990 ist kein Datum", ["Plan 1985-03-01.pdf", "Plan 1985-04-01.pdf"], []),
            ("Jahr nach 2100 ist kein Datum", ["Plan 2101-03-01.pdf", "Plan 2101-04-01.pdf"], []),
            ("Jahr 1990 und 2100 gelten", ["Plan 1990-01-01.pdf", "Plan 2100-12-31.pdf"], [["Plan 2100-12-31.pdf", "Plan 1990-01-01.pdf"]]),
            ("Version vor Datum", ["Plan_v2 2024-03-01.pdf", "Plan_v1 2024-04-01.pdf"], [["Plan_v2 2024-03-01.pdf", "Plan_v1 2024-04-01.pdf"]]),
        ]
    }

    private static func versionsKarten(_ namen: [String], pfade: [String]? = nil, daten: [Date?]? = nil) -> [VersionsKarte] {
        namen.enumerated().map { i, n in
            VersionsKarte(id: i + 1, name: n, endung: URL(fileURLWithPath: n).pathExtension, geaendert: daten?[i], groesse: 0, pfad: pfade?[i] ?? "")
        }
    }

    private static func versionenNamen() {
        registriere("Versionen/Namen: \(versionsFaelle.count) realistische Dateinamen (Fassungen und Nicht-Fassungen) gruppieren wie erwartet") {
            var fehler: [String] = []
            let faelle = versionsFaelle
            if faelle.count < 40 { fehler.append("nur \(faelle.count) Fälle") }
            for f in faelle {
                let gruppen = Versionen.gruppiere(versionsKarten(f.namen))
                let ist = gruppen.map { g in g.mitglieder.map { f.namen[$0.id - 1] } }
                if ist != f.gruppen { fehler.append("\(f.titel): \(ist) statt \(f.gruppen)") }
                // Je Eingabe-Reihenfolge dasselbe Ergebnis, jede Karte höchstens einmal.
                let umgekehrt = Versionen.gruppiere(versionsKarten(Array(f.namen.reversed())))
                let istUmgekehrt = umgekehrt.map { g in g.mitglieder.map { Array(f.namen.reversed())[$0.id - 1] } }
                if istUmgekehrt.map({ Set($0) }) != f.gruppen.map({ Set($0) }) { fehler.append("\(f.titel): andere Reihenfolge der Eingabe, andere Gruppen") }
                let alleIDs = gruppen.flatMap { $0.mitglieder.map { $0.id } }
                if alleIDs.count != Set(alleIDs).count { fehler.append("\(f.titel): Karte in mehreren Gruppen") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    private static func versionenAusgabe() {
        registriere("Versionen/Ausgabe: aktuell/veraltet, Begründung je Eintrag, Marken, Datum als Tie-Break, Gruppenreihenfolge, gleiche Datei, Zerlegung") {
            var fehler: [String] = []
            let tag = 86_400.0
            let j = SammlungTestdaten.jetzt
            func am(_ t: Double) -> Date { j.addingTimeInterval(t * tag) }
            // Aktuell, veraltet, Begründung; die Rangfolge hängt nicht von Änderungsdaten ab (v3 ist älteste Datei).
            let k = versionsKarten(["Konzept.pdf", "Konzept_v2.pdf", "Konzept_v3.pdf", "Konzept_final2.pdf", "Konzept_2024-03-01.pdf"],
                                   daten: [am(-1), am(-2), am(-30), am(-40), am(-50)])
            let g = Versionen.gruppiere(k)
            guard g.count == 1 else { return "erwartet eine Gruppe, \(g.count) erhalten" }
            let gr = g[0]
            if gr.wurzel != "Konzept" || gr.familie != "pdf" || gr.nurDatum { fehler.append("Gruppenkopf: \(gr.wurzel), \(gr.familie), nurDatum \(gr.nurDatum)") }
            if gr.aktuell.id != 4 || gr.veraltet.map({ $0.id }) != [3, 2, 5, 1] { fehler.append("Reihenfolge: \(gr.mitglieder.map { $0.id })") }
            let grund = Dictionary(uniqueKeysWithValues: gr.mitglieder.map { ($0.id, $0.begruendung) })
            if grund[2] != "Marke „v2“ → Version 2" || grund[4] != "Marke „final2“ → Endfassung 2" || grund[1] != "keine Versionsmarke (Ausgangsdatei)" || grund[5] != "Marke „2024-03-01“ → Stand 01.03.2024" {
                fehler.append("Begründungen: \(grund)")
            }
            if gr.mitglieder.first(where: { $0.id == 4 })?.marken != ["final2"] { fehler.append("Marken: \(gr.mitglieder.first { $0.id == 4 }?.marken ?? [])") }
            // Gleicher Rang: das jüngere Änderungsdatum liegt vorn, dann die größere Datei, dann die kleinere ID.
            let gleich = Versionen.gruppiere([
                VersionsKarte(id: 1, name: "Plan_final.pdf", endung: "pdf", geaendert: am(-5), groesse: 10, pfad: "/a/Plan_final.pdf"),
                VersionsKarte(id: 2, name: "Plan_final.pdf", endung: "pdf", geaendert: am(-1), groesse: 10, pfad: "/b/Plan_final.pdf"),
                VersionsKarte(id: 3, name: "Plan_v1.pdf", endung: "pdf", geaendert: am(0), groesse: 10, pfad: "/a/Plan_v1.pdf"),
                VersionsKarte(id: 4, name: "Plan_final.pdf", endung: "pdf", geaendert: nil, groesse: 99, pfad: "/c/Plan_final.pdf"),
                VersionsKarte(id: 5, name: "Plan_final.pdf", endung: "pdf", geaendert: am(-5), groesse: 20, pfad: "/d/Plan_final.pdf"),
            ])
            if gleich.first?.mitglieder.map({ $0.id }) != [2, 5, 1, 4, 3] { fehler.append("Tie-Break: \(gleich.first?.mitglieder.map { $0.id } ?? [])") }
            // Original und Kopie: Das jüngere Änderungsdatum entscheidet, ein Marken-Stand (v2) schlägt das Datum immer.
            func kopien(_ original: Double?, _ kopie: Double?, _ kopieName: String = "Brief Kopie.pdf") -> [Int]? {
                Versionen.gruppiere([VersionsKarte(id: 1, name: "Brief.pdf", endung: "pdf", geaendert: original.map(am), pfad: "/a"),
                                     VersionsKarte(id: 2, name: kopieName, endung: "pdf", geaendert: kopie.map(am), pfad: "/b")]).first?.mitglieder.map { $0.id }
            }
            if kopien(-9, -1) != [2, 1] || kopien(-1, -9) != [1, 2] || kopien(-3, -3) != [1, 2] || kopien(nil, -3) != [2, 1] || kopien(-3, nil) != [1, 2]
                || kopien(nil, nil) != [1, 2] || kopien(-9, -1, "Brief (2).pdf") != [2, 1] || kopien(-1, -9, "Brief (2).pdf") != [1, 2] || kopien(-1, -9, "Brief Kopie_v2.pdf")?.first != 2 {
                fehler.append("Original gegen Kopie")
            }
            if Versionen.gruppiere([VersionsKarte(id: 1, name: "Brief_v2.pdf", endung: "pdf", geaendert: am(-9), pfad: "/a"),
                                    VersionsKarte(id: 2, name: "Brief_v1.pdf", endung: "pdf", geaendert: am(-1), pfad: "/b")]).first?.aktuell.id != 1 { fehler.append("Versionsnummer schlägt Änderungsdatum nicht") }
            // Dieselbe Datei (gleicher Pfad) zählt einmal; mit nur ihr und einer Fassung bleibt es bei einer Gruppe aus zwei.
            let doppelt = Versionen.gruppiere(versionsKarten(["Konzept_v2.pdf", "Konzept_v2.pdf", "Konzept_v1.pdf"], pfade: ["/a/x.pdf", "/a/x.pdf", "/a/y.pdf"]))
            if doppelt.count != 1 || doppelt[0].mitglieder.count != 2 { fehler.append("gleicher Pfad: \(doppelt.map { $0.mitglieder.map { $0.id } })") }
            if !Versionen.gruppiere(versionsKarten(["Konzept_v2.pdf", "Konzept_v2.pdf"], pfade: ["/a/x.pdf", "/a/x.pdf"])).isEmpty { fehler.append("dieselbe Datei zweimal bildet eine Gruppe") }
            // Datumsreihen sind erkennbar (nurDatum), Ausgangsdatei plus datierter Stand nicht.
            if Versionen.gruppiere(versionsKarten(["Logo_2024-03-01.ai", "Logo_2024-05-17.ai"])).first?.nurDatum != true { fehler.append("Datumsreihe nicht als nurDatum markiert") }
            if Versionen.gruppiere(versionsKarten(["Logo.ai", "Logo_2024-05-17.ai"])).first?.nurDatum != false { fehler.append("Ausgangsdatei + Datum als nurDatum markiert") }
            // Mehrere Gruppen: nach dem Datum ihrer aktuellen Fassung, jüngste zuerst; unbekanntes Datum zuletzt; Karten ohne Endung nehmen nicht teil.
            let mehrere = versionsKarten(["A1_v1.pdf", "A1_v2.pdf", "B1_v1.pdf", "B1_v2.pdf", "C1_v1.pdf", "C1_v2.pdf", "Web v1", "Web v2"],
                                         daten: [am(-9), am(-8), am(-3), am(-2), nil, nil, am(0), am(0)])
            if Versionen.gruppiere(mehrere).map({ $0.wurzel }) != ["B1", "A1", "C1"] { fehler.append("Gruppenreihenfolge: \(Versionen.gruppiere(mehrere).map { $0.wurzel })") }
            // Zerlegung im Einzelnen: gestapelte Marken, Wurzel in Originalschreibweise, Vergleichsform.
            let z = Versionen.zerlege(name: "Plakat_A3_final_v2 (2).PDF", endung: "PDF")
            if z.wurzel != "Plakat_A3" || z.schluessel != "plakat a3" || z.marken.map({ $0.text }) != ["final", "v2", "(2)"] { fehler.append("Zerlegung: \(z)") }
            let u = Versionen.zerlege(name: "Ku\u{308}chenplan – NEU.pdf", endung: "pdf")
            if u.schluessel != "k\u{FC}chenplan" || u.marken.map({ $0.text }) != ["NEU"] { fehler.append("Zerlegung mit Umlaut: \(u.schluessel.debugDescription) \(u.marken)") }
            if !Versionen.zerlege(name: "Final.pdf", endung: "pdf").marken.isEmpty { fehler.append("ganzer Name als Marke abgetrennt") }
            if Versionen.familie(endung: "JPEG") != "jpg" || Versionen.familie(endung: "indd") == Versionen.familie(endung: "idml") { fehler.append("Familien") }
            // Aus Sammlungskarten (Weg der Oberfläche).
            let sk = SammlungKarte(id: 7, boardID: 1, pfad: "/x/Konzept_v2.pdf", name: "Konzept_v2.pdf", endung: "pdf", kategorie: "pdf", groesse: 5, dateiGeaendert: j.timeIntervalSince1970)
            if VersionsKarte(sk) != VersionsKarte(id: 7, name: "Konzept_v2.pdf", endung: "pdf", geaendert: j, groesse: 5, pfad: "/x/Konzept_v2.pdf") { fehler.append("VersionsKarte aus SammlungKarte") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    private static func versionenLeistung() {
        registriere("Versionen/Leistung: 20 000 Karten gruppieren unter 500 ms (Rechenzeit, schnellster von 3 Läufen; Debug-Build)") {
            var z = SammlungTestZufall(11)
            let woerter = ["Plakat", "Flyer", "Konzept", "Angebot", "Bericht", "Logo", "Katalog", "Einladung", "Speisekarte", "Handbuch", "Foto", "Skizze", "Layout", "Brosch\u{FC}re", "Men\u{FC}karte"]
            let marken = ["", "", "", "_v2", " v3", "-v10", "_final", "_final2", " (2)", " Kopie", "_alt", "_neu", "_2024-03-01", " 20240415", " 01.03.2024", "_endg\u{FC}ltig", " Version 4", "_korrektur"]
            let endungen = ["pdf", "pdf", "indd", "jpg", "jpeg", "png", "ai", "docx"]
            let j = SammlungTestdaten.jetzt
            let karten: [VersionsKarte] = (0..<20_000).map { i in
                let wurzel = z.wahl(woerter) + " " + String(z.bis(300)) + (z.ja(20) ? " A5" : "")
                let endung = z.wahl(endungen)
                return VersionsKarte(id: i + 1, name: wurzel + z.wahl(marken) + "." + endung, endung: endung,
                                     geaendert: z.ja(90) ? j.addingTimeInterval(-Double(z.bis(900 * 86_400))) : nil, groesse: z.bis(1_000_000), pfad: "/p/\(i)")
            }
            var ms: [Double] = [], gruppen: [Versionsgruppe] = []
            for _ in 0..<3 { let s = rechenzeitMs(); gruppen = Versionen.gruppiere(karten); ms.append(rechenzeitMs() - s) }   // Rechenzeit: eine belastete Maschine kippt den Test nicht
            let sortiert = ms.sorted()          // Die Grenze gilt für den schnellsten Lauf (siehe Sammlungen/Leistung), angegeben wird der Median.
            let median = sortiert[1]
            FileHandle.standardError.write(Data("VERSIONEN-MESSUNG (Debug) 20000 Karten: \(Int(median.rounded())) ms (Median von 3), \(gruppen.count) Gruppen, \(gruppen.reduce(0) { $0 + $1.mitglieder.count }) Mitglieder\n".utf8))
            var fehler: [String] = []
            if sortiert[0] > 500 { fehler.append("Gruppieren: \(Int(sortiert[0])) ms (Grenze 500 ms)") }
            if gruppen.count < 1_000 { fehler.append("nur \(gruppen.count) Gruppen – Testdaten zu dünn") }
            let ids = gruppen.flatMap { $0.mitglieder.map { $0.id } }
            if ids.count != Set(ids).count { fehler.append("Karte in mehreren Gruppen") }
            if gruppen.contains(where: { $0.mitglieder.count < 2 }) { fehler.append("Gruppe mit weniger als zwei Mitgliedern") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}
#endif
