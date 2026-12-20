import Foundation
import Accelerate
import CryptoKit

/// Reine Funktionen der Bedeutungssuche (Paket 3): Texte, Hash, Vektorformat, Ähnlichkeit, Fusion.
/// Ohne NaturalLanguage und ohne Datenbank, darum direkt testbar. Vektoren: Float32, L2-normiert;
/// Ablage als BLOB (dim × 4 Byte, Little Endian = Speicherabbild).
enum Semantik {
    /// Zeichen des Textanfangs je Karte. Das System-Modell liest ohnehin nur 256 Token (≈ 570 Zeichen Deutsch);
    /// 300 maß sich besser als 400 (mehr Text verwässert Name und Tags).
    static let textBudget = 300
    /// Höchstlänge je Feld des Kopfes (Name, Tags, Kommentar).
    static let feldGrenze = 120
    /// Karten je Abgleichseite. Eine Seite belegt die Ablage ≈ 0,1 ms plus ≈ 0,2 ms je MB Volltext der Karten darauf (SQLite liest den
    /// ganzen Wert, auch wenn nur 2000 Zeichen gebraucht werden): 10 Karten mit zusammen ≤ 100 MB Text bleiben unter 20 ms.
    static let seitenGroesse = 10
    /// Länge der beiden Ranglisten (Bedeutung, Wörter), die der Hybrid zusammenführt.
    static let listenLaenge = 50
    /// Version des Rezepts „Kartenvektor = Mittel aus Kopf- und Kopf+Text-Einbettung“. Steckt in der Modellkennung:
    /// Ändert sich das Rezept, gelten alle gespeicherten Vektoren als veraltet und werden im Hintergrund ersetzt.
    static let rezept = 1

    // MARK: Karte → Einbettungstexte, Hash, Abgleich

    /// `kopf` = Name (ohne Endung) · Tags · Kommentar; `voll` = Kopf + Textanfang. Der Kartenvektor ist das Mittel beider
    /// Einbettungen (der Kopf zählt doppelt): Das rettet Anfragen, die den TITEL umschreiben, ohne Inhaltsanfragen zu verschlechtern.
    struct Texte: Sendable, Equatable { let kopf: String, voll: String }

    /// `inhalt` ist der Volltext der Karte; `AppModell.anreichern` stellt ihm die Tag-Zeile voran, die hier abgeschnitten wird
    /// (Tags zählen sonst doppelt). `endung` = Dateiendung der Karte: nur sie wird vom Namen entfernt (Weblinks heißen „dwbkd.de“).
    static func einbettungsTexte(name: String, endung: String = "", tags: String, kommentar: String, inhalt: String) -> Texte {
        let tagZeile = tags.isEmpty ? "" : tags + "\n"
        let rumpf = inhalt.hasPrefix(tagZeile) ? inhalt.dropFirst(tagZeile.count) : inhalt[...]
        let kopf = [kurz(ohneEndung(name, endung), feldGrenze), kurz(tags, feldGrenze), kurz(kommentar, feldGrenze)]
            .filter { !$0.isEmpty }.joined(separator: ". ")
        let text = kurz(rumpf, textBudget)
        return Texte(kopf: kopf, voll: text.isEmpty ? kopf : kopf.isEmpty ? text : kopf + ". " + text)
    }

    static func ohneEndung(_ name: String, _ endung: String) -> String {
        guard !endung.isEmpty, let r = name.range(of: "." + endung, options: [.caseInsensitive, .backwards, .anchored]),
              r.lowerBound > name.startIndex else { return name }
        return String(name[..<r.lowerBound])
    }

    /// Leerraum-Läufe (PDF-Zeilenumbrüche) zusammenfassen und kürzen; vorher grob beschneiden, damit Riesentexte nichts kosten.
    private static func kurz<S: StringProtocol>(_ s: S, _ n: Int) -> String {
        String(s.prefix(n * 4).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(n))
    }

    /// Karten ohne verwertbaren Text (IMG_0231.jpg, Screenshot 2024-05-12 …, leere Dokumente) bekommen KEINEN Vektor: Gemessen
    /// belegten 15 solcher Karten neben 28 echten 16 % der Top-3-Plätze. Regel: mindestens 3 Wörter mit je ≥ 3 Buchstaben.
    /// Solche Karten bleiben über die Volltextsuche auffindbar.
    static func einbettbar(_ t: Texte) -> Bool {
        t.voll.split(whereSeparator: { !$0.isLetter }).filter { $0.count >= 3 }.count >= 3
    }

    /// Stabiler Hash des Einbettungstextes: die ersten 8 Byte von SHA-256 als 16 Hexzeichen. NICHT `hashValue`/`Hasher`
    /// (je Prozessstart zufällig, alles wäre bei jedem Start „veraltet“).
    static func quellHash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    enum Bedarf: Sendable, Equatable {
        case aktuell      // Vektor passt zu Modell und Text
        case neu          // einbettbar, aber Vektor fehlt, ist veraltet (Text/Tags/Kommentar) oder stammt von einem anderen Modell
        case entfernen    // nicht (mehr) einbettbar, hat aber noch einen Vektor
        case keiner       // nicht einbettbar, kein Vektor
    }

    /// Was mit einer Karte zu tun ist, samt den Texten und dem Hash (für die Einbettung). Rein: dieselbe Entscheidung gilt
    /// für den seitenweisen Abgleich und für die Einzelkarte.
    static func pruefe(_ z: Kartenzeile, modell: String) -> (bedarf: Bedarf, texte: Texte, hash: String) {
        let t = einbettungsTexte(name: z.name, endung: z.endung, tags: z.tags, kommentar: z.kommentar, inhalt: z.inhalt)
        guard einbettbar(t) else { return (z.modell == nil ? .keiner : .entfernen, t, "") }
        let h = quellHash(t.voll)
        return (z.modell == modell && z.quellhash == h ? .aktuell : .neu, t, h)
    }

    /// Eine Karte, wie der Abgleich sie liest: die Textfelder plus der gespeicherte Vektorstand (nil = kein Vektor).
    struct Kartenzeile: Sendable, Equatable {
        let id: Int
        let name: String, endung: String, tags: String, kommentar: String
        let inhalt: String           // Anfang des Volltexts (höchstens 2000 Zeichen)
        let modell: String?, quellhash: String?
    }

    // MARK: Drosselung

    /// Faktor auf die Pause zwischen zwei Karten: ×4 im Energiesparmodus, ×8 ab `thermalState` serious; beides zusammen multipliziert sich.
    static func pausenFaktor(energiesparmodus: Bool, thermisch: ProcessInfo.ThermalState) -> Int {
        (energiesparmodus ? 4 : 1) * (thermisch.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? 8 : 1)
    }

    // MARK: Vektor ↔ Data

    static func normiert(_ v: [Double]) -> [Float]? {
        var f = v.map { Float($0) }
        var q: Float = 0
        vDSP_svesq(f, 1, &q, vDSP_Length(f.count))
        guard q > 0, q.isFinite else { return nil }
        var inv = 1 / q.squareRoot()
        vDSP_vsmul(f, 1, &inv, &f, 1, vDSP_Length(f.count))
        return f
    }

    /// Summe der (bereits normierten) Vektoren, wieder normiert; nil bei leerer Eingabe oder Nullvektor.
    static func mittelNormiert(_ vs: [[Float]]) -> [Float]? {
        guard var summe = vs.first else { return nil }
        for v in vs.dropFirst() where v.count == summe.count { vDSP_vadd(summe, 1, v, 1, &summe, 1, vDSP_Length(summe.count)) }
        return normiert(summe.map { Double($0) })
    }

    static func daten(_ v: [Float]) -> Data { v.withUnsafeBytes { Data($0) } }

    /// Ausrichtungssicher (`Data`-Ausschnitte können beliebig versetzt im Speicher liegen) und längenprüfend; nil bei falscher Länge
    /// und bei NaN/unendlich (beschädigte oder fremd geänderte Zeile: ein einziger NaN-Wert machte sonst alle Ähnlichkeiten NaN).
    static func vektor(_ d: Data, dim: Int) -> [Float]? {
        guard dim > 0, d.count == dim * 4 else { return nil }
        let v = [Float](unsafeUninitializedCapacity: dim) { buf, n in
            _ = d.copyBytes(to: UnsafeMutableRawBufferPointer(buf)); n = dim
        }
        return v.allSatisfy { $0.isFinite } ? v : nil
    }

    // MARK: Ähnlichkeit

    private static func punkte(_ matrix: [Float], _ dim: Int, _ q: [Float]) -> [Float] {
        var s = [Float](repeating: 0, count: matrix.count / dim)
        matrix.withUnsafeBufferPointer { m in q.withUnsafeBufferPointer { qp in
            for r in 0..<s.count { vDSP_dotpr(m.baseAddress! + r * dim, 1, qp.baseAddress!, 1, &s[r], vDSP_Length(dim)) }
        } }
        return s
    }

    /// Mittelwert aller Zeilen (Bibliotheks-Schwerpunkt für die Zentrierung).
    static func mittel(matrix: [Float], dim: Int) -> [Float] {
        var m = [Float](repeating: 0, count: dim)
        let n = matrix.count / dim
        guard n > 0 else { return m }
        matrix.withUnsafeBufferPointer { p in m.withUnsafeMutableBufferPointer { mp in
            for r in 0..<n { vDSP_vadd(mp.baseAddress!, 1, p.baseAddress! + r * dim, 1, mp.baseAddress!, 1, vDSP_Length(dim)) }
        } }
        var inv = 1 / Float(n)
        vDSP_vsmul(m, 1, &inv, &m, 1, vDSP_Length(dim))
        return m
    }

    /// Kosinus-Ähnlichkeit jeder Zeile (L2-normiert!) zur Anfrage `q` (ebenfalls normiert). Mit `mu` ≠ nil wird um den
    /// Bibliotheksmittelwert zentriert, ohne die Zeilen neu zu speichern: (d−μ)·(q−μ) / (|d−μ|·|q−μ|). Roh liegt alles bei
    /// 0.8–0.95 und trennt nichts; erst zentriert streuen die Werte.
    static func aehnlichkeiten(matrix: [Float], dim: Int, anfrage q: [Float], mittel mu: [Float]? = nil) -> [Float] {
        var s = punkte(matrix, dim, q)
        guard let mu else { return s }
        let dm = punkte(matrix, dim, mu)
        var qm: Float = 0, mm: Float = 0
        vDSP_dotpr(q, 1, mu, 1, &qm, vDSP_Length(dim)); vDSP_dotpr(mu, 1, mu, 1, &mm, vDSP_Length(dim))
        // Der Radikand kann durch Rundung leicht negativ werden (eine Karte, lauter gleiche Vektoren): ohne Klemme käme NaN heraus.
        let nq = max(max(1 - 2 * qm + mm, 0).squareRoot(), 1e-6)
        for i in 0..<s.count {
            s[i] = (s[i] - qm - dm[i] + mm) / (nq * max(max(1 - 2 * dm[i] + mm, 0).squareRoot(), 1e-6))
        }
        return s
    }

    /// Die k besten (Index, Wert), absteigend; Einfügeauswahl (k klein, N bis ~10⁵).
    static func beste(_ s: [Float], k: Int) -> [(index: Int, wert: Float)] {
        var top: [(index: Int, wert: Float)] = []
        for (i, v) in s.enumerated() where top.count < k || v > top[top.count - 1].wert {
            var p = top.count
            while p > 0 && top[p - 1].wert < v { p -= 1 }
            top.insert((i, v), at: p)
            if top.count > k { top.removeLast() }
        }
        return top
    }

    // MARK: Hybrid

    /// Reciprocal Rank Fusion: Summe 1/(k+Rang) je Liste; k = 60 ist der übliche Wert (5…60 maßen sich gleich).
    /// Bei gleichem Wert entscheidet die kleinere ID (reproduzierbar).
    static func rrf(_ listen: [[Int]], k: Double = 60) -> [Int] {
        var w: [Int: Double] = [:]
        for l in listen { for (r, id) in l.enumerated() { w[id, default: 0] += 1 / (k + Double(r + 1)) } }
        return w.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { $0.key }
    }

    /// Mehr ODER-Begriffe halten den Ablage-Actor bei 50.000 Karten über 20 ms (bm25 je Treffer: 12 Begriffe 40 ms); die Bedeutung trägt den Rest.
    static let maxOderBegriffe = 6

    /// FTS5-Anfrage für den Hybrid: ODER-verknüpfte Präfixe, ohne Kurz- und Stoppwörter, höchstens `maxOderBegriffe` – bei mehr die
    /// längsten (seltener, aussagekräftiger), in der Reihenfolge der Anfrage (die bisherige UND-Suche bleibt unberührt). nil, wenn nichts
    /// übrig bleibt.
    static func ftsOder(_ text: String) -> String? {
        let stopp: Set<String> = ["der", "die", "das", "den", "dem", "des", "ein", "eine", "einer", "einem", "und", "oder", "mit",
                                  "für", "zum", "zur", "von", "vom", "the", "and", "for", "with", "wie", "was", "wer", "wen"]
        let alle = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 && !stopp.contains($0.lowercased()) }
        let laengste = Set(alle.enumerated().sorted { ($0.element.count, $1.offset) > ($1.element.count, $0.offset) }.prefix(maxOderBegriffe).map { $0.offset })
        let t = alle.enumerated().filter { laengste.contains($0.offset) }.map { "\"\($0.element)\"*" }
        return t.isEmpty ? nil : t.joined(separator: " OR ")
    }
}

/// Die Bibliothek im Speicher: eine zusammenhängende Matrix plus Schwerpunkt. Nach einer Schreibserie neu aufbauen
/// (Laden von 10.000 Karten ≈ 20 ms, Schwerpunkt ≈ 2 ms) – inkrementelles Patchen lohnt nicht.
struct SemantikIndex: Sendable {
    let ids: [Int], matrix: [Float], dim: Int, mittel: [Float]
    static let leer = SemantikIndex(ids: [], matrix: [], dim: 0)
    init(ids: [Int], matrix: [Float], dim: Int) {
        self.ids = ids; self.matrix = matrix; self.dim = dim
        mittel = dim > 0 ? Semantik.mittel(matrix: matrix, dim: dim) : []
    }

    /// Die k ähnlichsten Karten (Karten-ID, zentrierter Kosinus), beste zuerst. Leer, wenn die Dimension nicht passt.
    func beste(_ anfrage: [Float], k: Int) -> [(id: Int, wert: Float)] {
        guard dim > 0, anfrage.count == dim, !ids.isEmpty else { return [] }
        let s = Semantik.aehnlichkeiten(matrix: matrix, dim: dim, anfrage: anfrage, mittel: mittel)
        return Semantik.beste(s, k: k).map { (ids[$0.index], $0.wert) }
    }
}
