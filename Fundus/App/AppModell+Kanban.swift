import SwiftUI

/// Wechsel zwischen Leinwand und Kanban-Board. Solange ein Board zu sehen ist, ändert keine Taste und kein Menübefehl die
/// (verdeckte) Leinwand – darauf achten `FundusApp` (Tasten, Menüs) und `LeinwandView` (Ablegen).
extension AppModell {
    var kanbanAktiv: Bool { aktivesKanban != nil }

    func zeigeKanban(_ id: String) {
        guard praesentation == nil, id != aktivesKanban, kanban.boards.contains(where: { $0.id == id }) else { return }
        if verbindenModus { verbindungAbbrechen() }
        fensterBezug.fenster?.makeFirstResponder(nil)   // ein offenes Textfeld der Leinwand gibt die Tastatur ab
        auswahl = nil; markierung = []
        kanban.betrete(id)
        aktivesKanban = id
    }

    /// Board zeigen und darin eine Karte öffnen (Suche, Fällig-Liste, Board auf der Leinwand).
    func zeigeKarte(board: String, karte: String) {
        zeigeKanban(board)
        guard aktivesKanban == board else { return }
        kanban.filterText = ""; kanban.filterLabel = nil
        kanban.offeneKarte = karte
    }

    func verlasseKanban() {
        guard aktivesKanban != nil else { return }
        fensterBezug.fenster?.makeFirstResponder(nil)   // laufende Eingabe im Board abschließen
        aktivesKanban = nil
        kanban.betrete(nil)
    }

    /// Board umbenennen (Reiter oder Board-Kopf): Die Objekte auf der gezeigten Leinwand heißen mit, sonst schriebe das Sichern den alten Namen zurück.
    func benenneKanban(_ id: String, _ name: String) {
        kanban.benenne(board: id, name)
        guard let b = kanban.boards.first(where: { $0.id == id }) else { return }
        for i in eintraege.indices where eintraege[i].kanbanID == id { eintraege[i].name = b.name }
    }

    func neuesKanban(_ vorlage: KanbanVorlage) {
        guard bereit, praesentation == nil else { return }
        zeigeKanban(kanban.neuesBoard(vorlage))
    }

    func bestaetigeKanbanLoeschen() {
        guard let b = kanbanLoeschKandidat else { return }
        kanbanLoeschKandidat = nil
        if aktivesKanban == b.id { verlasseKanban() }
        kanban.loesche(board: b.id)
    }
}
