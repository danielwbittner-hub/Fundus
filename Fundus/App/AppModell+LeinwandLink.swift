import AppKit

/// Link auf eine Leinwand oder einen Bereich, z. B. für Things: `fundus://leinwand/<Kennung>`, `fundus://bereich/<Kennung>`. Die Kennung steht
/// in der Bibliothek – der Link übersteht Umbenennen und Umziehen der Bibliothek. Er navigiert nur, er ändert nichts.
enum LeinwandLink {
    enum Art: String { case leinwand, bereich }

    /// „fundus“; die Testversion nutzt „fundus-dev“ (Werkzeuge/dev-build.sh), damit sie der echten App keine Links wegnimmt.
    static let schema = ((Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])?
        .first?["CFBundleURLSchemes"] as? [String])?.first ?? "fundus"

    static func adresse(_ kennung: String, _ art: Art = .leinwand) -> String { "\(schema)://\(art.rawValue)/\(kennung)" }

    /// nil bei allem, was nicht genau so aussieht.
    static func lies(_ url: URL) -> (art: Art, kennung: String)? {
        guard url.scheme?.lowercased() == schema, let art = url.host.flatMap({ Art(rawValue: $0.lowercased()) }),
              url.pathComponents.count == 2, let uuid = UUID(uuidString: url.lastPathComponent) else { return nil }
        return (art, uuid.uuidString.lowercased())
    }
}

extension AppModell {
    func kopiereLeinwandLink(_ id: Int) {
        guard let ablage else { return }
        Task { legeLinkInZwischenablage(await ablage.leinwandKennung(id), .leinwand, "Link zur Leinwand kopiert.") }
    }

    func kopiereBereichLink(_ id: Int) {
        guard let ablage else { return }
        Task { legeLinkInZwischenablage(await ablage.bereichKennung(id), .bereich, "Link zum Bereich kopiert.") }
    }

    private func legeLinkInZwischenablage(_ kennung: String?, _ art: LeinwandLink.Art, _ meldung: String) {
        guard let kennung else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(LeinwandLink.adresse(kennung, art), forType: .string)
        exportMeldung = meldung
    }

    /// Ab hier derselbe Weg wie beim Spotlight-Treffer: wartet beim Kaltstart auf die Bibliothek, wechselt nicht während einer Präsentation.
    func oeffneLeinwandLink(_ url: URL) async {
        guard let link = LeinwandLink.lies(url) else { return }
        let dienst = SpotlightDienst.aktuell
        guard await dienst.stelleBereit(), let sammlung = dienst.sammlung, let ablage else { return }
        let ziel: SpotlightZiel?
        switch link.art {
        case .leinwand: ziel = await ablage.leinwand(mitKennung: link.kennung).map { .leinwand(sammlung: sammlung.kennung, board: $0) }
        case .bereich:  ziel = await ablage.bereich(mitKennung: link.kennung).map { .bereich(sammlung: sammlung.kennung, board: $0.board, id: $0.id) }
        }
        if let ziel {
            dienst.oeffneTreffer(ziel)
        } else {
            holeNachVorn()
            exportMeldung = "\(link.art == .leinwand ? "Diese Leinwand" : "Diesen Bereich") gibt es in der geöffneten Bibliothek nicht."
        }
    }
}
