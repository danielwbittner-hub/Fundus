import Foundation

/// Die mitgelieferten Sammlungen. Sie stehen nicht in der Datenbank: Wer eine möchte, legt sie mit `Ablage.legeSammlungAn` an.
enum SammlungVorlagen {
    /// Länger als so viele Tage unberührt (Voreinstellung der Vorlage „Lange unberührt“).
    static let unberuehrtTage = 365
    /// „Neu hinzugefügt“ = die letzten so vielen Tage.
    static let neuTage = 30

    static var alle: [SammlungVorlage] {
        [lesezeichen, zuletztHinzugefuegt, ohneTags, bilder, pdfs, fehlendeDateien, unberuehrt()]
    }

    /// Web-Links (Karten der Art „weblink“), also die Lesezeichen im Sinn des Browsers. Das technische Datei-Lesezeichen einer Karte
    /// (Security-Scoped Bookmark) ist eine eigene Bedingung: `.lesezeichenVorhanden`.
    static let lesezeichen = SammlungVorlage(schluessel: "lesezeichen", name: "Lesezeichen", symbol: "bookmark",
                                             abfrage: SammlungAbfrage(.alle, [.init(.kategorie(["weblink"]))]))

    static let zuletztHinzugefuegt = SammlungVorlage(schluessel: "zuletztHinzugefuegt", name: "Neu hinzugefügt", symbol: "clock",
                                                     abfrage: SammlungAbfrage(.alle, [.init(.hinzugefuegt(.innerhalb(tage: neuTage)))]),
                                                     sortierung: .hinzugefuegtNeuZuerst)

    static let ohneTags = SammlungVorlage(schluessel: "ohneTags", name: "Ohne Schlagworte", symbol: "tag.slash",
                                          abfrage: SammlungAbfrage(.alle, [.init(.tagsVorhanden, nicht: true)]))

    static let bilder = SammlungVorlage(schluessel: "bilder", name: "Bilder", symbol: "photo",
                                        abfrage: SammlungAbfrage(.alle, [.init(.kategorie(["bild"]))]))

    static let pdfs = SammlungVorlage(schluessel: "pdfs", name: "PDFs", symbol: "doc.richtext",
                                      abfrage: SammlungAbfrage(.alle, [.init(.kategorie(["pdf"]))]))

    /// Karten, die zuletzt als „defekt“ gespeichert wurden (Datei nicht mehr auffindbar). Der Zustand entsteht beim Prüfen einer geöffneten Leinwand.
    static let fehlendeDateien = SammlungVorlage(schluessel: "fehlendeDateien", name: "Fehlende Dateien", symbol: "exclamationmark.triangle",
                                                 abfrage: SammlungAbfrage(.alle, [.init(.defekt)]))

    /// Karten, deren Änderungs- und Hinzufüge-Datum länger als `tage` Tage zurückliegt; die ältesten zuerst. Karten ohne bekanntes Datum fehlen.
    static func unberuehrt(tage: Int = unberuehrtTage) -> SammlungVorlage {
        SammlungVorlage(schluessel: "unberuehrt", name: tage == 365 ? "Lange unberührt" : "Länger als \(tage) Tage unberührt",
                        symbol: "moon.zzz", abfrage: SammlungAbfrage(.alle, [.init(.aktivitaet(.vor(tage: tage)))]),
                        sortierung: .aeltesteAktivitaetZuerst)
    }
}
