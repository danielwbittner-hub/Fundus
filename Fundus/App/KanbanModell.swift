import SwiftUI

/// Zustand der Kanban-Boards (eigenes Objekt wie `SammlungenModell`: Ein Anschlag im Board zeichnet die Leinwand nicht neu).
/// Jede Änderung läuft durch `aendere`: Widerrufen-Schritt anlegen, anwenden, speichern.
@MainActor
final class KanbanModell: ObservableObject {
    @Published private(set) var boards: [KanbanBoard] = [] { didSet { liste.uebernimm(boards) } }
    let liste = KanbanBoardListe()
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
    /// Stand der Verknüpfungen (fehlt, Anzahl), Schlüssel = Kennung der Verknüpfung.
    @Published var verweisStand: [String: KanbanVerweisStand] = [:]
    /// Worüber gerade Dateien aus dem Finder schweben (Hervorhebung).
    @Published var ablageZiel: KanbanAblage?
    /// Höchstens eine Prüfung je Verknüpfung: Ein hängendes Netzlaufwerk soll nicht Thread um Thread belegen.
    private var prueft: Set<String> = []
    private(set) var oeffnung = 0   // Ergebnisse aus einer inzwischen geschlossenen Bibliothek verwerfen
    /// Eigene Schlange statt `Task`: Blockierendes Lesen darf weder Oberfläche noch Speichern aufhalten.
    /// shortcut: hängen acht Prüfungen an toten Laufwerken, warten die übrigen; dann je Laufwerk eine eigene Schlange.
    private static let schlange: OperationQueue = {
        let q = OperationQueue(); q.maxConcurrentOperationCount = 8; q.qualityOfService = .utility; return q
    }()

    private var ablage: Ablage?
    /// Ein Schritt: der Stand des gezeigten Boards – beim Verschieben auf ein anderes dazu, welche Karte wohin ging.
    private struct Stand { var board: KanbanBoard; var umzug: Umzug? = nil }
    private struct Umzug { let karte: String; let ziel: String; let spalte: String }
    private var undoStapel: [Stand] = []
    private var redoStapel: [Stand] = []
    /// Laufende Texteingabe („Karte/Feld“): Sie ist EIN Schritt, nicht einer je Tastendruck.
    private var textSchritt: String?
    /// Noch zu schreibende Boards. Ein einziger Schreiber nimmt sie nacheinander: Die Reihenfolge stimmt, und schnelle Folgen
    /// (Tippen) fallen zu einem Schreibvorgang zusammen.
    private var offen: [String] = []   // Reihenfolge zählt: Beim Verschieben einer Karte muss das Ziel zuerst geschrieben werden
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
        verweisStand = [:]
        prueft = []; oeffnung += 1
        betrete(nil)
    }

    func fertigGespeichert() async {
        if !fehlgeschlagen.isEmpty {   // ein letzter Versuch
            let nochmal = fehlgeschlagen
            fehlgeschlagen = []
            nochmal.forEach { speichere($0) }
        }
        await schreiber?.value
    }

    private func speichere(_ id: String, zuerst: Bool = false) {
        if zuerst { offen.removeAll { $0 == id }; offen.insert(id, at: 0) }
        else if !offen.contains(id) { offen.append(id) }
        guard schreiber == nil, let ablage else { return }
        schreiber = Task {
            while !offen.isEmpty {
                let id = offen.removeFirst()
                if let b = boards.first(where: { $0.id == id }) {
                    if await ablage.speichereKanban(b) { fehlgeschlagen.remove(id) }
                    else { fehlgeschlagen.insert(id); melde("Das Board ließ sich nicht in der Bibliothek speichern.") }
                } else if await ablage.loescheKanban(id) {
                    fehlgeschlagen.remove(id)
                } else {
                    fehlgeschlagen.insert(id); melde("Das Board ließ sich nicht aus der Bibliothek löschen.")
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
        offeneKarte = nil; eingabe = nil; filterText = ""; filterLabel = nil; ablageZiel = nil
        aktualisiereFlags()
    }

    @discardableResult
    func neuesBoard(_ vorlage: KanbanVorlage, name: String? = nil) -> String {
        let board = vorlage.board(name: name ?? "Board \(boards.count + 1)")
        boards.append(board)
        speichere(board.id)
        return board.id
    }

    /// Ganzes Board noch einmal („… Kopie“). Wie das Anlegen kein Widerrufen-Schritt.
    @discardableResult
    func dupliziere(board id: String) -> String? {
        guard let board = boards.first(where: { $0.id == id }) else { return nil }
        let neu = board.kopie(name: board.name + " Kopie")
        boards.append(neu)
        speichere(neu.id)
        return neu.id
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
        if schluessel == nil || schluessel != textSchritt { merke(Stand(board: boards[i])) }
        textSchritt = schluessel
        boards[i] = neu
        aktualisiereFlags()
        speichere(neu.id)
    }

    private func merke(_ stand: Stand) {
        undoStapel.append(stand)
        if undoStapel.count > 80 { undoStapel.removeFirst() }
        redoStapel = []
    }

    /// Eine Karte des gezeigten Boards auf ein anderes verschieben, in die gleichnamige Spalte (sonst die erste). Labels gehören
    /// zum Board: Es bleiben die, die es drüben unter demselben Namen gibt. Ein Widerrufen-Schritt.
    func verschiebe(karte id: String, aufBoard ziel: String) {
        guard let i = boards.firstIndex(where: { $0.id == aktiv }), let j = boards.firstIndex(where: { $0.id == ziel }), i != j,
              let o = boards[i].ort(id), var karte = boards[i].karte(id), !boards[j].spalten.isEmpty else { return }
        let name = boards[i].spalten[o.spalte].name
        let spalte = boards[j].spalten.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } ?? boards[j].spalten[0]
        let labelNamen = Set(boards[i].labels.filter { karte.labels.contains($0.id) }.map { $0.name.lowercased() })
        karte.labels = Set(boards[j].labels.filter { labelNamen.contains($0.name.lowercased()) }.map(\.id))
        merke(Stand(board: boards[i], umzug: Umzug(karte: id, ziel: ziel, spalte: spalte.id)))
        textSchritt = nil
        boards[i].entferne(karte: id)
        lege(karte, in: spalte.id, board: j)
        if offeneKarte == id { offeneKarte = nil }
        aktualisiereFlags()
        speichere(boards[i].id); speichere(ziel, zuerst: true)   // Ziel zuerst: Die Zeile zieht um, statt erst zu verschwinden
        melde("Nach „\(boards[j].name)“ verschoben.")
    }

    private func lege(_ karte: KanbanKarte, in spalte: String, board j: Int) {
        guard let s = boards[j].spalten.firstIndex(where: { $0.id == spalte }) else { return }
        boards[j].spalten[s].karten.insert(karte, at: 0)
    }

    /// Ein bestimmtes Board ändern. Das gezeigte läuft über `aendere` (mit Widerrufen); ein anderes (auf der Leinwand) wird nur
    /// geändert und gespeichert – um das Widerrufen kümmert sich dann der Aufrufer.
    func aendere(board id: String, _ arbeit: (inout KanbanBoard) -> Void) {
        if id == aktiv { return aendere(textSchritt: nil, arbeit) }
        guard let i = boards.firstIndex(where: { $0.id == id }) else { return }
        var neu = boards[i]
        arbeit(&neu)
        guard neu != boards[i] else { return }
        boards[i] = neu
        speichere(id)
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
              let stand = zurueck ? undoStapel.popLast() : redoStapel.popLast() else { return }
        var s = stand.board
        var andere: String?
        if let u = stand.umzug {
            // Die Karte steht auf genau einem Board: Sie verlässt das eine, wenn sie auf dem anderen wieder erscheint.
            guard let j = boards.firstIndex(where: { $0.id == u.ziel }) else { return aktualisiereFlags() }
            if zurueck {
                guard boards[j].karte(u.karte) != nil else { return aktualisiereFlags() }
                boards[j].entferne(karte: u.karte)
            } else {
                guard var karte = boards[i].karte(u.karte) else { return aktualisiereFlags() }
                let namen = Set(boards[i].labels.filter { karte.labels.contains($0.id) }.map { $0.name.lowercased() })
                karte.labels = Set(boards[j].labels.filter { namen.contains($0.name.lowercased()) }.map(\.id))
                lege(karte, in: u.spalte, board: j)
            }
            andere = u.ziel
        }
        let gegen = Stand(board: boards[i], umzug: stand.umzug)
        if zurueck { redoStapel.append(gegen) } else { undoStapel.append(gegen) }
        s.name = boards[i].name   // Umbenennen ist kein Schritt
        boards[i] = s
        textSchritt = nil
        if let k = offeneKarte, s.karte(k) == nil { offeneKarte = nil }
        aktualisiereFlags()
        speichere(s.id)
        if let andere {   // das Board, auf dem die Karte jetzt steht, zuerst
            speichere(andere)
            speichere(zurueck ? s.id : andere, zuerst: true)
        }
    }

    // MARK: Verknüpfungen

    var siehtNach: Bool { !prueft.isEmpty }

    /// Liest im Hintergrund, ob die Ziele da sind und was sie enthalten. Ändert nie ein Board (kein Widerrufen-Schritt).
    func sehNach(_ verweise: [KanbanVerweis]) {
        let jetzt = oeffnung
        for v in verweise where prueft.insert(v.id).inserted {
            Self.schlange.addOperation { [weak self] in
                let stand = v.stand()
                Task { @MainActor [weak self] in
                    guard let self, jetzt == self.oeffnung else { return }
                    self.prueft.remove(v.id)
                    if self.verweisStand[v.id] != stand { self.verweisStand[v.id] = stand }
                }
            }
        }
    }

    /// Wo das Ziel zuletzt gesehen wurde. `isDirectory` mitgeben: Sonst sähe `URL` selbst auf der Platte nach.
    func ort(_ v: KanbanVerweis) -> URL { URL(fileURLWithPath: verweisStand[v.id]?.ort ?? v.pfad, isDirectory: v.istOrdner) }

    func schwebt(ueber ziel: KanbanAblage) -> Binding<Bool> {
        Binding(get: { self.ablageZiel == ziel },
                set: { if $0 { self.ablageZiel = ziel } else if self.ablageZiel == ziel { self.ablageZiel = nil } })
    }

    private func aktualisiereFlags() {
        kannUndo = !undoStapel.isEmpty
        kannRedo = !redoStapel.isEmpty
    }
}

/// Nur Namen und Reihenfolge der Boards. Die Menüs an jeder Leinwand-Karte hören darauf statt auf jede Änderung in einem Board –
/// ohne eigenes Beobachten bliebe ihre Liste auf dem Stand, den sie beim Bau der Karte hatte.
@MainActor
final class KanbanBoardListe: ObservableObject {
    struct Zeile: Identifiable, Equatable { let id: String; let name: String; let leer: Bool }
    @Published private(set) var zeilen: [Zeile] = []

    func uebernimm(_ boards: [KanbanBoard]) {
        let neu = boards.map { Zeile(id: $0.id, name: $0.name, leer: $0.spalten.isEmpty) }
        if neu != zeilen { zeilen = neu }
    }
}
