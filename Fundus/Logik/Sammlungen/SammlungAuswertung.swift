import Foundation

/// Alles, was eine Abfrage über eine Karte wissen muss – unabhängig davon, woher es kommt (Datenbank, Leinwand, Test).
/// Zeitangaben in Sekunden seit 1970; 0 = nicht erfasst. `erstellt` = Hinzufügen zu FUNDUS, `dateiGeaendert` = Änderungsdatum der
/// Datei, wie es beim Hinzufügen gelesen wurde (die App schreibt es sonst nie neu; Weblinks, Mappen-Verweise, Duplikate und per
/// Undo wiederhergestellte Karten haben 0).
struct SammlungKarte: Identifiable, Equatable, Sendable {
    var id: Int
    var boardID: Int
    var leinwand: String = ""          // Name der Leinwand (nur Anzeige, nie Teil einer Bedingung)
    var pfad: String = ""
    var name: String
    var endung: String = ""
    var kategorie: String              // `Kategorie.rawValue` (Rohwert, wie gespeichert)
    var groesse: Int = 0
    var tags: String = ""
    var kommentar: String = ""
    var hatLesezeichen: Bool = false
    var farbe: Int = 0
    var farbhex: String? = nil
    var defekt: Bool = false
    var mappeID: Int? = nil
    var bereichIDs: [Int] = []         // Bereiche, in denen die Kartenmitte liegt (`Sammlungen.bereichIDs`)
    var erstellt: Double = 0
    var dateiGeaendert: Double = 0

    var geaendertAm: Date? { dateiGeaendert > 0 ? Date(timeIntervalSince1970: dateiGeaendert) : nil }
    var hinzugefuegtAm: Date? { erstellt > 0 ? Date(timeIntervalSince1970: erstellt) : nil }

    /// Aus einer Karte der Leinwand. Die Daten, die `Eintrag` nicht trägt (Leinwand, Zeiten), reicht der Aufrufer nach
    /// (Zeiten per `Ablage.sammlungZeiten(board:)`); Bereiche aus `Sammlungen.bereichIDs`.
    init(_ e: Eintrag, boardID: Int, erstellt: Double = 0, dateiGeaendert: Double = 0, bereichIDs: [Int] = []) {
        id = e.id; self.boardID = boardID; pfad = e.pfad; name = e.name; endung = e.endung; kategorie = e.kategorie.rawValue
        groesse = e.groesse; tags = e.tags; kommentar = e.kommentar; hatLesezeichen = !(e.lesezeichen ?? "").isEmpty
        farbe = e.farbe; farbhex = e.farbhex; defekt = e.defekt; mappeID = e.ordnerID
        self.bereichIDs = bereichIDs; self.erstellt = erstellt; self.dateiGeaendert = dateiGeaendert
    }

    init(id: Int, boardID: Int, leinwand: String = "", pfad: String = "", name: String, endung: String = "", kategorie: String,
         groesse: Int = 0, tags: String = "", kommentar: String = "", hatLesezeichen: Bool = false, farbe: Int = 0,
         farbhex: String? = nil, defekt: Bool = false, mappeID: Int? = nil, bereichIDs: [Int] = [],
         erstellt: Double = 0, dateiGeaendert: Double = 0) {
        self.id = id; self.boardID = boardID; self.leinwand = leinwand; self.pfad = pfad; self.name = name; self.endung = endung
        self.kategorie = kategorie; self.groesse = groesse; self.tags = tags; self.kommentar = kommentar
        self.hatLesezeichen = hatLesezeichen; self.farbe = farbe; self.farbhex = farbhex; self.defekt = defekt
        self.mappeID = mappeID; self.bereichIDs = bereichIDs; self.erstellt = erstellt; self.dateiGeaendert = dateiGeaendert
    }
}

/// Wie eine Liste von Karten sortiert wird (SQL und Swift gleich; Gleichstand immer nach `id`).
enum SammlungSortierung: Equatable, Sendable {
    case id
    case hinzugefuegtNeuZuerst           // `erstellt` absteigend, Unbekanntes zuletzt
    case geaendertNeuZuerst              // `dateiGeaendert` absteigend, Unbekanntes zuletzt
    case aeltesteAktivitaetZuerst        // jüngeres von beiden aufsteigend, Unbekanntes zuletzt

    func sortiere(_ karten: [SammlungKarte]) -> [SammlungKarte] {
        func aktiv(_ k: SammlungKarte) -> Double { max(k.dateiGeaendert, k.erstellt) }
        switch self {
        case .id: return karten.sorted { $0.id < $1.id }
        case .hinzugefuegtNeuZuerst: return karten.sorted { ($0.erstellt, $1.id) > ($1.erstellt, $0.id) }
        case .geaendertNeuZuerst: return karten.sorted { ($0.dateiGeaendert, $1.id) > ($1.dateiGeaendert, $0.id) }
        case .aeltesteAktivitaetZuerst:
            return karten.sorted {
                let a = aktiv($0), b = aktiv($1)
                if (a <= 0) != (b <= 0) { return b <= 0 }
                return a != b ? a < b : $0.id < $1.id
            }
        }
    }
}

/// Gemeinsame Bausteine von SQL- und Swift-Auswertung. Jede Textfunktion hier gibt es genau einmal: Die SQL-Funktionen
/// `fundus_falte` und `fundus_tags` (Ablage+Sammlungen.swift) rufen sie auf, damit beide Wege dasselbe meinen.
enum Sammlungen {
    // MARK: Text

    /// Vergleichsform: Unicode-Normalform C, dann Kleinschreibung (SQLite kennt `lower()` nur für ASCII; macOS-Dateinamen
    /// können zerlegt (NFD) gespeichert sein, eine getippte Eingabe ist meist zusammengesetzt (NFC)).
    static func falte(_ s: String) -> String {
        var s = s
        if let r = s.withUTF8({ falteASCII($0) }) { return String(decoding: r, as: UTF8.self) }
        return s.precomposedStringWithCanonicalMapping.lowercased().precomposedStringWithCanonicalMapping
    }

    /// Schneller Weg für reines ASCII (die meisten Namen); nil = enthält anderes, dann gilt der volle Weg in `falte`.
    static func falteASCII(_ b: UnsafeBufferPointer<UInt8>) -> [UInt8]? {
        var aus = [UInt8]()
        aus.reserveCapacity(b.count)
        for c in b {
            if c >= 0x80 { return nil }
            aus.append(c >= 65 && c <= 90 ? c + 32 : c)
        }
        return aus
    }

    /// Wörtliche Suche (Bytes von UTF-8, wie `instr` in SQLite). Beide Texte sollten schon gefaltet sein. Leere Nadel = wahr.
    static func enthaelt(_ heu: String, _ nadel: String) -> Bool {
        if nadel.isEmpty { return true }
        var h = heu, n = nadel
        return h.withUTF8 { hb in
            n.withUTF8 { nb in
                guard nb.count <= hb.count else { return false }
                var i = 0
                while i <= hb.count - nb.count {
                    if hb[i] == nb[0] {
                        var j = 1
                        while j < nb.count && hb[i + j] == nb[j] { j += 1 }
                        if j == nb.count { return true }
                    }
                    i += 1
                }
                return false
            }
        }
    }

    /// Schlagwörter als durchsuchbare Kette „ a b c “ (gefaltet, Trenner wie `Eintrag.zerlegeTags`: Leerzeichen , Zeilenumbruch
    /// Tabulator #); leer = keine Schlagwörter. Ein Schlagwort wird gefunden, indem man „ wort “ in der Kette sucht.
    static func tagKette(_ roh: String) -> String {
        var s = roh
        if let r = s.withUTF8({ tagKetteASCII($0) }) { return String(decoding: r, as: UTF8.self) }
        let teile = Eintrag.zerlegeTags(roh).map(falte)
        return teile.isEmpty ? "" : " " + teile.joined(separator: " ") + " "
    }

    static func tagKetteASCII(_ b: UnsafeBufferPointer<UInt8>) -> [UInt8]? {
        var aus = [UInt8]()
        var imWort = false
        for c in b {
            if c >= 0x80 { return nil }
            switch c {
            case 0x20, 0x2C, 0x0A, 0x09, 0x23: imWort = false
            default:
                if !imWort { aus.append(0x20); imWort = true }
                aus.append(c >= 65 && c <= 90 ? c + 32 : c)
            }
        }
        if !aus.isEmpty { aus.append(0x20) }
        return aus
    }

    /// Suchform des Schlagworts einer `tag`-Bedingung: erstes Wort der Eingabe, gefaltet, mit Leerzeichen drumherum; nil = leer.
    static func tagNadel(_ roh: String) -> String? {
        Eintrag.zerlegeTags(roh).first.map { " " + falte($0) + " " }
    }

    /// „Kommentar vorhanden“: mindestens ein Zeichen außer Leerzeichen, Tabulator, Zeilenumbruch, Wagenrücklauf.
    static func hatText(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0 != " " && $0 != "\t" && $0 != "\n" && $0 != "\r" }
    }

    /// Nur ASCII-Buchstaben klein (genau wie `lower()` in SQLite).
    static func asciiKlein(_ s: String) -> String {
        String(decoding: s.utf8.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 }, as: UTF8.self)
    }

    /// Vergleichsform eines Hex-Farbwerts: ohne „#“, ASCII klein. Leer = keine eigene Farbe.
    static func hexSchluessel(_ s: String) -> String { asciiKlein(s.replacingOccurrences(of: "#", with: "")) }

    /// Vergleichsform einer Endung auf der Bedingungsseite: ohne Punkt und Leerraum am Anfang, gefaltet.
    static func endungsSchluessel(_ s: String) -> String {
        var t = Substring(s.trimmingCharacters(in: .whitespacesAndNewlines))
        while t.first == "." { t.removeFirst() }
        return falte(String(t))
    }

    // MARK: Zeit

    /// Grenze (Sekunden seit 1970) für „innerhalb/vor `tage` Tagen“; 24-Stunden-Tage, negative Tage zählen als 0.
    static func schwelle(jetzt: Date, tage: Int) -> Double {
        jetzt.timeIntervalSince1970 - Double(max(0, tage)) * 86_400
    }

    // MARK: Bereich

    /// Bereiche (Rahmen), in denen die Mitte einer Karte liegt – Rand eingeschlossen. Die Bereiche müssen zur selben Leinwand gehören.
    static func bereichIDs(x: Double, y: Double, breite: Double, hoehe: Double, in rahmen: [Rahmen]) -> [Int] {
        let mx = x + breite / 2, my = y + hoehe / 2
        return rahmen.filter { mx >= $0.x && mx <= $0.x + $0.breite && my >= $0.y && my <= $0.y + $0.hoehe }.map { $0.id }.sorted()
    }
}

/// Wertet eine Abfrage in Swift aus (für Filter auf der Leinwand und als Gegenprobe zu `SammlungSQL`). Einmal je Abfrage und
/// „jetzt“ vorbereiten, dann beliebig viele Karten prüfen.
struct SammlungPruefer {
    private let teste: (SammlungKarte) -> Bool

    init(_ abfrage: SammlungAbfrage, jetzt: Date) {
        let tests = abfrage.bedingungen.map { SammlungPruefer.baue($0, jetzt: jetzt) }
        switch abfrage.kombinator {
        case .alle: teste = { k in tests.allSatisfy { $0(k) } }
        case .eine: teste = { k in tests.contains { $0(k) } }
        }
    }

    func passt(_ k: SammlungKarte) -> Bool { teste(k) }

    private static func baue(_ b: SammlungBedingung, jetzt: Date) -> (SammlungKarte) -> Bool {
        let t: (SammlungKarte) -> Bool
        switch b.art {
        case .kategorie(let werte):
            let menge = Set(werte)
            t = { menge.contains($0.kategorie) }
        case .endung(let werte):
            let menge = Set(werte.map(Sammlungen.endungsSchluessel))
            t = { menge.contains(Sammlungen.falte($0.endung)) }
        case .name(let text):
            let nadel = Sammlungen.falte(text)
            t = { Sammlungen.enthaelt(Sammlungen.falte($0.name), nadel) }
        case .tag(let text):
            if let nadel = Sammlungen.tagNadel(text) { t = { Sammlungen.enthaelt(Sammlungen.tagKette($0.tags), nadel) } }
            else { t = { _ in false } }
        case .tagsVorhanden:
            t = { !Sammlungen.tagKette($0.tags).isEmpty }
        case .kommentarVorhanden:
            t = { Sammlungen.hatText($0.kommentar) }
        case .lesezeichenVorhanden:
            t = { $0.hatLesezeichen }
        case .farbe(let f):
            switch f {
            case .irgendeine: t = { !($0.farbhex ?? "").isEmpty || $0.farbe != 0 }
            case .palette(let i): t = { $0.farbe == i }
            case .hex(let h):
                let w = Sammlungen.hexSchluessel(h)
                if w.isEmpty { t = { _ in false } } else { t = { Sammlungen.hexSchluessel($0.farbhex ?? "") == w } }
            }
        case .defekt:
            t = { $0.defekt }
        case .geaendert(let z): t = zeitTest(z, jetzt: jetzt) { $0.dateiGeaendert }
        case .hinzugefuegt(let z): t = zeitTest(z, jetzt: jetzt) { $0.erstellt }
        case .aktivitaet(let z): t = zeitTest(z, jetzt: jetzt) { max($0.dateiGeaendert, $0.erstellt) }
        case .leinwand(let i):
            t = { $0.boardID == i }
        case .mappe(let i):
            if let id = i { t = { $0.mappeID == id } } else { t = { $0.mappeID != nil } }
        case .bereich(let i):
            if let id = i { t = { $0.bereichIDs.contains(id) } } else { t = { !$0.bereichIDs.isEmpty } }
        case .unbekannt:
            return { _ in false }       // nie negiert: Was wir nicht verstehen, trifft nie
        }
        return b.nicht ? { !t($0) } : t
    }

    private static func zeitTest(_ z: SammlungBedingung.Zeit, jetzt: Date, _ wert: @escaping (SammlungKarte) -> Double) -> (SammlungKarte) -> Bool {
        switch z {
        case .innerhalb(let tage):
            let grenze = Sammlungen.schwelle(jetzt: jetzt, tage: tage)
            return { let v = wert($0); return v > 0 && v >= grenze }
        case .vor(let tage):
            let grenze = Sammlungen.schwelle(jetzt: jetzt, tage: tage)
            return { let v = wert($0); return v > 0 && v < grenze }
        case .unbekannt:
            return { wert($0) <= 0 }
        }
    }
}

extension SammlungAbfrage {
    /// Trifft die Karte? (Für viele Karten `filtere` nehmen: bereitet die Abfrage nur einmal vor.)
    func passt(_ karte: SammlungKarte, jetzt: Date = Date()) -> Bool { SammlungPruefer(self, jetzt: jetzt).passt(karte) }

    func filtere(_ karten: [SammlungKarte], jetzt: Date = Date()) -> [SammlungKarte] {
        let p = SammlungPruefer(self, jetzt: jetzt)
        return karten.filter { p.passt($0) }
    }

    /// Filtert die Karten EINER Leinwand (z. B. `AppModell.eintraege`). `zeiten` = `Ablage.sammlungZeiten(board:)` (ohne sie gelten
    /// Zeitbedingungen als „unbekannt“), `rahmen` = die Bereiche dieser Leinwand (ohne sie liegt keine Karte in einem Bereich).
    func filtere(_ eintraege: [Eintrag], boardID: Int, zeiten: [Int: SammlungZeiten] = [:], rahmen: [Rahmen] = [], jetzt: Date = Date()) -> [Eintrag] {
        let p = SammlungPruefer(self, jetzt: jetzt)
        return eintraege.filter { e in
            let z = zeiten[e.id]
            return p.passt(SammlungKarte(e, boardID: boardID, erstellt: z?.erstellt ?? 0, dateiGeaendert: z?.dateiGeaendert ?? 0,
                                         bereichIDs: Sammlungen.bereichIDs(x: e.x, y: e.y, breite: e.breite, hoehe: e.hoehe, in: rahmen)))
        }
    }
}
