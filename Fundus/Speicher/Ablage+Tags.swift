import Foundation

/// Datenbankzugriffe der Tag-Vorschläge, Kurzbeschreibungen und Bildanalyse (Paket 4, Muster: Werkzeuge/logik/p0-basis.md).
/// Die Tabellen `tag_*` sind abgeleitet: Sie lassen sich jederzeit neu berechnen, räumen sich über ON DELETE CASCADE selbst auf
/// (Löschen, Undo) und haben keine Wirkung auf Version 1.2, die sie einfach ignoriert. Vorschläge liegen GETRENNT von den echten
/// Tags (`eintrag.tags`); erst „Übernehmen“ schreibt über `setzeTags`. Das Rechnen (Text, Vision, KI) geschieht NICHT hier,
/// sondern in der Facade `Tagassistent`; die Methoden hier sind kurz, damit andere Zugriffe auf die Ablage nie lange warten.
extension Ablage {

    // MARK: Folgefehler: Tag-Präfix im Volltext

    /// Tauscht den Tag-Präfix im Volltext einer Karte (`AppModell.anreichern` stellt dem Inhalt `tags + "\n"` voran, ohne Tags
    /// nichts), ohne den Text dahinter anzufassen (OCR-Text, Dateitext, Adresse). Byte-genau: Der Volltext muss mit dem alten
    /// Präfix beginnen, sonst bleibt er unberührt. Aufgerufen von `setzeTags` innerhalb dessen Transaktion.
    /// - Returns: true, wenn der Volltext danach zu `neu` passt; false bei fehlender Volltextzeile (Karte noch nicht indiziert)
    ///   oder nicht passendem Präfix (z. B. nach Undo): Dann muss der Aufrufer neu indizieren.
    func tagsPraefixTauschen(_ id: Int, alt: String, neu: String) -> Bool {
        let zeile = db.lies("SELECT name,inhalt FROM volltext WHERE rowid=?", [.ganz(id)]) { ($0.text(0), $0.text(1)) }.first
        guard let (name, inhalt) = zeile else { return false }
        let altPraefix = alt.isEmpty ? "" : alt + "\n", neuPraefix = neu.isEmpty ? "" : neu + "\n"
        guard inhalt.utf8.starts(with: altPraefix.utf8) else { return false }
        if altPraefix == neuPraefix { return true }
        let rest = String(decoding: Array(inhalt.utf8.dropFirst(altPraefix.utf8.count)), as: UTF8.self)
        // wie `setzeInhalt`: löschen und neu eintragen (FTS5), `indiziert` bleibt unverändert
        db.schreibe("DELETE FROM volltext WHERE rowid=?", [.ganz(id)])
        return db.schreibe("INSERT INTO volltext(rowid,name,inhalt) VALUES(?,?,?)", [.ganz(id), .text(name), .text(neuPraefix + rest)])
    }

    // MARK: Schema

    /// Legt die Tabellen an, falls sie fehlen. Nur die schreibenden Methoden und die Warteschlange rufen das auf: Sind alle Stufen
    /// aus, ändert dieses Paket die Datenbank nie (Lesemethoden liefern bei fehlender Tabelle einfach leer bzw. 0).
    func tagsSchemaSicher() {
        stelleSchemaSicher(tabelle: "tag_vorschlag", [
            """
            CREATE TABLE IF NOT EXISTS tag_vorschlag(
              eintrag_id INTEGER NOT NULL REFERENCES eintrag(id) ON DELETE CASCADE,
              tag        TEXT NOT NULL,       -- genau ein Token (TagKandidaten.token)
              score      REAL NOT NULL DEFAULT 0,
              quelle     TEXT NOT NULL,       -- 'text' | 'bild' | 'farbe' | 'abgelehnt' (Ablehnung ohne vorhandenen Vorschlag)
              abgelehnt  INTEGER NOT NULL DEFAULT 0,
              stand      REAL NOT NULL DEFAULT 0,
              PRIMARY KEY (eintrag_id, tag)
            ) WITHOUT ROWID;
            """,
            """
            CREATE TABLE IF NOT EXISTS tag_beschreibung(
              eintrag_id INTEGER PRIMARY KEY REFERENCES eintrag(id) ON DELETE CASCADE,
              text       TEXT NOT NULL,
              quelle     TEXT NOT NULL,       -- 'extraktiv' | 'ki'
              stand      REAL NOT NULL        -- Unix-Zeit der Erzeugung
            );
            """,
            """
            CREATE TABLE IF NOT EXISTS tag_analysestand(
              eintrag_id      INTEGER NOT NULL REFERENCES eintrag(id) ON DELETE CASCADE,
              quelle          TEXT NOT NULL,  -- Stufe: 'text' | 'bild' | 'ki' (Bild-Labels, Farben und Vektor entstehen in EINEM Durchgang)
              signatur        TEXT NOT NULL,  -- Algorithmus-/Modellversion (TagAnalyse.signatur…)
              datei_geaendert REAL NOT NULL,  -- eintrag.datei_geaendert zum Zeitpunkt der Analyse
              texthash        TEXT NOT NULL DEFAULT '',   -- Fingerabdruck des analysierten Textes (nur Stufe 'text')
              berechnet       REAL NOT NULL,
              PRIMARY KEY (eintrag_id, quelle)
            ) WITHOUT ROWID;
            """,
            """
            CREATE TABLE IF NOT EXISTS tag_bildvektor(
              eintrag_id INTEGER PRIMARY KEY REFERENCES eintrag(id) ON DELETE CASCADE,
              revision   INTEGER NOT NULL,    -- Distanzen nur innerhalb derselben Revision vergleichbar
              vektor     BLOB NOT NULL        -- 768 × Float32 = 3.072 Byte (Vision-Revision 2)
            );
            """,
        ])
    }

    private func tagsExistiert(_ id: Int) -> Bool {
        !db.lies("SELECT 1 FROM eintrag WHERE id=?", [.ganz(id)]) { $0.ganz(0) }.isEmpty
    }

    /// Die Tags einer Karte, wie die Datenbank sie hält (Leerzeichen-getrennt); nil, wenn es die Karte nicht (mehr) gibt.
    func tagsVon(_ id: Int) -> String? {
        db.lies("SELECT tags FROM eintrag WHERE id=?", [.ganz(id)]) { $0.text(0) }.first
    }

    // MARK: Vorschläge

    private func tagsAbgelehntIntern(_ id: Int) -> Set<String> {
        Set(db.lies("SELECT tag FROM tag_vorschlag WHERE eintrag_id=? AND abgelehnt=1", [.ganz(id)]) { $0.text(0).lowercased() })
    }

    /// Ersetzt die Vorschläge EINER Quelle (innerhalb der Transaktion des Aufrufers). Abgelehnte Zeilen bleiben unangetastet und
    /// kommen nie zurück (auch nicht, wenn eine andere Quelle oder ein neuer Lauf das Tag erneut vorschlägt).
    private func tagsErsetzeIntern(_ id: Int, quelle: String, kandidaten: [TagKandidaten.Kandidat], jetzt: Double) {
        let abgelehnt = tagsAbgelehntIntern(id)
        db.schreibe("DELETE FROM tag_vorschlag WHERE eintrag_id=? AND quelle=? AND abgelehnt=0", [.ganz(id), .text(quelle)])
        for k in kandidaten where !abgelehnt.contains(k.tag.lowercased()) {
            db.schreibe("""
                INSERT INTO tag_vorschlag(eintrag_id,tag,score,quelle,stand) VALUES(?,?,?,?,?)
                ON CONFLICT(eintrag_id,tag) DO UPDATE SET score=excluded.score, quelle=excluded.quelle, stand=excluded.stand
                WHERE abgelehnt=0 AND excluded.score>tag_vorschlag.score
            """, [.ganz(id), .text(k.tag), .komma(k.score), .text(k.quelle), .komma(jetzt)])
        }
    }

    /// Gespeicherte Vorschläge einer Karte ohne die abgelehnten, beste zuerst (die Filter nach vergebenen Tags und Stufen macht die
    /// Facade). Legt nie die Tabelle an.
    func tagsVorschlaege(_ id: Int) -> [TagKandidaten.Kandidat] {
        db.lies("SELECT tag,score,quelle FROM tag_vorschlag WHERE eintrag_id=? AND abgelehnt=0 ORDER BY score DESC, tag LIMIT 60", [.ganz(id)]) {
            TagKandidaten.Kandidat(tag: $0.text(0), score: $0.komma(1), quelle: $0.text(2))
        }
    }

    /// Abgelehnte Tags (klein geschrieben). Legt nie die Tabelle an.
    func tagsAbgelehnt(_ id: Int) -> Set<String> { tagsAbgelehntIntern(id) }

    /// „×“ am Chip: dauerhaft ablehnen. Alle Schreibweisen des Tags (Groß-/Kleinschreibung egal); war der Vorschlag schon
    /// überschrieben, wird die Ablehnung trotzdem gemerkt. false, wenn es die Karte nicht gibt.
    @discardableResult
    func tagsLehneAb(_ id: Int, tag: String) -> Bool {
        tagsSchemaSicher()
        var ok = false
        let geschrieben = db.inTransaktion {
            guard tagsExistiert(id) else { return }
            let treffer = db.lies("SELECT tag FROM tag_vorschlag WHERE eintrag_id=?", [.ganz(id)]) { $0.text(0) }
                .filter { $0.lowercased() == tag.lowercased() }
            if treffer.isEmpty {
                db.schreibe("INSERT INTO tag_vorschlag(eintrag_id,tag,score,quelle,abgelehnt,stand) VALUES(?,?,0,'abgelehnt',1,?)",
                            [.ganz(id), .text(tag), .komma(Date().timeIntervalSince1970)])
            }
            for t in treffer { db.schreibe("UPDATE tag_vorschlag SET abgelehnt=1 WHERE eintrag_id=? AND tag=?", [.ganz(id), .text(t)]) }
            ok = true
        }
        return ok && geschrieben
    }

    /// Macht `tagsLehneAb` rückgängig (Widerrufen): Ein abgelehnter Vorschlag ist wieder einer; eine Ablehnung ohne vorhandenen Vorschlag
    /// (`quelle = 'abgelehnt'`) verschwindet ganz. Alle Schreibweisen. false bei einem Schreibfehler.
    @discardableResult
    func tagsLasseWiederZu(_ id: Int, tag: String) -> Bool {
        tagsSchemaSicher()
        return db.inTransaktion {
            let treffer = db.lies("SELECT tag,quelle FROM tag_vorschlag WHERE eintrag_id=? AND abgelehnt=1", [.ganz(id)]) { ($0.text(0), $0.text(1)) }
                .filter { $0.0.lowercased() == tag.lowercased() }
            for (t, quelle) in treffer {
                if quelle == "abgelehnt" { db.schreibe("DELETE FROM tag_vorschlag WHERE eintrag_id=? AND tag=?", [.ganz(id), .text(t)]) }
                else { db.schreibe("UPDATE tag_vorschlag SET abgelehnt=0 WHERE eintrag_id=? AND tag=?", [.ganz(id), .text(t)]) }
            }
        }
    }

    /// Nach „Übernehmen“: der Vorschlag ist jetzt ein echtes Tag und verschwindet (alle Schreibweisen, abgelehnte bleiben).
    func tagsEntferneVorschlag(_ id: Int, tag: String) {
        let treffer = db.lies("SELECT tag FROM tag_vorschlag WHERE eintrag_id=? AND abgelehnt=0", [.ganz(id)]) { $0.text(0) }
            .filter { $0.lowercased() == tag.lowercased() }
        for t in treffer { db.schreibe("DELETE FROM tag_vorschlag WHERE eintrag_id=? AND tag=?", [.ganz(id), .text(t)]) }
    }

    // MARK: Beschreibung

    /// Eine KI-Beschreibung wird nie von einer extraktiven überschrieben (z. B. wenn die KI ausgeschaltet wurde).
    private func tagsBeschreibungSpeichern(_ id: Int, text: String, quelle: String, jetzt: Double) {
        db.schreibe("""
            INSERT INTO tag_beschreibung(eintrag_id,text,quelle,stand) VALUES(?,?,?,?)
            ON CONFLICT(eintrag_id) DO UPDATE SET text=excluded.text, quelle=excluded.quelle, stand=excluded.stand
            WHERE tag_beschreibung.quelle=excluded.quelle OR excluded.quelle='ki'
        """, [.ganz(id), .text(text), .text(quelle), .komma(jetzt)])
    }

    /// Die gespeicherte Kurzbeschreibung einer Karte und ihre Quelle ('extraktiv' | 'ki'). Legt nie die Tabelle an.
    func tagsBeschreibung(_ id: Int) -> (text: String, quelle: String)? {
        db.lies("SELECT text,quelle FROM tag_beschreibung WHERE eintrag_id=?", [.ganz(id)]) { ($0.text(0), $0.text(1)) }.first
    }

    // MARK: Analysestand und Ergebnis

    private func tagsMarkiere(_ id: Int, quelle: String, signatur: String, texthash: String, jetzt: Double) {
        db.schreibe("""
            INSERT INTO tag_analysestand(eintrag_id,quelle,signatur,datei_geaendert,texthash,berechnet)
            SELECT id,?,?,datei_geaendert,?,? FROM eintrag WHERE id=?
            ON CONFLICT(eintrag_id,quelle) DO UPDATE SET signatur=excluded.signatur, datei_geaendert=excluded.datei_geaendert,
                                                         texthash=excluded.texthash, berechnet=excluded.berechnet
        """, [.text(quelle), .text(signatur), .text(texthash), .komma(jetzt), .ganz(id)])
    }

    /// Schreibt das Ergebnis EINER Stufe ('text' | 'bild' | 'ki') samt Analysestand in EINER Transaktion; auch ein leeres Ergebnis
    /// wird als „analysiert“ verbucht (sonst würde dieselbe Karte endlos neu versucht). Fehlt die Karte inzwischen (gelöscht während
    /// der Hintergrundarbeit), bleibt alles unberührt. Stufe 'text' ohne Beschreibung löscht eine alte EXTRAKTIVE (nie eine KI-Beschreibung);
    /// Stufe 'bild' ohne Vektor löscht den alten. Gibt true zurück, wenn geschrieben wurde (false auch bei einem Schreibfehler:
    /// zurückgerollt, der Analysestand fehlt dann weiter und die Karte kommt später wieder dran).
    @discardableResult
    func tagsSpeichereErgebnis(_ id: Int, stufe: String, signatur: String, texthash: String = "", ergebnis: TagAnalyse.Ergebnis) -> Bool {
        tagsSchemaSicher()
        var ok = false
        let geschrieben = db.inTransaktion {
            guard tagsExistiert(id) else { return }
            let jetzt = Date().timeIntervalSince1970
            for (quelle, kandidaten) in ergebnis.vorschlaege { tagsErsetzeIntern(id, quelle: quelle, kandidaten: kandidaten, jetzt: jetzt) }
            if let b = ergebnis.beschreibung {
                tagsBeschreibungSpeichern(id, text: b.text, quelle: b.quelle, jetzt: jetzt)
            } else if stufe == "text" {
                db.schreibe("DELETE FROM tag_beschreibung WHERE eintrag_id=? AND quelle='extraktiv'", [.ganz(id)])
            }
            if let v = ergebnis.vektor {
                db.schreibe("""
                    INSERT INTO tag_bildvektor(eintrag_id,revision,vektor) VALUES(?,?,?)
                    ON CONFLICT(eintrag_id) DO UPDATE SET revision=excluded.revision, vektor=excluded.vektor
                """, [.ganz(id), .ganz(TagAnalyse.vektorRevision), .daten(TagBildanalyse.blob(v))])
            } else if stufe == "bild" {
                db.schreibe("DELETE FROM tag_bildvektor WHERE eintrag_id=?", [.ganz(id)])
            }
            tagsMarkiere(id, quelle: stufe, signatur: signatur, texthash: texthash, jetzt: jetzt)
            ok = true
        }
        return ok && geschrieben
    }

    /// Wo eine Stufe eine Karte überhaupt bearbeiten kann. Weblinks und externe Ordner bleiben außen vor (ihr „Text“ sind Adresse
    /// bzw. Dateinamen); die Bildstufe nur für Bildkarten mit Vorschau (Vision hilft bei Fotos, nicht bei Dokumenten und Logos);
    /// Text und KI nur für Karten, die schon einen Volltext haben.
    /// `docsize` (nur zum Zählen): den Volltext-Test über die Schattentabelle `volltext_docsize` des FTS5-Index statt über `volltext` selbst
    /// (eine Zeile je Volltext-Zeile, Schlüssel = rowid): gemessen bei 50.000 Karten 11 statt 114–131 ms im Actor, gleiches Ergebnis.
    private static func tagsFilter(_ stufe: String, docsize: Bool = false) -> String {
        if stufe == "bild" { return "e.zustand='ok' AND e.kategorie='bild' AND e.vorschau IS NOT NULL" }
        let hatText = docsize ? "EXISTS(SELECT 1 FROM volltext_docsize v WHERE v.id=e.id)" : "EXISTS(SELECT 1 FROM volltext v WHERE v.rowid=e.id)"
        return "e.zustand='ok' AND e.kategorie NOT IN ('weblink','ordnerExtern') AND e.pfad NOT LIKE 'fundus-board://%' AND \(hatText)"
    }

    /// Die Warteschlange: Karten (aller Bretter), für die `stufe` noch nie, mit anderer Version oder nach einer Dateiänderung analysiert
    /// wurde. Nach Löschen + Undo fehlt die Zeile (Cascade) → die Karte taucht hier von selbst wieder auf. `ohne` = in diesem Lauf nicht
    /// lösbare IDs (sonst blockieren sie die Warteschlange), `nach` = nur Karten mit größerer ID (der Dienst geht so Stück für Stück
    /// durch, ohne eine wachsende Ausschlussliste mitzuführen). Legt die Tabellen an (nur der Dienst ruft das, wenn eine Stufe an ist).
    func tagsOffene(stufe: String, signatur: String, limit: Int, ohne: [Int], nach: Int = 0) -> [TagAuftrag] {
        tagsSchemaSicher()
        let ausschluss = ohne.isEmpty ? "" : "AND e.id NOT IN (\(ohne.map(String.init).joined(separator: ",")))"   // nur Ints → keine Injektion
        return db.lies("""
            SELECT e.id, e.name, e.vorschau FROM eintrag e
            LEFT JOIN tag_analysestand a ON a.eintrag_id=e.id AND a.quelle=?
            WHERE \(Ablage.tagsFilter(stufe)) \(ausschluss) AND e.id > ?
              AND (a.eintrag_id IS NULL OR a.signatur<>? OR a.datei_geaendert<>e.datei_geaendert)
            ORDER BY e.id LIMIT ?
        """, [.text(stufe), .ganz(nach), .text(signatur), .ganz(limit)]) { TagAuftrag(id: $0.ganz(0), name: $0.text(1), vorschau: $0.textOpt(2)) }
    }

    /// Eine einzelne Karte, falls `stufe` sie bearbeiten kann (gleiche Regeln wie die Warteschlange); sonst nil.
    func tagsAuftrag(_ id: Int, stufe: String) -> TagAuftrag? {
        db.lies("SELECT e.id, e.name, e.vorschau FROM eintrag e WHERE e.id=? AND \(Ablage.tagsFilter(stufe))", [.ganz(id)]) {
            TagAuftrag(id: $0.ganz(0), name: $0.text(1), vorschau: $0.textOpt(2))
        }.first
    }

    /// Ist die Stufe für diese Karte auf dem neuesten Stand (Version, Dateiänderung und – wenn angegeben – Textstand)?
    func tagsIstAktuell(_ id: Int, stufe: String, signatur: String, texthash: String? = nil) -> Bool {
        let zusatz = texthash == nil ? "" : "AND a.texthash=?"
        var werte: [Datenbank.Wert] = [.ganz(id), .text(stufe), .text(signatur)]
        if let texthash { werte.append(.text(texthash)) }
        return db.lies("""
            SELECT 1 FROM tag_analysestand a JOIN eintrag e ON e.id=a.eintrag_id
            WHERE a.eintrag_id=? AND a.quelle=? AND a.signatur=? AND a.datei_geaendert=e.datei_geaendert \(zusatz)
        """, werte) { $0.ganz(0) }.isEmpty == false
    }

    /// Der Anfang des indizierten Textes OHNE die vorangestellten Tags (`anreichern` stellt `tags + "\n"` voran); nil, wenn die Karte
    /// noch keinen Volltext hat. Liest nur den Anfang (der Volltext kann Megabyte groß sein).
    func tagsTextFuerAnalyse(_ id: Int, zeichen: Int = TagAnalyse.maxTextZeichen) -> String? {
        let zeile = db.lies("SELECT substr(v.inhalt, 1, ? + length(e.tags) + 1), e.tags FROM eintrag e JOIN volltext v ON v.rowid=e.id WHERE e.id=?",
                            [.ganz(zeichen), .ganz(id)]) { ($0.text(0), $0.text(1)) }.first
        guard let (inhalt, tags) = zeile else { return nil }
        let praefix = tags.isEmpty ? "" : tags + "\n"
        guard !praefix.isEmpty, inhalt.utf8.starts(with: praefix.utf8) else { return String(inhalt.prefix(zeichen)) }
        return String(String(decoding: Array(inhalt.utf8.dropFirst(praefix.utf8.count)), as: UTF8.self).prefix(zeichen))
    }

    /// Stichprobe für die Dokumenthäufigkeit (IDF): nur der Textanfang der zuletzt indizierten Karten genügt.
    func tagsStichprobe(limit: Int = 400, zeichen: Int = 4_000) -> [String] {
        db.lies("SELECT substr(inhalt,1,?) FROM volltext ORDER BY rowid DESC LIMIT ?", [.ganz(zeichen), .ganz(limit)]) { $0.text(0) }
    }

    /// Stand für die Anzeige „n von m Karten“: `moeglich` = Karten, die die Stufe bearbeiten kann; `erledigt` = davon mit aktuellem Stand.
    /// Legt nie die Tabellen an (ohne Tabelle: erledigt 0).
    func tagsZaehle(stufe: String, signatur: String) -> (erledigt: Int, moeglich: Int) {
        func da(_ tabelle: String) -> Bool { !db.lies("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [.text(tabelle)], { $0.ganz(0) }).isEmpty }
        let filter = Ablage.tagsFilter(stufe, docsize: da("volltext_docsize"))   // ohne FTS5 (reine Tabelle) bleibt der gewöhnliche Test
        guard da("tag_analysestand") else { return (0, db.lies("SELECT COUNT(*) FROM eintrag e WHERE \(filter)", [], { $0.ganz(0) }).first ?? 0) }
        // EIN Durchlauf statt zwei (der Filter prüft den Volltext je Karte)
        let z = db.lies("""
            SELECT COUNT(*), COUNT(a.eintrag_id) FROM eintrag e
            LEFT JOIN tag_analysestand a ON a.eintrag_id=e.id AND a.quelle=? AND a.signatur=? AND a.datei_geaendert=e.datei_geaendert
            WHERE \(filter)
        """, [.text(stufe), .text(signatur)]) { (moeglich: $0.ganz(0), erledigt: $0.ganz(1)) }.first
        return (z?.erledigt ?? 0, z?.moeglich ?? 0)
    }

    // MARK: Bildvektoren und Ähnlichkeit

    /// Der gespeicherte Feature Print einer Karte samt Revision; nil, wenn es keinen gibt.
    func tagsVektor(_ id: Int) -> (revision: Int, vektor: [Float])? {
        db.lies("SELECT revision,vektor FROM tag_bildvektor WHERE eintrag_id=?", [.ganz(id)]) { ($0.ganz(0), TagBildanalyse.vektor(blob: $0.daten(1))) }.first
    }

    /// Die ähnlichsten Karten (Brute Force, ohne alle Vektoren gleichzeitig im Speicher zu halten: 10.000 Vektoren ≈ 30 ms).
    /// shortcut: Brute Force im Actor, ab etwa 12.000 Bildvektoren hält ein Aufruf ihn über 20 ms (Messung der Prüfung); dann die Vektoren
    /// als flache Float-Matrix im Dienst halten (wie `SemantikIndex`) und mit vDSP vergleichen, Neuaufbau nur bei Änderung.
    /// Nur Vektoren derselben Revision sind vergleichbar. `hoechstens` = größte Distanz, die noch „ähnlich“ heißt; kleiner = ähnlicher.
    func tagsAehnliche(zu id: Int, revision: Int, maximal: Int = 8, hoechstens: Float = 0.6) -> [(id: Int, distanz: Float)] {
        guard let q = tagsVektor(id), q.revision == revision, !q.vektor.isEmpty else { return [] }
        let alle = db.lies("SELECT eintrag_id,vektor FROM tag_bildvektor WHERE revision=? AND eintrag_id<>?", [.ganz(revision), .ganz(id)]) {
            (id: $0.ganz(0), distanz: TagBildanalyse.distanz(q.vektor, TagBildanalyse.vektor(blob: $0.daten(1))))
        }
        return alle.filter { $0.distanz <= hoechstens }.sorted { $0.distanz != $1.distanz ? $0.distanz < $1.distanz : $0.id < $1.id }
            .prefix(maximal).map { $0 }
    }

    /// Tags der ähnlichsten Karten – in der Sprache des Nutzers, nicht in Vision-Vokabeln. 0,55 = klar dasselbe Motiv (gemessen:
    /// fremde Bilder liegen zu 99 % darüber, Licht-/Dunkel-Varianten derselben Szene zu 90 % darunter). Wird beim Anzeigen berechnet
    /// (nicht gespeichert): Die Tags der Nachbarn ändern sich laufend.
    func tagsNachbarTags(zu id: Int, revision: Int, hoechstens: Float = 0.55) -> [TagKandidaten.Kandidat] {
        var summe: [String: Double] = [:]
        for n in tagsAehnliche(zu: id, revision: revision, maximal: 5, hoechstens: hoechstens) {
            for t in Eintrag.zerlegeTags(tagsVon(n.id) ?? "") { summe[t, default: 0] += max(0.3, 0.9 - Double(n.distanz)) }
        }
        return summe.map { TagKandidaten.Kandidat(tag: $0.key, score: min(1, $0.value), quelle: "aehnlich") }
    }

    // MARK: Aufräumen

    /// Löscht höchstens `seite` Zeilen je Tabelle und meldet, wie viele es insgesamt WIRKLICH waren (0 = nichts mehr da, auch ohne
    /// Tabellen, oder alle Löschversuche scheiterten: schreibgeschützt, Datenträger voll – sonst liefe `while … > 0` endlos).
    /// In Stücken, damit „alles löschen“ bei großen Bibliotheken den Actor nicht am Stück belegt. `behalteAblehnungen`: die
    /// abgelehnten Vorschläge bleiben (beim Neuberechnen sollen sie nicht wiederkommen).
    func tagsLoescheSeite(_ seite: Int, behalteAblehnungen: Bool) -> Int {
        var summe = 0
        func raeume(_ tabelle: String, schluessel: String, bedingung: String = "") {
            let n = db.lies("SELECT COUNT(*) FROM (SELECT 1 FROM \(tabelle) \(bedingung) LIMIT ?)", [.ganz(seite)]) { $0.ganz(0) }.first ?? 0
            guard n > 0, db.schreibe("DELETE FROM \(tabelle) WHERE (\(schluessel)) IN (SELECT \(schluessel) FROM \(tabelle) \(bedingung) LIMIT ?)", [.ganz(seite)]) else { return }
            summe += db.lies("SELECT changes()") { $0.ganz(0) }.first ?? 0
        }
        raeume("tag_vorschlag", schluessel: "eintrag_id, tag", bedingung: behalteAblehnungen ? "WHERE abgelehnt=0" : "")
        raeume("tag_beschreibung", schluessel: "eintrag_id")
        raeume("tag_analysestand", schluessel: "eintrag_id, quelle")
        raeume("tag_bildvektor", schluessel: "eintrag_id")
        return summe
    }
}
