#if DEBUG
import AppKit

/// Vorschau-Szenarien des Strangs „Ordner und Dateien“ (`-FundusKanban ordner…`), nach den Demo-Boards aus `EntwicklungKanban`:
/// `ordner` (Board mit Verknüpfungen, eine davon fehlt), `ordnerkarte` (offene Karte), `ordnerziehen` / `ordnerspalte`
/// (Hervorhebung, als schwebten Dateien über einer Karte bzw. freier Spaltenfläche – ein echter Zug aus dem Finder ist das nicht),
/// `ordnerunten` (offene Karte, ans Ende gerollt), `ordnerfehlt` (offene Karte mit fehlendem Ordner und fehlender Datei, auch am Board).
extension Entwicklung {
    static func szenarioKanbanOrdner(_ app: AppModell, _ wert: String) async {
        guard ["ordner", "ordnerkarte", "ordnerunten", "ordnerfehlt", "ordnerziehen", "ordnerspalte"].contains(wert) else {
            return warne("-FundusKanban „\(wert)“: ordner|ordnerkarte|ordnerunten|ordnerfehlt|ordnerziehen|ordnerspalte")
        }
        guard let ort = app.dbOrt, let id = app.aktivesKanban, let board = app.kanban.board else { return warne("\(wert): kein Board") }
        let fm = FileManager.default
        let wurzel = ort.appendingPathComponent("Kanban-Beispiele", isDirectory: true)
        let projekt = wurzel.appendingPathComponent("Fernblick_Herbst", isDirectory: true)
        let messe = wurzel.appendingPathComponent("Messestand_2027", isDirectory: true)
        let angebote = wurzel.appendingPathComponent("Angebote_2026", isDirectory: true)
        let weg = wurzel.appendingPathComponent("Textentwurf.txt")
        do {
            for o in [projekt, messe, angebote] { try fm.createDirectory(at: o, withIntermediateDirectories: true) }
            try DemoDateien.erzeuge(in: projekt)
            for n in ["Grundriss.pdf", "Rueckwand_v1.pdf", "Rueckwand_v2.pdf", "Masse.txt", "Licht.txt"] {
                try Data("ausgedacht \(n)".utf8).write(to: messe.appendingPathComponent(n))
            }
            try Data("ausgedacht".utf8).write(to: weg)
        } catch { return warne("\(wert): Beispieldateien: \(error)") }

        func karte(_ anfang: String) -> String { board.spalten.flatMap(\.karten).first { $0.titel.hasPrefix(anfang) }?.id ?? "" }
        let datei = { (n: String) in projekt.appendingPathComponent(n) }
        await app.kanbanVerknuepfe([projekt], board: id, an: .board)
        await app.kanbanVerknuepfe([projekt.appendingPathComponent("Motive_Herbst"), datei("Plakat_A3.pdf"), datei("Herbstmotiv.jpg")],
                                   board: id, an: .karte(karte("Plakat A3")))
        await app.kanbanVerknuepfe([messe], board: id, an: .karte(karte("Messestand")))
        await app.kanbanVerknuepfe([datei("banner_web.png")], board: id, an: .karte(karte("Banner")))
        await app.kanbanVerknuepfe([datei("Konzept_v3.pdf")], board: id, an: .karte(karte("Konzept v3")))
        await app.kanbanVerknuepfe([angebote], board: id, an: .karte(karte("Angebot Modehaus")))
        await app.kanbanVerknuepfe([weg], board: id, an: .karte(karte("Social-Reihe")))
        if wert == "ordnerfehlt" {
            await app.kanbanVerknuepfe([angebote], board: id, an: .board)
            await app.kanbanVerknuepfe([weg], board: id, an: .karte(karte("Angebot Modehaus")))
        }
        await warteAufNachsehen(app)
        try? fm.removeItem(at: angebote)   // „Ordner fehlt“
        try? fm.removeItem(at: weg)        // „Datei fehlt“
        app.kanban.sehNach(app.kanban.board?.alleVerweise ?? [])
        await warteAufNachsehen(app)
        if wert == "ordnerkarte" || wert == "ordnerunten" { app.kanban.offeneKarte = karte("Plakat A3") }
        if wert == "ordnerfehlt" { app.kanban.offeneKarte = karte("Angebot Modehaus") }
        await pause(2)   // Vorschaubilder
        if wert == "ordnerunten" || wert == "ordnerfehlt" { rolleKarteAnsEnde(app) }
        if wert == "ordnerziehen" { app.kanban.ablageZiel = .karte(karte("Messestand")) }
        if wert == "ordnerspalte", let s = board.spalten.first { app.kanban.ablageZiel = .spalte(s.id) }
        await app.kanban.fertigGespeichert()
        await pause(0.5)
    }

    /// Die offene Karte ist der einzige hochrollende Bereich in ihrer Breite.
    private static func rolleKarteAnsEnde(_ app: AppModell) {
        func suche(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(suche) }
        guard let inhalt = app.fensterBezug.fenster?.contentView,
              let rolle = suche(inhalt).first(where: { abs($0.frame.width - KanbanDetail.breite) < 2 }),
              let dokument = rolle.documentView else { return warne("-FundusKanban: offene Karte nicht gefunden") }
        let y = dokument.isFlipped ? max(0, dokument.frame.height - rolle.contentView.bounds.height) : 0
        rolle.contentView.scroll(to: NSPoint(x: 0, y: y))
        rolle.reflectScrolledClipView(rolle.contentView)
    }

    private static func warteAufNachsehen(_ app: AppModell) async {
        for _ in 0..<100 where app.kanban.siehtNach { await pause(0.1) }
        if app.kanban.siehtNach { warne("Nachsehen nicht fertig") }
    }
}
#endif
