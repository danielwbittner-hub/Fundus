import SwiftUI

/// Rückfrage vor „Alle übernehmen“, wenn es mehr als `AppModell.alleOhneFrage` Vorschläge sind.
struct VorschlagsFrage: Identifiable, Equatable {
    let karte: Int
    let name: String
    let tags: [String]
    var id: Int { karte }
}

extension TagFortschritt {
    static let leer = TagFortschritt(text: .init(erledigt: 0, gesamt: 0), bild: .init(erledigt: 0, gesamt: 0),
                                     ki: .init(erledigt: 0, gesamt: 0), laeuft: false)
}

extension IntelligenzModell {
    /// Statuszeile einer Stufe der Tag-Vorschläge („12 von 14 Karten analysiert …“); nil = nichts zu melden (Stufe aus).
    nonisolated static func tagsStatusText(aktiv: Bool, teil: TagFortschritt.Teil, laeuft: Bool, einheit: String, leer: String) -> String? {
        guard aktiv else { return nil }
        if teil.gesamt == 0 { return laeuft ? "Zählt …" : leer }
        let rest = teil.erledigt >= teil.gesamt ? "" : laeuft ? " …" : " – der Rest wird beim nächsten Start nachgeholt"
        return "\(teil.erledigt) von \(teil.gesamt) \(einheit)\(rest)"
    }
}

/// Tag-Vorschläge, Kurzbeschreibungen und Farben (Paket U3): Anbindung des `Tagassistent` an die Oberfläche. Alles hier ist Opt-in und standardmäßig
/// aus; Vorschläge ändern nie ungefragt etwas an den Schlagworten einer Karte (nur „Übernehmen“ tut das, über denselben Weg wie das Eintippen).
extension AppModell {
    /// Ab dieser Zahl fragt „Alle übernehmen“ nach.
    static let alleOhneFrage = 5

    /// Nach dem Öffnen einer Sammlung: Dienst anlegen (je Sammlung einer), Rückrufe anbinden, Pflege starten, solange eine Stufe an ist (alle aus: tut
    /// nichts, lädt kein Modell, legt keine Tabelle an). Wiederholbar: Die Pflege der vorigen Sammlung endet zuerst – nie `setzeAktiv(…, false)`, das
    /// schaltete die Einstellung des Nutzers aus.
    func starteTagVorschlaege(fuer ablage: Ablage) async {
        await tags?.stoppeTagPflege()
        await tags?.beobachteFortschritt(nil)
        await tags?.beobachteKarten(nil)
        #if DEBUG
        let t = Entwicklung.tagsAssistent(fuer: ablage) ?? Tagassistent(ablage: ablage)   // Aufnahmen: Ersatz-Erzeuger statt des Systemmodells
        #else
        let t = Tagassistent(ablage: ablage)
        #endif
        tags = t
        verworfeneVorschlaege = [:]   // gehört zur Sammlung, nicht zur App
        let modell = intelligenz
        // Die Schalter erst jetzt lesen (nicht im `init`): Eine Registrierung des Debug-Laufs gilt dort noch nicht.
        modell.tagsText = t.aktiv(.text); modell.tagsBild = t.aktiv(.bild); modell.tagsKI = t.aktiv(.ki)
        modell.tagsFortschritt = .leer
        // Rückrufe kommen von einem Hintergrund-Executor; eine Warteschlange statt eines Tasks je Meldung hält ihre Reihenfolge (die letzte
        // Meldung „läuft nicht mehr“ darf nie von einer älteren überholt werden). Die Karten-Meldung ist gebündelt (höchstens 1 je Sekunde).
        await t.beobachteFortschritt { f in DispatchQueue.main.async { MainActor.assumeIsolated { modell.tagsFortschritt = f } } }
        await t.beobachteKarten { [weak self] ids in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tagsKartenNeu(ids) } } }
        await t.starteTagPflege()
        if t.irgendeineStufeAktiv { Task { await aktualisiereTagsStatus() } }
    }

    /// Die Hintergrundanalyse hat zu diesen Karten Neues gespeichert: der Inspektor lädt nur dann neu, wenn er eine davon zeigt
    /// (sonst zeichnete er bei laufender Analyse jede Sekunde neu).
    func tagsKartenNeu(_ ids: Set<Int>) {
        guard markierung.count <= 1, case .karte(let id)? = auswahl, ids.contains(id) else { return }
        intelligenz.tagsStand += 1
    }

    // MARK: Einstellungen

    /// Schalter in den Einstellungen. Immer über den Dienst: Nur `@AppStorage` startete beim Einschalten keine Pflege und beendete beim
    /// Ausschalten keine.
    func setzeTagsStufe(_ stufe: Tagassistent.Stufe, _ an: Bool) {
        switch stufe { case .text: intelligenz.tagsText = an; case .bild: intelligenz.tagsBild = an; case .ki: intelligenz.tagsKI = an }
        guard let tags else { UserDefaults.standard.set(an, forKey: stufe.schluessel); return }
        Task { await tags.setzeAktiv(stufe, an); await aktualisiereTagsStatus(); intelligenz.tagsStand += 1 }
    }

    /// Zähler und Verfügbarkeit des Systemmodells holen (beim Erscheinen der Einstellungen, nach Schalter und Löschen). Nie im `body`
    /// rufen: Jeder Zähler ist eine Datenbankabfrage.
    func aktualisiereTagsStatus() async {
        let m = intelligenz
        if case .nichtVerfuegbar(let grund) = tags?.kiZustand() ?? TagKI.zustand { m.tagsKIGrund = grund } else { m.tagsKIGrund = nil }
        guard let tags else { return }
        let f = await tags.fortschritt()
        // Läuft die Analyse, kommen die Stände von ihr (ein älterer Zähler dürfte die letzte Meldung nicht überschreiben); nur der erste fehlt noch.
        if !f.laeuft || m.tagsFortschritt == .leer { m.tagsFortschritt = f }
    }

    func tagsNeuBerechnen() {
        guard let tags else { return }
        Task { await tags.berechneNeu(); await aktualisiereTagsStatus(); intelligenz.tagsStand += 1 }
    }

    func tagsLoeschen() {
        guard let tags else { return }
        Task { await tags.loescheAlles(); await aktualisiereTagsStatus(); intelligenz.tagsStand += 1 }
    }

    // MARK: Übernehmen und Verwerfen (Inspektor)

    /// Übernimmt Vorschläge als Schlagworte – über `setzeTags`, also mit einem einzigen Widerrufen-Schritt, im Volltext und im Modell der Leinwand.
    func uebernehmeVorschlaege(_ id: Int, _ neu: [String]) {
        guard let e = eintraege.first(where: { $0.id == id }), !neu.isEmpty else { return }
        setzeTags(id, (e.tagListe + neu).joined(separator: " "))
    }

    /// „Alle übernehmen“: ab 6 Vorschlägen erst nach Rückfrage.
    func uebernehmeAlleVorschlaege(_ e: Eintrag, _ tags: [String]) {
        if tags.count > AppModell.alleOhneFrage { alleVorschlaegeFrage = VorschlagsFrage(karte: e.id, name: e.name, tags: tags) }
        else { uebernehmeVorschlaege(e.id, tags) }
    }

    func bestaetigeAlleVorschlaege() {
        guard let f = alleVorschlaegeFrage else { return }
        alleVorschlaegeFrage = nil
        uebernehmeVorschlaege(f.karte, f.tags)
    }

    /// „×“ am Chip: das Tag wird für diese Karte dauerhaft nicht mehr vorgeschlagen. Widerrufbar wie jede Änderung (der Schnappschuss trägt die
    /// Ablehnungen dieser Sitzung, `gleicheVerworfeneAn` hebt sie auf).
    func verwirfVorschlag(_ id: Int, _ tag: String) {
        guard let tags else { return }
        merke()
        verworfeneVorschlaege[id, default: []].insert(tag.lowercased())
        Task {
            if await !tags.verwirf(karte: id, tag: tag) {
                verworfeneVorschlaege[id]?.remove(tag.lowercased())
                exportMeldung = "Der Vorschlag ließ sich nicht verwerfen."
            }
            intelligenz.tagsStand += 1
        }
    }

    /// Widerrufen/Wiederholen: bringt die Ablehnungen der Datenbank auf den Stand des Schnappschusses (nur, was sich unterscheidet).
    func gleicheVerworfeneAn(_ soll: [Int: Set<String>]) {
        guard soll != verworfeneVorschlaege else { return }
        var zulassen: [(Int, String)] = [], verwerfen: [(Int, String)] = []
        for (id, t) in verworfeneVorschlaege { for x in t.subtracting(soll[id] ?? []) { zulassen.append((id, x)) } }
        for (id, t) in soll { for x in t.subtracting(verworfeneVorschlaege[id] ?? []) { verwerfen.append((id, x)) } }
        verworfeneVorschlaege = soll
        guard let tags else { return }
        Task {
            for (id, x) in zulassen { await tags.lasseWiederZu(karte: id, tag: x) }
            for (id, x) in verwerfen { await tags.verwirf(karte: id, tag: x) }
            intelligenz.tagsStand += 1
        }
    }

    /// Karten, deren Schlagworte ein Schnappschuss ändert (Karten-ID, Schlagworte danach) – zu ermitteln, bevor er angewendet wird.
    func tagsAenderungen(gegen s: Schnappschuss) -> [(Int, String)] {
        let jetzt = Dictionary(eintraege.map { ($0.id, $0.tags) }, uniquingKeysWith: { a, _ in a })
        return s.eintraege.compactMap { n in jetzt[n.id].flatMap { $0 != n.tags ? (n.id, n.tags) : nil } }
    }

    // MARK: Kommentar

    /// Setzt den Kommentar einer Karte (Kurzbeschreibung übernehmen oder wieder entfernen). Ein Widerrufen-Schritt; geändert wird nur auf Knopfdruck.
    func setzeKartenKommentar(_ id: Int, _ text: String) {
        guard let ablage, let i = eintraege.firstIndex(where: { $0.id == id }), eintraege[i].kommentar != text else { return }
        merke()
        eintraege[i].kommentar = text
        Task {
            if await !ablage.setzeKommentar(id, text) { exportMeldung = "Der Kommentar ließ sich nicht speichern."; return }
            await semantik?.aktualisiere(karte: id)   // der Bedeutungsvektor enthält den Kommentar
        }
    }
}
