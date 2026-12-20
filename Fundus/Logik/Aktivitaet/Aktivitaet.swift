import Foundation

/// Ein Abschnitt der Zeitleiste („Heute“, „Gestern“ …) mit seinen Einträgen, jüngster zuerst.
struct AktivitaetsAbschnitt<T> {
    enum Art: Hashable, Sendable {
        case heute, gestern, dieseWoche, letzteWoche, dieserMonat
        case monat(jahr: Int, monat: Int)
        case aelter, ohneDatum
    }

    var art: Art
    var titel: String
    var eintraege: [T]
    var anzahl: Int { eintraege.count }
}

extension AktivitaetsAbschnitt: Equatable where T: Equatable {}
extension AktivitaetsAbschnitt: Sendable where T: Sendable {}

/// Aktivität der Bibliothek aus den vorhandenen Feldern: „Hinzugefügt“ = Zeitpunkt des Hinzufügens zu FUNDUS, „Geändert“ = Änderungsdatum
/// der Datei beim Hinzufügen (die App schreibt es danach nicht neu). Es gibt bewusst kein „zuletzt geöffnet“.
/// Die Abfragen laufen über denselben SQL-Weg wie die Sammlungen (`Ablage.sammlungKarten`); die Zeitleiste ist eine reine Funktion.
enum Aktivitaet {
    static let unberuehrtTage = SammlungVorlagen.unberuehrtTage

    // MARK: Abfragen

    static func zuletztGeaendert(tage: Int = 30) -> SammlungVorlage {
        SammlungVorlage(schluessel: "aktivitaet.zuletztGeaendert", name: "Zuletzt geändert", symbol: "pencil.circle",
                        abfrage: SammlungAbfrage(.alle, [.init(.geaendert(.innerhalb(tage: tage)))]), sortierung: .geaendertNeuZuerst)
    }

    static func zuletztHinzugefuegt(tage: Int = SammlungVorlagen.neuTage) -> SammlungVorlage {
        var v = SammlungVorlagen.zuletztHinzugefuegt
        v.schluessel = "aktivitaet.zuletztHinzugefuegt"
        v.abfrage = SammlungAbfrage(.alle, [.init(.hinzugefuegt(.innerhalb(tage: tage)))])
        return v
    }

    /// Länger als `tage` Tage weder hinzugefügt noch geändert (Schwelle einstellbar), älteste zuerst.
    static func langeUnberuehrt(tage: Int = unberuehrtTage) -> SammlungVorlage {
        var v = SammlungVorlagen.unberuehrt(tage: tage)
        v.schluessel = "aktivitaet.langeUnberuehrt"
        return v
    }

    /// Weder in einer Mappe noch in einem Bereich.
    static func ohneMappeOderBereich() -> SammlungVorlage {
        SammlungVorlage(schluessel: "aktivitaet.ohneMappeOderBereich", name: "Ohne Mappe oder Bereich", symbol: "tray",
                        abfrage: SammlungAbfrage(.alle, [.init(.mappe(nil), nicht: true), .init(.bereich(nil), nicht: true)]))
    }

    static func ohneTags() -> SammlungVorlage {
        var v = SammlungVorlagen.ohneTags
        v.schluessel = "aktivitaet.ohneTags"
        return v
    }

    static func fehlendeDateien() -> SammlungVorlage {
        var v = SammlungVorlagen.fehlendeDateien
        v.schluessel = "aktivitaet.fehlendeDateien"
        return v
    }

    // MARK: Zeitleiste

    /// Kalender der Zeitleiste: gregorianisch, Woche beginnt am Montag (deutsche Wochenzählung), Sprache Deutsch.
    static func kalender(zeitzone: TimeZone = .current) -> Calendar {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = zeitzone
        k.locale = Locale(identifier: "de_DE")
        k.firstWeekday = 2
        k.minimumDaysInFirstWeek = 4
        return k
    }

    /// Ordnet Einträge nach ihrem Datum in Abschnitte: Heute, Gestern, Diese Woche, Letzte Woche, Dieser Monat, dann je ein Abschnitt
    /// „<Monat Jahr>“ für die letzten `monate` Monate vor dem laufenden, Älter, und – falls es Einträge ohne Datum gibt – „Ohne Datum“.
    /// Reihenfolge der Abschnitte wie genannt (jüngster zuerst), leere Abschnitte fehlen. Jeder Eintrag steht in genau einem; was zu
    /// mehreren passt (z. B. gestern UND diese Woche), gehört zum ersten in dieser Reihenfolge. Daten in der Zukunft zählen zu „Heute“.
    /// Innerhalb eines Abschnitts: jüngster zuerst, bei gleichem Datum in der Reihenfolge der Eingabe. Tage und Wochen rechnet der
    /// `kalender` (Sommerzeit, Zeitzone), nie als feste 24 Stunden.
    static func zeitleiste<T>(_ liste: [T], datum: (T) -> Date?, jetzt: Date, kalender: Calendar = Aktivitaet.kalender(), monate: Int = 12) -> [AktivitaetsAbschnitt<T>] {
        typealias Art = AktivitaetsAbschnitt<T>.Art
        let heute = kalender.startOfDay(for: jetzt)
        // Anfang des Tages/der Woche/des Monats, `n` Einheiten vor jetzt, über das Intervall des Kalenders: `date(byAdding:)` vom Anfang aus
        // behielte dessen Uhrzeit, und die ist 01:00, wenn die Mitternacht ausfällt (Zeitumstellung 00:00 → 01:00, z. B. São Paulo 2018).
        func anfang(_ einheit: Calendar.Component, vor n: Int) -> Date {
            kalender.date(byAdding: einheit, value: -n, to: jetzt).flatMap { kalender.dateInterval(of: einheit, for: $0)?.start } ?? heute
        }
        let gestern = anfang(.day, vor: 1)
        let woche = anfang(.weekOfYear, vor: 0)
        let letzteWoche = anfang(.weekOfYear, vor: 1)
        let monat = anfang(.month, vor: 0)
        let monatsAnfaenge = (0..<max(0, monate)).map { anfang(.month, vor: $0 + 1) }

        func art(_ d: Date?) -> Art {
            guard let d else { return .ohneDatum }
            if d >= heute { return .heute }
            if d >= gestern { return .gestern }
            if d >= woche { return .dieseWoche }
            if d >= letzteWoche { return .letzteWoche }
            if d >= monat { return .dieserMonat }
            if let anfang = monatsAnfaenge.first(where: { d >= $0 }) {
                let c = kalender.dateComponents([.year, .month], from: anfang)
                return .monat(jahr: c.year ?? 0, monat: c.month ?? 0)
            }
            return .aelter
        }

        var jeArt: [Art: [(i: Int, datum: Date?, wert: T)]] = [:]
        for (i, w) in liste.enumerated() { let d = datum(w); jeArt[art(d), default: []].append((i, d, w)) }

        let format = DateFormatter()
        format.locale = Locale(identifier: "de_DE")
        format.calendar = kalender
        format.timeZone = kalender.timeZone
        format.dateFormat = "LLLL yyyy"
        let monatsAbschnitte: [Art] = monatsAnfaenge.map { a in
            let c = kalender.dateComponents([.year, .month], from: a)
            return .monat(jahr: c.year ?? 0, monat: c.month ?? 0)
        }
        let reihenfolge: [Art] = [.heute, .gestern, .dieseWoche, .letzteWoche, .dieserMonat] + monatsAbschnitte + [.aelter, .ohneDatum]
        return reihenfolge.compactMap { a in
            guard let eintraege = jeArt[a], !eintraege.isEmpty else { return nil }
            let sortiert = eintraege.sorted { l, r in
                switch (l.datum, r.datum) {
                case let (x?, y?): return x != y ? x > y : l.i < r.i
                default: return l.i < r.i
                }
            }.map { $0.wert }
            let titel: String
            switch a {
            case .heute: titel = "Heute"
            case .gestern: titel = "Gestern"
            case .dieseWoche: titel = "Diese Woche"
            case .letzteWoche: titel = "Letzte Woche"
            case .dieserMonat: titel = "Dieser Monat"
            case .monat(let jahr, let m):
                titel = kalender.date(from: DateComponents(year: jahr, month: m, day: 1)).map { format.string(from: $0) } ?? "\(m)/\(jahr)"
            case .aelter: titel = "Älter"
            case .ohneDatum: titel = "Ohne Datum"
            }
            return AktivitaetsAbschnitt(art: a, titel: titel, eintraege: sortiert)
        }
    }
}
