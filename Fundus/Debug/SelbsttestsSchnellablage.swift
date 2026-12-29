#if DEBUG
import Foundation

/// Selbsttests: Schnellablage. Nur das Lesen der Skript-Ausgabe und das Ablegen – nie ein Skript gegen Mail oder einen Browser.
extension Selbsttests {

    static func gruppeSchnellablage() {
        registriere("Schnellablage: liest Mails und Webseiten richtig, legt Mails mit Betreff ab") {
            let app = kontext.app
            var fehler: [String] = []
            if Schnellablage.mailAdresse("<a b+c@x.invalid>") != "message:%3Ca%20b+c@x.invalid%3E" { fehler.append("Mail-Adresse falsch") }
            if Schnellablage.mailAdresse("  ") != nil { fehler.append("leere Kennung angenommen") }
            let mails = Schnellablage.funde("1@x.invalid\nErste\n2@x.invalid\n\n", aus: .mail)
            if mails.map(\.titel) != ["Erste", "E-Mail"] || mails.first?.adresse != "message:%3C1@x.invalid%3E" { fehler.append("zwei Mails falsch gelesen: \(mails)") }
            if !Schnellablage.funde("\n", aus: .mail).isEmpty { fehler.append("leere Auswahl ergibt eine Karte") }
            let web = Schnellablage.funde("https://example.com/a\nBeispiel\n", aus: .safari)
            if web.count != 1 || web.first?.titel != "Beispiel" { fehler.append("Webseite falsch gelesen") }
            for intern in ["chrome://newtab/\nNeuer Tab\n", "file:///etc/hosts\nx\n", "missing value\nx\n"] {
                if !Schnellablage.funde(intern, aus: .chrome).isEmpty { fehler.append("angenommen: \(intern)") }
            }

            @MainActor func warte(_ fertig: () -> Bool) async {
                var n = 0
                while !fertig(), n < 100 { try? await Task.sleep(nanoseconds: 100_000_000); n += 1 }
            }
            let vorher = app.aktivBoard
            app.neueLeinwand()
            await warte { app.aktivBoard != vorher && app.boards.contains { $0.id == app.aktivBoard } }
            let test = app.aktivBoard
            try? await Task.sleep(nanoseconds: 700_000_000)
            _ = app.legeSchnellAb(mails)
            await warte { app.eintraege.count == 2 }
            _ = app.legeSchnellAb([mails[0]])
            await warte { app.eintraege.count == 3 }
            if app.eintraege.map(\.name).sorted() != ["E-Mail", "Erste", "Erste"] { fehler.append("abgelegt: \(app.eintraege.map(\.name))") }
            if Set(app.eintraege.map { "\($0.x)/\($0.y)" }).count != 3 { fehler.append("Karten liegen genau aufeinander") }
            app.exportMeldung = nil
            app.wechsleBoard(vorher)
            app.loescheLeinwand(test)
            await warte { !app.boards.contains { $0.id == test } }
            return fehler.isEmpty ? nil : fehler.joined(separator: " · ")
        }
    }
}
#endif
