import SwiftUI

/// Zustand der Kanban-Boards (eigenes Objekt wie `SammlungenModell`: Ein Anschlag im Board zeichnet die Leinwand nicht neu).
/// Jede Änderung läuft durch `aendere`: Widerrufen-Schritt anlegen, anwenden, speichern.
@MainActor
final class KanbanModell: ObservableObject {
    @Published private(set) var boards: [KanbanBoard] = []
    /// Das gezeigte Board; ihm gelten Widerrufen, Filter und die offene Karte. nil = es ist eine Leinwand zu sehen.
    @Published private(set) var aktiv: String?
    @Published var offeneKarte: String?
    /// Offenes Eingabefeld für eine neue Karte oder Spalte (auch das Dock öffnet es).
    @Published var eingabe: Eingabe?
    enum Eingabe: Equatable { case karte(spalte: String), spalte }
    @Published var filterText = ""
    @Published var filterLabel: String?
    @Published private(set) var kannUndo = false
    @Published private(set) var kannRedo = false
    var melde: (String) -> Void = { _ in }
    /// Lage der Spalten („s…“) und Karten im Board, von der Ansicht gemeldet; nur die Ziehgeste (und ihr Selbsttest) liest sie.
    var rahmen: [String: CGRect] = [:]

    private var ablage: Ablage?
    private var undoStapel: [KanbanBoard] = []
    private var redoStapel: [KanbanBoard] = []
    /// Laufende Texteingabe („Karte/Feld“): Sie ist EIN Schritt, nicht einer je Tastendruck.
    private var textSchritt: String?
    /// Noch zu schreibende Boards. Ein einziger Schreiber nimmt sie nacheinander: Die Reihenfolge stimmt, und schnelle Folgen
    /// (Tippen) fallen zu einem Schreibvorgang zusammen.
    private var offen: Set<String> = []
    private var fehlgeschlagen: Set<String> = []
    private var schreiber: Task<Void, Never>?

    var board: KanbanBoard? { aktiv.flatMap { id in boards.first { $0.id == id } } }

    // MARK: Bibliothek

    func oeffne(_ neu: Ablage) async {
        await schliesse()
        ablage = neu
        boards = await neu.ladeKanban()
    }

    /// Erst alles schreiben, dann die Bibliothek loslassen.
    func schliesse() async {
        await fertigGespeichert()
        ablage = nil
        boards = []
        offen = []; fehlgeschlagen = []
        betrete(nil)
    }

    func fertigGespeichert() async {
        if !fehlgeschlagen.isEmpty {   // ein letzter Versuch
            let nochmal = fehlgeschlagen
            fehlgeschlagen = []
            nochmal.forEach(speichere)
        }
        await schreiber?.value
    }

    private func speichere(_ id: String) {
        offen.insert(id)
        guard schreiber == nil, let ablage else { return }
        schreiber = Task {
            while let id = offen.popFirst() {
                if let b = boards.first(where: { $0.id == id }) {
                    if await ablage.speichereKanban(b) { fehlgeschlagen.remove(id) }
                    else { fehlgeschlagen.insert(id); melde("Das Board ließ sich nicht in der Bibliothek speichern.") }
                } else {
                    await ablage.loescheKanban(id)
                }
            }
            schreiber = nil
        }
    }

    // MARK: Boards

    /// Beim Wechsel beginnt der Widerrufen-Stapel neu (wie bei den Leinwänden).
    func betrete(_ id: String?) {
        guard id != aktiv else { return }
        aktiv = id
        undoStapel = []; redoStapel = []; textSchritt = nil
        offeneKarte = nil; eingabe = nil; filterText = ""; filterLabel = nil
        aktualisiereFlags()
    }

    @discardableResult
    func neuesBoard(_ vorlage: KanbanVorlage, name: String? = nil) -> String {
        let board = vorlage.board(name: name ?? "Board \(boards.count + 1)")
        boards.append(board)
        speichere(board.id)
        return board.id
    }

    func benenne(board id: String, _ name: String) {
        let sauber = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sauber.isEmpty, let i = boards.firstIndex(where: { $0.id == id }) else { return }
        boards[i].name = sauber
        speichere(id)
    }

    /// Nicht widerrufbar – der Aufrufer fragt vorher.
    func loesche(board id: String) {
        boards.removeAll { $0.id == id }
        if aktiv == id { betrete(nil) }
        speichere(id)
    }

    // MARK: Ändern und widerrufen

    func aendere(textSchritt schluessel: String? = nil, _ arbeit: (inout KanbanBoard) -> Void) {
        guard let i = boards.firstIndex(where: { $0.id == aktiv }) else { return }
        var neu = boards[i]
        arbeit(&neu)
        guard neu != boards[i] else { return }
        if schluessel == nil || schluessel != textSchritt {
            undoStapel.append(boards[i])
            if undoStapel.count > 80 { undoStapel.removeFirst() }
            redoStapel = []
        }
        textSchritt = schluessel
        boards[i] = neu
        aktualisiereFlags()
        speichere(neu.id)
    }

    /// Neue Karte oben in der Spalte. Ein aktiver Filter würde sie sofort verstecken (man legte sie ein zweites Mal an): aufheben.
    func neueKarte(_ titel: String, in spalte: String) {
        filterText = ""; filterLabel = nil
        aendere { $0.neueKarte(titel, in: spalte) }
    }

    /// Das Feld wurde verlassen: Die nächste Eingabe ist wieder ein eigener Schritt.
    func beendeTextSchritt() { textSchritt = nil }

    func passt(_ karte: KanbanKarte) -> Bool {
        guard filterLabel.map(karte.labels.contains) ?? true else { return false }
        let text = filterText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return true }
        let namen = board?.labels.filter { karte.labels.contains($0.id) }.map(\.name) ?? []
        return ([karte.titel, karte.notiz] + namen).contains { $0.localizedCaseInsensitiveContains(text) }
    }

    func rueckgaengig() { tausche(zurueck: true) }
    func wiederholen() { tausche(zurueck: false) }

    private func tausche(zurueck: Bool) {
        guard let i = boards.firstIndex(where: { $0.id == aktiv }),
              var s = zurueck ? undoStapel.popLast() : redoStapel.popLast() else { return }
        if zurueck { redoStapel.append(boards[i]) } else { undoStapel.append(boards[i]) }
        s.name = boards[i].name   // Umbenennen ist kein Schritt
        boards[i] = s
        textSchritt = nil
        if let k = offeneKarte, s.karte(k) == nil { offeneKarte = nil }
        aktualisiereFlags()
        speichere(s.id)
    }

    private func aktualisiereFlags() {
        kannUndo = !undoStapel.isEmpty
        kannRedo = !redoStapel.isEmpty
    }
}
