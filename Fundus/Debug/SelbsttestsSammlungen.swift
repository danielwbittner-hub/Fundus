#if DEBUG
import Foundation

// MARK: Testdaten (auch für SelbsttestsAktivitaet.swift)

/// Zufallsquelle mit festem Startwert (SplitMix64): Ein Fehler lässt sich mit Startwert und Abfrage genau wiederholen.
struct SammlungTestZufall {
    private var zustand: UInt64
    init(_ startwert: UInt64) { zustand = startwert }
    mutating func zahl() -> UInt64 {
        zustand &+= 0x9E37_79B9_7F4A_7C15
        var z = zustand
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func bis(_ n: Int) -> Int { Int(zahl() % UInt64(n)) }
    mutating func ja(_ prozent: Int) -> Bool { bis(100) < prozent }
    mutating func wahl<T>(_ liste: [T]) -> T { liste[bis(liste.count)] }
}

/// Eine Karte mit allen Spalten, die die Auswertung liest – Werte frei wählbar, auch solche, die die App selbst nie schreiben würde.
struct SammlungTestKarte {
    var board = 1
    var pfad = "", name = "", endung = "", kategorie = "pdf"
    var groesse = 0
    var tags = "", kommentar = ""
    var lesezeichen: String?
    var farbe = 0
    var farbhex: String?
    var zustand = "ok"
    var ordner: Int?
    var x = 0.0, y = 0.0, breite = 190.0, hoehe = 210.0
    var erstellt = 0.0, geaendert = 0.0
}

enum SammlungTestdaten {
    static let jetzt = Date(timeIntervalSince1970: 1_800_000_000)
    static let tag = 86_400.0

    /// Rohe Einfügung in einer Transaktion (eigene Verbindung, die Ablage bleibt unberührt); gibt die vergebenen IDs zurück.
    static func fuegeEin(_ db: Datenbank, _ karten: [SammlungTestKarte]) -> [Int] {
        var ids: [Int] = []
        db.inTransaktion {
            for k in karten {
                db.schreibe("""
                    INSERT INTO eintrag(board_id,pfad,name,endung,kategorie,groesse,datei_geaendert,erstellt,x,y,breite,hoehe,
                                        zustand,ordner_id,kommentar,tags,lesezeichen,farbe,farbhex)
                    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                """, [.ganz(k.board), .text(k.pfad), .text(k.name), .text(k.endung), .text(k.kategorie), .ganz(k.groesse),
                      .komma(k.geaendert), .komma(k.erstellt), .komma(k.x), .komma(k.y), .komma(k.breite), .komma(k.hoehe),
                      .text(k.zustand), k.ordner.map { .ganz($0) } ?? .leer, .text(k.kommentar), .text(k.tags),
                      k.lesezeichen.map { .text($0) } ?? .leer, .ganz(k.farbe), k.farbhex.map { .text($0) } ?? .leer])
                ids.append(db.letzteID)
            }
        }
        return ids
    }

    /// Die Karte so, wie die Auswertung sie nach dem Laden sehen muss (unabhängig vom Lader aus den Eingabewerten gerechnet).
    static func erwartet(_ id: Int, _ k: SammlungTestKarte, leinwand: String, rahmen: [Rahmen]) -> SammlungKarte {
        SammlungKarte(id: id, boardID: k.board, leinwand: leinwand, pfad: k.pfad, name: k.name, endung: k.endung, kategorie: k.kategorie,
                      groesse: k.groesse, tags: k.tags, kommentar: k.kommentar, hatLesezeichen: !(k.lesezeichen ?? "").isEmpty, farbe: k.farbe,
                      farbhex: (k.farbhex ?? "").isEmpty ? nil : k.farbhex, defekt: k.zustand == "defekt", mappeID: k.ordner,
                      bereichIDs: Sammlungen.bereichIDs(x: k.x, y: k.y, breite: k.breite, hoehe: k.hoehe, in: rahmen),
                      erstellt: k.erstellt, dateiGeaendert: k.geaendert)
    }

    /// Zwölf Karten mit bekannten Zeiten und Zuständen für die Vorlagen und Aktivitätsabfragen. Die Nummern (1…12) stehen in den Erwartungen der Tests.
    static var vorlagenKarten: [SammlungTestKarte] {
        func k(_ name: String, _ kategorie: String, _ endung: String, erstellt: Double, geaendert: Double = 0, tags: String = "",
               zustand: String = "ok", ordner: Int? = nil) -> SammlungTestKarte {
            var c = SammlungTestKarte()
            c.name = name; c.kategorie = kategorie; c.endung = endung; c.pfad = "/t/" + name
            c.erstellt = erstellt; c.geaendert = geaendert; c.tags = tags; c.zustand = zustand; c.ordner = ordner
            return c
        }
        let j = jetzt.timeIntervalSince1970
        return [
            k("Web A", "weblink", "", erstellt: j - 2 * tag),                                           // 1
            k("Foto.jpg", "bild", "jpg", erstellt: j - 31 * tag, geaendert: j - 400 * tag, tags: "urlaub", ordner: 3),   // 2
            k("Alt.pdf", "pdf", "pdf", erstellt: j - 500 * tag, geaendert: j - 600 * tag),              // 3
            k("Defekt.pdf", "pdf", "pdf", erstellt: j - 10 * tag, geaendert: j - 20 * tag, tags: "x", zustand: "defekt"),  // 4
            k("Grenze365.pdf", "pdf", "pdf", erstellt: j - 365 * tag),                                  // 5: genau 365 Tage
            k("Grenze365plus.pdf", "pdf", "pdf", erstellt: j - 365 * tag - 1, tags: "t"),               // 6: eine Sekunde mehr
            k("Grenze30.pdf", "pdf", "pdf", erstellt: j - 30 * tag, tags: "t"),                         // 7: genau 30 Tage
            k("Grenze30plus.pdf", "pdf", "pdf", erstellt: j - 30 * tag - 1, tags: "t"),                 // 8
            k("Unbekannt.pdf", "pdf", "pdf", erstellt: 0),                                              // 9: keine Zeiten bekannt
            k("Neu.png", "bild", "png", erstellt: j, geaendert: j - 1000 * tag, tags: "a"),             // 10
            k("Mischung.pdf", "pdf", "pdf", erstellt: j - 400 * tag, geaendert: j - 10 * tag),          // 11
            k("Zukunft.pdf", "pdf", "pdf", erstellt: j + 5 * tag),                                      // 12
        ]
    }
}

// MARK: Zufallsdaten für die Kreuzprobe SQL = Swift

private enum SammlungZufallsdaten {
    static let namen = ["Plakat_A3", "plakat_a3", "PLAKAT%", "Über_uns", "Ueber_uns", "Äpfel", "äpfel", "ÄPFEL", "A\u{308}pfel", "u\u{308}ber",
                        "Straße", "STRASSE", "Maß", "İstanbul", "O'Brien", "Foto 1", "Foto_1", "Foto%1", "Bericht", "Bericht Final", "x",
                        "日本語", "🙂 Emoji", "Kürbis", "Ku\u{308}rbis", "ǅ", "ﬁne", "100 %", "a'b"]
    static let kategorien: [(String, [String])] = [
        ("pdf", ["pdf", "PDF"]), ("bild", ["jpg", "JPG", "png", "jpeg"]), ("vektor", ["ai", "eps"]), ("indesign", ["indd"]), ("idml", ["idml"]),
        ("text", ["txt", "md"]), ("office", ["docx", "xlsx"]), ("sonstiges", ["xyz", ""]), ("ordnerExtern", [""]), ("weblink", [""]),
        ("zukunft", ["Äx", "a\u{308}x"]),
    ]
    static let tags = ["", "", "kunde", "Kunde", "KUNDE neu", "neu", "neuheit", "  ,#", "#kunde #neu", "a,b,c", "kunde,Kunde", "Äpfel", "A\u{308}pfel",
                       "tab\tsep", "zeile\numbruch", "x_y", "100%", "it's", "ß", "SS", "\u{A0}nbsp", "a#b", " ", "kunde\r"]
    static let kommentare = ["", "", "  ", "\t\n", " \r\n ", "x", " x ", "Notiz", "\u{A0}", "\u{2003}", "o'k", "50%"]
    static let hexe: [String?] = [nil, nil, "", "#FFDD00", "ffdd00", "FFDD00", "#ffdd00", "#", "00FF00", "#00ff00"]
    static let kategorieWerte = ["pdf", "bild", "weblink", "indesign", "ordnerExtern", "zukunft", "PDF", ""]
    static let endungWerte = ["pdf", ".pdf", "PDF", " pdf ", "jpg", "JPG", "indd", "", "docx", "xyz", "Äx", "a\u{308}x", "ÄX"]
    static let nameWerte = ["plakat", "PLAKAT", "_", "%", "a3", "ä", "Ä", "a\u{308}", "A\u{308}", "über", "ueber", "u\u{308}ber", "straße", "STRASSE",
                            "ß", "SS", "i\u{307}", "İ", "'", "o'b", "foto 1", "foto_1", "foto%", "", " ", "日本", "🙂", "emoji", "xyz-nicht-da",
                            "kürb", "ku\u{308}rb", "ﬁ", "fi", "100 %"]
    static let tagWerte = ["kunde", "KUNDE", "neu", "neuheit", "Neu", "Äpfel", "A\u{308}pfel", "äpfel", "ß", "ss", "nichtda", "", "  ", "x_y", "100%",
                           "it's", "a", "#kunde", "kunde,neu", "tab", "\u{A0}nbsp", "nbsp"]
    static let hexWerte = ["FFDD00", "#ffdd00", "#FFDD00", "ffdd00", "00FF00", "#", "", "abc"]
    static let tage = [0, 1, 7, 30, 365, 1000]

    static func zeit(_ z: inout SammlungTestZufall) -> SammlungBedingung.Zeit {
        switch z.bis(3) {
        case 0: return .innerhalb(tage: z.wahl(tage))
        case 1: return .vor(tage: z.wahl(tage))
        default: return .unbekannt
        }
    }

    static func art(_ z: inout SammlungTestZufall, boards: [Int], rahmen: [Int]) -> SammlungBedingung.Art {
        switch z.bis(19) {
        case 0: return .kategorie((0...z.bis(3)).map { _ in z.wahl(kategorieWerte) })
        case 1: return .endung((0...z.bis(3)).map { _ in z.wahl(endungWerte) })
        case 2: return .name(z.wahl(nameWerte))
        case 3: return .tag(z.wahl(tagWerte))
        case 4: return .tagsVorhanden
        case 5: return .kommentarVorhanden
        case 6: return .lesezeichenVorhanden
        case 7: return .farbe(.irgendeine)
        case 8: return .farbe(.palette(z.bis(6)))
        case 9: return .farbe(.hex(z.wahl(hexWerte)))
        case 10: return .defekt
        case 11: return .geaendert(zeit(&z))
        case 12: return .hinzugefuegt(zeit(&z))
        case 13: return .aktivitaet(zeit(&z))
        case 14: return .leinwand(z.wahl(boards + [99]))
        case 15: return .mappe(z.ja(30) ? nil : z.bis(6))
        case 16: return .bereich(z.ja(30) ? nil : z.wahl(rahmen + [999]))
        case 17: return .unbekannt(.objekt(["art": .text("zukunft")]))
        default: return .name(z.wahl(nameWerte))
        }
    }

    static func abfrage(_ z: inout SammlungTestZufall, boards: [Int], rahmen: [Int]) -> SammlungAbfrage {
        let n = z.bis(5)                         // 0 … 4 Bedingungen, auch gar keine
        return SammlungAbfrage(z.ja(50) ? .alle : .eine,
                               (0..<n).map { _ in SammlungBedingung(art(&z, boards: boards, rahmen: rahmen), nicht: z.ja(30)) })
    }

    static func karte(_ z: inout SammlungTestZufall, nr: Int, boards: [Int]) -> SammlungTestKarte {
        var k = SammlungTestKarte()
        k.board = z.wahl(boards)
        let (kategorie, endungen) = z.wahl(kategorien)
        k.kategorie = kategorie
        k.endung = z.wahl(endungen)
        let basis = z.wahl(namen)
        k.name = kategorie == "weblink" ? "Seite " + basis : basis + (k.endung.isEmpty ? "" : "." + k.endung)
        k.pfad = z.ja(10) ? "/gleich/\(z.bis(5))" : (kategorie == "weblink" ? "https://beispiel.invalid/\(nr)" : "/pfad/\(nr)/" + k.name)
        k.groesse = z.bis(5_000_000)
        k.tags = z.wahl(tags)
        k.kommentar = z.wahl(kommentare)
        k.lesezeichen = z.wahl([nil, nil, "", "YWJj"])
        k.farbe = z.ja(70) ? 0 : z.bis(6)
        k.farbhex = z.wahl(hexe)
        k.zustand = z.ja(15) ? "defekt" : (z.ja(5) ? "zukunft" : "ok")
        k.ordner = z.ja(40) ? z.bis(6) : nil                       // 1…5, auch nicht vorhandene; 0 ist eine gültige „Mappe“
        k.x = z.wahl([0, 50, 190, 200, 250, 950, 1000, 1250, -300, -100, 500, 700, 123.5] as [Double])
        k.y = z.wahl([0, 50, 190, 200, 250, 350, 450, 500, -300, -100, 300, 600, 77.25] as [Double])
        k.breite = z.wahl([100, 190, 200, 0, 1, 50, 300] as [Double])
        k.hoehe = z.wahl([100, 210, 200, 0, 300, 1] as [Double])
        let j = SammlungTestdaten.jetzt.timeIntervalSince1970
        func zeit() -> Double {
            switch z.bis(10) {
            case 0, 1, 2: return 0
            case 3, 4, 5, 6: return j - Double(z.wahl(SammlungZufallsdaten.tage)) * SammlungTestdaten.tag + z.wahl([-1, 0, 0.5, 1])   // auf und um die Grenzen
            default: return j - Double(z.bis(800 * 86_400)) + (z.ja(10) ? 900 * SammlungTestdaten.tag : 0)      // auch einige in der Zukunft
            }
        }
        k.erstellt = zeit()
        k.geaendert = zeit()
        return k
    }
}

// MARK: Selbsttests

extension Selbsttests {
    static func gruppeSammlungen() {
        sammlungenModell()
        sammlungenText()
        sammlungenKreuzprobe()
        sammlungenAblage()
        sammlungenNeueIDs()
        sammlungenVieleBedingungen()
        sammlungenVorlagen()
        sammlungenBibliothek()
        sammlungenLeistung()
    }

    // MARK: Abfragemodell

    private static func sammlungenModell() {
        registriere("Sammlungen/Modell: JSON-Round-Trip aller Bedingungen, tolerant gegen fremde und fehlende Felder, Unbekanntes bleibt erhalten") {
            var fehler: [String] = []
            let alle: [SammlungBedingung] = [
                .init(.kategorie(["pdf", "bild"])), .init(.kategorie([])), .init(.endung(["indd", "idml"]), nicht: true), .init(.name("Plakat_%'\"\\")),
                .init(.tag("kunde")), .init(.tagsVorhanden, nicht: true), .init(.kommentarVorhanden), .init(.lesezeichenVorhanden),
                .init(.farbe(.irgendeine)), .init(.farbe(.palette(0))), .init(.farbe(.palette(1))), .init(.farbe(.hex("FFDD00"))), .init(.defekt),
                .init(.geaendert(.innerhalb(tage: 7))), .init(.hinzugefuegt(.vor(tage: 0))), .init(.aktivitaet(.unbekannt), nicht: true),
                .init(.leinwand(0)), .init(.leinwand(1)), .init(.mappe(nil)), .init(.mappe(1), nicht: true), .init(.mappe(0)), .init(.bereich(nil)),
                .init(.bereich(3)), .init(.unbekannt(.objekt(["art": .text("zukunft"), "zahl": .zahl(1), "liste": .liste([.null, .bool(true), .text("x")])]))),
            ]
            for k in [SammlungAbfrage.Kombinator.alle, .eine] {
                let q = SammlungAbfrage(k, alle)
                guard let z = SammlungAbfrage.aus(json: q.json) else { fehler.append("\(k): Abfrage nicht lesbar"); continue }
                if z != q { fehler.append("\(k): Round-Trip verändert die Abfrage") }
                if z.json != q.json { fehler.append("\(k): zweiter Round-Trip verändert den Text") }
            }
            func lies(_ s: String) -> SammlungAbfrage? { SammlungAbfrage.aus(json: s) }
            // Fremde Felder auf beiden Ebenen werden ignoriert.
            let fremd = lies(#"{"version":1,"kombinator":"eine","zukunft":{"a":[1,2]},"bedingungen":[{"art":"tag","text":"x","nicht":true,"extra":42}]}"#)
            if fremd != SammlungAbfrage(.eine, [.init(.tag("x"), nicht: true)]) { fehler.append("fremde Felder: \(String(describing: fremd))") }
            // Fehlende Felder bekommen Standardwerte.
            if lies(#"{"bedingungen":[{"art":"defekt"}]}"#) != SammlungAbfrage(.alle, [.init(.defekt)]) { fehler.append("fehlende Felder") }
            if lies("{}") != SammlungAbfrage() { fehler.append("leeres Objekt") }
            // Eine Bedingung einer neueren Version bleibt erhalten, trifft nie (auch nicht negiert) und die Version bleibt.
            let neu = #"{"version":2,"kombinator":"alle","bedingungen":[{"art":"farbtemperatur","wert":5},{"art":"defekt"},{"art":"zukunft","nicht":true}]}"#
            if let q = lies(neu) {
                if q.version != 2 || q.bedingungen.count != 3 { fehler.append("Zukunftsabfrage: Version \(q.version), \(q.bedingungen.count) Bedingungen") }
                if !q.json.contains("farbtemperatur") || !q.json.contains("zukunft") || !q.json.contains(#""version":2"#) { fehler.append("Zukunftsabfrage verliert Angaben: \(q.json)") }
                if lies(q.json) != q { fehler.append("Zukunftsabfrage nicht stabil") }
                let karte = SammlungKarte(id: 1, boardID: 1, name: "a", kategorie: "pdf", defekt: true)
                if q.passt(karte) { fehler.append("„alle“ mit unbekannter Bedingung trifft") }
                var eine = q; eine.kombinator = .eine
                if !eine.passt(karte) { fehler.append("„eine“ mit defekt trifft nicht") }
                if SammlungAbfrage(.alle, [.init(.unbekannt(.text("x")), nicht: true)]).passt(karte) { fehler.append("negierte unbekannte Bedingung trifft") }
            } else { fehler.append("Zukunftsabfrage nicht lesbar") }
            // Bekannte Art mit falscher Angabe = unbekannt, nicht „trifft alles“.
            for roh in [#"{"art":"tag"}"#, #"{"art":"mappe","zahl":"x"}"#, #"{"art":"kategorie","werte":[1,2]}"#, #"{"art":"geaendert","modus":"innerhalb"}"#,
                        #"{"art":"defekt","nicht":"ja"}"#, #"{"art":"leinwand","zahl":1e30}"#, #"{"art":"farbe","modus":"hex"}"#, #"[1]"#, #""x""#, "null", "5"] {
                guard let q = lies(#"{"bedingungen":[\#(roh)]}"#), case .unbekannt? = q.bedingungen.first?.art else { fehler.append("nicht als unbekannt gelesen: \(roh)"); continue }
                if lies(q.json) != q { fehler.append("unbekannte Bedingung nicht stabil: \(roh)") }
            }
            // Unlesbarer Kopf oder kein Objekt = nil (der Lader ersetzt das durch „trifft nie“).
            for roh in ["", "kaputt", "[]", "5", "null", #"{"kombinator":5}"#, #"{"kombinator":"xor"}"#, #"{"bedingungen":{}}"#, #"{"version":"1"}"#] where lies(roh) != nil {
                fehler.append("unlesbarer Text gelesen: \(roh)")
            }
            if SammlungAbfrage.trifftNie.passt(SammlungKarte(id: 1, boardID: 1, name: "a", kategorie: "pdf")) { fehler.append("trifftNie trifft") }
            // Zahlen 0 und 1 bleiben Zahlen (kein Wahrheitswert).
            if lies(SammlungAbfrage(.alle, [.init(.leinwand(1)), .init(.mappe(0))]).json) != SammlungAbfrage(.alle, [.init(.leinwand(1)), .init(.mappe(0))]) { fehler.append("0/1 als Wahrheitswert gelesen") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Text-Faltung

    private static func sammlungenText() {
        registriere("Sammlungen/Text: SQL-Funktionen fundus_falte/fundus_tags = Swift (Umlaute, NFC/NFD, ASCII-Schnellweg, Trenner, NULL)") {
            guard let db = try? Datenbank(pfad: ":memory:") else { return "Speicher-Datenbank nicht geöffnet" }
            Sammlungen.registriereFunktionen(db: db)
            Sammlungen.registriereFunktionen(db: db)      // zweites Mal schadet nicht
            var fehler: [String] = []
            let korpus = ["", " ", "abc", "ABC", "Äpfel", "A\u{308}pfel", "ÄPFEL", "straße", "STRASSE", "İstanbul", "ǅ", "ﬁne", "Ω", "ω", "日本語", "🙂", "Z\u{30A}",
                          "e\u{301}", "É", "kunde neu", "  KUNDE,Neu #x\ty\nz ", "  ,#", "#", "a#b", "ß", "ǆ", "\u{A0}x\u{A0}", "tab\there", "line\nbreak", "cr\rhere",
                          "50%", "a_b", "it's", "Kunde,kunde", " a  b ", "ÄÖÜ", "äöü"]
            for s in korpus {
                let sql = db.lies("SELECT fundus_falte(?), fundus_tags(?)", [.text(s), .text(s)]) { ($0.text(0), $0.text(1)) }.first
                if sql?.0 != Sammlungen.falte(s) || sql?.1 != Sammlungen.tagKette(s) { fehler.append("SQL weicht ab bei \(s.debugDescription): \(String(describing: sql))") }
                // Gegenprobe zum ASCII-Schnellweg: gleicher Wert wie der allgemeine Weg.
                if s.utf8.allSatisfy({ $0 < 0x80 }) {
                    let breit = s.precomposedStringWithCanonicalMapping.lowercased().precomposedStringWithCanonicalMapping
                    let teile = Eintrag.zerlegeTags(s).map(Sammlungen.falte)
                    if Sammlungen.falte(s) != breit { fehler.append("falte: Schnellweg ≠ allgemeiner Weg bei \(s.debugDescription)") }
                    // Der Schnellweg führt Doppelte nicht zusammen; für die Suche zählt, welche Schlagwörter vorkommen.
                    let kette = Sammlungen.tagKette(s).split(separator: " ").map(String.init)
                    if Set(kette) != Set(teile) || kette.isEmpty != teile.isEmpty { fehler.append("tagKette: Schnellweg ≠ allgemeiner Weg bei \(s.debugDescription)") }
                }
            }
            // Zusammengesetzt und zerlegt falten gleich; Groß/klein auch bei Umlauten.
            if Sammlungen.falte("Ä") != Sammlungen.falte("A\u{308}") || Sammlungen.falte("ÄPFEL") != Sammlungen.falte("äpfel") { fehler.append("NFC/Groß-klein") }
            if Sammlungen.tagKette("  ,# ") != "" || Sammlungen.tagKette("A, b") != " a b " { fehler.append("Tag-Kette: \(Sammlungen.tagKette("A, b").debugDescription)") }
            if !Sammlungen.enthaelt("a_b%c", "_b%") || Sammlungen.enthaelt("aXb", "_") || !Sammlungen.enthaelt("abc", "") || Sammlungen.enthaelt("a", "ab") { fehler.append("enthaelt") }
            let nullErgebnis = db.lies("SELECT fundus_falte(NULL), typeof(fundus_falte(NULL)), fundus_tags(NULL)") { ($0.text(0), $0.text(1), $0.text(2)) }.first
            if nullErgebnis?.0 != "" || nullErgebnis?.1 != "text" || nullErgebnis?.2 != "" { fehler.append("NULL: \(String(describing: nullErgebnis))") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: SQL = Swift

    private static func sammlungenKreuzprobe() {
        registriere("Sammlungen/Auswertung: SQL und Swift liefern dasselbe (Zufallsdaten mit allen Fallen, Einzelbedingungen, 800 Zufallsabfragen, Sortierung, Limit)") {
            await basisTestordner("sammlungen-kreuz") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                Sammlungen.registriereFunktionen(db: sicht)
                var fehler: [String] = []
                let boards = [1, await a.neuesBoard(name: "Zwei"), await a.neuesBoard(name: "Drei")]
                let geometrie: [Int: [(Double, Double, Double, Double)]] = [
                    boards[0]: [(0, 0, 1000, 800), (1000, 0, 500, 500), (200, 200, 100, 100), (-500, -500, 400, 400), (0, 0, 0, 0)],
                    boards[1]: [(0, 0, 600, 600), (300, 300, 600, 600)], boards[2]: [],
                ]
                var rahmen: [Int: [Rahmen]] = [:]
                var rahmenIDs: [Int] = []
                for (b, liste) in geometrie {
                    for (i, g) in liste.enumerated() {
                        guard let r = await a.fuegeRahmen(board: b, name: "B\(i)", x: g.0, y: g.1, breite: g.2, hoehe: g.3, farbe: 1, reihenfolge: i) else { return "Bereich nicht angelegt" }
                        rahmen[b, default: []].append(r); rahmenIDs.append(r.id)
                    }
                }
                let startwert: UInt64 = 20_261_219
                var z = SammlungTestZufall(startwert)
                let eingabe = (0..<400).map { SammlungZufallsdaten.karte(&z, nr: $0, boards: boards) }
                let ids = SammlungTestdaten.fuegeEin(sicht, eingabe)
                if ids.count != eingabe.count { return "Karten nicht eingefügt (\(ids.count) von \(eingabe.count))" }
                let jetzt = SammlungTestdaten.jetzt
                let namen = Dictionary(uniqueKeysWithValues: (await a.alleBoards()).map { ($0.id, $0.name) })

                // Der Lader gibt jede Karte so zurück, wie sie eingefügt wurde (Spalten, Bereiche, Leinwandname).
                let geladen = Sammlungen.karten(db: sicht, SammlungAbfrage(), jetzt: jetzt)
                if geladen.count != eingabe.count { return "Lader: \(geladen.count) statt \(eingabe.count) Karten" }
                var abweichungen = 0
                for (i, g) in geladen.enumerated() where g != SammlungTestdaten.erwartet(ids[i], eingabe[i], leinwand: namen[eingabe[i].board] ?? "?", rahmen: rahmen[eingabe[i].board] ?? []) {
                    abweichungen += 1
                    if abweichungen <= 3 { fehler.append("Lader weicht ab bei Karte \(ids[i]): \(g) statt \(SammlungTestdaten.erwartet(ids[i], eingabe[i], leinwand: "", rahmen: rahmen[eingabe[i].board] ?? []))") }
                }
                // Die Daten enthalten tatsächlich, was die Probe prüfen soll (sonst wäre sie hohl).
                if !geladen.contains(where: { $0.bereichIDs.count >= 2 }) || !geladen.contains(where: { $0.bereichIDs.isEmpty }) || !geladen.contains(where: { $0.mappeID == 0 }) { fehler.append("Testdaten decken Bereiche/Mappen nicht ab") }

                var pruefungen = 0
                func vergleiche(_ q: SammlungAbfrage, _ wo: String) {
                    pruefungen += 1
                    let swift = q.filtere(geladen, jetzt: jetzt)
                    let sqlIDs = Sammlungen.ids(db: sicht, q, jetzt: jetzt)
                    if sqlIDs != swift.map({ $0.id }) {
                        let nurSQL = Set(sqlIDs).subtracting(swift.map { $0.id }), nurSwift = Set(swift.map { $0.id }).subtracting(sqlIDs)
                        if fehler.count < 12 { fehler.append("\(wo): SQL ≠ Swift (nur SQL \(nurSQL.sorted().prefix(4)), nur Swift \(nurSwift.sorted().prefix(4))) für \(q.json)") }
                        return
                    }
                    if Sammlungen.anzahl(db: sicht, q, jetzt: jetzt) != swift.count && fehler.count < 12 { fehler.append("\(wo): Anzahl weicht ab für \(q.json)") }
                    for s in [SammlungSortierung.id, .hinzugefuegtNeuZuerst, .geaendertNeuZuerst, .aeltesteAktivitaetZuerst] {
                        let soll = s.sortiere(swift).map { $0.id }
                        if Sammlungen.ids(db: sicht, q, jetzt: jetzt, sortierung: s) != soll && fehler.count < 12 { fehler.append("\(wo): Sortierung \(s) weicht ab für \(q.json)") }
                        if Sammlungen.ids(db: sicht, q, jetzt: jetzt, sortierung: s, limit: 5) != Array(soll.prefix(5)) && fehler.count < 12 { fehler.append("\(wo): Limit \(s) weicht ab für \(q.json)") }
                    }
                }

                // 1. Jede Einzelbedingung mit jedem Wert der Pools, normal und negiert.
                typealias D = SammlungZufallsdaten
                var einzel: [SammlungBedingung.Art] = [.tagsVorhanden, .kommentarVorhanden, .lesezeichenVorhanden, .farbe(.irgendeine), .defekt, .mappe(nil), .bereich(nil)]
                einzel += D.kategorieWerte.map { .kategorie([$0]) } + D.endungWerte.map { .endung([$0]) } + D.nameWerte.map { .name($0) } + D.tagWerte.map { .tag($0) }
                einzel += (0...5).map { .farbe(.palette($0)) } + D.hexWerte.map { .farbe(.hex($0)) } + (0...5).map { .mappe($0) } + (boards + [99]).map { .leinwand($0) }
                einzel += (rahmenIDs + [999]).map { .bereich($0) } + [.kategorie([]), .endung([]), .unbekannt(.text("x"))]
                for t in D.tage {
                    einzel += [.geaendert(.innerhalb(tage: t)), .geaendert(.vor(tage: t)), .hinzugefuegt(.innerhalb(tage: t)), .hinzugefuegt(.vor(tage: t)),
                               .aktivitaet(.innerhalb(tage: t)), .aktivitaet(.vor(tage: t))]
                }
                einzel += [.geaendert(.unbekannt), .hinzugefuegt(.unbekannt), .aktivitaet(.unbekannt)]
                for art in einzel {
                    for nicht in [false, true] { vergleiche(SammlungAbfrage(.alle, [.init(art, nicht: nicht)]), "Einzelbedingung") }
                }
                // 2. Leere Listen und Zufallsabfragen (Kombinatoren, Verneinungen, mehrere Bedingungen).
                vergleiche(SammlungAbfrage(.alle, []), "leer/alle")
                vergleiche(SammlungAbfrage(.eine, []), "leer/eine")
                if Sammlungen.ids(db: sicht, SammlungAbfrage(.alle, []), jetzt: jetzt).count != eingabe.count || !Sammlungen.ids(db: sicht, SammlungAbfrage(.eine, []), jetzt: jetzt).isEmpty { fehler.append("leere Liste: „alle“ = alles, „eine“ = nichts verletzt") }
                var trefferGesamt = 0
                for i in 0..<800 {
                    let q = D.abfrage(&z, boards: boards, rahmen: rahmenIDs)
                    vergleiche(q, "Zufall \(i) (Startwert \(startwert))")
                    trefferGesamt += Sammlungen.anzahl(db: sicht, q, jetzt: jetzt)
                }
                if trefferGesamt < 3_000 { fehler.append("Zufallsabfragen treffen kaum etwas (\(trefferGesamt) Treffer) – Testdaten zu dünn") }
                // 3. Mappe/Bereich/Weblink-Karte; der Weg über die Ablage (Actor) liefert dasselbe wie die Datenbank-Ebene.
                var q = SammlungAbfrage(.eine, [.init(.tag("kunde")), .init(.name("äpfel"), nicht: true), .init(.hinzugefuegt(.innerhalb(tage: 30)))])
                for _ in 0..<5 {
                    let viaAblage = await a.sammlungIDs(q, jetzt: jetzt), direkt = Sammlungen.ids(db: sicht, q, jetzt: jetzt)
                    let karten = await a.sammlungKarten(q, jetzt: jetzt), n = await a.sammlungAnzahl(q, jetzt: jetzt)
                    if viaAblage != direkt || karten.map({ $0.id }) != direkt || n != direkt.count { fehler.append("Ablage-Weg weicht ab für \(q.json)") }
                    q = D.abfrage(&z, boards: boards, rahmen: rahmenIDs)
                }
                // 4. Filter für die Leinwand: dieselben Karten wie die Datenbank-Auswertung (Eintrag + Zeiten + Bereiche).
                for b in boards {
                    let inhalt = await a.ladeBoard(b), zeiten = await a.sammlungZeiten(board: b)
                    for _ in 0..<20 {
                        let abfrage = D.abfrage(&z, boards: boards, rahmen: rahmenIDs)
                        let leinwand = abfrage.filtere(inhalt.eintraege, boardID: b, zeiten: zeiten, rahmen: inhalt.rahmen, jetzt: jetzt).map { $0.id }
                        let datenbank = Sammlungen.ids(db: sicht, abfrage, jetzt: jetzt).filter { id in inhalt.eintraege.contains { $0.id == id } }
                        // `Eintrag` kennt die Kategorie nur als bekannten Wert (ein unbekannter Rohwert wird „sonstiges“): Abfragen darauf sind kein Vergleichsfall.
                        if leinwand != datenbank && !abfrage.json.contains("kategorie") && fehler.count < 12 { fehler.append("Leinwand-Filter weicht ab für \(abfrage.json)") }
                    }
                }
                if abweichungen > 3 { fehler.append("… insgesamt \(abweichungen) abweichende Karten im Lader") }
                if pruefungen < 1_000 { fehler.append("zu wenige Prüfungen: \(pruefungen)") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    // MARK: Ablage

    private static func sammlungenAblage() {
        registriereBeideModi("Sammlungen/Ablage: Anlegen, Ändern, Löschen, Reihenfolge, Schema additiv und für 1.2 lesbar, in der Sicherung enthalten") {
            await basisTestordner("sammlungen-ablage") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                var fehler: [String] = []
                func tabelle(_ n: String) -> Bool { !sicht.lies("SELECT 1 FROM sqlite_master WHERE name=?", [.text(n)]) { $0.ganz(0) }.isEmpty }
                func namenListe(_ l: [Sammlung]) -> [String] { l.map { $0.name } }
                let version0 = sicht.lies("PRAGMA user_version") { $0.ganz(0) }.first
                if tabelle("sammlung") { fehler.append("Tabelle vor der ersten Benutzung schon da") }
                if await !a.sammlungen().isEmpty || !tabelle("sammlung") { fehler.append("erste Benutzung legt die Tabelle nicht an") }
                let q1 = SammlungAbfrage(.alle, [.init(.kategorie(["pdf"]))])
                let q2 = SammlungAbfrage(.eine, [.init(.tag("kunde")), .init(.defekt)])
                let q3 = SammlungAbfrage(.alle, [.init(.mappe(nil), nicht: true)])
                guard let s1 = await a.legeSammlungAn(name: "  Eins  ", symbol: "star", abfrage: q1, jetzt: SammlungTestdaten.jetzt),
                      let s2 = await a.legeSammlungAn(name: "Zwei", abfrage: q2),
                      let s3 = await a.legeSammlungAn(name: "Drei", symbol: "tag", abfrage: q3) else { return "Anlegen schlug fehl" }
                if s1.name != "Eins" || s1.symbol != "star" || s1.abfrage != q1 || s1.erstellt != SammlungTestdaten.jetzt.timeIntervalSince1970 { fehler.append("angelegte Sammlung: \(s1)") }
                if [s1.reihenfolge, s2.reihenfolge, s3.reihenfolge] != [0, 1, 2] { fehler.append("Reihenfolge beim Anlegen: \([s1.reihenfolge, s2.reihenfolge, s3.reihenfolge])") }
                if await a.legeSammlungAn(name: " \n\t ", abfrage: q1) != nil { fehler.append("leerer Name angelegt") }
                if await namenListe(a.sammlungen()) != ["Eins", "Zwei", "Drei"] { fehler.append("Liste nach dem Anlegen") }
                // Reihenfolge: Genannte zuerst, unbekannte und doppelte werden übergangen, Rest folgt wie bisher.
                await a.ordneSammlungen([s3.id, s1.id, 9999, s3.id])
                if await namenListe(a.sammlungen()) != ["Drei", "Eins", "Zwei"] { fehler.append("Reihenfolge nach ordneSammlungen: \(await namenListe(a.sammlungen()))") }
                await a.ordneSammlungen([s2.id])
                if await namenListe(a.sammlungen()) != ["Zwei", "Drei", "Eins"] { fehler.append("Teilliste: \(await namenListe(a.sammlungen()))") }
                if let neu = await a.legeSammlungAn(name: "Vier", abfrage: q1), neu.reihenfolge != 3 { fehler.append("Neue Sammlung kommt nicht ans Ende: \(neu.reihenfolge)") }
                // Ändern: nur Angegebenes; leerer Name und unbekannte ID ändern nichts.
                if await !a.aendereSammlung(s1.id, name: " Umbenannt ") { fehler.append("Umbenennen schlug fehl") }
                let leerGeaendert = await a.aendereSammlung(s1.id, name: "  "), unbekanntGeaendert = await a.aendereSammlung(424_242, name: "x")
                if leerGeaendert || unbekanntGeaendert { fehler.append("leerer Name/unbekannte ID geändert") }
                if await !a.aendereSammlung(s1.id, abfrage: q2), let g = await a.sammlungen().first(where: { $0.id == s1.id }), g.name != "Umbenannt" || g.abfrage != q2 || g.symbol != "star" {
                    fehler.append("Abfrage ändern: \(String(describing: g))")
                }
                if await !a.aendereSammlung(s1.id, symbol: ""), let g = await a.sammlungen().first(where: { $0.id == s1.id }), g.symbol != "" || g.name != "Umbenannt" { fehler.append("Symbol leeren") }
                // Unlesbar gespeicherte Abfrage: kommt als „trifft nie“, bleibt in der Zeile stehen, bis jemand sie ersetzt (auch beim Umbenennen).
                sicht.exec("UPDATE sammlung SET abfrage='kaputt{' WHERE id=\(s2.id)")
                let kaputt = await a.sammlungen().first { $0.id == s2.id }
                if kaputt?.abfrage != .trifftNie { fehler.append("unlesbare Abfrage nicht ersetzt durch trifftNie") }
                _ = await a.aendereSammlung(s2.id, name: "Zwei b")
                if sicht.lies("SELECT abfrage FROM sammlung WHERE id=?", [.ganz(s2.id)], { $0.text(0) }).first != "kaputt{" { fehler.append("Umbenennen überschrieb die unlesbare Abfrage") }
                // Zähler je Sammlung, Löschen, erneutes Öffnen.
                if await Set(a.sammlungAnzahlen().keys) != Set(a.sammlungen().map { $0.id }) { fehler.append("sammlungAnzahlen: Schlüssel") }
                await a.loescheSammlung(s3.id)
                await a.loescheSammlung(777)
                if await a.sammlungen().contains(where: { $0.id == s3.id }) { fehler.append("gelöschte Sammlung noch da") }
                let vorher = await a.sammlungen()
                guard let zweite = try? testAblage(url) else { return "zweite Ablage nicht geöffnet" }
                if await zweite.sammlungen() != vorher { fehler.append("nach erneutem Öffnen andere Liste") }
                // Schema: nur die versprochenen Spalten, keine Verweise auf unsere SQL-Funktionen, Version der Datei unberührt.
                let spalten = sicht.lies("SELECT name FROM pragma_table_info('sammlung') ORDER BY cid") { $0.text(0) }
                if spalten != ["id", "name", "symbol", "abfrage", "reihenfolge", "erstellt"] { fehler.append("Spalten: \(spalten)") }
                let eigene = sicht.lies("SELECT COUNT(*) FROM sqlite_master WHERE sql LIKE '%fundus\\_%' ESCAPE '\\'") { $0.ganz(0) }.first
                let version1 = sicht.lies("PRAGMA user_version") { $0.ganz(0) }.first
                let integritaet = sicht.lies("PRAGMA integrity_check") { $0.text(0) }
                if eigene != 0 { fehler.append("gespeichertes Schema nennt eine eigene SQL-Funktion (1.2 könnte die Datei nicht öffnen)") }
                if version1 != version0 { fehler.append("user_version verändert") }
                if integritaet != ["ok"] { fehler.append("integrity_check") }
                // Sicherung (VACUUM INTO, ohne vorherigen Checkpoint): Die Kopie enthält die Sammlungen (kein eigener Eintrag im Paket nötig).
                let ziel = ordner.appendingPathComponent("ziel", isDirectory: true)
                try? FileManager.default.createDirectory(at: ziel, withIntermediateDirectories: true)
                let ergebnis = Sicherung.sichere(quelle: ordner, ziel: ziel, gross: false, vorschau: nil, erfasst: nil)
                let kopien = (try? FileManager.default.contentsOfDirectory(at: ziel.appendingPathComponent("Fundus-Sicherung/regelmaessig"), includingPropertiesForKeys: nil)) ?? []
                if !ergebnis.ok || kopien.count != 1 { fehler.append("Sicherung: \(ergebnis.meldung), \(kopien.count) Datei(en)") }
                else if let kopie = try? Datenbank(pfad: kopien[0].path) {
                    let gesichert = kopie.lies("SELECT name FROM sammlung ORDER BY reihenfolge, id") { $0.text(0) }
                    if gesichert != vorher.map({ $0.name }) { fehler.append("Sicherung enthält \(gesichert) statt \(vorher.map { $0.name })") }
                } else { fehler.append("Sicherung nicht lesbar") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    // MARK: Neu vergebene IDs

    /// Leinwand-, Mappen- und Bereichs-IDs kommen nach dem Löschen wieder (INTEGER PRIMARY KEY ohne AUTOINCREMENT). Eine gespeicherte Sammlung,
    /// die das gelöschte Ziel nannte, darf nie still das NEUE Ziel mit derselben Nummer treffen.
    private static func sammlungenNeueIDs() {
        registriereBeideModi("Sammlungen/Neue IDs: nach Löschen und Neuanlegen (Leinwand, Mappe, Bereich, Duplizieren) trifft die alte Sammlung nichts Fremdes, die Bedingung bleibt erhalten, Undo stellt die Treffer wieder her") {
            await basisTestordner("sammlungen-neue-ids") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                var f: [String] = []
                func karte(_ name: String, board: Int, ordner mappe: Int? = nil, x: Double = 5_000, y: Double = 5_000) -> SammlungTestKarte {
                    var k = SammlungTestKarte(); k.name = name; k.pfad = "/t/" + name; k.board = board; k.ordner = mappe; k.x = x; k.y = y; return k
                }
                func gespeichert(_ id: Int) async -> Sammlung? { await a.sammlungen().first { $0.id == id } }
                func treffer(_ s: Sammlung) async -> Int {   // mit der GESPEICHERTEN Abfrage (nach dem Stilllegen), nicht mit der beim Anlegen gemerkten
                    guard let jetzt = await gespeichert(s.id) else { return -1 }
                    return await a.sammlungIDs(jetzt.abfrage).count
                }
                /// true, wenn die Bedingung stillgelegt ist: unbekannte Art „…~geloescht“, die alte Nummer steht noch darin.
                func stillgelegt(_ s: Sammlung?, art: String, nummer: Int) -> Bool {
                    guard let b = s?.abfrage.bedingungen.first, case .unbekannt(.objekt(let o)) = b.art, o["art"] == .text(art + "~geloescht"), o["zahl"] == .zahl(Double(nummer)) else { return false }
                    return true
                }

                // Ausgangslage: Leinwand, Mappe, Bereich, je mit einer Karte; je eine Sammlung darauf (+ eine negierte und eine auf Leinwand 1).
                let leinwand = await a.neuesBoard(name: "Zwei")
                guard let mappe = await a.fuegeOrdner(board: 1, x: 0, y: 0),
                      let bereich = await a.fuegeRahmen(board: 1, name: "Bereich", x: 0, y: 0, breite: 500, hoehe: 500, farbe: 0, reihenfolge: 0) else { return "Mappe/Bereich nicht angelegt" }
                _ = SammlungTestdaten.fuegeEin(sicht, [karte("alt-auf-leinwand", board: leinwand), karte("alt-in-mappe", board: 1, ordner: mappe.id), karte("alt-im-bereich", board: 1, x: 10, y: 10)])
                guard let sL = await a.legeSammlungAn(name: "L", abfrage: SammlungAbfrage(.alle, [.init(.leinwand(leinwand))])),
                      let sM = await a.legeSammlungAn(name: "M", abfrage: SammlungAbfrage(.alle, [.init(.mappe(mappe.id))])),
                      let sB = await a.legeSammlungAn(name: "B", abfrage: SammlungAbfrage(.alle, [.init(.bereich(bereich.id))])),
                      let sN = await a.legeSammlungAn(name: "N", abfrage: SammlungAbfrage(.alle, [.init(.mappe(mappe.id), nicht: true)])),
                      let sO = await a.legeSammlungAn(name: "O", abfrage: SammlungAbfrage(.eine, [.init(.mappe(mappe.id)), .init(.name("alt-auf-leinwand"))])),
                      let s1 = await a.legeSammlungAn(name: "Eins", abfrage: SammlungAbfrage(.alle, [.init(.leinwand(1))])) else { return "Sammlungen nicht angelegt" }
                let vorher = [await treffer(sL), await treffer(sM), await treffer(sB), await treffer(sO)]
                if vorher != [1, 1, 1, 2] { f.append("Vorbedingung: Treffer \(vorher) statt [1, 1, 1, 2]") }
                let eins = await gespeichert(s1.id)

                // Undo: Löschen der Mappe und Wiederherstellen über `ersetzeInhalt` (alte ID) – die Sammlung trifft wieder, nichts wird stillgelegt.
                let vorLoeschen = await a.ladeBoard(1)
                await a.loescheOrdner(mappe.id)
                if await treffer(sM) != 0 { f.append("gelöschte Mappe: Sammlung trifft noch") }
                let undo = await a.ersetzeInhalt(board: 1, eintraege: vorLoeschen.eintraege, ordner: vorLoeschen.ordner, notizen: vorLoeschen.notizen,
                                                 verbindungen: vorLoeschen.verbindungen, rahmen: vorLoeschen.rahmen)
                let (nachUndo, abfrageNachUndo) = (await treffer(sM), await gespeichert(sM.id)?.abfrage)
                if !undo || nachUndo != 1 || abfrageNachUndo != sM.abfrage { f.append("Undo: Mappe \(undo), Treffer \(nachUndo), Bedingung unverändert \(abfrageNachUndo == sM.abfrage)") }

                // Löschen und neu anlegen: die Nummern kommen wieder.
                _ = await a.loescheBoard(leinwand); await a.loescheOrdner(mappe.id); await a.loescheRahmen(bereich.id)
                let leinwand2 = await a.neuesBoard(name: "Neu")
                guard let mappe2 = await a.fuegeOrdner(board: 1, x: 0, y: 0),
                      let bereich2 = await a.fuegeRahmen(board: 1, name: "Neu", x: 0, y: 0, breite: 500, hoehe: 500, farbe: 0, reihenfolge: 0) else { return "neue Mappe/Bereich nicht angelegt" }
                if (leinwand2, mappe2.id, bereich2.id) != (leinwand, mappe.id, bereich.id) { return "Vorbedingung: IDs nicht wiederverwendet (\(leinwand2), \(mappe2.id), \(bereich2.id))" }
                _ = SammlungTestdaten.fuegeEin(sicht, [karte("neu-auf-leinwand", board: leinwand2), karte("neu-in-mappe", board: 1, ordner: mappe2.id), karte("neu-im-bereich", board: 1, x: 10, y: 10)])
                for (s, was) in [(sL, "Leinwand"), (sM, "Mappe"), (sB, "Bereich"), (sN, "negierte Mappe"), (sO, "Mappe oder Name")] {
                    let n = await treffer(s)
                    if n != 0 { f.append("\(was): alte Sammlung trifft \(n) Karten des neuen Ziels") }
                }
                if !stillgelegt(await gespeichert(sL.id), art: "leinwand", nummer: leinwand) { f.append("Leinwand: Bedingung nicht stillgelegt/erhalten") }
                if !stillgelegt(await gespeichert(sM.id), art: "mappe", nummer: mappe.id) { f.append("Mappe: Bedingung nicht stillgelegt/erhalten") }
                if !stillgelegt(await gespeichert(sB.id), art: "bereich", nummer: bereich.id) { f.append("Bereich: Bedingung nicht stillgelegt/erhalten") }
                if await gespeichert(sN.id)?.abfrage.bedingungen.first?.nicht == true { f.append("negierte Bedingung blieb negiert (unbekannte Bedingungen werden nie negiert)") }
                if await gespeichert(s1.id) != eins { f.append("Sammlung auf eine andere, bestehende Leinwand wurde angefasst") }
                // Eine NACH dem Neuanlegen gespeicherte Sammlung auf die neuen Ziele funktioniert normal.
                for (q, was) in [(SammlungBedingung.Art.leinwand(leinwand2), "Leinwand"), (.mappe(mappe2.id), "Mappe"), (.bereich(bereich2.id), "Bereich")] {
                    // Bereich: Auch die alte Karte „alt-im-bereich“ liegt noch in diesem Rechteck (gleiche Lage, neuer Bereich).
                    let soll = was == "Bereich" ? 2 : 1
                    if let s = await a.legeSammlungAn(name: "neu", abfrage: SammlungAbfrage(.alle, [.init(q)])) {
                        let n = await treffer(s)
                        if n != soll { f.append("neue Sammlung auf \(was): \(n) Treffer statt \(soll)") }
                    }
                }

                // Duplizieren legt Mappen und Bereiche mit neuen (hier: wieder verwendeten) Nummern an.
                guard let m1 = await a.fuegeOrdner(board: 1, x: 900, y: 0), let m2 = await a.fuegeOrdner(board: 1, x: 1_400, y: 0) else { return "Mappen nicht angelegt" }
                _ = SammlungTestdaten.fuegeEin(sicht, [karte("m1", board: 1, ordner: m1.id), karte("m2", board: 1, ordner: m2.id)])
                guard let sD = await a.legeSammlungAn(name: "D", abfrage: SammlungAbfrage(.alle, [.init(.mappe(m2.id))])) else { return "Sammlung D nicht angelegt" }
                await a.loescheOrdner(m2.id)                       // m2 hat die höchste Nummer: sie wird frei
                await a.entferne(sicht.lies("SELECT id FROM eintrag WHERE name='m2'") { $0.ganz(0) }.first ?? 0)
                let kopie = await a.dupliziereBoard(1, name: "Kopie")
                let nummern = await a.ladeBoard(kopie).ordner.map { $0.id }
                if !nummern.contains(m2.id) { f.append("Vorbedingung: Duplizieren vergab die Nummer \(m2.id) nicht neu (\(nummern))") }
                else {
                    let (kopiert, still) = (await treffer(sD), stillgelegt(await gespeichert(sD.id), art: "mappe", nummer: m2.id))
                    if kopiert != 0 || !still { f.append("Duplizieren: alte Sammlung trifft \(kopiert) Karten der Kopie, stillgelegt \(still)") }
                }

                if sicht.lies("PRAGMA integrity_check", [], { $0.text(0) }) != ["ok"] { f.append("integrity_check") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    // MARK: Viele Bedingungen, Zeitgrenzen

    private static func sammlungenVieleBedingungen() {
        registriere("Sammlungen/Viele Bedingungen: weit über 1000 Bedingungen liefern in SQL dasselbe wie in Swift (SQLite-Ausdruckstiefe), Werte in der richtigen Reihenfolge") {
            await basisTestordner("sammlungen-viele") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                let ids = SammlungTestdaten.fuegeEin(sicht, ["a1", "a2", "b"].map { n in var k = SammlungTestKarte(); k.name = n; k.pfad = "/t/" + n; return k })
                let alle = await a.sammlungKarten(SammlungAbfrage())
                let jetzt = SammlungTestdaten.jetzt
                var f: [String] = []
                for n in [10, 400, 1_200, 5_000] {
                    var mitEinem = Array(repeating: SammlungBedingung(.name("a")), count: n)    // ein anderer Wert mitten drin: falsche Reihenfolge der `?` fiele auf
                    mitEinem[n / 2] = SammlungBedingung(.name("a1"))
                    let faelle: [(String, SammlungAbfrage, [Int])] = [
                        ("alle", SammlungAbfrage(.alle, Array(repeating: SammlungBedingung(.name("a")), count: n)), [ids[0], ids[1]]),
                        ("alle, eine abweichende", SammlungAbfrage(.alle, mitEinem), [ids[0]]),
                        ("eine", SammlungAbfrage(.eine, Array(repeating: SammlungBedingung(.name("zz")), count: n) + [SammlungBedingung(.name("b"))]), [ids[2]]),
                        ("alle, negiert", SammlungAbfrage(.alle, Array(repeating: SammlungBedingung(.name("b"), nicht: true), count: n)), [ids[0], ids[1]]),
                    ]
                    for (titel, q, soll) in faelle {
                        let sql = await a.sammlungIDs(q, jetzt: jetzt), swift = q.filtere(alle, jetzt: jetzt).map { $0.id }
                        if sql.sorted() != soll || swift.sorted() != soll { f.append("\(n) Bedingungen (\(titel)): SQL \(sql.count), Swift \(swift.count) Treffer statt \(soll.count)") }
                    }
                }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Sammlungen/Zeitgrenzen: Tage 0, negativ und riesig (SQL = Swift, negative Tage zählen als 0, kein Überlauf)") {
            await basisTestordner("sammlungen-tage") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                let jetzt = SammlungTestdaten.jetzt, tag = SammlungTestdaten.tag
                func karte(_ name: String, _ erstellt: Double) -> SammlungTestKarte { var k = SammlungTestKarte(); k.name = name; k.pfad = "/t/" + name; k.erstellt = erstellt; return k }
                let ids = SammlungTestdaten.fuegeEin(sicht, [karte("vorvorgestern", jetzt.timeIntervalSince1970 - 2 * tag), karte("genau jetzt", jetzt.timeIntervalSince1970),
                                                             karte("morgen", jetzt.timeIntervalSince1970 + tag), karte("ohne Zeit", 0)])
                let alle = await a.sammlungKarten(SammlungAbfrage(), jetzt: jetzt)
                var f: [String] = []
                let faelle: [(String, SammlungBedingung.Art, [Int])] = [
                    ("innerhalb 0", .hinzugefuegt(.innerhalb(tage: 0)), [1, 2]), ("innerhalb -5", .hinzugefuegt(.innerhalb(tage: -5)), [1, 2]),
                    ("innerhalb 1", .hinzugefuegt(.innerhalb(tage: 1)), [1, 2]), ("innerhalb 3", .hinzugefuegt(.innerhalb(tage: 3)), [0, 1, 2]),
                    ("innerhalb Int.max", .hinzugefuegt(.innerhalb(tage: Int.max)), [0, 1, 2]), ("innerhalb Int.min", .hinzugefuegt(.innerhalb(tage: Int.min)), [1, 2]),
                    ("vor 0", .hinzugefuegt(.vor(tage: 0)), [0]), ("vor -5", .hinzugefuegt(.vor(tage: -5)), [0]), ("vor 1", .hinzugefuegt(.vor(tage: 1)), [0]),
                    ("vor 3", .hinzugefuegt(.vor(tage: 3)), []), ("vor Int.max", .hinzugefuegt(.vor(tage: Int.max)), []),
                ]
                for (titel, art, soll) in faelle {
                    let q = SammlungAbfrage(.alle, [SammlungBedingung(art)])
                    let sql = await a.sammlungIDs(q, jetzt: jetzt), swift = q.filtere(alle, jetzt: jetzt).map { $0.id }
                    let erwartet = soll.map { ids[$0] }
                    if sql.sorted() != erwartet || swift.sorted() != erwartet { f.append("\(titel): SQL \(sql.count), Swift \(swift.count) Treffer statt \(soll.count)") }
                }
                let j = jetzt.timeIntervalSince1970
                if Sammlungen.schwelle(jetzt: jetzt, tage: -5) != j || Sammlungen.schwelle(jetzt: jetzt, tage: 0) != j || Sammlungen.schwelle(jetzt: jetzt, tage: 1) != j - tag
                    || !Sammlungen.schwelle(jetzt: jetzt, tage: Int.max).isFinite { f.append("Schwelle") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    // MARK: Vorlagen

    private static func sammlungenVorlagen() {
        registriereBeideModi("Sammlungen/Vorlagen: eingebaute Sammlungen liefern die erwarteten Karten (Grenzen genau, unbekannte Zeiten, Zukunft), SQL = Swift") {
            await basisTestordner("sammlungen-vorlagen") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                var fehler: [String] = []
                let ids = SammlungTestdaten.fuegeEin(sicht, SammlungTestdaten.vorlagenKarten)
                func nr(_ n: [Int]) -> [Int] { n.map { ids[$0 - 1] } }
                let jetzt = SammlungTestdaten.jetzt
                let erwartung: [String: [Int]] = [
                    "lesezeichen": [1], "zuletztHinzugefuegt": [1, 4, 7, 10, 12], "ohneTags": [1, 3, 5, 9, 11, 12], "bilder": [2, 10],
                    "pdfs": [3, 4, 5, 6, 7, 8, 9, 11, 12], "fehlendeDateien": [4], "unberuehrt": [3, 6],
                ]
                if SammlungVorlagen.alle.map({ $0.schluessel }).sorted() != erwartung.keys.sorted() { fehler.append("Vorlagen: \(SammlungVorlagen.alle.map { $0.schluessel })") }
                let namen = SammlungVorlagen.alle.map { $0.name }
                for soll in ["Lesezeichen", "Neu hinzugefügt", "Ohne Schlagworte", "Bilder", "PDFs", "Fehlende Dateien", "Lange unberührt"] where !namen.contains(soll) { fehler.append("Vorlage fehlt: \(soll)") }
                let karten = await a.sammlungKarten(SammlungAbfrage(), jetzt: jetzt)
                for v in SammlungVorlagen.alle {
                    let soll = nr(erwartung[v.schluessel] ?? [])
                    let sqlIDs = await a.sammlungIDs(v.abfrage, jetzt: jetzt)
                    if sqlIDs != soll { fehler.append("\(v.name): SQL liefert \(sqlIDs.map { ids.firstIndex(of: $0).map { $0 + 1 } ?? 0 }), erwartet \(erwartung[v.schluessel] ?? [])") }
                    if v.abfrage.filtere(karten, jetzt: jetzt).map({ $0.id }) != soll { fehler.append("\(v.name): Swift weicht ab") }
                    if SammlungAbfrage.aus(json: v.abfrage.json) != v.abfrage { fehler.append("\(v.name): JSON") }
                    // Als Sammlung gespeichert ändert sich nichts.
                    if let s = await a.legeSammlungAn(name: v.name, symbol: v.symbol, abfrage: v.abfrage), await a.sammlungIDs(s.abfrage, jetzt: jetzt) != soll { fehler.append("\(v.name): gespeichert andere Treffer") }
                }
                // Sortierungen der Vorlagen.
                let neu = await a.sammlungIDs(SammlungVorlagen.zuletztHinzugefuegt.abfrage, sortierung: SammlungVorlagen.zuletztHinzugefuegt.sortierung, jetzt: jetzt)
                if neu != nr([12, 10, 1, 4, 7]) { fehler.append("Zuletzt hinzugefügt: Reihenfolge \(neu)") }
                let alt = await a.sammlungIDs(SammlungVorlagen.unberuehrt().abfrage, sortierung: SammlungVorlagen.unberuehrt().sortierung, jetzt: jetzt)
                if alt != nr([3, 6]) { fehler.append("Unberührt: Reihenfolge \(alt)") }
                if SammlungVorlagen.unberuehrt(tage: 100).name != "Länger als 100 Tage unberührt" { fehler.append("Name der Vorlage mit anderer Schwelle") }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    // MARK: geöffnete Bibliothek (Demo oder Kopie der echten)

    private static func sammlungenBibliothek() {
        registriereBeideModi("Sammlungen/Bibliothek: Migration auf einer Kopie der geöffneten Bibliothek, Vorlagen SQL = Swift, Zahlen und Integrität unverändert") {
            let db = kontext.db
            Sammlungen.registriereFunktionen(db: db)
            var fehler: [String] = []
            let vorher = zaehlen(db)
            // Lesend auf der geöffneten Bibliothek: alle Karten laden, jede Vorlage in SQL und in Swift.
            let karten = Sammlungen.karten(db: db, SammlungAbfrage())
            if karten.count != vorher["eintraege"] { fehler.append("Lader: \(karten.count) statt \(vorher["eintraege"] ?? -1) Karten") }
            let jetzt = Date()
            var abfragen = SammlungVorlagen.alle.map { $0.abfrage } + [Aktivitaet.ohneMappeOderBereich().abfrage, Aktivitaet.zuletztGeaendert().abfrage]
            for k in karten.prefix(40) {
                abfragen.append(SammlungAbfrage(.alle, [.init(.name(String(k.name.prefix(3))))]))
                if let t = Eintrag.zerlegeTags(k.tags).first { abfragen.append(SammlungAbfrage(.alle, [.init(.tag(t))])) }
                abfragen.append(SammlungAbfrage(.alle, [.init(.endung([k.endung])), .init(.mappe(nil), nicht: k.mappeID != nil)]))
            }
            var abweichend = 0
            for q in abfragen where Sammlungen.ids(db: db, q, jetzt: jetzt) != q.filtere(karten, jetzt: jetzt).map({ $0.id }) { abweichend += 1 }
            if abweichend > 0 { fehler.append("\(abweichend) von \(abfragen.count) Abfragen: SQL ≠ Swift") }
            // Migration auf einer Kopie (die geöffnete Bibliothek wird nicht verändert): Tabelle anlegen, benutzen, Integrität.
            await basisTestordner("sammlungen-bibliothek") { ordner in
                let kopie = ordner.appendingPathComponent("Fundus.db")
                if !db.exec("VACUUM INTO '\(kopie.path.replacingOccurrences(of: "'", with: "''"))'") { fehler.append("Kopie der Bibliothek nicht angelegt"); return }
                guard let a = try? testAblage(kopie), let sicht = try? Datenbank(pfad: kopie.path) else { fehler.append("Kopie nicht geöffnet"); return }
                let davor = zaehlen(sicht)
                if davor != vorher { fehler.append("Kopie hat andere Zahlen: \(davor) statt \(vorher)") }
                for v in SammlungVorlagen.alle { _ = await a.legeSammlungAn(name: v.name, symbol: v.symbol, abfrage: v.abfrage) }
                let anzahlen = await a.sammlungAnzahlen(jetzt: jetzt), gespeichert = await a.sammlungen()
                for (s, v) in zip(gespeichert, SammlungVorlagen.alle) where anzahlen[s.id] != v.abfrage.filtere(karten, jetzt: jetzt).count { fehler.append("Zähler von „\(s.name)“ weicht ab") }
                for s in gespeichert { await a.loescheSammlung(s.id) }
                if zaehlen(sicht) != vorher { fehler.append("Zahlen nach Anlegen und Löschen: \(zaehlen(sicht))") }
                let integritaet = sicht.lies("PRAGMA integrity_check") { $0.text(0) }
                if integritaet != ["ok"] { fehler.append("integrity_check der Kopie: \(integritaet)") }
            }
            if zaehlen(db) != vorher { fehler.append("geöffnete Bibliothek verändert") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Leistung

    private static func sammlungenLeistung() {
        registriere("Sammlungen/Leistung: 20 000 Einträge, Abfragen unter 100 ms (Rechenzeit, schnellster von 3 Läufen; Debug-Build)") {
            await basisTestordner("sammlungen-leistung") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                Sammlungen.registriereFunktionen(db: sicht)
                var z = SammlungTestZufall(7)
                let boards = [1, await a.neuesBoard(name: "Zwei")]
                for b in boards { for i in 0..<4 { _ = await a.fuegeRahmen(board: b, name: "B", x: Double(i) * 300, y: 0, breite: 400, hoehe: 800, farbe: 1, reihenfolge: i) } }
                let karten = (0..<20_000).map { SammlungZufallsdaten.karte(&z, nr: $0, boards: boards) }
                let t0 = Date()
                _ = SammlungTestdaten.fuegeEin(sicht, karten)
                let einfuegen = Date().timeIntervalSince(t0) * 1000
                let jetzt = SammlungTestdaten.jetzt
                var fehler: [String] = []
                var zeiten: [String] = []
                func messe(_ name: String, grenze: Double = 100, _ lauf: () -> Int) {
                    var ms: [Double] = [], treffer = 0
                    for _ in 0..<3 { let s = rechenzeitMs(); treffer = lauf(); ms.append(rechenzeitMs() - s) }   // Rechenzeit statt Wanduhr (belastete Maschine)
                    // Die Grenze gilt für den schnellsten Lauf: Eine zufällig belastete Maschine soll den Test nicht kippen, ein Rückfall im Verfahren schon.
                    let sortiert = ms.sorted()
                    zeiten.append("\(name) \(Int(sortiert[1].rounded())) ms (\(treffer))")
                    if sortiert[0] > grenze { fehler.append("\(name): \(Int(sortiert[0])) ms (Grenze \(Int(grenze)) ms)") }
                }
                messe("Name enthält") { Sammlungen.ids(db: sicht, SammlungAbfrage(.alle, [.init(.name("plakat"))]), jetzt: jetzt).count }
                messe("Tag enthält") { Sammlungen.ids(db: sicht, SammlungAbfrage(.alle, [.init(.tag("kunde"))]), jetzt: jetzt).count }
                messe("Name+ohne Tags+unberührt") {
                    Sammlungen.ids(db: sicht, SammlungAbfrage(.alle, [.init(.name("bericht")), .init(.tagsVorhanden, nicht: true), .init(.aktivitaet(.vor(tage: 365)))]), jetzt: jetzt).count
                }
                messe("Zuletzt hinzugefügt (sortiert, 50)") {
                    let v = SammlungVorlagen.zuletztHinzugefuegt
                    return Sammlungen.ids(db: sicht, v.abfrage, jetzt: jetzt, sortierung: v.sortierung, limit: 50).count
                }
                messe("Länger unberührt (sortiert)") {
                    let v = Aktivitaet.langeUnberuehrt()
                    return Sammlungen.ids(db: sicht, v.abfrage, jetzt: jetzt, sortierung: v.sortierung).count
                }
                messe("Ohne Mappe oder Bereich") { Sammlungen.ids(db: sicht, Aktivitaet.ohneMappeOderBereich().abfrage, jetzt: jetzt).count }
                messe("Zähler (Name oder Kategorie)") { Sammlungen.anzahl(db: sicht, SammlungAbfrage(.eine, [.init(.name("äpfel")), .init(.kategorie(["bild"]))]), jetzt: jetzt) }
                messe("Fehlende Dateien") { Sammlungen.ids(db: sicht, SammlungVorlagen.fehlendeDateien.abfrage, jetzt: jetzt).count }
                // Zur Information (ohne Grenze): ganze Karten laden und in Swift filtern.
                var geladen: [SammlungKarte] = []
                messe("Alle Karten laden", grenze: 5_000) { geladen = Sammlungen.karten(db: sicht, SammlungAbfrage(), jetzt: jetzt); return geladen.count }
                messe("Swift-Filter über 20 000 Karten", grenze: 5_000) { SammlungAbfrage(.alle, [.init(.name("plakat")), .init(.tag("kunde"), nicht: true)]).filtere(geladen, jetzt: jetzt).count }
                if geladen.count != 20_000 { fehler.append("geladen: \(geladen.count)") }
                let meldung = "SAMMLUNGEN-MESSUNG (Debug) Einfügen \(Int(einfuegen)) ms; " + zeiten.joined(separator: "; ")
                FileHandle.standardError.write(Data((meldung + "\n").utf8))
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }
}
#endif
