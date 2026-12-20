#if DEBUG
import Foundation
import CoreGraphics
import ImageIO
import Vision

/// Selbsttests des Pakets „Tag-Vorschläge, Kurzbeschreibungen, Farben“, Gruppe „Bildanalyse“ (Farben, Motive, Feature Print, Bild-Pflege,
/// Migration); angemeldet in `gruppenLogikZ()`. Alle Bilder entstehen synthetisch im Test (kleine Farbflächen und Muster), es werden keine
/// Fremddaten gelesen. Geprüft wird nur, was deterministisch ist: Farben, Vektorform, Abstände, Speicherung – nie, welches Motiv Vision
/// in einem künstlichen Bild „sieht“.
extension Selbsttests {
    static func gruppeBildanalyse() {
        tagsRegistriere("Bildanalyse/Farben: Hälften rot und blau, Schwarz, Weiß, winziges und durchsichtiges Bild, Farb-Tags und Ergebnis der Bildanalyse") {
            tagsFarbenPruefung()
        }
        tagsRegistriere("Bildanalyse/Label-Tabelle: jeder Bezeichner gibt es bei Vision, Vorfahren vorhanden und ohne Schleife, ein Token je Tag") {
            tagsLabelPruefung()
        }
        tagsRegistriere("Bildanalyse/Feature Print: 768 Werte, gleiches Bild Abstand 0, anderes Bild größer, BLOB-Rundlauf, falsche Längen, Revision") {
            tagsFeaturePrintPruefung()
        }
        tagsRegistriere("Bildanalyse/Pflege (Bild): nur Bildkarten mit Vorschau, kaputte/fehlende Vorschau übergangen, Farb-Tags, Vektor, ähnliche Karten, Änderung, Aus") {
            await tagsBibliothek("bild", text: false, bild: true) { u in await tagsBildPflegePruefung(u) }
        }
        tagsRegistriere("Bildanalyse/Gleichzeitig: 16 gleichzeitige aktualisiere(karte:) auf Bildkarten kommen ohne Stillstand durch (Vision nicht im kooperativen Pool), die Häufigkeit wird genau einmal berechnet, die Warteschlange läuft über „nach“") {
            await tagsBibliothek("gleichzeitig", text: true, bild: true) { u in await tagsGleichzeitigPruefung(u) }
        }
        tagsRegistriere("Bildanalyse/Migration: Kopie der Bibliothek des Laufs bekommt die Tabellen additiv, Zahlen/Tags/Volltext/user_version unverändert, integrity_check ok", beideModi: true) {
            await tagsMigrationPruefung()
        }
    }

    // MARK: Synthetische Bilder

    static func tagsFarbe(_ f: (Double, Double, Double)) -> CGColor { CGColor(srgbRed: f.0 / 255, green: f.1 / 255, blue: f.2 / 255, alpha: 1) }

    /// Ein Bild in sRGB (8 Bit, RGBA), das `zeichne` füllt; Koordinaten wie CoreGraphics (Ursprung unten links).
    static func tagsBild(breite: Int = 96, hoehe: Int = 96, _ zeichne: (CGContext, CGFloat, CGFloat) -> Void) -> CGImage? {
        guard let raum = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: 0, space: raum,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        zeichne(c, CGFloat(breite), CGFloat(hoehe))
        return c.makeImage()
    }

    static func tagsHaelften(_ links: (Double, Double, Double), _ rechts: (Double, Double, Double)) -> CGImage? {
        tagsBild { c, b, h in
            c.setFillColor(tagsFarbe(links)); c.fill(CGRect(x: 0, y: 0, width: b / 2, height: h))
            c.setFillColor(tagsFarbe(rechts)); c.fill(CGRect(x: b / 2, y: 0, width: b / 2, height: h))
        }
    }

    static func tagsFlaeche(_ farbe: (Double, Double, Double)) -> CGImage? {
        tagsBild { c, b, h in c.setFillColor(tagsFarbe(farbe)); c.fill(CGRect(x: 0, y: 0, width: b, height: h)) }
    }

    /// Schachbrett (kräftige Struktur, ganz anders als Farbflächen) – für den Abstandstest des Feature Prints.
    static func tagsSchachbrett() -> CGImage? {
        tagsBild { c, b, h in
            c.setFillColor(tagsFarbe((255, 255, 255))); c.fill(CGRect(x: 0, y: 0, width: b, height: h))
            c.setFillColor(tagsFarbe((0, 0, 0)))
            for x in 0..<8 { for y in 0..<8 where (x + y) % 2 == 0 { c.fill(CGRect(x: CGFloat(x) * b / 8, y: CGFloat(y) * h / 8, width: b / 8, height: h / 8)) } }
        }
    }

    static func tagsSchreibePNG(_ bild: CGImage, nach url: URL) -> Bool {
        guard let ziel = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(ziel, bild, nil)
        return CGImageDestinationFinalize(ziel)
    }

    // MARK: Farben

    private static func tagsFarbenPruefung() -> String? {
        var f: [String] = []
        guard let rotBlau = tagsHaelften((220, 30, 30), (30, 80, 200)) else { return "Testbild nicht erzeugt" }
        let farben = TagFarben.dominanteFarben(rotBlau)
        if Set(farben.prefix(2).map { $0.name }) != ["rot", "blau"] || farben.prefix(2).contains(where: { $0.anteil < 0.35 || $0.anteil > 0.65 }) {
            f.append("Hälften rot/blau: \(farben.map { "\($0.name) \(Int($0.anteil * 100)) %" })")
        }
        if farben.reduce(0, { $0 + $1.anteil }) > 1.0001 { f.append("Anteile summieren sich über 100 %") }
        let schwarz = TagFarben.dominanteFarben(tagsFlaeche((8, 8, 8))!), weiss = TagFarben.dominanteFarben(tagsFlaeche((250, 250, 250))!)
        if schwarz.map({ $0.name }) != ["schwarz"] || weiss.map({ $0.name }) != ["weiß"] { f.append("einfarbig: \(schwarz.map { $0.name }) / \(weiss.map { $0.name })") }
        // winziges Bild wird auf 64×64 hochgerechnet und liefert Farben; ein ganz durchsichtiges (Logo ohne Fläche) keine
        let klein = tagsBild(breite: 3, hoehe: 3) { c, b, h in c.setFillColor(tagsFarbe((220, 30, 30))); c.fill(CGRect(x: 0, y: 0, width: b, height: h)) }!
        let durchsichtig = tagsBild(breite: 32, hoehe: 32) { _, _, _ in }!
        if TagFarben.dominanteFarben(klein).map({ $0.name }) != ["rot"] || !TagFarben.dominanteFarben(durchsichtig).isEmpty { f.append("kleines/durchsichtiges Bild: \(TagFarben.dominanteFarben(klein).map { $0.name }) / \(TagFarben.dominanteFarben(durchsichtig).map { $0.name })") }
        guard let erg = TagAnalyse.bild(rotBlau) else { return f.isEmpty ? ueberspringe("Vision liefert hier nichts (Modell fehlt)") : f.joined(separator: "; ") }
        let farbTags = erg.vorschlaege["farbe"]?.map { $0.tag }
        if Set(farbTags ?? []) != ["rot", "blau"] || farbTags?.count != 2 { f.append("Farb-Tags der Bildanalyse: \(String(describing: farbTags))") }
        if erg.vorschlaege["farbe"]?.contains(where: { $0.quelle != "farbe" }) == true { f.append("Quelle der Farb-Tags ist nicht „farbe“") }
        let erlaubt = Set(TagBildLabels.deutsch.values.map { $0.tag })
        if let motive = erg.vorschlaege["bild"] {
            if motive.contains(where: { !erlaubt.contains($0.tag) || $0.quelle != "bild" }) { f.append("Motiv-Tag außerhalb der Tabelle: \(motive.map { $0.tag })") }
            if motive.count > 5 { f.append("mehr als fünf Motive") }
        } else { f.append("Bildanalyse liefert keinen Eintrag „bild“ (auch eine leere Liste wäre in Ordnung)") }
        if let v = erg.vektor, v.count != 768 { f.append("Vektor mit \(v.count) Werten") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Label-Tabelle

    private static func tagsLabelPruefung() -> String? {
        var f: [String] = []
        let anfrage = VNClassifyImageRequest()
        anfrage.revision = TagBildanalyse.klassifikationsRevision
        guard let ids = try? anfrage.supportedIdentifiers(), !ids.isEmpty else { return ueberspringe("Vision liefert hier keine Bezeichner (Modell fehlt)") }
        let bekannt = Set(ids), tabelle = TagBildLabels.deutsch
        let unbekannt = tabelle.keys.filter { !bekannt.contains($0) }.sorted()
        if !unbekannt.isEmpty { f.append("Bezeichner, die es bei Vision nicht gibt: \(unbekannt.prefix(5))") }
        for (label, eintrag) in tabelle {
            if let eltern = eintrag.eltern, tabelle[eltern] == nil { f.append("Vorfahr „\(eltern)“ von „\(label)“ fehlt in der Tabelle") }
            var schritte = 0, w = eintrag.eltern
            while let v = w, schritte < 25 { w = tabelle[v]?.eltern; schritte += 1 }
            if schritte >= 25 { f.append("Schleife bei „\(label)“") }
            if Eintrag.zerlegeTags(eintrag.tag) != [eintrag.tag] || eintrag.tag.count < 2 || eintrag.tag.first?.isUppercase != true { f.append("Tag „\(eintrag.tag)“ ist kein sauberes Einzelwort") }
        }
        if tabelle.count < 200 { f.append("Tabelle hat nur \(tabelle.count) Einträge") }
        tagsMessung("Label-Tabelle: \(tabelle.count) von \(bekannt.count) Vision-Bezeichnern")
        return f.isEmpty ? nil : f.prefix(8).joined(separator: "; ")
    }

    // MARK: Feature Print

    private static func tagsFeaturePrintPruefung() -> String? {
        guard let a = tagsHaelften((220, 30, 30), (30, 80, 200)), let a2 = tagsHaelften((220, 30, 30), (30, 80, 200)), let b = tagsSchachbrett(),
              let c = tagsFlaeche((30, 160, 60)) else { return "Testbilder nicht erzeugt" }
        let t0 = DispatchTime.now().uptimeNanoseconds
        guard let fa = TagBildanalyse.featurePrint(a) else { return ueberspringe("Vision liefert hier keinen Feature Print") }
        let ms = semantikMs(t0)
        var f: [String] = []
        guard let fa2 = TagBildanalyse.featurePrint(a2), let fb = TagBildanalyse.featurePrint(b), let fc = TagBildanalyse.featurePrint(c) else { return "weitere Feature Prints fehlen" }
        if fa.count != 768 || fb.count != 768 { f.append("Länge \(fa.count)/\(fb.count), erwartet 768 (Revision \(TagBildanalyse.featurePrintRevision))") }
        let (gleich, anders, farbe) = (TagBildanalyse.distanz(fa, fa2), TagBildanalyse.distanz(fa, fb), TagBildanalyse.distanz(fa, fc))
        if gleich > 0.001 || anders <= gleich + 0.001 || farbe <= gleich + 0.001 { f.append("Abstände gleich \(gleich), Schachbrett \(anders), grün \(farbe)") }
        if TagBildanalyse.distanz(fa, fb) != TagBildanalyse.distanz(fb, fa) { f.append("Abstand nicht symmetrisch") }
        // BLOB: 768 × 4 Byte, Rundlauf, auch bei versetzt im Speicher liegendem Ausschnitt; falsche Längen
        let blob = TagBildanalyse.blob(fa)
        if blob.count != 3072 || TagBildanalyse.vektor(blob: blob) != fa { f.append("BLOB-Rundlauf: \(blob.count) Byte") }
        let versetzt = (Data([7, 7, 7]) + blob).dropFirst(3)
        if TagBildanalyse.vektor(blob: versetzt) != fa { f.append("Rundlauf mit versetztem Ausschnitt schlägt fehl") }
        if !TagBildanalyse.vektor(blob: Data([1, 2, 3])).isEmpty || !TagBildanalyse.vektor(blob: Data()).isEmpty { f.append("falsche Länge ergibt Werte") }
        if TagBildanalyse.distanz([1, 2], [1]) != .infinity || TagBildanalyse.distanz([], []) != .infinity { f.append("Abstand bei falscher Länge ist nicht unendlich") }
        // Abstand = Vision-Abstand
        if let o = visionPrints(a, b) {
            var visionAbstand: Float = 0
            if (try? o.0.computeDistance(&visionAbstand, to: o.1)) != nil, abs(visionAbstand - anders) > 0.001 { f.append("eigener Abstand \(anders) ≠ Vision \(visionAbstand)") }
        }
        tagsMessung(String(format: "Feature Print 96×96: erster Aufruf %.0f ms; Abstände gleich %.4f, Schachbrett %.3f, grün %.3f", ms, gleich, anders, farbe))
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    private static func visionPrints(_ a: CGImage, _ b: CGImage) -> (VNFeaturePrintObservation, VNFeaturePrintObservation)? {
        func druck(_ bild: CGImage) -> VNFeaturePrintObservation? {
            let anfrage = VNGenerateImageFeaturePrintRequest()
            anfrage.revision = TagBildanalyse.featurePrintRevision
            guard (try? VNImageRequestHandler(cgImage: bild, options: [:]).perform([anfrage])) != nil else { return nil }
            return anfrage.results?.first
        }
        guard let x = druck(a), let y = druck(b) else { return nil }
        return (x, y)
    }

    // MARK: Pflege (Bild)

    private static func tagsBildPflegePruefung(_ u: TagsUmgebung) async -> String? {
        guard let rotBlau = tagsHaelften((220, 30, 30), (30, 80, 200)), TagBildanalyse.featurePrint(rotBlau) != nil else { return ueberspringe("Vision liefert hier keinen Feature Print") }
        var f: [String] = []
        let (a, d, sicht) = (u.a, u.d, u.sicht)
        let vo = u.ordner.appendingPathComponent(".vorschau", isDirectory: true)
        try? FileManager.default.createDirectory(at: vo, withIntermediateDirectories: true)
        func karte(_ name: String, endung: String = "png", tags: String = "", bild: CGImage?, vorschau: Bool = true) async -> Int {
            let id = await a.semantikTestKarte(name: name, endung: endung, tags: tags, text: "")
            if vorschau {
                if let bild { _ = tagsSchreibePNG(bild, nach: vo.appendingPathComponent("\(id).png")) }
                await a.setzeVorschau(id, "\(id).png")
            }
            return id
        }
        let kopieAnzeige = await karte("Kopie.png", tags: "Urlaub", bild: rotBlau)
        let original = await karte("Original.png", bild: rotBlau)
        let schwarz = await karte("Schwarz.png", bild: tagsFlaeche((8, 8, 8)))
        let dokument = await karte("Dokument.pdf", endung: "pdf", bild: rotBlau)            // Vorschau da, aber kein Foto → nicht Sache der Bildstufe
        let ohneVorschau = await karte("Ohne.png", bild: nil, vorschau: false)
        let kaputt = await karte("Kaputt.png", bild: nil)                                     // Vorschau eingetragen, Datei fehlt
        let muell = await karte("Muell.png", bild: nil)
        try? Data("kein Bild".utf8).write(to: vo.appendingPathComponent("\(muell).png"))     // Vorschau eingetragen, Datei ist kein Bild
        let t0 = DispatchTime.now().uptimeNanoseconds
        await d.starteTagPflege(pause: .zero)
        await d.warteAufPflege()
        let ms = semantikMs(t0)
        let (richtig, vergeblich) = ([kopieAnzeige, original, schwarz].sorted(), [kaputt, muell])
        let stand = sicht.lies("SELECT eintrag_id FROM tag_analysestand WHERE quelle='bild' ORDER BY eintrag_id") { $0.ganz(0) }
        if stand != richtig { f.append("analysiert: \(stand), erwartet \(richtig) (nicht: Dokument \(dokument), ohne Vorschau \(ohneVorschau), kaputt \(vergeblich))") }
        let vektoren = sicht.lies("SELECT eintrag_id, length(vektor), revision FROM tag_bildvektor ORDER BY eintrag_id") { ($0.ganz(0), $0.ganz(1), $0.ganz(2)) }
        if vektoren.map({ $0.0 }) != richtig || vektoren.contains(where: { $0.1 != 3072 || $0.2 != TagAnalyse.vektorRevision }) { f.append("Vektoren: \(vektoren)") }
        if tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle<>'bild'") != 0 { f.append("andere Stufen liefen mit") }
        if await d.laeuft { f.append("Analyse läuft nach dem Ende weiter (kaputte Vorschau blockiert?)") }
        let fo = await d.fortschritt()
        if fo.bild != TagFortschritt.Teil(erledigt: 3, gesamt: 5) || fo.text != TagFortschritt.Teil(erledigt: 0, gesamt: 0) { f.append("Fortschritt: \(fo)") }
        // Vorschläge: Farben (rot/blau), Tag der ähnlichen Karte (Urlaub), schwarz
        let v = await d.vorschlaege(fuer: original)
        let farbenOriginal = Set(v.filter { $0.quelle == "farbe" }.map { $0.tag })
        if farbenOriginal != ["rot", "blau"] { f.append("Farb-Vorschläge der Hälften-Karte: \(farbenOriginal)") }
        if !v.contains(where: { $0.tag == "Urlaub" && $0.quelle == "aehnlich" }) { f.append("Tag der identischen Karte fehlt: \(v.map { "\($0.tag)(\($0.quelle))" })") }
        if v.contains(where: { !["bild", "farbe", "aehnlich"].contains($0.quelle) }) { f.append("fremde Quelle: \(v.map { $0.quelle })") }
        if !(await d.vorschlaege(fuer: schwarz)).contains(where: { $0.tag == "schwarz" }) { f.append("schwarze Karte ohne Tag „schwarz“") }
        if (await d.vorschlaege(fuer: dokument)).contains(where: { $0.quelle != "aehnlich" }) { f.append("Dokumentkarte wurde analysiert") }
        let aehnlich = await d.aehnlicheKarten(zu: original)
        if aehnlich.first != kopieAnzeige || aehnlich.contains(original) || !Set(aehnlich).isSubset(of: [kopieAnzeige, schwarz]) { f.append("ähnliche Karten: \(aehnlich)") }
        // Nichts ändert die Karten selbst
        let (tagsOriginal, tagsKopie) = (await a.tagsVon(original), await a.tagsVon(kopieAnzeige))
        if tagsOriginal != "" || tagsKopie != "Urlaub" { f.append("Tags der Karten wurden verändert") }
        // Unverändert → kein erneutes Rechnen; Datei geändert → neu
        let stempel = { sicht.lies("SELECT berechnet FROM tag_analysestand WHERE quelle='bild' AND eintrag_id=?", [.ganz(original)]) { $0.komma(0) }.first }
        let vorher = stempel()
        await d.aktualisiere(karte: original)
        if stempel() != vorher { f.append("aktualisiere ohne Änderung hat neu gerechnet") }
        let vektorAlt = await a.tagsVektor(original)?.vektor
        if let gruen = tagsFlaeche((30, 160, 60)) { _ = tagsSchreibePNG(gruen, nach: vo.appendingPathComponent("\(original).png")) }
        sicht.schreibe("UPDATE eintrag SET datei_geaendert=5 WHERE id=?", [.ganz(original)])
        let offenVorher = await a.tagsOffene(stufe: "bild", signatur: TagAnalyse.signaturBild, limit: 20, ohne: []).map { $0.id }
        await d.aktualisiere(karte: original)
        let offenNachher = await a.tagsOffene(stufe: "bild", signatur: TagAnalyse.signaturBild, limit: 20, ohne: [kaputt, muell]).map { $0.id }
        if !offenVorher.contains(original) || offenNachher.contains(original) { f.append("Warteschlange nach Dateiänderung: vorher \(offenVorher), nachher \(offenNachher)") }
        let neu = Set((await d.vorschlaege(fuer: original)).filter { $0.quelle == "farbe" }.map { $0.tag })
        if neu != ["grün"] { f.append("Farb-Vorschläge nach neuem Bild: \(neu)") }
        if await a.tagsVektor(original)?.vektor == vektorAlt { f.append("Vektor nach neuem Bild unverändert") }
        // Aus: unsichtbar, Daten bleiben
        await d.setzeAktiv(.bild, false)
        let (leer, leerAehnlich) = (await d.vorschlaege(fuer: original), await d.aehnlicheKarten(zu: original))
        if !leer.isEmpty || !leerAehnlich.isEmpty || tagsZahl(sicht, "SELECT COUNT(*) FROM tag_bildvektor") != 3 { f.append("nach dem Ausschalten: \(leer.count) Vorschläge, \(leerAehnlich.count) ähnliche, \(tagsZahl(sicht, "SELECT COUNT(*) FROM tag_bildvektor")) Vektoren") }
        if let m = tagsIntegritaet(u.ordner) { f.append(m) }
        tagsMessung(String(format: "Bildstufe: 3 Bilder in %.0f ms (%.0f ms je Bild, mit Vision-Start)", ms, ms / 3))
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Gleichzeitigkeit

    /// Regression: `VNImageRequestHandler.perform` blockiert seinen Thread. Im kooperativen Pool (so viele Threads wie Kerne) legten gleichzeitige
    /// Bildkarten alle Threads lahm, und Vision selbst fand keinen mehr (gemessen: Stillstand). Dazu: Die Häufigkeitstabelle rechnete jeder
    /// gleichzeitige Aufruf von vorn (der Actor gibt bei jedem `await` frei).
    private static func tagsGleichzeitigPruefung(_ u: TagsUmgebung) async -> String? {
        guard let rotBlau = tagsHaelften((220, 30, 30), (30, 80, 200)), TagBildanalyse.featurePrint(rotBlau) != nil else { return ueberspringe("Vision liefert hier keinen Feature Print") }
        var f: [String] = []
        let (a, d, sicht) = (u.a, u.d, u.sicht)
        let vo = u.ordner.appendingPathComponent(".vorschau", isDirectory: true)
        try? FileManager.default.createDirectory(at: vo, withIntermediateDirectories: true)
        let bilder = [rotBlau, tagsSchachbrett(), tagsFlaeche((30, 160, 60))].compactMap { $0 }
        let n = 16
        var ids: [Int] = []
        for i in 0..<n {
            let id = await a.semantikTestKarte(name: "Foto\(i).png", endung: "png", text: TagsTestdaten.alle[i % 4] + " Nr \(i)")
            _ = tagsSchreibePNG(bilder[i % bilder.count], nach: vo.appendingPathComponent("\(id).png"))
            await a.setzeVorschau(id, "\(id).png")
            ids.append(id)
        }
        // Zähler ohne Tabellen: nur die Zahl der bearbeitbaren Karten, nichts angelegt (Text: alle 16, Bild: alle 16)
        let leer = await a.tagsZaehle(stufe: "text", signatur: TagAnalyse.signaturText)
        if leer.erledigt != 0 || leer.moeglich != n || tagsTabellen.contains(where: { tagsTabelleDa(sicht, $0) }) { f.append("Zähler ohne Tabellen: \(leer), Tabellen da: \(tagsTabellen.filter { tagsTabelleDa(sicht, $0) })") }
        // Warteschlange in Stücken über den Zeiger „nach“ (aufsteigend, ohne Wiederholung, ohne Ausschlussliste)
        var gelesen: [Int] = [], zeiger = 0
        while true {
            let stueck = await a.tagsOffene(stufe: "text", signatur: TagAnalyse.signaturText, limit: 5, ohne: [], nach: zeiger).map { $0.id }
            guard let letzte = stueck.last else { break }
            gelesen += stueck; zeiger = letzte
        }
        if gelesen != ids { f.append("Warteschlange mit „nach“: \(gelesen) statt \(ids)") }
        let ausgelassen = await a.tagsOffene(stufe: "text", signatur: TagAnalyse.signaturText, limit: 50, ohne: [ids[0], ids[5]], nach: ids[3]).map { $0.id }
        if ausgelassen != Array(ids[4...]).filter({ $0 != ids[5] }) { f.append("nach + ohne: \(ausgelassen)") }

        let fertig = TagsSammler<Int>()
        let t0 = DispatchTime.now().uptimeNanoseconds
        let lauf = Task { await withTaskGroup(of: Void.self) { g in for id in ids { g.addTask { await d.aktualisiere(karte: id); fertig.add(id) } } } }
        let ende = Date().addingTimeInterval(90)
        while fertig.alle.count < n, Date() < ende { try? await Task.sleep(for: .milliseconds(50)) }
        if fertig.alle.count < n { return "Stillstand: \(fertig.alle.count) von \(n) gleichzeitigen Aktualisierungen nach 90 s fertig (Vision blockiert den Pool?)" }
        await lauf.value
        tagsMessung(String(format: "gleichzeitig: %d Bildkarten (Text und Bild) in %.0f ms", n, semantikMs(t0)))
        let (text, bild) = (tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='text'"), tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='bild'"))
        if text != n || bild != n { f.append("analysiert: Text \(text), Bild \(bild) von \(n)") }
        let berechnungen = await d.haeufigkeitBerechnungen
        if berechnungen != 1 { f.append("Häufigkeit \(berechnungen)-mal berechnet statt einmal") }
        let fo = await d.fortschritt()
        if fo.text != TagFortschritt.Teil(erledigt: n, gesamt: n) || fo.bild != TagFortschritt.Teil(erledigt: n, gesamt: n) { f.append("Fortschritt: \(fo)") }
        // Die Zählung über die Schattentabelle volltext_docsize liefert dasselbe wie der Test über den FTS5-Index selbst.
        let ueberIndex = sicht.lies("SELECT COUNT(*) FROM eintrag e WHERE e.zustand='ok' AND e.kategorie NOT IN ('weblink','ordnerExtern') AND EXISTS(SELECT 1 FROM volltext v WHERE v.rowid=e.id)") { $0.ganz(0) }.first
        if ueberIndex != fo.text.gesamt { f.append("Zählung über volltext_docsize \(fo.text.gesamt) statt \(ueberIndex ?? -1) über volltext") }
        // Nach „alles löschen“ wird die Häufigkeit beim nächsten Gebrauch neu berechnet (genau einmal mehr).
        await d.loescheAlles()
        await d.aktualisiere(karte: ids[0])
        if await d.haeufigkeitBerechnungen != 2 { f.append("Häufigkeit nach loescheAlles: \(await d.haeufigkeitBerechnungen)-mal statt 2-mal berechnet") }
        // Die Hintergrundanalyse meldet Karten gebündelt (Standardtakt 1 s): weit weniger Rückrufe als Karten und Stufen, nichts geht verloren.
        await d.loescheAlles()
        let rufe = TagsSammler<Set<Int>>()
        await d.beobachteKarten { rufe.add($0) }
        await d.starteTagPflege(pause: .zero)
        await d.warteAufPflege()
        await d.beobachteKarten(nil)
        let gemeldet = rufe.alle.reduce(into: Set<Int>()) { $0.formUnion($1) }
        if gemeldet != Set(ids) { f.append("gebündelte Meldung: \(gemeldet.count) von \(n) Karten gemeldet") }
        if rufe.alle.count > 6 || rufe.alle.count < 1 { f.append("gebündelte Meldung: \(rufe.alle.count) Rückrufe für \(2 * n) Karten-Stufen (höchstens 6 erwartet)") }
        if let m = tagsIntegritaet(u.ordner) { f.append(m) }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Migration (Kopie der Bibliothek des Laufs)

    /// Arbeitet an einer KOPIE (`VACUUM INTO`), nie an der Bibliothek des Laufs. Gemeldet werden nur Zahlen. Bei einer Kopie echter Daten
    /// (keine Demo-Bibliothek) wird nur das Schema angelegt und geprüft, nie analysiert.
    private static func tagsMigrationPruefung() async -> String? {
        var f: [String] = []
        let schalterAn = Tagassistent.Stufe.allCases.contains { UserDefaults.standard.bool(forKey: $0.schluessel) }
        if !schalterAn, tagsTabellen.contains(where: { tagsTabelleDa(kontext.db, $0) }) { f.append("Bibliothek des Laufs hat Tabellen des Pakets, obwohl alle Schalter aus sind") }
        let echt = DemoBibliothek.erwarteteZahlen(in: kontext.ort) == nil
        let meldung = await basisTestordner("tags-kopie") { (ordner: URL) async -> String? in
            let ziel = ordner.appendingPathComponent("Fundus.db")
            guard kontext.db.exec("VACUUM INTO '\(ziel.path.replacingOccurrences(of: "'", with: "''"))'") else { return "Kopie nicht angelegt" }
            guard let a = try? testAblage(ziel), let sicht = try? Datenbank(pfad: ziel.path) else { return "Kopie nicht geöffnet" }
            var g: [String] = []
            func stand() -> [Int] {
                let karten = sicht.lies("SELECT COUNT(*), COALESCE(SUM(length(tags)),0), COALESCE(SUM(indiziert),0), COALESCE(SUM(length(kommentar)),0) FROM eintrag") { [$0.ganz(0), $0.ganz(1), $0.ganz(2), $0.ganz(3)] }.first ?? []
                let texte = sicht.lies("SELECT COUNT(*), COALESCE(SUM(length(inhalt)),0) FROM volltext") { [$0.ganz(0), $0.ganz(1)] }.first ?? []
                return karten + texte
            }
            let vorher = zaehlen(sicht), eintragStand = stand(), version = sicht.lies("PRAGMA user_version") { $0.ganz(0) }.first
            let suchVorher = await tagsSuchstand(a)
            if tagsTabellen.contains(where: { tagsTabelleDa(sicht, $0) }) { g.append("Kopie hatte schon Tabellen des Pakets") }
            // 1. Schema anlegen, zweimal (muss wiederholbar sein)
            await a.tagsSchemaSicher(); await a.tagsSchemaSicher()
            if !tagsTabellen.allSatisfy({ tagsTabelleDa(sicht, $0) }) { g.append("Tabellen fehlen nach tagsSchemaSicher") }
            // 2. Nur bei der Demo-Bibliothek: ein paar Karten wirklich analysieren (Text und Bild, begrenzt)
            var text = 0, bild = 0
            if !echt {
                let suite = ordner.appendingPathComponent("tags-einstellungen").path
                guard let einstellungen = UserDefaults(suiteName: suite) else { return "Einstellungen nicht angelegt" }
                defer { einstellungen.removePersistentDomain(forName: suite) }
                einstellungen.set(true, forKey: Tagassistent.schluesselText); einstellungen.set(true, forKey: Tagassistent.schluesselBild)
                let d = Tagassistent(ablage: a, einstellungen: einstellungen, vorschauOrdner: kontext.ort.appendingPathComponent(".vorschau", isDirectory: true),
                                     kiBeschreibung: { _ in nil }, kiZustand: { .nichtVerfuegbar(grund: "Test") }, pausenGrund: { nil }, pausenIntervall: .milliseconds(5))
                let schalter = TagsKasten(einstellungen)
                // Erst höchstens 20 Karten Text, dann höchstens 10 Bilder: Der Rückruf schaltet die Stufe nach der letzten erlaubten Karte aus.
                for (stufe, grenze) in [(Tagassistent.Stufe.text, 20), (Tagassistent.Stufe.bild, 10)] {
                    for s in Tagassistent.Stufe.allCases { einstellungen.set(s == stufe, forKey: s.schluessel) }
                    let gezaehlt = TagsSammler<Int>()
                    await d.beobachteKarten(takt: .zero) { ids in
                        ids.forEach { _ in gezaehlt.add(1) }
                        if gezaehlt.alle.count == grenze { schalter.wert.set(false, forKey: stufe.schluessel) }
                    }
                    await d.starteTagPflege(pause: .zero)
                    await d.warteAufPflege()
                }
                await d.beobachteKarten(nil)
                text = tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='text'")
                bild = tagsZahl(sicht, "SELECT COUNT(*) FROM tag_analysestand WHERE quelle='bild'")
                if text > 20 || bild > 10 { g.append("mehr als die erlaubten Karten analysiert: Text \(text), Bild \(bild)") }
                let ids = sicht.lies("SELECT eintrag_id FROM tag_analysestand LIMIT 5") { $0.ganz(0) }
                for id in ids { _ = await d.vorschlaege(fuer: id); _ = await d.beschreibung(fuer: id) }
                await d.loescheAlles()
                if tagsTabellen.contains(where: { tagsZahl(sicht, "SELECT COUNT(*) FROM \($0)") != 0 }) { g.append("loescheAlles lässt Zeilen übrig") }
            }
            // 3. Nichts an den Karten hat sich verändert
            if zaehlen(sicht) != vorher { g.append("Zahlen der Kopie haben sich geändert: \(zaehlen(sicht)) statt \(vorher)") }
            if stand() != eintragStand { g.append("Tags, Kommentare, indiziert oder Volltext haben sich geändert: \(stand()) statt \(eintragStand)") }
            if sicht.lies("PRAGMA user_version", [], { $0.ganz(0) }).first != version { g.append("user_version hat sich geändert") }
            if await tagsSuchstand(a) != suchVorher { g.append("Volltextsuche hat sich verändert") }
            if let m = tagsIntegritaet(ordner) { g.append(m) }
            tagsMessung("Migration (Kopie der Bibliothek des Laufs): \(vorher["eintraege"] ?? 0) Karten; \(echt ? "echte Bibliothek: nur Schema, keine Analyse" : "Demo-Bibliothek: \(text) Karten Text und \(bild) Bild analysiert, wieder gelöscht"); Tabellen angelegt \(tagsTabellen.allSatisfy { tagsTabelleDa(sicht, $0) }); integrity_check \(g.contains { $0.hasPrefix("integrity_check") } ? "FEHLER" : "ok")")
            return g.isEmpty ? nil : g.joined(separator: "; ")
        }
        if let meldung { f.append(meldung) }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }
}
#endif
