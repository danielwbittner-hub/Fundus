import SwiftUI
import Combine

/// Was die Sammlungen-Liste zeigt: eine gespeicherte Sammlung oder eine (nicht gespeicherte) Vorlage.
enum SammlungsQuelle: Hashable, Identifiable {
    case gespeichert(Int)
    case vorlage(String)

    var id: String {
        switch self {
        case .gespeichert(let i): return "s\(i)"
        case .vorlage(let k): return "v\(k)"
        }
    }
}

/// Entwurf im Regel-Editor (Sheet). `abfrageGeaendert` ist die Schutzvorrichtung: Nur wenn die Regel wirklich angefasst wurde, wird
/// sie beim Sichern ersetzt – sonst bleibt der gespeicherte Text unverändert (auch ein unlesbarer oder aus einer neueren Version).
struct SammlungsEntwurf: Identifiable, Equatable {
    let id = UUID()
    var sammlungID: Int?            // nil = neue Sammlung
    var name: String
    var symbol: String
    var abfrage: SammlungAbfrage
    var abfrageGeaendert = false
    /// Die gespeicherte Regel war nicht lesbar (kommt als `trifftNie` zurück): Name und Symbol sind änderbar, die Regel nicht.
    var unlesbar = false
}

/// Die Filter der Zeitleiste „Aktivität“.
enum AktivitaetsFilter: String, CaseIterable, Identifiable {
    case geaendert, neu, unberuehrt, ohneMappe, ohneTags, fehlend

    var id: String { rawValue }

    var vorlage: SammlungVorlage {
        switch self {
        case .geaendert: return Aktivitaet.zuletztGeaendert()
        case .neu: return Aktivitaet.zuletztHinzugefuegt()
        case .unberuehrt: return Aktivitaet.langeUnberuehrt()
        case .ohneMappe: return Aktivitaet.ohneMappeOderBereich()
        case .ohneTags: return Aktivitaet.ohneTags()
        case .fehlend: return Aktivitaet.fehlendeDateien()
        }
    }
    var titel: String {
        switch self {
        case .geaendert: return "Zuletzt geändert"
        case .neu: return "Neu hinzugefügt"
        case .unberuehrt: return "Lange unberührt"
        case .ohneMappe: return "Ohne Mappe/Bereich"
        case .ohneTags: return "Ohne Schlagworte"
        case .fehlend: return "Fehlende Dateien"
        }
    }
    /// Was der Filter genau zeigt (Tooltip und VoiceOver-Hinweis); die Schwellen stehen in `SammlungVorlagen`.
    var erklaerung: String {
        switch self {
        case .geaendert: return "Karten nach dem Datum der letzten Änderung, die jüngsten zuerst"
        case .neu: return "Karten, die in den letzten \(SammlungVorlagen.neuTage) Tagen hinzugekommen sind"
        case .unberuehrt: return "Karten, die seit über \(SammlungVorlagen.unberuehrtTage) Tagen weder geändert noch hinzugefügt wurden"
        case .ohneMappe: return "Karten, die in keiner Mappe und keinem Bereich liegen"
        case .ohneTags: return "Karten ohne Schlagwort"
        case .fehlend: return "Karten, deren Datei nicht mehr am gemerkten Ort liegt"
        }
    }
    /// Das Datum, nach dem die Zeitleiste gruppiert: bei „geändert“ und „neu“ das jeweilige, sonst das jüngere von beiden.
    func datum(_ k: SammlungKarte) -> Date? {
        switch self {
        case .geaendert: return k.geaendertAm
        case .neu: return k.hinzugefuegtAm
        default: return [k.geaendertAm, k.hinzugefuegtAm].compactMap { $0 }.max()
        }
    }
}

/// Die reine Auswertung der Versionsgruppen für die Oberfläche (läuft abseits des Haupt-Threads).
enum VersionsAuswertung {
    struct Ergebnis: Equatable, Sendable {
        var gruppen: [Versionsgruppe] = []
        var gruppeVon: [Int: Int] = [:]        // Karten-ID → Index in `gruppen`
        var neuere: [Int: String] = [:]        // Karten-ID → Name der aktuellen Fassung (nur bei sicherer Erkennung)
    }

    static func berechne(_ karten: [VersionsKarte]) -> Ergebnis {
        // Reine Datums-Reihen („Protokoll 2024-03-01“ …) können Serien verschiedener Dokumente sein – die Oberfläche lässt sie weg.
        let gruppen = Versionen.gruppiere(karten).filter { !$0.nurDatum }
        let jeID = Dictionary(karten.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var e = Ergebnis(gruppen: gruppen)
        for (i, g) in gruppen.enumerated() {
            for m in g.mitglieder { e.gruppeVon[m.id] = i }
            guard let a = jeID[g.aktuell.id] else { continue }
            let za = Versionen.zerlege(name: a.name, endung: a.endung)
            for m in g.veraltet {
                guard let k = jeID[m.id] else { continue }
                if sichereNeuere(alt: Versionen.zerlege(name: k.name, endung: k.endung), aktuell: za) { e.neuere[m.id] = a.name }
            }
        }
        return e
    }

    /// Höchste Erkennungssicherheit für das Symbol auf der Karte: Die aktuelle Fassung trägt „final“ und die alte nicht – oder beide
    /// tragen eine Versionsnummer (v1, v2 …) und die aktuelle ist größer. Datum, Größe, Kopienummer und „alt/neu“ reichen nie.
    static func sichereNeuere(alt: Versionen.Zerlegung, aktuell: Versionen.Zerlegung) -> Bool {
        func version(_ z: Versionen.Zerlegung) -> Int? {
            z.marken.compactMap { if case .version(let v) = $0.art { return v }; return nil }.max()
        }
        func endfassung(_ z: Versionen.Zerlegung) -> Bool { z.marken.contains { if case .endfassung = $0.art { return true }; return false } }
        if endfassung(aktuell) { return !endfassung(alt) }
        if !endfassung(alt), let a = version(aktuell), let b = version(alt) { return a > b }
        return false
    }
}

/// Zustand der Seitenleisten-Abschnitte „Sammlungen“ und „Aktivität“ sowie der Versionsgruppen. Eine eigene Klasse, damit ein
/// Nachladen nicht alle Karten der Leinwand neu zeichnet; geladen wird von den Ansichten (`.task`), nie beim Start.
@MainActor
final class SammlungenModell: ObservableObject {
    private unowned let app: AppModell
    init(app: AppModell) { self.app = app }

    /// So viele Zeilen zeigt eine Ergebnisliste höchstens (der Rest wird als „… und n weitere“ gezählt).
    static let listenLimit = 200

    // Sammlungen
    @Published private(set) var gespeichert: [Sammlung] = []
    @Published private(set) var zaehler: [String: Int] = [:]          // SammlungsQuelle.id → Treffer
    @Published private(set) var offen: SammlungsQuelle?
    @Published private(set) var ergebnis: [SammlungKarte] = []
    @Published private(set) var ergebnisGesamt = 0
    @Published private(set) var vorschauNamen: [Int: String] = [:]    // Karten-ID → Dateiname der Vorschau
    // Aktivität
    @Published var filter: AktivitaetsFilter = .geaendert   // geladen wird von der Ansicht (`.task(id:)`), nicht hier
    @Published private(set) var zeitleiste: [AktivitaetsAbschnitt<SammlungKarte>] = []
    @Published private(set) var zeitleisteGesamt = 0
    // Versionen
    @Published private(set) var versionen = VersionsAuswertung.Ergebnis()
    private var boardVon: [Int: Int] = [:]
    private var token = (liste: 0, ergebnis: 0, aktivitaet: 0, versionen: 0)

    // Aktualität: Die Ansichten laden bei jeder Änderung von `stand` neu (`.task(id:)`). Er steigt, wenn sich an den Karten etwas geändert hat,
    // das eine Sammlung betrifft (Schlagworte, Kommentar, Farbe, Symbol, Name, Zustand, Anzahl) – entprellt, damit ein Zug an 300 Karten
    // oder eine Tippfolge nur einmal abfragt; reine Verschiebungen zählen nicht.
    @Published private(set) var stand = 0
    private var signatur = 0
    private var abo: AnyCancellable?

    func beobachte() {
        abo = app.$eintraege.dropFirst().debounce(for: .milliseconds(700), scheduler: RunLoop.main).sink { [weak self] karten in
            guard let self else { return }
            var h = Hasher()
            for e in karten {
                h.combine(e.id); h.combine(e.name); h.combine(e.tags); h.combine(e.kommentar)
                h.combine(e.farbhex); h.combine(e.symbol); h.combine(e.zustand); h.combine(e.pfad)
            }
            let s = h.finalize()
            if s != self.signatur { self.signatur = s; self.stand += 1; Task { await self.ladeVersionen() } }   // Versions-Badges folgen Hinzufügen, Löschen und Umbenennen
        }
    }

    /// Lädt Liste, Ergebnis und Aktivität neu (z. B. wenn Dateizeiten nachgetragen wurden).
    func aktualisiere() { stand += 1 }

    /// Alles vergessen, was zur bisherigen Bibliothek gehört (beim Öffnen einer anderen): IDs beginnen in jeder Datenbank bei 1, Reste
    /// würden fälschlich auf Karten der neuen passen.
    func zuruecksetzen() {
        token.liste += 1; token.ergebnis += 1; token.aktivitaet += 1; token.versionen += 1
        gespeichert = []; zaehler = [:]; offen = nil; ergebnis = []; ergebnisGesamt = 0; vorschauNamen = [:]
        zeitleiste = []; zeitleisteGesamt = 0; versionen = VersionsAuswertung.Ergebnis(); boardVon = [:]
        signatur = 0
        stand += 1
    }

    static func kartenText(_ n: Int) -> String { n == 1 ? "1 Karte" : "\(n) Karten" }

    // MARK: Liste und Ergebnis

    struct Beschreibung { var name: String; var symbol: String; var abfrage: SammlungAbfrage; var sortierung: SammlungSortierung }

    func beschreibung(_ q: SammlungsQuelle) -> Beschreibung? {
        switch q {
        case .gespeichert(let id):
            return gespeichert.first { $0.id == id }.map { Beschreibung(name: $0.name, symbol: $0.symbol, abfrage: $0.abfrage, sortierung: .id) }
        case .vorlage(let k):
            return SammlungVorlagen.alle.first { $0.schluessel == k }.map { Beschreibung(name: $0.name, symbol: $0.symbol, abfrage: $0.abfrage, sortierung: $0.sortierung) }
        }
    }

    func ladeListe() async {
        guard let ablage = app.ablage else { return }
        token.liste += 1
        let t = token.liste
        let eigene = await ablage.sammlungen()
        var z: [String: Int] = [:]
        for s in eigene { z[SammlungsQuelle.gespeichert(s.id).id] = await ablage.sammlungAnzahl(s.abfrage) }
        for v in SammlungVorlagen.alle { z[SammlungsQuelle.vorlage(v.schluessel).id] = await ablage.sammlungAnzahl(v.abfrage) }
        guard t == token.liste else { return }
        gespeichert = eigene
        zaehler = z
        if case .gespeichert(let id)? = offen, !eigene.contains(where: { $0.id == id }) { oeffne(nil) }   // gelöscht (z. B. anderswo)
    }

    func oeffne(_ q: SammlungsQuelle?) {
        offen = q
        ergebnis = []
        ergebnisGesamt = 0
        token.ergebnis += 1
        if q != nil { Task { await ladeErgebnis() } }
    }

    func ladeErgebnis() async {
        guard let q = offen, let ablage = app.ablage, let d = beschreibung(q) else { return }
        token.ergebnis += 1
        let t = token.ergebnis
        let karten = await ablage.sammlungKarten(d.abfrage, sortierung: d.sortierung, limit: Self.listenLimit)
        let gesamt = await ablage.sammlungAnzahl(d.abfrage)
        let v = await ablage.vorschauNamen(karten.map(\.id))
        guard t == token.ergebnis else { return }
        ergebnis = karten
        ergebnisGesamt = gesamt
        vorschauNamen.merge(v) { _, neu in neu }
    }

    /// „Auf Leinwand hervorheben“: Karten der geöffneten Sammlung auf DIESER Leinwand bleiben hell, alle übrigen werden gedimmt
    /// (nur Darstellung). Ein zweiter Aufruf schaltet die Hervorhebung wieder aus.
    func schalteHervorhebung() async {
        if app.hervorhebung != nil { app.hervorhebung = nil; return }
        guard let q = offen, let ablage = app.ablage, let d = beschreibung(q) else { return }
        let alle = Set(await ablage.sammlungIDs(d.abfrage))
        let hier = Set(app.eintraege.map(\.id)).intersection(alle)
        if hier.isEmpty {
            app.exportMeldung = alle.isEmpty ? "Die Sammlung hat keine Karten." : "Keine Karte der Sammlung auf dieser Leinwand."
            return
        }
        app.hervorhebung = hier
        app.hervorhebungAnderswo = alle.count - hier.count   // die Pille oben nennt es; ein zusätzlicher Toast meldete denselben Zustand ein zweites Mal
    }

    func springe(_ k: SammlungKarte) { app.springeZu(karte: k.id, board: k.boardID) }

    // MARK: Anlegen, Bearbeiten, Löschen

    func neueSammlung() {
        app.sammlungEditor = SammlungsEntwurf(sammlungID: nil, name: "", symbol: "tray.full", abfrage: SammlungAbfrage(.alle, []))
    }

    func bearbeite(_ s: Sammlung) {
        let unlesbar = s.abfrage == .trifftNie
        app.sammlungEditor = SammlungsEntwurf(sammlungID: s.id, name: s.name, symbol: s.symbol, abfrage: s.abfrage, unlesbar: unlesbar)
    }

    /// Sichert den Entwurf. `false` = nichts geändert (die Meldung steht dann schon im Toast, das Sheet bleibt offen).
    func sichere(_ e: SammlungsEntwurf) async -> Bool {
        guard let ablage = app.ablage else { return false }
        if let id = e.sammlungID {
            let ok = await ablage.aendereSammlung(id, name: e.name, symbol: e.symbol, abfrage: e.abfrageGeaendert ? e.abfrage : nil)
            if !ok { app.exportMeldung = "Die Sammlung konnte nicht gesichert werden."; return false }
        } else if await ablage.legeSammlungAn(name: e.name, symbol: e.symbol, abfrage: e.abfrage) == nil {
            app.exportMeldung = "Die Sammlung konnte nicht angelegt werden."
            return false
        }
        await ladeListe()
        await ladeErgebnis()
        return true
    }

    /// Eine Vorlage als eigene Sammlung übernehmen.
    func uebernimm(_ v: SammlungVorlage) {
        Task {
            guard let ablage = app.ablage else { return }
            guard let neu = await ablage.legeSammlungAn(name: v.name, symbol: v.symbol, abfrage: v.abfrage) else {
                app.exportMeldung = "Die Sammlung konnte nicht angelegt werden."; return
            }
            await ladeListe()
            app.exportMeldung = "„\(neu.name)“ ist jetzt eine eigene Sammlung."
        }
    }

    func dupliziere(_ s: Sammlung) {
        guard s.abfrage != .trifftNie else { app.exportMeldung = "Diese Sammlung hat eine nicht lesbare Regel und lässt sich nicht duplizieren."; return }
        Task {
            guard await app.ablage?.legeSammlungAn(name: s.name + " Kopie", symbol: s.symbol, abfrage: s.abfrage) != nil else {
                app.exportMeldung = "Die Sammlung konnte nicht dupliziert werden."; return
            }
            await ladeListe()
        }
    }

    func loesche(_ s: Sammlung) {
        Task {
            await app.ablage?.loescheSammlung(s.id)
            if offen == .gespeichert(s.id) { oeffne(nil) }
            await ladeListe()
        }
    }

    /// Verschiebt eine eigene Sammlung um eine Stelle. Das Ergebnis des Speicherns entscheidet (false = die Reihenfolge blieb).
    func verschiebe(_ s: Sammlung, um schritt: Int) {
        var ids = gespeichert.map(\.id)
        guard let i = ids.firstIndex(of: s.id), ids.indices.contains(i + schritt) else { return }
        ids.swapAt(i, i + schritt)
        Task {
            if await app.ablage?.ordneSammlungen(ids) != true { app.exportMeldung = "Die Reihenfolge konnte nicht gesichert werden." }
            await ladeListe()
        }
    }

    // MARK: Aktivität

    func ladeAktivitaet() async {
        guard let ablage = app.ablage else { return }
        token.aktivitaet += 1
        let t = token.aktivitaet
        let f = filter, v = filter.vorlage
        let karten = await ablage.sammlungKarten(v.abfrage, sortierung: v.sortierung, limit: 300)
        let gesamt = await ablage.sammlungAnzahl(v.abfrage)
        let namen = await ablage.vorschauNamen(karten.map(\.id))
        guard t == token.aktivitaet else { return }
        zeitleiste = Aktivitaet.zeitleiste(karten, datum: { f.datum($0) }, jetzt: Date())
        zeitleisteGesamt = gesamt
        vorschauNamen.merge(namen) { _, neu in neu }
    }

    // MARK: Versionen

    /// Berechnet die Versionsgruppen der ganzen Bibliothek neu (entprellt, abseits des Haupt-Threads) und veröffentlicht das Ergebnis
    /// einmal – jede Veröffentlichung zeichnet die Karten neu.
    func ladeVersionen() async {
        guard let ablage = app.ablage else { return }
        token.versionen += 1
        let t = token.versionen
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard t == token.versionen else { return }
        let (karten, boards) = await ablage.versionsKarten()
        let neu = await Task.detached(priority: .utility) { VersionsAuswertung.berechne(karten) }.value
        guard t == token.versionen else { return }
        boardVon = boards
        if neu != versionen { versionen = neu }
        if neu.neuere != app.neuereVersion { app.neuereVersion = neu.neuere }
    }

    func gruppe(fuer id: Int) -> Versionsgruppe? { versionen.gruppeVon[id].map { versionen.gruppen[$0] } }

    func springeZuVersion(_ id: Int) {
        guard let board = boardVon[id] else { return }
        app.springeZu(karte: id, board: board)
    }

    /// „Ältere Versionen auswählen“: markiert die älteren Fassungen dieser Karte auf der Leinwand – sonst nichts (kein Löschen, kein Verschieben).
    func waehleAeltere(von id: Int) {
        guard let g = gruppe(fuer: id) else { return }
        let hier = Set(app.eintraege.map(\.id))
        let ids = g.veraltet.map(\.id).filter { hier.contains($0) }
        if ids.isEmpty { app.exportMeldung = "Keine älteren Versionen auf dieser Leinwand."; return }
        if ids.count == 1 { app.einzelAuswahl(.karte(ids[0])); return }
        app.markierung = Set(ids.map { .karte($0) })
        app.auswahl = nil
        let anderswo = g.veraltet.count - ids.count
        app.exportMeldung = "\(ids.count) ältere Versionen ausgewählt" + (anderswo > 0 ? " · \(anderswo) auf anderen Leinwänden" : "")
    }
}
