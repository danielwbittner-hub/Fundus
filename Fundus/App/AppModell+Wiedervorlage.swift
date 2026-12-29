import AppKit

/// Wiedervorlage: ein Datum an einer Karte der Leinwand. Nur eine Liste in FUNDUS, keine Mitteilung von macOS.
extension AppModell {
    /// Fällige Wiedervorlagen aller Leinwände, gleicher Vorlauf wie „Fällig“ bei den Boards. Die gezeigte Leinwand zählt aus dem Speicher,
    /// die anderen aus dem Stand beim letzten Laden.
    func faelligeWiedervorlagen(heute: Date = Date()) -> [Wiedervorlage] {
        let bis = KanbanFaellig.horizont(heute: heute)
        let hier = eintraege.compactMap { e in e.wiedervorlage.map { Wiedervorlage(id: e.id, board: geladenesBoard, name: e.name, tag: $0) } }
        let sonst = wiedervorlagenAlle.filter { w in w.board != geladenesBoard && boards.contains { $0.id == w.board } }
        return (hier + sonst).filter { $0.tag <= bis }.sorted { ($0.tag, $0.id) < ($1.tag, $1.id) }
    }

    func setzeWiedervorlage(_ id: Int, _ tag: String?) {
        guard let ablage, let i = eintraege.firstIndex(where: { $0.id == id }), eintraege[i].wiedervorlage != tag else { return }
        merke()
        eintraege[i].wiedervorlage = tag
        Task { await ablage.setzeWiedervorlage(id, tag) }
    }

    func setzeWiedervorlage(_ id: Int, in abstand: DateComponents) {
        setzeWiedervorlage(id, Calendar(identifier: .gregorian).date(byAdding: abstand, to: Date()).map { KanbanFaellig.tag($0) })
    }

    func waehleWiedervorlage(_ id: Int) {
        guard let e = eintraege.first(where: { $0.id == id }) else { return }
        let wahl = NSDatePicker(frame: .zero)
        wahl.datePickerStyle = .clockAndCalendar
        wahl.datePickerElements = .yearMonthDay
        wahl.calendar = Calendar(identifier: .gregorian)
        wahl.locale = Locale(identifier: "de_DE")
        wahl.dateValue = e.wiedervorlage.flatMap { KanbanFaellig.datum($0) } ?? Date()
        wahl.sizeToFit()
        let frage = NSAlert()
        frage.messageText = "Wiedervorlage für „\(e.name)“"
        frage.accessoryView = wahl
        frage.addButton(withTitle: "Sichern")
        frage.addButton(withTitle: "Abbrechen")
        guard frage.runModal() == .alertFirstButtonReturn else { return }
        setzeWiedervorlage(id, KanbanFaellig.tag(wahl.dateValue))
    }
}
