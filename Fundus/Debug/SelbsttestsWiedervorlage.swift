#if DEBUG
import Foundation

/// Selbsttests: Wiedervorlage an Karten der Leinwand.
extension Selbsttests {

    static func gruppeWiedervorlage() {
        registriere("Wiedervorlage: gespeichert, fällig gelistet, widerrufbar, übersteht Löschen mit Widerrufen, nicht in Kopien") {
            let app = kontext.app
            guard let ablage = app.ablage else { return "keine Bibliothek" }
            @MainActor func warte(_ fertig: () -> Bool) async {
                var n = 0
                while !fertig(), n < 100 { try? await Task.sleep(nanoseconds: 100_000_000); n += 1 }
            }
            @MainActor func ruhe() async { try? await Task.sleep(nanoseconds: 700_000_000) }
            let vorher = app.aktivBoard
            app.neueLeinwand()
            await warte { app.aktivBoard != vorher && app.boards.contains { $0.id == app.aktivBoard } }
            let test = app.aktivBoard
            await ruhe()
            app.fuegeWeblink(adresse: "message:%3Cwv@example.invalid%3E", titel: "Angebot nachfassen", kommentar: "")
            await warte { !app.eintraege.isEmpty }
            guard let id = app.eintraege.first?.id else { return "keine Karte" }
            var fehler: [String] = []
            @MainActor func gelistet() -> Bool { app.faelligeWiedervorlagen().contains { $0.id == id && $0.board == test } }

            app.setzeWiedervorlage([id], in: DateComponents(day: 3))
            if !gelistet() { fehler.append("in 3 Tagen fehlt in der Liste") }
            app.setzeWiedervorlage([id], in: DateComponents(day: 30))
            if gelistet() { fehler.append("in 30 Tagen steht schon in der Liste") }
            app.setzeWiedervorlage(id, "2020-01-01")
            await ruhe()
            app.wechsleBoard(vorher)
            await warte { app.geladenesBoard == vorher }
            if !gelistet() { fehler.append("von einer anderen Leinwand aus nicht gelistet") }
            app.springeZu(karte: id, board: test)
            await warte { app.geladenesBoard == test }
            if app.eintraege.first?.wiedervorlage != "2020-01-01" { fehler.append("nach dem Neuladen weg") }

            app.setzeWiedervorlage(id, nil)
            app.rueckgaengig()
            await ruhe()
            if await ablage.eintraege(board: test).first?.wiedervorlage != "2020-01-01" { fehler.append("Widerrufen bringt das Datum nicht zurück") }

            let kopie = await ablage.dupliziereBoard(test, name: "Wiedervorlage-Kopie")
            if await ablage.eintraege(board: kopie).first?.wiedervorlage != nil { fehler.append("die Kopie erbt das Datum") }

            if let karte = app.eintraege.first(where: { $0.id == id }) { app.entferne(karte) }
            await warte { !app.eintraege.contains { $0.id == id } }
            if gelistet() { fehler.append("gelöschte Karte steht noch in der Liste") }
            app.rueckgaengig()
            await ruhe()
            if await ablage.eintraege(board: test).first?.wiedervorlage != "2020-01-01" { fehler.append("nach Löschen + Widerrufen ist das Datum weg") }

            app.exportMeldung = nil
            app.wechsleBoard(vorher)
            for b in [kopie, test] { app.loescheLeinwand(b); await warte { !app.boards.contains { $0.id == b } } }
            return fehler.isEmpty ? nil : fehler.joined(separator: " · ")
        }

        registriere("Update von 1.4: Eine Bibliothek ohne die neuen Spalten öffnet mit ihrem Inhalt, Links und Wiedervorlage gehen danach") {
            await basisTestordner("von14") { ordner -> String? in
                let pfad = ordner.appendingPathComponent("Fundus.db")
                var erst: Ablage? = try? Ablage(dbURL: pfad)
                _ = await erst?.fuegeWeblink(adresse: "https://example.com", titel: "Beispiel", x: 10, y: 10)
                _ = await erst?.fuegeNotiz(board: 1, x: 40, y: 40)
                _ = await erst?.fuegeRahmen(board: 1, name: "Bereich", x: 0, y: 0, breite: 200, hoehe: 100, farbe: 0, reihenfolge: 0)
                await erst?.schliesse(); erst = nil
                // Stand 1.4 nachstellen: Die drei neuen Spalten gibt es noch nicht.
                guard let db = try? Datenbank(pfad: pfad.path) else { return "keine Datenbank" }
                guard db.exec("ALTER TABLE eintrag DROP COLUMN wiedervorlage;"), db.exec("ALTER TABLE board DROP COLUMN kennung;"), db.exec("ALTER TABLE rahmen DROP COLUMN kennung;") else { return "1.4-Stand nicht hergestellt" }
                db.schliesse()
                guard let jetzt = try? Ablage(dbURL: pfad) else { return "öffnet nicht" }
                var fehler: [String] = []
                let karten = await jetzt.eintraege(board: 1)
                if karten.map(\.name) != ["Beispiel"] { fehler.append("Karten nach dem Update: \(karten.map(\.name))") }
                if let k = karten.first {
                    await jetzt.setzeWiedervorlage(k.id, "2027-01-05")
                    let tag = await jetzt.eintraege(board: 1).first?.wiedervorlage
                    if tag != "2027-01-05" { fehler.append("Wiedervorlage nicht gespeichert") }
                }
                let kennung = await jetzt.leinwandKennung(1)
                if kennung == nil { fehler.append("Leinwand bekommt keine Link-Kennung") }
                let bereiche = await jetzt.rahmen(board: 1)
                if bereiche.map(\.name) != ["Bereich"] { fehler.append("Bereiche nach dem Update: \(bereiche.map(\.name))") }
                if let r = bereiche.first {
                    let k = await jetzt.bereichKennung(r.id)
                    if k == nil { fehler.append("Bereich bekommt keine Link-Kennung") }
                }
                await jetzt.schliesse()
                return fehler.isEmpty ? nil : fehler.joined(separator: " · ")
            }
        }
    }
}
#endif
