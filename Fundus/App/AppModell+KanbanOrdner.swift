import SwiftUI

/// Verknüpfen mit dem Finder: Auswahl-Dialog und Ablegen. Jede Änderung läuft durch `kanban.aendere` (widerrufbar) –
/// an den Dateien selbst geschieht nichts.
extension AppModell {
    /// Ordner wählen, Board anlegen, das wie er heißt, und ihn verknüpfen.
    func boardMitProjektordner() {
        guard bereit, praesentation == nil, let url = Dateiauswahl.verweise(ordner: true, mehrere: false).first else { return }
        Task { await boardMitProjektordner(url) }
    }

    func boardMitProjektordner(_ url: URL) async {
        guard let v = await kanbanVerweise([url]).first, v.istOrdner else { return }
        let id = kanban.neuesBoard(.einfach, name: v.name)
        kanban.aendere(board: id) { $0.verknuepfe([v], an: .board) }   // vor dem Zeigen: kein Widerrufen-Schritt
        zeigeKanban(id)
    }

    /// Dock und offene Karte: Ziele im Dialog wählen.
    func waehleKanbanVerweise(ordner: Bool, an wohin: KanbanAblage) {
        guard let board = aktivesKanban else { return }
        let urls = Dateiauswahl.verweise(ordner: ordner)
        Task { await kanbanVerknuepfe(urls, board: board, an: wohin) }
    }

    func kanbanVerknuepfe(_ urls: [URL], board: String, an wohin: KanbanAblage) async {
        guard !urls.isEmpty else { return }
        let neu = await kanbanVerweise(urls)
        guard let vorher = kanban.boards.first(where: { $0.id == board }) else { return }
        if case .spalte = wohin, board == aktivesKanban { kanban.filterText = ""; kanban.filterLabel = nil }   // sonst verschwänden die neuen Karten
        kanban.aendere(board: board) { $0.verknuepfe(neu, an: wohin) }
        if kanban.boards.first(where: { $0.id == board }) == vorher {
            kanban.melde(neu.isEmpty ? "Ziel nicht gefunden – nichts verknüpft." : "Schon verknüpft.")
        }
    }

    /// Aus dem Finder abgelegt. Die Anbieter werden sofort ausgelesen (der Zug endet danach), die Reihenfolge bleibt.
    @discardableResult
    func kanbanNimm(_ anbieter: [NSItemProvider], an wohin: KanbanAblage) -> Bool {
        kanban.ablageZiel = nil
        guard praesentation == nil, let board = aktivesKanban, !anbieter.isEmpty else { return false }
        var urls = [URL?](repeating: nil, count: anbieter.count)
        let gruppe = DispatchGroup()
        for (i, a) in anbieter.enumerated() {
            gruppe.enter()
            _ = a.loadObject(ofClass: URL.self) { url, _ in DispatchQueue.main.async { urls[i] = url; gruppe.leave() } }
        }
        gruppe.notify(queue: .main) {
            Task { @MainActor in await self.kanbanVerknuepfe(urls.compactMap { $0 }.filter(\.isFileURL), board: board, an: wohin) }
        }
        return true
    }

    /// „Neu verknüpfen …“ für ein fehlendes (oder falsches) Ziel – auch für ein Board, das gerade nicht gezeigt wird.
    func verknuepfeKanbanNeu(_ v: KanbanVerweis) {
        guard let board = kanban.boards.first(where: { $0.alleVerweise.contains { $0.id == v.id } })?.id,
              let url = Dateiauswahl.verweise(ordner: v.istOrdner, mehrere: false).first else { return }
        Task { await ersetzeKanbanVerweis(v.id, durch: url, board: board) }
    }

    func ersetzeKanbanVerweis(_ id: String, durch url: URL, board: String) async {
        guard let neu = await kanbanVerweise([url]).first else { return }
        kanban.aendere(board: board) { $0.ersetze(verweis: id, durch: neu) }
    }

    /// Lesezeichen anlegen liest die Platte: weder auf dem Hauptthread noch im Task-Pool.
    private func kanbanVerweise(_ urls: [URL]) async -> [KanbanVerweis] {
        await withCheckedContinuation { fort in
            DispatchQueue.global(qos: .userInitiated).async { fort.resume(returning: urls.compactMap(KanbanVerweis.von)) }
        }
    }
}

extension Dateiauswahl {
    /// Nur zum Verknüpfen: Ordner oder Dateien (Pakete zählen als Datei).
    static func verweise(ordner: Bool, mehrere: Bool = true) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = ordner
        panel.canChooseFiles = !ordner
        panel.allowsMultipleSelection = mehrere
        panel.prompt = "Verknüpfen"
        panel.message = "Es wird nur verknüpft – FUNDUS kopiert, verschiebt und löscht nichts."
        return panel.runModal() == .OK ? panel.urls : []
    }
}
