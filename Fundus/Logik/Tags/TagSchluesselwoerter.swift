import Foundation
import NaturalLanguage

/// Schlüsselwörter aus Fließtext: Nomen-Lemmata + Eigennamen (NLTagger), gewichtet
/// mit TF × IDF über die eigene Bibliothek. Reine Logik ohne Datenbank, ab macOS 14
/// (NaturalLanguage seit 10.14) ohne `#available`. Nur de/en; andere Sprachen → [].
enum TagSchluesselwoerter {

    struct Treffer: Equatable {
        enum Art: String { case nomen, name }
        let wort: String     // genau EIN Token (Mehrwort-Namen mit „-“): Tags dürfen kein Leerzeichen enthalten
        let art: Art
        let score: Double    // 0…1, relativ zum besten Treffer dieses Dokuments
    }

    /// Dokumenthäufigkeit der Bibliothek – im Speicher, jederzeit neu aufbaubar.
    struct Haeufigkeit {
        private(set) var dokumente = 0
        private var df: [String: Int] = [:]

        /// Für den Aufbau genügt der Textanfang (Stichprobe): ~9 ms je 4.000 Zeichen.
        mutating func fuegeHinzu(text: String, maxZeichen: Int = 4_000) {
            dokumente += 1
            for k in kandidaten(in: text, maxZeichen: maxZeichen).keys { df[k, default: 0] += 1 }
        }

        /// Geglättet (nie 0/∞). Kaltstart: bis 20 Dokumente nur anteilig wirksam, sonst
        /// dominieren Zufallstreffer („Bäckerei“ kommt 1× vor = „selten“ = „wichtig“).
        func idf(_ schluessel: String) -> Double {
            let n = Double(dokumente + 1), d = Double((df[schluessel] ?? 0) + 1)   // +1 = das Dokument selbst
            let roh = log(n / d) + 1
            let anteil = min(1, Double(dokumente) / 20)
            return 1 + anteil * (roh - 1)
        }
    }

    /// Startwert – pflegbar. Zu allgemeine Nomen, die IDF in kleinen Bibliotheken nicht abfängt.
    static let allgemein: Set<String> = [
        "seite", "datei", "jahr", "beispiel", "punkt", "thema", "bereich", "zeit", "mal", "art", "weise",
        "teil", "fall", "frage", "antwort", "ziel", "ende", "anfang", "woche", "monat", "tag", "uhr",
        "euro", "prozent", "herr", "frau", "mensch", "leute", "sache", "ding", "stück", "nummer",
        "gruß", "grüße", "dank", "betreff", "anlage", "anhang", "datum", "name", "angabe", "information",
        "möglichkeit", "ergebnis", "gespräch", "schritt", "hand", "hinweis", "mit", "haus", "form", "stunde",
        "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag", "januar", "februar",
        "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember",
        "page", "file", "year", "time", "thing", "way", "part", "case", "question", "end", "week", "month", "day",
    ]
    private static let anreden: Set<String> = ["dr.", "prof.", "herr", "herrn", "frau", "landkreis", "stadt", "dipl.-ing."]

    // MARK: Öffentliche Funktion

    static func extrahiere(text: String, dateiname: String = "", haeufigkeit: Haeufigkeit,
                           maximal: Int = 8) -> [Treffer] {
        let k = kandidaten(in: text)
        guard !k.isEmpty else { return [] }
        let imNamen = Set(dateiname.split(whereSeparator: { !$0.isLetter }).map { schluessel(String($0)) })
        var bewertet: [(Treffer.Art, String, Double)] = k.map { (schl, c) in
            var s = (1 + log(Double(c.anzahl))) * haeufigkeit.idf(schl)
            if c.art == .name { s *= 1.3 }
            if c.frueh { s *= 1.4 }                    // Titelbereich: die ersten ~150 Zeichen
            if imNamen.contains(schl) { s *= 1.5 }     // der Nutzer hat das Wort selbst in den Dateinamen geschrieben
            return (c.art, c.anzeige, s)
        }
        bewertet.sort { $0.2 != $1.2 ? $0.2 > $1.2 : $0.1 < $1.1 }
        let beste = bewertet.first?.2 ?? 1
        return bewertet.prefix(maximal).map { Treffer(wort: $0.1, art: $0.0, score: $0.2 / beste) }
    }

    // MARK: Kandidaten (NLTagger)

    struct Kandidat { var anzeige: String; var anzahl: Int; var namen = 0; var frueh = false; var art: Treffer.Art { namen == anzahl ? .name : .nomen } }

    /// Schlüssel (klein, ä→ae …) → Kandidat. Nomen als Lemma, Eigennamen als zusammenhängender Name.
    static func kandidaten(in roh: String, maxZeichen: Int = 30_000) -> [String: Kandidat] {
        let text = TagTextaufbereitung.bereinige(roh, maxZeichen: maxZeichen)
        guard !text.isEmpty, !istVersal(text) else { return [:] }
        let sprache = erkenneSprache(text)
        guard sprache == .german || sprache == .english else { return [:] }

        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass, .lemma, .lexicalClass])
        tagger.string = text
        let alles = text.startIndex..<text.endIndex
        tagger.setLanguage(sprache, range: alles)
        var gefunden: [String: Kandidat] = [:]
        let fruehEnde = text.index(text.startIndex, offsetBy: min(150, text.count))
        // .joinNames wirkt nur mit .nameType / .nameTypeOrLexicalClass, nicht mit .lexicalClass
        let optionen: NLTagger.Options = [.omitWhitespace, .omitPunctuation, .omitOther, .joinNames]
        tagger.enumerateTags(in: alles, unit: .word, scheme: .nameTypeOrLexicalClass, options: optionen) { tag, bereich in
            guard let tag else { return true }
            let wort = String(text[bereich])
            switch tag {
            case .personalName, .placeName, .organizationName:
                var teile = wort.split(separator: " ").map(String.init)
                while let erstes = teile.first, anreden.contains(erstes.lowercased()), teile.count > 1 { teile.removeFirst() }
                if teile.count == 1 {   // Einzelwort: „Mit“ als Organisation u. ä. über die Wortart abfangen
                    let klasse = tagger.tag(at: bereich.lowerBound, unit: .word, scheme: .lexicalClass).0
                    guard klasse == .noun || klasse == .otherWord else { return true }
                }
                // „Fototermin Schloss Ottweiler“ wird als EIN Ort zusammengezogen → ab 3 Wörtern lieber einzeln
                let frueh = bereich.lowerBound < fruehEnde
                if teile.count > 2 { teile.forEach { nimm($0, name: false, frueh: frueh, in: &gefunden) } }
                else { nimm(teile.joined(separator: "-"), name: true, frueh: frueh, in: &gefunden) }
            case .noun:
                if sprache == .german, !(wort.first?.isUppercase ?? false) { return true }   // deutsche Nomen sind groß
                // Lemma fehlt bei Unbekanntem/Komposita („Corporate“, „Sonderfarben“) → Oberflächenform
                let lemma = tagger.tag(at: bereich.lowerBound, unit: .word, scheme: .lemma).0?.rawValue ?? wort
                // Kleingeschriebenes Lemma = Verb/Adjektiv-Lemma („Besprochen“→besprechen): kein Nomen, verwerfen
                if sprache == .german, lemma.first?.isLowercase == true { return true }
                if allgemein.contains(wort.lowercased()) { return true }   // „Haus“ → fehlerhaftes Lemma „Hau“
                nimm(lemma, name: false, frueh: bereich.lowerBound < fruehEnde, in: &gefunden)
            default: break
            }
            return true
        }
        return gefunden
    }

    private static func nimm(_ wort: String, name: Bool, frueh: Bool, in liste: inout [String: Kandidat]) {
        let w = wort.trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        guard w.count >= 3, !w.contains(where: \.isNumber), !allgemein.contains(w.lowercased()) else { return }
        let k = schluessel(w)
        var c = liste[k] ?? Kandidat(anzeige: w, anzahl: 0)
        c.anzahl += 1
        if name { c.namen += 1 }
        if frueh { c.frueh = true }
        liste[k] = c
    }

    /// Überschriften in Großbuchstaben: Wortart-/Namenserkennung unzuverlässig → nichts vorschlagen.
    private static func istVersal(_ text: String) -> Bool {
        let buchstaben = text.filter(\.isLetter)
        return buchstaben.count > 20 && Double(buchstaben.filter(\.isUppercase).count) / Double(buchstaben.count) > 0.6
    }

    static func schluessel(_ wort: String) -> String {
        wort.lowercased().replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ß", with: "ss")
    }

    /// Ohne sichere Erkennung gilt Deutsch (Projektsprache).
    static func erkenneSprache(_ text: String) -> NLLanguage {
        let r = NLLanguageRecognizer()
        r.processString(String(text.prefix(1000)))
        guard let l = r.dominantLanguage, (r.languageHypotheses(withMaximum: 1)[l] ?? 0) > 0.5 else { return .german }
        return l
    }
}
