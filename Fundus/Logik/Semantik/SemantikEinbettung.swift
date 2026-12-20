import Foundation
import NaturalLanguage

/// Welches Einbettungsmodell gerade benutzt wird. `kennung` steht in `vektor.modell`; sie ändert sich bei anderem Modell,
/// anderer Revision, anderer Dimension oder anderem Rezept (`Semantik.rezept`), und dann gelten alle Vektoren als veraltet.
struct SemantikModell: Equatable, Sendable {
    let kennung: String
    let dim: Int
}

/// Einziger Zugriffspunkt auf das System-Embedding (NLContextualEmbedding, lateinisches Modell, ab macOS 14).
/// WICHTIG: Eine gemeinsam genutzte Instanz stürzt bei gleichzeitigem Zugriff aus 2+ Threads ab (gemessen), darum läuft alles
/// seriell in diesem Actor – und es gibt EINE Instanz je App, die sich alle Funktionen teilen (Bedeutungssuche, Tag-Vorschläge).
/// Es werden NIE Assets nachgeladen: `requestAssets` würde das Netz benutzen. Fehlt das Modell auf diesem Mac, bleibt
/// `modell()` nil und alles andere fällt auf die Volltextsuche zurück.
actor SemantikEinbettung {
    private let sprache: NLLanguage
    private var geladen: NLContextualEmbedding?
    private var versucht = false

    /// Die eine Instanz der App: Bedeutungssuche (als Standardwert) und Tag-Vorschläge benutzen sie gemeinsam. Nie eine zweite anlegen
    /// (nur Tests tun es, mit einer anderen Sprache).
    static let geteilt = SemantikEinbettung()

    /// `.german` wählt das lateinische Modell (de, en, fr, es, it, nl, pt … – 20 Sprachen in einem Vektorraum).
    init(sprache: NLLanguage = .german) { self.sprache = sprache }

    /// nil = keine Bedeutungssuche (Modell oder Assets fehlen, Laden schlug fehl). Das Laden dauert 50–650 ms (einmal);
    /// ein Fehlschlag wird gemerkt, bis `entlade()` einen neuen Versuch erlaubt.
    func modell() -> SemantikModell? {
        if !versucht {
            versucht = true
            if let m = NLContextualEmbedding(language: sprache), m.hasAvailableAssets, (try? m.load()) != nil { geladen = m }
        }
        guard let m = geladen else { return nil }
        return SemantikModell(kennung: "nlctx-\(m.modelIdentifier.prefix(8))-r\(m.revision)-d\(m.dimension)-k\(Semantik.rezept)", dim: m.dimension)
    }

    /// Liegen die Sprachdaten auf diesem Mac? Prüft nur, lädt nichts und braucht kein Netz (für die Statuszeile, solange die Funktion aus ist).
    func assetsVorhanden() -> Bool { NLContextualEmbedding(language: sprache)?.hasAvailableAssets ?? false }

    /// Vektor eines Textes (Anfrage oder Kartenteil): Mittelwert der Token-Vektoren, L2-normiert. nil bei leerem Text,
    /// ohne Modell oder bei Fehler.
    func vektor(_ text: String) -> [Float]? {
        guard modell() != nil, let m = geladen else { return nil }
        // Ohne eigenen Pool wächst der Speicher in Schleifen um ~0,2 MB je Aufruf (gemessen).
        return autoreleasepool {
            // 4 × Budget als Sicherung: Sehr lange Texte kosten Tokenisierungszeit, obwohl nur 256 Token zählen.
            let t = String(text.prefix(4 * Semantik.textBudget))
            guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let r = try? m.embeddingResult(for: t, language: nil) else { return nil }
            var summe = [Double](repeating: 0, count: m.dimension), n = 0
            r.enumerateTokenVectors(in: t.startIndex..<t.endIndex) { v, bereich in
                guard !bereich.isEmpty, v.count == summe.count else { return true }   // Spezialtokens ([CLS]/[SEP]) ohne Textbezug
                for i in 0..<v.count { summe[i] += v[i] }
                n += 1
                return true
            }
            return n > 0 ? Semantik.normiert(summe) : nil
        }
    }

    /// Vektor einer KARTE: Mittel aus Kopf- und Gesamttext-Einbettung (zwei Aufrufe, zusammen ≈ 25–55 ms); fällt auf den
    /// einen Teil zurück, wenn der andere nil liefert.
    func kartenVektor(_ t: Semantik.Texte) -> [Float]? {
        let teile = (t.kopf == t.voll ? [t.voll] : [t.kopf, t.voll]).compactMap { vektor($0) }
        return teile.count > 1 ? Semantik.mittelNormiert(teile) : teile.first
    }

    /// Ist das Modell gerade im Speicher? (Diagnose; lädt nichts.)
    var istGeladen: Bool { geladen != nil }

    /// Gibt das Modell frei (≈ 13–19 MB) und erlaubt einen neuen Ladeversuch.
    func entlade() { geladen?.unload(); geladen = nil; versucht = false }
}
