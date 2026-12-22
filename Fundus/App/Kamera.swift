import SwiftUI

/// Die Kamera der Leinwand: Zoom und Schwenk (Bildschirm = Leinwand · zoom + schwenk). Sie steht bewusst NICHT im `AppModell`: Jede
/// Karte beobachtet `app` und würde bei jedem Schwenk- und Zoomschritt neu ausgewertet (bei Tausenden Karten ein Hänger je Schritt).
/// `AppModell.zoom` und `.schwenk` leiten hierher weiter; wer die Kamera zeichnet, liest sie über `KameraLeser`.
@MainActor
final class Kamera: ObservableObject {
    @Published var zoom: Double = 1
    @Published var schwenk: CGSize = .zero
}

/// Packt den Körper einer Ansicht, die Zoom oder Schwenk zeichnet (Leinwand, Verbindungen, Mini-Karte, Zoom-Zahl): nur dieser Teilbaum
/// wertet bei jeder Kamerabewegung neu aus, alle übrigen Ansichten bleiben unberührt. Er wertet auch bei jeder Änderung von `app` neu
/// aus (die umschließende Ansicht beobachtet `app`), ersetzt also den bisherigen Zustand nur um die Kamera.
/// REGEL: Zoom und Schwenk vor jeder später laufenden Closure (`GeometryReader`, `Canvas`, `ForEach`) in Konstanten lesen und darin
/// diese verwenden. Liest die Closure sie erst selbst über `app`, hält SwiftUI sie für unverändert und zeichnet den alten Stand weiter.
/// Ohne Umgebungsobjekt `Kamera`: `app.kamera` kommt aus dem vorhandenen `AppModell` (Export und Selbsttests setzen nur `app`).
struct KameraLeser<Inhalt: View>: View {
    @EnvironmentObject private var app: AppModell
    private let inhalt: () -> Inhalt

    init(@ViewBuilder _ inhalt: @escaping () -> Inhalt) { self.inhalt = inhalt }

    var body: some View { Beobachter(kamera: app.kamera, inhalt: inhalt) }

    private struct Beobachter: View {
        @ObservedObject var kamera: Kamera
        let inhalt: () -> Inhalt
        var body: some View { inhalt() }
    }
}

/// Text und Treffer der Schnellsuche (⌘K). Wie die Kamera ein eigenes Objekt: Jeder Anschlag ändert Text und Treffer, und im `AppModell`
/// ließe das alle Karten der Leinwand dahinter neu auswerten. `AppModell.paletteText` usw. leiten hierher weiter; nur die Schnellsuche
/// beobachtet das Objekt.
@MainActor
final class PaletteSuche: ObservableObject {
    @Published var text = ""
    @Published var treffer: [GlobalTreffer] = []
    @Published var bedeutung: [GlobalTreffer] = []
}
