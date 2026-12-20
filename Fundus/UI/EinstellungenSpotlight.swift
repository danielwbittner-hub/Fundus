import SwiftUI

/// Die Texte der Gruppe „Spotlight & Kurzbefehle“ an einem Ort: Der Selbsttest prüft, dass die Erklärung nennt, was Spotlight bekommt
/// und was nie, und dass der Netz-Hinweis der Kurzbefehle da ist (siehe Werkzeuge/logik/p6-spotlight.md, Kapitel 1 und 9).
enum SpotlightTexte {
    static let fuss = "Beides ist zunächst ausgeschaltet und gilt nur für die geöffnete Bibliothek auf diesem Mac. "
        + "FUNDUS legt die Einträge ausschließlich im Spotlight-Index dieses Macs ab und gibt nichts an Dritte weiter."
    static let ohneSammlung = "Öffne zuerst eine Bibliothek, um die Schalter zu benutzen."

    static let spotlightErklaerung = "Karten und Leinwände erscheinen in der Spotlight-Suche (⌘Leertaste). Ein Klick auf einen Treffer öffnet ihn in FUNDUS."
    static let spotlightFakten: [(symbol: String, text: String)] = [
        ("list.bullet.rectangle", "Übergeben werden Titel, Schlagworte und die Kurzbeschreibung (der Anfang des Kommentars, bis 160 Zeichen) jeder Karte sowie die Namen deiner Leinwände."),
        ("doc.text.magnifyingglass", "Nie übergeben werden der Inhalt der Dokumente (Volltext) und Dateipfade."),
        ("eye", "Spotlight zeigt Treffer im ganzen System, je nach Systemeinstellung auch auf dem Sperrbildschirm. Prüfe, ob Titel, Schlagworte und der Anfang der Kommentare für andere sichtbar sein dürfen."),
        ("internaldrive", "Braucht wenige hundert Byte je Karte, im Spotlight-Index von macOS und nicht in deiner Bibliothek. Einträge, die FUNDUS 90 Tage lang nicht auffrischt, verfallen von selbst."),
        ("trash", "Jederzeit entfernbar: Ausschalten löscht alle Einträge dieser Bibliothek aus Spotlight, der Knopf unten räumt alle Bibliotheken auf."),
    ]
    static let nichtVerfuegbar = "Spotlight lässt auf diesem Mac keine Einträge von FUNDUS zu (Systemeinstellungen, Spotlight). Der Schalter bleibt deshalb gesperrt."

    static let vorschauTitel = "Vorschaubild einbeziehen"
    static let vorschauDetail = "Spotlight zeigt neben jedem Treffer ein kleines Bild der Karte (höchstens 256 px, etwa 16 KB je Karte). "
        + "Das kann lesbare Teile des Dokuments zeigen – lass es aus, wenn dir Titel, Schlagworte und Kommentaranfang genügen. Ein Wechsel baut den Index neu auf. "
        + "Nur zusammen mit „In Spotlight auffindbar machen“ möglich."

    static let kurzbefehlErklaerung = "Kurzbefehle, Siri und Spotlight dürfen dann Aktionen von FUNDUS ausführen: Karten suchen, Dateien und Links ablegen, Leinwände öffnen."
    static let kurzbefehlFakten: [(symbol: String, text: String)] = [
        ("lock.shield", "Eine Suche durchsucht auch Inhalte, gibt aber nur Titel und Leinwand-Name der Treffer zurück, nie den Inhalt selbst."),
        ("network", "Beim Ablegen eines Links lädt FUNDUS Titel und Symbol der Website aus dem Netz, wie beim Anlegen eines Links von Hand."),
        ("square.grid.2x2", "Die Aktionen erscheinen in der Kurzbefehle-App unter „FUNDUS“, soweit macOS sie erkennt. Sie bleiben dort auch bei ausgeschaltetem Schalter sichtbar und antworten dann nur mit einem Hinweis."),
    ]
}

/// Einstellungsgruppe „Spotlight & Kurzbefehle“: macht Karten und Leinwände systemweit auffindbar und gibt Aktionen an Kurzbefehle und Siri.
/// Beide Funktionen sind standardmäßig AUS, gelten je Sammlung und Mac und werden nur über die Fassade `SpotlightDienst` umgeschaltet
/// (die speichert den Wert und baut den Index auf bzw. ab). Der Aufbau folgt `IntelligenzAbschnitt`.
struct SpotlightAbschnitt: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var dienst: SpotlightDienst

    var body: some View {
        EinstellungsAbschnitt(titel: "Spotlight & Kurzbefehle", symbol: "magnifyingglass.circle",
                              fuss: app.bereit ? SpotlightTexte.fuss : SpotlightTexte.fuss + " " + SpotlightTexte.ohneSammlung) {
            IntelligenzFunktion(
                titel: "In Spotlight auffindbar machen",
                erklaerung: SpotlightTexte.spotlightErklaerung,
                fakten: SpotlightTexte.spotlightFakten,
                an: Binding(get: { dienst.spotlightAktiv }, set: { dienst.setzeSpotlightAktiv($0) }),
                sperre: dienst.verfuegbar ? nil : SpotlightTexte.nichtVerfuegbar
            ) {
                IntelligenzStatus(text: dienst.status ?? (dienst.spotlightAktiv ? "Wird aufgebaut …" : "Aus – es wird nichts an Spotlight übergeben."),
                                  fortschritt: nil)
            }
            .disabled(!app.bereit)
            EinstellungsTrenner()
            EinstellungsZeile(titel: SpotlightTexte.vorschauTitel, detail: SpotlightTexte.vorschauDetail) {
                Toggle(SpotlightTexte.vorschauTitel, isOn: Binding(get: { dienst.vorschauenAktiv }, set: { dienst.setzeVorschauenAktiv($0) }))
                    .labelsHidden().toggleStyle(.switch)
            }
            .disabled(!app.bereit || !dienst.spotlightAktiv)
            EinstellungsTrenner()
            EinstellungsAktionen {
                Button("Alle FUNDUS-Einträge aus Spotlight entfernen", role: .destructive) { dienst.loescheAlles() }
                    .buttonStyle(.fundus())
                    .help("Löscht alles, was FUNDUS in Spotlight abgelegt hat, auch von anderen Bibliotheken, und schaltet Spotlight für alle aus. Deine Bibliothek bleibt unberührt.")
                Spacer(minLength: Design.abstand.s)
            }
            EinstellungsTrenner()
            VStack(spacing: 0) {
                IntelligenzFunktion(
                    titel: "Für Kurzbefehle und Siri freigeben",
                    erklaerung: SpotlightTexte.kurzbefehlErklaerung,
                    fakten: SpotlightTexte.kurzbefehlFakten,
                    an: Binding(get: { dienst.intentsAktiv }, set: { dienst.setzeIntentsAktiv($0) })
                ) {
                    IntelligenzStatus(text: dienst.intentsAktiv ? "An – Kurzbefehle und Siri dürfen diese Bibliothek benutzen."
                                                                : "Aus – die Aktionen antworten nur mit einem Hinweis.",
                                      fortschritt: nil)
                }
                .disabled(!app.bereit)
            }
            .id("kurzbefehle")
        }
    }
}
