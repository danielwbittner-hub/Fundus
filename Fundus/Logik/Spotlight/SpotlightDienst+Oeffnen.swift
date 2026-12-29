import Foundation
import AppKit
import CoreSpotlight

// Paket 6: Treffer öffnen (Spotlight-Klick, „Öffnen“-Aktionen) und der Zugang der App Intents zur Sammlung. Teil von `SpotlightDienst`
// (Zustand dort). Grundsatz: Nur ein AUSDRÜCKLICHES Öffnen holt FUNDUS nach vorn; Datei, Link und Suche nie.

// MARK: - Bereitschaft

extension SpotlightDienst {
    /// Öffnet die zuletzt benutzte Sammlung, falls die App es nicht von selbst tut (Kaltstart durch Intent oder Klick), und wartet bis
    /// `timeout` Sekunden darauf. Mehrfach und von mehreren Seiten gleichzeitig aufrufbar – es öffnet immer nur EINS. Gibt sofort false
    /// zurück, wenn es gar keine Sammlung zum Öffnen gibt. Führt danach einen vorgemerkten Klick aus. Ein Aufruf stößt das Öffnen
    /// höchstens EINMAL an (sonst käme eine abgelehnte oder fehlgeschlagene Öffnung alle 100 ms zurück, samt Dialog).
    func stelleBereit(timeout: Double? = nil) async -> Bool {
        let start = Date()
        let ende = start.addingTimeInterval(timeout ?? bereitTimeout)
        var versucht = false
        while !istBereit {
            if Date() >= ende { return false }
            if let z = zugang {
                guard z.dbOrt != nil else { return false }       // keine Sammlung gewählt (Begrüßung): es gibt nichts zu öffnen
                // Erst der App Zeit lassen (ihr Fenster öffnet die Sammlung von selbst), dann selbst anstoßen.
                // `starteFallsMoeglich` muss mehrfach aufrufbar sein (siehe Paket-Dokument), denn beides kann sich überschneiden.
                if !versucht, startAufgabe == nil, Date().timeIntervalSince(start) >= startKarenz {
                    versucht = true
                    startAufgabe = Task { [weak self] in
                        await z.starteFallsMoeglich()
                        self?.startAufgabe = nil
                    }
                }
            }                                                    // sonst gibt es das Modell der App noch nicht: kurz warten
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        await arbeiteWartendesZielAb()
        return true
    }
}

// MARK: - Treffer öffnen

extension SpotlightDienst {
    /// Einziger Einstieg für Spotlight-Treffer – aus `application(_:continue:…)` UND `.onContinueUserActivity` (beide melden denselben
    /// Klick; der zweite wird verschluckt). Ist die App noch nicht bereit (Kaltstart), wird das Ziel vorgemerkt und nach dem Öffnen der
    /// Sammlung abgearbeitet. Der letzte Klick gewinnt.
    func oeffneTreffer(_ ziel: SpotlightZiel) {
        if let l = letzterKlick, l.ziel == ziel, Date().timeIntervalSince(l.zeit) < 1.5 { return }
        letzterKlick = (ziel, Date())
        klickNummer += 1
        let nummer = klickNummer
        Task { await fuehreAus(ziel, nummer: nummer, erlaubeWechsel: true) }
    }

    /// Führt einen vorgemerkten Klick aus, sobald die Sammlung offen ist (Aufrufer: `sammlungGeoeffnet`, `stelleBereit`).
    func arbeiteWartendesZielAb() async {
        guard let ziel = wartendesZiel, istBereit, !wechselLaeuft else { return }
        wartendesZiel = nil
        await fuehreAus(ziel, nummer: klickNummer, erlaubeWechsel: true)
    }

    private func fuehreAus(_ ziel: SpotlightZiel, nummer: Int, erlaubeWechsel: Bool) async {
        guard nummer == klickNummer, let z = zugang else { return }
        guard !z.praesentiert else {      // eine Präsentation läuft: kein Wechsel der Leinwand, kein Springen – der Klick wird verworfen
            wartendesZiel = nil
            z.exportMeldung = "Während einer Präsentation öffnet FUNDUS keine Treffer."
            return
        }
        guard istBereit, !wechselLaeuft, let s = sammlung else {      // noch nicht offen / gerade im Wechsel
            wartendesZiel = ziel                                      // der letzte Klick gewinnt
            if !wechselLaeuft, !(await stelleBereit()), wartendesZiel == ziel { wartendesZiel = nil }   // ließ sich nichts öffnen: verwerfen, nie später nachholen
            return
        }
        wartendesZiel = nil
        guard ziel.sammlung == s.kennung else {      // Treffer einer anderen Sammlung (der Index bleibt nach einem Wechsel bestehen)
            guard erlaubeWechsel, let pfad = registrierte()[ziel.sammlung],
                  FileManager.default.fileExists(atPath: pfad + "/Fundus.db") else {
                z.exportMeldung = "Dieser Treffer gehört zu einer anderen Bibliothek, die nicht erreichbar ist."
                return
            }
            wechselLaeuft = true
            await z.waehleOrt(URL(fileURLWithPath: pfad, isDirectory: true))
            wechselLaeuft = false
            if nummer == klickNummer { await fuehreAus(ziel, nummer: nummer, erlaubeWechsel: false) }   // genau EIN Wechsel – keine Schleife
            else { await arbeiteWartendesZielAb() }                                                     // inzwischen ein neuerer Klick
            return
        }
        z.holeNachVorn()
        switch ziel {
        case .leinwand(_, let board):
            if z.boards.contains(where: { $0.id == board }) { z.wechsleBoard(board) }
            else { veralteterTreffer(SpotlightLogik.kennung(leinwand: board, sammlung: s.kennung), "Diese Leinwand gibt es nicht mehr.") }
        case .karte(_, let board, let id):
            guard await s.ablage.eintragVorhanden(id, board: board) else {
                veralteterTreffer(SpotlightLogik.kennung(karte: id, board: board, sammlung: s.kennung), "Diese Karte gibt es nicht mehr.")
                return
            }
            // Kaltstart: Zentrieren braucht die Leinwandgröße, die erst nach dem ersten Layout steht – höchstens `layoutTimeout` warten.
            let ende = Date().addingTimeInterval(layoutTimeout)
            while z.leinwandGroesse.width <= 20, Date() < ende { try? await Task.sleep(nanoseconds: 100_000_000) }
            guard nummer == klickNummer else { return }       // inzwischen ein neuerer Klick
            z.zeigeKarte(boardID: board, karteID: id)
        case .bereich(_, let board, let id):
            let ende = Date().addingTimeInterval(layoutTimeout)   // Einpassen braucht wie oben die Leinwandgröße
            while z.leinwandGroesse.width <= 20, Date() < ende { try? await Task.sleep(nanoseconds: 100_000_000) }
            guard nummer == klickNummer else { return }
            z.zeigeBereich(boardID: board, rahmenID: id)
        }
    }

    /// Der Treffer zeigt auf etwas, das es nicht mehr gibt: Meldung und den Eintrag aus dem Index nehmen.
    private func veralteterTreffer(_ kennung: String, _ meldung: String) {
        zugang?.exportMeldung = meldung
        let index = self.index
        Task { try? await index.entferne(kennungen: [kennung]) }
    }
}

// MARK: - Zugang der App Intents

/// Was die App Intents von einer Leinwand wissen: Kennung (dieselbe wie im Spotlight-Index, enthält die Sammlung) und Name.
struct IntentLeinwand: Sendable, Equatable {
    let id: String
    let name: String
}

/// Was die App Intents von einer Karte wissen (mehr verlässt FUNDUS nicht): Kennung, Titel, Leinwand-Name.
struct IntentKarte: Sendable, Equatable {
    let id: String
    let titel: String
    let leinwand: String
}

extension SpotlightDienst {
    /// Die bereite Sammlung für eine Aktion – nur wenn der Intents-Schalter an ist (sonst wird nicht einmal die Sammlung geöffnet).
    func fuerAktion() async throws -> SpotlightSammlung {
        guard intentsErlaubt else { throw FundusIntentFehler.ausgeschaltet }
        guard await stelleBereit(), let s = sammlung else { throw FundusIntentFehler.nichtBereit }
        guard zugang?.praesentiert != true else { throw FundusIntentFehler.praesentation }   // Dateien, Links und Öffnen ändern sonst die Leinwand der Folienfahrt
        return s
    }

    /// Leinwände der Sammlung; ausgeschaltet oder nicht bereit → leer, ohne die Datenbank anzufassen.
    func leinwaendeFuerIntent() async -> [IntentLeinwand] {
        guard intentsErlaubt, await stelleBereit(), let s = sammlung, let z = zugang else { return [] }
        return z.boards.map { IntentLeinwand(id: SpotlightLogik.kennung(leinwand: $0.id, sammlung: s.kennung), name: $0.name) }
    }

    /// Volltextsuche für den Such-Intent (die App durchsucht dabei auch den Volltext – ausgegeben werden nur Titel und Leinwand).
    func sucheFuerIntent(_ text: String, grenze: Int = 25) async -> [IntentKarte] {
        guard intentsErlaubt, await stelleBereit(), let s = sammlung else { return [] }
        return await s.ablage.globalSuche(text, grenze: grenze).map {
            IntentKarte(id: SpotlightLogik.kennung(karte: $0.id, board: $0.boardID, sammlung: s.kennung), titel: $0.name, leinwand: $0.boardName)
        }
    }

    /// Karten zu Kennungen (gespeicherte Kurzbefehle): nur die der geöffneten Sammlung, nur solche, die es noch gibt.
    func kartenFuerIntent(ids: [String]) async -> [IntentKarte] {
        guard intentsErlaubt, await stelleBereit(), let s = sammlung else { return [] }
        // Je Karten-ID eine MENGE von Leinwänden: Eine veraltete Kennung (Karte inzwischen verschoben) darf die gültige nicht verdrängen.
        let gesucht: [Int: Set<Int>] = ids.reduce(into: [:]) { dict, kennung in
            if case .karte(let k, let board, let id)? = SpotlightLogik.ziel(aus: kennung), k == s.kennung { dict[id, default: []].insert(board) }
        }
        return await s.ablage.spotlightKarten(ids: Array(gesucht.keys)).filter { gesucht[$0.id]?.contains($0.boardID) == true }.map {
            IntentKarte(id: SpotlightLogik.kennung($0, sammlung: s.kennung), titel: SpotlightLogik.anzeigetitel($0), leinwand: $0.boardName)
        }
    }

    /// Dateien (mit festem Ort, nur referenziert) als Karten an die Blickmitte legen – ohne FUNDUS nach vorn zu holen.
    func legeDateienAb(_ urls: [URL]) async throws {
        _ = try await fuerAktion()
        guard !urls.isEmpty, let z = zugang else { throw FundusIntentFehler.keineDatei }
        let mitte = z.blickMitte()
        z.importiere(urls, an: urls.indices.map { CGPoint(x: mitte.x + Double($0) * 26, y: mitte.y + Double($0) * 26) })
    }

    /// Eine Website als Link-Karte ablegen. Wie jeder von Hand angelegte Link holt FUNDUS danach Titel und Symbol aus dem Netz (vorhandenes
    /// Verhalten von `fuegeWeblink`). Ohne FUNDUS nach vorn zu holen.
    func legeLinkAb(adresse: String, titel: String) async throws {
        _ = try await fuerAktion()
        guard let z = zugang else { throw FundusIntentFehler.nichtBereit }
        z.fuegeWeblink(adresse: adresse, titel: titel, kommentar: "")
    }

    /// Ausdrückliches Öffnen (die „Öffnen“-Aktionen): prüft zuerst, ob es das Ziel gibt, und holt FUNDUS dann nach vorn.
    func oeffneFuerIntent(_ ziel: SpotlightZiel) async throws {
        let s = try await fuerAktion()
        guard ziel.sammlung == s.kennung else { throw FundusIntentFehler.andereSammlung }
        switch ziel {
        case .leinwand(_, let board):
            guard zugang?.boards.contains(where: { $0.id == board }) == true else { throw FundusIntentFehler.nichtGefunden }
        case .karte(_, let board, let id):
            guard await s.ablage.eintragVorhanden(id, board: board) else { throw FundusIntentFehler.nichtGefunden }
        case .bereich(_, let board, let id):
            guard await s.ablage.rahmen(board: board).contains(where: { $0.id == id }) else { throw FundusIntentFehler.nichtGefunden }
        }
        oeffneTreffer(ziel)
    }
}

// MARK: - Eingang für NSUserActivity

enum SpotlightEingang {
    /// Gemeinsamer Einstieg für den AppDelegate und `.onContinueUserActivity(CSSearchableItemActionType)`. Gibt true zurück, wenn
    /// die Aktivität ein FUNDUS-Treffer war (und damit behandelt ist).
    @MainActor @discardableResult
    static func verarbeite(_ aktivitaet: NSUserActivity, dienst: SpotlightDienst? = nil) -> Bool {
        guard aktivitaet.activityType == CSSearchableItemActionType,
              let kennung = aktivitaet.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let ziel = SpotlightLogik.ziel(aus: kennung) else { return false }
        (dienst ?? SpotlightDienst.aktuell).oeffneTreffer(ziel)
        return true
    }
}
