import Foundation
import AppKit
import Combine
import CoreSpotlight

// Paket 6 (Spotlight und App Intents): die Fassade, über die die App den Index pflegt. AppModell/FundusApp kennen nur diese Klasse
// (ein paar Aufrufe an festen Stellen, siehe Werkzeuge/logik/p6-spotlight.md „Anbindung durch die Oberflächen-Integration“).
// Alles ist ausgeschaltet, bis der Nutzer es je Sammlung und Mac einschaltet; bei AUS fließt nichts an Spotlight.

/// Was die Fassade von der App braucht. Alle Mitglieder gibt es in `AppModell` schon (siehe SpotlightDienst+AppModell.swift);
/// die Selbsttests setzen eine Nachbildung ein.
@MainActor
protocol SpotlightAppZugang: AnyObject {
    var bereit: Bool { get }
    var dbOrt: URL? { get }
    var boards: [BoardInfo] { get }
    var leinwandGroesse: CGSize { get }
    var schwenk: CGSize { get }
    var zoom: Double { get }
    var exportMeldung: String? { get set }
    /// Läuft gerade eine Präsentation? Dann ändert kein Treffer und keine Aktion die Leinwand (Standard: nie).
    var praesentiert: Bool { get }
    /// Meldet jede Änderung des App-Zustands (bei `AppModell`: `objectWillChange`). Die Fassade gleicht dann zeitversetzt ab – an den
    /// einzelnen Aktionen der App ändert sich dafür nichts. Standard: meldet nie etwas.
    var aenderungen: AnyPublisher<Void, Never> { get }
    func starteFallsMoeglich() async
    func waehleOrt(_ ort: URL) async
    func wechsleBoard(_ id: Int)
    func springeZu(_ t: GlobalTreffer)
    func importiere(_ urls: [URL], an punkte: [CGPoint])
    func fuegeWeblink(adresse: String, titel: String, kommentar: String)
    /// Mit Standardumsetzung (unten); eine Nachbildung darf sie überschreiben.
    func holeNachVorn()
    func blickMitte() -> CGPoint
    func zeigeKarte(boardID: Int, karteID: Int)
    func zeigeBereich(boardID: Int, rahmenID: Int)
}

extension SpotlightAppZugang {
    var aenderungen: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    var praesentiert: Bool { false }
    func zeigeBereich(boardID: Int, rahmenID: Int) {}   // nur die App kann das; Attrappen der Selbsttests brauchen es nicht

    /// Wie der Dienst „An Fundus senden“ (FundusApp.swift): `activate()` (macOS 14) wäre kooperativ und könnte ins Leere laufen.
    /// Wird NUR bei einem ausdrücklichen Öffnen (Spotlight-Klick, „Öffnen“-Aktionen) aufgerufen, nie von Datei/Link/Suche.
    func holeNachVorn() { NSApp?.activate(ignoringOtherApps: true) }

    /// Mitte der sichtbaren Leinwand in Leinwand-Koordinaten (wie `empfangeVonDienst`).
    func blickMitte() -> CGPoint {
        CGPoint(x: (leinwandGroesse.width / 2 - schwenk.width) / zoom, y: (leinwandGroesse.height / 2 - schwenk.height) / zoom)
    }

    /// Eine Karte ansteuern: bei Bedarf Leinwand wechseln, dann zentrieren und auswählen (die vorhandene Schnellsuche-Logik).
    func zeigeKarte(boardID: Int, karteID: Int) {
        springeZu(GlobalTreffer(id: karteID, boardID: boardID, boardName: "", name: "", pfad: "", kategorie: .sonstiges, tags: ""))
    }
}

/// Die geöffnete Sammlung, soweit Spotlight sie braucht.
struct SpotlightSammlung: Sendable {
    let kennung: String
    let ort: URL
    let ablage: Ablage
    var vorschauOrdner: URL { ort.appendingPathComponent(".vorschau", isDirectory: true) }
    var erfasstOrdner: URL { ort.appendingPathComponent(".erfasst", isDirectory: true) }
}

/// Die Fassade: Opt-in je Sammlung und Mac, Index-Pflege, Löschen, Treffer öffnen (SpotlightDienst+Oeffnen.swift) und Zugang der
/// App Intents. Läuft auf dem Haupt-Thread; Datenbank (Ablage-Actor), Hash-Abgleich (utility-Task) und Spotlight-Aufrufe
/// (SpotlightIndex-Actor) laufen daneben.
@MainActor
final class SpotlightDienst: ObservableObject {
    /// Der Dienst der echten App (echte UserDefaults, echter Index, Merker im Caches-Ordner).
    static let gemeinsam = SpotlightDienst()

    #if DEBUG
    /// Nur Selbsttests: Intents lösen gegen diese Instanz auf (statt gegen `gemeinsam`).
    static var ersatz: SpotlightDienst?
    #endif

    /// Der Dienst, den Intents und Spotlight-Eingang benutzen.
    static var aktuell: SpotlightDienst {
        #if DEBUG
        if let e = ersatz { return e }
        #endif
        return gemeinsam
    }

    // MARK: Zustand

    let defaults: UserDefaults
    let index: SpotlightIndex
    let merker: SpotlightMerker
    /// Nur Selbsttests; sonst ist der Zugang `AppModell.shared` (weak, bis SwiftUI das Modell gebaut hat – siehe `stelleBereit`).
    weak var zugangErsatz: SpotlightAppZugang?
    var zugangSuche: @MainActor () -> SpotlightAppZugang? = { AppModell.shared }
    var zugang: SpotlightAppZugang? { zugangErsatz ?? zugangSuche() }
    /// Die zuletzt benutzte Sammlung, bevor die App sie geöffnet hat (derselbe Schlüssel wie `AppModell.dbOrt`): So gilt der Schalter
    /// für Intents schon im Kaltstart, bevor es ein Modell gibt. Selbsttests ersetzen das.
    var zuletztBenutzterOrt: () -> URL? = { UserDefaults.standard.string(forKey: "dbOrt").map { URL(fileURLWithPath: $0, isDirectory: true) } }

    /// Zeiten in Sekunden (Selbsttests verkürzen sie).
    var entprellSekunden = 8.0        // so lange nach der ERSTEN Änderung wird abgeglichen (spätere Änderungen verlängern nichts: der Index hinkt nie länger hinterher)
    var startKarenz = 1.5             // so lange wartet ein Intent, ob die App ihre Sammlung von selbst öffnet
    var bereitTimeout = 20.0          // so lange wartet ein Intent / Treffer auf eine geöffnete Sammlung
    var layoutTimeout = 2.0           // so lange wartet „Karte zeigen“ auf das erste Layout (Kaltstart)

    /// Die geöffnete Sammlung (nil: keine offen oder noch nicht gemeldet).
    private(set) var sammlung: SpotlightSammlung?

    /// Schalter der geöffneten Sammlung (Oberfläche); alle standardmäßig AUS.
    @Published private(set) var spotlightAktiv = false
    @Published private(set) var vorschauenAktiv = false
    @Published private(set) var intentsAktiv = false
    /// Letzte Rückmeldung für die Einstellungen („Spotlight: 52 Einträge abgeglichen.“).
    @Published private(set) var status: String?

    var aufgabe: Task<Void, Never>?                 // Abgleich/Löschen laufen nacheinander, nie gleichzeitig
    var entprellAufgabe: Task<Void, Never>?         // geplanter Abgleich nach einer Änderung (höchstens einer)
    private var beobachter: AnyCancellable?         // hört auf `zugang.aenderungen`, solange Spotlight für die offene Sammlung an ist
    var startAufgabe: Task<Void, Never>?            // genau ein „Sammlung öffnen“ gleichzeitig (Intents, Treffer)
    var wartendesZiel: SpotlightZiel?               // Klick vor dem Start der Sammlung: der letzte gewinnt
    var wechselLaeuft = false                       // gerade öffnet ein Treffer eine andere Sammlung
    var klickNummer = 0                             // der letzte Klick gewinnt auch über Sammlungswechsel hinweg
    var letzterKlick: (ziel: SpotlightZiel, zeit: Date)?

    init(defaults: UserDefaults = .standard, index: SpotlightIndex = .gemeinsam, merker: SpotlightMerker = .standard) {
        self.defaults = defaults
        self.index = index
        self.merker = merker
    }

    /// Kann diese Mac-Installation Spotlight nutzen (Systemeinstellung „Spotlight“ nicht gesperrt)?
    var verfuegbar: Bool { SpotlightIndex.verfuegbar }

    /// Ist die Sammlung offen und gemeldet, und zeigt die App auch auf sie? (Beim Wechsel steht `bereit` kurz noch auf true.)
    var istBereit: Bool {
        guard let z = zugang, let s = sammlung, z.bereit, let ort = z.dbOrt else { return false }
        return SpotlightLogik.sammlung(pfad: ort.path) == s.kennung
    }

    // MARK: Anbindung: Lebenslauf der Sammlung (Aufrufe der App)

    /// Am Ende des Öffnens einer Sammlung aufrufen (nach `bereit = true`).
    func sammlungGeoeffnet(ablage: Ablage) {
        let ort = ablage.dbOrdner
        let kennung = SpotlightLogik.sammlung(pfad: ort.path)
        aufgabe?.cancel()
        planeAbgleichAb()
        sammlung = SpotlightSammlung(kennung: kennung, ort: ort, ablage: ablage)
        ladeSchalter()
        aktualisiereBeobachter()
        if spotlightAktiv {
            registriere(kennung, ort: ort, an: true)        // Pfad immer aktuell halten (Treffer anderer Sammlungen, „alles entfernen“)
        }
        let bittenErlaubt = !registrierte().isEmpty          // Delegat auch, wenn eine ANDERE Sammlung Spotlight nutzt: Die Bitte wird vermerkt
        Task { await index.setzeNeuaufbauAktiv(bittenErlaubt) }
        if spotlightAktiv {
            let aufbau = defaults.object(forKey: SpotlightSchluessel.aufbau(kennung)) as? Date
            let reset = defaults.object(forKey: SpotlightSchluessel.zuruecksetzung) as? Date
            abgleichen(vollstaendig: SpotlightLogik.brauchtVollaufbau(letzterAufbau: aufbau, zuruecksetzung: reset))
        }
        Task { await arbeiteWartendesZielAb() }
    }

    /// Wenn die Sammlung geschlossen wird (Wechsel, Beenden) – VOR dem Schließen der Ablage aufrufen. Der Index bleibt bestehen.
    func sammlungGeschlossen() {
        aufgabe?.cancel()
        planeAbgleichAb()
        sammlung = nil
        spotlightAktiv = false; vorschauenAktiv = false; intentsAktiv = false
        status = nil          // die Meldung gehörte zur bisherigen Sammlung
        aktualisiereBeobachter()
    }

    /// Beim Verlassen der App (`didResignActiveNotification`): letzter Abgleich, damit der Index den Stand zeigt, den der Nutzer verlässt.
    func appVerlaesst() {
        planeAbgleichAb()
        abgleichen()
    }

    /// Eine Änderung an Karten, Namen, Tags, Kommentaren oder Leinwänden ist passiert (billig, darf bei jeder Änderung aufgerufen werden;
    /// die Fassade hört selbst auf `zugang.aenderungen`): plant EINEN Abgleich nach `entprellSekunden`. Ist Spotlight aus, tut der Aufruf nichts.
    func inhaltGeaendert() {
        guard spotlightAktiv, sammlung != nil, entprellAufgabe == nil else { return }
        let pause = entprellSekunden
        entprellAufgabe = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.entprellAufgabe = nil
            self.abgleichen()
        }
    }

    private func planeAbgleichAb() {
        entprellAufgabe?.cancel()
        entprellAufgabe = nil
    }

    /// Hört nur zu, solange Spotlight für die offene Sammlung an ist – bei AUS kostet jede Änderung der App nichts.
    private func aktualisiereBeobachter() {
        guard spotlightAktiv, sammlung != nil, let z = zugang else { beobachter = nil; return }
        if beobachter == nil {
            beobachter = z.aenderungen.receive(on: DispatchQueue.main).sink { [weak self] in self?.inhaltGeaendert() }
        }
    }

    // MARK: Schalter (je Sammlung und Mac; Standard AUS)

    /// Liest die Schalter der geöffneten Sammlung aus den UserDefaults (fehlender Schlüssel = AUS).
    private func ladeSchalter() {
        guard let s = sammlung else { return }
        spotlightAktiv = defaults.bool(forKey: SpotlightSchluessel.spotlight(s.kennung))
        vorschauenAktiv = defaults.bool(forKey: SpotlightSchluessel.vorschau(s.kennung))
        intentsAktiv = defaults.bool(forKey: SpotlightSchluessel.intents(s.kennung))
    }

    /// Opt-in „In Spotlight suchen und öffnen“. Aus = der Index dieser Sammlung wird gelöscht; an = voller Aufbau.
    func setzeSpotlightAktiv(_ an: Bool) {
        guard let s = sammlung, an != spotlightAktiv else { return }
        if an && !verfuegbar { status = "Spotlight ist auf diesem Mac nicht verfügbar."; return }
        defaults.set(an, forKey: SpotlightSchluessel.spotlight(s.kennung))
        spotlightAktiv = an
        status = nil          // „Wird aufgebaut …“ (Einstellungen), bis der Abgleich meldet
        registriere(s.kennung, ort: s.ort, an: an)
        aktualisiereBeobachter()
        planeAbgleichAb()
        Task { await index.setzeNeuaufbauAktiv(!registrierte().isEmpty) }
        if an { abgleichen(vollstaendig: true) } else { leereIndex(s, meldung: "Spotlight ist für diese Bibliothek ausgeschaltet, ihr Index ist gelöscht.") }
    }

    /// Unterschalter: Vorschaubilder zeigen Dokumentinhalt – deshalb getrennt und standardmäßig AUS. Bei jeder Änderung wird
    /// alles neu aufgebaut (Domain löschen, neu senden): So bleibt kein altes Bild zurück.
    func setzeVorschauenAktiv(_ an: Bool) {
        guard let s = sammlung, an != vorschauenAktiv else { return }
        defaults.set(an, forKey: SpotlightSchluessel.vorschau(s.kennung))
        vorschauenAktiv = an
        if spotlightAktiv { abgleichen(vollstaendig: true) }
    }

    /// Opt-in „Für Kurzbefehle und Siri freigeben“ (Aktionen und Abfragen der App Intents).
    func setzeIntentsAktiv(_ an: Bool) {
        guard let s = sammlung, an != intentsAktiv else { return }
        defaults.set(an, forKey: SpotlightSchluessel.intents(s.kennung))
        intentsAktiv = an
    }

    /// Ist der Intents-Schalter an? Direkt aus den UserDefaults, auch bevor die Sammlung offen ist: Bei AUS antworten Intents,
    /// ohne die Sammlung zu öffnen oder irgendetwas preiszugeben. Gilt für die offene Sammlung, sonst für die zuletzt benutzte.
    var intentsErlaubt: Bool {
        guard let ort = sammlung?.ort ?? zugang?.dbOrt ?? zuletztBenutzterOrt() else { return false }
        return defaults.bool(forKey: SpotlightSchluessel.intents(SpotlightLogik.sammlung(pfad: ort.path)))
    }

    // MARK: Register der Sammlungen mit Spotlight (Kennung → Pfad)

    func registrierte() -> [String: String] {
        defaults.dictionary(forKey: SpotlightSchluessel.sammlungen) as? [String: String] ?? [:]
    }

    private func registriere(_ kennung: String, ort: URL, an: Bool) {
        var reg = registrierte()
        if an { guard reg[kennung] != ort.path else { return }; reg[kennung] = ort.path }
        else { guard reg.removeValue(forKey: kennung) != nil else { return } }
        if reg.isEmpty { defaults.removeObject(forKey: SpotlightSchluessel.sammlungen) }
        else { defaults.set(reg, forKey: SpotlightSchluessel.sammlungen) }
    }

    // MARK: Index pflegen

    /// Gleicht den Index mit der Datenbank ab: nur Neues/Geändertes wird gesendet, Entferntes gelöscht. `vollstaendig` = erst alles
    /// dieser Sammlung entfernen, dann neu aufbauen. Mehrfache Aufrufe laufen nacheinander und brechen sich NIE gegenseitig ab: Ein
    /// späterer, harmloser Abgleich (App verlassen, Änderung) darf einen Vollaufbau nicht verdrängen – der Merker kennt den Unterschalter
    /// der Vorschaubilder nicht und würde danach „nichts geändert“ melden (Bilder blieben im Index). Nur Schließen und Löschen brechen ab.
    func abgleichen(vollstaendig: Bool = false) {
        guard spotlightAktiv, let s = sammlung, SpotlightIndex.verfuegbar else { return }
        let vorschau: URL? = vorschauenAktiv ? s.vorschauOrdner : nil
        let index = self.index, merker = self.merker, defaults = self.defaults
        let vorher = aufgabe
        aufgabe = Task { [weak self] in
            await vorher?.value
            guard !Task.isCancelled else { return }
            do {
                let zeilen = await s.ablage.spotlightZeilen()
                // Eine Bibliothek hat immer mindestens eine Leinwand: leer heißt „nicht lesbar“ (geschlossen, gesperrt) – dann
                // nichts löschen. Eine veraltete Aufgabe (Sammlung gewechselt) fasst den Index ebenfalls nicht an.
                guard !zeilen.isEmpty, !Task.isCancelled, self?.sammlung?.ablage === s.ablage else { return }
                // SHA-256 je Zeile: bei 5000 Karten ~30–70 ms – nicht auf dem Haupt-Thread rechnen.
                let kennung = s.kennung
                let (a, voll) = await Task.detached(priority: .utility) { () -> (SpotlightLogik.Abgleich, Bool) in
                    let gemerkt = merker.lade(kennung)
                    // Vollaufbau auch ohne Merker (Cache wurde geleert): Dann weiß FUNDUS nicht, was Spotlight hat.
                    let voll = vollstaendig || gemerkt.isEmpty
                    return (SpotlightLogik.abgleich(alt: voll ? [:] : gemerkt, neu: zeilen, sammlung: kennung), voll)
                }.value
                guard !Task.isCancelled, self?.sammlung?.ablage === s.ablage else { return }
                if voll {              // saubere Neuaufnahme: räumt auch Verwaiste, die der Merker nicht kennt
                    merker.loesche(s.kennung)          // zuerst: Bricht es hier ab, folgt beim nächsten Mal ein Vollaufbau
                    try await index.entferne(domain: SpotlightLogik.domain(sammlung: s.kennung, wurzel: index.wurzel))
                }
                try await index.entferne(kennungen: a.zuEntfernen)
                try await index.indexiere(a.zuIndexieren, sammlung: s.kennung, vorschauOrdner: vorschau)
                let stand = a.stand
                await Task.detached(priority: .utility) { merker.speichere(kennung, stand) }.value    // erst NACH Erfolg → Fehler werden nachgeholt
                if voll { defaults.set(Date(), forKey: SpotlightSchluessel.aufbau(s.kennung)) }
                self?.status = zeilen.count == 1 ? "1 Eintrag indexiert." : "\(zeilen.count) Einträge indexiert."
            } catch is CancellationError {
            } catch {
                self?.status = "Spotlight: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Löschen

    /// Entfernt alle Einträge dieser Sammlung aus Spotlight UND schaltet Spotlight für sie aus (sonst käme alles beim nächsten Abgleich
    /// zurück). Geht immer, auch bei ausgeschaltetem Schalter.
    func loescheIndexDieserSammlung() {
        guard let s = sammlung else { return }
        defaults.set(false, forKey: SpotlightSchluessel.spotlight(s.kennung))
        spotlightAktiv = false
        aktualisiereBeobachter()
        planeAbgleichAb()
        registriere(s.kennung, ort: s.ort, an: false)
        Task { await index.setzeNeuaufbauAktiv(!registrierte().isEmpty) }
        leereIndex(s, meldung: "Der Spotlight-Index dieser Bibliothek ist gelöscht, Spotlight ist für sie ausgeschaltet.")
    }

    /// „Alle FUNDUS-Einträge aus Spotlight entfernen“: löscht die ganze Wurzel (auch Sammlungen, die verschoben, umbenannt oder
    /// gerade nicht erreichbar sind) und schaltet Spotlight für ALLE bekannten Sammlungen aus.
    func loescheAlles() {
        let bekannte = registrierte()
        for kennung in Set(bekannte.keys).union(sammlung.map { [$0.kennung] } ?? []) {
            defaults.set(false, forKey: SpotlightSchluessel.spotlight(kennung))
            defaults.removeObject(forKey: SpotlightSchluessel.aufbau(kennung))
        }
        defaults.removeObject(forKey: SpotlightSchluessel.sammlungen)
        spotlightAktiv = false
        aktualisiereBeobachter()
        planeAbgleichAb()
        let index = self.index, merker = self.merker
        let kennungen = Array(bekannte.keys) + (sammlung.map { [$0.kennung] } ?? [])
        let vorher = aufgabe
        vorher?.cancel()
        aufgabe = Task { [weak self] in
            await vorher?.value
            kennungen.forEach { merker.loesche($0) }
            do {
                try await index.entferneAlles()
                await index.setzeNeuaufbauAktiv(false)
                self?.status = "Alle FUNDUS-Einträge sind aus Spotlight entfernt, Spotlight ist für alle Bibliotheken ausgeschaltet."
            } catch {
                self?.status = "Löschen fehlgeschlagen: \(error.localizedDescription)"
            }
        }
    }

    private func leereIndex(_ s: SpotlightSammlung, meldung: String) {
        let index = self.index, merker = self.merker
        defaults.removeObject(forKey: SpotlightSchluessel.aufbau(s.kennung))
        let vorher = aufgabe
        vorher?.cancel()
        aufgabe = Task { [weak self] in
            await vorher?.value
            merker.loesche(s.kennung)
            do {
                try await index.entferne(domain: SpotlightLogik.domain(sammlung: s.kennung, wurzel: index.wurzel))
                self?.status = meldung
            } catch {
                self?.status = "Löschen fehlgeschlagen: \(error.localizedDescription)"
            }
        }
    }

    /// Wartet, bis die laufende Pflege (Abgleich/Löschen) fertig ist – für Selbsttests und `fertig`-Rückmeldungen an Spotlight.
    func warteAufPflege() async { await aufgabe?.value }

    // MARK: Spotlight bittet um Neuaufbau (Delegat)

    /// Spotlight hat den Index verloren, ein Item nicht verarbeiten können oder baut neu auf: Alles dieser (offenen) Sammlung neu
    /// senden. Andere, gerade nicht offene Sammlungen holen es beim nächsten Öffnen nach (`zuruecksetzung`). `fertig` erst, wenn der
    /// Merker gespeichert ist (Header: „nach dem Sichern des Zustands“).
    func indexNeuAufbauen(fertig: @escaping @Sendable () -> Void) {
        defaults.set(Date(), forKey: SpotlightSchluessel.zuruecksetzung)
        abgleichen(vollstaendig: true)
        Task {
            await warteAufPflege()
            fertig()
        }
    }
}

// MARK: - Merker (zuletzt an Spotlight gesendeter Stand)

/// Kennung → Fingerabdruck als JSON im Caches-Ordner (je Sammlung). Reiner Zwischenspeicher: Geht er verloren, wird beim nächsten
/// Start vollständig neu aufgebaut.
struct SpotlightMerker: Sendable {
    let ordner: URL

    /// Caches-Ordner der App (bei der Dev-Variante mit deren Bundle-ID).
    static var standard: SpotlightMerker {
        let basis = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "de.dwbkd.fundus", isDirectory: true)
        return SpotlightMerker(ordner: basis)
    }

    func datei(_ sammlung: String) -> URL { ordner.appendingPathComponent("spotlight-\(sammlung).json") }

    func lade(_ sammlung: String) -> [String: String] {
        (try? Data(contentsOf: datei(sammlung))).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    func speichere(_ sammlung: String, _ stand: [String: String]) {
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(stand) { try? d.write(to: datei(sammlung), options: .atomic) }
    }

    func loesche(_ sammlung: String) { try? FileManager.default.removeItem(at: datei(sammlung)) }
}

// MARK: - Delegat

/// Spotlight ruft das nur, solange FUNDUS läuft (ohne App-Erweiterung). `indexDelegate` ist WEAK – darum der Singleton, den
/// `SpotlightIndex` hält.
final class SpotlightWiederaufbau: NSObject, CSSearchableIndexDelegate, @unchecked Sendable {
    static let gemeinsam = SpotlightWiederaufbau()

    func searchableIndex(_ searchableIndex: CSSearchableIndex,
                         reindexAllSearchableItemsWithAcknowledgementHandler acknowledgementHandler: @escaping () -> Void) {
        neuAufbauen(acknowledgementHandler)
    }

    func searchableIndex(_ searchableIndex: CSSearchableIndex, reindexSearchableItemsWithIdentifiers identifiers: [String],
                         acknowledgementHandler: @escaping () -> Void) {
        neuAufbauen(acknowledgementHandler)       // einfach und sicher: lieber alles als einzelne Kennungen nachliefern
    }

    /// Die Rückmeldung von Spotlight ist nicht `Sendable`, wird aber nur einmal und nur aufgerufen.
    private struct Rueckmeldung: @unchecked Sendable { let aufruf: () -> Void }

    private func neuAufbauen(_ fertig: @escaping () -> Void) {
        let r = Rueckmeldung(aufruf: fertig)
        Task { @MainActor in SpotlightDienst.gemeinsam.indexNeuAufbauen { r.aufruf() } }
    }
}
