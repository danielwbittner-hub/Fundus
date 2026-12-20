#if DEBUG
import AppKit

/// `-FundusFoto /pfad/bild.png`: zeichnet den Inhalt des Hauptfensters im Prozess in eine PNG-Datei – für gesperrte oder
/// schlafende Bildschirme, auf denen `screencapture` kein Fenster liefert (dev-run.sh Exit 8). Das Bild entsteht, bevor das
/// Bereit-Signal gesetzt wird; dev-run.sh braucht dann kein `--out`.
/// **Nur zusammen mit `-FundusOhneGlas YES` aussagekräftig:** Liquid Glass zeichnet dieser Weg gar nicht – Kopfleiste, Seitenleiste,
/// Dock und Mini-Karte fehlen im Bild ganz. Mit Material-Fallback stimmt die Aufnahme bis auf Fensterrahmen und Unschärfe der
/// Paneele mit einer echten Aufnahme überein (Layout, Farben, Schrift, Bilder). Das Schreibziel prüft `Entwicklung.pruefeDatei`
/// (nur *.png in einem Testordner).
@MainActor
enum DemoFoto {
    static func schreibe(nach pfad: String) {
        guard let ansicht = Entwicklung.hauptFenster()?.contentView,
              let rep = ansicht.bitmapImageRepForCachingDisplay(in: ansicht.bounds) else {
            Entwicklung.warne("-FundusFoto: kein Hauptfenster zum Zeichnen"); return
        }
        ansicht.cacheDisplay(in: ansicht.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]), (try? png.write(to: URL(fileURLWithPath: pfad))) != nil else {
            Entwicklung.warne("-FundusFoto: PNG nicht geschrieben (\(pfad))"); return
        }
        Entwicklung.logge("Foto: \(pfad) (\(rep.pixelsWide)×\(rep.pixelsHigh) px)")
    }
}
#endif
