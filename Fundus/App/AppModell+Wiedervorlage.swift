import AppKit

/// Wiedervorlage: ein Datum an einer Karte der Leinwand. Nur eine Liste in FUNDUS, keine Mitteilung von macOS.
extension AppModell {
    /// Alle Wiedervorlagen aller Leinwände, früheste zuerst. Die gezeigte Leinwand zählt aus dem Speicher, die anderen aus dem
    /// Stand beim letzten Laden.
    func alleWiedervorlagen() -> [Wiedervorlage] {
        let hier = eintraege.compactMap { e in e.wiedervorlage.map { Wiedervorlage(id: e.id, board: geladenesBoard, name: e.name, tag: $0) } }
        let sonst = wiedervorlagenAlle.filter { w in w.board != geladenesBoard && boards.contains { $0.id == w.board } }
        return (hier + sonst).sorted { ($0.tag, $0.id) < ($1.tag, $1.id) }
    }

    /// Die fälligen davon, gleicher Vorlauf wie „Fällig“ bei den Boards.
    func faelligeWiedervorlagen(heute: Date = Date()) -> [Wiedervorlage] {
        let bis = KanbanFaellig.horizont(heute: heute)
        return alleWiedervorlagen().filter { $0.tag <= bis }
    }

    func setzeWiedervorlage(_ id: Int, _ tag: String?) {
        guard let ablage, let i = eintraege.firstIndex(where: { $0.id == id }), eintraege[i].wiedervorlage != tag else { return }
        merke()
        eintraege[i].wiedervorlage = tag
        Task { await ablage.setzeWiedervorlage(id, tag) }
    }

    /// Dasselbe Datum (nil = keins) für mehrere Karten, als ein Widerrufen-Schritt.
    func setzeWiedervorlage(_ ids: [Int], _ tag: String?) {
        let zu = ids.filter { id in eintraege.contains { $0.id == id && $0.wiedervorlage != tag } }
        guard !zu.isEmpty else { return }   // sonst läge ein leerer Schritt im Widerrufen-Stapel
        gebuendelt { for id in zu { setzeWiedervorlage(id, tag) } }
    }

    func setzeWiedervorlage(_ ids: [Int], in abstand: DateComponents) {
        setzeWiedervorlage(ids, Calendar(identifier: .gregorian).date(byAdding: abstand, to: Date()).map { KanbanFaellig.tag($0) })
    }

    func waehleWiedervorlage(_ ids: [Int]) {
        let karten = eintraege.filter { ids.contains($0.id) }
        guard let erste = karten.first else { return }
        let wahl = NSDatePicker(frame: .zero)
        wahl.datePickerStyle = .clockAndCalendar
        wahl.datePickerElements = .yearMonthDay
        wahl.calendar = Calendar(identifier: .gregorian)
        wahl.locale = Locale(identifier: "de_DE")
        wahl.dateValue = erste.wiedervorlage.flatMap { KanbanFaellig.datum($0) } ?? Date()
        wahl.sizeToFit()
        let frage = NSAlert()
        frage.messageText = karten.count == 1 ? "Wiedervorlage für „\(erste.name)“" : "Wiedervorlage für \(karten.count) Karten"
        frage.accessoryView = wahl
        frage.addButton(withTitle: "Sichern")
        frage.addButton(withTitle: "Abbrechen")
        guard frage.runModal() == .alertFirstButtonReturn else { return }
        setzeWiedervorlage(ids, KanbanFaellig.tag(wahl.dateValue))
    }

    /// Schlagworte an mehrere Karten anhängen, als ein Widerrufen-Schritt.
    func fuegeTags(_ tags: [String], an ids: [Int]) {
        let zu = eintraege.filter { e in
            guard ids.contains(e.id) else { return false }
            let da = Set(e.tagListe.map { $0.lowercased() })
            return tags.contains { !da.contains($0.lowercased()) }
        }
        guard !zu.isEmpty else { return }
        gebuendelt { for e in zu { setzeTags(e.id, (e.tagListe + tags).joined(separator: " ")) } }
    }
}
