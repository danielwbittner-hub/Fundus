import Foundation

/// Stand der Hintergrundanalyse für die Oberfläche („n von m Karten“, je Stufe). Eine ausgeschaltete Stufe zählt 0 von 0.
struct TagFortschritt: Sendable, Equatable {
    struct Teil: Sendable, Equatable {
        var erledigt: Int    // Karten mit aktuellem Analysestand
        var gesamt: Int      // Karten, die diese Stufe bearbeiten kann
    }
    var text: Teil
    var bild: Teil
    var ki: Teil
    var laeuft: Bool
}

/// Ein Vorschlag zum Anzeigen (als Chip). Rangbasiert: Die Reihenfolge der Liste IST die Rangfolge, es gibt keine Prozentwerte.
struct Tagvorschlag: Sendable, Equatable, Identifiable {
    let tag: String
    let quelle: String      // "text" | "bild" | "farbe" | "aehnlich" (Tag einer ähnlichen Karte) – für das Symbol am Chip
    var id: String { tag.lowercased() }
}

/// Kurzbeschreibung einer Karte. KI-Beschreibungen müssen mit `kennzeichnung` angezeigt werden.
struct TagBeschreibung: Sendable, Equatable {
    let text: String
    let ki: Bool
    var kennzeichnung: String? { ki ? TagKI.kennzeichnung : nil }
}

/// Ergebnis von `uebernehme`: die Tags der Karte danach (Leerzeichen-getrennt) und ob der Volltext dazu passt.
struct TagUebernahme: Sendable, Equatable {
    let tags: String
    /// false = die Karte hat (noch) keinen passenden Volltext (nicht indiziert, oder nach Undo ohne Tag-Präfix): Das Tag ist gesetzt,
    /// aber die Volltextsuche findet es erst nach dem nächsten Indizieren der Karte.
    let volltextAktuell: Bool
}

/// Tag-Vorschläge, Kurzbeschreibungen und Farben (Paket 4): schlägt Tags vor (Text → Schlagwörter, Bild → Motive und Farben, ähnliche
/// Karten), beschreibt Karten in ein bis zwei Sätzen (extraktiv, optional mit dem Systemmodell). Einstiegspunkt für die Oberfläche;
/// Details, Threading und Anbindung: Werkzeuge/logik/p4-tags.md. NUR VORSCHLÄGE: Nichts davon wird ohne Zutun des Nutzers zum echten
/// Tag; „Übernehmen“ schreibt über die Tag-Logik der Ablage, „Verwerfen“ merkt die Ablehnung dauerhaft.
///
/// Drei getrennte Opt-ins, alle standardmäßig AUS (`UserDefaults`): Text, Bild, KI-Beschreibung. Solange alle aus sind, tut jeder
/// Einstiegspunkt nichts, lädt kein Modell und ändert die Datenbank nicht. Fehlt auf diesem Mac das Sprachmodell oder ein Bild,
/// bleibt das Ergebnis einfach leer.
///
/// Eine Instanz je geöffneter Bibliothek (`Ablage`). Alle Rechenarbeit (NLTagger, Vision, Farben, KI) läuft abseits des Haupt-Threads
/// und außerhalb des `Ablage`-Actors; dieser sieht nur kurze Lese-/Schreibaufrufe.
actor Tagassistent {
    /// Die drei Stufen der Analyse (je ein Schalter).
    enum Stufe: String, CaseIterable, Sendable {
        case text, bild, ki
        var signatur: String {
            switch self { case .text: return TagAnalyse.signaturText; case .bild: return TagAnalyse.signaturBild; case .ki: return TagAnalyse.signaturKI }
        }
        var schluessel: String {
            switch self { case .text: return Tagassistent.schluesselText; case .bild: return Tagassistent.schluesselBild; case .ki: return Tagassistent.schluesselKI }
        }
    }

    /// Schlüssel der Einstellungen (alle Bool, Standard false).
    static let schluesselText = "tagsTextAktiv"
    static let schluesselBild = "tagsBildAktiv"
    static let schluesselKI = "tagsKIAktiv"

    private let ablage: Ablage
    private nonisolated(unsafe) let einstellungen: UserDefaults   // UserDefaults ist thread-sicher; `aktiv` soll ohne `await` lesbar sein
    private let vorschauOrdner: URL
    private let kiBeschreibung: @Sendable (String) async -> String?
    private let kiZustandHolen: @Sendable () -> TagKI.Zustand
    private let kiAufwaermen: @Sendable () -> Void
    private let pausenGrund: @Sendable () -> String?
    private let pausenIntervall: Duration

    private var pflege: Task<Void, Never>?
    private var nochmal = false
    /// Die EINE laufende oder fertige Berechnung der Dokumenthäufigkeit, die alle Aufrufer teilen (ein Actor gibt bei jedem `await` frei:
    /// ohne das rechnete jeder gleichzeitige `aktualisiere(karte:)` die Stichprobe von vorn).
    private var haeufigkeitTask: Task<TagSchluesselwoerter.Haeufigkeit, Never>?
    /// Wie oft die Häufigkeit in dieser Sitzung berechnet wurde (Diagnose und Tests; sollte 1 sein, nach `loescheAlles` 2 …).
    private(set) var haeufigkeitBerechnungen = 0
    private var letzteMeldung: ContinuousClock.Instant?
    private var fortschrittsnehmer: (@Sendable (TagFortschritt) -> Void)?
    private var kartennehmer: (@Sendable (Set<Int>) -> Void)?
    private var kartenTakt: Duration = .seconds(1)
    private var kartenOffen: Set<Int> = []
    private var letzterKartenruf: ContinuousClock.Instant?
    /// Wie viele Karten je Stufe in dieser Sitzung bearbeitet wurden (Diagnose und Tests).
    private(set) var bearbeitet: [String: Int] = [:]

    /// - Parameter einstellungen: wo die drei Schalter liegen (Tests: flüchtige Suite, nie `.standard`).
    /// - Parameter kiBeschreibung: der Erzeuger der KI-Beschreibung (Standard: das Systemmodell; Tests: ein Ersatz).
    /// - Parameter pausenGrund: nicht nil = die schwere Stufe (KI) wartet (Energiesparmodus, Hitze).
    init(ablage: Ablage, einstellungen: UserDefaults = .standard, vorschauOrdner: URL? = nil,
         kiBeschreibung: (@Sendable (String) async -> String?)? = nil,
         kiZustand: (@Sendable () -> TagKI.Zustand)? = nil,
         pausenGrund: @escaping @Sendable () -> String? = { TagAnalyse.pausenGrund },
         pausenIntervall: Duration = .seconds(30)) {
        self.ablage = ablage
        self.einstellungen = einstellungen
        self.vorschauOrdner = vorschauOrdner ?? ablage.dbOrdner.appendingPathComponent(".vorschau", isDirectory: true)
        self.kiBeschreibung = kiBeschreibung ?? { await TagKI.beschreibung(fuer: $0) }
        self.kiZustandHolen = kiZustand ?? { TagKI.zustand }
        // Mit Ersatz-Erzeuger (Tests) wird das echte Modell nie angefasst.
        if kiBeschreibung == nil { self.kiAufwaermen = { TagKI.aufwaermen() } } else { self.kiAufwaermen = {} }
        self.pausenGrund = pausenGrund
        self.pausenIntervall = pausenIntervall
    }

    // MARK: Einstellung und Status

    /// Ist die Stufe eingeschaltet? (Standard: nein.) Ohne `await` lesbar.
    nonisolated func aktiv(_ stufe: Stufe) -> Bool { einstellungen.bool(forKey: stufe.schluessel) }

    /// Ist irgendeine Stufe an? Sonst tut die Facade nichts.
    nonisolated var irgendeineStufeAktiv: Bool { Stufe.allCases.contains { aktiv($0) } }

    /// Schaltet eine Stufe ein oder aus. Ein: Hintergrundanalyse starten (bei KI: das Modell vorwärmen). Aus: Die laufende Analyse
    /// hört bei dieser Stufe nach der aktuellen Karte auf; sind alle Stufen aus, endet sie ganz. Gespeicherte Vorschläge bleiben
    /// (zum Löschen: `loescheAlles()`), werden aber nicht mehr angezeigt.
    func setzeAktiv(_ stufe: Stufe, _ an: Bool) async {
        einstellungen.set(an, forKey: stufe.schluessel)
        if an {
            if stufe == .ki { kiAufwaermen() }
            starteTagPflege()
            return
        }
        if !irgendeineStufeAktiv {
            await stoppeTagPflege()
            if irgendeineStufeAktiv { starteTagPflege() }   // schnelles Aus/An: das spätere „an“ fand die endende Analyse vor und startete nichts
        }
    }

    /// Kann das Systemmodell Beschreibungen schreiben? Mit Klartext für die Einstellungen („Apple Intelligence ist … ausgeschaltet“).
    nonisolated func kiZustand() -> TagKI.Zustand { kiZustandHolen() }

    /// „n von m Karten“ je Stufe. Billig genug zum Nachfragen; ändert die Datenbank nicht (legt keine Tabelle an).
    func fortschritt() async -> TagFortschritt {
        func teil(_ s: Stufe) async -> TagFortschritt.Teil {
            guard aktiv(s) else { return .init(erledigt: 0, gesamt: 0) }
            let z = await ablage.tagsZaehle(stufe: s.rawValue, signatur: s.signatur)
            return .init(erledigt: z.erledigt, gesamt: z.moeglich)
        }
        let (t, b, k) = (await teil(.text), await teil(.bild), await teil(.ki))
        return TagFortschritt(text: t, bild: b, ki: k, laeuft: pflege != nil)
    }

    /// Fortschritts-Rückruf (zu Beginn, alle 10 Karten und am Ende einer Stufe). Wird auf einem Hintergrund-Executor gerufen – die
    /// Oberfläche wechselt selbst auf den Main-Actor. nil entfernt ihn.
    func beobachteFortschritt(_ nehmer: (@Sendable (TagFortschritt) -> Void)?) { fortschrittsnehmer = nehmer }

    /// Rückruf mit den Karten-IDs, zu denen neue Vorschläge oder eine neue Beschreibung gespeichert wurden (damit der Inspektor sich
    /// auffrischen kann). Gleiche Regeln wie oben. Die Hintergrundanalyse meldet GEBÜNDELT: höchstens einmal je `takt` (Standard 1 s) mit
    /// allen seit dem letzten Mal fertigen Karten, am Ende des Laufs den Rest; `aktualisiere(karte:)` (der Nutzer hat etwas getan) meldet
    /// sofort. Einzeln kämen bei 20–28 Karten je Sekunde ebenso viele Hops auf den Main-Actor und Neuladungen des Inspektors.
    /// `takt: .zero` = jede Karte sofort (Tests).
    func beobachteKarten(takt: Duration = .seconds(1), _ nehmer: (@Sendable (Set<Int>) -> Void)?) {
        kartennehmer = nehmer; kartenTakt = takt; kartenOffen = []; letzterKartenruf = nil
    }

    private func meldeKarte(_ id: Int, sofort: Bool = false) {
        guard let nehmer = kartennehmer else { return }
        kartenOffen.insert(id)
        let jetzt = ContinuousClock.now
        if !sofort, let letzte = letzterKartenruf, jetzt - letzte < kartenTakt { return }
        letzterKartenruf = jetzt
        let paket = kartenOffen; kartenOffen = []
        nehmer(paket)
    }

    /// Liefert die noch wartenden Karten aus (Ende eines Laufs).
    private func leereKartenMeldung() {
        guard let nehmer = kartennehmer, !kartenOffen.isEmpty else { return }
        let paket = kartenOffen; kartenOffen = []; letzterKartenruf = ContinuousClock.now
        nehmer(paket)
    }

    // MARK: Hintergrundanalyse

    var laeuft: Bool { pflege != nil }

    /// Startet die Hintergrundanalyse (Priorität utility): arbeitet die Warteschlange der Datenbank ab (Karten, deren Analysestand fehlt,
    /// veraltet oder von einer älteren Version stammt), gedrosselt (`pause` je Karte, ×4 im Energiesparmodus, ×8 ab thermalState serious).
    /// Beliebig oft aufrufbar (nach jedem Indizieren, beim Start, bei jedem Schalter): läuft schon eine, wird sie verlängert. Tut nichts,
    /// wenn alle Stufen aus sind. Selbstheilend und wiederaufnehmbar: „Was fehlt?“ beantwortet die Datenbank, nicht der Arbeitsspeicher.
    func starteTagPflege(pause: Duration = .milliseconds(20)) {
        guard irgendeineStufeAktiv else { return }
        if pflege != nil { nochmal = true; return }
        pflege = Task(priority: .utility) { [self] in await pflegeLauf(pause: pause) }
    }

    /// Bricht die Analyse ab und wartet, bis sie steht (höchstens die gerade laufende Karte; die KI-Stufe: bis die Antwort da ist).
    /// Gespeichertes bleibt; ein späterer Start macht dort weiter.
    func stoppeTagPflege() async {
        guard let t = pflege else { return }
        t.cancel()
        await t.value
    }

    /// Wartet, bis die laufende Analyse beendet ist; kehrt sofort zurück, wenn keine läuft.
    func warteAufPflege() async { await pflege?.value }

    private func pflegeLauf(pause: Duration) async {
        repeat {
            nochmal = false
            if aktiv(.text) { await arbeite(.text, pause: pause) }
            if aktiv(.bild) { await arbeite(.bild, pause: pause) }
            if aktiv(.ki), kiZustandHolen() == .bereit { await arbeite(.ki, pause: pause) }
        } while nochmal && !Task.isCancelled
        pflege = nil     // kein `await` zwischen Prüfung und Zuweisung → kein verlorener Anstoß
        leereKartenMeldung()
        await melde(laeuft: false)
    }

    private enum Ausgang { case erledigt, ohne, schreibfehler }

    /// Das Ergebnis von `tagsSpeichereErgebnis`: false heißt „Karte inzwischen gelöscht“ (`.ohne`, kein Fehler) oder „die Datenbank
    /// nimmt nichts an“ (`.schreibfehler`: schreibgeschützt, Datenträger voll).
    private func verbuche(_ gespeichert: Bool, karte id: Int) async -> Ausgang {
        if gespeichert { return .erledigt }
        return await ablage.tagsVon(id) == nil ? .ohne : .schreibfehler
    }

    private func arbeite(_ stufe: Stufe, pause: Duration) async {
        var cursor = 0                          // alles bis hierher ist in diesem Lauf angesehen: nicht lösbare Karten (Vorschau fehlt, KI-Fehler …) blockieren so die Warteschlange nicht
        var kiFehler: [TagAuftrag] = []         // KI-Fehlschläge seit dem letzten Erfolg, noch nicht verbucht
        var schreibfehler = 0                   // Speichern scheiterte am Stück: nach drei aufgeben, statt dieselben Karten endlos neu zu rechnen
        var seitMeldung = 0
        await melde(laeuft: true, sofort: true)
        while !Task.isCancelled, aktiv(stufe) {
            let auftraege = await ablage.tagsOffene(stufe: stufe.rawValue, signatur: stufe.signatur, limit: 20, ohne: [], nach: cursor)
            if auftraege.isEmpty { break }
            for a in auftraege {
                if Task.isCancelled || !aktiv(stufe) { await melde(laeuft: true, sofort: true); return }   // Schalter inzwischen aus → sofort aufhören, nicht erst nach dem Stapel
                cursor = a.id
                var ausgang = Ausgang.erledigt
                switch stufe {
                case .text:
                    ausgang = await rechneText(a)
                case .bild:
                    ausgang = await rechneBild(a)
                case .ki:
                    while pausenGrund() != nil, !Task.isCancelled, aktiv(.ki) { try? await Task.sleep(for: pausenIntervall) }   // Energiesparmodus/heiß: nichts Dringendes
                    if Task.isCancelled || !aktiv(.ki) { await melde(laeuft: true, sofort: true); return }
                    let text = await ablage.tagsTextFuerAnalyse(a.id) ?? ""
                    var erg = TagAnalyse.Ergebnis()   // leer = „analysiert, nichts zu fassen“ (Text kürzer als eine Beschreibung)
                    if text.count >= TagKI.minEingabeZeichen {
                        guard let b = await kiBeschreibung(text) else {
                            kiFehler.append(a)
                            if kiFehler.count >= 3 { await melde(laeuft: true, sofort: true); return }   // drei am Stück: vermutlich vorübergehend (Limit, Modell) → nichts verbuchen, später wieder
                            continue
                        }
                        erg.beschreibung = (b, "ki")
                    }
                    ausgang = await verbuche(await ablage.tagsSpeichereErgebnis(a.id, stufe: "ki", signatur: stufe.signatur, ergebnis: erg), karte: a.id)
                    if ausgang == .erledigt, erg.beschreibung != nil {
                        // Einzelfälle (z. B. Schutzfilter des Modells) nicht ewig neu versuchen
                        for f in kiFehler { await ablage.tagsSpeichereErgebnis(f.id, stufe: "ki", signatur: stufe.signatur, ergebnis: .init()) }
                        kiFehler = []
                        meldeKarte(a.id)
                    }
                }
                switch ausgang {
                case .erledigt:
                    schreibfehler = 0
                    bearbeitet[stufe.rawValue, default: 0] += 1
                    seitMeldung += 1
                    if seitMeldung % 10 == 0 { await melde(laeuft: true) }
                case .ohne: break   // nicht lösbar (noch kein Volltext, Vorschau unlesbar): keine Arbeit, aber auch hier gedrosselt (sonst Dauerlast)
                case .schreibfehler:
                    schreibfehler += 1
                    if schreibfehler >= 3 { await melde(laeuft: true, sofort: true); return }
                }
                if pause > .zero {
                    let p = ProcessInfo.processInfo
                    try? await Task.sleep(for: pause * TagAnalyse.pausenFaktor(energiesparmodus: p.isLowPowerModeEnabled, thermisch: p.thermalState))
                }
            }
        }
        leereKartenMeldung()   // nicht bis zum Ende des ganzen Laufs warten (die KI-Stufe darf Stunden pausieren)
        await melde(laeuft: true, sofort: true)
    }

    /// Fortschritt an die Oberfläche. Zwischenstände (`laeuft`, nicht `sofort`) höchstens alle 2 s: Das Zählen („n von m“) kostet bei
    /// 50.000 Karten über 100 ms im Actor und käme sonst alle 10 Karten (rund 2-mal je Sekunde) dazwischen. Das Ende („läuft nicht
    /// mehr“) geht immer sofort hinaus.
    private func melde(laeuft: Bool, sofort: Bool = false) async {
        guard let nehmer = fortschrittsnehmer else { return }
        let jetzt = ContinuousClock.now
        if laeuft, !sofort, let letzte = letzteMeldung, jetzt - letzte < .seconds(2) { return }
        letzteMeldung = jetzt
        var f = await fortschritt()
        f.laeuft = laeuft
        nehmer(f)
    }

    /// Rechenarbeit abseits des Actors (Standard-Executor, Priorität utility).
    private static func abseits<T: Sendable>(_ arbeit: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .utility, operation: arbeit).value
    }

    /// Eigene Warteschlange für Vision: `VNImageRequestHandler.perform` blockiert seinen Thread. Im kooperativen Pool (so viele Threads wie
    /// Kerne) legten gleichzeitige Bildkarten alle Pool-Threads lahm, und Vision selbst fände keinen mehr (gemessen: Stillstand). Seriell,
    /// denn Vision rechnet ohnehin auf allen Kernen; der Pool bleibt frei, die wartenden Aufrufer hängen nur als Fortsetzung.
    private static let bildQueue = DispatchQueue(label: "de.dwbkd.fundus.tags.bild", qos: .utility)

    private static func aufBildQueue<T: Sendable>(_ arbeit: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { k in bildQueue.async { k.resume(returning: arbeit()) } }
    }

    /// Dokumenthäufigkeit (IDF) aus einer Stichprobe der Bibliothek, einmal je Sitzung (~5–10 ms je Text, abseits des Actors).
    private func haeufigkeitHolen() async -> TagSchluesselwoerter.Haeufigkeit {
        if let t = haeufigkeitTask { return await t.value }
        haeufigkeitBerechnungen += 1
        let t = Task { [ablage] () -> TagSchluesselwoerter.Haeufigkeit in
            let texte = await ablage.tagsStichprobe()
            return await Tagassistent.abseits {
                var h = TagSchluesselwoerter.Haeufigkeit()
                for t in texte { h.fuegeHinzu(text: t) }
                return h
            }
        }
        haeufigkeitTask = t
        return await t.value
    }

    private func rechneText(_ a: TagAuftrag, text: String? = nil, sofort: Bool = false) async -> Ausgang {
        let analyseText: String
        if let text { analyseText = text } else if let geholt = await ablage.tagsTextFuerAnalyse(a.id) { analyseText = geholt } else { return .ohne }   // .ohne = noch nicht indiziert
        let text = analyseText
        let hf = await haeufigkeitHolen()
        let name = a.name
        let erg = await Tagassistent.abseits { TagAnalyse.text(name: name, text: text, haeufigkeit: hf) }
        let ok = await ablage.tagsSpeichereErgebnis(a.id, stufe: "text", signatur: TagAnalyse.signaturText, texthash: TagAnalyse.texthash(text, name: name), ergebnis: erg)
        if ok { meldeKarte(a.id, sofort: sofort) }
        return await verbuche(ok, karte: a.id)
    }

    private func rechneBild(_ a: TagAuftrag, sofort: Bool = false) async -> Ausgang {
        guard let datei = a.vorschau else { return .ohne }
        let url = vorschauOrdner.appendingPathComponent(datei)
        let erg: TagAnalyse.Ergebnis? = await Tagassistent.aufBildQueue {
            guard let bild = TagBildanalyse.ladeBild(url: url) else { return nil }
            return TagAnalyse.bild(bild)
        }
        guard let erg else { return .ohne }                          // Vorschau fehlt oder ist unlesbar, oder Vision lieferte nichts
        let ok = await ablage.tagsSpeichereErgebnis(a.id, stufe: "bild", signatur: TagAnalyse.signaturBild, ergebnis: erg)
        if ok { meldeKarte(a.id, sofort: sofort) }
        return await verbuche(ok, karte: a.id)
    }

    /// Eine Karte sofort auf den neuen Stand bringen (Text ≈ 10–40 ms, Bild ≈ 100–300 ms), nachdem ihr Volltext geändert wurde
    /// (Datei neu eingelesen, OCR, andere Datei) – ohne Warteschlange und ohne Drosselung. Nur die eingeschalteten Stufen Text und
    /// Bild; die KI-Stufe gehört in die Hintergrundanalyse (1–5 s). Tut nichts, wenn alles auf dem neuesten Stand ist (Textstand
    /// per Fingerabdruck) oder die Stufe aus ist. Nach `Ablage.setzeInhalt` aufrufen, außerhalb der Index-Drossel.
    func aktualisiere(karte id: Int) async {
        if aktiv(.text) {
            let auftrag = await ablage.tagsAuftrag(id, stufe: "text")
            let text = await ablage.tagsTextFuerAnalyse(id)
            if let auftrag, let text {
                let aktuell = await ablage.tagsIstAktuell(id, stufe: "text", signatur: TagAnalyse.signaturText, texthash: TagAnalyse.texthash(text, name: auftrag.name))
                if !aktuell { _ = await rechneText(auftrag, text: text, sofort: true) }
            }
        }
        if aktiv(.bild), let auftrag = await ablage.tagsAuftrag(id, stufe: "bild") {
            let aktuell = await ablage.tagsIstAktuell(id, stufe: "bild", signatur: TagAnalyse.signaturBild)
            if !aktuell { _ = await rechneBild(auftrag, sofort: true) }
        }
    }

    // MARK: Anzeige

    /// Die Vorschläge für eine Karte, bester zuerst (Rang statt Prozent): gespeicherte Vorschläge der eingeschalteten Stufen plus – bei
    /// eingeschalteter Bildstufe – die Tags ähnlicher Karten; ohne bereits vergebene Tags (`vorhanden`: die Tags, wie die Oberfläche sie
    /// zeigt; nil = die der Datenbank) und ohne dauerhaft abgelehnte. Leer, wenn alle Stufen aus sind.
    func vorschlaege(fuer id: Int, vorhanden: [String]? = nil, maximal: Int = 8) async -> [Tagvorschlag] {
        var erlaubt: Set<String> = []
        if aktiv(.text) { erlaubt.insert("text") }
        if aktiv(.bild) { erlaubt.formUnion(["bild", "farbe"]) }
        guard !erlaubt.isEmpty else { return [] }
        var kandidaten = await ablage.tagsVorschlaege(id).filter { erlaubt.contains($0.quelle) }
        if aktiv(.bild) { kandidaten += await ablage.tagsNachbarTags(zu: id, revision: TagAnalyse.vektorRevision) }
        let datenbankTags = await ablage.tagsVon(id)
        let vorhandene = vorhanden ?? Eintrag.zerlegeTags(datenbankTags ?? "")
        let abgelehnt = await ablage.tagsAbgelehnt(id)
        return TagKandidaten.bereinige(kandidaten, vorhanden: vorhandene, abgelehnt: abgelehnt, maximal: maximal)
            .map { Tagvorschlag(tag: $0.tag, quelle: $0.quelle) }
    }

    /// Die Kurzbeschreibung einer Karte (extraktiv oder KI, die KI ersetzt die extraktive, nie umgekehrt); nil, wenn es keine gibt oder
    /// alle Stufen aus sind. KI-Beschreibungen tragen `kennzeichnung`.
    func beschreibung(fuer id: Int) async -> TagBeschreibung? {
        guard irgendeineStufeAktiv, let b = await ablage.tagsBeschreibung(id) else { return nil }
        return TagBeschreibung(text: b.text, ki: b.quelle == "ki")
    }

    /// Die ähnlichsten Bildkarten (nach Feature Print, kleinste Distanz zuerst); leer ohne eingeschaltete Bildstufe oder Vektor.
    func aehnlicheKarten(zu id: Int, maximal: Int = 8) async -> [Int] {
        guard aktiv(.bild) else { return [] }
        return await ablage.tagsAehnliche(zu: id, revision: TagAnalyse.vektorRevision, maximal: maximal, hoechstens: 0.55).map { $0.id }
    }

    // MARK: Übernehmen und Verwerfen

    /// „Übernehmen“ als Datenbankoperation: hängt das Tag an die Tags der Karte (über `Ablage.setzeTags`, also mit Normalisierung,
    /// ohne Duplikate und mit dem Tag-Präfix im Volltext) und entfernt den Vorschlag. nil, wenn die Karte fehlt oder alles aus ist.
    /// Die Oberfläche nimmt besser `AppModell.fuegeTag` (Undo und das Modell der Oberfläche bleiben so gleich) und fragt danach
    /// `vorschlaege(fuer:)` neu ab – ein vergebenes Tag erscheint nie mehr als Vorschlag.
    @discardableResult
    func uebernehme(karte id: Int, tag: String) async -> TagUebernahme? {
        guard irgendeineStufeAktiv, let alt = await ablage.tagsVon(id) else { return nil }
        let neu = Eintrag.zerlegeTags(alt + " " + tag).joined(separator: " ")
        var passt = true
        if neu != Eintrag.zerlegeTags(alt).joined(separator: " ") { passt = await ablage.setzeTags(id, neu) }
        await ablage.tagsEntferneVorschlag(id, tag: tag)
        return TagUebernahme(tags: neu, volltextAktuell: passt)
    }

    /// „Verwerfen“ (×): Das Tag wird für diese Karte dauerhaft nicht mehr vorgeschlagen – auch nicht nach einer Neuanalyse oder von
    /// einer anderen Quelle, in jeder Schreibweise. false, wenn die Karte fehlt oder alles aus ist.
    @discardableResult
    func verwirf(karte id: Int, tag: String) async -> Bool {
        guard irgendeineStufeAktiv else { return false }
        return await ablage.tagsLehneAb(id, tag: tag)
    }

    /// Macht ein „Verwerfen“ rückgängig (Widerrufen): Der Vorschlag ist wieder einer. Auch bei ausgeschalteten Stufen, damit die Datenbank
    /// zum Verlauf der Oberfläche passt.
    @discardableResult
    func lasseWiederZu(karte id: Int, tag: String) async -> Bool {
        await ablage.tagsLasseWiederZu(id, tag: tag)
    }

    // MARK: Aufräumen

    /// Löscht alle berechneten Vorschläge, Beschreibungen, Stände und Bildvektoren (die Analyse wird vorher beendet; gespeicherte Tags
    /// der Karten bleiben natürlich). `behalteAblehnungen`: die verworfenen Vorschläge bleiben. Die Datei der Bibliothek schrumpft
    /// dadurch nicht (SQLite gibt den Platz erst bei VACUUM zurück).
    func loescheAlles(behalteAblehnungen: Bool = false) async {
        await stoppeTagPflege()
        while await ablage.tagsLoescheSeite(500, behalteAblehnungen: behalteAblehnungen) > 0 {}
        haeufigkeitTask = nil
    }

    /// „Neu berechnen“: alles löschen (Ablehnungen bleiben) und die Analyse neu starten (nur eingeschaltete Stufen).
    func berechneNeu(pause: Duration = .milliseconds(20)) async {
        await loescheAlles(behalteAblehnungen: true)
        starteTagPflege(pause: pause)
    }
}
