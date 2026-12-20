import Foundation

/// Stand der Hintergrundpflege für die Oberfläche („n von m Karten erfasst“).
struct SemantikFortschritt: Sendable, Equatable {
    var erfasst: Int      // Karten mit aktuellem Vektor
    var gesamt: Int       // Karten, die einen Vektor bekommen können (genug Text; Bildkarten ohne Text zählen nicht)
    var laeuft: Bool
}

/// Bedeutungssuche (Paket 3): findet Karten nach Bedeutung, nicht nur nach Wörtern („Preisangebot Kleidergeschäft“ findet
/// „Angebot Modehaus“). Einstiegspunkt für die Oberfläche; Details, Threading und Anbindung: Werkzeuge/logik/p3-semantik.md.
///
/// Opt-in, standardmäßig AUS (`UserDefaults` „semantikAktiv“): Solange sie aus ist, tut jeder Einstiegspunkt nichts, lädt kein
/// Modell und ändert die Datenbank nicht. Fehlt das Sprachmodell auf diesem Mac, oder gibt es noch keine Vektoren, liefert
/// `suche` nil und alles andere bleibt bei der Volltextsuche (FTS5), unverändert.
///
/// Eine Instanz je geöffneter Bibliothek (`Ablage`); das Modell (`SemantikEinbettung`) ist eine für die ganze App geteilte Instanz.
/// Alle Rechenarbeit läuft abseits des Haupt-Threads und außerhalb des `Ablage`-Actors; dieser sieht nur kurze Lese-/Schreibaufrufe.
actor Bedeutungssuche {
    /// Schlüssel der Einstellung (Bool, Standard false).
    static let schluesselAktiv = "semantikAktiv"

    private let ablage: Ablage
    /// Das geteilte Modell (`SemantikEinbettung.geteilt`); Tag-Vorschläge u. a. benutzen dieselbe Instanz (der Zugriff muss seriell sein).
    let einbettung: SemantikEinbettung
    private nonisolated(unsafe) let einstellungen: UserDefaults   // UserDefaults ist thread-sicher; `aktiviert` soll ohne `await` lesbar sein

    private var index = SemantikIndex.leer       // Matrix + Schwerpunkt im Speicher
    private var indexModell: String?
    private var indexAlt = true
    /// Die Pflege schreibt dauernd Vektoren (bei 50.000 Karten über eine Stunde); jede Suche würde die ganze Matrix neu lesen (bis 150 ms,
    /// 300 MB Spitze). Darum macht ihr Schreiben den Index nur „weich“ veraltet: Er wird höchstens einmal je `indexFrist` neu gebaut und
    /// nach dem Ende der Pflege immer. Eigene Eingriffe des Nutzers (`aktualisiere(karte:)`, Löschen, Aus/An) gelten sofort.
    private var indexWeich = false
    private var indexGebaut: ContinuousClock.Instant?
    private let indexFrist: Duration
    private var ladung: Task<SemantikIndex, Never>?   // die gerade laufende Ladung der Matrix (höchstens eine)
    /// Wie oft die Matrix neu aufgebaut wurde (Diagnose und Tests des Caches).
    private(set) var indexLadungen = 0

    private var pflege: Task<Void, Never>?
    private var gesamtBekannt: Int?
    private var fortschrittsnehmer: (@Sendable (SemantikFortschritt) -> Void)?

    init(ablage: Ablage, einbettung: SemantikEinbettung = .geteilt, einstellungen: UserDefaults = .standard, indexFrist: Duration = .seconds(30)) {
        self.ablage = ablage
        self.einbettung = einbettung
        self.einstellungen = einstellungen
        self.indexFrist = indexFrist
    }

    // MARK: Einstellung und Status

    /// Ist die Bedeutungssuche eingeschaltet? (Standard: nein.) Ohne `await` lesbar.
    nonisolated var aktiviert: Bool { einstellungen.bool(forKey: Bedeutungssuche.schluesselAktiv) }

    /// Schaltet ein oder aus. Ein: Hintergrundpflege starten. Aus: Pflege beenden, Modell und Speicher-Index freigeben.
    /// Die gespeicherten Vektoren bleiben (zum Löschen: `loescheAlles()`).
    func setzeAktiviert(_ an: Bool) async {
        einstellungen.set(an, forKey: Bedeutungssuche.schluesselAktiv)
        if an { starteSemantikPflege(); return }
        await stoppeSemantikPflege()
        await einbettung.entlade()
        index = .leer; indexAlt = true
        if aktiviert { starteSemantikPflege() }   // schnelles Aus/An: das spätere „an“ fand die abgebrochene, noch endende Pflege vor und startete nichts
    }

    /// Gibt es das Sprachmodell? Für die Statuszeile „Sprachmodell: vorhanden / nicht installiert“. Aus: prüft nur, ob die Sprachdaten
    /// auf diesem Mac liegen, und lädt nichts. An: lädt das Modell beim ersten Aufruf (50–650 ms, nicht im Haupt-Thread aufrufen)
    /// und sagt, ob es ladbar ist.
    func verfuegbar() async -> Bool {
        if aktiviert { return await einbettung.modell() != nil }
        return await einbettung.assetsVorhanden()
    }

    /// „n von m Karten erfasst“. `gesamt` zählt die Karten, die einen Vektor bekommen können (nach dem letzten Abgleich; davor
    /// grob: alle Karten mit Volltext). Billig genug zum Nachfragen; ändert die Datenbank nicht (legt auch die Tabelle nicht an).
    func zaehler() async -> (erfasst: Int, gesamt: Int) {
        var kennung: String?
        if aktiviert { kennung = await einbettung.modell()?.kennung }
        let erfasst = await ablage.semantikAnzahl(modell: kennung)
        let gesamt: Int
        if let bekannt = gesamtBekannt { gesamt = bekannt } else { gesamt = await ablage.semantikIndizierteKarten() }
        return (erfasst, max(erfasst, gesamt))
    }

    /// Fortschritts-Rückruf der Pflege (nach dem Abgleich, alle 10 Karten und am Ende). Wird auf einem Hintergrund-Executor
    /// gerufen – die Oberfläche wechselt selbst auf den Main-Actor. nil entfernt ihn.
    func beobachteFortschritt(_ nehmer: (@Sendable (SemantikFortschritt) -> Void)?) { fortschrittsnehmer = nehmer }

    // MARK: Hintergrundpflege

    var laeuft: Bool { pflege != nil }

    /// Startet die Hintergrundpflege (Priorität utility): Abgleich in kleinen Seiten, dann fehlende, veraltete und fremde
    /// Vektoren nachziehen, gedrosselt (`pause` je Karte, ×4 im Energiesparmodus, ×8 ab thermalState serious). Tut nichts, wenn
    /// die Funktion aus ist oder schon eine Pflege läuft. Selbstheilend: erfasst Tag-/Kommentaränderungen, Duplikate, Undo und
    /// Änderungen einer älteren App-Version; beendet sich auch, wenn die Funktion ausgeschaltet wird.
    func starteSemantikPflege(pause: Duration = .milliseconds(20)) {
        guard aktiviert, pflege == nil else { return }
        pflege = Task(priority: .utility) { [self] in
            await pflegeLauf(pause: pause)
            pflege = nil
        }
    }

    /// Bricht die Pflege ab und wartet, bis sie steht (höchstens die gerade laufende Karte, ≈ 30 ms). Gespeichertes bleibt;
    /// ein späterer Start macht dort weiter.
    func stoppeSemantikPflege() async {
        guard let t = pflege else { return }
        t.cancel()
        await t.value
    }

    /// Wartet, bis die laufende Pflege beendet ist (fertig oder abgebrochen); kehrt sofort zurück, wenn keine läuft.
    func warteAufPflege() async { await pflege?.value }

    private func pflegeLauf(pause: Duration) async {
        guard let m = await einbettung.modell() else { return }
        await gleicheAb(m, pause: pause)
        if indexWeich { indexAlt = true }                     // Ende der Pflege: die nächste Suche sieht alles
        let n = await ablage.semantikAnzahl(modell: m.kennung)
        melde(n, max(n, gesamtBekannt ?? n), laeuft: false)   // auch nach einem Abbruch: Die Oberfläche erfährt, dass die Pflege steht
    }

    private func gleicheAb(_ m: SemantikModell, pause: Duration) async {
        // 1. Abgleich: seitenweise, damit die Ablage nie lange belegt ist; die Rechenarbeit (Texte, Hash) bleibt hier.
        var offen: [Int] = [], aktuell = 0, ab = 0, seiten = 0
        while aktiviert, !Task.isCancelled {
            let seite = await ablage.semantikSeite(ab: ab, seite: Semantik.seitenGroesse)
            guard let letzte = seite.last else { break }
            ab = letzte.id
            seiten += 1
            if seiten % 20 == 0 { await drossle(pause) }   // ohne Pause rechnete der Abgleich bei 50.000 Karten 4 s lang auf einem Kern durch
            for z in seite {
                switch Semantik.pruefe(z, modell: m.kennung).bedarf {
                case .aktuell: aktuell += 1
                case .neu: offen.append(z.id)
                case .entfernen: await ablage.semantikLoescheVektor(z.id); indexWeich = true
                case .keiner: break
                }
            }
        }
        guard aktiviert, !Task.isCancelled else { return }
        let gesamt = aktuell + offen.count
        gesamtBekannt = gesamt
        // 2. Einbetten, gedrosselt.
        var erfasst = aktuell
        melde(erfasst, gesamt, laeuft: true)
        for id in offen {
            guard aktiviert, !Task.isCancelled else { break }
            if await erfasse(id, m, weich: true) {
                erfasst += 1
                if erfasst % 10 == 0 { melde(erfasst, gesamt, laeuft: true) }
            }
            await drossle(pause)   // auch nach einer Karte ohne neuen Vektor: Lesen und Hashen kosten ebenfalls Rechenzeit
        }
    }

    /// Die Pause zwischen zwei Arbeitsschritten, im Energiesparmodus und bei Hitze länger.
    private func drossle(_ pause: Duration) async {
        guard pause > .zero else { return }
        let p = ProcessInfo.processInfo
        try? await Task.sleep(for: pause * Semantik.pausenFaktor(energiesparmodus: p.isLowPowerModeEnabled, thermisch: p.thermalState))
    }

    private func melde(_ erfasst: Int, _ gesamt: Int, laeuft: Bool) {
        fortschrittsnehmer?(SemantikFortschritt(erfasst: erfasst, gesamt: gesamt, laeuft: laeuft))
    }

    /// Eine Karte auf den aktuellen Stand bringen. true = neuer Vektor geschrieben.
    private func erfasse(_ id: Int, _ m: SemantikModell, weich: Bool = false) async -> Bool {
        func veraltet() { if weich { indexWeich = true } else { indexAlt = true } }
        guard let z = await ablage.semantikKarte(id) else { return false }
        let p = Semantik.pruefe(z, modell: m.kennung)
        switch p.bedarf {
        case .aktuell, .keiner: return false
        case .entfernen:
            await ablage.semantikLoescheVektor(id); veraltet()
            return false
        case .neu:
            guard let v = await einbettung.kartenVektor(p.texte) else { return false }
            let ok = await ablage.semantikSetzeVektor(id, modell: m.kennung, vektor: v, quellhash: p.hash)
            if ok { veraltet() }
            return ok
        }
    }

    /// Eine Karte sofort auf den neuen Stand bringen (≈ 15–55 ms), nachdem ihr Volltext, ihre Tags oder ihr Kommentar geändert
    /// wurden – ohne Gesamtabgleich und ohne Drosselung. Nach `Ablage.setzeInhalt` aufrufen (außerhalb der Index-Drossel).
    /// Tut nichts, wenn die Funktion aus ist.
    func aktualisiere(karte id: Int) async {
        guard aktiviert, let m = await einbettung.modell() else { return }
        _ = await erfasse(id, m)
    }

    // MARK: Suche

    /// Die Karten mit der ähnlichsten Bedeutung (zentrierter Kosinus gegen den Schwerpunkt der Bibliothek, beste zuerst).
    /// `wert` taugt nur zur Diagnose – nie anzeigen (Werte sind niedrig und eng, es gibt keinen brauchbaren Schwellenwert).
    /// IDs gelöschter Karten können vorkommen. nil = nicht möglich (aus, kein Modell, noch keine Vektoren, leere Anfrage).
    func aehnliche(zu text: String, k: Int = Semantik.listenLaenge) async -> [(id: Int, wert: Float)]? {
        guard aktiviert, let m = await einbettung.modell() else { return nil }
        let roh = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !roh.isEmpty else { return nil }
        let ix = await aktuellerIndex(m)
        guard !ix.ids.isEmpty, let q = await einbettung.vektor(roh) else { return nil }
        return ix.beste(q, k: k)
    }

    /// Hybride Suche: Bedeutungs-Rangliste und ODER-Volltext-Rangliste (bm25), zusammengeführt per Reciprocal Rank Fusion.
    /// Liefert höchstens `limit` Karten ohne die IDs in `ausser` (z. B. die Treffer der gewöhnlichen Suche), rangbasiert:
    /// `rang` 1 = beste. Keine Prozentwerte. nil = keine Bedeutungssuche möglich: Die Oberfläche zeigt dann nur die gewohnten
    /// Treffer. Wartet bei laufender Pflege höchstens auf die gerade laufende Karten-Einbettung (≈ 30 ms).
    func suche(_ text: String, limit: Int = 8, ausser: Set<Int> = []) async -> [(eintragID: Int, rang: Int)]? {
        guard let treffer = await aehnliche(zu: text) else { return nil }
        let vorhanden = await ablage.semantikVorhandene(treffer.map { $0.id })   // Löschen und Undo erfährt die Matrix nicht
        let woerter = await ablage.semantikRanglisteOder(text)
        let ids = Semantik.rrf([treffer.map { $0.id }.filter { vorhanden.contains($0) }, woerter])
        return ids.filter { !ausser.contains($0) }.prefix(max(limit, 0)).enumerated().map { (eintragID: $1, rang: $0 + 1) }
    }

    /// Verwirft die Matrix im Speicher (sie wird bei der nächsten Suche neu gelesen). Nötig nur nach Änderungen an `vektor`
    /// außerhalb dieser Klasse; eigene Schreibvorgänge und Löschungen erledigen das selbst (die der Pflege höchstens alle `indexFrist`).
    func invalidiere() { indexAlt = true }

    /// Matrix und Schwerpunkt: wird nur neu aufgebaut, wenn eigene Schreibvorgänge oder ein Modellwechsel sie veraltet haben.
    /// Läuft gerade eine Ladung, warten alle Aufrufer auf sie: Sonst sähe eine zweite, gleichzeitige Suche den leeren Altstand.
    private func aktuellerIndex(_ m: SemantikModell) async -> SemantikIndex {
        if let l = ladung { return await l.value }
        let jetzt = ContinuousClock.now
        let weichFaellig = indexWeich && indexGebaut.map { jetzt - $0 >= indexFrist } != false
        guard indexAlt || weichFaellig || indexModell != m.kennung else { return index }
        indexAlt = false; indexWeich = false; indexModell = m.kennung; indexGebaut = jetzt   // VOR dem Lesen: Änderungen währenddessen markieren neu
        indexLadungen += 1
        let l = Task { await liesIndex(m) }
        ladung = l
        let neu = await l.value
        ladung = nil
        if aktiviert { index = neu }                        // zwischenzeitlich ausgeschaltet: nichts im Speicher behalten
        return neu
    }

    /// Liest alle Vektoren des Modells in Seiten à 1000 Zeilen (≈ 3 ms je Aufruf der Ablage).
    private func liesIndex(_ m: SemantikModell) async -> SemantikIndex {
        var ids: [Int] = [], matrix: [Float] = [], ab = 0
        while true {
            let seite = await ablage.semantikLadeSeite(modell: m.kennung, ab: ab, seite: 1000)
            guard let letzte = seite.last else { break }
            ab = letzte.id
            for z in seite { if let v = Semantik.vektor(z.daten, dim: m.dim) { ids.append(z.id); matrix.append(contentsOf: v) } }
        }
        return SemantikIndex(ids: ids, matrix: matrix, dim: m.dim)
    }

    // MARK: Aufräumen

    /// Löscht alle Vektoren (Pflege wird vorher beendet). Danach findet die Bedeutungssuche nichts, bis `starteSemantikPflege`
    /// sie neu berechnet. Die Datei der Bibliothek schrumpft dadurch nicht (SQLite gibt den Platz erst bei VACUUM zurück).
    func loescheAlles() async {
        await stoppeSemantikPflege()
        while await ablage.semantikLoescheSeite(500) > 0 {}
        index = .leer; indexAlt = true
    }

    /// „Neu aufbauen“: alles löschen und die Pflege neu starten (nur, wenn die Funktion an ist).
    func berechneNeu(pause: Duration = .milliseconds(20)) async {
        await loescheAlles()
        starteSemantikPflege(pause: pause)
    }
}
