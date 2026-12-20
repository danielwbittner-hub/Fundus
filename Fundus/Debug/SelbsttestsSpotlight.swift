#if DEBUG
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@preconcurrency import CoreSpotlight

/// Selbsttests von Paket 6 (Spotlight und App Intents), Teil 1: reine Logik, Zusammenstellung der Suchobjekte, Bibliothekszeilen,
/// Metadaten der App Intents. Nichts davon schreibt in den System-Index – darum läuft es auch gegen die Kopie der echten
/// Bibliothek (`--bibliothek-kopie`; dort nur lesend). Teil 2 (Dienst, echtes Spotlight, Intents): SelbsttestsSpotlightDienst.swift.
extension Selbsttests {

    /// Läuft die Werkbank gegen die frische Demo-Bibliothek (nicht gegen eine Kopie der echten)? Nur dann dürfen Tests in den
    /// Spotlight-Index der Dev-App schreiben.
    static var spotlightIstDemo: Bool { DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil }

    /// Alle Attribute eines Attributsatzes mit ihren Schlüsseln (nur für diesen Test; nil, wenn das System den Zugriff nicht bietet).
    static func spotlightAttribute(_ a: CSSearchableItemAttributeSet) -> [String: Any]? {
        let wahl = NSSelectorFromString("attributeDictionary")
        guard a.responds(to: wahl), let d = a.perform(wahl)?.takeUnretainedValue() as? [String: Any] else { return nil }
        return d
    }

    /// Schreibt ein PNG mit Rauschen (eine Vorschau wie die von QuickLook, nur synthetisch).
    static func spotlightPNG(_ url: URL, breite: Int = 1024, hoehe: Int = 1280) -> Bool {
        guard let farbraum = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: 0, space: farbraum,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 24, y: 24, width: breite - 48, height: hoehe - 48))   // transparenter Rand wie bei QuickLook
        for i in 0..<400 {
            ctx.setFillColor(CGColor(red: Double(i % 7) / 7, green: Double(i % 11) / 11, blue: Double(i % 13) / 13, alpha: 1))
            ctx.fill(CGRect(x: 60 + (i * 37) % (breite - 200), y: 60 + (i * 53) % (hoehe - 200), width: 40, height: 14))
        }
        guard let bild = ctx.makeImage(),
              let ziel = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(ziel, bild, nil)
        return CGImageDestinationFinalize(ziel)
    }

    static func gruppeSpotlight() {

        registriere("Spotlight/Kennungen: Sammlungskennung ist stabil und verschieden (Schrägstrich, ., .., NFC/NFD, /tmp = /private/tmp)") {
            let a = SpotlightLogik.sammlung(pfad: "/Users/x/Nextcloud/Fundus Bib")
            var f: [String] = []
            if !(a.count == 12 && a.allSatisfy { $0.isHexDigit }) { f.append("nicht 12 Hex: \(a)") }
            if a != SpotlightLogik.sammlung(pfad: "/Users/x/Nextcloud/Fundus Bib/") { f.append("Schrägstrich am Ende") }
            if a != SpotlightLogik.sammlung(pfad: "/Users/x/Nextcloud/./Fundus Bib") { f.append("Punkt-Segment") }
            if a != SpotlightLogik.sammlung(pfad: "/Users/x/Nextcloud/Andere/../Fundus Bib") { f.append("Doppelpunkt-Segment") }
            if SpotlightLogik.sammlung(pfad: "/Users/x/Café") != SpotlightLogik.sammlung(pfad: "/Users/x/Cafe\u{301}") { f.append("NFC/NFD") }
            if a == SpotlightLogik.sammlung(pfad: "/Users/x/Nextcloud/Fundus Bib 2") { f.append("verschiedene Pfade gleich") }
            if SpotlightLogik.sammlung(pfad: "/tmp") != SpotlightLogik.sammlung(pfad: "/private/tmp") { f.append("/tmp ≠ /private/tmp (Symlink)") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Kennungen: Rundlauf Karte und Leinwand, kaputte Kennungen abgelehnt, Domain ohne Punkt im Teil, eigene Wurzel") {
            let a = SpotlightLogik.sammlung(pfad: "/Users/x/Bib")
            let k = SpotlightZeile(art: .karte, id: 42, boardID: 3, boardName: "Entwürfe", titel: "Plakat", tags: "#druck, a4", kommentar: "", vorschau: nil)
            let l = SpotlightZeile(art: .leinwand, id: 3, boardID: 3, boardName: "Entwürfe", titel: "Entwürfe", tags: "", kommentar: "", vorschau: nil)
            var f: [String] = []
            if SpotlightLogik.ziel(aus: SpotlightLogik.kennung(k, sammlung: a)) != .karte(sammlung: a, board: 3, id: 42) { f.append("Karte") }
            if SpotlightLogik.ziel(aus: SpotlightLogik.kennung(l, sammlung: a)) != .leinwand(sammlung: a, board: 3) { f.append("Leinwand") }
            for kaputt in ["", "x", "\(a):k:3", "\(a):k:x:1", "\(a):k:0:1", "\(a):k:1:0", "\(a):q:1:1", "zzzzzzzzzzzz:k:1:1", "\(a):k:1:1:9", "\(a):l:", "\(a):l:0", a]
            where SpotlightLogik.ziel(aus: kaputt) != nil { f.append("angenommen: \(kaputt)") }
            if SpotlightLogik.domain(k, sammlung: a) != "fundus.\(a).b3" { f.append("Domain \(SpotlightLogik.domain(k, sammlung: a))") }
            if SpotlightLogik.domain(sammlung: a) != "fundus.\(a)" { f.append("Sammlungsdomain") }
            if SpotlightLogik.domain(k, sammlung: a, wurzel: "probe") != "probe.\(a).b3" { f.append("eigene Wurzel") }
            if a.contains(".") { f.append("Punkt in der Kennung (Domain-Teile dürfen keinen haben)") }
            if SpotlightLogik.wurzel != "fundus" { f.append("Wurzel verändert") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Beschreibung: Leinwand · #Tags · Kommentar-Anfang höchstens 160 Zeichen; leerer Name bekommt einen Ersatz") {
            let k = SpotlightZeile(art: .karte, id: 42, boardID: 3, boardName: "Entwürfe", titel: "Plakat", tags: "#druck, a4", kommentar: "", vorschau: nil)
            var f: [String] = []
            if SpotlightLogik.beschreibung(k) != "Leinwand „Entwürfe“ · #druck #a4" { f.append("Beschreibung: \(SpotlightLogik.beschreibung(k))") }
            var kurz = k; kurz.kommentar = "  Hallo Welt \n "
            if SpotlightLogik.beschreibung(kurz) != "Leinwand „Entwürfe“ · #druck #a4 · Hallo Welt" { f.append("Kommentar nicht getrimmt: \(SpotlightLogik.beschreibung(kurz))") }
            for n in [159, 160, 161, 500] {
                var z = k; z.kommentar = String(repeating: "x", count: n) + "GEHEIMREST"
                let b = SpotlightLogik.beschreibung(z)
                let xs = b.reversed().drop(while: { $0 != "x" }).prefix(while: { $0 == "x" }).count
                if xs != min(n, 160) { f.append("\(n) Zeichen → \(xs) im Treffer (erwartet \(min(n, 160)))") }
                if n >= 160 && b.contains("GEHEIMREST") { f.append("Rest nach 160 Zeichen im Treffer (\(n))") }
            }
            let l = SpotlightZeile(art: .leinwand, id: 3, boardID: 3, boardName: "Entwürfe", titel: "Entwürfe", tags: "", kommentar: "", vorschau: nil)
            if !SpotlightLogik.beschreibung(l).isEmpty { f.append("Leinwand mit Beschreibung") }
            var leer = k; leer.titel = "  "
            if SpotlightLogik.anzeigetitel(leer) != "Ohne Titel" { f.append("Ersatz für leere Karte") }
            if SpotlightLogik.anzeigetitel(l) != "Entwürfe" { f.append("Titel der Leinwand") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Abgleich: Erstlauf, geändert, neu, entfernt, kein Rauschen; Fingerabdruck stabil, Vorschau und Leinwand zählen mit") {
            let a = SpotlightLogik.sammlung(pfad: "/Users/x/Bib")
            let k = SpotlightZeile(art: .karte, id: 42, boardID: 3, boardName: "Entwürfe", titel: "Plakat", tags: "#druck, a4", kommentar: "", vorschau: nil)
            let l = SpotlightZeile(art: .leinwand, id: 3, boardID: 3, boardName: "Entwürfe", titel: "Entwürfe", tags: "", kommentar: "", vorschau: nil)
            var f: [String] = []
            var k2 = k; k2.id = 43
            var k3 = k; k3.id = 44
            let erst = SpotlightLogik.abgleich(alt: [:], neu: [k, k2, l], sammlung: a)
            if !(erst.zuIndexieren.count == 3 && erst.zuEntfernen.isEmpty && erst.stand.count == 3) { f.append("Erstlauf") }
            var k2neu = k2; k2neu.tags = "neu"
            let zweit = SpotlightLogik.abgleich(alt: erst.stand, neu: [k, k2neu, k3], sammlung: a)   // l entfällt, k2 geändert, k3 neu
            if zweit.zuIndexieren.map(\.id).sorted() != [43, 44] { f.append("Zweitlauf indexieren: \(zweit.zuIndexieren.map(\.id))") }
            if zweit.zuEntfernen != [SpotlightLogik.kennung(l, sammlung: a)] { f.append("Zweitlauf entfernen") }
            if !SpotlightLogik.abgleich(alt: zweit.stand, neu: [k, k2neu, k3], sammlung: a).zuIndexieren.isEmpty { f.append("Dritter Lauf nicht leer") }
            if SpotlightLogik.fingerabdruck(k) != SpotlightLogik.fingerabdruck(k) { f.append("Fingerabdruck nicht stabil") }
            var kv = k; kv.vorschau = "42.png"
            if SpotlightLogik.fingerabdruck(k) == SpotlightLogik.fingerabdruck(kv) { f.append("neue Vorschau ändert den Fingerabdruck nicht") }
            var kb = k; kb.boardName = "Anders"
            if SpotlightLogik.fingerabdruck(k) == SpotlightLogik.fingerabdruck(kb) { f.append("Leinwandname ändert den Fingerabdruck nicht") }
            var km = k; km.boardID = 4        // Karte auf eine andere Leinwand: neue Kennung, die alte verschwindet
            let umzug = SpotlightLogik.abgleich(alt: SpotlightLogik.abgleich(alt: [:], neu: [k], sammlung: a).stand, neu: [km], sammlung: a)
            if umzug.zuEntfernen != [SpotlightLogik.kennung(k, sammlung: a)] || umzug.zuIndexieren.count != 1 { f.append("Umzug auf andere Leinwand") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Vollaufbau: nie gemacht, älter als 7 Tage, vor der Zurücksetzung des Index – sonst nicht") {
            let jetzt = Date(timeIntervalSince1970: 1_800_000_000)
            func tage(_ t: Double) -> Date { jetzt.addingTimeInterval(-t * 86_400) }
            var f: [String] = []
            if !SpotlightLogik.brauchtVollaufbau(letzterAufbau: nil, zuruecksetzung: nil, jetzt: jetzt) { f.append("nie gemacht") }
            if !SpotlightLogik.brauchtVollaufbau(letzterAufbau: tage(8), zuruecksetzung: nil, jetzt: jetzt) { f.append("8 Tage") }
            if SpotlightLogik.brauchtVollaufbau(letzterAufbau: tage(6), zuruecksetzung: nil, jetzt: jetzt) { f.append("6 Tage fälschlich") }
            if !SpotlightLogik.brauchtVollaufbau(letzterAufbau: tage(2), zuruecksetzung: tage(1), jetzt: jetzt) { f.append("Zurücksetzung danach") }
            if SpotlightLogik.brauchtVollaufbau(letzterAufbau: tage(1), zuruecksetzung: tage(2), jetzt: jetzt) { f.append("Zurücksetzung davor fälschlich") }
            if SpotlightLogik.haltbarkeit < SpotlightLogik.aufbauAlter * 4 { f.append("Haltbarkeit zu kurz gegenüber dem Auffrischen") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Kurzbefehl-Dateien: flüchtige Orte (Temp, Container, Cache) werden erkannt, feste nicht") {
            var f: [String] = []
            if !SpotlightLogik.istFluechtig(URL(fileURLWithPath: NSTemporaryDirectory() + "x.pdf")) { f.append("Temp") }
            if !SpotlightLogik.istFluechtig(URL(fileURLWithPath: "/Users/x/Library/Containers/com.apple.shortcuts/Data/tmp/a.pdf")) { f.append("Container") }
            if !SpotlightLogik.istFluechtig(URL(fileURLWithPath: "/Users/x/Library/Caches/a.pdf")) { f.append("Caches") }
            if !SpotlightLogik.istFluechtig(URL(fileURLWithPath: "/tmp/a.pdf")) { f.append("/tmp") }
            if SpotlightLogik.istFluechtig(URL(fileURLWithPath: "/Users/x/Nextcloud/a.pdf")) { f.append("Nextcloud fälschlich flüchtig") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Bibliothek: Zeilen vollständig, eindeutig, Vorschau nur als Dateiname (lesend, auch gegen die Kopie der echten Bibliothek)") {
            let db = kontext.db
            let boards = db.lies("SELECT COUNT(*) FROM board") { $0.ganz(0) }.first ?? -1
            let karten = db.lies("SELECT COUNT(*) FROM eintrag") { $0.ganz(0) }.first ?? -1
            let z = Ablage.spotlightZeilen(in: db)
            let s = SpotlightLogik.sammlung(pfad: "/Selbsttest")
            var f: [String] = []
            if z.count != boards + karten { f.append("\(z.count) Zeilen statt \(boards) Leinwände + \(karten) Karten") }
            if z.filter({ $0.art == .leinwand }).count != boards { f.append("Zahl der Leinwand-Zeilen") }
            if Set(z.map { SpotlightLogik.kennung($0, sammlung: s) }).count != z.count { f.append("Kennungen nicht eindeutig") }
            if z.contains(where: { $0.vorschau?.contains("/") == true }) { f.append("Vorschau ist ein Pfad statt eines Dateinamens") }
            if z.contains(where: { $0.id <= 0 || $0.boardID <= 0 }) { f.append("ID unter 1") }
            // Jede Kennung muss sich wieder lesen lassen (der Treffer-Klick geht darüber).
            if z.contains(where: { SpotlightLogik.ziel(aus: SpotlightLogik.kennung($0, sammlung: s)) == nil }) { f.append("Kennung nicht lesbar") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Datenschutz: Zeilen enthalten weder Dateipfad noch Volltext, aber Titel, Tags und Kommentar (synthetische Bibliothek mit Markern)") {
            await basisTestordner("spotlight-zeilen") { ordner in
                guard let a = try? Ablage(dbURL: ordner.appendingPathComponent("Fundus.db"), journal: nil) else { return "Testbibliothek nicht anlegbar" }
                let pfadMarker = "PFADMARKER-GEHEIM", textMarker = "VOLLTEXTMARKER-GEHEIM"
                guard let e = await a.fuegeWeblink(adresse: "https://example.invalid/\(pfadMarker)", titel: "Titel Eins", kommentar: "Kommentar Eins",
                                                   board: 1, x: 0, y: 0) else { return "Karte nicht anlegbar" }
                await a.setzeTags(e.id, "tag-a tag-b")
                await a.setzeInhalt(e.id, name: "Titel Eins", inhalt: "Der Text der Datei mit \(textMarker) darin")
                await a.setzeVorschau(e.id, "7.png")
                let zeilen = await a.spotlightZeilen()
                await a.schliesse()
                var f: [String] = []
                let alles = zeilen.map { [$0.boardName, $0.titel, $0.tags, $0.kommentar, $0.vorschau ?? "", SpotlightLogik.beschreibung($0)].joined(separator: "|") }.joined(separator: "\n")
                if alles.contains(pfadMarker) || alles.contains("example.invalid") { f.append("Dateipfad/Adresse in den Zeilen") }
                if alles.contains(textMarker) { f.append("Volltext in den Zeilen") }
                guard let k = zeilen.first(where: { $0.art == .karte }) else { return "keine Kartenzeile" }
                if k.titel != "Titel Eins" || k.kommentar != "Kommentar Eins" || k.vorschau != "7.png" { f.append("Titel/Kommentar/Vorschau fehlen: \(k)") }
                if Eintrag.zerlegeTags(k.tags) != ["tag-a", "tag-b"] { f.append("Tags: \(k.tags)") }
                if zeilen.filter({ $0.art == .leinwand }).count != 1 { f.append("Leinwand-Zeile") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/Index-Zusammenstellung: nur Titel, Schlagworte, Kurzbeschreibung – nie Volltext, Pfad, contentURL, Vorschau ohne Unterschalter") {
            let s = SpotlightLogik.sammlung(pfad: "/Users/x/Bib")
            let rest = "GEHEIMER-KOMMENTAR-REST"
            var z = SpotlightZeile(art: .karte, id: 42, boardID: 3, boardName: "Entwürfe", titel: "Plakat Herbst", tags: "#druck, a4 Druck",
                                   kommentar: String(repeating: "k", count: 160) + rest, vorschau: "42.png")
            let item = SpotlightIndex.suchobjekt(z, sammlung: s, vorschauOrdner: nil)
            let a = item.attributeSet
            var f: [String] = []
            if item.uniqueIdentifier != "\(s):k:3:42" { f.append("uniqueIdentifier \(item.uniqueIdentifier)") }
            if item.domainIdentifier != "fundus.\(s).b3" { f.append("domainIdentifier \(item.domainIdentifier ?? "nil")") }
            if a.title != "Plakat Herbst" || a.displayName != "Plakat Herbst" { f.append("Titel") }
            if a.keywords != ["druck", "a4"] { f.append("Schlagworte \(a.keywords ?? [])") }
            let beschr = a.contentDescription ?? ""
            if !beschr.hasPrefix("Leinwand „Entwürfe“ · #druck #a4 · kkk") { f.append("Beschreibung \(beschr.prefix(60))") }
            if beschr.contains(rest) { f.append("Kommentar-Rest hinter 160 Zeichen im Index") }
            if a.kind != "FUNDUS-Karte" { f.append("Art \(a.kind ?? "nil")") }
            if a.textContent != nil { f.append("textContent (Volltext) gesetzt") }
            if a.contentURL != nil { f.append("contentURL gesetzt") }
            if a.thumbnailURL != nil { f.append("thumbnailURL gesetzt") }
            if a.path != nil { f.append("path gesetzt") }
            if a.thumbnailData != nil { f.append("Vorschaubild ohne Unterschalter") }
            let tage = (item.expirationDate?.timeIntervalSinceNow ?? 0) / 86_400
            if !(tage > 89 && tage < 91) { f.append("Ablaufdatum in \(String(format: "%.1f", tage)) Tagen (erwartet ≈ 90)") }
            // Gegenprobe über ALLE Attribute (soweit das System sie herausgibt): nichts, was wir nicht ausdrücklich gesetzt haben.
            if let alle = spotlightAttribute(a) {
                // Die drei „_kMDItem…“ ergänzt das `CSSearchableItem` selbst aus Domain, Ablaufdatum und Kennung (nie aus Inhalt).
                let erlaubt: Set<String> = ["kMDItemContentType", "kMDItemTitle", "kMDItemDisplayName", "kMDItemDescription", "kMDItemKeywords", "kMDItemKind",
                                            "_kMDItemDomainIdentifier", "_kMDItemExpirationDate", "_kMDItemExternalID"]
                let fremd = Set(alle.keys).subtracting(erlaubt)
                if !fremd.isEmpty { f.append("unerwartete Attribute: \(fremd.sorted().joined(separator: ", "))") }
                if "\(alle)".contains("/Users/") { f.append("Pfadähnliches in den Attributen") }
            } else { f.append("attributeDictionary nicht lesbar (Zusatzprüfung entfällt)") }
            // Leinwand-Zeile: kein Kommentar, keine Schlagworte
            z.art = .leinwand; z.id = 3; z.titel = "Entwürfe"; z.tags = ""; z.kommentar = ""; z.vorschau = nil
            let lein = SpotlightIndex.suchobjekt(z, sammlung: s, vorschauOrdner: nil)
            if lein.uniqueIdentifier != "\(s):l:3" || lein.attributeSet.kind != "FUNDUS-Leinwand" || lein.attributeSet.keywords != nil || lein.attributeSet.contentDescription != nil {
                f.append("Leinwand-Objekt")
            }
            // Eigene Wurzel (Selbsttests) wirkt auf die Domain, nicht auf die Kennung
            if SpotlightIndex.suchobjekt(z, sammlung: s, wurzel: "probe", vorschauOrdner: nil).domainIdentifier != "probe.\(s).b3" { f.append("eigene Wurzel") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Spotlight/Vorschaubild: nur mit Ordner, höchstens 256 px, JPEG; Pfadtricks und fehlende Dateien liefern nichts") {
            await basisTestordner("spotlight-vorschau") { ordner in
                guard spotlightPNG(ordner.appendingPathComponent("p1.png")) else { return "Test-PNG nicht schreibbar" }
                try? FileManager.default.createDirectory(at: ordner.appendingPathComponent("unter"), withIntermediateDirectories: true)
                let s = SpotlightLogik.sammlung(pfad: "/Users/x/Bib")
                func objekt(_ name: String?, ordner: URL?) -> CSSearchableItemAttributeSet {
                    let z = SpotlightZeile(art: .karte, id: 1, boardID: 1, boardName: "L", titel: "T", tags: "", kommentar: "", vorschau: name)
                    return SpotlightIndex.suchobjekt(z, sammlung: s, vorschauOrdner: ordner).attributeSet
                }
                var f: [String] = []
                if objekt("p1.png", ordner: nil).thumbnailData != nil { f.append("Bild ohne Ordner (Unterschalter aus)") }
                if objekt(nil, ordner: ordner).thumbnailData != nil { f.append("Bild ohne Vorschau-Namen") }
                if objekt("fehlt.png", ordner: ordner).thumbnailData != nil { f.append("Bild aus fehlender Datei") }
                if objekt("../p1.png", ordner: ordner.appendingPathComponent("unter")).thumbnailData != nil { f.append("Pfadtrick „..“") }
                if let d = objekt("p1.png", ordner: ordner).thumbnailData {
                    if d.count > 80_000 { f.append("Bild zu groß: \(d.count) Byte") }
                    if !(d.count > 4 && d[0] == 0xFF && d[1] == 0xD8) { f.append("kein JPEG") }
                    if let q = CGImageSourceCreateWithData(d as CFData, nil), let b = CGImageSourceCreateImageAtIndex(q, 0, nil) {
                        if max(b.width, b.height) > 256 || min(b.width, b.height) < 100 { f.append("Größe \(b.width)×\(b.height)") }
                    } else { f.append("Bild nicht lesbar") }
                } else { f.append("kein Bild trotz Ordner und Datei") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Spotlight/App Intents: Metadaten im App-Paket – 5 Aktionen (nur die zwei Öffnen-Aktionen mit Vordergrund), 2 Entitäten, 2 Abfragen, 3 Kurzbefehle mit deutschen Phrasen") {
            guard let ordner = Bundle.main.url(forResource: "Metadata", withExtension: "appintents"),
                  let daten = try? Data(contentsOf: ordner.appendingPathComponent("extract.actionsdata")),
                  let json = (try? JSONSerialization.jsonObject(with: daten)) as? [String: Any]
            else { return "Metadata.appintents fehlt im App-Paket (Metadaten-Schritt des Builds nicht gelaufen)" }
            var f: [String] = []
            let aktionen = json["actions"] as? [String: [String: Any]] ?? [:]
            let soll: Set<String> = ["DateiHinzufuegenIntent", "LinkHinzufuegenIntent", "KartenSucheIntent", "LeinwandOeffnenIntent", "KarteOeffnenIntent"]
            if Set(aktionen.keys) != soll { f.append("Aktionen: \(aktionen.keys.sorted())") }
            let oeffnen: Set<String> = ["LeinwandOeffnenIntent", "KarteOeffnenIntent"]
            for (name, a) in aktionen where (a["openAppWhenRun"] as? Bool ?? false) != oeffnen.contains(name) {
                f.append("\(name): openAppWhenRun=\(a["openAppWhenRun"] ?? "nil")")
            }
            if Set((json["entities"] as? [String: Any] ?? [:]).keys) != ["KarteEntity", "LeinwandEntity"] { f.append("Entitäten") }
            if Set((json["queries"] as? [String: Any] ?? [:]).keys) != ["KarteQuery", "LeinwandQuery"] { f.append("Abfragen") }
            let kurz = json["autoShortcuts"] as? [[String: Any]] ?? []
            if Set(kurz.compactMap { $0["actionIdentifier"] as? String }) != ["DateiHinzufuegenIntent", "KartenSucheIntent", "LeinwandOeffnenIntent"] || kurz.count != 3 {
                f.append("Kurzbefehle: \(kurz.compactMap { $0["actionIdentifier"] as? String })")
            }
            for k in kurz {
                let phrasen = (k["phraseTemplates"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }
                if phrasen.count != 2 || phrasen.contains(where: { !$0.contains("${applicationName}") }) { f.append("Phrasen: \(phrasen)") }
            }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
