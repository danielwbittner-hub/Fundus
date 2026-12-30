import AppKit

/// Hält dekodierte Vorschaubilder und Datei-Icons im Speicher, damit sie beim
/// Rendern (Hover, Ziehen, Canvas-Wechsel) nicht jedes Mal neu von der Platte
/// gelesen und dekodiert werden müssen.
final class VorschauCache {
    static let shared = VorschauCache()

    private let bilder = NSCache<NSString, NSImage>()
    private let icons = NSCache<NSString, NSImage>()

    private init() {
        bilder.countLimit = 1500
        bilder.totalCostLimit = 256 * 1024 * 1024   // nach Pixeln (4 Byte je Pixel): dekodierte Vorschauen sind bis 1024×1280 groß, Tausende wären Gigabyte
    }

    /// Vorschaubild zu einem Dateinamen im `.vorschau/`-Ordner – aus dem Cache,
    /// sonst einmalig laden und merken.
    func bild(ordner: URL, name: String) -> NSImage? {
        let key = name as NSString
        if let vorhanden = bilder.object(forKey: key) { return vorhanden }
        guard let geladen = NSImage(contentsOf: ordner.appendingPathComponent(name)) else { return nil }
        let pixel = geladen.representations.first.map { max($0.pixelsWide, 1) * max($0.pixelsHigh, 1) } ?? Int(geladen.size.width * geladen.size.height * 4)
        bilder.setObject(geladen, forKey: key, cost: pixel * 4)
        return geladen
    }

    /// System-Icon zu einer Datei – pro Endung gecacht (gleiche Typen teilen das Icon).
    func icon(pfad: String) -> NSImage {
        let endung = (pfad as NSString).pathExtension.lowercased()
        let key = (endung.isEmpty ? "∅:" + pfad : "." + endung) as NSString
        if let vorhanden = icons.object(forKey: key) { return vorhanden }
        let erzeugt = NSWorkspace.shared.icon(forFile: pfad)
        icons.setObject(erzeugt, forKey: key)
        return erzeugt
    }

    /// Beim Wechsel der Bibliothek: Derselbe Dateiname meint dann ein anderes Bild.
    func leere() { bilder.removeAllObjects() }

    /// Nach dem Neu-Erzeugen einer Vorschau den alten Cache-Eintrag verwerfen.
    func verwerfe(name: String) {
        bilder.removeObject(forKey: name as NSString)
    }
}
