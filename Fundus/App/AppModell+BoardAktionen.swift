import AppKit

/// Von der Leinwand aufs Board, ein Board noch einmal anlegen, den Stand weitergeben.
extension AppModell {
    /// Kontextmenü eines Leinwand-Objekts: Gehört es zur Mehrfachauswahl, kommen alle Ausgewählten mit.
    func fuerBoard(_ element: Auswahl) -> [Auswahl] {
        markierung.contains(element) ? Array(markierung) : [element]
    }

    /// Legt je Datei, Ordner, Link oder Text eine Karte in die erste offene Spalte und zeigt das Board (⌘Z nimmt alle zusammen zurück).
    /// `board` nil = in ein neues Board, das nur entsteht, wenn es etwas zu setzen gibt. Auf der Leinwand bleibt alles, wie es ist.
    func setzeAufBoard(_ elemente: [Auswahl], board id: String?) async {
        let wahl = Set(elemente)
        // Eine gewählte Mappe bringt ihren Inhalt mit. Was nur unsichtbar in einer eingeklappten Mappe mitmarkiert ist, bleibt.
        let mappen = Set(elemente.compactMap { if case .ordner(let i) = $0 { return i } else { return nil } })
        func dabei(_ selbst: Auswahl, mappe: Int?, verborgen: Bool) -> Bool {
            mappe.map(mappen.contains) == true || (wahl.contains(selbst) && !verborgen)
        }
        let objekte = eintraege.filter { !$0.istKanban && dabei(.karte($0.id), mappe: $0.ordnerID, verborgen: istVerborgen($0)) }
        let texte = notizen.filter {
            dabei(.notiz($0.id), mappe: $0.ordnerID, verborgen: istVerborgenN($0)) && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !(objekte.isEmpty && texte.isEmpty), praesentation == nil else { return }
        let ziel = id ?? kanban.neuesBoard(.einfach)
        guard let board = kanban.boards.first(where: { $0.id == ziel }),
              let spalte = board.spalten.first(where: { !$0.erledigt }) ?? board.spalten.first else { return }
        // Sofort zeigen: Das Anlegen der Verknüpfungen kann dauern (Netzlaufwerk), und niemand soll später weggerissen werden.
        zeigeKanban(ziel)
        guard aktivesKanban == ziel else { return }
        kanban.filterText = ""; kanban.filterLabel = nil
        let oeffnung = kanban.oeffnung

        var neu: [(y: Double, x: Double, karte: KanbanKarte)] = texte.map { ($0.y, $0.x, KanbanKarte.ausText($0.text)) }
        for e in objekte {
            if e.istWeblink {
                neu.append((e.y, e.x, KanbanKarte(titel: e.name, notiz: e.pfad)))
            } else {
                let v = await Self.boardVerweis(pfad: e.pfad, lesezeichen: e.lesezeichen, ordner: e.istOrdnerRef)
                let name = (e.pfad as NSString).lastPathComponent
                neu.append((e.y, e.x, KanbanKarte(titel: e.istOrdnerRef ? name : (name as NSString).deletingPathExtension, verweise: [v])))
            }
        }
        guard oeffnung == kanban.oeffnung else { return }   // inzwischen ist eine andere Bibliothek offen
        neu.sort { ($0.y, $0.x) < ($1.y, $1.x) }   // wie auf der Leinwand gelesen
        kanban.aendere(board: ziel) { $0.fuegeOben(neu.map(\.karte), in: spalte.id) }
    }

    /// Fehlt die Datei gerade, bleibt der bisherige Verweis: Im Board heißt sie dann ebenso „fehlt“ und lässt sich neu verknüpfen.
    private static func boardVerweis(pfad: String, lesezeichen: String?, ordner: Bool) async -> KanbanVerweis {
        await withCheckedContinuation { fort in
            DispatchQueue.global(qos: .userInitiated).async {
                var v = KanbanVerweis.von(URL(fileURLWithPath: pfad, isDirectory: ordner))
                    ?? KanbanVerweis(pfad: pfad, istOrdner: ordner)
                if v.lesezeichen == nil { v.lesezeichen = lesezeichen }
                fort.resume(returning: v)
            }
        }
    }

    func dupliziereKanban(_ id: String) {
        guard praesentation == nil, let neu = kanban.dupliziere(board: id) else { return }
        zeigeKanban(neu)
    }

    func sichereKalender(_ id: String) {
        guard let board = kanban.boards.first(where: { $0.id == id }) else { return }
        guard let text = board.kalender() else { exportMeldung = "Keine offene Karte mit Termin in „\(board.name)“."; return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(board.name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")) Termine.ics"
        panel.message = "Offene Karten mit Termin, zum Öffnen mit dem Kalender."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportMeldung = "Kalenderdatei gesichert."
        } catch {
            exportMeldung = "Die Kalenderdatei ließ sich nicht sichern."
        }
    }

    func kopiereUebersicht(_ id: String, in ablage: NSPasteboard = .general) {
        guard let board = kanban.boards.first(where: { $0.id == id }) else { return }
        ablage.clearContents()
        ablage.setString(board.uebersicht(), forType: .string)
        exportMeldung = "Übersicht von „\(board.name)“ kopiert."
    }
}
