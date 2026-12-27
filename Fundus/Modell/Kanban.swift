import Foundation

/// Kanban-Boards. Nicht zu verwechseln mit den Leinwänden, die in der Datenbank `board` heißen: Kanban hat eigene Typen und
/// eigene Tabellen. Reine Werte – ein Board samt Spalten, Karten und Labels wird als Ganzes gespeichert und widerrufen.
/// Verknüpfung zu einer Datei oder einem Ordner im Finder: nur ein Verweis, nichts wird kopiert oder verschoben.
struct KanbanVerweis: Identifiable, Equatable {
    var id = KanbanBoard.neueID()
    var pfad: String
    var lesezeichen: String? = nil   // Security-Scoped Bookmark (base64), wie bei den Karten der Leinwand
    var istOrdner: Bool
    var name: String { (pfad as NSString).lastPathComponent }
}

/// Was beim Nachsehen über eine Verknüpfung bekannt wurde. Steht NICHT im Board (sonst wäre jedes Nachsehen ein Widerrufen-Schritt).
struct KanbanVerweisStand: Equatable {
    var fehlt = false
    var anzahl: Int? = nil   // Objekte im Ordner
    var ort: String? = nil   // Fundort – nach Verschieben oder Umbenennen ein anderer als im Board
    var geaendert: Date? = nil
    var groesse: Int64? = nil   // Datei
    var inhalt: [Zeile] = []    // die ersten Objekte im Ordner

    struct Zeile: Equatable {
        var name: String
        var istOrdner: Bool
        var groesse: Int64? = nil
    }
}

/// Wohin Dateien oder Ordner aus dem Finder gehängt werden: ans Board, an eine Karte oder als neue Karten in eine Spalte.
enum KanbanAblage: Equatable { case board, karte(String), spalte(String) }

/// Wohin ein Zug eine Karte bringen würde: Spalte und die Karte, vor der sie landet (nil = ans Ende).
struct KanbanZiel: Equatable { let spalte: String; let vor: String? }

struct KanbanBoard: Identifiable, Equatable {
    /// Von der App vergeben (nicht von der Datenbank): Eine Karte gibt es sofort, und „Widerrufen“ bringt dieselbe ID zurück.
    static func neueID() -> String { UUID().uuidString }

    var id = KanbanBoard.neueID()
    var name: String
    var erstellt = Date().timeIntervalSince1970
    var spalten: [KanbanSpalte] = []
    var labels: [KanbanLabel] = []
    var verweise: [KanbanVerweis] = []   // Projektordner des Boards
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
    var verweise: [KanbanVerweis] = []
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

extension KanbanBoard {
    /// Ziel eines Zugs: die Spalte nach der x-Lage des Zeigers, darin „vor der ersten (passenden) Karte, deren Mitte unter dem
    /// Zeiger liegt“. `rahmen`: Spalten unter „s“+Kennung, Karten unter ihrer Kennung, im selben Koordinatenraum wie `p`.
    /// „sicht“ (optional): der sichtbare Ausschnitt. Außerhalb (Seitenleiste, offene Karte) liegen nur weggerollte Spalten.
    func zugZiel(_ p: CGPoint, ohne karte: String?, rahmen: [String: CGRect], passt: (KanbanKarte) -> Bool = { _ in true }) -> KanbanZiel? {
        if let sicht = rahmen["sicht"], p.x < sicht.minX || p.x > sicht.maxX { return nil }
        guard let s = spalten.first(where: { s in
            rahmen["s" + s.id].map { p.x >= $0.minX - 6 && p.x <= $0.maxX + 6 } ?? false
        }) else { return nil }
        let vor = s.sichtbare.first { k in k.id != karte && passt(k) && (rahmen[k.id].map { p.y < $0.midY } ?? false) }
        return KanbanZiel(spalte: s.id, vor: vor?.id)
    }
}

// MARK: - Verknüpfungen mit dem Finder

extension KanbanBoard {
    var alleVerweise: [KanbanVerweis] { verweise + spalten.flatMap { $0.karten.flatMap(\.verweise) } }

    /// „X von Y erledigt“: alle nicht archivierten Karten; erledigt sind die in Fertig-Spalten.
    var fortschritt: (erledigt: Int, gesamt: Int) {
        let gesamt = spalten.reduce(0) { $0 + $1.sichtbare.count }
        return (gesamt - offeneKarten, gesamt)
    }

    /// Hängt nur an, was dort noch nicht verknüpft ist (gleicher Pfad). `.spalte`: je Ziel eine neue Karte am Ende.
    mutating func verknuepfe(_ neue: [KanbanVerweis], an wohin: KanbanAblage) {
        func ohneDoppelte(_ vorhandene: [KanbanVerweis]) -> [KanbanVerweis] {
            var pfade = Set(vorhandene.map(\.pfad))
            return neue.filter { pfade.insert($0.pfad).inserted }
        }
        switch wohin {
        case .board: verweise += ohneDoppelte(verweise)
        case .karte(let id): aendere(karte: id) { $0.verweise += ohneDoppelte($0.verweise) }
        case .spalte(let id):
            guard let s = spalten.firstIndex(where: { $0.id == id }) else { return }
            spalten[s].karten += ohneDoppelte([]).map { v in
                KanbanKarte(titel: v.istOrdner ? v.name : (v.name as NSString).deletingPathExtension, verweise: [v])
            }
        }
    }

    mutating func loese(verweis id: String) { aendereVerweise { $0.removeAll { $0.id == id } } }

    /// „Neu verknüpfen“: an derselben Stelle, mit neuer Kennung – nach „Widerrufen“ gilt so wieder der alte Stand.
    mutating func ersetze(verweis id: String, durch neu: KanbanVerweis) {
        aendereVerweise { liste in
            if let i = liste.firstIndex(where: { $0.id == id }) { liste[i] = neu }
        }
    }

    private mutating func aendereVerweise(_ arbeit: (inout [KanbanVerweis]) -> Void) {
        arbeit(&verweise)
        for s in spalten.indices {
            for k in spalten[s].karten.indices { arbeit(&spalten[s].karten[k].verweise) }
        }
    }
}
