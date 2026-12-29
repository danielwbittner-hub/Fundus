import Foundation
import CryptoKit

// Paket 6 (Spotlight und App Intents): reine Kennungs-, Beschreibungs- und Abgleich-Logik. Keine Systemaufrufe,
// kein CoreSpotlight, kein UI – darum vollständig mit Selbsttests prüfbar. Beschreibung: Werkzeuge/logik/p6-spotlight.md

/// Eine Zeile, wie FUNDUS sie an Spotlight gibt – bewusst NUR Titel, Tags, Kurzbeschreibung
/// und den Namen des Vorschaubilds. Nie der Volltext (`volltext.inhalt`), nie der Dateipfad.
struct SpotlightZeile: Equatable, Sendable {
    enum Art: String, Sendable { case karte = "k", leinwand = "l" }
    var art: Art
    var id: Int             // Karten-ID bzw. Leinwand-ID
    var boardID: Int        // Leinwand der Karte (bei .leinwand = id)
    var boardName: String
    var titel: String
    var tags: String        // wie in der Datenbank: durch Leerzeichen/Komma getrennt
    var kommentar: String
    var vorschau: String?   // Dateiname in .vorschau/ (kein Pfad)
}

/// Wohin ein Spotlight-Treffer zeigt (aus der `uniqueIdentifier` des Treffers gelesen).
enum SpotlightZiel: Equatable, Sendable {
    case karte(sammlung: String, board: Int, id: Int)
    case leinwand(sammlung: String, board: Int)
    case bereich(sammlung: String, board: Int, id: Int)   // nur aus Links, Spotlight indexiert keine Bereiche

    var sammlung: String {
        switch self { case .karte(let s, _, _), .leinwand(let s, _), .bereich(let s, _, _): return s }
    }
}

/// UserDefaults-Schlüssel der Spotlight-Anbindung (je Mac, NICHT in der Datenbank: Die Sammlung wird per Nextcloud auf andere
/// Macs gespiegelt – dort soll nichts still „an“ sein). Fehlender Schlüssel = AUS.
enum SpotlightSchluessel {
    /// Opt-in „In Spotlight suchen und öffnen“ (Bool, Standard AUS), je Sammlung.
    static func spotlight(_ sammlung: String) -> String { "spotlight.\(sammlung)" }
    /// Unterschalter „Vorschaubilder mitgeben“ (Bool, Standard AUS), je Sammlung.
    static func vorschau(_ sammlung: String) -> String { "spotlightVorschau.\(sammlung)" }
    /// Opt-in „Für Kurzbefehle und Siri freigeben“ (Bool, Standard AUS), je Sammlung.
    static func intents(_ sammlung: String) -> String { "intents.\(sammlung)" }
    /// Zeitpunkt des letzten Vollaufbaus (Date), je Sammlung.
    static func aufbau(_ sammlung: String) -> String { "spotlightAufbau.\(sammlung)" }
    /// Register Kennung → Ordnerpfad der Sammlungen, die Spotlight benutzen (für Treffer anderer Sammlungen und „alles entfernen“).
    static let sammlungen = "spotlightSammlungen"
    /// Zeitpunkt, zu dem Spotlight FUNDUS zuletzt um einen Neuaufbau gebeten hat (Date, global).
    static let zuruecksetzung = "spotlightZuruecksetzung"
}

/// Reine Kennungs- und Abgleich-Logik der Spotlight-Anbindung – ohne Systemaufrufe, also testbar.
enum SpotlightLogik {
    /// Domain-Wurzel: `deleteSearchableItems(withDomainIdentifiers: ["fundus"])` löscht rekursiv ALLES von FUNDUS.
    static let wurzel = "fundus"

    /// Wie viele Zeichen des Kommentars in die Kurzbeschreibung gehen.
    static let kommentarGrenze = 160

    /// Standard-Haltbarkeit eines Items ist 1 Monat (CSSearchableItem.h) – FUNDUS setzt 90 Tage und frischt beim Start
    /// (mindestens wöchentlich, `aufbauAlter`) auf. So räumen sich vergessene Sammlungen von selbst auf.
    static let haltbarkeit: TimeInterval = 90 * 86_400

    /// Älter als das → Vollaufbau (Spotlight verwirft Items nach `haltbarkeit`; Puffer für lange Pausen).
    static let aufbauAlter: TimeInterval = 7 * 86_400

    // MARK: Kennungen

    /// Kurze, stabile Kennung einer Sammlung aus ihrem Ordnerpfad. Hex, weil Domain-Teile keine
    /// Punkte enthalten dürfen (CSSearchableItem.h). Symlinks/`..`/Schrägstrich am Ende und
    /// Unicode-Schreibweise (NFC/NFD) ergeben dieselbe Kennung.
    static func sammlung(pfad: String) -> String {
        let url = URL(fileURLWithPath: pfad).resolvingSymlinksInPath().standardizedFileURL
        let norm = url.path.precomposedStringWithCanonicalMapping
        return SHA256.hash(data: Data(norm.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// Domain einer ganzen Sammlung (alle Leinwände, alle Karten).
    static func domain(sammlung: String, wurzel: String = SpotlightLogik.wurzel) -> String { "\(wurzel).\(sammlung)" }
    /// Unterdomain einer Leinwand – damit lässt sich eine gelöschte Leinwand samt Karten in einem Zug entfernen.
    static func domain(sammlung: String, board: Int, wurzel: String = SpotlightLogik.wurzel) -> String {
        "\(wurzel).\(sammlung).b\(board)"
    }

    /// `uniqueIdentifier` eines Treffers. Trägt Sammlung + Art + Leinwand + ID, weil Karten-IDs
    /// nur INNERHALB einer Sammlung eindeutig sind (und SQLite höchste IDs nach dem Löschen wiederverwendet).
    static func kennung(karte id: Int, board: Int, sammlung: String) -> String { "\(sammlung):k:\(board):\(id)" }
    static func kennung(leinwand board: Int, sammlung: String) -> String { "\(sammlung):l:\(board)" }
    static func kennung(_ z: SpotlightZeile, sammlung: String) -> String {
        z.art == .karte ? kennung(karte: z.id, board: z.boardID, sammlung: sammlung)
                        : kennung(leinwand: z.id, sammlung: sammlung)
    }

    static func domain(_ z: SpotlightZeile, sammlung: String, wurzel: String = SpotlightLogik.wurzel) -> String {
        domain(sammlung: sammlung, board: z.boardID, wurzel: wurzel)
    }

    /// Gegenstück zu `kennung` – nil bei fremden/kaputten Kennungen (nie abstürzen, nie raten).
    static func ziel(aus kennung: String) -> SpotlightZiel? {
        let t = kennung.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard let s = t.first, s.count == 12, s.allSatisfy({ $0.isHexDigit }) else { return nil }
        if t.count == 4, t[1] == "k", let b = Int(t[2]), let i = Int(t[3]), b > 0, i > 0 {
            return .karte(sammlung: s, board: b, id: i)
        }
        if t.count == 3, t[1] == "l", let b = Int(t[2]), b > 0 { return .leinwand(sammlung: s, board: b) }
        return nil
    }

    // MARK: Inhalt

    /// Titel im Treffer; leere Namen bekommen einen Ersatz (ein Treffer ohne Titel wäre unauffindbar und unlesbar).
    static func anzeigetitel(_ z: SpotlightZeile) -> String {
        let t = z.titel.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? (z.art == .karte ? "Ohne Titel" : "Leinwand") : t
    }

    /// Untertitel im Spotlight-Treffer: Leinwand · #Tags · Anfang des Kommentars (höchstens `kommentarGrenze` Zeichen).
    static func beschreibung(_ z: SpotlightZeile) -> String {
        var teile: [String] = []
        if z.art == .karte { teile.append("Leinwand „\(z.boardName)“") }
        let tags = Eintrag.zerlegeTags(z.tags)
        if !tags.isEmpty { teile.append(tags.map { "#\($0)" }.joined(separator: " ")) }
        let k = z.kommentar.trimmingCharacters(in: .whitespacesAndNewlines)
        if !k.isEmpty { teile.append(String(k.prefix(kommentarGrenze))) }
        return teile.joined(separator: " · ")
    }

    // MARK: Abgleich

    /// Fingerabdruck dessen, was Spotlight von der Zeile sieht. SHA-256, NICHT `hashValue`:
    /// der ist je Prozessstart anders gesalzen und taugt nicht zum Speichern.
    static func fingerabdruck(_ z: SpotlightZeile) -> String {
        let roh = [z.art.rawValue, String(z.boardID), z.boardName, z.titel, z.tags, z.kommentar, z.vorschau ?? ""]
            .joined(separator: "\u{1F}")
        return SHA256.hash(data: Data(roh.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    struct Abgleich: Equatable, Sendable {
        var zuIndexieren: [SpotlightZeile]   // neu oder geändert
        var zuEntfernen: [String]            // Kennungen, die es nicht mehr gibt
        var stand: [String: String]          // neuer Merker: Kennung → Fingerabdruck
    }

    /// Vergleicht den gemerkten Stand (`alt`) mit dem Ist-Zustand (`neu`).
    static func abgleich(alt: [String: String], neu: [SpotlightZeile], sammlung: String) -> Abgleich {
        var stand: [String: String] = [:]
        var rein: [SpotlightZeile] = []
        for z in neu {
            let k = kennung(z, sammlung: sammlung)
            let f = fingerabdruck(z)
            stand[k] = f
            if alt[k] != f { rein.append(z) }
        }
        let weg = alt.keys.filter { stand[$0] == nil }.sorted()
        return Abgleich(zuIndexieren: rein, zuEntfernen: weg, stand: stand)
    }

    /// Muss der Index dieser Sammlung ganz neu aufgebaut werden? Nie gemacht, älter als `aufbauAlter` (Spotlight verwirft
    /// Items nach `haltbarkeit`) oder VOR der letzten Zurücksetzung des Spotlight-Index (dann stimmt der Merker nicht mehr).
    static func brauchtVollaufbau(letzterAufbau: Date?, zuruecksetzung: Date?, jetzt: Date = Date()) -> Bool {
        guard let aufbau = letzterAufbau else { return true }
        if jetzt.timeIntervalSince(aufbau) > aufbauAlter { return true }
        return aufbau < (zuruecksetzung ?? .distantPast)
    }

    // MARK: Kurzbefehle: Dateien ohne festen Ort

    /// Liegt die Datei an einem flüchtigen Ort (Temp, Container, Cache)? Dann darf FUNDUS sie nicht
    /// nur per Pfad referenzieren (die Karte wäre bald tot), sondern kopiert sie nach `.erfasst/`.
    static func istFluechtig(_ url: URL) -> Bool {
        let p = url.resolvingSymlinksInPath().path
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path
        return p.hasPrefix(temp) || p.hasPrefix("/private/tmp/") || p.hasPrefix("/tmp/")
            || p.contains("/Library/Containers/") || p.contains("/Library/Group Containers/")
            || p.contains("/Library/Caches/")
    }
}
