#if DEBUG
import AppKit

/// Selbsttests: Mails aus Apple Mail als Verknüpfung. Die Ablage ist wie beim Ziehen aufgebaut, mit erfundenen Message-IDs.
extension Selbsttests {

    static func gruppeMail() {
        registriere("Mail: Ziehen aus Apple Mail ergibt je Mail eine Karte mit Betreff und unveränderter Adresse") {
            let app = kontext.app
            let pb = NSPasteboard.withUniqueName()
            defer { pb.releaseGlobally() }
            func element(_ adresse: String, _ name: String?) -> NSPasteboardItem {
                let e = NSPasteboardItem()
                e.setString(adresse, forType: .URL)
                if let name { e.setString(name, forType: NSPasteboard.PasteboardType("public.url-name")) }
                return e
            }
            let a = "message:%3Cselbsttest-a%40example.invalid%3E", b = "message:%3Cselbsttest-b%40example.invalid%3E"
            pb.clearContents()
            pb.writeObjects([element(a, "Angebot Druck"), element(b, nil), element("https://example.invalid", "Web")])
            let mails = AppModell.mails(aus: pb)
            guard mails.map(\.adresse) == [a, b], mails.map(\.titel) == ["Angebot Druck", "E-Mail"] else { return "gelesen: \(mails)" }
            guard AppModell.normalisiereAdresse(a) == a, AppModell.normalisiereAdresse("example.invalid") == "https://example.invalid"
            else { return "Adresse verändert: \(AppModell.normalisiereAdresse(a))" }

            @MainActor func warte(_ fertig: () -> Bool) async {
                var n = 0
                while !fertig(), n < 100 { try? await Task.sleep(nanoseconds: 100_000_000); n += 1 }
            }
            let vorher = app.aktivBoard
            app.neueLeinwand()
            await warte { app.aktivBoard != vorher && app.eintraege.isEmpty }
            let test = app.aktivBoard
            var fehler: String?
            if !app.legeMailsAb(pb, an: .zero) { fehler = "keine Mail erkannt" }
            await warte { app.eintraege.count == 2 }
            let karten = app.eintraege.sorted { $0.pfad < $1.pfad }
            if karten.map(\.pfad) != [a, b] || karten.map(\.name) != ["Angebot Druck", "E-Mail"]
                || !karten.allSatisfy({ $0.istMail && $0.webHost == "E-Mail" && $0.webURL != nil }) {
                fehler = "Karten: \(karten.map { "\($0.name) \($0.pfad)" })"
            }
            app.wechsleBoard(vorher)
            app.loescheLeinwand(test)
            await warte { !app.boards.contains { $0.id == test } }
            return fehler
        }
    }
}
#endif
