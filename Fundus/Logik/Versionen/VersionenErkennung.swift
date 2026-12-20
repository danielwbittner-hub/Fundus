import Foundation

/// Eine Karte, wie die Versionserkennung sie braucht (`Eintrag` plus das Änderungsdatum aus der Datenbank).
struct VersionsKarte: Equatable, Sendable {
    var id: Int
    var name: String            // mit Endung, wie `Eintrag.name`
    var endung: String          // ohne Punkt; leer (Web-Links, Ordner) = nimmt nicht teil
    var geaendert: Date?        // Änderungsdatum der Datei; nil = unbekannt
    var groesse: Int = 0        // nur noch Tie-Break: bei sonst gleichem Rang und Datum liegt die größere Datei vorn
    var pfad: String = ""       // dieselbe Datei (gleicher nichtleerer Pfad) zählt nur einmal

    init(id: Int, name: String, endung: String, geaendert: Date?, groesse: Int = 0, pfad: String = "") {
        self.id = id; self.name = name; self.endung = endung; self.geaendert = geaendert; self.groesse = groesse; self.pfad = pfad
    }

    init(_ k: SammlungKarte) {
        self.init(id: k.id, name: k.name, endung: k.endung, geaendert: k.geaendertAm, groesse: k.groesse, pfad: k.pfad)
    }
}

struct VersionsMitglied: Equatable, Sendable {
    var id: Int
    var marken: [String]        // gefundene Marken von links nach rechts, Schreibweise wie im Namen (z. B. „v2“, „(final)“)
    var begruendung: String     // z. B. „Marke „v2“ → Version 2“ oder „keine Versionsmarke (Ausgangsdatei)“
}

struct Versionsgruppe: Equatable, Sendable {
    var wurzel: String                  // Name ohne Marken, Schreibweise des aktuellen Mitglieds
    var familie: String                 // Dateityp-Familie (jpg = jpeg, doc = docx …)
    var mitglieder: [VersionsMitglied]  // aktuelle Fassung zuerst; immer mindestens zwei
    /// Alle Mitglieder tragen ein Datum und unterscheiden sich nur dadurch („Protokoll 2024-03-01“, „… 2024-04-01“). Das kann eine
    /// Versionsreihe sein (Stand-Exporte eines Plakats) oder eine Serie verschiedener Dokumente – die Oberfläche kann solche Gruppen weglassen.
    var nurDatum: Bool

    var aktuell: VersionsMitglied { mitglieder[0] }
    var veraltet: [VersionsMitglied] { Array(mitglieder.dropFirst()) }
}

/// Erkennt Fassungen derselben Datei anhand ihrer Namen – rein, ohne Dateizugriff. Grundsatz: lieber eine Gruppe zu wenig als eine falsche.
///
/// Eine Gruppe entsteht, wenn mindestens zwei Karten dieselbe Wurzel (Name ohne Versionsmarken) und dieselbe Dateityp-Familie haben und
/// sich in ihren Marken unterscheiden. Marken am Namensende (auch gestapelt, Trenner Leerzeichen _ - . – —):
/// `vN` / `vN.M` / „Version N“, final / endgültig (auch mit Zahl: final2), neu, alt/old, Entwurf/draft, Korrektur/korrigiert/überarbeitet,
/// Kopie/copy (auch mit Zahl), „(2)“, „Kopie von …“ / „Copy of …“ am Anfang, Datumsangaben (2024-03-01, 20240301, 01.03.2024, 01.03.24,
/// auch mit „Stand“/„vom“), auch in runden oder eckigen Klammern. Nackte Zahlen („Seite 2“, „Plakat 2024“, „Flyer A5“) sind KEINE Marken.
enum Versionen {
    struct Marke: Equatable, Sendable {
        enum Art: Equatable, Sendable {
            case version(Int)       // Hauptnummer · 1000 + Unternummer
            case endfassung(Int)    // „final“, „endgültig“; 0 = ohne Zahl
            case kopie(Int)         // „Kopie“, „copy 2“, „(2)“
            case aelter             // „alt“, „old“, „Entwurf“, „draft“
            case neuer(Int)         // „neu“; 0 = ohne Zahl
            case korrigiert(Int)    // „Korrektur“, „überarbeitet“; 0 = ohne Zahl
            case datum(Int)         // JJJJMMTT
        }

        var text: String
        var art: Art

        var bedeutung: String {
            switch art {
            case .version(let v): return "Version \(v / 1000)" + (v % 1000 > 0 ? ".\(v % 1000)" : "")
            case .endfassung(let n): return n > 1 ? "Endfassung \(n)" : "Endfassung"
            case .kopie(let n): return n > 1 ? "Kopie \(n)" : "Kopie"
            case .aelter: return "ältere Fassung"
            case .neuer: return "neuere Fassung"
            case .korrigiert: return "korrigierte Fassung"
            case .datum(let d): return String(format: "Stand %02ld.%02ld.%04ld", d % 100, (d / 100) % 100, d / 10000)
            }
        }
    }

    struct Zerlegung: Equatable, Sendable {
        var wurzel: String          // Name ohne Marken und Endung, Schreibweise wie im Namen
        var schluessel: String      // Vergleichsform der Wurzel (klein, Trenner zu einem Leerzeichen)
        var marken: [Marke]         // von links nach rechts
    }

    /// Dateityp-Familie: gleichwertige Endungen zählen als eine (jpg/jpeg, tif/tiff, doc/docx …). Nicht aus `Kategorie`: INDD und IDML,
    /// PNG und JPG sind verschiedene Dateien, keine Fassungen voneinander.
    static func familie(endung: String) -> String {
        let k = endung.lowercased()
        return familien[k] ?? k
    }

    private static let vorsaetze = [("kopie von ", "Kopie von"), ("copy of ", "Copy of")].map { (muster: Array($0.0.utf8), text: $0.1) }

    private static let familien = ["jpeg": "jpg", "jpe": "jpg", "tif": "tiff", "htm": "html", "docx": "doc", "xlsx": "xls", "pptx": "ppt",
                                   "markdown": "md", "yml": "yaml", "heif": "heic"]

    // MARK: Zerlegung eines Namens

    /// Trennt die Marken vom Namen ab. Eine Marke wird nur abgetrennt, wenn davor noch etwas steht („final.pdf“ bleibt ganz Wurzel).
    static func zerlege(name: String, endung: String) -> Zerlegung {
        var roh = Array(name.utf8)
        if !endung.isEmpty {
            let ext = Array(endung.utf8), n = ext.count
            if roh.count > n + 1, roh[roh.count - n - 1] == 46,
               (0..<n).allSatisfy({ klein(roh[roh.count - n + $0]) == klein(ext[$0]) }) { roh.removeLast(n + 1) }
        }
        let ascii = !roh.contains { $0 >= 0x80 }
        if !ascii { roh = Array(String(decoding: roh, as: UTF8.self).precomposedStringWithCanonicalMapping.utf8) }
        let b = roh.map(klein)                       // nur ASCII klein, gleiche Länge wie `roh`

        var e = ohneTrenner(b, b.count)
        var marken: [Marke] = []                      // von rechts nach links gefunden
        while marken.count < 6, e > 0, let m = marke(b, e) {
            let rest = ohneTrenner(b, m.start)
            if rest == 0 { break }
            marken.append(Marke(text: String(decoding: roh[m.start..<e], as: UTF8.self), art: m.art))
            e = rest
        }
        var anfang = 0
        for v in vorsaetze where e > v.muster.count && beginntMit(b, v.muster) {
            anfang = v.muster.count
            marken.append(Marke(text: v.text, art: .kopie(1)))
            break
        }
        while anfang < e, b[anfang] == 32 || b[anfang] == 95 || b[anfang] == 45 || b[anfang] == 46 { anfang += 1 }
        let wurzel = String(decoding: roh[anfang..<e], as: UTF8.self)
        let wurzelAscii = ascii || !roh[anfang..<e].contains { $0 >= 0x80 }
        let schluessel = kollabiert(wurzelAscii ? Array(b[anfang..<e]) : Array(Sammlungen.falte(wurzel).utf8))
        return Zerlegung(wurzel: wurzel, schluessel: schluessel, marken: marken.reversed())
    }

    // MARK: Gruppieren

    /// Was die Marken über eine Fassung sagen. `stand` (größer = neuer) ordnet nach: Endfassung (ja/nein, Nummer), Versionsnummer, neu/alt,
    /// Datum in der Marke; ohne Versionsmarke zählt eine Datei wie „v1“ (1000). Eine Kopie ist nicht von sich aus neuer – ob Original oder
    /// Kopie weitergearbeitet wurde, zeigt das Änderungsdatum der Datei –, darum steht `kopie` nicht in `stand`, unterscheidet aber
    /// Fassungen (sonst bildeten „Brief“ und „Brief Kopie“ keine Gruppe).
    private struct Rang: Hashable {
        var endfassung = 0, endfassungNr = 0, version = 1000, kopie = 0, zusatz = 0, datum = 0
        var stand: (Int, Int, Int, Int, Int) { (endfassung, endfassungNr, version, zusatz, datum) }
        var ohneDatum: Rang { var r = self; r.datum = 0; return r }

        init(_ marken: [Marke]) {
            var versionGesetzt = false
            for m in marken {
                switch m.art {
                case .version(let v): version = versionGesetzt ? max(version, v) : v; versionGesetzt = true
                case .endfassung(let n): endfassung = 1; endfassungNr = max(endfassungNr, max(1, n))
                case .kopie(let n): kopie = max(kopie, max(1, n))
                case .aelter: zusatz -= 1
                case .neuer(let n), .korrigiert(let n): zusatz += max(1, n)
                case .datum(let d): datum = max(datum, d)
                }
            }
        }
    }

    /// Gruppen von Fassungen. Karten ohne Endung (Web-Links, Ordner) nehmen nicht teil, dieselbe Datei (gleicher nichtleerer Pfad) zählt
    /// einmal. Die Gruppen sind nach dem Änderungsdatum ihrer aktuellen Fassung geordnet (jüngste zuerst, unbekanntes zuletzt).
    /// In einer Gruppe: aktuelle Fassung zuerst. Es entscheiden nacheinander: der Stand der Marken, das Änderungsdatum der Datei (jüngere zuerst,
    /// unbekanntes zuletzt), die Kopiernummer (das Original vor seinen Kopien), die Größe (größere zuerst), die ID.
    static func gruppiere(_ karten: [VersionsKarte]) -> [Versionsgruppe] {
        struct Posten { var karte: VersionsKarte; var zerlegung: Zerlegung; var rang: Rang }
        var jeSchluessel: [String: [Posten]] = [:]
        var schluessel: [String] = []
        var pfade = Set<String>()
        for k in karten where !k.endung.isEmpty {
            if !k.pfad.isEmpty, !pfade.insert(k.pfad).inserted { continue }
            let z = zerlege(name: k.name, endung: k.endung)
            guard z.schluessel.unicodeScalars.count >= 2 else { continue }
            let s = familie(endung: k.endung) + "\u{1}" + z.schluessel
            if jeSchluessel[s] == nil { schluessel.append(s) }
            jeSchluessel[s, default: []].append(Posten(karte: k, zerlegung: z, rang: Rang(z.marken)))
        }

        var gruppen: [(gruppe: Versionsgruppe, neuestes: Date?, erste: Int)] = []
        for s in schluessel {
            guard var p = jeSchluessel[s], p.count >= 2, Set(p.map { $0.rang }).count >= 2 else { continue }
            p.sort { a, b in
                if a.rang.stand != b.rang.stand { return a.rang.stand > b.rang.stand }
                if a.karte.geaendert != b.karte.geaendert { return (a.karte.geaendert ?? .distantPast) > (b.karte.geaendert ?? .distantPast) }
                if a.rang.kopie != b.rang.kopie { return a.rang.kopie < b.rang.kopie }
                if a.karte.groesse != b.karte.groesse { return a.karte.groesse > b.karte.groesse }
                return a.karte.id < b.karte.id
            }
            let nurDatum = p.allSatisfy { x in x.zerlegung.marken.contains { if case .datum = $0.art { return true }; return false } }
                && Set(p.map { $0.rang.ohneDatum }).count == 1
            let mitglieder = p.map { x in
                VersionsMitglied(id: x.karte.id, marken: x.zerlegung.marken.map { $0.text }, begruendung: begruendung(x.zerlegung.marken))
            }
            gruppen.append((Versionsgruppe(wurzel: p[0].zerlegung.wurzel, familie: familie(endung: p[0].karte.endung), mitglieder: mitglieder, nurDatum: nurDatum),
                            p[0].karte.geaendert, p.map { $0.karte.id }.min() ?? 0))
        }
        gruppen.sort { a, b in
            if a.neuestes != b.neuestes { return (a.neuestes ?? .distantPast) > (b.neuestes ?? .distantPast) }
            let (x, y) = (a.gruppe.wurzel.lowercased(), b.gruppe.wurzel.lowercased())
            return x != y ? x < y : a.erste < b.erste
        }
        return gruppen.map { $0.gruppe }
    }

    private static func begruendung(_ marken: [Marke]) -> String {
        marken.isEmpty ? "keine Versionsmarke (Ausgangsdatei)" : marken.map { "Marke „\($0.text)“ → \($0.bedeutung)" }.joined(separator: "; ")
    }

    // MARK: Bytes

    @inline(__always) private static func klein(_ c: UInt8) -> UInt8 { c >= 65 && c <= 90 ? c + 32 : c }
    @inline(__always) private static func istZiffer(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }

    /// Länge des Trenners, der bei `e` (exklusiv) endet: Leerzeichen, Tab, _ - . oder Halbgeviert-/Geviertstrich; 0 = keiner.
    private static func trennerLaenge(_ b: [UInt8], _ e: Int) -> Int {
        guard e > 0 else { return 0 }
        switch b[e - 1] {
        case 32, 9, 95, 45, 46: return 1
        case 0x93, 0x94: return e >= 3 && b[e - 3] == 0xE2 && b[e - 2] == 0x80 ? 3 : 0
        default: return 0
        }
    }

    private static func ohneTrenner(_ b: [UInt8], _ e: Int) -> Int {
        var e = e
        while true { let n = trennerLaenge(b, e); if n == 0 { return e }; e -= n }
    }

    /// Steht vor `s` ein Trenner, eine öffnende Klammer oder der Anfang? Marken gelten nur an solchen Wortgrenzen.
    private static func grenze(_ b: [UInt8], _ s: Int) -> Bool { s == 0 || trennerLaenge(b, s) > 0 || b[s - 1] == 40 || b[s - 1] == 91 }

    private static func endetMit(_ b: [UInt8], _ e: Int, _ muster: [UInt8]) -> Bool {
        guard e >= muster.count else { return false }
        let s = e - muster.count
        for i in 0..<muster.count where b[s + i] != muster[i] { return false }
        return true
    }

    private static func beginntMit(_ b: [UInt8], _ muster: [UInt8]) -> Bool {
        guard b.count >= muster.count else { return false }
        for i in 0..<muster.count where b[i] != muster[i] { return false }
        return true
    }

    private static func wert(_ b: [UInt8], _ s: Int, _ e: Int) -> Int { (s..<e).reduce(0) { $0 * 10 + Int(b[$1] - 48) } }

    /// Wurzel als Vergleichsschlüssel: Trenner (auch mehrere) zu einem Leerzeichen, Ränder ohne Trenner.
    private static func kollabiert(_ s: [UInt8]) -> String {
        var aus: [UInt8] = []
        aus.reserveCapacity(s.count)
        var i = 0, offen = false
        while i < s.count {
            let c = s[i]
            let n: Int = (c == 32 || c == 9 || c == 95 || c == 45 || c == 46) ? 1
                : (c == 0xE2 && i + 2 < s.count && s[i + 1] == 0x80 && (s[i + 2] == 0x93 || s[i + 2] == 0x94)) ? 3 : 0
            if n > 0 { offen = !aus.isEmpty; i += n; continue }
            if offen { aus.append(32); offen = false }
            aus.append(c)
            i += 1
        }
        return String(decoding: aus, as: UTF8.self)
    }

    // MARK: Marken am Ende erkennen (b = Name in Normalform C, ASCII klein; Treffer = Anfang und Art der Marke bis `e`)

    private typealias Treffer = (start: Int, art: Marke.Art)

    private static func marke(_ b: [UInt8], _ e: Int) -> Treffer? {
        let c = b[e - 1]
        return c == 41 || c == 93 ? klammer(b, e) : markeOhneKlammer(b, e)
    }

    private static func markeOhneKlammer(_ b: [UInt8], _ e: Int) -> Treffer? {
        guard istZiffer(b[e - 1]) else { return wort(b, e).map { ($0.start, $0.art.marke(0)) } }
        if let d = datum(b, e) { return (d.start, .datum(d.wert)) }
        if let v = version(b, e) { return (v.start, .version(v.wert)) }
        return wortMitZahl(b, e)
    }

    /// „(2)“ ist eine Kopie-Nummer; sonst muss in der Klammer genau eine Marke stehen: „(final)“, „[alt]“, „(v2)“, „(2024-03-01)“.
    private static func klammer(_ b: [UInt8], _ e: Int) -> Treffer? {
        let auf: UInt8 = b[e - 1] == 41 ? 40 : 91
        var o = e - 2
        while o >= 0, e - 1 - o <= 24, b[o] != auf {
            if b[o] == 41 || b[o] == 93 || b[o] == 40 || b[o] == 91 { return nil }
            o -= 1
        }
        guard o >= 0, b[o] == auf else { return nil }
        let innen = o + 1, innenEnde = ohneTrenner(b, e - 1)
        guard innenEnde > innen else { return nil }
        if innenEnde - innen <= 3, (innen..<innenEnde).allSatisfy({ istZiffer(b[$0]) }) { return (o, .kopie(wert(b, innen, innenEnde))) }
        guard let m = markeOhneKlammer(b, innenEnde), ohneTrenner(b, m.start) == innen else { return nil }
        return (o, m.art)
    }

    private enum Wort { case endfassung, kopie, aelter, neuer, korrigiert
        func marke(_ n: Int) -> Marke.Art {
            switch self {
            case .endfassung: return .endfassung(n)
            case .kopie: return .kopie(max(1, n))
            case .aelter: return .aelter
            case .neuer: return .neuer(n)
            case .korrigiert: return .korrigiert(n)
            }
        }
    }

    /// Wörter, die als Marke gelten. Umlaute in beiden Schreibweisen: „Ü“ bleibt beim Kleinschreiben der ASCII-Buchstaben groß.
    private static let woerter: [(muster: [UInt8], art: Wort)] = {
        let liste: [(String, Wort)] = [
            ("final", .endfassung), ("endgueltig", .endfassung), ("endg\u{FC}ltig", .endfassung), ("endg\u{DC}ltig", .endfassung),
            ("kopie", .kopie), ("copy", .kopie),
            ("alt", .aelter), ("old", .aelter), ("entwurf", .aelter), ("draft", .aelter),
            ("neu", .neuer), ("new", .neuer),
            ("korrektur", .korrigiert), ("korrigiert", .korrigiert), ("ueberarbeitet", .korrigiert),
            ("\u{FC}berarbeitet", .korrigiert), ("\u{DC}berarbeitet", .korrigiert),
        ]
        return liste.map { (muster: Array($0.0.utf8), art: $0.1) }
    }()

    private static func wort(_ b: [UInt8], _ e: Int) -> (start: Int, art: Wort)? {
        for w in woerter where endetMit(b, e, w.muster) && grenze(b, e - w.muster.count) { return (e - w.muster.count, w.art) }
        return nil
    }

    /// Wort mit ein- oder zweistelliger Zahl, getrennt oder direkt angehängt: „final 2“, „final_2“, „final2“, „Kopie 3“.
    private static func wortMitZahl(_ b: [UInt8], _ e: Int) -> Treffer? {
        var a = e
        while a > 0, e - a < 3, istZiffer(b[a - 1]) { a -= 1 }
        guard e - a <= 2 else { return nil }
        var q = a
        if q > 0, b[q - 1] == 32 || b[q - 1] == 95 || b[q - 1] == 45 { q -= 1 }
        guard let w = wort(b, q) else { return nil }
        return (w.start, w.art.marke(wert(b, a, e)))
    }

    private static let versionWort = Array("version".utf8)

    /// „v2“, „V02“, „v1.10“, „Version 3“. Die Zahl hat bis zu vier Ziffern, die Unterzahl bis zu drei.
    private static func version(_ b: [UInt8], _ e: Int) -> (start: Int, wert: Int)? {
        var a = e
        while a > 0, e - a < 5, istZiffer(b[a - 1]) { a -= 1 }
        var haupt = wert(b, a, e), unter = 0, p = a
        guard e - a >= 1, e - a <= 4 else { return nil }
        if a >= 2, b[a - 1] == 46, istZiffer(b[a - 2]) {
            var q = a - 1
            while q > 0, a - 1 - q < 5, istZiffer(b[q - 1]) { q -= 1 }
            guard a - 1 - q <= 4, e - a <= 3 else { return nil }
            haupt = wert(b, q, a - 1); unter = wert(b, a, e); p = q
        }
        let w = haupt * 1000 + unter
        if p >= 1, b[p - 1] == 118, grenze(b, p - 1) { return (p - 1, w) }
        var q = p
        while q > 0, p - q < 2, b[q - 1] == 32 || b[q - 1] == 95 || b[q - 1] == 45 || b[q - 1] == 46 { q -= 1 }
        if endetMit(b, q, versionWort), grenze(b, q - versionWort.count) { return (q - versionWort.count, w) }
        return nil
    }

    private static func tag(_ j: Int, _ m: Int, _ t: Int) -> Int? {
        guard (1990...2100).contains(j), (1...12).contains(m), t >= 1 else { return nil }
        let schalt = j % 4 == 0 && (j % 100 != 0 || j % 400 == 0)
        let lang = [31, schalt ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return t <= lang[m - 1] ? j * 10_000 + m * 100 + t : nil
    }

    private static let datumsWoerter = ["stand", "vom"].map { Array($0.utf8) }
    private static let uhrzeitWoerter = ["um", "at"].map { Array($0.utf8) }

    /// 20240301, 2024-03-01 (auch _ und .), 01.03.2024, 1.3.24 (Trenner . - _, überall derselbe); gültiges Datum zwischen 1990 und 2100.
    /// Ein davorstehendes „Stand“ oder „vom“ gehört zur Marke. Mit zweistelligem Jahr ist `09.05.10` auch eine Uhrzeit: nach „um“/„at“
    /// oder direkt nach einem vollen Datum („Bildschirmfoto 2024-03-01 um 09.05.10“, „Screenshot_2024-03-01-09-05-10“) ist es keine Marke
    /// (sonst gälten alle Bildschirmfotos eines Tages als Fassungen voneinander). shortcut: „Bericht 2024-03-01 15.04.24“ (zwei echte Daten
    /// hintereinander) wird so nicht erkannt; wer das braucht, setzt „Stand“ davor.
    private static func datum(_ b: [UInt8], _ e: Int) -> (start: Int, wert: Int)? {
        func ziffern(_ s: Int, _ t: Int) -> Bool { s >= 0 && (s..<t).allSatisfy { istZiffer(b[$0]) } }
        func trenner(_ i: Int) -> Bool { b[i] == 45 || b[i] == 95 || b[i] == 46 }
        func ohneZiffer(_ s: Int) -> Bool { s == 0 || !istZiffer(b[s - 1]) }
        var treffer: (start: Int, wert: Int)?
        if ziffern(e - 8, e), ohneZiffer(e - 8), grenze(b, e - 8), let d = tag(wert(b, e - 8, e - 4), wert(b, e - 4, e - 2), wert(b, e - 2, e)) {
            treffer = (e - 8, d)
        } else if e >= 10, ziffern(e - 10, e - 6), trenner(e - 6), b[e - 6] == b[e - 3], ziffern(e - 5, e - 3), ziffern(e - 2, e),
                  ohneZiffer(e - 10), grenze(b, e - 10), let d = tag(wert(b, e - 10, e - 6), wert(b, e - 5, e - 3), wert(b, e - 2, e)) {
            treffer = (e - 10, d)
        } else {
            suche: for jl in [4, 2] {
                let sj = e - jl - 1
                guard sj > 0, ziffern(sj + 1, e), trenner(sj) else { continue }
                for ml in [2, 1] {
                    let sm = sj - ml - 1
                    guard sm > 0, ziffern(sm + 1, sj), b[sm] == b[sj] else { continue }
                    for tl in [2, 1] {
                        let ts = sm - tl
                        guard ts >= 0, ziffern(ts, sm), ohneZiffer(ts), grenze(b, ts) else { continue }
                        if jl == 2 {
                            let davor = ohneTrenner(b, ts)
                            if uhrzeitWoerter.contains(where: { endetMit(b, davor, $0) && grenze(b, davor - $0.count) }) || (davor > 0 && datum(b, davor) != nil) { continue }
                        }
                        if let d = tag(jl == 4 ? wert(b, sj + 1, e) : 2000 + wert(b, sj + 1, e), wert(b, sm + 1, sj), wert(b, ts, sm)) {
                            treffer = (ts, d)
                            break suche
                        }
                    }
                }
            }
        }
        guard var t = treffer else { return nil }
        let davor = ohneTrenner(b, t.start)
        if davor < t.start, let w = datumsWoerter.first(where: { endetMit(b, davor, $0) && grenze(b, davor - $0.count) }) { t.start = davor - w.count }
        return t
    }
}
