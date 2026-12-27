import Foundation

/// Kanban-Boards. Nicht zu verwechseln mit den Leinwänden, die in der Datenbank `board` heißen: Kanban hat eigene Typen und
/// eigene Tabellen. Reine Werte – ein Board samt Spalten, Karten und Labels wird als Ganzes gespeichert und widerrufen.
struct KanbanBoard: Identifiable, Equatable {
    /// Von der App vergeben (nicht von der Datenbank): Eine Karte gibt es sofort, und „Widerrufen“ bringt dieselbe ID zurück.
    static func neueID() -> String { UUID().uuidString }

    var id = KanbanBoard.neueID()
    var name: String
    var erstellt = Date().timeIntervalSince1970
    var spalten: [KanbanSpalte] = []
    var labels: [KanbanLabel] = []
}

struct KanbanSpalte: Identifiable, Equatable {
    var id = KanbanBoard.neueID()
    var name: String
    /// Fertig-Spalte: Karten gedimmt, ihre Fälligkeit zählt nicht mehr.
    var erledigt = false
    /// Reihenfolge = Position in der Spalte; archivierte bleiben darin und werden nur ausgeblendet.
    var karten: [KanbanKarte] = []

    var sichtbare: [KanbanKarte] { karten.filter { !$0.archiviert } }
}

struct KanbanKarte: Identifiable, Equatable {
    var id = KanbanBoard.neueID()
    var titel: String
    var notiz = ""
    /// Kalendertag „2027-03-05“ – ohne Uhrzeit und Zeitzone.
    var faellig: String? = nil
    var labels: Set<String> = []
    var archiviert = false
    var erstellt = Date().timeIntervalSince1970

    /// Abgehakte und alle Checklisten-Zeilen der Notiz.
    var checkliste: (fertig: Int, gesamt: Int) {
        let zeilen = notiz.components(separatedBy: "\n").compactMap(NotizInhalt.checkliste)
        return (zeilen.filter(\.0).count, zeilen.count)
    }
}

struct KanbanLabel: Identifiable, Equatable {
    var id = KanbanBoard.neueID()
    var name: String
    var farbe: Int   // Index in `Design.objektFarben`
}

/// Fälligkeit wie im dwbkd-Kanban dreistufig; „bald“ = heute und die drei folgenden Tage.
enum KanbanFaellig: Equatable {
    case spaeter, bald, ueberfaellig

    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func tag(_ datum: Date) -> String { format.string(from: datum) }

    /// „5. März“, in einem anderen Jahr mit Jahreszahl.
    static func kurz(_ tag: String, heute: Date = Date()) -> String {
        guard let d = datum(tag) else { return tag }
        let jahr = Calendar(identifier: .gregorian).isDate(d, equalTo: heute, toGranularity: .year)
        let stil = Date.FormatStyle.dateTime.day().month(.wide).locale(Locale(identifier: "de_DE"))
        return d.formatted(jahr ? stil : stil.year())
    }
    static func datum(_ tag: String) -> Date? { format.date(from: tag) }

    static func status(_ faellig: String?, heute: Date = Date()) -> KanbanFaellig? {
        guard let faellig, datum(faellig) != nil else { return nil }
        if faellig < tag(heute) { return .ueberfaellig }
        let grenze = Calendar(identifier: .gregorian).date(byAdding: .day, value: 3, to: heute) ?? heute
        return faellig <= tag(grenze) ? .bald : .spaeter
    }
}

enum KanbanSortierung: CaseIterable, Identifiable {
    case nameAuf, nameAb, faellig
    var id: Self { self }
    var titel: String {
        switch self {
        case .nameAuf: return "Nach Name (A–Z)"
        case .nameAb: return "Nach Name (Z–A)"
        case .faellig: return "Nach Fälligkeit"
        }
    }
}

enum KanbanVorlage: CaseIterable, Identifiable {
    case einfach, kunde, leer
    var id: Self { self }
    var titel: String {
        switch self {
        case .einfach: return "Einfach: Offen · In Arbeit · Erledigt"
        case .kunde: return "Kundenprojekt: mit „Beim Kunden“"
        case .leer: return "Leeres Board"
        }
    }
    func board(name: String) -> KanbanBoard {
        let namen: [String]
        switch self {
        case .einfach: namen = ["Offen", "In Arbeit", "Erledigt"]
        case .kunde: namen = ["Offen", "In Arbeit", "Beim Kunden", "Erledigt"]
        case .leer: namen = []
        }
        return KanbanBoard(name: name, spalten: namen.map { KanbanSpalte(name: $0, erledigt: $0 == "Erledigt") })
    }
}

extension KanbanBoard {
    func ort(_ karte: String) -> (spalte: Int, karte: Int)? {
        for (s, spalte) in spalten.enumerated() {
            if let k = spalte.karten.firstIndex(where: { $0.id == karte }) { return (s, k) }
        }
        return nil
    }

    func karte(_ id: String) -> KanbanKarte? { ort(id).map { spalten[$0.spalte].karten[$0.karte] } }

    var offeneKarten: Int { spalten.filter { !$0.erledigt }.reduce(0) { $0 + $1.sichtbare.count } }

    func ueberfaellige(heute: Date = Date()) -> Int {
        spalten.filter { !$0.erledigt }.reduce(0) { summe, s in
            summe + s.sichtbare.filter { KanbanFaellig.status($0.faellig, heute: heute) == .ueberfaellig }.count
        }
    }

    /// „+ Karte“: neue Karte oben in der Spalte.
    @discardableResult
    mutating func neueKarte(_ titel: String, in spalte: String) -> String? {
        guard let s = spalten.firstIndex(where: { $0.id == spalte }) else { return nil }
        let karte = KanbanKarte(titel: titel)
        spalten[s].karten.insert(karte, at: 0)
        return karte.id
    }

    mutating func aendere(karte: String, _ arbeit: (inout KanbanKarte) -> Void) {
        guard let o = ort(karte) else { return }
        arbeit(&spalten[o.spalte].karten[o.karte])
    }

    /// Ziel als „vor Karte X“ bzw. ans Ende (`vor: nil`): Sichtbare Positionen taugen nicht, wenn gefiltert ist oder
    /// archivierte Karten dazwischenliegen.
    mutating func verschiebe(karte: String, nach spalte: String, vor: String?) {
        guard karte != vor, let o = ort(karte), let ziel = spalten.firstIndex(where: { $0.id == spalte }) else { return }
        let k = spalten[o.spalte].karten.remove(at: o.karte)
        let i = vor.flatMap { v in spalten[ziel].karten.firstIndex { $0.id == v } } ?? spalten[ziel].karten.count
        spalten[ziel].karten.insert(k, at: i)
    }

    mutating func entferne(karte: String) {
        guard let o = ort(karte) else { return }
        spalten[o.spalte].karten.remove(at: o.karte)
    }

    mutating func verschiebe(spalte: String, um schritt: Int) {
        guard let s = spalten.firstIndex(where: { $0.id == spalte }), spalten.indices.contains(s + schritt) else { return }
        spalten.swapAt(s, s + schritt)
    }

    mutating func sortiere(spalte: String, nach art: KanbanSortierung) {
        guard let s = spalten.firstIndex(where: { $0.id == spalte }) else { return }
        spalten[s].karten.sort { a, b in
            switch art {
            case .nameAuf: return a.titel.localizedStandardCompare(b.titel) == .orderedAscending
            case .nameAb: return a.titel.localizedStandardCompare(b.titel) == .orderedDescending
            case .faellig: return (a.faellig ?? "9999") < (b.faellig ?? "9999")   // ohne Datum ans Ende
            }
        }
    }

    mutating func entferne(label: String) {
        labels.removeAll { $0.id == label }
        for s in spalten.indices {
            for k in spalten[s].karten.indices { spalten[s].karten[k].labels.remove(label) }
        }
    }
}
