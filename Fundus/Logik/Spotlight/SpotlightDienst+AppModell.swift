import Foundation
import Combine

// Paket 6: Die App erfüllt den Zugang der Spotlight-Fassade mit Mitgliedern, die `AppModell` schon hat (kein Eingriff in AppModell.swift).
// Der Compiler prüft damit bei jedem Bau, dass die Schnittstelle zur App noch stimmt.
extension AppModell: SpotlightAppZugang {
    /// Karten und Leinwände der App ändern sich (anlegen, löschen, umbenennen, Tags, Kommentare, Rückgängig …): Die Fassade gleicht danach
    /// zeitversetzt ab. Zoom, Schwenken und Auswahl lösen nichts aus; ein Abgleich ohne echte Änderung sendet nichts an Spotlight.
    var aenderungen: AnyPublisher<Void, Never> {
        $eintraege.dropFirst().map { _ in () }.merge(with: $boards.dropFirst().map { _ in () }).eraseToAnyPublisher()
    }
}
