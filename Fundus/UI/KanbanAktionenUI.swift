import SwiftUI

/// „Auf Board setzen“ im Kontextmenü eines Leinwand-Objekts.
struct AufBoardMenue: View {
    let app: AppModell
    let element: Auswahl
    @ObservedObject private var liste: KanbanBoardListe

    init(app: AppModell, element: Auswahl) {
        self.app = app
        self.element = element
        _liste = ObservedObject(wrappedValue: app.kanban.liste)
    }

    var body: some View {
        Menu("Auf Board setzen") {
            ForEach(liste.zeilen) { b in
                Button(b.name) { setze(b.id) }.disabled(b.leer)
            }
            if !liste.zeilen.isEmpty { Divider() }
            Button("Neues Board") { setze(nil) }
        }
    }

    private func setze(_ board: String?) {
        let elemente = app.fuerBoard(element)
        Task { await app.setzeAufBoard(elemente, board: board) }
    }
}

/// Aktionen eines Boards – im Kontextmenü des Reiters und im „…“ des Board-Kopfs.
struct KanbanBoardAktionen: View {
    let app: AppModell
    let board: KanbanBoard

    var body: some View {
        Button("Duplizieren") { app.dupliziereKanban(board.id) }
        Button("Übersicht kopieren") { app.kopiereUebersicht(board.id) }
        Button("Termine als Kalenderdatei sichern …") { app.sichereKalender(board.id) }
    }
}

/// Zusätze im Kontextmenü einer Karte: Duplizieren, Fälligkeit und Labels ohne die Karte zu öffnen.
struct KanbanKartenAktionen: View {
    let kanban: KanbanModell
    let board: KanbanBoard
    let karte: KanbanKarte

    var body: some View {
        Button("Duplizieren") { kanban.aendere { $0.dupliziere(karte: karte.id) } }
        if kanban.boards.contains(where: { $0.id != board.id && !$0.spalten.isEmpty }) {
            Menu("Auf anderes Board") {
                ForEach(kanban.boards.filter { $0.id != board.id && !$0.spalten.isEmpty }) { b in
                    Button(b.name) { kanban.verschiebe(karte: karte.id, aufBoard: b.id) }
                }
            }
        }
        Menu("Fällig") {
            Button("Heute") { faellig(KanbanFaellig.tag(in: 0)) }
            Button("Morgen") { faellig(KanbanFaellig.tag(in: 1)) }
            Button("In einer Woche") { faellig(KanbanFaellig.tag(in: 7)) }
            if karte.faellig != nil {
                Divider()
                Button("Entfernen") { faellig(nil) }
            }
        }
        if !board.labels.isEmpty {
            Menu("Labels") {
                ForEach(board.labels) { l in
                    Toggle(l.name, isOn: Binding(get: { karte.labels.contains(l.id) }, set: { an in
                        aendere { if an { $0.labels.insert(l.id) } else { $0.labels.remove(l.id) } }
                    }))
                }
            }
        }
    }

    private func faellig(_ tag: String?) { aendere { $0.faellig = tag } }

    private func aendere(_ arbeit: @escaping (inout KanbanKarte) -> Void) {
        kanban.aendere { $0.aendere(karte: karte.id, arbeit) }
    }
}
