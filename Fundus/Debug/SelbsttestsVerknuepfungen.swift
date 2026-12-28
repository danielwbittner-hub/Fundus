#if DEBUG
import Foundation

extension Selbsttests {
    /// Dateikarten nach Änderungen im Finder: wiederfinden, aber nie auf den Papierkorb oder eine frühere Datei zeigen.
    static func gruppeVerknuepfungen() {
        registriere("Verknüpfungen: umbenannt/verschoben wiedergefunden, nie Papierkorb oder frühere Datei, kein Dauerschreiben") {
            await basisTestordner("verknuepfungen") { ordner in
                let app = kontext.app
                let fm = FileManager.default
                func p(_ n: String) -> URL { ordner.appendingPathComponent(n) }
                func schreib(_ n: String) { try? Data(n.utf8).write(to: p(n), options: .atomic) }   // wie „Sichern“ in einer App
                func verschiebe(_ von: String, _ nach: String) { try? fm.moveItem(at: p(von), to: p(nach)) }
                @MainActor func warte(_ fertig: () -> Bool) async {
                    var n = 0
                    while !fertig(), n < 100 { try? await Task.sleep(nanoseconds: 100_000_000); n += 1 }
                }

                for u in ["sub", ".Trash", "Ordner", "echt"] { try? fm.createDirectory(at: p(u), withIntermediateDirectories: true) }
                try? fm.createSymbolicLink(at: p("verweis"), withDestinationURL: p("echt"))
                let dateien = ["Übersicht.txt", "beides.txt", "defekt.txt", "korb.txt", "relink.txt", "gespeichert.txt", "bleibt.txt",
                               "altbestand.txt"]
                for n in dateien + ["relink neu.txt", "echt/perlink.txt", "fremd.txt"] { schreib(n) }
                let namen = dateien + ["verweis/perlink.txt", "Ordner"]

                let vorher = app.aktivBoard
                app.neueLeinwand()
                await warte { app.aktivBoard != vorher && app.eintraege.isEmpty }
                let test = app.aktivBoard
                app.importiere(namen.map { p($0) }, an: [])
                await warte { app.eintraege.count == namen.count && app.eintraege.allSatisfy { $0.lesezeichen != nil } }
                var ids: [String: Int] = [:]
                for n in namen { ids[n] = app.eintraege.first { $0.pfad == p(n).path }?.id }
                guard ids.count == namen.count else { return "Karten fehlen: \(ids.count) von \(namen.count)" }
                @MainActor func karte(_ n: String) -> Eintrag? { app.eintraege.first { $0.id == ids[n] } }
                @MainActor func liegt(_ n: String, _ pfad: String, _ zustand: String) -> Bool {
                    karte(n).map { $0.zustand == zustand && $0.pfad.hasSuffix("/\(ordner.lastPathComponent)/\(pfad)") } ?? false
                }
                // Leinwand verlassen und neu laden – nur dabei werden die Verknüpfungen geprüft.
                @MainActor func lade(_ fertig: () -> Bool) async {
                    app.wechsleBoard(vorher)
                    await warte { karte("bleibt.txt") == nil }
                    app.wechsleBoard(test)
                    await warte(fertig)
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }

                if let e = karte("relink.txt") { app.neuVerknuepfe(e, mit: p("relink neu.txt")) }   // „Neu verknüpfen …“
                await warte { karte("relink.txt")?.lesezeichen != nil }
                try? fm.removeItem(at: p("relink neu.txt"))
                schreib("gespeichert.txt")
                // Altbestand: Lesezeichen einer anderen Datei (früher blieb es beim Neu-Verknüpfen stehen), eigene Datei weg.
                if let id = ids["altbestand.txt"], let lz = Lesezeichen.erzeuge(p("fremd.txt")) {
                    await app.ablage?.setzeLesezeichen(id, lz)
                    try? fm.removeItem(at: p("altbestand.txt"))
                }
                if let id = ids["defekt.txt"] { await app.ablage?.setzeZustand(id, "defekt") }   // schon vorher als fehlend markiert
                verschiebe("Übersicht.txt", "Übersicht neu.txt")
                verschiebe("beides.txt", "sub/beides neu.txt")
                verschiebe("defekt.txt", "defekt neu.txt")
                verschiebe("korb.txt", ".Trash/korb.txt")
                verschiebe("Ordner", "Ordner neu")
                await lade { liegt("Übersicht.txt", "Übersicht neu.txt", "ok") && liegt("relink.txt", "relink neu.txt", "defekt") }
                verschiebe("gespeichert.txt", "gespeichert neu.txt")
                await lade { liegt("gespeichert.txt", "gespeichert neu.txt", "ok") }

                var f: [String] = []
                for (n, pfad, zustand) in [("Übersicht.txt", "Übersicht neu.txt", "ok"), ("beides.txt", "sub/beides neu.txt", "ok"),
                                           ("defekt.txt", "defekt neu.txt", "ok"), ("Ordner", "Ordner neu", "ok"),
                                           ("gespeichert.txt", "gespeichert neu.txt", "ok"), ("korb.txt", "korb.txt", "defekt"),
                                           ("relink.txt", "relink neu.txt", "defekt"), ("altbestand.txt", "altbestand.txt", "defekt"),
                                           ("bleibt.txt", "bleibt.txt", "ok"),
                                           ("verweis/perlink.txt", "verweis/perlink.txt", "ok")] where !liegt(n, pfad, zustand) {
                    let e = karte(n)
                    f.append("\(n): \(e?.zustand ?? "weg") \(e?.pfad.components(separatedBy: ordner.lastPathComponent).last ?? "")")
                }
                // Die Bedingung, nach der beim Laden neu geschrieben wird. (Die Bytes zu vergleichen zeigt nichts: Für eine
                // unveränderte Datei sind sie jedes Mal gleich.)
                for n in ["bleibt.txt", "verweis/perlink.txt"]
                where karte(n).flatMap({ e in e.lesezeichen.map { Lesezeichen.istAktuell($0, fuer: e.pfad) } }) != true {
                    f.append("\(n): Lesezeichen gälte bei jedem Laden als veraltet")
                }

                app.wechsleBoard(vorher)
                app.loescheLeinwand(test)
                await warte { !app.boards.contains { $0.id == test } }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }
}
#endif
