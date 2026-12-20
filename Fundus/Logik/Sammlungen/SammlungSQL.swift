import Foundation

/// Übersetzt eine Abfrage in SQL über die Tabelle `eintrag` (Alias `e`). Reine Funktion, ohne Datenbankzugriff.
///
/// Regeln, damit SQL und Swift (`SammlungPruefer`) dasselbe liefern:
/// - Jedes Teilstück ergibt 0 oder 1, nie NULL (NULL würde unter `NOT` verschwinden). Darum `COALESCE`, `IS`, `IS NOT NULL`.
/// - Texte wörtlich mit `instr` und gebundenen Parametern (kein `LIKE`: „_“ und „%“ sind darin Platzhalter, und „lower“ kennt nur ASCII).
///   Gefaltet wird mit den SQL-Funktionen `fundus_falte`/`fundus_tags`, die dieselben Swift-Funktionen aufrufen wie die Swift-Auswertung
///   (Ablage+Sammlungen.swift legt sie an der Verbindung an; sie stehen nie im gespeicherten Schema).
/// - Zeitgrenzen rechnet Swift aus „jetzt“ (nie SQLite-`'now'`) und bindet sie.
enum SammlungSQL {
    /// `WHERE`-Ausdruck (ohne das Wort) und die Werte für seine `?`, in Reihenfolge.
    static func wo(_ abfrage: SammlungAbfrage, jetzt: Date) -> (sql: String, werte: [Datenbank.Wert]) {
        if abfrage.bedingungen.isEmpty { return (abfrage.kombinator == .alle ? "1" : "0", []) }
        var teile: [String] = []
        var werte: [Datenbank.Wert] = []
        for b in abfrage.bedingungen {
            if case .unbekannt = b.art { teile.append("0"); continue }       // nie negiert, wie in `SammlungPruefer`
            let (s, w) = teil(b.art, jetzt: jetzt)
            teile.append(b.nicht ? "NOT (\(s))" : "(\(s))")
            werte += w
        }
        return (verbinde(teile[...], abfrage.kombinator == .alle ? " AND " : " OR "), werte)
    }

    /// SQLite liest `a AND b AND …` als Baum, so tief wie lang (Grenze 1000 Ebenen): Mit mehr Bedingungen scheiterte `prepare`, und die
    /// Sammlung zeigte still nichts. Darum in Hälften klammern (Reihenfolge der `?` bleibt); die Tiefe wächst nur noch logarithmisch.
    private static func verbinde(_ t: ArraySlice<String>, _ op: String) -> String {
        guard t.count > 50 else { return "(" + t.joined(separator: op) + ")" }
        let mitte = t.startIndex + t.count / 2
        return "(" + verbinde(t[..<mitte], op) + op + verbinde(t[mitte...], op) + ")"
    }

    /// `ORDER BY`-Liste (ohne das Wort); Gleichstand immer nach `id`, Unbekanntes (0) zuletzt.
    static func sortierung(_ s: SammlungSortierung) -> String {
        switch s {
        case .id: return "e.id"
        case .hinzugefuegtNeuZuerst: return "e.erstellt DESC, e.id"
        case .geaendertNeuZuerst: return "e.datei_geaendert DESC, e.id"
        case .aeltesteAktivitaetZuerst: return "(max(e.datei_geaendert, e.erstellt) <= 0), max(e.datei_geaendert, e.erstellt), e.id"
        }
    }

    private static func platzhalter(_ n: Int) -> String { Array(repeating: "?", count: n).joined(separator: ",") }

    private static func teil(_ art: SammlungBedingung.Art, jetzt: Date) -> (String, [Datenbank.Wert]) {
        switch art {
        case .kategorie(let w):
            return w.isEmpty ? ("0", []) : ("e.kategorie IN (\(platzhalter(w.count)))", w.map { .text($0) })
        case .endung(let w):
            return w.isEmpty ? ("0", []) : ("fundus_falte(e.endung) IN (\(platzhalter(w.count)))", w.map { .text(Sammlungen.endungsSchluessel($0)) })
        case .name(let t):
            let n = Sammlungen.falte(t)
            return n.isEmpty ? ("1", []) : ("instr(fundus_falte(e.name), ?) > 0", [.text(n)])
        case .tag(let t):
            guard let n = Sammlungen.tagNadel(t) else { return ("0", []) }
            return ("instr(fundus_tags(e.tags), ?) > 0", [.text(n)])
        case .tagsVorhanden:
            return ("fundus_tags(e.tags) <> ''", [])
        case .kommentarVorhanden:
            return ("trim(e.kommentar, ' ' || char(9) || char(10) || char(13)) <> ''", [])
        case .lesezeichenVorhanden:
            return ("COALESCE(e.lesezeichen, '') <> ''", [])
        case .farbe(let f):
            switch f {
            case .irgendeine: return ("(COALESCE(e.farbhex, '') <> '' OR e.farbe <> 0)", [])
            case .palette(let i): return ("e.farbe = ?", [.ganz(i)])
            case .hex(let h):
                let w = Sammlungen.hexSchluessel(h)
                return w.isEmpty ? ("0", []) : ("lower(replace(COALESCE(e.farbhex, ''), '#', '')) = ?", [.text(w)])
            }
        case .defekt:
            return ("e.zustand = 'defekt'", [])
        case .geaendert(let z): return zeit("e.datei_geaendert", z, jetzt)
        case .hinzugefuegt(let z): return zeit("e.erstellt", z, jetzt)
        case .aktivitaet(let z): return zeit("max(e.datei_geaendert, e.erstellt)", z, jetzt)
        case .leinwand(let i):
            return ("e.board_id = ?", [.ganz(i)])
        case .mappe(let i):
            guard let id = i else { return ("e.ordner_id IS NOT NULL", []) }
            return ("e.ordner_id IS ?", [.ganz(id)])
        case .bereich(let i):
            let wo = "EXISTS(SELECT 1 FROM rahmen r WHERE r.board_id = e.board_id AND (e.x + e.breite / 2.0) BETWEEN r.x AND (r.x + r.breite)"
                + " AND (e.y + e.hoehe / 2.0) BETWEEN r.y AND (r.y + r.hoehe)"
            guard let id = i else { return (wo + ")", []) }
            return (wo + " AND r.id = ?)", [.ganz(id)])
        case .unbekannt:
            return ("0", [])
        }
    }

    private static func zeit(_ spalte: String, _ z: SammlungBedingung.Zeit, _ jetzt: Date) -> (String, [Datenbank.Wert]) {
        switch z {
        case .innerhalb(let t): return ("(\(spalte) > 0 AND \(spalte) >= ?)", [.komma(Sammlungen.schwelle(jetzt: jetzt, tage: t))])
        case .vor(let t): return ("(\(spalte) > 0 AND \(spalte) < ?)", [.komma(Sammlungen.schwelle(jetzt: jetzt, tage: t))])
        case .unbekannt: return ("\(spalte) <= 0", [])
        }
    }
}
