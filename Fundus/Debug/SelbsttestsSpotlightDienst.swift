#if DEBUG
import Foundation
import Combine
import CoreGraphics
import UniformTypeIdentifiers
import AppIntents
@preconcurrency import CoreSpotlight

/// Selbsttests von Paket 6, Teil 2: die Fassade (`SpotlightDienst`) mit einer Nachbildung der App, das echte Spotlight der Dev-App
/// (nur in der Demo, nur mit eigener Domain-Wurzel `fundustest…`, nur mit synthetischen Einträgen, am Ende gelöscht) und die App Intents.
/// Opt-ins werden NIE in den echten UserDefaults eingeschaltet, sondern in einer eigenen Suite, die am Ende verschwindet.
/// Gegen die Kopie der echten Bibliothek (`--bibliothek-kopie`) schreibt nichts davon in den System-Index: Diese Tests entfallen dort.

/// Nachbildung der App: hält synthetische Bibliotheken, öffnet sie wie `AppModell.oeffne(ort:)` und zeichnet auf, was die Fassade tut.
@MainActor
final class SpotlightTestZugang: SpotlightAppZugang {
    var bereit = false
    var dbOrt: URL?
    var boards: [BoardInfo] = []
    var leinwandGroesse = CGSize(width: 1200, height: 800)
    var schwenk = CGSize.zero
    var zoom = 1.0
    var exportMeldung: String?
    var praesentiert = false

    /// Wie `AppModell.aenderungen`: Der Test lässt die App „etwas ändern“, die Fassade hört zu.
    let aenderungenQuelle = PassthroughSubject<Void, Never>()
    var aenderungen: AnyPublisher<Void, Never> { aenderungenQuelle.eraseToAnyPublisher() }

    weak var dienst: SpotlightDienst?
    var bibliotheken: [String: Ablage] = [:]       // Ordnerpfad → Ablage
    var startPause = 0.0

    var starts = 0
    var gewaehlt: [URL] = []
    var boardWechsel: [Int] = []
    var gezeigt: [(board: Int, karte: Int)] = []
    var importe: [(urls: [URL], punkte: [CGPoint])] = []
    var links: [(adresse: String, titel: String)] = []
    var vorn = 0

    func starteFallsMoeglich() async {
        starts += 1
        if startPause > 0 { try? await Task.sleep(nanoseconds: UInt64(startPause * 1_000_000_000)) }
        if let ort = dbOrt { await oeffne(ort) }
    }
    func waehleOrt(_ ort: URL) async {
        gewaehlt.append(ort)
        if bereit { bereit = false; dienst?.sammlungGeschlossen() }     // wie der Wechsel in AppModell: erst die alte schließen
        dbOrt = ort
        await oeffne(ort)
    }
    /// Wie das Ende von `AppModell.oeffne(ort:)`.
    func oeffne(_ ort: URL) async {
        guard let a = bibliotheken[ort.path] else { return }
        boards = await a.alleBoards()
        bereit = true
        dienst?.sammlungGeoeffnet(ablage: a)
    }
    func schliesse() { bereit = false; dienst?.sammlungGeschlossen() }

    func wechsleBoard(_ id: Int) { boardWechsel.append(id) }
    func springeZu(_ t: GlobalTreffer) { gezeigt.append((t.boardID, t.id)) }
    func zeigeKarte(boardID: Int, karteID: Int) { gezeigt.append((boardID, karteID)) }
    func importiere(_ urls: [URL], an punkte: [CGPoint]) { importe.append((urls, punkte)) }
    func fuegeWeblink(adresse: String, titel: String, kommentar: String) { links.append((adresse, titel)) }
    func holeNachVorn() { vorn += 1 }
}

/// Alles, was ein Dienst-Test braucht.
@MainActor
struct SpotlightTestUmgebung {
    let dienst: SpotlightDienst
    let zugang: SpotlightTestZugang
    let defaults: UserDefaults
    let suite: String
    let index: SpotlightIndex
    let token: String
    let ordner: URL
}

extension Selbsttests {

    // MARK: Hilfen

    /// Eine Abfrage im Index der Dev-App (nur eigene Bundle-ID; mdfind sieht CoreSpotlight-Items nicht) mit Zeitlimit.
    static func spotlightAbfrage(_ q: String, attribute: [String] = ["title", "domainIdentifier"], limit: Double = 10) async -> [CSSearchableItem] {
        await withCheckedContinuation { (fort: CheckedContinuation<[CSSearchableItem], Never>) in
            let ctx = CSSearchQueryContext()
            ctx.fetchAttributes = attribute
            let query = CSSearchQuery(queryString: q, queryContext: ctx)
            let sperre = NSLock()
            var treffer: [CSSearchableItem] = []
            var fertig = false
            func ende() {
                sperre.lock(); let erste = !fertig; fertig = true; let t = treffer; sperre.unlock()
                if erste { fort.resume(returning: t) }
            }
            query.foundItemsHandler = { sperre.lock(); treffer += $0; sperre.unlock() }
            query.completionHandler = { _ in ende() }
            query.start()
            DispatchQueue.global().asyncAfter(deadline: .now() + limit) { query.cancel(); ende() }
        }
    }

    /// Wartet, bis die Abfrage genau `erwartet` Treffer liefert (der Index arbeitet nach dem Senden asynchron); gibt die letzte Zahl zurück.
    static func spotlightWarte(_ q: String, erwartet: Int, limit: Double = 12) async -> Int {
        let ende = Date().addingTimeInterval(limit)
        var n = -1
        while Date() < ende {
            n = await spotlightAbfrage(q, limit: 5).count
            if n == erwartet { return n }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return n
    }

    /// Abfrage nach dem Token im Titel (alles, was ein Test unter seiner Wurzel angelegt hat).
    static func spotlightToken(_ token: String) -> String { "title == \"\(token)*\"c" }

    /// Umgebung für einen Dienst-Test: eigene UserDefaults-Suite, eigene Domain-Wurzel, Merker im Testordner, Nachbildung der App.
    /// `system`: der Test schreibt ins Spotlight der Dev-App – dann wird am Ende die ganze Test-Wurzel gelöscht.
    static func spotlightMitUmgebung(_ name: String, system: Bool, _ arbeit: (SpotlightTestUmgebung) async -> String?) async -> String? {
        await basisTestordner("spot-\(name)") { ordner in
            let token = "zz" + String(UUID().uuidString.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(10))
            // Absoluter Pfad als Suite-Name: Die Plist liegt im Testordner und verschwindet mit ihm (ein bloßer Name ließe in
            // ~/Library/Preferences je Aufruf eine leere Datei zurück, auch nach removePersistentDomain). Nie `.standard`.
            let suite = ordner.appendingPathComponent("einstellungen").path
            guard let defaults = UserDefaults(suiteName: suite) else { return "UserDefaults-Suite nicht anlegbar" }
            defaults.removePersistentDomain(forName: suite)
            let index = SpotlightIndex(wurzel: "fundustest" + token)
            let dienst = SpotlightDienst(defaults: defaults, index: index, merker: SpotlightMerker(ordner: ordner.appendingPathComponent("merker")))
            dienst.startKarenz = 0.3; dienst.entprellSekunden = 0.3; dienst.bereitTimeout = 8; dienst.layoutTimeout = 0.5
            dienst.zugangSuche = { nil }; dienst.zuletztBenutzterOrt = { nil }       // nie auf das echte Modell oder die echten Einstellungen zurückfallen
            let zugang = SpotlightTestZugang()
            zugang.dienst = dienst
            dienst.zugangErsatz = zugang
            let umgebung = SpotlightTestUmgebung(dienst: dienst, zugang: zugang, defaults: defaults, suite: suite, index: index, token: token, ordner: ordner)
            let ergebnis = await arbeit(umgebung)
            await dienst.warteAufPflege()
            if system { try? await index.entferneAlles() }
            for a in zugang.bibliotheken.values { await a.schliesse() }
            defaults.removePersistentDomain(forName: suite)
            return ergebnis
        }
    }

    /// Eine synthetische Bibliothek: zwei Leinwände, drei Karten mit dem Token im Titel (Pfad, Volltext und Kommentar mit Markern).
    static func spotlightBibliothek(_ ordner: URL, token: String, zugang: SpotlightTestZugang) async -> (ablage: Ablage, karten: [Int], boards: [Int], ort: URL)? {
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        guard let a = try? Ablage(dbURL: ordner.appendingPathComponent("Fundus.db"), journal: nil) else { return nil }
        await a.benenneBoard(1, name: "\(token) Pinnwand")
        let b2 = await a.neuesBoard(name: "\(token) Zweite")
        var karten: [Int] = []
        for (i, n) in ["Alpha", "Beta", "Gamma"].enumerated() {
            guard let e = await a.fuegeWeblink(adresse: "https://example.invalid/\(token)-pfad-\(i)", titel: "\(token) \(n)", kommentar: "Kommentar \(n)",
                                               board: i == 1 ? b2 : 1, x: Double(i) * 50, y: 0) else { return nil }
            await a.setzeTags(e.id, "tag\(i) gemeinsam")
            await a.setzeInhalt(e.id, name: "\(token) \(n)", inhalt: "Volltext von \(n) mit \(token)volltext")
            karten.append(e.id)
        }
        zugang.bibliotheken[ordner.path] = a
        return (a, karten, [1, b2], ordner)
    }

    /// Zugang öffnen wie die App: `dbOrt` setzen und die Sammlung melden.
    static func spotlightOeffne(_ u: SpotlightTestUmgebung, _ lib: (ablage: Ablage, karten: [Int], boards: [Int], ort: URL)) async {
        u.zugang.dbOrt = lib.ort
        await u.zugang.oeffne(lib.ort)
    }

    static func spotlightKennung(_ lib: (ablage: Ablage, karten: [Int], boards: [Int], ort: URL)) -> String {
        SpotlightLogik.sammlung(pfad: lib.ort.path)
    }

    // MARK: Tests

    static func gruppeSpotlightDienst() {

        registriere("Spotlight/Standard AUS: frische Einstellungen – Schalter aus, Aufrufe der App senden und löschen nichts, schreiben keine Schlüssel") {
            await spotlightMitUmgebung("aus", system: false) { u in
                guard let lib = await spotlightBibliothek(u.ordner.appendingPathComponent("lib"), token: u.token, zugang: u.zugang) else { return "Testbibliothek nicht anlegbar" }
                await spotlightOeffne(u, lib)
                var f: [String] = []
                if u.dienst.sammlung == nil { f.append("Sammlung nicht gemeldet") }
                if u.dienst.spotlightAktiv || u.dienst.vorschauenAktiv || u.dienst.intentsAktiv { f.append("Schalter nicht aus") }
                if u.dienst.intentsErlaubt { f.append("Intents erlaubt") }
                u.zugang.aenderungenQuelle.send()                    // die App ändert etwas: bei AUS hört niemand zu
                u.dienst.appVerlaesst(); u.dienst.inhaltGeaendert(); u.dienst.abgleichen(vollstaendig: true)
                await u.dienst.warteAufPflege()
                try? await Task.sleep(nanoseconds: 700_000_000)      // länger als die Entprellzeit
                if u.dienst.entprellAufgabe != nil { f.append("Abgleich geplant, obwohl Spotlight aus ist") }
                let gesendet = await u.index.gesendet
                if gesendet != 0 { f.append("\(gesendet) Einträge gesendet") }
                let schluessel = (u.defaults.persistentDomain(forName: u.suite) ?? [:]).keys.sorted()
                if !schluessel.isEmpty { f.append("Schlüssel geschrieben: \(schluessel)") }
                let merker = (try? FileManager.default.contentsOfDirectory(atPath: u.ordner.appendingPathComponent("merker").path)) ?? []
                if !merker.isEmpty { f.append("Merker geschrieben: \(merker)") }
                if u.dienst.registrierte().count != 0 { f.append("Register nicht leer") }
                // Opt-in der Sammlung A wirkt nicht auf Sammlung B (Schlüssel enthalten die Kennung)
                u.dienst.setzeIntentsAktiv(true)
                let kennung = spotlightKennung(lib)
                if u.defaults.bool(forKey: SpotlightSchluessel.spotlight(kennung)) || u.defaults.bool(forKey: SpotlightSchluessel.vorschau(kennung)) {
                    f.append("Intents-Schalter schaltet Spotlight mit ein")
                }
                if !u.defaults.bool(forKey: SpotlightSchluessel.intents(kennung)) || !u.dienst.intentsErlaubt { f.append("Intents-Schalter wirkt nicht") }
                let fremd = SpotlightLogik.sammlung(pfad: u.ordner.appendingPathComponent("andere").path)
                if u.defaults.bool(forKey: SpotlightSchluessel.intents(fremd)) { f.append("Schalter gilt für fremde Sammlung") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/System: Einschalten baut auf, Änderungen und Löschungen folgen nur als Unterschied, Merker verhindert Neuaufbau, Neuaufbau auf Bitte (echtes Spotlight, nur Demo)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo: schreibt in den Spotlight-Index der Dev-App") }
            return await spotlightMitUmgebung("system", system: true) { u in
                guard let lib = await spotlightBibliothek(u.ordner.appendingPathComponent("lib"), token: u.token, zugang: u.zugang) else { return "Testbibliothek nicht anlegbar" }
                await spotlightOeffne(u, lib)
                let kennung = spotlightKennung(lib)
                let q = spotlightToken(u.token)
                var f: [String] = []

                u.dienst.setzeSpotlightAktiv(true)
                await u.dienst.warteAufPflege()
                let n1 = await spotlightWarte(q, erwartet: 5)         // 2 Leinwände + 3 Karten
                if n1 != 5 { f.append("nach dem Einschalten \(n1) Treffer statt 5") }
                var gesendet = await u.index.gesendet
                if gesendet != 5 { f.append("\(gesendet) gesendet statt 5") }
                if u.dienst.merker.lade(kennung).count != 5 { f.append("Merker hat \(u.dienst.merker.lade(kennung).count) Einträge") }
                if u.dienst.registrierte()[kennung] != lib.ort.path { f.append("Register") }
                if u.defaults.object(forKey: SpotlightSchluessel.aufbau(kennung)) == nil { f.append("Aufbau-Zeitpunkt fehlt") }
                if await u.index.vorschauenGesendet != 0 { f.append("Vorschaubild ohne Unterschalter") }

                // Änderung: Tags der einen, Titel und Kommentar der anderen Karte → nur diese zwei gehen wieder hinaus
                await lib.ablage.setzeTags(lib.karten[0], "neuertag")
                await lib.ablage.aktualisiereWeblink(lib.karten[1], adresse: "https://example.invalid/neu", titel: "\(u.token) Beta geändert", kommentar: "Neuer Kommentar")
                u.dienst.appVerlaesst()
                await u.dienst.warteAufPflege()
                gesendet = await u.index.gesendet
                if gesendet != 7 { f.append("nach der Änderung \(gesendet) gesendet statt 7") }
                var r = await spotlightAbfrage("title == \"\(u.token) Alpha\"c", attribute: ["title", "keywords", "contentDescription"])
                for _ in 0..<20 where r.first?.attributeSet.keywords != ["neuertag"] {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    r = await spotlightAbfrage("title == \"\(u.token) Alpha\"c", attribute: ["title", "keywords", "contentDescription"])
                }
                if r.first?.attributeSet.keywords != ["neuertag"] { f.append("neue Tags nicht im Index: \(r.first?.attributeSet.keywords ?? [])") }
                var r2 = await spotlightAbfrage("title == \"\(u.token) Beta geändert\"c", attribute: ["title", "contentDescription"])
                for _ in 0..<20 where r2.isEmpty {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    r2 = await spotlightAbfrage("title == \"\(u.token) Beta geändert\"c", attribute: ["title", "contentDescription"])
                }
                if !(r2.first?.attributeSet.contentDescription ?? "").hasSuffix("Neuer Kommentar") { f.append("neuer Kommentar nicht im Index") }

                // Entfernen: eine Karte und eine ganze Leinwand samt Karte
                await lib.ablage.entferne(lib.karten[2])
                _ = await lib.ablage.loescheBoard(lib.boards[1])
                u.zugang.aenderungenQuelle.send()                     // Meldung der App → Fassade plant den Abgleich (entprellt, 0,3 s)
                u.zugang.aenderungenQuelle.send()                     // mehrere Meldungen planen nur EINEN Abgleich
                try? await Task.sleep(nanoseconds: 800_000_000)
                await u.dienst.warteAufPflege()
                let n2 = await spotlightWarte(q, erwartet: 2)         // Pinnwand + Alpha
                if n2 != 2 { f.append("nach dem Entfernen \(n2) Treffer statt 2") }

                // „Nächster Start“: gleicher Stand, Merker und Aufbau-Datum da → nichts wird erneut gesendet
                let vorher = await u.index.gesendet
                u.dienst.sammlungGeschlossen()
                u.zugang.bereit = false
                await u.zugang.oeffne(lib.ort)
                await u.dienst.warteAufPflege()
                if await u.index.gesendet != vorher { f.append("nächster Start sendet erneut (\(await u.index.gesendet - vorher))") }

                // Spotlight verlor den Index: Neuaufbau auf Bitte sendet alles und meldet erst danach „fertig“
                nonisolated(unsafe) var fertig = false
                u.dienst.indexNeuAufbauen { fertig = true }
                for _ in 0..<80 where !fertig { try? await Task.sleep(nanoseconds: 100_000_000) }
                if !fertig { f.append("Neuaufbau meldet nie „fertig“") }
                if await u.index.gesendet != vorher + 2 { f.append("Neuaufbau sendete \(await u.index.gesendet - vorher) statt 2") }
                if u.defaults.object(forKey: SpotlightSchluessel.zuruecksetzung) == nil { f.append("Zurücksetzung nicht vermerkt") }
                if u.dienst.merker.lade(kennung).count != 2 { f.append("Merker nach Neuaufbau") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Vorschau-Unterschalter: Standard AUS sendet kein Bild, AN sendet es (Neuaufbau), wieder AUS baut ohne Bild neu (echtes Spotlight, nur Demo)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo: schreibt in den Spotlight-Index der Dev-App") }
            return await spotlightMitUmgebung("vorschau", system: true) { u in
                guard let lib = await spotlightBibliothek(u.ordner.appendingPathComponent("lib"), token: u.token, zugang: u.zugang) else { return "Testbibliothek nicht anlegbar" }
                let vorschauOrdner = lib.ort.appendingPathComponent(".vorschau", isDirectory: true)
                try? FileManager.default.createDirectory(at: vorschauOrdner, withIntermediateDirectories: true)
                guard spotlightPNG(vorschauOrdner.appendingPathComponent("v1.png")) else { return "Test-PNG nicht schreibbar" }
                await lib.ablage.setzeVorschau(lib.karten[0], "v1.png")
                await spotlightOeffne(u, lib)
                var f: [String] = []
                u.dienst.setzeSpotlightAktiv(true)
                await u.dienst.warteAufPflege()
                if await u.index.gesendet != 5 { f.append("erster Aufbau: \(await u.index.gesendet) gesendet") }
                if await u.index.vorschauenGesendet != 0 { f.append("Vorschaubild trotz Unterschalter AUS") }
                u.dienst.setzeVorschauenAktiv(true)
                u.dienst.appVerlaesst()                               // ein harmloser Abgleich unmittelbar danach darf den Neuaufbau nicht verdrängen
                await u.dienst.warteAufPflege()
                if await u.index.gesendet != 10 { f.append("Neuaufbau mit Bildern: \(await u.index.gesendet) gesendet statt 10 gesamt") }
                if await u.index.vorschauenGesendet != 1 { f.append("Vorschaubilder gesendet: \(await u.index.vorschauenGesendet) statt 1") }
                u.dienst.setzeVorschauenAktiv(false)
                u.dienst.appVerlaesst()                               // dasselbe beim Ausschalten: sonst blieben die Bilder im Index
                await u.dienst.warteAufPflege()
                if await u.index.gesendet != 15 { f.append("Neuaufbau ohne Bilder: \(await u.index.gesendet) gesendet statt 15 gesamt") }
                if await u.index.vorschauenGesendet != 1 { f.append("Bild nach Ausschalten erneut gesendet: \(await u.index.vorschauenGesendet)") }
                if !u.defaults.bool(forKey: SpotlightSchluessel.spotlight(spotlightKennung(lib))) || u.defaults.bool(forKey: SpotlightSchluessel.vorschau(spotlightKennung(lib))) {
                    f.append("Schalter in UserDefaults")
                }
                let n = await spotlightWarte(spotlightToken(u.token), erwartet: 5)
                if n != 5 { f.append("\(n) Treffer statt 5 nach den Neuaufbauten (kein Verlust, keine Doppelten)") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Löschen: „Index dieser Sammlung löschen“ räumt nur sie und schaltet sie aus; „Alle entfernen“ räumt alle Sammlungen (rekursive Domain), Schalter, Register, Merker – andere Wurzeln bleiben (echtes Spotlight, nur Demo)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo: schreibt in den Spotlight-Index der Dev-App") }
            return await spotlightMitUmgebung("loeschen", system: true) { u in
                guard let a = await spotlightBibliothek(u.ordner.appendingPathComponent("a"), token: u.token, zugang: u.zugang),
                      let b = await spotlightBibliothek(u.ordner.appendingPathComponent("b"), token: u.token, zugang: u.zugang) else { return "Testbibliotheken nicht anlegbar" }
                let ka = spotlightKennung(a), kb = spotlightKennung(b)
                let q = spotlightToken(u.token)
                func zaehle(_ kennung: String) async -> Int {
                    await spotlightAbfrage(q, limit: 5).filter { ($0.domainIdentifier ?? "").hasPrefix("\(u.index.wurzel).\(kennung).") }.count
                }
                func warteAuf(_ kennung: String, _ soll: Int) async -> Int {
                    for _ in 0..<40 { let n = await zaehle(kennung); if n == soll { return n }; try? await Task.sleep(nanoseconds: 300_000_000) }
                    return await zaehle(kennung)
                }
                // Kontrollobjekt in einer ANDEREN Wurzel (gleicher Anfang!): darf nichts davon verlieren
                let fremdWurzel = u.index.wurzel + "x"
                let fremd = SpotlightIndex(wurzel: fremdWurzel)
                let kontrolle = SpotlightZeile(art: .karte, id: 1, boardID: 1, boardName: "K", titel: "\(u.token) Kontrolle", tags: "", kommentar: "", vorschau: nil)
                do { try await fremd.indexiere([kontrolle], sammlung: "cccccccccccc", vorschauOrdner: nil) } catch { return "Kontrollobjekt: \(error)" }

                var f: [String] = []
                await spotlightOeffne(u, a)
                u.dienst.setzeSpotlightAktiv(true)
                await u.dienst.warteAufPflege()
                await u.zugang.waehleOrt(b.ort)                     // Wechsel: erst A schließen, dann B öffnen
                u.dienst.setzeSpotlightAktiv(true)
                await u.dienst.warteAufPflege()
                let nA = await warteAuf(ka, 5), nB = await warteAuf(kb, 5)
                if nA != 5 || nB != 5 { f.append("Aufbau: A \(nA), B \(nB) statt je 5") }
                if Set(u.dienst.registrierte().keys) != [ka, kb] { f.append("Register nach zwei Sammlungen: \(u.dienst.registrierte().keys.sorted())") }

                u.dienst.loescheIndexDieserSammlung()                // B ist offen
                await u.dienst.warteAufPflege()
                if await warteAuf(kb, 0) != 0 { f.append("B nach „dieser Sammlung löschen“: \(await zaehle(kb))") }
                if await zaehle(ka) != 5 { f.append("A verlor Einträge beim Löschen von B: \(await zaehle(ka))") }
                if u.dienst.spotlightAktiv || u.defaults.bool(forKey: SpotlightSchluessel.spotlight(kb)) { f.append("B bleibt eingeschaltet") }
                if u.dienst.merker.lade(kb).count != 0 || u.dienst.merker.lade(ka).count != 5 { f.append("Merker nach dem Löschen von B") }
                if Set(u.dienst.registrierte().keys) != [ka] { f.append("Register nach dem Löschen von B: \(u.dienst.registrierte().keys.sorted())") }
                u.dienst.appVerlaesst(); u.dienst.inhaltGeaendert()   // ausgeschaltet: darf nichts zurückbringen
                try? await Task.sleep(nanoseconds: 800_000_000)
                await u.dienst.warteAufPflege()
                if await zaehle(kb) != 0 { f.append("B kam nach dem Löschen zurück") }

                u.dienst.loescheAlles()
                await u.dienst.warteAufPflege()
                if await warteAuf(ka, 0) != 0 { f.append("A nach „alle entfernen“: \(await zaehle(ka))") }
                if u.defaults.bool(forKey: SpotlightSchluessel.spotlight(ka)) || u.defaults.bool(forKey: SpotlightSchluessel.spotlight(kb)) { f.append("Schalter nach „alle entfernen“ an") }
                if !u.dienst.registrierte().isEmpty { f.append("Register nach „alle entfernen“ nicht leer") }
                if u.dienst.merker.lade(ka).count != 0 { f.append("Merker nach „alle entfernen“") }
                if await spotlightWarte(q, erwartet: 1) != 1 { f.append("Kontrollobjekt der fremden Wurzel verloren (Wurzel „\(fremdWurzel)“)") }
                try? await fremd.entferneAlles()
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Treffer öffnen: Kaltstart merkt vor, Leinwand, veraltet, andere Sammlung (ein Wechsel), unerreichbar, letzter Klick gewinnt, doppelter Eingang verschluckt, NSUserActivity (Nachbildung der App)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo: veraltete Treffer löschen im Spotlight-Index der Dev-App") }
            return await spotlightMitUmgebung("treffer", system: true) { u in
                guard let a = await spotlightBibliothek(u.ordner.appendingPathComponent("a"), token: u.token, zugang: u.zugang),
                      let b = await spotlightBibliothek(u.ordner.appendingPathComponent("b"), token: u.token, zugang: u.zugang) else { return "Testbibliothek nicht anlegbar" }
                let ka = spotlightKennung(a), kb = spotlightKennung(b)
                let z = u.zugang
                var f: [String] = []
                func bis(_ s: Double, _ b: () -> Bool) async -> Bool { await Entwicklung.warte("Treffer-Test", s, leise: true, b) }
                u.defaults.set([ka: a.ort.path, kb: b.ort.path], forKey: SpotlightSchluessel.sammlungen)   // beide haben Spotlight benutzt

                // 1) Kaltstart: nichts offen, Klick → vorgemerkt, die Fassade stößt das Öffnen an (nach der Karenz) und zeigt die Karte
                z.dbOrt = a.ort
                u.dienst.oeffneTreffer(.karte(sammlung: ka, board: 1, id: a.karten[0]))
                if !(await bis(6) { z.gezeigt.count == 1 }) { f.append("Kaltstart: Karte nie gezeigt") }
                if z.starts != 1 { f.append("Kaltstart: \(z.starts) Starts statt 1") }
                if z.gezeigt.first.map({ $0.board != 1 || $0.karte != a.karten[0] }) ?? true { f.append("Kaltstart: falsche Karte") }
                if z.vorn != 1 { f.append("Kaltstart: nach vorn \(z.vorn)×") }

                // 2) Kaltstart, die App öffnet von selbst (Fenster-Task) schneller als die Karenz → die Fassade startet nichts doppelt
                u.dienst.startKarenz = 1.5
                z.schliesse(); z.starts = 0; z.gezeigt = []; z.vorn = 0
                u.dienst.oeffneTreffer(.karte(sammlung: ka, board: lib2(a), id: a.karten[1]))
                try? await Task.sleep(nanoseconds: 200_000_000)
                await z.starteFallsMoeglich()                          // wie `.task` des Fensters
                if !(await bis(6) { z.gezeigt.count == 1 }) { f.append("Selbststart: Karte nie gezeigt") }
                if z.starts != 1 { f.append("Selbststart: \(z.starts) Starts statt 1 (doppelt gestartet?)") }
                u.dienst.startKarenz = 0.3

                // 3) Leinwand
                z.gezeigt = []; z.vorn = 0
                u.dienst.oeffneTreffer(.leinwand(sammlung: ka, board: a.boards[1]))
                if !(await bis(4) { z.boardWechsel == [a.boards[1]] }) { f.append("Leinwand: Wechsel \(z.boardWechsel)") }
                if z.vorn != 1 { f.append("Leinwand: nach vorn \(z.vorn)×") }

                // 4) veraltet: Karte und Leinwand gibt es nicht mehr → Meldung, nichts gezeigt, Eintrag aus dem Index genommen
                z.exportMeldung = nil; z.gezeigt = []; z.boardWechsel = []
                u.dienst.oeffneTreffer(.karte(sammlung: ka, board: 1, id: 99_999))
                if !(await bis(4) { z.exportMeldung != nil }) { f.append("veraltete Karte: keine Meldung") }
                if z.exportMeldung?.contains("Karte") != true || !z.gezeigt.isEmpty { f.append("veraltete Karte: \(z.exportMeldung ?? "nil"), gezeigt \(z.gezeigt.count)") }
                z.exportMeldung = nil
                u.dienst.oeffneTreffer(.leinwand(sammlung: ka, board: 777))
                if !(await bis(4) { z.exportMeldung != nil }) || z.exportMeldung?.contains("Leinwand") != true { f.append("veraltete Leinwand: \(z.exportMeldung ?? "nil")") }
                if !z.boardWechsel.isEmpty { f.append("veraltete Leinwand wechselt") }
                // Karte liegt inzwischen auf einer anderen Leinwand als die Kennung sagt → ebenfalls veraltet
                z.exportMeldung = nil
                u.dienst.oeffneTreffer(.karte(sammlung: ka, board: a.boards[1], id: a.karten[0]))     // Alpha liegt auf Leinwand 1
                if !(await bis(4) { z.exportMeldung != nil }) { f.append("Karte auf anderer Leinwand: keine Meldung") }

                // 5) andere Sammlung (im Register, Ordner da): genau EIN Wechsel, dann Karte
                z.exportMeldung = nil; z.gezeigt = []; z.gewaehlt = []
                u.dienst.oeffneTreffer(.karte(sammlung: kb, board: 1, id: b.karten[0]))
                if !(await bis(6) { z.gezeigt.count == 1 }) { f.append("andere Sammlung: Karte nie gezeigt") }
                if z.gewaehlt.map({ $0.standardizedFileURL.path }) != [b.ort.standardizedFileURL.path] { f.append("andere Sammlung: Wechsel \(z.gewaehlt.map(\.path)) statt \(b.ort.path)") }
                if u.dienst.sammlung?.kennung != kb { f.append("andere Sammlung: nicht geöffnet") }

                // 6) unerreichbar: unbekannte Kennung, und eine eingetragene ohne Datenbank → Meldung, kein Wechsel, keine Schleife
                z.exportMeldung = nil; z.gewaehlt = []; z.gezeigt = []
                u.dienst.oeffneTreffer(.karte(sammlung: "deadbeefdead", board: 1, id: 1))
                if !(await bis(4) { z.exportMeldung != nil }) || z.exportMeldung?.contains("anderen Bibliothek") != true { f.append("unbekannte Sammlung: \(z.exportMeldung ?? "nil")") }
                u.defaults.set([ka: a.ort.path, kb: b.ort.path, "abcdefabcdef": u.ordner.appendingPathComponent("gibt-es-nicht").path], forKey: SpotlightSchluessel.sammlungen)
                z.exportMeldung = nil
                u.dienst.oeffneTreffer(.karte(sammlung: "abcdefabcdef", board: 1, id: 1))
                if !(await bis(4) { z.exportMeldung != nil }) { f.append("fehlender Ordner: keine Meldung") }
                if !z.gewaehlt.isEmpty || !z.gezeigt.isEmpty { f.append("unerreichbar: Wechsel \(z.gewaehlt.count), gezeigt \(z.gezeigt.count)") }

                // 7) der letzte Klick gewinnt: zwei verschiedene Klicks bei geschlossener Sammlung, dann öffnet sie
                z.schliesse(); z.gezeigt = []; z.vorn = 0; z.gewaehlt = []; z.starts = 0
                z.dbOrt = b.ort
                u.dienst.startKarenz = 3                                // die Fassade soll hier nicht selbst starten
                u.dienst.oeffneTreffer(.karte(sammlung: kb, board: 1, id: b.karten[0]))
                u.dienst.oeffneTreffer(.karte(sammlung: kb, board: lib2(b), id: b.karten[1]))
                try? await Task.sleep(nanoseconds: 300_000_000)
                await z.oeffne(b.ort)
                if !(await bis(6) { !z.gezeigt.isEmpty }) { f.append("letzter Klick: nichts gezeigt") }
                try? await Task.sleep(nanoseconds: 400_000_000)
                if z.gezeigt.count != 1 || z.gezeigt.first?.karte != b.karten[1] { f.append("letzter Klick: gezeigt \(z.gezeigt.map(\.karte)) statt nur \(b.karten[1])") }
                u.dienst.startKarenz = 0.3

                // 8) beide Eingangswege melden denselben Klick → einmal ausgeführt
                z.gezeigt = []; z.vorn = 0
                let ziel = SpotlightZiel.karte(sammlung: kb, board: 1, id: b.karten[2])
                u.dienst.oeffneTreffer(ziel); u.dienst.oeffneTreffer(ziel)
                if !(await bis(4) { !z.gezeigt.isEmpty }) { f.append("doppelter Eingang: nichts gezeigt") }
                try? await Task.sleep(nanoseconds: 400_000_000)
                if z.gezeigt.count != 1 || z.vorn != 1 { f.append("doppelter Eingang: \(z.gezeigt.count)× gezeigt, \(z.vorn)× nach vorn") }

                // 9) NSUserActivity (so kommt der Klick von macOS)
                func aktivitaet(_ typ: String, _ kennung: Any?) -> NSUserActivity {
                    let t = NSUserActivity(activityType: typ)
                    if let kennung { t.userInfo = [CSSearchableItemActivityIdentifier: kennung] }
                    return t
                }
                z.gezeigt = []
                let k1 = SpotlightLogik.kennung(karte: b.karten[0], board: 1, sammlung: kb)
                if !SpotlightEingang.verarbeite(aktivitaet(CSSearchableItemActionType, k1), dienst: u.dienst) { f.append("Aktivität nicht angenommen") }
                if !(await bis(4) { z.gezeigt.count == 1 }) { f.append("Aktivität führte nicht zur Karte") }
                for (typ, id) in [("com.example.anders", k1), (CSSearchableItemActionType, "kaputt"), (CSSearchableItemActionType, 42)] as [(String, Any)]
                where SpotlightEingang.verarbeite(aktivitaet(typ, id), dienst: u.dienst) { f.append("fälschlich angenommen: \(typ) \(id)") }
                if SpotlightEingang.verarbeite(aktivitaet(CSSearchableItemActionType, nil), dienst: u.dienst) { f.append("Aktivität ohne Kennung angenommen") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Intents: Aktionen bei AUS brechen ab (ohne die Sammlung zu öffnen, ohne Vordergrund); bei AN legen Datei, Link und Suche ab, ohne FUNDUS nach vorn zu holen; Öffnen holt nach vorn") {
            await spotlightMitUmgebung("intents", system: false) { u in
                guard let lib = await spotlightBibliothek(u.ordner.appendingPathComponent("lib"), token: u.token, zugang: u.zugang) else { return "Testbibliothek nicht anlegbar" }
                let z = u.zugang
                let kennung = spotlightKennung(lib)
                var f: [String] = []
                SpotlightDienst.ersatz = u.dienst
                defer { SpotlightDienst.ersatz = nil }

                // AUS, Sammlung noch nicht offen: nichts darf sie öffnen
                z.dbOrt = lib.ort
                do { _ = try await u.dienst.fuerAktion(); f.append("Aktion bei AUS nicht abgelehnt") }
                catch FundusIntentFehler.ausgeschaltet {} catch { f.append("falscher Fehler bei AUS: \(error)") }
                if (try? await LeinwandQuery().allEntities())?.isEmpty != true { f.append("Leinwand-Abfrage bei AUS nicht leer") }
                if (try? await KarteQuery().entities(matching: "Alpha"))?.isEmpty != true { f.append("Suche bei AUS nicht leer") }
                if z.starts != 0 || z.bereit { f.append("bei AUS wurde die Sammlung geöffnet (\(z.starts) Starts)") }
                if z.vorn != 0 || !z.importe.isEmpty || !z.links.isEmpty { f.append("bei AUS etwas getan") }
                for a in [DateiHinzufuegenIntent.openAppWhenRun, LinkHinzufuegenIntent.openAppWhenRun, KartenSucheIntent.openAppWhenRun] where a { f.append("openAppWhenRun = true bei Datei/Link/Suche") }

                // AN (Schalter aus der Oberfläche; die Sammlung wird erst geöffnet, wenn eine Aktion sie braucht)
                await spotlightOeffne(u, lib)
                u.dienst.setzeIntentsAktiv(true)
                if !u.defaults.bool(forKey: SpotlightSchluessel.intents(kennung)) { f.append("Schalter nicht gespeichert") }
                let leinwaende = (try? await LeinwandQuery().allEntities()) ?? []
                if leinwaende.map(\.name).sorted() != ["\(u.token) Pinnwand", "\(u.token) Zweite"] { f.append("Leinwände: \(leinwaende.map(\.name))") }
                if leinwaende.contains(where: { SpotlightLogik.ziel(aus: $0.id) != .leinwand(sammlung: kennung, board: $0.name.hasSuffix("Pinnwand") ? 1 : lib.boards[1]) }) { f.append("Leinwand-Kennungen") }
                let nur = (try? await LeinwandQuery().entities(for: [leinwaende.first?.id ?? "", "fremd:l:1"])) ?? []
                if nur.count != 1 { f.append("entities(for:) lieferte \(nur.count)") }
                let karten = (try? await KarteQuery().entities(matching: "\(u.token)volltext")) ?? []     // steht nur im Volltext
                if karten.count != 3 { f.append("Volltext-Suche: \(karten.count) Treffer statt 3") }
                if let k = karten.first(where: { $0.titel.hasSuffix("Alpha") }) {
                    if k.leinwand != "\(u.token) Pinnwand" { f.append("Leinwand der Karte: \(k.leinwand)") }
                    if SpotlightLogik.ziel(aus: k.id) != .karte(sammlung: kennung, board: 1, id: lib.karten[0]) { f.append("Karten-Kennung") }
                    let wieder = (try? await KarteQuery().entities(for: [k.id, SpotlightLogik.kennung(karte: lib.karten[0], board: 2, sammlung: kennung),
                                                                         SpotlightLogik.kennung(karte: 99_999, board: 1, sammlung: kennung),
                                                                         SpotlightLogik.kennung(karte: lib.karten[0], board: 1, sammlung: "deadbeefdead")])) ?? []
                    if wieder.map(\.id) != [k.id] { f.append("entities(for:) – falsche Leinwand, gelöschte und fremde Karten müssen entfallen: \(wieder.count)") }
                } else { f.append("Karte Alpha nicht gefunden") }
                if (try? await KarteQuery().suggestedEntities())?.isEmpty != true { f.append("Vorschlagsliste nicht leer") }

                // Datei: feste Orte werden nur referenziert, flüchtige kopiert; nie nach vorn
                let fest = URL(fileURLWithPath: "/Users/test/Dokumente/Plan.pdf")
                let temp = u.ordner.appendingPathComponent("kurzbefehl-tmp.txt")
                try? Data("Inhalt".utf8).write(to: temp)
                let erfasst = lib.ort.appendingPathComponent(".erfasst", isDirectory: true)
                let dateien = [IntentFile(fileURL: fest, filename: "Plan.pdf", type: nil),
                               IntentFile(data: Data("nur Daten".utf8), filename: "../../etc/passwd")]
                if let urls = try? DateiHinzufuegenIntent.vorbereiten(dateien, erfasstOrdner: erfasst) {
                    if urls.count != 2 || urls[0] != fest { f.append("fester Ort wurde nicht nur referenziert: \(urls)") }
                    if urls.count == 2 {
                        if urls[1].deletingLastPathComponent().resolvingSymlinksInPath().path != erfasst.resolvingSymlinksInPath().path { f.append("Datei ohne Ort nicht in .erfasst: \(urls[1].path)") }
                        if !urls[1].lastPathComponent.hasSuffix("-passwd") || (try? Data(contentsOf: urls[1])) != Data("nur Daten".utf8) { f.append("Name/Inhalt der kopierten Datei: \(urls[1].lastPathComponent)") }
                    }
                } else { f.append("vorbereiten warf") }
                if (try? DateiHinzufuegenIntent.vorbereiten([], erfasstOrdner: erfasst)) != nil { f.append("leere Dateiliste angenommen") }
                if DateiHinzufuegenIntent.dateiname("../x/.." ) != "Datei" || DateiHinzufuegenIntent.dateiname("a/b.pdf") != "b.pdf" { f.append("dateiname") }
                if let u2 = try? LinkHinzufuegenIntent.vorbereiten(temp, erfasstOrdner: erfasst), u2.count == 1, u2[0] != temp {
                    if (try? Data(contentsOf: u2[0])) != Data("Inhalt".utf8) { f.append("flüchtige Link-Datei: Inhalt") }
                } else { f.append("flüchtige Datei-Adresse nicht kopiert") }
                if let u3 = try? LinkHinzufuegenIntent.vorbereiten(fest, erfasstOrdner: erfasst), u3 != [fest] { f.append("feste Datei-Adresse verändert") }

                do { try await u.dienst.legeDateienAb([fest]) } catch { f.append("legeDateienAb: \(error)") }
                if z.importe.count != 1 || z.importe[0].urls != [fest] || z.importe[0].punkte.count != 1 { f.append("importiere: \(z.importe.count)×") }
                if let p = z.importe.first?.punkte.first, p != CGPoint(x: 600, y: 400) { f.append("Blickmitte \(p) statt (600, 400)") }
                do { try await u.dienst.legeLinkAb(adresse: "https://example.invalid/x", titel: "X") } catch { f.append("legeLinkAb: \(error)") }
                if z.links.count != 1 || z.links[0].adresse != "https://example.invalid/x" || z.links[0].titel != "X" { f.append("fuegeWeblink: \(z.links)") }
                let treffer = await u.dienst.sucheFuerIntent("Gamma")
                if treffer.count != 1 || treffer[0].titel != "\(u.token) Gamma" { f.append("Suche: \(treffer)") }
                if z.vorn != 0 { f.append("Datei/Link/Suche holten FUNDUS \(z.vorn)× nach vorn") }

                // Öffnen: nur hier kommt FUNDUS nach vorn; Ziele, die es nicht gibt oder die zu anderen Bibliotheken gehören, werden abgelehnt
                do { try await u.dienst.oeffneFuerIntent(.karte(sammlung: kennung, board: 1, id: lib.karten[0])) } catch { f.append("oeffneFuerIntent: \(error)") }
                if !(await Entwicklung.warte("Öffnen", 4, leise: true) { z.gezeigt.count == 1 }) || z.vorn != 1 { f.append("Öffnen: \(z.gezeigt.count)× gezeigt, \(z.vorn)× vorn") }
                for (name, ziel) in [("Karte weg", SpotlightZiel.karte(sammlung: kennung, board: 1, id: 99_999)), ("Leinwand weg", .leinwand(sammlung: kennung, board: 555))] {
                    do { try await u.dienst.oeffneFuerIntent(ziel); f.append("\(name): nicht abgelehnt") } catch FundusIntentFehler.nichtGefunden {} catch { f.append("\(name): \(error)") }
                }
                do { try await u.dienst.oeffneFuerIntent(.leinwand(sammlung: "deadbeefdead", board: 1)); f.append("fremde Sammlung nicht abgelehnt") }
                catch FundusIntentFehler.andereSammlung {} catch { f.append("fremde Sammlung: \(error)") }
                if z.vorn != 1 { f.append("abgelehntes Öffnen holte nach vorn") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Kaltstart: Modell der App entsteht erst später – Schalter gilt schon vorher, die Aktion wartet statt abzubrechen; Öffnen wird je Aufruf höchstens einmal angestoßen; ein Klick ohne Sammlung wird verworfen") {
            await spotlightMitUmgebung("kalt", system: false) { u in
                guard let lib = await spotlightBibliothek(u.ordner.appendingPathComponent("lib"), token: u.token, zugang: u.zugang) else { return "Testbibliothek nicht anlegbar" }
                let z = u.zugang, kennung = spotlightKennung(lib)
                var f: [String] = []
                u.dienst.zugangErsatz = nil                       // die App hat noch kein Modell (SwiftUI baut es erst mit der Szene)
                u.dienst.startKarenz = 3                          // die Fassade soll hier nicht selbst starten
                u.dienst.zuletztBenutzterOrt = { lib.ort }
                if u.dienst.intentsErlaubt { f.append("Schalter gilt ohne Eintrag") }
                u.defaults.set(true, forKey: SpotlightSchluessel.intents(kennung))
                if !u.dienst.intentsErlaubt { f.append("Schalter gilt im Kaltstart nicht, solange es kein Modell gibt (zuletzt benutzter Ort)") }
                Task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    u.dienst.zugangErsatz = z                     // das Modell erscheint und öffnet die Sammlung von selbst
                    z.dbOrt = lib.ort
                    await z.oeffne(lib.ort)
                }
                do { _ = try await u.dienst.fuerAktion() } catch { f.append("Aktion im Kaltstart: \(error)") }
                if z.starts != 0 { f.append("die Fassade stieß das Öffnen an, obwohl die App es selbst tat: \(z.starts)×") }

                // Öffnen scheitert (Abbrechen, Fehler): genau ein Anstoß je Aufruf, kein Dauerfeuer im 100-ms-Takt
                z.schliesse(); z.starts = 0; z.bibliotheken = [:]
                u.dienst.startKarenz = 0.2
                let t0 = Date()
                let bereit = await u.dienst.stelleBereit(timeout: 1.5)
                if bereit { f.append("stelleBereit meldet bereit, obwohl nichts öffnet") }
                if z.starts != 1 { f.append("\(z.starts) Öffnungsversuche in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s statt 1") }
                // keine Sammlung gewählt (Begrüßung): sofort false, kein Warten, kein Anstoß
                z.dbOrt = nil; z.starts = 0
                let t1 = Date()
                if await u.dienst.stelleBereit(timeout: 5) || Date().timeIntervalSince(t1) > 1 || z.starts != 0 { f.append("ohne Sammlung: wartet oder startet") }

                // ein Klick, der nicht ausgeführt werden kann, wird verworfen – er darf nie Minuten später überraschend springen
                z.dbOrt = lib.ort
                u.dienst.bereitTimeout = 1.0
                u.dienst.oeffneTreffer(.karte(sammlung: kennung, board: 1, id: lib.karten[0]))
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                if u.dienst.wartendesZiel != nil { f.append("Klick bleibt vorgemerkt") }
                z.bibliotheken[lib.ort.path] = lib.ablage
                await z.oeffne(lib.ort)
                try? await Task.sleep(nanoseconds: 700_000_000)
                if !z.gezeigt.isEmpty || z.vorn != 0 { f.append("verworfener Klick wurde später ausgeführt (\(z.gezeigt.count)×, \(z.vorn)× nach vorn)") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Intents: Parameter-Auflösung gegen die Demo-Bibliothek – Leinwände, Karten (Titel und Volltext), Kennungen, bei AUS leer (nur Demo)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo (keine zweite Ablage auf der Kopie der echten Bibliothek)") }
            return await spotlightMitUmgebung("demo", system: false) { u in
                guard let demo = try? Ablage(dbURL: kontext.ort.appendingPathComponent("Fundus.db"), journal: nil) else { return "Demo-Bibliothek nicht öffenbar" }
                let z = u.zugang
                z.bibliotheken[kontext.ort.path] = demo
                z.dbOrt = kontext.ort
                let kennung = SpotlightLogik.sammlung(pfad: kontext.ort.path)
                var f: [String] = []
                SpotlightDienst.ersatz = u.dienst
                defer { SpotlightDienst.ersatz = nil }
                await z.oeffne(kontext.ort)

                let boardsDB = kontext.db.lies("SELECT id, name FROM board ORDER BY id") { ($0.ganz(0), $0.text(1)) }
                let ausLeinwaende = (try? await LeinwandQuery().allEntities()) ?? [LeinwandEntity(id: "?", name: "?")]
                let ausKarten = (try? await KarteQuery().entities(matching: "a")) ?? [KarteEntity(id: "?", titel: "?", leinwand: "?")]
                if !ausLeinwaende.isEmpty || !ausKarten.isEmpty { f.append("bei AUS nicht leer") }
                u.dienst.setzeIntentsAktiv(true)
                let leinwaende = (try? await LeinwandQuery().allEntities()) ?? []
                if leinwaende.map(\.name) != boardsDB.map(\.1) { f.append("Leinwände \(leinwaende.map(\.name)) statt \(boardsDB.map(\.1))") }
                for (e, b) in zip(leinwaende, boardsDB) where SpotlightLogik.ziel(aus: e.id) != .leinwand(sammlung: kennung, board: b.0) { f.append("Kennung der Leinwand \(b.1)") }
                if let zweite = leinwaende.dropFirst().first,
                   (try? await LeinwandQuery().entities(for: [zweite.id]))?.map(\.id) != [zweite.id] { f.append("entities(for:) einer Leinwand") }

                // eine echte Karte der Demo über ihren Titel finden
                let echte = kontext.db.lies("SELECT e.id, e.board_id, e.name, b.name FROM eintrag e JOIN board b ON b.id=e.board_id WHERE e.kategorie != 'weblink' ORDER BY e.id LIMIT 1") {
                    (id: $0.ganz(0), board: $0.ganz(1), name: $0.text(2), leinwand: $0.text(3))
                }.first
                guard let karte = echte else { return "Demo ohne Datei-Karte" }
                let wort = karte.name.components(separatedBy: CharacterSet.alphanumerics.inverted).first(where: { $0.count >= 4 }) ?? karte.name
                let gefunden = (try? await KarteQuery().entities(matching: wort)) ?? []
                let ihre = gefunden.first(where: { SpotlightLogik.ziel(aus: $0.id) == .karte(sammlung: kennung, board: karte.board, id: karte.id) })
                if ihre == nil { f.append("Karte „\(karte.name)“ nicht über „\(wort)“ gefunden (\(gefunden.count) Treffer)") }
                if let ihre {
                    if ihre.leinwand != karte.leinwand { f.append("Leinwand der Karte: \(ihre.leinwand)") }
                    if (try? await KarteQuery().entities(for: [ihre.id]))?.map(\.id) != [ihre.id] { f.append("entities(for:) einer Karte") }
                }
                // Volltext: ein Wort aus dem Text der Konzept-PDFs (Selbsttest „Vorschau und Volltext“ der Werkbank kennt es)
                if ((try? await KarteQuery().entities(matching: "Wärme"))?.count ?? 0) < 5 { f.append("Volltext „Wärme“ nicht gefunden") }
                if (try? await KarteQuery().entities(matching: "zzzqqq-gibt-es-nicht"))?.isEmpty != true { f.append("Unsinn liefert Treffer") }
                if (try? await KarteQuery().entities(matching: "  "))?.isEmpty != true { f.append("leere Suche liefert Treffer") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Stückelung: alle Zeilen kommen in Stücken an, die Pause folgt nur Stücken mit Miniaturen, ein Abbruch endet zwischen zwei Stücken (echtes Spotlight, nur Demo)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo: schreibt in den Spotlight-Index der Dev-App") }
            return await spotlightMitUmgebung("stuecke", system: true) { u in
                var f: [String] = []
                let index = u.index, token = u.token, sammlung = "dddddddddddd"
                func zeilen(_ n: Int, ab: Int, vorschau: String? = nil) -> [SpotlightZeile] {
                    (0..<n).map { SpotlightZeile(art: .karte, id: ab + $0, boardID: 1, boardName: "S", titel: "\(token) Stueck \(ab + $0)", tags: "", kommentar: "", vorschau: vorschau) }
                }
                // 7 Zeilen zu 3: ein Rest-Stück zählt mit; ohne Miniaturen schläft nichts (10 s Pause, nach drei Stücken wären es 30 s)
                var t0 = Date()
                do { try await index.indexiere(zeilen(7, ab: 100), sammlung: sammlung, vorschauOrdner: nil, stueck: 3, pause: .seconds(10)) } catch { return "Stücke: \(error)" }
                let ohneBild = Date().timeIntervalSince(t0)
                if await index.gesendet != 7 { f.append("\(await index.gesendet) gesendet statt 7 (3 + 3 + 1)") }
                if ohneBild >= 9 { f.append("Pause nach Stücken ohne Miniatur (\(Int(ohneBild)) s)") }
                // 4 Zeilen mit Miniatur zu 2: nach jedem Stück die Pause (Untergrenze, nie von der Last abhängig; im Energiesparmodus länger)
                let vorschauOrdner = u.ordner.appendingPathComponent("vorschau")
                try? FileManager.default.createDirectory(at: vorschauOrdner, withIntermediateDirectories: true)
                guard spotlightPNG(vorschauOrdner.appendingPathComponent("v.png"), breite: 64, hoehe: 80) else { return "Testbild nicht geschrieben" }
                t0 = Date()
                do { try await index.indexiere(zeilen(4, ab: 200, vorschau: "v.png"), sammlung: sammlung, vorschauOrdner: vorschauOrdner, stueck: 2, pause: .milliseconds(600)) } catch { return "Stücke mit Miniatur: \(error)" }
                let mitBild = Date().timeIntervalSince(t0)
                if await index.vorschauenGesendet != 4 { f.append("\(await index.vorschauenGesendet) Miniaturen statt 4") }
                if mitBild < 1.15 { f.append("Pause nach Stücken mit Miniatur fehlt (\(mitBild) s statt mindestens 1,2)") }
                // Abbruch: erst warten, bis die ersten Stücke draußen sind, dann abbrechen – es muss mittendrin enden, mit CancellationError
                let vor = await index.gesendet
                let t = Task { try await index.indexiere(zeilen(2000, ab: 1000), sammlung: sammlung, vorschauOrdner: nil, stueck: 1, pause: .zero) }
                var versuche = 0
                while await index.gesendet - vor < 2, versuche < 1000 { versuche += 1; try? await Task.sleep(nanoseconds: 2_000_000) }
                t.cancel()
                var abgebrochen = false
                if case .failure(let e) = await t.result { abgebrochen = e is CancellationError }
                let danach = await index.gesendet - vor
                if !abgebrochen || danach < 2 || danach >= 2000 { f.append("Abbruch: \(abgebrochen ? "mit" : "ohne") CancellationError, \(danach) von 2000 gesendet") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Aufräumen: Der Index der Dev-App ist am Ende leer (alle Test-Wurzeln und die echte Wurzel gelöscht; nur Demo)") {
            guard spotlightIstDemo else { return ueberspringe("nur in der Demo: nichts geschrieben, nichts aufzuräumen") }
            // Die Wurzel der App selbst („fundus“): In der Dev-App liegt nie etwas darunter; gelöscht wird sie trotzdem, damit nichts bleibt.
            do { try await SpotlightIndex(wurzel: SpotlightLogik.wurzel).entferneAlles() } catch { return "Löschen: \(error)" }
            let rest = await spotlightWarte("title == \"*\"c", erwartet: 0, limit: 15)
            if rest != 0 {
                let namen = await spotlightAbfrage("title == \"*\"c", limit: 5).map { $0.domainIdentifier ?? "?" }
                return "\(rest) Einträge im Index der Dev-App übrig: \(Set(namen).sorted())"
            }
            return nil
        }
    }

    /// Die zweite Leinwand einer Testbibliothek hat in diesen Tests nie Karten der anderen: Karte 1 (Beta) liegt auf ihr.
    private static func lib2(_ lib: (ablage: Ablage, karten: [Int], boards: [Int], ort: URL)) -> Int { lib.boards[1] }
}
#endif
