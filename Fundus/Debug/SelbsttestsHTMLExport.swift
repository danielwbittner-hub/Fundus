#if DEBUG
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Selbsttests des HTML-Exports (Paket P5). Reine Datenaufbereitung ohne Oberfläche; geschrieben wird nur in Testordner unter der
/// Bibliothek (`basisTestordner`), die Bibliothek selbst bleibt unberührt. Der Test mit der Demo-Leinwand läuft nur in der Demo.
extension Selbsttests {

    static func gruppeHTMLExport() {

        registriere("HTML-Export/Einbetten: skriptSicher entschärft </script>, <!--, & und U+2028/2029; JSON bleibt gleich") {
            let wert = "</script><!-- <script> & a\u{2028}b\u{2029}c"
            let roh = (try? JSONSerialization.data(withJSONObject: ["k": wert])) ?? Data()
            let sicher = HTMLExport.skriptSicher(roh)
            let s = String(decoding: sicher, as: UTF8.self)
            for z in ["<", ">", "&", "\u{2028}", "\u{2029}"] where s.contains(z) { return "ungeschütztes Zeichen \(z.unicodeScalars.first!.value) in: \(s)" }
            guard let zurueck = (try? JSONSerialization.jsonObject(with: sicher)) as? [String: String], zurueck["k"] == wert else { return "JSON nach dem Schützen nicht identisch" }
            return nil
        }

        registriere("HTML-Export/Einbetten: Platzhalter muss genau einmal vorkommen") {
            let p = HTMLExport.platzhalter, json = Data("{}".utf8)
            guard let d = try? HTMLExport.einbetten(json, in: "a\(p)b"), String(decoding: d, as: UTF8.self) == "a{}b" else { return "Einsetzen fehlgeschlagen" }
            if (try? HTMLExport.einbetten(json, in: "ohne")) != nil { return "ohne Platzhalter nicht abgelehnt" }
            if (try? HTMLExport.einbetten(json, in: "\(p)\(p)")) != nil { return "doppelter Platzhalter nicht abgelehnt" }
            return nil
        }

        registriere("HTML-Export/Vorlage: im App-Paket, Platzhalter genau einmal, Content-Security-Policy ohne Netz, keine externen Ressourcen") {
            guard let t = try? HTMLExport.template() else { return "viewer-template.html fehlt im App-Paket (Ressourcen)" }
            if t.components(separatedBy: HTMLExport.platzhalter).count != 2 { return "Platzhalter nicht genau einmal" }
            if !t.contains("default-src 'none'") { return "Content-Security-Policy mit default-src 'none' fehlt" }
            let ohneNamensraum = t.replacingOccurrences(of: "http://www.w3.org/2000/svg", with: "")      // SVG-Namensraum ist keine Ressource
            let extern = ["(src|href|action)\\s*=\\s*[\"']\\s*(https?:)?//", "url\\(\\s*[\"']?\\s*(https?:)?//", "@import", "<iframe", "<embed", "<object"]
            if let m = extern.first(where: { ohneNamensraum.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }) { return "externe Ressource in der Vorlage: \(m)" }
            return nil
        }

        registriere("HTML-Export/Datenschutz: Link-Adressen ohne Zugangsdaten (Pfad, Query und Fragment bleiben); Betrachter bietet HTML/SVG zum Speichern an") {
            @MainActor func jsonMit(_ adresse: String) -> String {
                let q = HTMLExport.Quelle(info: BoardInfo(id: 1, name: "T"), inhalt: htmlInhalt([htmlEintrag(1, adresse, art: .weblink)]), vorschauOrdner: nil)
                return String(decoding: (try? HTMLExport.json(HTMLExport.Auftrag(quellen: [q], aktiv: 1, titel: "T"), lesbar: false)) ?? Data(), as: UTF8.self)
            }
            var f: [String] = []
            let mit = jsonMit("https://benutzer:GEHEIMPW@example.com/pfad?token=abc#teil")
            if mit.contains("GEHEIMPW") || mit.contains("benutzer") { f.append("Zugangsdaten stehen im Export") }
            if !mit.contains("example.com/pfad?token=abc#teil") { f.append("Pfad/Query/Fragment der Adresse fehlen: \(mit.prefix(300))") }
            if jsonMit("https://nur-benutzer@example.com/seite").contains("nur-benutzer") { f.append("Benutzername allein bleibt stehen") }
            if !jsonMit("https://example.com/a%20b?x=1").contains("https://example.com/a%20b?x=1") { f.append("Adresse ohne Zugangsdaten wurde verändert") }
            if let t = try? HTMLExport.template(), !t.contains("setAttribute('download', '')") || !t.contains("aktivInhalt") { f.append("Betrachter: download-Attribut für HTML/SVG/XML fehlt") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("HTML-Export/Datenschutz: kein Pfad, kein Lesezeichen, Kommentar nur mit Option") {
            var e = htmlEintrag(1, "/Users/geheim/Kunde/Plan.pdf", kommentar: "KOMMENTAR-X")
            e.idmlQuelle = "/Users/geheim/Kunde/Quelle.idml"
            let q = HTMLExport.Quelle(info: BoardInfo(id: 1, name: "T"), inhalt: htmlInhalt([e]), vorschauOrdner: nil)
            func json(kommentare: Bool) -> String {
                var a = HTMLExport.Auftrag(quellen: [q], aktiv: 1, titel: "T")
                a.mitKommentaren = kommentare
                return String(decoding: (try? HTMLExport.json(a, lesbar: false)) ?? Data(), as: UTF8.self)
            }
            let standard = json(kommentare: false), mit = json(kommentare: true)
            if standard.isEmpty { return "json() lieferte nichts" }
            for s in [standard, mit] where s.contains("/Users/geheim") || s.contains("BOOKMARK-GEHEIM") || s.contains("Quelle.idml") || s.contains("\"pfad\"") || s.contains("\"lesezeichen\"") {
                return "Pfad, Lesezeichen oder IDML-Quelle im Export"
            }
            if standard.contains("KOMMENTAR-X") || standard.contains("\"kommentar\"") { return "Kommentar im Standardexport (muss aus sein)" }
            return mit.contains("KOMMENTAR-X") ? nil : "Kommentar fehlt trotz Option"
        }

        registriere("HTML-Export/Dateinamen: plattformsicher; auf der Platte steht derselbe NFC-Name wie im Link (Paket läuft auch auf Windows)") {
            let faelle = [("Entwurf?v=2&x.pdf", "Entwurf_v=2&x.pdf"), ("a<b>:c\"d|e*f.pdf", "a_b__c_d_e_f.pdf"), ("Plakat A3 – final #2 (100%).pdf", "Plakat A3 – final #2 (100%).pdf"),
                          ("Café Übersicht.pdf", "Café Übersicht.pdf"), ("Name. .", "Name"), ("...", "Datei"), ("a\u{01}b", "a_b")]
            for (rein, raus) in faelle where HTMLExport.plattformsicher(rein) != raus { return "\(rein) → \(HTMLExport.plattformsicher(rein)), erwartet \(raus)" }
            return await basisTestordner("html-nfc") { wurzel in
                // Foundation würde den Namen beim Kopieren zu NFD zerlegen; ein NFC-Link passte dann nicht zur Datei im ZIP (Windows/Linux).
                // Swift-Strings gelten NFC = NFD als gleich, darum werden die UTF-8-Bytes verglichen.
                let fm = FileManager.default
                let nfc = "Café-Menü.pdf".precomposedStringWithCanonicalMapping
                let quelle = wurzel.appendingPathComponent(nfc.decomposedStringWithCanonicalMapping)   // auf dem Mac möglich: zerlegt gespeichert
                guard (try? Data("x".utf8).write(to: quelle)) != nil else { return "Testdatei nicht anlegbar" }
                let ziel = wurzel.appendingPathComponent("p")
                guard let k = try? HTMLExport.kopiereDateien([htmlEintrag(4, quelle.path)], nach: ziel), let link = k.links[4] else { return "Kopie mit Umlaut-Namen fehlgeschlagen" }
                let roh = ((try? fm.contentsOfDirectory(atPath: ziel.appendingPathComponent(HTMLExport.dateiOrdner).path)) ?? []).map { Array($0.utf8) }
                if roh != [Array(nfc.utf8)] { return "Name auf der Platte nicht NFC: \(roh)" }
                return Array(link.utf8) == Array((HTMLExport.dateiOrdner + "/" + nfc).utf8) ? nil : "Link nicht NFC: \(link)"
            }
        }

        registriere("HTML-Export/Bibliotheksdateien: Datenbank, WAL, Sperre, Sicherung und Konfliktkopien werden nie kopiert, gewöhnliche Fundus-Dateien schon") {
            let nie = ["Fundus.db", "Fundus.db-wal", "Fundus.db-shm", "Fundus.db-journal", "Fundus.lock", "Fundus.db.vor-1.3", "fundus.DB",
                       "Fundus (conflicted copy 2026-12-01 101010).db", "Fundus 2.db", "Fundus-MacBook.db"]
            let doch = ["Fundus-Konzept.pdf", "Fundusbericht.indd", "Mein Fundus.db", "Datenbank.db"]
            if let f = nie.first(where: { !HTMLExport.istBibliotheksdatei($0) }) { return "„\(f)“ nicht als Bibliotheksdatei erkannt" }
            if let f = doch.first(where: { HTMLExport.istBibliotheksdatei($0) }) { return "„\(f)“ fälschlich gesperrt" }
            return await basisTestordner("html-bib") { wurzel in
                let fm = FileManager.default
                let quelle = wurzel.appendingPathComponent("q"), ziel = wurzel.appendingPathComponent("z")
                try? fm.createDirectory(at: quelle, withIntermediateDirectories: true)
                var karten: [Eintrag] = []
                for (i, n) in (["Fundus.db", "Fundus.db-wal", "Fundus.lock", "Fundus.db.vor-1.3", "Fundus-Konzept.pdf"]).enumerated() {
                    guard (try? Data("SQLite format 3".utf8).write(to: quelle.appendingPathComponent(n))) != nil else { return "Testdatei nicht anlegbar" }
                    karten.append(htmlEintrag(i + 1, quelle.appendingPathComponent(n).path))
                }
                guard let k = try? HTMLExport.kopiereDateien(karten, nach: ziel) else { return "kopiereDateien warf einen Fehler" }
                let dateien = ((try? fm.contentsOfDirectory(atPath: ziel.appendingPathComponent(HTMLExport.dateiOrdner).path)) ?? []).sorted()
                if dateien != ["Fundus-Konzept.pdf"] { return "kopiert wurde: \(dateien)" }
                if k.bibliothek.map(\.id) != [1, 2, 3, 4] || !k.fehlend.isEmpty { return "Zuordnung: Bibliothek \(k.bibliothek.map(\.id)), fehlend \(k.fehlend.map(\.id))" }
                return k.warnungen.contains(where: { $0.contains("Bibliothek") }) ? nil : "keine Warnung zu Bibliotheksdateien"
            }
        }

        registriere("HTML-Export/Vorschau-Staffel nimmt mit der Kartenzahl nie zu; Größenschätzung bleibt unter der Notbremse (120 MB)") {
            let st = [0, 150, 151, 400, 401, 1000, 1001, 5000].map { HTMLExport.Vorschauprofil.fuer(anzahl: $0) }
            if st.map(\.kante) != [480, 480, 360, 360, 256, 256, 192, 192] { return "Stufen falsch: \(st.map(\.kante))" }
            if !zip(st, st.dropFirst()).allSatisfy({ $0.qualitaet >= $1.qualitaet }) { return "Qualität steigt" }
            for n in [0, 1, 150, 151, 400, 401, 1000, 1001, 2000, 5000] {
                let g = HTMLExport.geschaetzteBytes(karten: n)
                if g < 150_000 || g > 120 * 1_048_576 { return "Schätzung für \(n) Karten außerhalb 150 KB … 120 MB: \(g)" }
            }
            return nil
        }

        registriere("HTML-Export/Vorschau höchstens maxKante, nie hochskaliert, ohne GPS/EXIF-Text, EXIF-Drehung angewendet") {
            await basisTestordner("html-bild") { wurzel in
                let tmp = wurzel.appendingPathComponent("b.jpg")
                func quelle(_ b: Int, _ h: Int, orientierung: Int) -> Bool {
                    guard let ctx = CGContext(data: nil, width: b, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
                          let ziel = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
                    ctx.setFillColor(CGColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: b, height: h))
                    let props: [CFString: Any] = [
                        kCGImagePropertyOrientation: orientierung,
                        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 49.35, kCGImagePropertyGPSLatitudeRef: "N"],
                        kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "GEHEIMER-KOMMENTAR"],
                        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "GEHEIME-KAMERA"],
                    ]
                    CGImageDestinationAddImage(ziel, ctx.makeImage()!, props as CFDictionary)
                    return CGImageDestinationFinalize(ziel)
                }
                guard quelle(768, 1024, orientierung: 6) else { return "Testbild nicht erzeugbar" }
                guard let r = HTMLExport.bild(tmp, maxKante: 480, qualitaet: 0.7) else { return "bild() lieferte nil" }
                if max(r.breite, r.hoehe) != 480 { return "lange Kante \(max(r.breite, r.hoehe)) statt 480" }
                if r.breite <= r.hoehe { return "EXIF-Drehung nicht angewendet (\(r.breite)×\(r.hoehe))" }
                guard r.uri.hasPrefix("data:image/jpeg;base64,"), let jpeg = Data(base64Encoded: String(r.uri.dropFirst(23))) else { return "kein JPEG-Data-URI" }
                if String(decoding: jpeg, as: UTF8.self).contains("GEHEIM") { return "Metadaten der Quelle im Ergebnis" }
                let p = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(jpeg as CFData, nil)!, 0, nil) as? [CFString: Any]
                if p?[kCGImagePropertyGPSDictionary] != nil || p?[kCGImagePropertyTIFFDictionary] != nil { return "GPS/TIFF im Ergebnis" }
                guard quelle(200, 100, orientierung: 1), let klein = HTMLExport.bild(tmp, maxKante: 480, qualitaet: 0.7) else { return "kleine Quelle fehlgeschlagen" }
                return klein.breite == 200 ? nil : "kleine Quelle hochskaliert auf \(klein.breite) px"
            }
        }

        registriere("HTML-Export/Auswahl: Teilmenge samt Mappen-Inhalt, Verbindungen nur zwischen Übernommenem, Bereiche entfallen, leere Leinwand entfällt") {
            func mappe(_ id: Int) -> Ordner { Ordner(id: id, name: "M\(id)", x: 0, y: 0, breite: 100, hoehe: 100, eingeklappt: false, farbe: 0, farbhex: nil) }
            func zettel(_ id: Int, mappe: Int? = nil) -> Notiz {
                Notiz(id: id, text: "N\(id)", x: 0, y: 0, breite: 50, hoehe: 50, groesse: 15, farbe: 0, stil: 0, farbhex: nil, ordnerID: mappe, zettel: true)
            }
            let inhalt = BoardInhalt(
                eintraege: [htmlEintrag(1, "/x/1.pdf"), htmlEintrag(2, "/x/2.pdf"), htmlEintrag(3, "/x/3.pdf", mappe: 1), htmlEintrag(4, "/x/4.pdf", mappe: 2)],
                ordner: [mappe(1), mappe(2)], notizen: [zettel(1), zettel(2), zettel(3, mappe: 1)],
                verbindungen: [Verbindung(id: 1, von: .karte(1), nach: .karte(3)), Verbindung(id: 2, von: .karte(1), nach: .karte(2)), Verbindung(id: 3, von: .ordner(1), nach: .notiz(3)),
                               Verbindung(id: 4, von: .karte(4), nach: .ordner(2))],
                rahmen: [Rahmen(id: 1, name: "B", x: 0, y: 0, breite: 10, hoehe: 10, farbe: 0, reihenfolge: 0)], zoom: 1, schwenkX: 0, schwenkY: 0)
            let q = HTMLExport.Quelle(info: BoardInfo(id: 1, name: "T"), inhalt: inhalt, vorschauOrdner: nil)
            guard let a = HTMLExport.filtere(q, auswahl: [.karte(1), .ordner(1)])?.inhalt else { return "Auswahl lieferte nichts" }
            if a.eintraege.map(\.id) != [1, 3] || a.ordner.map(\.id) != [1] || a.notizen.map(\.id) != [3] { return "Objekte: \(a.eintraege.map(\.id)) \(a.ordner.map(\.id)) \(a.notizen.map(\.id))" }
            if a.verbindungen.map(\.id) != [1, 3] { return "Verbindungen: \(a.verbindungen.map(\.id)) statt [1, 3]" }
            if !a.rahmen.isEmpty { return "Bereiche nicht entfernt" }
            if a.eintraege[1].ordnerID != 1 || a.notizen[0].ordnerID != 1 { return "Mitgliedschaft in der ausgewählten Mappe verloren" }
            guard let b = HTMLExport.filtere(q, auswahl: [.karte(3), .notiz(2)])?.inhalt else { return "Auswahl 2 lieferte nichts" }
            if b.eintraege.map(\.id) != [3] || b.notizen.map(\.id) != [2] || !b.ordner.isEmpty { return "Auswahl ohne Mappe: \(b.eintraege.map(\.id)) \(b.notizen.map(\.id)) \(b.ordner.map(\.id))" }
            if b.eintraege[0].ordnerID != nil { return "Karte verweist auf eine Mappe, die nicht mehr dabei ist" }
            if HTMLExport.filtere(q, auswahl: []) != nil || HTMLExport.filtere(q, auswahl: [.karte(99)]) != nil { return "leere Auswahl muss nil ergeben" }
            return nil
        }

        registriere("HTML-Export/Paket: index.html + dateien/, fehlende Datei ohne Link, Dublette teilt eine Kopie, Ordner-Verweis nicht kopiert, Original unverändert, nie überschrieben") {
            await basisTestordner("html-paket") { wurzel in
                let fm = FileManager.default
                let quelle = wurzel.appendingPathComponent("quelle"), ziel = wurzel.appendingPathComponent("ziel"), vo = wurzel.appendingPathComponent("vorschau")
                let datei = quelle.appendingPathComponent("Entwurf?v=2.pdf"), ordner = quelle.appendingPathComponent("Fotos")
                do {
                    for u in [ordner, ziel, vo] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
                    try Data("inhalt".utf8).write(to: datei)
                    try Data("foto".utf8).write(to: ordner.appendingPathComponent("a.jpg"))
                } catch { return "Testordner nicht anlegbar: \(error)" }
                guard htmlPNG(vo.appendingPathComponent("v.png")) else { return "Vorschaubild nicht erzeugbar" }
                var mitVorschau = htmlEintrag(2, quelle.appendingPathComponent("fehlt.pdf").path)
                mitVorschau.vorschau = "v.png"
                var kaputt = htmlEintrag(5, quelle.appendingPathComponent("fehlt2.pdf").path)
                kaputt.vorschau = "gibt-es-nicht.png"
                let karten = [htmlEintrag(1, datei.path), mitVorschau, htmlEintrag(3, ordner.path, art: .ordnerExtern),
                              htmlEintrag(4, datei.path, kommentar: "interne Notiz"), kaputt]
                let q = HTMLExport.Quelle(info: BoardInfo(id: 1, name: "Test: A/B"), inhalt: htmlInhalt(karten), vorschauOrdner: vo)
                let vorher = try? Data(contentsOf: datei)
                guard let p1 = try? await HTMLExport.exportiere([q], nach: ziel, name: "x"),
                      let p2 = try? await HTMLExport.exportiere([q], nach: ziel, name: "x") else { return "exportiere warf einen Fehler" }
                let index = (try? String(contentsOf: p1.index, encoding: .utf8)) ?? ""
                if p1.ordner.lastPathComponent != "x" || p2.ordner.lastPathComponent != "x-2" { return "Ordnernamen: \(p1.ordner.lastPathComponent), \(p2.ordner.lastPathComponent)" }
                if p1.index.lastPathComponent != "index.html" || p1.zip != nil { return "index/zip: \(p1.index.lastPathComponent), \(String(describing: p1.zip))" }
                let kopien = ((try? fm.contentsOfDirectory(atPath: p1.ordner.appendingPathComponent("dateien").path)) ?? []).sorted()
                if kopien != ["Entwurf_v=2.pdf"] { return "kopiert: \(kopien) (Dublette muss sich eine Kopie teilen, Ordner-Verweis darf nicht kopiert werden)" }
                guard let daten = htmlDaten(p1.index), let karte = ((daten["boards"] as? [[String: Any]])?.first?["karten"] as? [[String: Any]]) else { return "JSON in index.html nicht lesbar" }
                let links = karte.map { $0["datei"] as? String }
                if links != ["dateien/Entwurf_v=2.pdf", nil, nil, "dateien/Entwurf_v=2.pdf", nil] { return "Dateilinks: \(links)" }
                if karte.contains(where: { $0["kommentar"] != nil }) || index.contains("interne Notiz") { return "Kommentar im Standardexport" }
                if index.contains(wurzel.path) || index.contains(NSHomeDirectory()) { return "absoluter Pfad in index.html" }
                if (karte[1]["vorschau"] as? String)?.hasPrefix("data:image/jpeg;base64,") != true || karte[4]["vorschau"] != nil { return "Vorschau: eingebettet \(karte[1]["vorschau"] != nil), kaputte \(karte[4]["vorschau"] != nil)" }
                let z = p1.zahlen
                if z.karten != 5 || z.vorschauen != 1 || z.dateien != 1 || z.ohneDatei != 2 || z.leinwaende != 1 || z.bytesIndex != index.utf8.count { return "Zahlen: \(z)" }
                if !p1.warnungen.contains(where: { $0.contains("Ordner-Verweise") }) || !p1.warnungen.contains(where: { $0.contains("ohne Datei") }) || !p1.warnungen.contains(where: { $0.contains("Vorschaubild") }) {
                    return "Warnungen: \(p1.warnungen)"
                }
                if (try? Data(contentsOf: datei)) != vorher { return "Originaldatei verändert" }
                // Kommentare nur mit Option
                var o = HTMLExport.Optionen(); o.mitKommentaren = true
                guard let p3 = try? await HTMLExport.exportiere([q], optionen: o, nach: ziel, name: "x"),
                      ((try? String(contentsOf: p3.index, encoding: .utf8)) ?? "").contains("interne Notiz") else { return "Kommentar fehlt trotz Option" }
                return fm.fileExists(atPath: p1.ordner.appendingPathComponent("index.html").path) ? nil : "index.html fehlt"
            }
        }

        registriere("HTML-Export/Paket: gesperrte Quelldatei (uchg) wird ohne Sperre kopiert, das Paket bleibt löschbar") {
            await basisTestordner("html-gesperrt") { wurzel in
                let fm = FileManager.default
                let quelle = wurzel.appendingPathComponent("freigabe-final.pdf"), ziel = wurzel.appendingPathComponent("ziel")
                guard (try? fm.createDirectory(at: ziel, withIntermediateDirectories: true)) != nil, (try? Data("x".utf8).write(to: quelle)) != nil,
                      chflags(quelle.path, UInt32(UF_IMMUTABLE)) == 0 else { return "gesperrte Testdatei nicht anlegbar" }
                defer { chflags(quelle.path, 0) }      // sonst ließe sich der Testordner nicht aufräumen
                let q = HTMLExport.Quelle(info: BoardInfo(id: 1, name: "T"), inhalt: htmlInhalt([htmlEintrag(1, quelle.path)]), vorschauOrdner: nil)
                guard let erg = try? await HTMLExport.exportiere([q], nach: ziel, name: "p") else { return "exportiere warf einen Fehler" }
                var st = stat()
                let kopie = erg.ordner.appendingPathComponent("dateien/freigabe-final.pdf").path
                guard stat(kopie, &st) == 0 else { return "Kopie fehlt" }
                if st.st_flags & UInt32(UF_IMMUTABLE) != 0 { return "Sperre (uchg) wurde mitkopiert" }
                do { try fm.removeItem(at: erg.ordner) } catch { return "Paket ließ sich nicht löschen: \(error.localizedDescription)" }
                return nil
            }
        }

        registriere("HTML-Export/Paket: Verknüpfungen – eine Karte darf selbst eine sein; in kopierten Paketen kommt nie Inhalt von außen mit, kaputte Verknüpfungen lassen die Kopie nicht scheitern") {
            await basisTestordner("html-verknuepfung") { wurzel in
                let fm = FileManager.default
                let quelle = wurzel.appendingPathComponent("q"), ziel = wurzel.appendingPathComponent("ziel"), aussen = wurzel.appendingPathComponent("aussen")
                let buendel = quelle.appendingPathComponent("Buendel.rtfd"), echt = quelle.appendingPathComponent("echt.txt"), verweis = quelle.appendingPathComponent("verweis.txt")
                do {
                    for u in [quelle, ziel, aussen, buendel.appendingPathComponent("innen")] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
                    try Data("ECHT".utf8).write(to: echt)
                    try Data("GEHEIM".utf8).write(to: aussen.appendingPathComponent("geheim.txt"))
                    try Data("A".utf8).write(to: buendel.appendingPathComponent("innen/a.txt"))
                    try fm.createSymbolicLink(at: verweis, withDestinationURL: echt)
                    try fm.createSymbolicLink(at: buendel.appendingPathComponent("innen/nach-aussen"), withDestinationURL: aussen.appendingPathComponent("geheim.txt"))
                    try fm.createSymbolicLink(at: buendel.appendingPathComponent("ordner-aussen"), withDestinationURL: aussen)
                    try fm.createSymbolicLink(at: buendel.appendingPathComponent("kaputt"), withDestinationURL: wurzel.appendingPathComponent("gibt-es-nicht"))
                } catch { return "Testdateien nicht anlegbar: \(error)" }
                guard let k = try? HTMLExport.kopiereDateien([htmlEintrag(1, verweis.path), htmlEintrag(2, buendel.path)], nach: ziel),
                      let l1 = k.links[1], let l2 = k.links[2] else { return "Kopie scheiterte (Verknüpfung als Karte oder kaputte Verknüpfung im Paket)" }
                var f: [String] = []
                if (try? String(contentsOf: ziel.appendingPathComponent(l1), encoding: .utf8)) != "ECHT" { f.append("Karte, die eine Verknüpfung ist: Inhalt der Zieldatei nicht kopiert") }
                if (try? fm.destinationOfSymbolicLink(atPath: ziel.appendingPathComponent(l1).path)) != nil { f.append("die Kopie der Karte ist selbst eine Verknüpfung") }
                if (try? String(contentsOf: ziel.appendingPathComponent(l2 + "/innen/a.txt"), encoding: .utf8)) != "A" { f.append("Datei im Paket fehlt") }
                var verirrt: [String] = []
                for u in (fm.enumerator(at: ziel, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? [] {   // allObjects: `makeIterator` ist in async-Code gesperrt
                    let n = u.lastPathComponent
                    if n == "geheim.txt" || n == "nach-aussen" || n == "ordner-aussen" || n == "kaputt" { verirrt.append(n) }
                    if (try? fm.destinationOfSymbolicLink(atPath: u.path)) != nil { verirrt.append("Verknüpfung \(n)") }
                }
                if !verirrt.isEmpty { f.append("Inhalt von außen oder Verknüpfung im Paket: \(verirrt)") }
                if k.verknuepfungen != 3 || !k.warnungen.contains(where: { $0.contains("3 symbolische Verknüpfung") }) { f.append("Verknüpfungen gezählt: \(k.verknuepfungen), Warnungen \(k.warnungen)") }
                if (try? String(contentsOf: aussen.appendingPathComponent("geheim.txt"), encoding: .utf8)) != "GEHEIM" || !fm.fileExists(atPath: echt.path) { f.append("Quelle verändert") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("HTML-Export/ZIP: gültig (unzip, ditto), UTF-8-Kennzeichen und NFC-Namen, nur relative Pfade, keine ._- und __MACOSX-Einträge, gleicher Inhalt") {
            await basisTestordner("html-zip") { wurzel in
                let fm = FileManager.default
                let quelle = wurzel.appendingPathComponent("q"), ziel = wurzel.appendingPathComponent("ziel"), aus = wurzel.appendingPathComponent("aus")
                let nfc = "Café-Menü Übersicht.pdf".precomposedStringWithCanonicalMapping
                let gross = Data((0..<(3 << 20) + 17).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ ($0 >> 9)) })      // über mehrere 1-MB-Blöcke
                let wo = "com.apple.metadata:kMDItemWhereFroms"
                do {
                    for u in [quelle, ziel, aus] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
                    try Data("kein Umlaut".utf8).write(to: quelle.appendingPathComponent("plain.txt"))
                    try gross.write(to: quelle.appendingPathComponent(nfc.decomposedStringWithCanonicalMapping))
                    try Data().write(to: quelle.appendingPathComponent("leer.txt"))
                } catch { return "Testdateien nicht anlegbar: \(error)" }
                guard "geheim".withCString({ setxattr(quelle.appendingPathComponent("plain.txt").path, wo, $0, 6, 0, 0) }) == 0 else { return "Testattribut nicht setzbar" }
                let karten = [htmlEintrag(1, quelle.appendingPathComponent("plain.txt").path), htmlEintrag(2, quelle.appendingPathComponent(nfc.decomposedStringWithCanonicalMapping).path),
                              htmlEintrag(3, quelle.appendingPathComponent("leer.txt").path)]
                let q = HTMLExport.Quelle(info: BoardInfo(id: 1, name: "T"), inhalt: htmlInhalt(karten), vorschauOrdner: nil)
                var o = HTMLExport.Optionen(); o.alsZip = true
                guard let erg = try? await HTMLExport.exportiere([q], optionen: o, nach: ziel, name: "Paket"), let zip = erg.zip else { return "exportiere lieferte kein ZIP" }
                if erg.warnungen.contains(where: { $0.contains("ZIP") }) { return "ZIP-Warnung: \(erg.warnungen)" }
                guard let daten = try? Data(contentsOf: zip), let zeilen = htmlZipZeilen(daten) else { return "ZIP nicht lesbar (Endkennung)" }
                if zeilen.isEmpty || erg.zahlen.bytesZip != daten.count { return "bytesZip \(erg.zahlen.bytesZip) ≠ Dateigröße \(daten.count)" }
                var namen: [String] = []
                for z in zeilen {
                    if z.flags & 0x800 == 0 { return "UTF-8-Kennzeichen fehlt bei \(String(decoding: z.name, as: UTF8.self))" }
                    let n = String(decoding: z.name, as: UTF8.self)
                    if Array(n.utf8) != Array(n.precomposedStringWithCanonicalMapping.utf8) { return "Name nicht NFC: \(n)" }
                    if n.hasPrefix("/") || n.contains("..") || n.contains("__MACOSX") || n.contains("/._") || n.hasPrefix("._") || n.contains(NSHomeDirectory()) || n.contains(wurzel.lastPathComponent) { return "unzulässiger Name: \(n)" }
                    if !n.hasPrefix("Paket/") { return "Eintrag nicht unter dem Paketordner: \(n)" }
                    namen.append(n)
                }
                let soll = ["Paket/", "Paket/dateien/", "Paket/dateien/\(nfc)", "Paket/dateien/leer.txt", "Paket/dateien/plain.txt", "Paket/index.html"].sorted()
                if namen.sorted() != soll { return "Einträge: \(namen.sorted())" }
                let unzip = Process(); unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); unzip.arguments = ["-tq", zip.path]
                unzip.standardOutput = FileHandle.nullDevice; unzip.standardError = FileHandle.nullDevice
                if !Prozesslauf.fuehre(unzip, frist: 60) { return "unzip -t meldet Fehler" }
                let ditto = Process(); ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); ditto.arguments = ["-x", "-k", zip.path, aus.path]
                if !Prozesslauf.fuehre(ditto, frist: 60) { return "ditto konnte das ZIP nicht entpacken" }
                if !fm.contentsEqual(atPath: erg.ordner.path, andPath: aus.appendingPathComponent("Paket").path) { return "entpackter Inhalt weicht vom Paketordner ab" }
                let entpackt = aus.appendingPathComponent("Paket/dateien/\(nfc)")
                if ((try? Data(contentsOf: entpackt)) ?? Data()) != gross { return "große Datei nach dem Entpacken verändert" }
                if getxattr(aus.appendingPathComponent("Paket/dateien/plain.txt").path, wo, nil, 0, 0, 0) >= 0 { return "erweitertes Attribut (Download-Adresse) im Paket" }
                // Symbolische Verknüpfungen (z. B. in einem kopierten .key-Paket) kommen nicht ins ZIP, werden aber gezählt.
                let sl = wurzel.appendingPathComponent("sl/Buendel"), slZip = wurzel.appendingPathComponent("sl.zip")
                do {
                    try fm.createDirectory(at: sl, withIntermediateDirectories: true)
                    try Data("x".utf8).write(to: sl.appendingPathComponent("echt.txt"))
                    try fm.createSymbolicLink(atPath: sl.appendingPathComponent("verweis").path, withDestinationPath: "/etc/hosts")
                } catch { return "Symlink-Testordner nicht anlegbar: \(error)" }
                guard let slErg = try? HTMLExport.zippe(sl, nach: slZip), slErg.ausgelassen == 1, let slDaten = try? Data(contentsOf: slZip), let slZeilen = htmlZipZeilen(slDaten),
                      slZeilen.map({ String(decoding: $0.name, as: UTF8.self) }).sorted() == ["Buendel/", "Buendel/echt.txt"] else { return "Symlink kam ins ZIP oder wurde nicht gezählt" }
                // Einzeldatei: nie ein ZIP, Warnung statt stillem Ignorieren
                var e1 = HTMLExport.Optionen(); e1.modus = .einzeldatei; e1.alsZip = true
                guard let ed = try? await HTMLExport.exportiere([q], optionen: e1, nach: ziel, name: "Paket") else { return "Einzeldatei: exportiere warf einen Fehler" }
                if ed.zip != nil || ed.ordner != ziel || ed.index.lastPathComponent != "Paket.html" || !ed.warnungen.contains(where: { $0.contains("ZIP") }) {
                    return "Einzeldatei: \(ed.index.lastPathComponent), zip \(String(describing: ed.zip)), \(ed.warnungen)"
                }
                if fm.fileExists(atPath: ziel.appendingPathComponent("Paket-2").path) { return "Einzeldatei legte einen Ordner an" }
                // Namen nie überschreiben: der Name ist durch Ordner UND .zip belegt → -2
                guard let zwei = try? await HTMLExport.exportiere([q], optionen: o, nach: ziel, name: "Paket"), zwei.ordner.lastPathComponent == "Paket-2", zwei.zip?.lastPathComponent == "Paket-2.zip" else { return "zweiter Export hat den Namen nicht freigemacht" }
                return nil
            }
        }

        registriere("HTML-Export/Abbruch und Fehler: kein halber Ordner, kein ZIP-Rest; Zielordner fehlt, nichts zu exportieren, defekte Vorlage") {
            await basisTestordner("html-abbruch") { wurzel in
                let fm = FileManager.default
                let quelle = wurzel.appendingPathComponent("q"), ziel = wurzel.appendingPathComponent("ziel")
                do {
                    try fm.createDirectory(at: quelle, withIntermediateDirectories: true); try fm.createDirectory(at: ziel, withIntermediateDirectories: true)
                    try Data("x".utf8).write(to: quelle.appendingPathComponent("a.pdf"))
                } catch { return "Testordner nicht anlegbar: \(error)" }
                func leer() -> Bool { ((try? fm.contentsOfDirectory(atPath: ziel.path)) ?? ["?"]).isEmpty }
                let mappe = Ordner(id: 1, name: "M", x: 0, y: 0, breite: 10, hoehe: 10, eingeklappt: false, farbe: 0, farbhex: nil)
                let q = HTMLExport.Quelle(info: BoardInfo(id: 1, name: "T"), inhalt: htmlInhalt([htmlEintrag(1, quelle.appendingPathComponent("a.pdf").path)], mappen: [mappe]), vorschauOrdner: nil)

                // Abbruch mitten im Export: Die Dateien sind schon kopiert, `farbe` (beim Aufbau des Dokuments) bricht den Hintergrund-Task selbst ab.
                var d = HTMLExport.Darstellung()
                d.farbe = { _, _, _ in withUnsafeCurrentTask { $0?.cancel() }; return nil }
                var o = HTMLExport.Optionen(); o.alsZip = true
                do { _ = try await HTMLExport.exportiere([q], optionen: o, darstellung: d, nach: ziel, name: "p"); return "Abbruch wurde nicht erkannt" }
                catch is CancellationError {} catch { return "statt CancellationError: \(error)" }
                if !leer() { return "nach dem Abbruch liegt etwas im Zielordner: \(((try? fm.contentsOfDirectory(atPath: ziel.path)) ?? []))" }

                // Task schon vor dem Start abgebrochen
                let t = Task { try await HTMLExport.exportiere([q], nach: ziel, name: "p2") }
                t.cancel()
                if case .success = await t.result { return "bereits abgebrochener Task lief durch" }
                if !leer() { return "vorab abgebrochen, aber Zielordner nicht leer" }

                func fehler(_ a: () async throws -> HTMLExport.Ergebnis) async -> HTMLExport.Fehler? {
                    do { _ = try await a(); return nil } catch { return error as? HTMLExport.Fehler }
                }
                if case .zielFehlt? = await fehler({ try await HTMLExport.exportiere([q], nach: ziel.appendingPathComponent("gibt-es-nicht")) }) {} else { return "fehlender Zielordner nicht gemeldet" }
                if case .keineLeinwand? = await fehler({ try await HTMLExport.exportiere([], nach: ziel) }) {} else { return "leere Quellenliste nicht gemeldet" }
                if case .keineLeinwand? = await fehler({ try await HTMLExport.exportiere([q], auswahl: [], nach: ziel) }) {} else { return "leere Auswahl nicht gemeldet" }
                if case .platzhalter? = await fehler({ try await HTMLExport.exportiere([q], nach: ziel, vorlage: "ohne Platzhalter") }) {} else { return "defekte Vorlage nicht gemeldet" }
                if !leer() { return "nach Fehlern liegt etwas im Zielordner: \(((try? fm.contentsOfDirectory(atPath: ziel.path)) ?? []))" }
                do { _ = try HTMLExport.html(HTMLExport.Auftrag(quellen: [q], aktiv: 1, titel: "T"), template: HTMLExport.platzhalter, grenzeMB: 0); return "Notbremse (zu groß) greift nicht" }
                catch HTMLExport.Fehler.zuGross {} catch { return "Notbremse: \(error)" }
                return nil
            }
        }

        registriere("HTML-Export/Demo-Leinwand: Vorschauen eingebettet, fehlende Datei ohne Link, Ordner-Verweis nicht kopiert, ohne Kommentare und Pfade (nur Demo-Bibliothek)") {
            guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil else { return ueberspringe("keine Demo-Bibliothek (.fundus-demo fehlt)") }
            let app = kontext.app
            guard let vo = app.vorschauOrdner, !app.eintraege.isEmpty else { return ueberspringe("Demo-Leinwand nicht geladen") }
            let info = app.boards.first { $0.id == app.aktivBoard } ?? BoardInfo(id: app.aktivBoard, name: "Demo")
            let inhalt = BoardInhalt(eintraege: app.eintraege, ordner: app.ordnerListe, notizen: app.notizen, verbindungen: app.verbindungen, rahmen: app.rahmenListe,
                                     zoom: Double(app.zoom), schwenkX: Double(app.schwenk.width), schwenkY: Double(app.schwenk.height))
            return await basisTestordner("html-demo") { wurzel in
                let fm = FileManager.default
                guard (try? fm.createDirectory(at: wurzel.appendingPathComponent("ziel"), withIntermediateDirectories: true)) != nil else { return "Zielordner nicht anlegbar" }
                let ziel = wurzel.appendingPathComponent("ziel")
                let q = HTMLExport.Quelle(info: info, inhalt: inhalt, vorschauOrdner: vo)
                guard let erg = try? await HTMLExport.exportiere([q], nach: ziel, name: "demo") else { return "exportiere warf einen Fehler" }
                guard let daten = htmlDaten(erg.index), let karten = (daten["boards"] as? [[String: Any]])?.first?["karten"] as? [[String: Any]] else { return "JSON in index.html nicht lesbar" }
                let index = (try? String(contentsOf: erg.index, encoding: .utf8)) ?? ""
                if karten.count != inhalt.eintraege.count { return "Kartenzahl \(karten.count) statt \(inhalt.eintraege.count)" }
                if erg.zahlen.vorschauen == 0 || !index.contains("data:image/") { return "keine Vorschaubilder eingebettet" }
                for (k, e) in zip(karten, inhalt.eintraege) {
                    let datei = k["datei"] as? String
                    if e.defekt && datei != nil { return "defekte Karte „\(e.name)“ hat einen Dateilink" }
                    if e.istOrdnerRef && (datei != nil || fm.fileExists(atPath: erg.ordner.appendingPathComponent("dateien/\(e.name)").path)) { return "Ordner-Verweis „\(e.name)“ wurde kopiert" }
                    if let datei, !fm.fileExists(atPath: erg.ordner.appendingPathComponent(datei).path) { return "Link ohne Datei: \(datei)" }
                    if k["kommentar"] != nil { return "Kommentar im Standardexport" }
                }
                if index.contains(kontext.ort.path) || index.contains(NSHomeDirectory()) { return "lokaler Pfad in index.html" }
                return erg.zahlen.dateien > 0 ? nil : "keine Datei kopiert: \(erg.zahlen)"
            }
        }
    }

    // MARK: Hilfen

    private static func htmlEintrag(_ id: Int, _ pfad: String, art: Kategorie = .pdf, kommentar: String = "", mappe: Int? = nil) -> Eintrag {
        Eintrag(id: id, pfad: pfad, name: (pfad as NSString).lastPathComponent, endung: (pfad as NSString).pathExtension.lowercased(), kategorie: art, groesse: 1,
                x: Double(id) * 10, y: 0, breite: 100, hoehe: 100, vorschau: nil, idmlQuelle: nil, zustand: "ok", ordnerID: mappe, kommentar: kommentar,
                tags: "", lesezeichen: "BOOKMARK-GEHEIM", farbe: 0, farbhex: nil, symbol: "")
    }

    private static func htmlInhalt(_ e: [Eintrag], mappen: [Ordner] = []) -> BoardInhalt {
        BoardInhalt(eintraege: e, ordner: mappen, notizen: [], verbindungen: [], rahmen: [], zoom: 1, schwenkX: 0, schwenkY: 0)
    }

    private static func htmlPNG(_ url: URL) -> Bool {
        guard let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let ziel = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.7, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        CGImageDestinationAddImage(ziel, ctx.makeImage()!, nil)
        return CGImageDestinationFinalize(ziel)
    }

    /// Das eingebettete JSON einer exportierten HTML-Datei, wie der Betrachter es liest (nil = nicht gefunden/kein gültiges JSON).
    private static func htmlDaten(_ index: URL) -> [String: Any]? {
        guard let s = try? String(contentsOf: index, encoding: .utf8),
              let a = s.range(of: "<script id=\"daten\" type=\"application/json\">"), let e = s.range(of: "</script>", range: a.upperBound..<s.endIndex) else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(s[a.upperBound..<e.lowerBound].utf8))) as? [String: Any]
    }

    /// Einträge des Zentralverzeichnisses eines ZIP (Name in Rohbytes, Flags, externe Attribute); unabhängig vom Schreiber gelesen.
    private static func htmlZipZeilen(_ d: Data) -> [(name: [UInt8], flags: Int, extern: Int)]? {
        let b = [UInt8](d)
        func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        guard b.count >= 22, let ende = stride(from: b.count - 22, through: max(0, b.count - 22 - 65_535), by: -1).first(where: { u32($0) == 0x0605_4B50 }) else { return nil }
        var zeilen: [(name: [UInt8], flags: Int, extern: Int)] = []
        var o = u32(ende + 16)
        for _ in 0..<u16(ende + 10) {
            guard o + 46 <= b.count, u32(o) == 0x0201_4B50 else { return nil }
            let n = u16(o + 28)
            guard o + 46 + n <= b.count else { return nil }
            zeilen.append((Array(b[(o + 46)..<(o + 46 + n)]), u16(o + 8), u32(o + 38)))
            o += 46 + n + u16(o + 30) + u16(o + 32)
        }
        return zeilen
    }
}
#endif
