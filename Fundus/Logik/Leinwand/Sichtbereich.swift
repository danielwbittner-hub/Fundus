import CoreGraphics

/// Sichtbereichs-Auswahl der Leinwand („Culling“): Nur Objekte nahe am sichtbaren Ausschnitt werden als Ansichten erzeugt. Ohne sie wertet
/// jede Kamerabewegung ALLE Karten neu aus – bei einigen hundert Karten steht die Oberfläche dann sekundenlang still.
/// Bildschirm = Leinwand · zoom + schwenk, hier umgekehrt gerechnet. Reine Rechnung, vom Selbsttest geprüft.
enum Sichtbereich {
    /// Der Ausschnitt in Leinwandkoordinaten, je Seite um `rand` × Fenstergröße erweitert (Schatten, Griffe, Schnellleiste und ein
    /// schnelles Schwenken brauchen Vorlauf). `nil` = nicht filtern, alles zeichnen (Fenster ohne Größe, ungültiger Zoom).
    static func ausschnitt(fenster: CGSize, zoom: Double, schwenk: CGSize, rand: Double = 0.5) -> CGRect? {
        guard fenster.width > 1, fenster.height > 1, zoom > 0, zoom.isFinite,
              schwenk.width.isFinite, schwenk.height.isFinite else { return nil }
        let breite = fenster.width / zoom, hoehe = fenster.height / zoom
        return CGRect(x: -schwenk.width / zoom - breite * rand, y: -schwenk.height / zoom - hoehe * rand,
                      width: breite * (1 + 2 * rand), height: hoehe * (1 + 2 * rand))
    }

    /// Soll das Objekt `r` (Leinwandkoordinaten) eine Ansicht bekommen? `nil` = ja (nicht filtern).
    static func beruehrt(_ ausschnitt: CGRect?, _ r: CGRect) -> Bool {
        guard let ausschnitt else { return true }
        return ausschnitt.intersects(r)
    }
}
