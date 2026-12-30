import SwiftUI

/// Ein Tastaturkürzel: Basistaste + Modifikatoren. `aktiv == false` = nicht belegt.
struct Kuerzel: Codable, Equatable {
    var taste: String            // z. B. "t", "0", "+", "return", "space"
    var command = true
    var shift = false
    var option = false
    var control = false
    var aktiv = true

    var modifiers: EventModifiers {
        var m: EventModifiers = []
        if command { m.insert(.command) }
        if shift { m.insert(.shift) }
        if option { m.insert(.option) }
        if control { m.insert(.control) }
        return m
    }
    var keyEquivalent: KeyEquivalent {
        switch taste {
        case "return": return .return
        case "space", " ": return .space
        case "delete": return .delete
        default:
            if let c = taste.first { return KeyEquivalent(c) }
            return KeyEquivalent("?")
        }
    }
    var belegt: Bool { aktiv && !taste.isEmpty }

    private var anzeigeTaste: String {
        switch taste {
        case "return": return "↩"
        case "space", " ": return "Leer"
        case "delete": return "⌫"
        case "+": return "+"
        case "-": return "–"
        default: return taste.uppercased()
        }
    }
    var anzeige: String {
        guard belegt else { return "—" }
        var s = ""
        if control { s += "⌃" }
        if option { s += "⌥" }
        if shift { s += "⇧" }
        if command { s += "⌘" }
        return s + anzeigeTaste
    }
}

/// Alle per Tastatur ansteuerbaren Werkzeuge/Befehle.
enum Werkzeugbefehl: String, CaseIterable, Identifiable {
    case schnellsuche
    case dateien, textfeld, zettel, link, ordner, bereich, board, verbinden
    case neueLeinwand
    case vergroessern, verkleinern, einpassen, zoomReset
    case widerrufen, wiederholen
    case gesundheit, uebersicht
    case seitenleiste, abschnittBereiche, abschnittSammlungen, abschnittAktivitaet
    case praesentation, praesentationAbBereich

    var id: String { rawValue }

    var titel: String {
        switch self {
        case .schnellsuche: return "Schnell finden"
        case .gesundheit: return "Gesundheits-Check"
        case .dateien: return "Dateien hinzufügen"
        case .textfeld: return "Textfeld"
        case .board: return "Kanban-Board"
        case .zettel: return "Notizzettel"
        case .link: return "Website-Link"
        case .ordner: return "Mappe"
        case .bereich: return "Bereich"
        case .verbinden: return "Verbinden"
        case .neueLeinwand: return "Neue Leinwand"
        case .vergroessern: return "Vergrößern"
        case .verkleinern: return "Verkleinern"
        case .einpassen: return "Alles einpassen"
        case .zoomReset: return "Zoom zurücksetzen (100 %)"
        case .widerrufen: return "Widerrufen"
        case .wiederholen: return "Wiederholen"
        case .uebersicht: return "Tastaturbefehle anzeigen"
        case .seitenleiste: return "Seitenleiste ein-/ausblenden"
        case .abschnittBereiche: return "Seitenleiste: Bereiche"
        case .abschnittSammlungen: return "Seitenleiste: Sammlungen"
        case .abschnittAktivitaet: return "Seitenleiste: Aktivität"
        case .praesentation: return "Präsentation starten"
        case .praesentationAbBereich: return "Präsentation ab gewähltem Bereich"
        }
    }
    var symbol: String {
        switch self {
        case .schnellsuche: return "magnifyingglass"
        case .gesundheit: return "stethoscope"
        case .dateien: return "doc.badge.plus"
        case .textfeld: return "character.textbox"
        case .zettel: return "note.text"
        case .link: return "globe"
        case .ordner: return "folder.badge.plus"
        case .bereich: return "rectangle.dashed"
        case .verbinden: return "point.topleft.down.to.point.bottomright.curvepath"
        case .board: return Kategorie.kanban.symbol
        case .neueLeinwand: return "square.stack.3d.up"
        case .vergroessern: return "plus.magnifyingglass"
        case .verkleinern: return "minus.magnifyingglass"
        case .einpassen: return "arrow.up.left.and.down.right.magnifyingglass"
        case .zoomReset: return "1.magnifyingglass"
        case .widerrufen: return "arrow.uturn.backward"
        case .wiederholen: return "arrow.uturn.forward"
        case .uebersicht: return "keyboard"
        case .seitenleiste: return "sidebar.left"
        case .abschnittBereiche: return SeitenleistenAbschnitt.bereiche.symbol
        case .abschnittSammlungen: return SeitenleistenAbschnitt.sammlungen.symbol
        case .abschnittAktivitaet: return SeitenleistenAbschnitt.aktivitaet.symbol
        case .praesentation, .praesentationAbBereich: return "play.rectangle"
        }
    }
    var gruppe: String {
        switch self {
        case .schnellsuche: return "Finden"
        case .dateien, .textfeld, .zettel, .link, .ordner, .bereich, .board, .verbinden: return "Objekte anlegen"
        case .neueLeinwand: return "Leinwände"
        case .vergroessern, .verkleinern, .einpassen, .zoomReset, .seitenleiste, .abschnittBereiche, .abschnittSammlungen, .abschnittAktivitaet,
             .praesentation, .praesentationAbBereich:
            return "Ansicht"
        case .widerrufen, .wiederholen: return "Bearbeiten"
        case .gesundheit, .uebersicht: return "Hilfe"
        }
    }
    static let gruppen = ["Finden", "Objekte anlegen", "Leinwände", "Ansicht", "Bearbeiten", "Hilfe"]

    var standard: Kuerzel {
        switch self {
        case .schnellsuche: return Kuerzel(taste: "k")
        case .dateien: return Kuerzel(taste: "o")
        case .textfeld: return Kuerzel(taste: "t")
        case .zettel: return Kuerzel(taste: "t", shift: true)
        case .link: return Kuerzel(taste: "l")
        case .ordner: return Kuerzel(taste: "o", shift: true)
        case .bereich: return Kuerzel(taste: "b", shift: true)
        case .verbinden: return Kuerzel(taste: "u")
        case .board: return Kuerzel(taste: "", command: false, aktiv: false)   // ohne Standard, frei belegbar
        case .neueLeinwand: return Kuerzel(taste: "n")
        case .vergroessern: return Kuerzel(taste: "+")
        case .verkleinern: return Kuerzel(taste: "-")
        case .einpassen: return Kuerzel(taste: "0")
        case .zoomReset: return Kuerzel(taste: "0", shift: true)
        case .widerrufen: return Kuerzel(taste: "z")
        case .wiederholen: return Kuerzel(taste: "z", shift: true)
        case .gesundheit: return Kuerzel(taste: "j", shift: true)
        case .uebersicht: return Kuerzel(taste: "/")
        case .seitenleiste: return Kuerzel(taste: "s", control: true)
        case .abschnittBereiche: return Kuerzel(taste: "1")
        case .abschnittSammlungen: return Kuerzel(taste: "2")
        case .abschnittAktivitaet: return Kuerzel(taste: "3")
        case .praesentation: return Kuerzel(taste: "p", option: true)
        case .praesentationAbBereich: return Kuerzel(taste: "p", shift: true, option: true)
        }
    }

    /// Der Befehl, der einen Abschnitt der Seitenleiste wählt.
    static func abschnitt(_ a: SeitenleistenAbschnitt) -> Werkzeugbefehl {
        switch a {
        case .bereiche: return .abschnittBereiche
        case .sammlungen: return .abschnittSammlungen
        case .aktivitaet: return .abschnittAktivitaet
        }
    }
}

/// Kürzel, die nicht belegbar sind: feste Menübefehle (stehen in `FundusApp`, hier nur für die Übersicht und den Kollisionstest) und die
/// des Systems. Ein belegbarer Befehl darf keines davon als Standard haben (Selbsttest „Kürzel: …“).
enum FesteKuerzel {
    /// Menübefehle von FUNDUS ohne eigene Belegung, in der Reihenfolge der Übersicht.
    static let menue: [(symbol: String, titel: String, kuerzel: Kuerzel)] = [
        ("photo", "Leinwand als Bild exportieren", Kuerzel(taste: "e")),
        ("doc.richtext", "Leinwand als PDF exportieren", Kuerzel(taste: "e", shift: true)),
        ("printer", "Leinwand drucken", Kuerzel(taste: "p")),
        ("gearshape", "Einstellungen", Kuerzel(taste: ",")),
        ("questionmark.circle", "FUNDUS-Hilfe", Kuerzel(taste: "?")),
    ]
    /// Befehle, die das System und die Standardmenüs besetzen (Beenden, Ausblenden, Fenster, Bearbeiten, Vollbild).
    static let system: [Kuerzel] = [
        Kuerzel(taste: "q"), Kuerzel(taste: "h"), Kuerzel(taste: "h", option: true), Kuerzel(taste: "m"), Kuerzel(taste: "w"),
        Kuerzel(taste: "f", control: true), Kuerzel(taste: "c"), Kuerzel(taste: "x"), Kuerzel(taste: "v"), Kuerzel(taste: "a"),
    ]
}

/// Speichert die (ggf. angepassten) Kürzel und verwaltet die Aufnahme neuer Tasten.
@MainActor
final class Tastenkuerzel: ObservableObject {
    @Published private var eigene: [String: Kuerzel] = [:]
    @Published var aufnahme: Werkzeugbefehl? = nil     // Befehl, der gerade neu belegt wird

    private let schluessel = "fundus.tastenkuerzel"

    init() { laden() }

    func kuerzel(_ b: Werkzeugbefehl) -> Kuerzel { eigene[b.rawValue] ?? b.standard }
    func istEigen(_ b: Werkzeugbefehl) -> Bool { eigene[b.rawValue] != nil }

    /// Belegt einen Befehl neu; ein evtl. doppelt belegter anderer Befehl wird frei.
    func setze(_ b: Werkzeugbefehl, _ k: Kuerzel) {
        for andere in Werkzeugbefehl.allCases where andere != b {
            let vorhanden = kuerzel(andere)
            if vorhanden.belegt, vorhanden.taste == k.taste, vorhanden.modifiers == k.modifiers {
                eigene[andere.rawValue] = Kuerzel(taste: "", command: false, aktiv: false)
            }
        }
        eigene[b.rawValue] = k
        speichern()
    }
    func loesche(_ b: Werkzeugbefehl) {
        eigene[b.rawValue] = Kuerzel(taste: "", command: false, aktiv: false)
        speichern()
    }
    func zuruecksetzen(_ b: Werkzeugbefehl) { eigene[b.rawValue] = nil; speichern() }
    func allesZuruecksetzen() { eigene.removeAll(); speichern() }

    private func speichern() {
        if let d = try? JSONEncoder().encode(eigene) { UserDefaults.standard.set(d, forKey: schluessel) }
    }
    private func laden() {
        if let d = UserDefaults.standard.data(forKey: schluessel),
           let m = try? JSONDecoder().decode([String: Kuerzel].self, from: d) { eigene = Self.bereinige(m) }
    }

    /// Ein Update bringt neue Standardkürzel mit: Hat jemand dieselbe Taste früher selbst vergeben, behält die eigene Belegung sie
    /// (wie in `setze`), der Standard des anderen Befehls wird frei. Gegenseitig eigene Belegungen bleiben, wie sie sind.
    static func bereinige(_ eigene: [String: Kuerzel]) -> [String: Kuerzel] {
        var neu = eigene
        for b in Werkzeugbefehl.allCases {
            guard let k = eigene[b.rawValue], k.belegt else { continue }
            for andere in Werkzeugbefehl.allCases where andere != b && eigene[andere.rawValue] == nil {
                let s = andere.standard
                if s.belegt, s.taste == k.taste, s.modifiers == k.modifiers {
                    neu[andere.rawValue] = Kuerzel(taste: "", command: false, aktiv: false)
                }
            }
        }
        return neu
    }
}

/// Wendet ein Kürzel auf einen Button an – oder nichts, wenn es nicht belegt ist.
struct KuerzelTaste: ViewModifier {
    let k: Kuerzel
    func body(content: Content) -> some View {
        if k.belegt {
            content.keyboardShortcut(k.keyEquivalent, modifiers: k.modifiers)
        } else {
            content
        }
    }
}
extension View {
    func kuerzel(_ k: Kuerzel) -> some View { modifier(KuerzelTaste(k: k)) }
}
