import Foundation
import CoreSpotlight
import UniformTypeIdentifiers
import ImageIO

/// Dünner Aufsatz auf CoreSpotlight: Karten/Leinwände einer Sammlung in den systemweiten Index legen bzw. wieder entfernen.
/// Kein App-Zustand, nur Systemaufrufe (Actor: läuft nie auf dem Haupt-Thread). Was in den Index gelangt, bestimmt allein
/// `suchobjekt` – Titel, Schlagworte, Kurzbeschreibung; nie Volltext, nie Pfade, nie eine `contentURL`.
actor SpotlightIndex {
    /// Der Index der echten App. Selbsttests nehmen eine eigene Instanz mit eigener Wurzel (nie die echte).
    static let gemeinsam = SpotlightIndex(neuaufbau: SpotlightWiederaufbau.gemeinsam)

    /// Domain-Wurzel dieses Index (`fundus`): `entferne(domain: wurzel)` löscht rekursiv alles darunter.
    nonisolated let wurzel: String

    private let index: CSSearchableIndex
    private let neuaufbau: CSSearchableIndexDelegate?

    /// Zähler seit Prozessstart: Der Selbsttest beweist damit, dass bei AUS nichts gesendet wird und Vorschaubilder nur mit Unterschalter.
    private var delegatGesetzt = false
    private(set) var gesendet = 0
    private(set) var vorschauenGesendet = 0

    init(wurzel: String = SpotlightLogik.wurzel, index: CSSearchableIndex = CSSearchableIndex.default(),
         neuaufbau: CSSearchableIndexDelegate? = nil) {
        self.wurzel = wurzel
        self.index = index
        self.neuaufbau = neuaufbau
    }

    nonisolated static var verfuegbar: Bool { CSSearchableIndex.isIndexingAvailable() }

    /// Spotlight bittet FUNDUS (nur solange die App läuft) um einen Neuaufbau, wenn es den Index verloren hat. `indexDelegate` ist WEAK –
    /// darum hält dieser Actor den Delegierten selbst. Nur eingeschaltet, solange Spotlight für eine Sammlung an ist.
    /// Ohne Delegierten (Selbsttests) bleibt der Index unberührt.
    func setzeNeuaufbauAktiv(_ an: Bool) {
        guard let d = neuaufbau, an != delegatGesetzt else { return }       // bei AUS wird der Index nie angefasst
        delegatGesetzt = an
        index.indexDelegate = an ? d : nil
    }

    /// Legt Zeilen in Stücken an (vorhandene Kennungen werden ersetzt, nie doppelt). Bricht bei
    /// `Task.cancel()` zwischen zwei Stücken ab (bei 50 Zeilen mit Miniaturen höchstens etwa 0,2 s Latenz); Fehler werden geworfen
    /// (Aufrufer entscheidet). Stücke mit Miniaturen (2–6 ms je Bild) folgen mit `pause` Abstand, im Energiesparmodus und bei Hitze länger.
    func indexiere(_ zeilen: [SpotlightZeile], sammlung: String, vorschauOrdner: URL?, stueck: Int = 50, pause: Duration = .milliseconds(5)) async throws {
        var start = 0
        while start < zeilen.count {
            try Task.checkCancellation()
            let teil = zeilen[start..<min(start + stueck, zeilen.count)]
            let items = teil.map { Self.suchobjekt($0, sammlung: sammlung, wurzel: wurzel, vorschauOrdner: vorschauOrdner) }
            let mitBild = items.filter { $0.attributeSet.thumbnailData != nil }.count
            try await index.indexSearchableItems(items)
            gesendet += items.count
            vorschauenGesendet += mitBild
            start += stueck
            await Task.yield()
            if mitBild > 0, pause > .zero {
                let p = ProcessInfo.processInfo
                try? await Task.sleep(for: pause * Semantik.pausenFaktor(energiesparmodus: p.isLowPowerModeEnabled, thermisch: p.thermalState))
            }
        }
    }

    func entferne(kennungen: [String]) async throws {
        guard !kennungen.isEmpty else { return }
        try await index.deleteSearchableItems(withIdentifiers: kennungen)
    }

    /// Rekursiv: `<wurzel>.<sammlung>` nimmt auch alle `….b<n>`-Unterdomains mit.
    func entferne(domain: String) async throws {
        try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
    }

    /// Alles, was diese App unter ihrer Wurzel in den Index gelegt hat („Alle FUNDUS-Einträge aus Spotlight entfernen“).
    func entferneAlles() async throws { try await entferne(domain: wurzel) }

    // MARK: Suchobjekt (reine Zusammenstellung – so wird sie getestet, ohne den Index anzufassen)

    /// Baut aus einer Zeile das Objekt, das an Spotlight geht. Bewusst NICHT gesetzt: `contentURL` (Spotlight würde
    /// die Datei selbst verknüpfen/abgleichen), `path`, `textContent` (Volltext), `thumbnailURL`. Die Vorschau (256 px) gibt es nur,
    /// wenn `vorschauOrdner` übergeben wird – der Aufrufer reicht ihn nur bei eingeschaltetem Unterschalter durch.
    nonisolated static func suchobjekt(_ z: SpotlightZeile, sammlung: String, wurzel: String = SpotlightLogik.wurzel,
                                       vorschauOrdner: URL?) -> CSSearchableItem {
        let a = CSSearchableItemAttributeSet(contentType: .item)
        let titel = SpotlightLogik.anzeigetitel(z)
        a.title = titel
        a.displayName = titel
        let beschreibung = SpotlightLogik.beschreibung(z)
        if !beschreibung.isEmpty { a.contentDescription = beschreibung }
        let tags = Eintrag.zerlegeTags(z.tags)
        if !tags.isEmpty { a.keywords = tags }
        a.kind = z.art == .karte ? "FUNDUS-Karte" : "FUNDUS-Leinwand"
        if let name = z.vorschau, let ordner = vorschauOrdner, !name.contains("/") {
            a.thumbnailData = miniatur(url: ordner.appendingPathComponent(name))
        }
        let item = CSSearchableItem(uniqueIdentifier: SpotlightLogik.kennung(z, sammlung: sammlung),
                                    domainIdentifier: SpotlightLogik.domain(z, sammlung: sammlung, wurzel: wurzel),
                                    attributeSet: a)
        item.expirationDate = Date().addingTimeInterval(SpotlightLogik.haltbarkeit)
        return item
    }

    /// Verkleinert eine (große) Vorschau-PNG auf `kante` px und kodiert sie als JPEG auf Weiß
    /// (Transparenz würde sonst schwarz). FUNDUS-Vorschauen sind bis ~1600 px groß – unverkleinert
    /// wäre `thumbnailData` viel zu schwer für den Index.
    nonisolated static func miniatur(url: URL, kante: Int = 256, qualitaet: Double = 0.7) -> Data? {
        guard let quelle = CGImageSourceCreateWithURL(url as CFURL, nil),
              let klein = CGImageSourceCreateThumbnailAtIndex(quelle, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: kante] as CFDictionary),
              let farbraum = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: klein.width, height: klein.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: farbraum,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: klein.width, height: klein.height)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(klein, in: rect)
        guard let flach = ctx.makeImage() else { return nil }
        let daten = NSMutableData()
        guard let ziel = CGImageDestinationCreateWithData(daten, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(ziel, flach,
                                   [kCGImageDestinationLossyCompressionQuality: qualitaet] as CFDictionary)
        return CGImageDestinationFinalize(ziel) ? daten as Data : nil
    }
}
