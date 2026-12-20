import AppIntents
import Foundation

// Paket 6: App Intents für Kurzbefehle, Spotlight-Aktionen und Siri. Alles läuft im App-Prozess (kein Intents-Extension-Ziel) und
// geht durch `SpotlightDienst`. Standard ist AUS: Ohne Einschalten („Für Kurzbefehle und Siri freigeben“) liefern Abfragen nichts, und
// jede Aktion bricht mit einer freundlichen Meldung ab, ohne die Sammlung zu öffnen. Nichts hier holt FUNDUS ungefragt nach vorn:
// Datei, Link und Suche setzen `openAppWhenRun = false` und rufen nie `holeNachVorn()`; nur die beiden „Öffnen“-Aktionen
// (ausdrücklicher Wunsch) kommen in den Vordergrund.

// MARK: - Fehler

enum FundusIntentFehler: Error, CustomLocalizedStringResourceConvertible {
    case ausgeschaltet, nichtBereit, keineDatei, nichtGefunden, andereSammlung, praesentation

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .ausgeschaltet:
            return "Kurzbefehle sind für diese Bibliothek ausgeschaltet. Du kannst sie in den FUNDUS-Einstellungen unter „Spotlight & Kurzbefehle“ einschalten."
        case .nichtBereit:
            return "FUNDUS hat keine Bibliothek geöffnet. Öffne FUNDUS einmal und wähle eine Bibliothek."
        case .keineDatei:
            return "Es wurde keine Datei übergeben, die FUNDUS ablegen kann."
        case .nichtGefunden:
            return "Das gibt es in dieser Bibliothek nicht mehr."
        case .andereSammlung:
            return "Das gehört zu einer anderen FUNDUS-Bibliothek. Öffne zuerst diese Bibliothek in FUNDUS."
        case .praesentation:
            return "FUNDUS zeigt gerade eine Präsentation. Beende sie (Esc) und führe die Aktion dann noch einmal aus."
        }
    }
}

// MARK: - Entitäten

/// Eine Leinwand (Reiter). `id` ist dieselbe Kennung wie im Spotlight-Index und enthält die Sammlung –
/// ein gespeicherter Kurzbefehl trifft so nie versehentlich eine Leinwand einer anderen Sammlung.
struct LeinwandEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Leinwand"
    static let defaultQuery = LeinwandQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct LeinwandQuery: EnumerableEntityQuery {
    @MainActor func allEntities() async throws -> [LeinwandEntity] {
        // Ausgeschaltet → leer, ohne die Datenbank anzufassen (Namen verlassen FUNDUS nur mit Opt-in).
        await SpotlightDienst.aktuell.leinwaendeFuerIntent().map { LeinwandEntity(id: $0.id, name: $0.name) }
    }
    @MainActor func entities(for identifiers: [String]) async throws -> [LeinwandEntity] {
        try await allEntities().filter { identifiers.contains($0.id) }
    }
}

/// Eine Karte (Dokument-Referenz) als Suchergebnis.
struct KarteEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Karte"
    static let defaultQuery = KarteQuery()
    let id: String
    let titel: String
    let leinwand: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(titel)", subtitle: "Leinwand „\(leinwand)“")
    }
}

struct KarteQuery: EntityStringQuery {
    @MainActor func entities(matching string: String) async throws -> [KarteEntity] {
        await SpotlightDienst.aktuell.sucheFuerIntent(string).map { KarteEntity(id: $0.id, titel: $0.titel, leinwand: $0.leinwand) }
    }
    @MainActor func entities(for identifiers: [String]) async throws -> [KarteEntity] {
        await SpotlightDienst.aktuell.kartenFuerIntent(ids: identifiers).map { KarteEntity(id: $0.id, titel: $0.titel, leinwand: $0.leinwand) }
    }
    @MainActor func suggestedEntities() async throws -> [KarteEntity] { [] }   // keine Vorschlagsliste: Namen bleiben privat
}

// MARK: - Aktionen

struct DateiHinzufuegenIntent: AppIntent {
    static let title: LocalizedStringResource = "Datei zu FUNDUS hinzufügen"
    static let description = IntentDescription("Legt Dateien als Karten auf der aktuellen Leinwand ab. FUNDUS merkt sich nur den Ort der Datei.")
    static let openAppWhenRun = false

    @Parameter(title: "Dateien") var dateien: [IntentFile]
    static var parameterSummary: some ParameterSummary { Summary("\(\.$dateien) zu FUNDUS hinzufügen") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let dienst = SpotlightDienst.aktuell
        let s = try await dienst.fuerAktion()
        let urls = try Self.vorbereiten(dateien, erfasstOrdner: s.erfasstOrdner)
        try await dienst.legeDateienAb(urls)
        return .result(dialog: "\(urls.count) Datei(en) zu FUNDUS hinzugefügt.")
    }

    /// Dateien mit festem Ort werden nur referenziert; flüchtige (Temp, Kurzbefehle-Container) werden nach `.erfasst/` kopiert, damit
    /// die Karte nicht auf einen verschwindenden Pfad zeigt.
    static func vorbereiten(_ dateien: [IntentFile], erfasstOrdner: URL) throws -> [URL] {
        var urls: [URL] = []
        for datei in dateien {
            if let u = datei.fileURL, !SpotlightLogik.istFluechtig(u) { urls.append(u); continue }
            try FileManager.default.createDirectory(at: erfasstOrdner, withIntermediateDirectories: true)
            let ziel = erfasstOrdner.appendingPathComponent("\(UUID().uuidString.prefix(8))-\(Self.dateiname(datei.filename))")
            try datei.data.write(to: ziel, options: .atomic)
            urls.append(ziel)
        }
        guard !urls.isEmpty else { throw FundusIntentFehler.keineDatei }
        return urls
    }

    /// Nur der Name, nie ein Pfad (ein Kurzbefehl könnte „../x“ liefern).
    static func dateiname(_ roh: String) -> String {
        let n = (roh as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty || n == ".." ? "Datei" : n
    }
}

struct LinkHinzufuegenIntent: AppIntent {
    static let title: LocalizedStringResource = "Link zu FUNDUS hinzufügen"
    static let description = IntentDescription("Legt eine Website als Link-Karte auf der aktuellen Leinwand ab.")
    static let openAppWhenRun = false

    @Parameter(title: "Adresse") var adresse: URL
    @Parameter(title: "Titel") var titel: String?
    static var parameterSummary: some ParameterSummary { Summary("\(\.$adresse) zu FUNDUS hinzufügen") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let dienst = SpotlightDienst.aktuell
        let s = try await dienst.fuerAktion()
        if adresse.isFileURL {          // eine Datei statt einer Website: wie „Datei hinzufügen“
            let urls = try Self.vorbereiten(adresse, erfasstOrdner: s.erfasstOrdner)
            try await dienst.legeDateienAb(urls)
        } else {
            try await dienst.legeLinkAb(adresse: adresse.absoluteString, titel: titel ?? "")
        }
        return .result(dialog: "Zu FUNDUS hinzugefügt.")
    }

    /// Eine Datei-Adresse an flüchtigem Ort wird nach `.erfasst/` kopiert (solange sie noch da ist), sonst nur referenziert.
    static func vorbereiten(_ datei: URL, erfasstOrdner: URL) throws -> [URL] {
        guard SpotlightLogik.istFluechtig(datei) else { return [datei] }
        try FileManager.default.createDirectory(at: erfasstOrdner, withIntermediateDirectories: true)
        let ziel = erfasstOrdner.appendingPathComponent("\(UUID().uuidString.prefix(8))-\(DateiHinzufuegenIntent.dateiname(datei.lastPathComponent))")
        do { try FileManager.default.copyItem(at: datei, to: ziel) } catch { throw FundusIntentFehler.keineDatei }
        return [ziel]
    }
}

struct KartenSucheIntent: AppIntent {
    static let title: LocalizedStringResource = "In FUNDUS suchen"
    static let description = IntentDescription("Sucht in Titeln, Schlagworten und Inhalten aller Karten und liefert die Treffer.")
    static let openAppWhenRun = false

    @Parameter(title: "Suchbegriff") var suchbegriff: String
    static var parameterSummary: some ParameterSummary { Summary("In FUNDUS nach \(\.$suchbegriff) suchen") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[KarteEntity]> & ProvidesDialog {
        _ = try await SpotlightDienst.aktuell.fuerAktion()
        let treffer = try await KarteQuery().entities(matching: suchbegriff)
        return .result(value: treffer, dialog: "\(treffer.count) Treffer in FUNDUS.")
    }
}

// MARK: - Öffnen (ausdrücklicher Wunsch: kommen in den Vordergrund)

struct LeinwandOeffnenIntent: OpenIntent {
    static let title: LocalizedStringResource = "Leinwand in FUNDUS öffnen"
    static let description = IntentDescription("Wechselt in FUNDUS zu einer Leinwand.")
    @Parameter(title: "Leinwand") var target: LeinwandEntity

    @MainActor func perform() async throws -> some IntentResult {
        guard let ziel = SpotlightLogik.ziel(aus: target.id) else { throw FundusIntentFehler.nichtGefunden }
        try await SpotlightDienst.aktuell.oeffneFuerIntent(ziel)   // dieselbe Logik wie der Spotlight-Klick
        return .result()
    }
}

struct KarteOeffnenIntent: OpenIntent {
    static let title: LocalizedStringResource = "Karte in FUNDUS zeigen"
    static let description = IntentDescription("Springt in FUNDUS zu einer Karte (z. B. einem Suchergebnis).")
    @Parameter(title: "Karte") var target: KarteEntity

    @MainActor func perform() async throws -> some IntentResult {
        guard let ziel = SpotlightLogik.ziel(aus: target.id) else { throw FundusIntentFehler.nichtGefunden }
        try await SpotlightDienst.aktuell.oeffneFuerIntent(ziel)
        return .result()
    }
}

// MARK: - Sprachbefehle / Spotlight-Aktionen (deutsch)

/// Jede Phrase MUSS `\(.applicationName)` enthalten (= CFBundleDisplayName, bei FUNDUS „FUNDUS“).
/// Keine Parameter in den Phrasen: Sonst würden Leinwand-Namen an Siri/Spotlight gehen.
/// Die Kurzbefehle sind immer sichtbar (der Anbieter ist statisch); ausgeschaltet antworten sie nur mit einem Hinweis.
struct FundusShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DateiHinzufuegenIntent(),
                    phrases: ["Datei zu \(.applicationName) hinzufügen",
                              "Füge eine Datei zu \(.applicationName) hinzu"],
                    shortTitle: "Datei hinzufügen", systemImageName: "plus.rectangle.on.folder")
        AppShortcut(intent: KartenSucheIntent(),
                    phrases: ["In \(.applicationName) suchen",
                              "Suche in \(.applicationName)"],
                    shortTitle: "In FUNDUS suchen", systemImageName: "magnifyingglass")
        AppShortcut(intent: LeinwandOeffnenIntent(),
                    phrases: ["Leinwand in \(.applicationName) öffnen",
                              "Öffne eine Leinwand in \(.applicationName)"],
                    shortTitle: "Leinwand öffnen", systemImageName: "square.stack.3d.up")
    }
}
