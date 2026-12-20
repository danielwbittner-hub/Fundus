import Foundation
import NaturalLanguage

/// Fallback-Kurzbeschreibung ohne Sprachmodell: wählt aus dem Text die 1–2 Sätze mit der
/// höchsten Schlüsselwort-Dichte. Reine Logik, ab macOS 14 ohne `#available`.
enum TagKurzbeschreibung {

    /// - Parameter schluesselwoerter: Ergebnis von `TagSchluesselwoerter.extrahiere` (gleicher Text).
    /// - Returns: nil, wenn kein brauchbarer Satz da ist (Tabellen, Zahlenlisten, Bild-OCR-Rauschen).
    static func kurzbeschreibung(text: String, schluesselwoerter: [TagSchluesselwoerter.Treffer],
                                 maxZeichen: Int = 240) -> String? {
        let schluessel = schluesselwoerter.map { (TagSchluesselwoerter.schluessel($0.wort), $0.score) }
        let saetze = kandidatSaetze(in: TagTextaufbereitung.bereinige(text))
        guard !saetze.isEmpty else { return nil }

        // Bewertung: Summe der (einmal gezählten) Schlüsselwort-Scores, geteilt durch √Wortzahl;
        // der erste Satz bekommt einen Bonus (Einleitung fasst meist zusammen).
        var bewertet: [(index: Int, satz: String, score: Double)] = []
        for (i, s) in saetze.enumerated() {
            let woerter = wortschluessel(s)
            var summe = 0.0
            for (k, gewicht) in schluessel where woerter.contains(where: { passt($0, k) }) { summe += gewicht }
            let lage = i == 0 ? 1.3 : 1.0
            let echterSatz = s.last.map { ".!?“”\"".contains($0) } ?? false   // „Leistung: …“-Zeilen nur zweite Wahl
            bewertet.append((i, s, lage * (echterSatz ? 1 : 0.7) * summe / Double(woerter.count).squareRoot()))
        }
        guard let beste = bewertet.max(by: { $0.score < $1.score }), beste.score > 0 else { return nil }

        var gewaehlt = [beste]
        // Kurzer Spitzensatz → zweiten Satz mit mindestens halber Punktzahl dazunehmen
        if beste.satz.count < maxZeichen / 2,
           let zweiter = bewertet.filter({ $0.index != beste.index }).max(by: { $0.score < $1.score }),
           zweiter.score >= beste.score / 2, beste.satz.count + zweiter.satz.count + 1 <= maxZeichen {
            gewaehlt.append(zweiter)
        }
        let text = gewaehlt.sorted { $0.index < $1.index }.map(\.satz).joined(separator: " ")
        return kuerze(text.prefix(1).uppercased() + text.dropFirst(), auf: maxZeichen)
    }

    // MARK: Sätze

    private static let floskel = try! NSRegularExpression(
        pattern: "^(sehr geehrte|liebe[rn]?|hallo|guten tag|mit freundlichen|viele grüße|beste grüße|vielen dank|dear |kind regards|best regards)",
        options: [.caseInsensitive])

    /// Fließtext-Sätze: 6–60 Wörter, überwiegend Buchstaben, keine Anrede-/Grußformeln.
    /// Überschriften (Zeile unter 60 Zeichen ohne Satzende) zählen nicht als Satz.
    static func kandidatSaetze(in text: String) -> [String] {
        var ergebnis: [String] = []
        for zeile in text.components(separatedBy: "\n") where zeile.count >= 30 {
            if zeile.count < 60, let l = zeile.last, !".!?“”\"".contains(l) { continue }   // Überschrift
            let t = NLTokenizer(unit: .sentence)
            t.string = zeile
            t.enumerateTokens(in: zeile.startIndex..<zeile.endIndex) { r, _ in
                let s = zeile[r].trimmingCharacters(in: .whitespacesAndNewlines)
                let n = s.split(separator: " ").count
                let buchstaben = s.filter(\.isLetter).count
                let istFloskel = floskel.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
                if (6...60).contains(n), Double(buchstaben) / Double(s.count) > 0.7, !istFloskel { ergebnis.append(s) }
                return true
            }
        }
        return ergebnis
    }

    private static func wortschluessel(_ satz: String) -> [String] {
        let t = NLTokenizer(unit: .word); t.string = satz
        var w: [String] = []
        t.enumerateTokens(in: satz.startIndex..<satz.endIndex) { r, _ in w.append(TagSchluesselwoerter.schluessel(String(satz[r]))); return true }
        return w.isEmpty ? [""] : w
    }

    /// „logos“ passt auf Lemma „logo“ (Endung bis 3 Zeichen) – ohne zweiten Tagger-Lauf je Satz.
    private static func passt(_ wort: String, _ schluessel: String) -> Bool {
        wort == schluessel || (wort.hasPrefix(schluessel) && wort.count - schluessel.count <= 3)
    }

    static func kuerze(_ s: String, auf max: Int) -> String {
        guard s.count > max else { return s }
        let kopf = String(s.prefix(max - 1))
        let schnitt = kopf.lastIndex(of: " ").map { String(kopf[..<$0]) } ?? kopf
        return schnitt.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–")) + "…"
    }
}
