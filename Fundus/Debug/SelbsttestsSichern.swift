#if DEBUG
import Foundation

/// Sichern während eines Wechsels: Bis 1.3.1 konnte ⌘Q dabei eine Leinwand leeren oder in die falsche Bibliothek schreiben.
extension Selbsttests {

    /// Der angestoßene Wechsel lädt im Hintergrund.
    private static func warte() async { try? await Task.sleep(nanoseconds: 500_000_000) }

    // MARK: Sichern während eines Wechsels (Datenverlust bis 1.3.1)

    static func gruppeSichern() {
        registriere("Leinwand/Sichern beim Leinwandwechsel: der alte Inhalt landet nie in der Ziel-Leinwand") {
            let app = kontext.app
            @MainActor func zahl(_ b: Int) -> [Int] {
                ["eintrag", "notiz", "rahmen", "ordner"].map { t in kontext.db.lies("SELECT COUNT(*) FROM \(t) WHERE board_id=?", [.ganz(b)]) { $0.ganz(0) }.first ?? -1 }
            }
            let a = app.aktivBoard
            guard let b = app.boards.first(where: { $0.id != a && zahl($0.id) != zahl(a) })?.id else { return "keine zweite Leinwand mit anderem Inhalt" }
            let vorher = zahl(b), vorherA = zahl(a)
            app.wechsleBoard(b)
            await app.sichereLeinwand()   // ⌘Q, bevor die Ziel-Leinwand geladen ist
            let nachher = zahl(b)
            await warte()
            app.wechsleBoard(a)
            await warte()
            return nachher == vorher && zahl(a) == vorherA ? nil : "Ziel-Leinwand \(vorher) → \(nachher), Ausgangs-Leinwand \(vorherA) → \(zahl(a))"
        }
        registriere("Leinwand/Sichern beim Bibliothekswechsel: die alte Leinwand landet nie in der neuen Bibliothek") {
            let app = kontext.app
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil else { return uebersprungen("öffnet eine zweite Bibliothek: nur auf der Demo") }
            return await basisTestordner("wechsel") { ordner in
                let pfad = ordner.appendingPathComponent("Fundus.db")
                var fremd: Ablage? = try? Ablage(dbURL: pfad)
                for i in 1...3 { _ = await fremd?.fuegeNotiz(board: 1, x: Double(i) * 50, y: 0) }
                await fremd?.schliesse(); fremd = nil
                guard let db2 = try? Datenbank(pfad: pfad.path) else { return "zweite Bibliothek nicht angelegt" }
                @MainActor func stand() -> [Int] {
                    ["eintrag", "notiz"].map { t in db2.lies("SELECT COUNT(*) FROM \(t)") { $0.ganz(0) }.first ?? -1 }
                }
                let vorher = stand()
                let oeffnen = Task { await app.waehleOrt(ordner) }
                let ende = Date().addingTimeInterval(20)
                while app.ablage?.dbURL.standardizedFileURL.path != pfad.standardizedFileURL.path, Date() < ende { await Task.yield() }
                await app.sichereLeinwand()   // ⌘Q in diesem Fenster
                await oeffnen.value
                let nachher = stand()
                db2.schliesse()
                await app.waehleOrt(kontext.ort)
                return vorher == nachher ? nil : "neue Bibliothek (Karten, Zettel) \(vorher) → \(nachher)"
            }
        }
    }
}
#endif
