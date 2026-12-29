#if DEBUG
import Foundation

/// Selbsttests: Link auf eine Leinwand. Ruft den Eingang direkt auf – ein echter `open`-Aufruf könnte eine andere App starten.
extension Selbsttests {

    static func gruppeLeinwandLink() {
        registriere("Leinwand-Link: öffnet genau seine Leinwand, nie eine Kopie oder die Nachfolgerin einer gelöschten") {
            let app = kontext.app
            guard let ablage = app.ablage else { return "keine Bibliothek" }
            let s = LeinwandLink.schema, k = "0f0e0d0c-0b0a-4908-8706-050403020100"
            for art in [LeinwandLink.Art.leinwand, .bereich] {
                guard let g = LeinwandLink.lies(URL(string: LeinwandLink.adresse(k, art))!), g.art == art, g.kennung == k else { return "eigener Link nicht gelesen: \(art)" }
            }
            for falsch in ["\(s)x://leinwand/\(k)", "\(s)://karte/\(k)", "\(s)://leinwand/7", "\(s)://leinwand/\(k)/x", "\(s)://leinwand"] {
                if LeinwandLink.lies(URL(string: falsch)!) != nil { return "angenommen: \(falsch)" }
            }

            @MainActor func warte(_ fertig: () -> Bool) async {
                var n = 0
                while !fertig(), n < 100 { try? await Task.sleep(nanoseconds: 100_000_000); n += 1 }
            }
            @MainActor func neueLeinwand() async -> Int {
                let vorher = app.aktivBoard
                app.neueLeinwand()
                await warte { app.aktivBoard != vorher && app.boards.contains { $0.id == app.aktivBoard } }
                return app.aktivBoard
            }
            @MainActor func loesche(_ id: Int) async {
                app.loescheLeinwand(id)
                await warte { !app.boards.contains { $0.id == id } }
            }
            let vorher = app.aktivBoard
            let test = await neueLeinwand()
            guard let kennung = await ablage.leinwandKennung(test), await ablage.leinwandKennung(test) == kennung else { return "Kennung nicht beständig" }
            let kopie = await ablage.dupliziereBoard(test, name: "Link-Kopie")
            let kennungDerKopie = await ablage.leinwandKennung(kopie)
            var fehler: String?
            if kennungDerKopie == kennung { fehler = "Kopie hat dieselbe Kennung" }

            app.wechsleBoard(vorher)
            await app.oeffneLeinwandLink(URL(string: LeinwandLink.adresse(kennung))!)
            await warte { app.aktivBoard == test }
            if app.aktivBoard != test { fehler = "Link öffnet Leinwand \(app.aktivBoard) statt \(test)" }

            // Löschen und neu anlegen: SQLite vergibt die höchste Nummer erneut – der alte Link darf dort nicht landen.
            app.wechsleBoard(vorher)
            await loesche(kopie)
            await loesche(test)
            let neu = await neueLeinwand()
            app.wechsleBoard(vorher)
            await app.oeffneLeinwandLink(URL(string: LeinwandLink.adresse(kennung))!)
            try? await Task.sleep(nanoseconds: 500_000_000)
            if app.aktivBoard != vorher { fehler = "alter Link öffnet Leinwand \(app.aktivBoard) (neu angelegt: \(neu))" }
            app.exportMeldung = nil
            await loesche(neu)
            return fehler
        }

        registriere("Bereichs-Link: springt zum Bereich, übersteht Löschen mit Widerrufen, trifft nie einen Nachfolger") {
            let app = kontext.app
            guard let ablage = app.ablage else { return "keine Bibliothek" }
            @MainActor func warte(_ fertig: () -> Bool) async {
                var n = 0
                while !fertig(), n < 100 { try? await Task.sleep(nanoseconds: 100_000_000); n += 1 }
            }
            @MainActor func oeffne(_ kennung: String) async {
                try? await Task.sleep(nanoseconds: 1_600_000_000)   // zwei gleiche Klicks binnen 1,5 s gelten als einer
                await app.oeffneLeinwandLink(URL(string: LeinwandLink.adresse(kennung, .bereich))!)
            }
            let vorher = app.aktivBoard
            app.neueLeinwand()
            await warte { app.aktivBoard != vorher && app.boards.contains { $0.id == app.aktivBoard } }
            let test = app.aktivBoard
            try? await Task.sleep(nanoseconds: 500_000_000)
            app.neuerRahmen()
            await warte { !app.rahmenListe.isEmpty }
            guard let id = app.rahmenListe.first?.id, let kennung = await ablage.bereichKennung(id) else { return "kein Bereich" }
            var fehler: String?

            for (fall, weg) in [("andere Leinwand", { app.wechsleBoard(vorher) }),
                                ("gleiche Leinwand", { app.aktiverRahmen = nil }),
                                ("aus einem Board", { app.neuesKanban(.leer) })] as [(String, () -> Void)] {
                weg()
                try? await Task.sleep(nanoseconds: 700_000_000)
                let brett = app.aktivesKanban
                await oeffne(kennung)
                await warte { app.aktivBoard == test && app.aktiverRahmen == id && app.aktivesKanban == nil }
                if app.aktivBoard != test || app.aktiverRahmen != id || app.aktivesKanban != nil { fehler = "\(fall): Bereich nicht angesprungen" }
                if let brett { app.kanban.loesche(board: brett) }
            }

            app.loescheRahmen(id)
            try? await Task.sleep(nanoseconds: 500_000_000)
            app.rueckgaengig()
            try? await Task.sleep(nanoseconds: 700_000_000)
            if await ablage.bereich(mitKennung: kennung)?.id != id { fehler = "nach Löschen + Widerrufen ist die Kennung weg" }

            // Löschen ohne Widerrufen: der nächste Bereich bekommt dieselbe Nummer, aber nie dieselbe Kennung.
            app.loescheRahmen(id)
            try? await Task.sleep(nanoseconds: 500_000_000)
            app.neuerRahmen()
            await warte { !app.rahmenListe.isEmpty }
            if await ablage.bereich(mitKennung: kennung) != nil { fehler = "alter Link zeigt auf den neuen Bereich" }

            app.exportMeldung = nil
            app.wechsleBoard(vorher)
            app.loescheLeinwand(test)
            await warte { !app.boards.contains { $0.id == test } }
            return fehler
        }
    }
}
#endif
