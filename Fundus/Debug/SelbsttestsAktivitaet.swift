#if DEBUG
import Foundation

extension Selbsttests {
    static func gruppeAktivitaet() {
        aktivitaetAbfragen()
        aktivitaetZeitleiste()
    }

    // MARK: Abfragen

    private static func aktivitaetAbfragen() {
        registriereBeideModi("Aktivitaet/Abfragen: zuletzt geändert/hinzugefügt, lange unberührt (Schwelle), ohne Mappe/Bereich, ohne Tags, fehlende Dateien") {
            await basisTestordner("aktivitaet-abfragen") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                var fehler: [String] = []
                // Alle Karten außer Nr. 4 weit weg vom einzigen Bereich; Nr. 2 liegt in einer Mappe (aus den Testdaten), Nr. 4 in dem Bereich.
                var karten = SammlungTestdaten.vorlagenKarten
                for i in karten.indices where i != 3 { karten[i].x = 5_000 }
                let ids = SammlungTestdaten.fuegeEin(sicht, karten)
                guard await a.fuegeRahmen(board: 1, name: "Bereich", x: 0, y: 0, breite: 500, hoehe: 500, farbe: 1, reihenfolge: 0) != nil else { return "Bereich nicht angelegt" }
                func nr(_ n: [Int]) -> [Int] { n.map { ids[$0 - 1] } }
                let jetzt = SammlungTestdaten.jetzt
                func liste(_ v: SammlungVorlage, _ limit: Int? = nil) async -> [Int] { await a.sammlungIDs(v.abfrage, sortierung: v.sortierung, limit: limit, jetzt: jetzt) }
                let faelle: [(String, SammlungVorlage, [Int])] = [
                    ("zuletzt geändert", Aktivitaet.zuletztGeaendert(), [11, 4]),
                    ("zuletzt hinzugefügt", Aktivitaet.zuletztHinzugefuegt(), [12, 10, 1, 4, 7]),
                    ("lange unberührt (365)", Aktivitaet.langeUnberuehrt(), [3, 6]),
                    ("lange unberührt (100)", Aktivitaet.langeUnberuehrt(tage: 100), [3, 6, 5]),
                    ("lange unberührt (0)", Aktivitaet.langeUnberuehrt(tage: 0), [3, 6, 5, 2, 8, 7, 4, 11, 1]),
                    ("lange unberührt (10000)", Aktivitaet.langeUnberuehrt(tage: 10_000), []),
                    ("ohne Mappe oder Bereich", Aktivitaet.ohneMappeOderBereich(), [1, 3, 5, 6, 7, 8, 9, 10, 11, 12]),
                    ("ohne Tags", Aktivitaet.ohneTags(), [1, 3, 5, 9, 11, 12]),
                    ("fehlende Dateien", Aktivitaet.fehlendeDateien(), [4]),
                ]
                for (name, v, soll) in faelle {
                    let ist = await liste(v)
                    if ist != nr(soll) { fehler.append("\(name): \(ist.map { ids.firstIndex(of: $0).map { $0 + 1 } ?? 0 }) statt \(soll)") }
                    let alle = await a.sammlungKarten(SammlungAbfrage(), jetzt: jetzt)
                    let swift = v.sortierung.sortiere(v.abfrage.filtere(alle, jetzt: jetzt)).map { $0.id }
                    if swift != nr(soll) { fehler.append("\(name): Swift-Auswertung weicht ab") }
                }
                // Begrenzung und Schlüssel.
                let begrenzt = await liste(Aktivitaet.zuletztHinzugefuegt(), 2)
                if begrenzt != nr([12, 10]) { fehler.append("Begrenzung auf 2: \(begrenzt)") }
                let schluessel = faelle.map { $0.1.schluessel }
                if Set(schluessel).count != 6 || !schluessel.allSatisfy({ $0.hasPrefix("aktivitaet.") }) { fehler.append("Schlüssel: \(schluessel)") }
                if Aktivitaet.unberuehrtTage != 365 { fehler.append("Voreinstellung der Schwelle: \(Aktivitaet.unberuehrtTage)") }
                // Der Weg der Oberfläche: Karten laden, nach „hinzugefügt“ in die Zeitleiste ordnen (Berlin, Freitag 15.01.2027 09:00).
                let alleKarten = await a.sammlungKarten(SammlungAbfrage(), sortierung: .hinzugefuegtNeuZuerst, jetzt: jetzt)
                let berlin = Aktivitaet.kalender(zeitzone: TimeZone(identifier: "Europe/Berlin")!)
                let leiste = Aktivitaet.zeitleiste(alleKarten, datum: { $0.hinzugefuegtAm }, jetzt: jetzt, kalender: berlin)
                let sollLeiste: [(String, [Int])] = [("Heute", [12, 10]), ("Diese Woche", [1]), ("Letzte Woche", [4]), ("Dezember 2026", [7, 8, 2]),
                                                     ("Januar 2026", [5, 6]), ("Älter", [11, 3]), ("Ohne Datum", [9])]
                if leiste.map({ $0.titel }) != sollLeiste.map({ $0.0 }) || leiste.map({ $0.eintraege.map { $0.id } }) != sollLeiste.map({ nr($0.1) }) {
                    fehler.append("Zeitleiste der geladenen Karten: \(leiste.map { ($0.titel, $0.eintraege.map { k in ids.firstIndex(of: k.id).map { $0 + 1 } ?? 0 }) })")
                }
                // Keine neue Spur: Die Abfragen lesen nur, die Tabelle `eintrag` hat keine Spalte „zuletzt geöffnet“.
                let spalten = sicht.lies("SELECT name FROM pragma_table_info('eintrag')") { $0.text(0) }
                if spalten.contains(where: { $0.contains("geoeffnet") || $0.contains("zugriff") }) { fehler.append("unerwartete Spalte in eintrag: \(spalten)") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    // MARK: Zeitleiste

    nonisolated private static func zeitpunkt(_ k: Calendar, _ jahr: Int, _ monat: Int, _ tag: Int, _ std: Int = 0, _ min: Int = 0, _ sek: Int = 0) -> Date {
        k.date(from: DateComponents(year: jahr, month: monat, day: tag, hour: std, minute: min, second: sek)) ?? .distantPast
    }

    private typealias ZeitEintrag = (name: String, datum: Date?)

    private static func zeitleisteFall(_ titel: String, _ jetzt: Date, _ kalender: Calendar, monate: Int = 12, _ eintraege: [ZeitEintrag], _ soll: [(String, [String])]) -> String? {
        let abschnitte = Aktivitaet.zeitleiste(eintraege, datum: { $0.datum }, jetzt: jetzt, kalender: kalender, monate: monate)
        let ist = abschnitte.map { ($0.titel, $0.eintraege.map { $0.name }) }
        var fehler: [String] = []
        if ist.count != soll.count || zip(ist, soll).contains(where: { $0.0 != $1.0 || $0.1 != $1.1 }) { fehler.append("\(titel): \(ist) statt \(soll)") }
        if abschnitte.map({ $0.anzahl }) != soll.map({ $0.1.count }) || abschnitte.reduce(0, { $0 + $1.anzahl }) != eintraege.count { fehler.append("\(titel): Zähler \(abschnitte.map { $0.anzahl })") }
        return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
    }

    private static func aktivitaetZeitleiste() {
        registriere("Aktivitaet/Zeitleiste: Abschnitte, Wochenbeginn Montag, Monatsnamen, Grenzen, Zukunft, ohne Datum, Zähler") {
            var fehler: [String] = []
            let k = Aktivitaet.kalender(zeitzone: TimeZone(identifier: "Europe/Berlin")!)
            if k.firstWeekday != 2 || k.minimumDaysInFirstWeek != 4 || k.locale?.identifier != "de_DE" || k.timeZone.identifier != "Europe/Berlin" { fehler.append("Kalender: \(k.firstWeekday), \(k.minimumDaysInFirstWeek), \(String(describing: k.locale?.identifier))") }
            func z(_ j: Int, _ m: Int, _ t: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Date { zeitpunkt(k, j, m, t, h, mi, s) }
            // Mittwoch, 18.03.2026, 14:30: Woche ab Montag 16.03., letzte Woche ab 09.03., Monat ab 01.03.
            let eintraege: [ZeitEintrag] = [
                ("jetzt", z(2026, 3, 18, 14, 30)), ("heute 00:00", z(2026, 3, 18)), ("Zukunft", z(2026, 3, 20, 9)),
                ("gestern 23:59:59", z(2026, 3, 17, 23, 59, 59)), ("gestern 00:00", z(2026, 3, 17)),
                ("Montag 09:00", z(2026, 3, 16, 9)), ("Sonntag 23:59:59", z(2026, 3, 15, 23, 59, 59)), ("Montag davor 00:00", z(2026, 3, 9)),
                ("08.03. 23:59", z(2026, 3, 8, 23, 59)), ("01.03. 00:00", z(2026, 3, 1)),
                ("28.02. 23:59:59", z(2026, 2, 28, 23, 59, 59)), ("01.02. 00:00", z(2026, 2, 1)), ("15.01.", z(2026, 1, 15, 12)),
                ("01.03.2025 00:00", z(2025, 3, 1)), ("28.02.2025 23:59:59", z(2025, 2, 28, 23, 59, 59)), ("alt", z(2019, 6, 1)), ("ohne", nil),
            ]
            let jetzt = z(2026, 3, 18, 14, 30)
            let soll: [(String, [String])] = [
                ("Heute", ["Zukunft", "jetzt", "heute 00:00"]), ("Gestern", ["gestern 23:59:59", "gestern 00:00"]), ("Diese Woche", ["Montag 09:00"]),
                ("Letzte Woche", ["Sonntag 23:59:59", "Montag davor 00:00"]), ("Dieser Monat", ["08.03. 23:59", "01.03. 00:00"]),
                ("Februar 2026", ["28.02. 23:59:59", "01.02. 00:00"]), ("Januar 2026", ["15.01."]), ("März 2025", ["01.03.2025 00:00"]),
                ("Älter", ["28.02.2025 23:59:59", "alt"]), ("Ohne Datum", ["ohne"]),
            ]
            if let f = zeitleisteFall("Mittwoch 18.03.2026", jetzt, k, eintraege, soll) { fehler.append(f) }
            // Weniger Monate: der Rest fällt nach „Älter“.
            let ohneMonate: [(String, [String])] = Array(soll.prefix(5)) + [
                ("Älter", ["28.02. 23:59:59", "01.02. 00:00", "15.01.", "01.03.2025 00:00", "28.02.2025 23:59:59", "alt"]), ("Ohne Datum", ["ohne"])]
            if let f = zeitleisteFall("ohne Monatsabschnitte", jetzt, k, monate: 0, eintraege, ohneMonate) { fehler.append(f) }
            let einMonat: [(String, [String])] = Array(soll.prefix(5)) + [("Februar 2026", ["28.02. 23:59:59", "01.02. 00:00"]),
                                                                          ("Älter", ["15.01.", "01.03.2025 00:00", "28.02.2025 23:59:59", "alt"]), ("Ohne Datum", ["ohne"])]
            if let f = zeitleisteFall("ein Monat", jetzt, k, monate: 1, eintraege, einMonat) { fehler.append(f) }
            // Gleiche Zeitpunkte behalten die Reihenfolge der Eingabe; leere Eingabe = keine Abschnitte.
            let gleich: [ZeitEintrag] = [("b", z(2026, 3, 18, 8)), ("a", z(2026, 3, 18, 8)), ("c", z(2026, 3, 18, 9))]
            if let f = zeitleisteFall("gleiche Zeitpunkte", jetzt, k, gleich, [("Heute", ["c", "b", "a"])]) { fehler.append(f) }
            if !Aktivitaet.zeitleiste([ZeitEintrag](), datum: { $0.datum }, jetzt: jetzt, kalender: k).isEmpty { fehler.append("leere Eingabe liefert Abschnitte") }
            // Frühjahrs-Umstellung (So 29.03.2026 hat 23 Stunden), jetzt = Montag 00:30. Ein 24-Stunden-Rechner
            // würde „Sa 23:30“ noch zu „Gestern“ zählen.
            let fruehjahr: [ZeitEintrag] = [("Mo 00:15", z(2026, 3, 30, 0, 15)), ("Mo 00:00", z(2026, 3, 30)), ("So 23:59:59", z(2026, 3, 29, 23, 59, 59)),
                                            ("So 00:00", z(2026, 3, 29)), ("Sa 23:30", z(2026, 3, 28, 23, 30))]
            if let f = zeitleisteFall("Frühjahrs-Umstellung", z(2026, 3, 30, 0, 30), k, fruehjahr,
                                      [("Heute", ["Mo 00:15", "Mo 00:00"]), ("Gestern", ["So 23:59:59", "So 00:00"]), ("Letzte Woche", ["Sa 23:30"])]) { fehler.append(f) }
            // Herbst-Umstellung (So 25.10.2026 hat 25 Stunden), jetzt = Montag 00:30. Ein 24-Stunden-Rechner würde „So 00:30“ nicht mehr zu „Gestern“ zählen.
            let herbst: [ZeitEintrag] = [("Mo 00:00", z(2026, 10, 26)), ("So 23:59:59", z(2026, 10, 25, 23, 59, 59)), ("So 00:30", z(2026, 10, 25, 0, 30)),
                                         ("So 00:00", z(2026, 10, 25)), ("Sa 23:59:59", z(2026, 10, 24, 23, 59, 59))]
            if let f = zeitleisteFall("Herbst-Umstellung", z(2026, 10, 26, 0, 30), k, herbst,
                                      [("Heute", ["Mo 00:00"]), ("Gestern", ["So 23:59:59", "So 00:30", "So 00:00"]), ("Letzte Woche", ["Sa 23:59:59"])]) { fehler.append(f) }
            // Am Tag der Umstellung selbst: „Heute“ beginnt um Mitternacht, nicht 24 Stunden vor jetzt.
            let umstellungsTag: [ZeitEintrag] = [("So 03:30", z(2026, 3, 29, 3, 30)), ("So 01:59:59", z(2026, 3, 29, 1, 59, 59)), ("So 00:00", z(2026, 3, 29)), ("Sa 23:59:59", z(2026, 3, 28, 23, 59, 59))]
            if let f = zeitleisteFall("am Umstellungstag", z(2026, 3, 29, 4), k, umstellungsTag,
                                      [("Heute", ["So 03:30", "So 01:59:59", "So 00:00"]), ("Gestern", ["Sa 23:59:59"])]) { fehler.append(f) }
            // Woche über den Jahreswechsel (Donnerstag 01.01.2026): Woche ab Mo 29.12., Monatsnamen mit Jahr.
            let jahr: [ZeitEintrag] = [("01.01. 00:00", z(2026, 1, 1)), ("31.12. 23:59:59", z(2025, 12, 31, 23, 59, 59)), ("30.12.", z(2025, 12, 30, 10)),
                                       ("29.12. 00:00", z(2025, 12, 29)), ("28.12. 23:59:59", z(2025, 12, 28, 23, 59, 59)), ("22.12. 00:00", z(2025, 12, 22)),
                                       ("21.12. 23:59:59", z(2025, 12, 21, 23, 59, 59)), ("31.01.2025", z(2025, 1, 31, 23)), ("31.12.2024", z(2024, 12, 31, 23, 59))]
            if let f = zeitleisteFall("Jahreswechsel", z(2026, 1, 1, 12), k, jahr,
                                      [("Heute", ["01.01. 00:00"]), ("Gestern", ["31.12. 23:59:59"]), ("Diese Woche", ["30.12.", "29.12. 00:00"]),
                                       ("Letzte Woche", ["28.12. 23:59:59", "22.12. 00:00"]), ("Dezember 2025", ["21.12. 23:59:59"]), ("Januar 2025", ["31.01.2025"]), ("Älter", ["31.12.2024"])]) { fehler.append(f) }
            // Die Woche beginnt im Vormonat (Mittwoch 01.04.2026): „Diese Woche“ geht vor „Dieser Monat“ und dem Monatsabschnitt.
            let monatsanfang: [ZeitEintrag] = [("01.04. 09:00", z(2026, 4, 1, 9)), ("30.03.", z(2026, 3, 30, 12)), ("25.03.", z(2026, 3, 25)), ("10.03.", z(2026, 3, 10))]
            if let f = zeitleisteFall("Woche im Vormonat", z(2026, 4, 1, 10), k, monatsanfang,
                                      [("Heute", ["01.04. 09:00"]), ("Diese Woche", ["30.03."]), ("Letzte Woche", ["25.03."]), ("März 2026", ["10.03."])]) { fehler.append(f) }
            // Montag 00:00:00 genau: Heute reicht von da an, die Woche ist nur dieser Tag.
            let montag: [ZeitEintrag] = [("jetzt", z(2026, 3, 16)), ("So 23:59:59", z(2026, 3, 15, 23, 59, 59))]
            if let f = zeitleisteFall("Montag um Mitternacht", z(2026, 3, 16), k, montag, [("Heute", ["jetzt"]), ("Gestern", ["So 23:59:59"])]) { fehler.append(f) }
            // Dieselben Zeitpunkte, andere Zeitzone: der Kalender entscheidet.
            let utc = Aktivitaet.kalender(zeitzone: TimeZone(identifier: "UTC")!)
            let x = zeitpunkt(utc, 2026, 3, 17, 23, 30), jetztUTC = zeitpunkt(utc, 2026, 3, 18, 13, 50)     // Berlin: 00:30 und 14:50 am 18.; Los Angeles: 16:30 am 17. und 06:50 am 18.
            let la = Aktivitaet.kalender(zeitzone: TimeZone(identifier: "America/Los_Angeles")!)
            if let f = zeitleisteFall("Berlin", jetztUTC, k, [("x", x)], [("Heute", ["x"])]) { fehler.append(f) }
            if let f = zeitleisteFall("Los Angeles", jetztUTC, la, [("x", x)], [("Gestern", ["x"])]) { fehler.append(f) }
            // Umstellung um Mitternacht (São Paulo 04.11.2018: der Tag beginnt um 01:00), jetzt = Montag.
            let sp = Aktivitaet.kalender(zeitzone: TimeZone(identifier: "America/Sao_Paulo")!)
            func zs(_ t: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0) -> Date { zeitpunkt(sp, 2018, 11, t, h, m, s) }
            if let f = zeitleisteFall("São Paulo", zs(5, 10), sp, [("So 01:00", zs(4, 1)), ("So 12:00", zs(4, 12)), ("Sa 23:59:59", zs(3, 23, 59, 59))],
                                      [("Gestern", ["So 12:00", "So 01:00"]), ("Letzte Woche", ["Sa 23:59:59"])]) { fehler.append(f) }
            // Am Umstellungstag selbst (São Paulo So 04.11.2018): „Gestern“ beginnt um 00:00 des Vortags, nicht um 01:00 wie „Heute“.
            if let f = zeitleisteFall("São Paulo am Umstellungstag", zs(4, 12), sp,
                                      [("So 01:00", zs(4, 1)), ("Sa 23:59:59", zs(3, 23, 59, 59)), ("Sa 00:30", zs(3, 0, 30)), ("Sa 00:00", zs(3, 0)), ("Fr 23:59:59", zs(2, 23, 59, 59))],
                                      [("Heute", ["So 01:00"]), ("Gestern", ["Sa 23:59:59", "Sa 00:30", "Sa 00:00"]), ("Diese Woche", ["Fr 23:59:59"])]) { fehler.append(f) }
            // Wochen- und Monatsgrenzen ohne Mitternacht (Havanna: Sommerzeit beginnt So 12.03.2023 um 00:00). Nur wenn die Zeitzonendaten dieses
            // Systems die Lücke kennen; sonst gäbe es nichts zu prüfen (São Paulo oben prüft sie unbedingt).
            let ha = Aktivitaet.kalender(zeitzone: TimeZone(identifier: "America/Havana")!)
            if ha.component(.hour, from: ha.startOfDay(for: zeitpunkt(ha, 2023, 3, 12, 12))) == 1 {
                func zh(_ m: Int, _ t: Int, _ h: Int, _ mi: Int = 0) -> Date { zeitpunkt(ha, 2023, m, t, h, mi) }
                if let f = zeitleisteFall("Havanna am Umstellungstag", zh(3, 12, 12), ha, [("So 01:00", zh(3, 12, 1)), ("Sa 00:30", zh(3, 11, 0, 30)), ("Fr 00:30", zh(3, 10, 0, 30))],
                                          [("Heute", ["So 01:00"]), ("Gestern", ["Sa 00:30"]), ("Diese Woche", ["Fr 00:30"])]) { fehler.append(f) }
                // Am Montag nach der Umstellung gilt die Wochengrenze wieder um 00:00: Die Woche beginnt heute, der Samstag davor und der Montag
                // der Vorwoche (06.03. 00:30, nach deren Beginn um 00:00) gehören beide zur letzten Woche.
                if let f = zeitleisteFall("Havanna Montag danach", zh(3, 13, 12), ha, [("Mo 00:30", zh(3, 13, 0, 30)), ("So 00:30", zh(3, 12, 1, 30)), ("Sa 00:30", zh(3, 11, 0, 30)), ("Mo davor 00:30", zh(3, 6, 0, 30))],
                                          [("Heute", ["Mo 00:30"]), ("Gestern", ["So 00:30"]), ("Letzte Woche", ["Sa 00:30", "Mo davor 00:30"])]) { fehler.append(f) }
            }
            // Wochengrenze in der Woche nach der Umstellung (Berlin, So 29.03.2026): „Letzte Woche“ beginnt Mo 23.03. um 00:00 (nicht 24 h × 7 früher).
            let nachUmstellung: [ZeitEintrag] = [("Mi 12:00", z(2026, 4, 1, 12)), ("Mo 00:00", z(2026, 3, 30)), ("So 23:59", z(2026, 3, 29, 23, 59)), ("Mo davor 00:00", z(2026, 3, 23)),
                                                 ("So davor 23:59", z(2026, 3, 22, 23, 59))]
            if let f = zeitleisteFall("Woche nach der Umstellung", z(2026, 4, 1, 14), k, nachUmstellung,
                                      [("Heute", ["Mi 12:00"]), ("Diese Woche", ["Mo 00:00"]), ("Letzte Woche", ["So 23:59", "Mo davor 00:00"]), ("März 2026", ["So davor 23:59"])]) { fehler.append(f) }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}
#endif
