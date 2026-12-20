import Foundation

/// JSON-Wert ohne feste Gestalt. Hält Bedingungen fest, die diese Version nicht kennt (z. B. aus einer neueren App),
/// damit ein erneutes Speichern sie nicht zerstört.
enum SammlungJSON: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case zahl(Double)
    case text(String)
    case liste([SammlungJSON])
    case objekt([String: SammlungJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .zahl(d) }
        else if let s = try? c.decode(String.self) { self = .text(s) }
        else if let l = try? c.decode([SammlungJSON].self) { self = .liste(l) }
        else { self = .objekt(try c.decode([String: SammlungJSON].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .zahl(let d): try c.encode(d)
        case .text(let s): try c.encode(s)
        case .liste(let l): try c.encode(l)
        case .objekt(let o): try c.encode(o)
        }
    }
}

/// Eine Bedingung einer Sammlung („Tag ist kunde“, „nicht in einer Mappe“ …). `nicht` kehrt sie um.
/// Alle Bedingungen betreffen Karten (`Eintrag`) und werden in `SammlungSQL` (SQL) und `SammlungPruefer` (Swift) gleich ausgewertet.
struct SammlungBedingung: Codable, Equatable, Sendable {
    /// Zeitbezug in ganzen Tagen vor „jetzt“ (24-Stunden-Tage). Ein unbekanntes Datum (0) trifft weder `innerhalb` noch `vor`.
    enum Zeit: Equatable, Sendable {
        case innerhalb(tage: Int)   // Datum >= jetzt − tage
        case vor(tage: Int)         // Datum <  jetzt − tage
        case unbekannt              // Datum nicht erfasst (0)
    }

    enum Farbe: Equatable, Sendable {
        case irgendeine             // eigener Hex-Wert oder Palettenindex ≠ 0
        case palette(Int)           // gespeicherter Palettenindex (`Eintrag.farbe`)
        case hex(String)            // eigener Farbwert (`Eintrag.farbhex`), ohne „#“ und ohne Groß-/Kleinschreibung verglichen
    }

    enum Art: Equatable, Sendable {
        case kategorie([String])        // eine von (`Kategorie.rawValue`, z. B. „pdf“, „bild“, „weblink“)
        case endung([String])           // eine von, ohne Punkt, ohne Groß-/Kleinschreibung
        case name(String)               // Name enthält (wörtlich, ohne Groß-/Kleinschreibung)
        case tag(String)                // hat genau dieses Schlagwort (ohne Groß-/Kleinschreibung)
        case tagsVorhanden              // hat mindestens ein Schlagwort
        case kommentarVorhanden         // Kommentar ist mehr als Leerraum
        case lesezeichenVorhanden       // technisches Datei-Lesezeichen (Security-Scoped Bookmark), nicht „Web-Link“
        case farbe(Farbe)
        case defekt                     // Zustand „defekt“ (Datei fehlt / Verknüpfung nicht auflösbar)
        case geaendert(Zeit)            // Änderungsdatum der Datei (beim Hinzufügen gelesen)
        case hinzugefuegt(Zeit)         // Datum des Hinzufügens zu FUNDUS
        case aktivitaet(Zeit)           // jüngeres von beiden
        case leinwand(Int)
        case mappe(Int?)                // nil = in irgendeiner Mappe
        case bereich(Int?)              // nil = in irgendeinem Bereich (Kartenmitte im Rahmen)
        case unbekannt(SammlungJSON)    // nicht lesbar oder aus einer neueren Version: trifft nie, bleibt beim Speichern erhalten
    }

    var art: Art
    var nicht: Bool

    init(_ art: Art, nicht: Bool = false) { self.art = art; self.nicht = nicht }

    init(from decoder: Decoder) throws { self.init(json: try SammlungJSON(from: decoder)) }
    func encode(to encoder: Encoder) throws { try json.encode(to: encoder) }

    // MARK: JSON ⇄ Bedingung (flach, von Hand lesbar: {"art":"tag","text":"kunde","nicht":true})

    var json: SammlungJSON {
        if case .unbekannt(let roh) = art { return roh }
        var o: [String: SammlungJSON] = [:]
        func zeit(_ name: String, _ z: Zeit) {
            o["art"] = .text(name)
            switch z {
            case .innerhalb(let t): o["modus"] = .text("innerhalb"); o["zahl"] = .zahl(Double(t))
            case .vor(let t): o["modus"] = .text("vor"); o["zahl"] = .zahl(Double(t))
            case .unbekannt: o["modus"] = .text("unbekannt")
            }
        }
        switch art {
        case .kategorie(let w): o["art"] = .text("kategorie"); o["werte"] = .liste(w.map { .text($0) })
        case .endung(let w): o["art"] = .text("endung"); o["werte"] = .liste(w.map { .text($0) })
        case .name(let t): o["art"] = .text("name"); o["text"] = .text(t)
        case .tag(let t): o["art"] = .text("tag"); o["text"] = .text(t)
        case .tagsVorhanden: o["art"] = .text("tagsVorhanden")
        case .kommentarVorhanden: o["art"] = .text("kommentarVorhanden")
        case .lesezeichenVorhanden: o["art"] = .text("lesezeichenVorhanden")
        case .farbe(let f):
            o["art"] = .text("farbe")
            switch f {
            case .irgendeine: o["modus"] = .text("irgendeine")
            case .palette(let i): o["modus"] = .text("palette"); o["zahl"] = .zahl(Double(i))
            case .hex(let h): o["modus"] = .text("hex"); o["text"] = .text(h)
            }
        case .defekt: o["art"] = .text("defekt")
        case .geaendert(let z): zeit("geaendert", z)
        case .hinzugefuegt(let z): zeit("hinzugefuegt", z)
        case .aktivitaet(let z): zeit("aktivitaet", z)
        case .leinwand(let i): o["art"] = .text("leinwand"); o["zahl"] = .zahl(Double(i))
        case .mappe(let i): o["art"] = .text("mappe"); if let i { o["zahl"] = .zahl(Double(i)) }
        case .bereich(let i): o["art"] = .text("bereich"); if let i { o["zahl"] = .zahl(Double(i)) }
        case .unbekannt: break
        }
        if nicht { o["nicht"] = .bool(true) }
        return .objekt(o)
    }

    /// Liest eine Bedingung tolerant: Zusätzliche Felder werden ignoriert, fehlendes `nicht` heißt „nein“; was sich nicht
    /// eindeutig lesen lässt (unbekannte Art, fehlende oder falsche Angabe), wird `.unbekannt` und behält seinen Rohtext.
    init(json roh: SammlungJSON) {
        guard case .objekt(let o) = roh, case .text(let art)? = o["art"] else { self.init(.unbekannt(roh)); return }
        func text() -> String? { if case .text(let s)? = o["text"] { return s }; return nil }
        func zahl() -> Int? { if case .zahl(let d)? = o["zahl"] { return Int(exactly: d) }; return nil }
        func werte() -> [String]? {
            guard case .liste(let l)? = o["werte"] else { return nil }
            let s = l.compactMap { j -> String? in if case .text(let t) = j { return t }; return nil }
            return s.count == l.count ? s : nil
        }
        func modus() -> String? { if case .text(let s)? = o["modus"] { return s }; return nil }
        func zeit() -> Zeit? {
            switch modus() {
            case "innerhalb": return zahl().map { .innerhalb(tage: $0) }
            case "vor": return zahl().map { .vor(tage: $0) }
            case "unbekannt": return .unbekannt
            default: return nil
            }
        }
        // Eine optionale Zahl: fehlt sie, ist das „irgendeine/alle“; steht etwas Unlesbares da, ist die Bedingung unlesbar.
        func optionaleZahl() -> Int?? {
            guard let v = o["zahl"] else { return .some(nil) }
            if case .zahl(let d) = v, let i = Int(exactly: d) { return .some(i) }
            return nil
        }
        var neu: Art?
        switch art {
        case "kategorie": neu = werte().map { .kategorie($0) }
        case "endung": neu = werte().map { .endung($0) }
        case "name": neu = text().map { .name($0) }
        case "tag": neu = text().map { .tag($0) }
        case "tagsVorhanden": neu = .tagsVorhanden
        case "kommentarVorhanden": neu = .kommentarVorhanden
        case "lesezeichenVorhanden": neu = .lesezeichenVorhanden
        case "farbe":
            switch modus() {
            case "irgendeine": neu = .farbe(.irgendeine)
            case "palette": neu = zahl().map { .farbe(.palette($0)) }
            case "hex": neu = text().map { .farbe(.hex($0)) }
            default: neu = nil
            }
        case "defekt": neu = .defekt
        case "geaendert": neu = zeit().map { .geaendert($0) }
        case "hinzugefuegt": neu = zeit().map { .hinzugefuegt($0) }
        case "aktivitaet": neu = zeit().map { .aktivitaet($0) }
        case "leinwand": neu = zahl().map { .leinwand($0) }
        case "mappe": neu = optionaleZahl().map { .mappe($0) }
        case "bereich": neu = optionaleZahl().map { .bereich($0) }
        default: neu = nil
        }
        if let neu {
            var nicht = false
            if let n = o["nicht"] { guard case .bool(let b) = n else { self.init(.unbekannt(roh)); return }; nicht = b }
            self.init(neu, nicht: nicht)
        } else {
            self.init(.unbekannt(roh))
        }
    }
}

/// Eine gespeicherte Abfrage über die ganze Bibliothek: Bedingungen, verbunden mit „alle“ (UND) oder „eine“ (ODER).
///
/// - Eine leere Liste ist bei „alle“ wahr (jede Karte), bei „eine“ falsch (keine Karte).
/// - Versioniert (`version`, jetzt 1) und tolerant: unbekannte Felder werden ignoriert, fehlende bekommen Standardwerte,
///   unbekannte Bedingungen bleiben erhalten (`SammlungBedingung.Art.unbekannt`) und treffen nie.
///   Ein falsch getypter Kopf (z. B. `kombinator: 5`) oder kein JSON-Objekt macht die Abfrage unlesbar (`aus(json:)` = nil).
struct SammlungAbfrage: Codable, Equatable, Sendable {
    enum Kombinator: String, Sendable { case alle, eine }

    static let aktuelleVersion = 1

    var version: Int = SammlungAbfrage.aktuelleVersion
    var kombinator: Kombinator = .alle
    var bedingungen: [SammlungBedingung] = []

    init(_ kombinator: Kombinator = .alle, _ bedingungen: [SammlungBedingung] = []) {
        self.kombinator = kombinator
        self.bedingungen = bedingungen
    }

    /// Trifft nie (bei „eine“ ohne Bedingung) – Ersatz für gespeicherten Müll.
    static let trifftNie = SammlungAbfrage(.eine, [])

    init(from decoder: Decoder) throws {
        guard case .objekt(let o) = try SammlungJSON(from: decoder) else {
            throw DecodingError.typeMismatch(SammlungAbfrage.self, .init(codingPath: decoder.codingPath, debugDescription: "kein Objekt"))
        }
        func falsch(_ was: String) -> DecodingError { .dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: was)) }
        if let v = o["version"] {
            guard case .zahl(let d) = v, let i = Int(exactly: d) else { throw falsch("version") }
            version = i
        }
        if let k = o["kombinator"] {
            guard case .text(let s) = k, let kk = Kombinator(rawValue: s) else { throw falsch("kombinator") }
            kombinator = kk
        }
        if let b = o["bedingungen"] {
            guard case .liste(let l) = b else { throw falsch("bedingungen") }
            bedingungen = l.map { SammlungBedingung(json: $0) }
        }
    }

    func encode(to encoder: Encoder) throws {
        let o: [String: SammlungJSON] = ["version": .zahl(Double(version)), "kombinator": .text(kombinator.rawValue),
                                         "bedingungen": .liste(bedingungen.map { $0.json })]
        try SammlungJSON.objekt(o).encode(to: encoder)
    }

    /// Kompakter JSON-Text (sortierte Schlüssel) für die Spalte `sammlung.abfrage`.
    var json: String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let d = try? e.encode(self), let s = String(data: d, encoding: .utf8) else { return #"{"bedingungen":[],"kombinator":"eine","version":1}"# }
        return s
    }

    /// Liest gespeicherten Text; nil, wenn er unlesbar ist (Müll, kein Objekt, falsch getypter Kopf).
    static func aus(json: String) -> SammlungAbfrage? {
        guard let d = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SammlungAbfrage.self, from: d)
    }
}

/// Eine gespeicherte (Smarte) Sammlung.
struct Sammlung: Identifiable, Equatable, Sendable {
    var id: Int
    var name: String
    var symbol: String          // SF-Symbol-Name, leer = keins
    var abfrage: SammlungAbfrage
    var reihenfolge: Int
    var erstellt: Double
}

/// Eine fest eingebaute, NICHT gespeicherte Abfrage („Ohne Schlagworte“ …). Die Oberfläche kann sie als eigene Sammlung übernehmen
/// (`Ablage.legeSammlungAn`) oder nur anzeigen; `sortierung` ist die dazu passende Anzeigereihenfolge.
struct SammlungVorlage: Identifiable, Equatable, Sendable {
    var schluessel: String      // stabil, z. B. „ohneTags“
    var name: String
    var symbol: String
    var abfrage: SammlungAbfrage
    var sortierung: SammlungSortierung = .id
    var id: String { schluessel }
}
