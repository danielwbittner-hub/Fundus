import Foundation

/// Kopieren und Weitergeben von Karten und Boards. Jede Kopie bekommt überall neue Kennungen: Die Bibliothek führt Karten,
/// Spalten, Labels und Verknüpfungen unter ihrer Kennung – eine doppelte zöge die Zeile auf das andere Board.
extension KanbanVerweis {
    var kopie: KanbanVerweis { KanbanVerweis(pfad: pfad, lesezeichen: lesezeichen, istOrdner: istOrdner) }
}

extension KanbanKarte {
    /// `labelIDs`: alte → neue Label-Kennung (beim Kopieren eines ganzen Boards).
    func kopie(labelIDs: [String: String] = [:]) -> KanbanKarte {
        var k = self
        k.id = KanbanBoard.neueID()
        k.erstellt = Date().timeIntervalSince1970
        k.labels = Set(labels.map { labelIDs[$0] ?? $0 })
        k.verweise = verweise.map(\.kopie)
        return k
    }

    /// Notizzettel oder Textfeld: Die erste Zeile wird Titel, der Rest Notiz. Eine Liste oder eine sehr lange erste Zeile bleibt
    /// ganz in der Notiz, sonst verlöre sie ihr Format oder ihr Ende.
    static func ausText(_ text: String) -> KanbanKarte {
        let sauber = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var zeilen = sauber.components(separatedBy: "\n")
        let erste = zeilen.removeFirst()
        if erste.hasPrefix("- ") { return KanbanKarte(titel: "Liste", notiz: sauber) }
        let titel = erste.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "* "))
        if titel.isEmpty { return KanbanKarte(titel: "Notiz", notiz: sauber) }
        if titel.count > 80 { return KanbanKarte(titel: String(titel.prefix(80)) + " …", notiz: sauber) }
        return KanbanKarte(titel: titel, notiz: zeilen.joined(separator: "\n").trimmingCharacters(in: .newlines))
    }
}

extension KanbanFaellig {
    /// Der Kalendertag in `tage` Tagen, als „2027-03-05“.
    static func tag(in tage: Int, ab heute: Date = Date()) -> String {
        tag(Calendar(identifier: .gregorian).date(byAdding: .day, value: tage, to: heute) ?? heute)
    }
}

extension KanbanBoard {
    /// Die Karte direkt unter dem Original noch einmal.
    mutating func dupliziere(karte: String) {
        guard let o = ort(karte) else { return }
        var neu = spalten[o.spalte].karten[o.karte].kopie()
        neu.titel += " Kopie"
        neu.archiviert = false
        spalten[o.spalte].karten.insert(neu, at: o.karte + 1)
    }

    /// Neue Karten oben in einer Spalte, in der gegebenen Reihenfolge.
    mutating func fuegeOben(_ karten: [KanbanKarte], in spalte: String) {
        guard let s = spalten.firstIndex(where: { $0.id == spalte }) else { return }
        spalten[s].karten.insert(contentsOf: karten, at: 0)
    }

    func kopie(name: String) -> KanbanBoard {
        var labelIDs: [String: String] = [:]
        var neu = KanbanBoard(name: name)
        neu.labels = labels.map { alt in
            var l = alt
            l.id = Self.neueID()
            labelIDs[alt.id] = l.id
            return l
        }
        neu.spalten = spalten.map { alt in
            var s = alt
            s.id = Self.neueID()
            s.karten = alt.karten.map { $0.kopie(labelIDs: labelIDs) }
            return s
        }
        neu.verweise = verweise.map(\.kopie)
        return neu
    }

    /// Offene Karten mit Termin als Kalenderdatei (ganztägig). nil = es gibt keine. Die Kennung der Karte ist die des Termins,
    /// ein erneuter Import trifft so denselben Eintrag.
    /// shortcut: ohne Zeilenfaltung (RFC 5545 nur „SHOULD“), Apple Kalender und Outlook lesen lange Zeilen.
    func kalender(jetzt: Date = Date()) -> String? {
        func sauber(_ t: String) -> String {
            t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: "\\n")
        }
        let stempel = DateFormatter()
        stempel.locale = Locale(identifier: "en_US_POSIX")
        stempel.timeZone = TimeZone(identifier: "UTC")
        stempel.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        var zeilen: [String] = []
        for s in spalten where !s.erledigt {
            for k in s.sichtbare {
                guard let f = k.faellig, let tag = KanbanFaellig.datum(f) else { continue }
                zeilen += ["BEGIN:VEVENT", "UID:\(k.id)@fundus", "DTSTAMP:\(stempel.string(from: jetzt))",
                           "DTSTART;VALUE=DATE:\(f.replacingOccurrences(of: "-", with: ""))",
                           "DTEND;VALUE=DATE:\(KanbanFaellig.tag(in: 1, ab: tag).replacingOccurrences(of: "-", with: ""))",
                           "SUMMARY:\(sauber(k.titel))", "DESCRIPTION:\(sauber("\(name) · \(s.name)"))", "END:VEVENT"]
            }
        }
        guard !zeilen.isEmpty else { return nil }
        return (["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//dwbkd.de//FUNDUS//DE"] + zeilen + ["END:VCALENDAR", ""])
            .joined(separator: "\r\n")
    }

    /// Der Stand als Text für eine Mail: ohne archivierte Karten, ohne Notizen und ohne Verknüpfungen (Pfade verrieten den
    /// Benutzernamen). In Fertig-Spalten zählt keine Fälligkeit mehr.
    func uebersicht(heute: Date = Date()) -> String {
        let stil = Date.FormatStyle.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "de_DE"))
        var zeilen = ["\(name) – Stand \(heute.formatted(stil))"]
        for s in spalten where !s.sichtbare.isEmpty {
            zeilen += ["", "\(s.name) (\(s.sichtbare.count))"]
            for k in s.sichtbare {
                var zusatz: [String] = []
                if !s.erledigt, let f = k.faellig { zusatz.append("fällig \(KanbanFaellig.kurz(f, heute: heute))") }
                let c = k.checkliste
                if c.gesamt > 0 { zusatz.append("\(c.fertig) von \(c.gesamt) Punkten") }
                let titel = k.titel.replacingOccurrences(of: "\n", with: " ")
                zeilen.append("– \(titel)" + (zusatz.isEmpty ? "" : " (\(zusatz.joined(separator: ", ")))"))
            }
        }
        return zeilen.joined(separator: "\n")
    }
}
