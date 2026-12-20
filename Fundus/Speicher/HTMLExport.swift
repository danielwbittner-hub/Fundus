import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// „Leinwand als interaktive HTML-Datei“ und „Nur-Lesen-Paket“: baut aus den Daten einer oder mehrerer Leinwände EINE
/// selbstständige HTML-Datei (Vorlage `viewer-template.html` + eingebettetes JSON, Schema v1 – siehe Werkzeuge/logik/p5-html.md).
/// Reine Datenaufbereitung ohne UI/AppKit und ohne `Ablage`/`AppModell`/`Design`: Der Aufrufer reicht die Daten herein
/// (`Quelle`), alles Schwere läuft in einem eigenen Hintergrund-Task. Einstieg: `exportiere(…)`.
enum HTMLExport {

    // MARK: Eingabe

    enum Modus {
        /// Ordner `<Name>/` mit `index.html` und `dateien/` (Kopien der Originale) – nur so bleiben die Dateilinks erhalten.
        case paket
        /// Nur `<Name>.html`: Ansicht ohne Dateilinks (Vorschaubilder sind eingebettet).
        case einzeldatei
    }

    /// Die Schalter des Export-Dialogs.
    struct Optionen {
        var modus = Modus.paket
        /// Kommentare der Karten können interne Anmerkungen enthalten → Standard AUS. (Texte von Notizen und Zetteln sind Inhalt
        /// der Leinwand und immer dabei; wer sie nicht herausgeben will, exportiert nur eine Auswahl.)
        var mitKommentaren = false
        /// Nur Paketmodus: zusätzlich `<Name>.zip` neben dem Ordner.
        var alsZip = false
    }

    /// Schriftgrößen der Notizen – in px aufgelöst aus den Einstellungen (szText, szH1 …).
    struct Schrift: Encodable {
        var text = 16.0, h1 = 34.0, h2 = 24.0, h3 = 19.0, mappenTitel = 12.5, dateiname = 12.5
    }

    /// Eine Leinwand so, wie `Ablage.ladeBoard` sie liefert, plus Ort der Vorschaubilder.
    struct Quelle {
        var info: BoardInfo
        var inhalt: BoardInhalt
        var vorschauOrdner: URL?

        var leer: Bool { inhalt.eintraege.isEmpty && inhalt.ordner.isEmpty && inhalt.notizen.isEmpty }
    }

    /// Momentaufnahme des Inhalts eines referenzierten Finder-Ordners (aus `OrdnerInhalt.uebersicht`).
    struct OrdnerAnsicht {
        var anzahl: Int
        var namen: [(name: String, istOrdner: Bool)]
    }

    enum FarbRolle { case objekt, text }
    typealias FarbPaar = (hell: String, dunkel: String)

    /// Was die App beisteuert, damit der Betrachter wie die App aussieht. Die Funktionen laufen im HINTERGRUND (nicht auf dem
    /// Main-Thread): `Design` & Co. vorher auf dem Main-Thread auflösen und hier nur eine reine Nachschlagefunktion übergeben.
    struct Darstellung {
        var schrift = Schrift()
        /// Palette-Index/Hex der App → feste Hex-Paare (hell/dunkel). nil = Palette des Betrachters (`Index mod 6`).
        var farbe: @Sendable (FarbRolle, Int, String?) -> FarbPaar? = { _, _, _ in nil }
        /// Inhalt eines Ordner-Verweises (die ersten 40 Namen). Standard: der Finder-Ordner wird gelesen wie auf der Karte.
        var ordnerAnsicht: @Sendable (Eintrag) -> OrdnerAnsicht? = { e in
            let u = OrdnerInhalt.uebersicht(e.url, maximal: 40)
            return OrdnerAnsicht(anzahl: u.anzahl, namen: u.liste.map { ($0.name, $0.istOrdner) })
        }
    }

    /// Vorschau-Profil nach Kartenzahl. Gemessen (Foto, JPEG ohne Base64): 480 px/0,7 ≈ 36–64 KB, 360/0,62 ≈ 18–33 KB,
    /// 256/0,55 ≈ 8–15 KB, 192/0,5 ≈ 5–8 KB; Base64 macht +33 % daraus. So bleibt die Datei bei Foto-Vorschauen am oberen Ende
    /// jeder Stufe unter etwa 21 MB (Vollrauschen: rechnerisch bis rund 50 MB; Notbremse: `grenzeMB` in `html`).
    struct Vorschauprofil {
        var kante: Int
        var qualitaet: Double

        static func fuer(anzahl: Int) -> Vorschauprofil {
            switch anzahl {
            case ..<151:  return Vorschauprofil(kante: 480, qualitaet: 0.70)
            case ..<401:  return Vorschauprofil(kante: 360, qualitaet: 0.62)
            case ..<1001: return Vorschauprofil(kante: 256, qualitaet: 0.55)
            default:      return Vorschauprofil(kante: 192, qualitaet: 0.50)
            }
        }
    }

    /// Grobe Größe der HTML-Datei für die Dialog-Zeile („etwa 8 MB“); je Karte inkl. Base64, gemessen mit Foto-Vorschauen
    /// (Luftbild-Ausschnitte): 480 px ≈ 55 KB, 360 px ≈ 28 KB, 256 px ≈ 13,5 KB, 192 px ≈ 7,5 KB; dazu ~150 KB Vorlage.
    /// Ohne die kopierten Dateien des Pakets (Summe von `Eintrag.groesse` der Datei-Karten).
    static func geschaetzteBytes(karten: Int) -> Int {
        let jeKarte: Double
        switch karten {
        case ..<151:  jeKarte = 55_000
        case ..<401:  jeKarte = 28_000
        case ..<1001: jeKarte = 13_500
        default:      jeKarte = 7_500
        }
        return 150_000 + Int(Double(karten) * jeKarte)
    }

    /// Alles, was der Aufbau des Dokuments braucht (intern; die Tests bauen es direkt).
    struct Auftrag {
        var quellen: [Quelle]
        var aktiv: Int                      // ID der Leinwand, die zuerst erscheint
        var titel: String
        var schrift = Schrift()
        var mitKommentaren = false
        var profil = Vorschauprofil.fuer(anzahl: 0)
        var paketModus = false
        /// Paketmodus: Eintrags-ID → relativer Pfad („dateien/…“) der kopierten Datei.
        var dateiLinks: [Int: String] = [:]
        var farbe: @Sendable (FarbRolle, Int, String?) -> FarbPaar? = { _, _, _ in nil }
        var ordnerAnsicht: @Sendable (Eintrag) -> OrdnerAnsicht? = { _ in nil }
    }

    // MARK: Ausgabe

    struct Zahlen {
        var leinwaende = 0, karten = 0, notizen = 0, mappen = 0, bereiche = 0, verbindungen = 0
        /// Eingebettete Vorschaubilder.
        var vorschauen = 0
        /// Paketmodus: kopierte Dateien; `ohneDatei` = Datei-Karten ohne Kopie (nicht gefunden, nicht kopierbar, Bibliotheksdatei).
        var dateien = 0, ohneDatei = 0
        var bytesIndex = 0, bytesZip = 0
    }

    struct Ergebnis {
        /// Paketmodus: der NEU angelegte Ordner (`<Name>`, bei Namensgleichheit `<Name>-2` …); Einzeldatei: der Zielordner.
        var ordner: URL
        /// Die HTML-Datei zum Öffnen.
        var index: URL
        var zip: URL?
        var zahlen: Zahlen
        /// Ganze deutsche Sätze für die Anzeige nach dem Export; leer = alles wie gewünscht.
        var warnungen: [String]
    }

    enum Fehler: LocalizedError {
        case templateFehlt, platzhalter, keineLeinwand, zuGross(Int), zielFehlt, zuWenigPlatz, zipZuGross
        var errorDescription: String? {
            switch self {
            case .templateFehlt: return "Die Vorlage des HTML-Betrachters fehlt im App-Paket."
            case .platzhalter:   return "Die Vorlage des HTML-Betrachters ist beschädigt (Daten-Platzhalter)."
            case .keineLeinwand: return "Es gibt nichts zu exportieren."
            case .zuGross(let mb): return "Die Datei würde \(mb) MB groß. Bitte weniger Karten wählen."
            case .zielFehlt:     return "Der Zielordner existiert nicht."
            case .zuWenigPlatz:  return "Auf dem Ziellaufwerk ist nicht genug Platz."
            case .zipZuGross:    return "Das ZIP würde größer als 4 GB (oder hätte über 65 000 Dateien)."
            }
        }
    }

    static let platzhalter = "/*__DATEN__*/"
    /// Ordner im Nur-Lesen-Paket. Eine Konstante für Anlegen UND Verlinken, damit beides nie auseinanderläuft
    /// (das bestehende Paket nutzt „Dateien“; auf Linux/ZIP/Webserver zählt die Schreibweise).
    static let dateiOrdner = "dateien"
    static let vorschauGrund: (r: CGFloat, g: CGFloat, b: CGFloat) = (0.941, 0.949, 0.969)   // = --vorschau-grund im Betrachter

    // MARK: Einstieg

    /// Exportiert `quellen` (alle Leinwände, die der Betrachter anbieten soll) nach `ziel` (bestehender Ordner).
    /// - `auswahl`: nur diese Objekte (samt Inhalt ausgewählter Mappen); IDs sind über alle Leinwände eindeutig. Bereiche entfallen,
    ///   Verbindungen bleiben nur, wenn beide Enden dabei sind; ohne Auswahl wird alles exportiert.
    /// - `aktiv`: ID der Leinwand, die zuerst erscheint (Standard: die erste).
    /// - `name`: Name von Ordner/Datei ohne Endung; Standard „Fundus-<Leinwand>-<Datum>_<Uhrzeit>“. Nie wird etwas überschrieben:
    ///   Ist der Name belegt, wird `-2`, `-3` … angehängt (Ordner, `.zip` und `.html` zusammen).
    /// - `vorlage`: nur für Tests; sonst die Vorlage aus dem App-Paket.
    /// Läuft in einem eigenen Task (`.userInitiated`) und reagiert auf `Task.cancel()` (zwischen Dateien, Vorschau-Blöcken und ZIP-Blöcken);
    /// bei Fehler oder Abbruch bleibt nichts Halbfertiges zurück. Wirft `Fehler` oder Dateisystemfehler.
    static func exportiere(_ quellen: [Quelle], aktiv: Int? = nil, auswahl: Set<Auswahl>? = nil, optionen: Optionen = Optionen(),
                           darstellung: Darstellung = Darstellung(), nach ziel: URL, name: String? = nil,
                           vorlage: String? = nil) async throws -> Ergebnis {
        try Task.checkCancellation()
        let arbeit = Task.detached(priority: .userInitiated) {
            try erzeuge(quellen, aktiv: aktiv, auswahl: auswahl, optionen: optionen, darstellung: darstellung,
                        ziel: ziel, name: name, vorlage: vorlage)
        }
        return try await withTaskCancellationHandler { try await arbeit.value } onCancel: { arbeit.cancel() }
    }

    /// Beschränkt eine Leinwand auf `auswahl` samt Inhalt ausgewählter Mappen. Karten/Notizen, deren Mappe nicht dabei ist, liegen
    /// danach frei; Bereiche entfallen; Verbindungen nur zwischen übernommenen Objekten. nil = nichts übrig.
    static func filtere(_ q: Quelle, auswahl: Set<Auswahl>) -> Quelle? {
        let mappen = Set(q.inhalt.ordner.map(\.id).filter { auswahl.contains(.ordner($0)) })
        func drin(_ m: Int?) -> Bool { m.map(mappen.contains) ?? false }
        var c = q.inhalt
        c.ordner = c.ordner.filter { mappen.contains($0.id) }
        c.eintraege = c.eintraege.filter { auswahl.contains(.karte($0.id)) || drin($0.ordnerID) }
        c.notizen = c.notizen.filter { auswahl.contains(.notiz($0.id)) || drin($0.ordnerID) }
        for i in c.eintraege.indices where !drin(c.eintraege[i].ordnerID) { c.eintraege[i].ordnerID = nil }
        for i in c.notizen.indices where !drin(c.notizen[i].ordnerID) { c.notizen[i].ordnerID = nil }
        c.rahmen = []
        var uebrig = Set<Auswahl>()
        c.eintraege.forEach { uebrig.insert(.karte($0.id)) }
        c.notizen.forEach { uebrig.insert(.notiz($0.id)) }
        c.ordner.forEach { uebrig.insert(.ordner($0.id)) }
        c.verbindungen = c.verbindungen.filter { uebrig.contains($0.von) && uebrig.contains($0.nach) }
        let r = Quelle(info: q.info, inhalt: c, vorschauOrdner: q.vorschauOrdner)
        return r.leer ? nil : r
    }

    private static func erzeuge(_ alle: [Quelle], aktiv: Int?, auswahl: Set<Auswahl>?, optionen o: Optionen, darstellung d: Darstellung,
                                ziel: URL, name: String?, vorlage: String?) throws -> Ergebnis {
        let fm = FileManager.default
        var istOrdner: ObjCBool = false
        guard fm.fileExists(atPath: ziel.path, isDirectory: &istOrdner), istOrdner.boolValue else { throw Fehler.zielFehlt }
        let quellen = auswahl.map { a in alle.compactMap { filtere($0, auswahl: a) } } ?? alle
        guard quellen.contains(where: { !$0.leer }) else { throw Fehler.keineLeinwand }
        let karten = quellen.flatMap { $0.inhalt.eintraege }
        let titel = quellen.count == 1 ? quellen[0].info.name : "Fundus"
        var a = Auftrag(quellen: quellen, aktiv: aktiv.flatMap { id in quellen.contains { $0.info.id == id } ? id : nil } ?? quellen[0].info.id,
                        titel: titel, schrift: d.schrift, mitKommentaren: o.mitKommentaren, profil: .fuer(anzahl: karten.count),
                        farbe: d.farbe, ordnerAnsicht: d.ordnerAnsicht)
        let vorlage = try vorlage ?? template()
        guard vorlage.components(separatedBy: platzhalter).count == 2 else { throw Fehler.platzhalter }     // vor dem Kopieren, nicht erst danach
        try Task.checkCancellation()

        var zahlen = Zahlen(leinwaende: quellen.count, karten: karten.count,
                            notizen: quellen.reduce(0) { $0 + $1.inhalt.notizen.count }, mappen: quellen.reduce(0) { $0 + $1.inhalt.ordner.count },
                            bereiche: quellen.reduce(0) { $0 + $1.inhalt.rahmen.count }, verbindungen: quellen.reduce(0) { $0 + $1.inhalt.verbindungen.count })
        var warnungen: [String] = []
        let basis = plattformsicher(name ?? dateiname(leinwand: titel, endung: nil))

        if o.modus == .einzeldatei {
            let datei = ziel.appendingPathComponent(try freierName(in: ziel, basis: basis, endungen: [".html"]) + ".html")
            let h = try html(a, template: vorlage)
            try Task.checkCancellation()
            try h.daten.write(to: datei, options: .atomic)
            zahlen.vorschauen = h.statistik.vorschauen
            zahlen.bytesIndex = h.daten.count
            if o.alsZip { warnungen.append("Ein ZIP gibt es nur für das Paket (Ordner mit Dateien); die einzelne HTML-Datei wurde ohne ZIP gespeichert.") }
            warnungen += warnungenFuer(h.statistik, ordnerVerweise: [])
            return Ergebnis(ordner: ziel, index: datei, zip: nil, zahlen: zahlen, warnungen: warnungen)
        }

        let ordnerName = try freierName(in: ziel, basis: basis, endungen: o.alsZip ? ["", ".zip"] : [""])
        let ordner = ziel.appendingPathComponent(ordnerName, isDirectory: true)
        try fm.createDirectory(at: ordner, withIntermediateDirectories: false)
        do {
            let kopie = try kopiereDateien(karten, nach: ordner)
            a.paketModus = true
            a.dateiLinks = kopie.links
            let h = try html(a, template: vorlage)
            try Task.checkCancellation()
            let index = ordner.appendingPathComponent("index.html")
            try h.daten.write(to: index, options: .atomic)
            zahlen.vorschauen = h.statistik.vorschauen
            zahlen.dateien = kopie.kopiert
            zahlen.ohneDatei = kopie.fehlend.count + kopie.bibliothek.count
            zahlen.bytesIndex = h.daten.count
            warnungen += kopie.warnungen
            warnungen += warnungenFuer(h.statistik, ordnerVerweise: karten.filter(\.istOrdnerRef))

            var zip: URL?
            if o.alsZip {
                let zipDatei = ziel.appendingPathComponent(ordnerName + ".zip")
                do {
                    let z = try zippe(ordner, nach: zipDatei)
                    zip = zipDatei
                    zahlen.bytesZip = z.bytes
                    if z.ausgelassen > 0 { warnungen.append("Im ZIP fehlen \(z.ausgelassen) symbolische Verknüpfung(en) aus kopierten Paketen; der Ordner ist vollständig.") }
                } catch let abbruch as CancellationError {
                    throw abbruch
                } catch {
                    warnungen.append("Das ZIP wurde nicht erstellt (\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)). Den Ordner kannst du selbst komprimieren.")
                }
            }
            return Ergebnis(ordner: ordner, index: index, zip: zip, zahlen: zahlen, warnungen: warnungen)
        } catch {
            try? fm.removeItem(at: ordner)
            throw error
        }
    }

    /// Erster freier Name `basis`, `basis-2` … : Weder Ordner noch Datei mit einer der Endungen (`""` = ohne) gleichen Namens existiert.
    private static func freierName(in ziel: URL, basis: String, endungen: [String]) throws -> String {
        let fm = FileManager.default
        for n in 1...100 {
            let kandidat = n == 1 ? basis : "\(basis)-\(n)"
            if !endungen.contains(where: { fm.fileExists(atPath: ziel.appendingPathComponent(kandidat + $0).path) }) { return kandidat }
        }
        throw CocoaError(.fileWriteFileExists)      // nie in einen fremden Ordner hineinschreiben
    }

    private static func warnungenFuer(_ s: Statistik, ordnerVerweise: [Eintrag]) -> [String] {
        var w: [String] = []
        if s.ohneVorschau > 0 { w.append("\(s.ohneVorschau) Vorschaubild(er) waren nicht lesbar; der Betrachter zeigt dort ein Symbol.") }
        if !ordnerVerweise.isEmpty {
            w.append("Ordner-Verweise werden nicht kopiert, der Betrachter zeigt nur die Namen darin (\(ordnerVerweise.count)): \(aufzaehlung(ordnerVerweise)).")
        }
        return w
    }

    private static func aufzaehlung(_ e: [Eintrag]) -> String {
        e.prefix(3).map(\.name).joined(separator: ", ") + (e.count > 3 ? " und \(e.count - 3) weitere" : "")
    }

    // MARK: Dokument

    struct Statistik { var vorschauen = 0, ohneVorschau = 0 }

    /// Vollständige HTML-Datei (UTF-8). Wirft `Fehler`; `Task.checkCancellation` zwischen den Leinwänden.
    static func html(_ a: Auftrag, template: String, grenzeMB: Int = 120) throws -> (daten: Data, statistik: Statistik) {
        let j = try erzeugeJSON(a, lesbar: false)
        guard j.daten.count < grenzeMB * 1_048_576 else { throw Fehler.zuGross(j.daten.count / 1_048_576) }
        return (try einbetten(skriptSicher(j.daten), in: template), j.statistik)
    }

    /// Das JSON-Dokument (Schema v1). `lesbar` = eingerückt + sortierte Schlüssel (nur für Menschen/Tests).
    static func json(_ a: Auftrag, lesbar: Bool) throws -> Data { try erzeugeJSON(a, lesbar: lesbar).daten }

    private static func erzeugeJSON(_ a: Auftrag, lesbar: Bool) throws -> (daten: Data, statistik: Statistik) {
        guard !a.quellen.isEmpty else { throw Fehler.keineLeinwand }
        var boards: [J.Board] = []
        var st = Statistik()
        for q in a.quellen {
            try Task.checkCancellation()
            boards.append(try baue(q, a, &st))
        }
        let dok = J.Dokument(erstellt: ISO8601DateFormatter().string(from: Date()),
                             app: appName(), titel: a.titel, modus: a.paketModus ? "paket" : "datei",
                             optionen: .init(kommentare: a.mitKommentaren),
                             schrift: a.schrift, aktiv: a.aktiv, boards: boards)
        let enc = JSONEncoder()
        enc.outputFormatting = lesbar ? [.withoutEscapingSlashes, .sortedKeys, .prettyPrinted] : [.withoutEscapingSlashes]
        return (try enc.encode(dok), st)
    }

    private static func appName() -> String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "FUNDUS" + (v.map { " \($0)" } ?? "")
    }

    // MARK: Einbetten (Sicherheit!)

    /// Macht das JSON in einem `<script type="application/json">` ungefährlich: `<`, `>`, `&` als
    /// \uXXXX (verhindert `</script>`, `<!--`, `<script`), dazu U+2028/2029 (in älteren Engines
    /// Zeilenende in JS-Strings). Gültig, weil diese Zeichen in JSON nur innerhalb von Strings vorkommen.
    static func skriptSicher(_ json: Data) -> Data {
        var aus = Data()
        aus.reserveCapacity(json.count + json.count / 50)
        json.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            let n = b.count
            var i = 0, start = 0
            func ersetze(_ laenge: Int, durch s: StaticString) {
                if i > start { aus.append(b.baseAddress!.assumingMemoryBound(to: UInt8.self) + start, count: i - start) }
                aus.append(s.utf8Start, count: s.utf8CodeUnitCount)
                i += laenge; start = i
            }
            while i < n {
                switch b[i] {
                case 0x3C: ersetze(1, durch: "\\u003c")
                case 0x3E: ersetze(1, durch: "\\u003e")
                case 0x26: ersetze(1, durch: "\\u0026")
                case 0xE2 where i + 2 < n && b[i + 1] == 0x80 && b[i + 2] == 0xA8: ersetze(3, durch: "\\u2028")
                case 0xE2 where i + 2 < n && b[i + 1] == 0x80 && b[i + 2] == 0xA9: ersetze(3, durch: "\\u2029")
                default: i += 1
                }
            }
            if n > start { aus.append(b.baseAddress!.assumingMemoryBound(to: UInt8.self) + start, count: n - start) }
        }
        return aus
    }

    /// Platzhalter muss GENAU einmal vorkommen – sonst wäre die Vorlage defekt.
    static func einbetten(_ json: Data, in template: String) throws -> Data {
        let teile = template.components(separatedBy: platzhalter)
        guard teile.count == 2 else { throw Fehler.platzhalter }
        var d = Data(teile[0].utf8)
        d.append(json)
        d.append(Data(teile[1].utf8))
        return d
    }

    /// Die Vorlage liegt als Ressource im App-Paket (`Fundus/Speicher/viewer-template.html`, xcodegen nimmt sie automatisch auf).
    static func template(bundle: Bundle = .main) throws -> String {
        guard let u = bundle.url(forResource: "viewer-template", withExtension: "html"),
              let s = try? String(contentsOf: u, encoding: .utf8) else { throw Fehler.templateFehlt }
        return s
    }

    /// Namensvorschlag: „Fundus-<Leinwand>-2026-12-19_1830.html“ (wie Bild/PDF-Export). `endung: nil` = Ordnername fürs Paket.
    static func dateiname(leinwand: String, endung: String? = "html") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")      // sonst Ziffern/Kalender des Systems (z. B. buddhistisches Jahr)
        f.dateFormat = "yyyy-MM-dd_HHmm"
        let basis = plattformsicher("Fundus-\(leinwand)-\(f.string(from: Date()))")
        return endung.map { basis + "." + $0 } ?? basis
    }

    // MARK: Aufbereitung einer Leinwand

    private static func baue(_ q: Quelle, _ a: Auftrag, _ st: inout Statistik) throws -> J.Board {
        let c = q.inhalt
        let bilder = try vorschauBilder(c.eintraege, ordner: q.vorschauOrdner, profil: a.profil)

        func farbe(_ rolle: FarbRolle, _ index: Int, _ hex: String?) -> (String?, String?) {
            let p = a.farbe(rolle, index, hex)
            return (p?.hell, p?.dunkel)
        }
        func zeiger(_ s: Auswahl) -> J.Ref {
            J.Ref(art: ["karte", "notiz", "mappe"][s.art], id: s.kennung)
        }

        let karten = c.eintraege.enumerated().map { i, e -> J.Karte in
            let eigeneFarbe = e.farbhex.map { ($0, $0) }
            var k = J.Karte(id: e.id, name: e.name, kategorie: e.kategorie.rawValue, endung: e.endung,
                            groesse: e.groesse > 0 ? e.groesse : nil,
                            x: r(e.x), y: r(e.y), breite: r(e.breite), hoehe: r(e.hoehe))
            k.mappe = e.ordnerID
            k.tags = e.tagListe.isEmpty ? nil : e.tagListe
            k.kommentar = (a.mitKommentaren && !e.kommentar.isEmpty) ? e.kommentar : nil
            k.symbol = e.symbol.isEmpty ? nil : e.symbol
            k.farbHell = eigeneFarbe?.0; k.farbDunkel = eigeneFarbe?.1
            k.defekt = e.defekt ? true : nil
            if e.istWeblink {
                if let u = e.webURL, ["http", "https"].contains(u.scheme?.lowercased() ?? "") { k.url = ohneZugangsdaten(u) }
            } else {
                k.datei = a.dateiLinks[e.id]
            }
            if let b = bilder[i] {
                k.vorschau = b.uri
                k.vorschauMass = [b.breite, b.hoehe]
                k.vorschauArt = e.istWeblink ? ((e.vorschau ?? "").hasPrefix("linkbild") ? "banner" : "icon") : "bild"
                st.vorschauen += 1
            } else if !(e.vorschau ?? "").isEmpty {
                st.ohneVorschau += 1
            }
            if e.istOrdnerRef, let ansicht = a.ordnerAnsicht(e) {
                k.inhalt = .init(anzahl: ansicht.anzahl, eintraege: ansicht.namen.prefix(40).map { .init(name: $0.name, ordner: $0.istOrdner ? true : nil) })
            }
            return k
        }

        let mappen = c.ordner.map { m -> J.Mappe in
            let f = farbe(.objekt, m.farbe, m.farbhex)
            return J.Mappe(id: m.id, name: m.name, x: r(m.x), y: r(m.y), breite: r(m.breite), hoehe: r(m.hoehe),
                           eingeklappt: m.eingeklappt, farbe: m.farbe, farbHell: f.0, farbDunkel: f.1,
                           symbol: m.symbol.isEmpty ? nil : m.symbol)
        }
        let notizen = c.notizen.map { n -> J.Notiz in
            let f = farbe(n.zettel ? .objekt : .text, n.farbe, n.farbhex)
            return J.Notiz(id: n.id, text: n.text, x: r(n.x), y: r(n.y), breite: r(n.breite), hoehe: r(n.hoehe),
                           stil: n.stil, zettel: n.zettel, farbe: n.farbe, farbHell: f.0, farbDunkel: f.1,
                           mappe: n.ordnerID, symbol: n.symbol.isEmpty ? nil : n.symbol)
        }
        let bereiche = c.rahmen.sorted { ($0.reihenfolge, $0.id) < ($1.reihenfolge, $1.id) }.map { b -> J.Bereich in
            let f = farbe(.objekt, b.farbe, nil)
            return J.Bereich(id: b.id, name: b.name, x: r(b.x), y: r(b.y), breite: r(b.breite), hoehe: r(b.hoehe),
                             farbe: b.farbe, farbHell: f.0, farbDunkel: f.1, reihenfolge: b.reihenfolge)
        }
        let verbindungen = c.verbindungen.map {
            J.Verbindung(id: $0.id, von: zeiger($0.von), nach: zeiger($0.nach), label: $0.label.isEmpty ? nil : $0.label)
        }
        return J.Board(id: q.info.id, name: q.info.name, kamera: .init(zoom: r(c.zoom, 1000), x: r(c.schwenkX), y: r(c.schwenkY)),
                       bereiche: bereiche, mappen: mappen, karten: karten, notizen: notizen, verbindungen: verbindungen)
    }

    private static func r(_ d: Double, _ f: Double = 10) -> Double { (d * f).rounded() / f }

    /// Die Adresse einer Link-Karte ohne `benutzer:passwort@` (die Karte zeigt nur den Host, im Paket stünde sie lesbar im JSON und im Link).
    /// Pfad, Query und Fragment bleiben unverändert: Ein Token darin ist von außen nicht zu erkennen (siehe p5-html.md). nil, wenn sich die
    /// Adresse nicht bereinigen lässt – dann steht gar keine im Paket statt einer mit Zugangsdaten.
    static func ohneZugangsdaten(_ u: URL) -> String? {
        guard var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return nil }
        guard c.user != nil || c.password != nil else { return u.absoluteString }
        c.user = nil; c.password = nil
        return c.string
    }

    // MARK: Vorschaubilder

    struct Bild { var uri: String; var breite: Int; var hoehe: Int }

    /// Ergebnisfach für `concurrentPerform`: jeder Durchlauf schreibt in einen eigenen Platz, das Schloss schützt nur das Array selbst.
    private final class Fach: @unchecked Sendable {
        private var bilder: [Bild?], schloss = NSLock()
        init(_ anzahl: Int) { bilder = Array(repeating: nil, count: anzahl) }
        func setze(_ i: Int, _ b: Bild?) { schloss.lock(); bilder[i] = b; schloss.unlock() }
        var alle: [Bild?] { schloss.lock(); defer { schloss.unlock() }; return bilder }
    }

    /// Vorschauen parallel verkleinern (in Blöcken zu 64, dazwischen Abbruchprüfung); Ergebnis liegt index-gleich zu `eintraege`
    /// (nil = keine oder nicht lesbare Vorschau).
    static func vorschauBilder(_ eintraege: [Eintrag], ordner: URL?, profil: Vorschauprofil) throws -> [Bild?] {
        guard let ordner else { return [Bild?](repeating: nil, count: eintraege.count) }
        let fach = Fach(eintraege.count)
        for start in stride(from: 0, to: eintraege.count, by: 64) {
            try Task.checkCancellation()
            DispatchQueue.concurrentPerform(iterations: min(64, eintraege.count - start)) { j in
                let i = start + j
                guard let name = eintraege[i].vorschau, !name.isEmpty else { return }
                let datei = ordner.appendingPathComponent((name as NSString).lastPathComponent)   // kein „../“
                autoreleasepool {
                    fach.setze(i, bild(datei, maxKante: profil.kante, qualitaet: profil.qualitaet,
                                       icon: eintraege[i].istWeblink && !name.hasPrefix("linkbild")))
                }
            }
        }
        return fach.alle
    }

    /// Verkleinert auf `maxKante`, legt Transparenz auf den Vorschau-Grund (sonst wird JPEG schwarz),
    /// wandelt nach sRGB und kodiert als JPEG (Icons ≤ 128 px bleiben verlustfreie PNGs mit Alpha).
    /// Metadaten (EXIF/GPS/ICC des Originals) landen NICHT im Ergebnis: es wird neu aus Pixeln kodiert.
    static func bild(_ datei: URL, maxKante: Int, qualitaet: Double, icon: Bool = false) -> Bild? {
        guard let quelle = CGImageSourceCreateWithURL(datei as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opt: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,     // EXIF-Drehung anwenden
            kCGImageSourceThumbnailMaxPixelSize: maxKante,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let klein = CGImageSourceCreateThumbnailAtIndex(quelle, 0, opt as CFDictionary),
              klein.width > 0, klein.height > 0,
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = klein.width, h = klein.height
        let alsPNG = icon && max(w, h) <= 128
        let info = alsPNG ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: info) else { return nil }
        let flaeche = CGRect(x: 0, y: 0, width: w, height: h)
        if !alsPNG {
            ctx.setFillColor(CGColor(colorSpace: sRGB, components: [vorschauGrund.r, vorschauGrund.g, vorschauGrund.b, 1])!)
            ctx.fill(flaeche)
        }
        ctx.interpolationQuality = .high
        ctx.draw(klein, in: flaeche)
        guard let flach = ctx.makeImage() else { return nil }

        let daten = NSMutableData()
        let typ = (alsPNG ? UTType.png : UTType.jpeg).identifier as CFString
        guard let ziel = CGImageDestinationCreateWithData(daten, typ, 1, nil) else { return nil }
        let props: [CFString: Any] = alsPNG ? [:] : [kCGImageDestinationLossyCompressionQuality: qualitaet]
        CGImageDestinationAddImage(ziel, flach, props as CFDictionary)
        guard CGImageDestinationFinalize(ziel) else { return nil }
        let mime = alsPNG ? "image/png" : "image/jpeg"
        return Bild(uri: "data:\(mime);base64," + (daten as Data).base64EncodedString(), breite: w, hoehe: h)
    }

    // MARK: Paketmodus (Dateien kopieren)

    /// Windows (ZIP-Entpacker, SMB-Laufwerke) verbietet `< > : " / \ | ? *`, Steuerzeichen und abschließende Punkte/Leerzeichen,
    /// macOS erlaubt sie. Ohne Ersetzen liefe ein Paket auf dem Rechner der Empfänger:innen ins Leere (Link ≠ entpackter Name).
    /// Nicht abgedeckt: reservierte Windows-Namen (CON, NUL, COM1 …) und Namen über 255 Zeichen (die Kopie scheitert dann
    /// und die Karte erscheint unter „ohne Datei“).
    static func plattformsicher(_ name: String) -> String {
        let verboten = Set("<>:\"/\\|?*".unicodeScalars)
        var s = String(String.UnicodeScalarView(name.unicodeScalars.map { verboten.contains($0) || $0.value < 32 ? "_" : $0 }))
        while let l = s.last, l == "." || l == " " { s.removeLast() }
        return s.isEmpty ? "Datei" : s
    }

    /// Dateien der FUNDUS-Bibliothek (Datenbank samt -wal/-shm/-journal, `Fundus.lock`, `Fundus.db.vor-1.3`, Konfliktkopien
    /// wie „Fundus (conflicted copy …).db“) gehören nie in ein Paket: Sie enthalten ALLE Leinwände, Pfade und Kommentare.
    /// Nur nach Namen, nicht der ganze Sammlungsordner: darin liegt auch Erfasstes aus dem Web, das mitkopiert werden darf.
    static func istBibliotheksdatei(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("fundus") && (n.contains(".db") || n.hasSuffix(".lock"))
    }

    /// Kopiert mit den Bytes des Zielnamens, wie sie sind. Foundation (`copyItem`, `URL.path`) zerlegt Namen beim Anlegen immer
    /// zu NFD (geprüft: Datei und Link wären sonst verschieden); `copyfile(3)` mit dem NFC-String lässt sie unverändert.
    /// Nur Inhalt (und Rechte der Quelle), kein `COPYFILE_STAT`/`XATTR`: Sonst käme auch der Finder-Schutz „Gesperrt“ (`uchg`) mit
    /// ins Paket – es ließe sich dann nicht mehr löschen (auch nicht der halbfertige Ordner bei Abbruch) – und Download-Adresse
    /// (`kMDItemWhereFroms`) und Finder-Kommentare stünden im Paket.
    /// Nie etwas überschreiben: `COPYFILE_EXCL` hält Dateien auf, einen vorhandenen Ordner legte `copyfile` aber eine Ebene tiefer an (geprüft).
    /// Verknüpfungen: Die Karte selbst darf eine sein (`resolvingSymlinksInPath`: sonst scheitert `copyfile` mit EBADF), in einem kopierten Paket
    /// werden sie NICHT verfolgt (`COPYFILE_NOFOLLOW_SRC`; sonst käme der Inhalt von Zielen außerhalb ins Paket, und eine kaputte Verknüpfung
    /// ließe die ganze Kopie scheitern) und danach entfernt – sie zeigten im Paket ins Leere. Liefert 0 oder `errno`.
    private static func kopiere(_ von: URL, nach ziel: String) -> Int32 {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: ziel) else { return EEXIST }
        let fehler = von.resolvingSymlinksInPath().withUnsafeFileSystemRepresentation { quelle -> Int32 in
            guard let quelle else { return EINVAL }
            let flags = COPYFILE_DATA | COPYFILE_EXCL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW_SRC
            return ziel.withCString { copyfile(quelle, $0, nil, copyfile_flags_t(flags)) == 0 ? 0 : errno }
        }
        if fehler != 0 { try? fm.removeItem(atPath: ziel) }       // Rest einer abgebrochenen Kopie
        return fehler
    }

    /// Löscht alle Verknüpfungen unterhalb von `pfad` (eine kopierte Datei oder ein kopiertes Paket) und zählt sie.
    private static func entferneVerknuepfungen(in pfad: String) -> Int {
        let fm = FileManager.default
        guard let it = fm.enumerator(at: URL(fileURLWithPath: pfad), includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return 0 }
        var n = 0
        for case let u as URL in it where (try? u.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            if (try? fm.removeItem(at: u)) != nil { n += 1 }
        }
        return n
    }

    struct Kopie {
        var links: [Int: String] = [:]
        var fehlend: [Eintrag] = []         // Datei nicht gefunden oder nicht kopierbar
        var bibliothek: [Eintrag] = []      // Bibliotheksdatei, bewusst nicht kopiert
        var verknuepfungen = 0              // Verknüpfungen in kopierten Paketen, bewusst nicht übernommen
        var kopiert = 0

        var warnungen: [String] {
            var w: [String] = []
            if !fehlend.isEmpty { w.append("Karten ohne Datei im Paket, weil sie nicht gefunden oder nicht kopiert werden konnten (\(fehlend.count)): \(HTMLExport.aufzaehlung(fehlend)).") }
            if !bibliothek.isEmpty { w.append("Dateien der FUNDUS-Bibliothek werden nie in ein Paket kopiert (\(bibliothek.count)): \(HTMLExport.aufzaehlung(bibliothek)).") }
            if verknuepfungen > 0 { w.append("In kopierten Paketen wurden \(verknuepfungen) symbolische Verknüpfung(en) nicht übernommen (sie zeigten auf Dateien außerhalb des Pakets).") }
            return w
        }
    }

    /// Kopiert die referenzierten Dateien nach `<wurzel>/dateien/` und liefert Eintrags-ID → relativer Pfad. Dateinamen werden
    /// NFC-normalisiert (macOS speichert Umlaute oft zerlegt/NFD – auf Windows/Linux/ZIP würden Links sonst ins Leere laufen) und
    /// so auch auf die Platte geschrieben (`kopiere`), plattformsicher gemacht und bei Dubletten durchnummeriert (name-2.pdf).
    /// Mehrere Karten mit demselben Pfad teilen sich eine Kopie. Ordner-Verweise (`ordnerExtern`) werden nie kopiert: Ein
    /// verwiesener Ordner kann Gigabyte groß sein; der Betrachter zeigt die Namen darin.
    static func kopiereDateien(_ eintraege: [Eintrag], nach wurzel: URL) throws -> Kopie {
        let fm = FileManager.default
        let ziel = wurzel.appendingPathComponent(dateiOrdner, isDirectory: true)
        try fm.createDirectory(at: ziel, withIntermediateDirectories: true)
        var benutzt = Set<String>()
        var bekannt: [String: String] = [:]
        var k = Kopie()
        for e in eintraege where e.istDatei {
            try Task.checkCancellation()
            if let link = bekannt[e.pfad] { k.links[e.id] = link; continue }
            let original = e.url.lastPathComponent
            if istBibliotheksdatei(original) { k.bibliothek.append(e); continue }
            guard fm.fileExists(atPath: e.pfad) else { k.fehlend.append(e); continue }
            let name = Paket.eindeutig(plattformsicher(original.precomposedStringWithCanonicalMapping), benutzt: &benutzt)
            switch kopiere(e.url, nach: ziel.path + "/" + name) {      // String statt URL: `URL.path` würde den Namen zerlegen
            case 0:
                bekannt[e.pfad] = dateiOrdner + "/" + name
                k.links[e.id] = bekannt[e.pfad]
                k.kopiert += 1
                k.verknuepfungen += entferneVerknuepfungen(in: ziel.path + "/" + name)
            case ENOSPC, EDQUOT: throw Fehler.zuWenigPlatz
            default: k.fehlend.append(e)
            }
        }
        return k
    }
}

// MARK: - JSON-Modell (Schema v1) – Feldnamen = Vertrag mit dem Betrachter

private enum J {
    struct Dokument: Encodable {
        var format = "fundus-leinwand"
        var version = 1
        var erstellt: String
        var app: String
        var titel: String
        var modus: String
        var optionen: Optionen
        var schrift: HTMLExport.Schrift
        var aktiv: Int
        var boards: [Board]
    }
    struct Optionen: Encodable { var kommentare: Bool }
    struct Kamera: Encodable { var zoom: Double; var x: Double; var y: Double }
    struct Ref: Encodable { var art: String; var id: Int }

    struct Board: Encodable {
        var id: Int; var name: String; var kamera: Kamera
        var bereiche: [Bereich]; var mappen: [Mappe]; var karten: [Karte]; var notizen: [Notiz]; var verbindungen: [Verbindung]
    }
    struct Bereich: Encodable {
        var id: Int; var name: String; var x, y, breite, hoehe: Double
        var farbe: Int; var farbHell: String?; var farbDunkel: String?; var reihenfolge: Int
    }
    struct Mappe: Encodable {
        var id: Int; var name: String; var x, y, breite, hoehe: Double; var eingeklappt: Bool
        var farbe: Int; var farbHell: String?; var farbDunkel: String?; var symbol: String?
    }
    struct Karte: Encodable {
        var id: Int; var name: String; var kategorie: String; var endung: String; var groesse: Int?
        var x, y, breite, hoehe: Double
        var mappe: Int?; var tags: [String]?; var kommentar: String?; var symbol: String?
        var farbHell: String?; var farbDunkel: String?; var defekt: Bool?
        var url: String?; var datei: String?
        var vorschau: String?; var vorschauMass: [Int]?; var vorschauArt: String?
        var inhalt: Inhalt?
        struct Inhalt: Encodable { var anzahl: Int; var eintraege: [Zeile] }
        struct Zeile: Encodable { var name: String; var ordner: Bool? }
    }
    struct Notiz: Encodable {
        var id: Int; var text: String; var x, y, breite, hoehe: Double
        var stil: Int; var zettel: Bool
        var farbe: Int; var farbHell: String?; var farbDunkel: String?
        var mappe: Int?; var symbol: String?
    }
    struct Verbindung: Encodable { var id: Int; var von: Ref; var nach: Ref; var label: String? }
}
