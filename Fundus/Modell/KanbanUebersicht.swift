import Foundation

/// Reine Rechnungen über alle Boards – für die Seitenleiste („Fällig“) und die Schnellsuche. Archivierte Karten zählen nie:
/// Sie stehen in keiner Spalte.
struct KanbanFundstelle: Identifiable, Equatable {
    let board: String        // Kennung
    let boardName: String
    let spalte: String       // Name
    let erledigt: Bool       // Fertig-Spalte
    let karte: KanbanKarte
    let labelNamen: [String]
    var id: String { karte.id }
}

extension KanbanFaellig {
    /// Bis zu diesem Tag (einschließlich) steht eine Karte unter „Fällig“: heute und die sieben folgenden.
    static func horizont(heute: Date) -> String {
        tag(Calendar(identifier: .gregorian).date(byAdding: .day, value: 7, to: heute) ?? heute)
    }

    /// „23.12.“ – ein Datum aus einem früheren Jahr mit „25“ dahinter, sonst sähe es nach diesem Jahr aus.
    static func tagMonat(_ datum: String, heute: Date) -> String {
        let t = datum.split(separator: "-")
        guard t.count == 3 else { return datum }
        let frueher = t[0] < tag(heute).prefix(4)
        return "\(t[2]).\(t[1])." + (frueher ? String(t[0].suffix(2)) : "")
    }
}

extension Array where Element == KanbanBoard {
    private var sichtbareKarten: [KanbanFundstelle] {
        flatMap { b in
            b.spalten.flatMap { s in
                s.sichtbare.map { k in
                    KanbanFundstelle(board: b.id, boardName: b.name, spalte: s.name, erledigt: s.erledigt, karte: k,
                                     labelNamen: b.labels.filter { k.labels.contains($0.id) }.map(\.name))
                }
            }
        }
    }

    /// Überfällige und in den nächsten sieben Tagen fällige Karten außerhalb der Fertig-Spalten, nach Datum (dann Titel).
    func faelligeKarten(heute: Date = Date()) -> [KanbanFundstelle] {
        let bis = KanbanFaellig.horizont(heute: heute)
        return sichtbareKarten
            .filter { f in !f.erledigt && f.karte.faellig.map { KanbanFaellig.datum($0) != nil && $0 <= bis } == true }
            .sorted { ($0.karte.faellig ?? "", $0.karte.titel, $0.id) < ($1.karte.faellig ?? "", $1.karte.titel, $1.id) }
    }

    /// Karten, in denen jedes Wort vorkommt (Titel, Notiz, Labelnamen, Namen verknüpfter Dateien und Ordner), ohne Rücksicht
    /// auf Groß/Klein und Akzente; Treffer im Titel zuerst.
    /// shortcut: höchstens `grenze` Treffer, jedes Mal alle Karten durchsucht; ein Index erst, wenn das spürbar stockt.
    func sucheKarten(_ text: String, grenze: Int = 30) -> [KanbanFundstelle] {
        let woerter = text.split(whereSeparator: \.isWhitespace)
        guard !woerter.isEmpty else { return [] }
        func steht(_ wort: Substring, in feld: String) -> Bool {
            feld.range(of: wort, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let treffer = sichtbareKarten.filter { f in
            let felder = [f.karte.titel, f.karte.notiz] + f.labelNamen + f.karte.verweise.map(\.name)
            return woerter.allSatisfy { wort in felder.contains { steht(wort, in: $0) } }
        }
        let imTitel = { (f: KanbanFundstelle) in woerter.allSatisfy { steht($0, in: f.karte.titel) } }
        return Array<KanbanFundstelle>((treffer.filter(imTitel) + treffer.filter { !imTitel($0) }).prefix(grenze))
    }
}
