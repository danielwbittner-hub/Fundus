import CoreGraphics
import Foundation

/// Präsentation einer Leinwand: Die Bereiche (`Rahmen`) sind die Folien, eine Kamerafahrt wechselt von Folie zu Folie.
/// Reine Logik ohne Oberfläche, Zustand und Datenbankzugriff – von jedem Thread aus nutzbar, alle Typen sind `Sendable`.
/// Dateien: `PraesentationFolien.swift` (Folienfolge), `PraesentationKamera.swift` (Kamera, Übergang), `PraesentationLenkung.swift`.
enum Praesentation {
    /// Eine Folie = ein Bereich der Leinwand (gibt es keine Bereiche: die ganze Leinwand).
    struct Folie: Equatable, Sendable, Identifiable {
        var nummer: Int            // Platz in der Folge, ab 1
        var rahmenID: Int?         // `Rahmen.id`; nil = Ersatzfolie „ganze Leinwand“
        var titel: String          // Name des Bereichs mit bereinigtem Leerraum; ohne Namen „Folie n“
        var anzeigetitel: String   // wie `titel`, aber ohne führende Nummerierung („1 Einleitung“ → „Einleitung“; nur „3“ → „Folie n“)
        var rechteck: CGRect       // Leinwand-Koordinaten
        var id: Int { rahmenID ?? 0 }
    }

    static let ganzeLeinwandTitel = "Ganze Leinwand"
    /// Zwei Bereiche stehen in einer Zeile, wenn sie sich senkrecht mindestens zu diesem Anteil der kleineren Höhe überdecken.
    static let zeilenUeberdeckung = 0.7
    /// Ist der erste Bereich einer Zeile mehr als so viel mal höher als ein weiterer, beginnt der weitere eine neue Zeile: Ein hohes Band
    /// („Kapitel“, „Agenda“) zöge sonst alles neben sich in EINE Zeile, und ein Raster daneben würde spaltenweise gelesen.
    static let hoherAnker = 3.0
    /// So viele Punkte darf ein innerer Bereich über den äußeren hinausragen und gilt trotzdem als „vollständig enthalten“.
    static let umschliessToleranz = 1.0

    /// Folienfolge einer Leinwand aus ihren Bereichen. `gesamt` = umschließendes Rechteck aller Objekte (`AppModell.inhaltRechteck()`).
    ///
    /// 1. Unbrauchbare Bereiche entfallen (nicht endliche Maße, höchstens 1 pt breit oder hoch – wie bei `AppModell.einpassen`),
    ///    ebenso doppelte IDs. Negative Maße werden in Normalform gebracht.
    /// 2. Ein Bereich, der vollständig in einem anderen liegt (Toleranz `umschliessToleranz`), ist keine eigene Folie: Der äußere zeigt ihn
    ///    mit. Ausnahme: Hat der innere eine führende Nummer im Titel, bleibt er eine Folie (ausdrückliche Wahl). Gleiche Rechtecke: Es bleibt
    ///    der nummerierte, sonst der mit kleinerem `reihenfolge`, dann kleinerer `id`. Teilweise Überlappung ändert nichts, beide bleiben.
    /// 3. Leserichtung: Von oben nach unten in Zeilen, in der Zeile von links nach rechts. Bereiche nach Oberkante (dann Linkskante, `id`)
    ///    sortiert; ein Bereich gehört zur zuletzt begonnenen Zeile, wenn er den ERSTEN Bereich dieser Zeile senkrecht zu mindestens
    ///    `zeilenUeberdeckung` der kleineren Höhe überdeckt, sonst beginnt er eine neue Zeile (so verkettet sich keine flache Treppe zu einer
    ///    endlosen Zeile). Ist der erste Bereich mehr als `hoherAnker`-mal so hoch, beginnt auch der überdeckte eine neue Zeile. In der Zeile
    ///    zählen Linkskante, Oberkante, `id`.
    /// 4. Nummerierung: Bereiche mit führender Nummer im Titel (siehe `nummerierung`) tauschen untereinander die Plätze, die sie in der
    ///    Leserichtung belegen, und stehen danach nach Nummer geordnet (gleiche Nummer: Leserichtung). Alle anderen bleiben auf ihrem Platz
    ///    (ein unnummerierter Titelbereich oben links bleibt vorn). `Rahmen.reihenfolge` zählt nur bei gleichen Rechtecken.
    /// 5. Titel: ohne Namen (nur Leerraum) „Folie n“, n = Platz in der Folge.
    /// 6. Ohne brauchbaren Bereich: eine Folie „Ganze Leinwand“ mit `gesamt` (`rahmenID` nil), ist auch `gesamt` unbrauchbar: keine Folie.
    static func folgen(rahmen: [Rahmen], gesamt: CGRect? = nil) -> [Folie] {
        var gesehen = Set<Int>()
        let alle: [Kandidat] = rahmen.compactMap { r in
            guard let rect = brauchbar(CGRect(x: r.x, y: r.y, width: r.breite, height: r.hoehe)), gesehen.insert(r.id).inserted else { return nil }
            let name = bereinigt(r.name)
            let nr = nummerierung(name)
            return Kandidat(rahmen: r, rect: rect, name: name, nummer: nr?.nummer ?? [], rest: nr?.rest ?? "")
        }
        guard !alle.isEmpty else {
            guard let rect = gesamt.flatMap(brauchbar) else { return [] }
            return [Folie(nummer: 1, rahmenID: nil, titel: ganzeLeinwandTitel, anzeigetitel: ganzeLeinwandTitel, rechteck: rect)]
        }

        let bleiben = alle.filter { b in !b.nummer.isEmpty || !alle.contains { verdraengt($0, b) } }
        var folge = lesereihenfolge(bleiben)
        let plaetze = folge.indices.filter { !folge[$0].nummer.isEmpty }
        let geordnet = plaetze.map { (platz: $0, k: folge[$0]) }.sorted { a, b in
            a.k.nummer == b.k.nummer ? a.platz < b.platz : a.k.nummer.lexicographicallyPrecedes(b.k.nummer)
        }
        for (platz, neu) in zip(plaetze, geordnet) { folge[platz] = neu.k }

        return folge.enumerated().map { i, k in
            let titel = k.name.isEmpty ? "Folie \(i + 1)" : k.name
            let anzeige = k.nummer.isEmpty ? titel : (k.rest.isEmpty ? "Folie \(i + 1)" : k.rest)
            return Folie(nummer: i + 1, rahmenID: k.rahmen.id, titel: titel, anzeigetitel: anzeige, rechteck: k.rect)
        }
    }

    /// Führende Nummerierung eines Titels: `nummer` (bei „1.2“ zwei Teile, Vergleich teilweise wie bei Kapiteln: 1 < 1.2 < 1.10 < 2) und
    /// der Rest des Titels ohne Nummer und Trennzeichen. Erlaubt: `#`, 1 bis 3 Ziffern je Teil, danach Leerraum, eines von `. ) : - – — _ ·`
    /// oder das Ende („1 Einleitung“, „02 – Ziele“, „3. Ergebnis“, „4) Fazit“, „1.2 Kontext“, „#5“). Keine Nummer: „3D-Modell“, „2x4“,
    /// „50 % Rabatt“, „1,5 Mio“, „2024 Rückblick“ (vier Ziffern), „12.03.2024 Termin“, „Bereich 3“ (Zahl nicht am Anfang), römische Ziffern.
    /// Ein Strich oder Doppelpunkt, der ohne Leerraum an Ziffern UND Rest klebt, zählt nur als Trenner, wenn der Rest mit einem Großbuchstaben
    /// beginnt und kein Wortverbund mit Bindestrich ist („6-Danke“ ja; „5-Punkte-Plan“, „3-teilig“, „16:9“, „50-50“, „1-3 Seiten“ nein).
    static func nummerierung(_ titel: String) -> (nummer: [Int], rest: String)? {
        let z = Array(bereinigt(titel))
        func ziffer(_ i: Int) -> Bool { i < z.count && (z[i].asciiValue.map { (48...57).contains($0) } ?? false) }
        var i = z.first == "#" ? 1 : 0
        var nummer: [Int] = []
        while true {
            let start = i
            while ziffer(i) { i += 1 }
            guard (1...3).contains(i - start), let n = Int(String(z[start..<i])) else { return nil }
            nummer.append(n)
            if i + 1 < z.count, z[i] == ".", ziffer(i + 1) { i += 1 } else { break }
        }
        let trenner: Set<Character> = [".", ")", ":", "-", "–", "—", "_", "·"]
        if i < z.count, !z[i].isWhitespace, !trenner.contains(z[i]) { return nil }
        if i + 1 < z.count, "-–—:".contains(z[i]), !z[i + 1].isWhitespace {
            let wort = z[(i + 1)...].prefix { !$0.isWhitespace }
            let verbund = wort.indices.contains { k in k > wort.startIndex && k + 1 < wort.endIndex && "-–—".contains(wort[k]) && wort[k - 1].isLetter && wort[k + 1].isLetter }
            guard z[i + 1].isUppercase, !verbund else { return nil }
        }
        while i < z.count, z[i].isWhitespace || trenner.contains(z[i]) { i += 1 }
        return (nummer, String(z[i...]))
    }

    /// Das Rechteck in Normalform, wenn es endlich und größer als 1 pt × 1 pt ist.
    static func brauchbar(_ r: CGRect) -> CGRect? {
        guard !r.isInfinite, [r.origin.x, r.origin.y, r.size.width, r.size.height].allSatisfy({ $0.isFinite }) else { return nil }
        let s = r.standardized
        guard s.maxX.isFinite, s.maxY.isFinite, s.width > 1, s.height > 1 else { return nil }
        return s
    }

    // MARK: Innenleben

    private struct Kandidat {
        var rahmen: Rahmen
        var rect: CGRect
        var name: String          // bereinigt, kann leer sein
        var nummer: [Int]         // leer = keine Nummerierung
        var rest: String          // Titel ohne Nummerierung (nur mit Nummer belegt)
    }

    private static func bereinigt(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func umschliesst(_ a: CGRect, _ b: CGRect) -> Bool {
        let t = umschliessToleranz
        return b.minX >= a.minX - t && b.minY >= a.minY - t && b.maxX <= a.maxX + t && b.maxY <= a.maxY + t
    }

    /// `a` zeigt `b` mit (b liegt in a). Gleiche Rechtecke: Es bleibt der nummerierte, sonst der mit kleinerem (reihenfolge, id).
    private static func verdraengt(_ a: Kandidat, _ b: Kandidat) -> Bool {
        guard a.rahmen.id != b.rahmen.id, umschliesst(a.rect, b.rect) else { return false }
        guard umschliesst(b.rect, a.rect) else { return true }
        if a.nummer.isEmpty != b.nummer.isEmpty { return !a.nummer.isEmpty }
        return (a.rahmen.reihenfolge, a.rahmen.id) < (b.rahmen.reihenfolge, b.rahmen.id)
    }

    private static func lesereihenfolge(_ k: [Kandidat]) -> [Kandidat] {
        let vonOben = k.sorted { ($0.rect.minY, $0.rect.minX, $0.rahmen.id) < ($1.rect.minY, $1.rect.minX, $1.rahmen.id) }
        var zeilen: [[Kandidat]] = []
        for f in vonOben {
            if let anker = zeilen.last?.first, anker.rect.height <= hoherAnker * f.rect.height, ueberdeckung(anker.rect, f.rect) >= zeilenUeberdeckung {
                zeilen[zeilen.count - 1].append(f)
            } else {
                zeilen.append([f])
            }
        }
        return zeilen.flatMap { zeile in
            zeile.sorted { ($0.rect.minX, $0.rect.minY, $0.rahmen.id) < ($1.rect.minX, $1.rect.minY, $1.rahmen.id) }
        }
    }

    /// Senkrechte Überdeckung zweier Rechtecke im Verhältnis zur kleineren Höhe (0 … 1).
    private static func ueberdeckung(_ a: CGRect, _ b: CGRect) -> Double {
        max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY)) / min(a.height, b.height)
    }
}
