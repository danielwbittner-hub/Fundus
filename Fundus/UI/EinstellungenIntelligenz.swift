import SwiftUI

/// Einstellungsgruppe „Intelligenz & Datenschutz“: Funktionen, die ein Sprachmodell oder Bildanalyse nutzen. Alle sind standardmäßig
/// AUS, laufen ausschließlich auf diesem Mac und erklären an Ort und Stelle, was passiert, was gespeichert wird und wie man es löscht.
/// Eine weitere Funktion ist eine weitere `IntelligenzFunktion` in `body`, getrennt durch `EinstellungsTrenner()`; ihr Zustand
/// wandert in `IntelligenzModell` (`AppModell+Bedeutung.swift`). Die Schlagwort-Vorschläge (drei getrennte Schalter) stehen unten.
struct IntelligenzAbschnitt: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var modell: IntelligenzModell

    var body: some View {
        EinstellungsAbschnitt(titel: "Intelligenz & Datenschutz", symbol: "brain.head.profile",
                              fuss: "Diese Funktionen sind zunächst ausgeschaltet. Sie rechnen nur auf diesem Mac: "
                                  + "FUNDUS sendet keine Inhalte an Dritte und lädt dafür nichts aus dem Netz. Nur „Website-Link“ und die Link-Prüfung im Gesundheits-Check kontaktieren die Websites, die du selbst hinterlegt hast.") {
            bedeutungssuche
            EinstellungsTrenner()
            VStack(spacing: 0) { textVorschlaege }.id("vorschlaege")
            EinstellungsTrenner()
            bildVorschlaege
            EinstellungsTrenner()
            VStack(spacing: 0) { kiBeschreibung }.id("ki")
            EinstellungsTrenner()
            vorschlagAktionen
        }
        .task { await app.aktualisiereSemantikStatus(); await app.aktualisiereTagsStatus() }
    }

    private var bedeutungssuche: some View {
        let fehlt = modell.semantikModellDa == false
        return IntelligenzFunktion(
            titel: "Bedeutungssuche",
            erklaerung: "Findet Karten nach Sinn statt nur nach Wörtern: „Preisangebot Kleidergeschäft“ findet auch ein „Angebot Modehaus“. "
                      + "Die Treffer stehen in der Schnellsuche (⌘K) unter „Ähnliche Bedeutung“; der Leinwand-Filter bleibt unverändert.",
            fakten: [
                ("lock.shield", "Rechnet mit dem in macOS eingebauten Sprachmodell auf diesem Mac."),
                ("internaldrive", "Etwa 4 KB je Karte in der Bibliotheksdatei (1.000 Karten ≈ 4 MB), erfasst im Hintergrund."),
                ("trash", "Jederzeit löschbar: „Alle Bedeutungsdaten löschen“ entfernt sie aus der Bibliothek, die übrige Bibliothek bleibt unberührt. Die Datei wird dadurch erst später kleiner, und ältere Sicherungen behalten die Daten."),
            ],
            an: Binding(get: { modell.semantikAktiv }, set: { app.setzeSemantikAktiv($0) }),
            sperre: fehlt ? "Das Sprachmodell von macOS ist auf diesem Mac nicht installiert. Die Bedeutungssuche steht deshalb nicht zur Verfügung, "
                          + "die Suche arbeitet wie bisher mit Wörtern. FUNDUS lädt das Modell nicht selbst herunter." : nil
        ) {
            if let status = IntelligenzModell.statusText(aktiv: modell.semantikAktiv, modellDa: modell.semantikModellDa, fortschritt: modell.semantikFortschritt) {
                IntelligenzStatus(text: status, fortschritt: modell.semantikAktiv ? modell.semantikFortschritt : nil)
                EinstellungsTrenner()
            }
            EinstellungsAktionen {
                Button("Neu berechnen") { app.semantikNeuBerechnen() }
                    .buttonStyle(.fundus())
                    .disabled(!modell.semantikAktiv || fehlt)
                    .help("Löscht die Bedeutungsdaten und erfasst alle Karten neu – etwa nach einem macOS-Update")
                Spacer(minLength: Design.abstand.s)
                Button("Alle Bedeutungsdaten löschen", role: .destructive) { app.semantikLoeschen() }
                    .buttonStyle(.fundus())
                    .disabled(modell.semantikFortschritt.erfasst == 0 && !modell.semantikFortschritt.laeuft)
                    .help("Entfernt die gespeicherten Bedeutungsdaten aus der Bibliotheksdatei")
            }
        }
    }

    // MARK: Schlagwort-Vorschläge (drei getrennte Schalter, alle aus)

    private var textVorschlaege: some View {
        IntelligenzFunktion(
            titel: "Schlagwort-Vorschläge aus Text",
            erklaerung: "Schlägt für Karten mit Text (PDF, Dokumente, Notizen) passende Schlagworte vor, aus Dateiname und Inhalt. "
                      + "Die Vorschläge stehen im Inspektor der Karte; übernommen wird nur, was du dort mit „+“ bestätigst.",
            fakten: [
                ("lock.shield", "Rechnet auf diesem Mac."),
                ("internaldrive", "Etwa 0,5 KB je Karte in der Bibliotheksdatei; läuft im Hintergrund, pausiert im Energiesparmodus."),
                ("trash", "Löschbar mit „Alle Vorschläge löschen“ ganz unten. Einzelne Vorschläge verwirfst du mit „×“."),
            ],
            an: Binding(get: { modell.tagsText }, set: { app.setzeTagsStufe(.text, $0) })
        ) {
            vorschlagStatus(aktiv: modell.tagsText, teil: modell.tagsFortschritt.text, einheit: "Karten analysiert", leer: "Noch keine Karte mit Text")
        }
    }

    private var bildVorschlaege: some View {
        IntelligenzFunktion(
            titel: "Motive und Farben in Bildern erkennen",
            erklaerung: "Erkennt auf Bildkarten Motive und Hauptfarben mit der Bildanalyse von macOS und schlägt sie als Schlagworte vor. "
                      + "Ähnliche Bilder leihen sich gegenseitig ihre Schlagworte. Ein Farbpunkt im Inspektor setzt auf Wunsch die Objektfarbe.",
            fakten: [
                ("lock.shield", "Die Bilder werden nur auf diesem Mac ausgewertet."),
                ("internaldrive", "Etwa 4 KB je Bild in der Bibliotheksdatei (1.000 Bilder ≈ 4 MB), erfasst im Hintergrund."),
                ("trash", "Löschbar mit „Alle Vorschläge löschen“ ganz unten. Ein Schlagwort ändert sich nie ungefragt."),
            ],
            an: Binding(get: { modell.tagsBild }, set: { app.setzeTagsStufe(.bild, $0) })
        ) {
            vorschlagStatus(aktiv: modell.tagsBild, teil: modell.tagsFortschritt.bild, einheit: "Bildern analysiert", leer: "Noch kein Bild")
        }
    }

    private var kiBeschreibung: some View {
        let grund = modell.tagsKIGrund
        return IntelligenzFunktion(
            titel: "KI-Kurzbeschreibung (Apple Intelligence)",
            erklaerung: "Schreibt zu Karten mit Text eine Kurzbeschreibung in ein bis zwei Sätzen. Sie ist als „KI-generiert – bitte prüfen“ gekennzeichnet "
                      + "und wird nur auf Knopfdruck als Kommentar der Karte übernommen. Nur mit macOS 26 oder neuer und nur, wenn Apple Intelligence verfügbar ist.",
            fakten: [
                ("lock.shield", "Das in macOS eingebaute Sprachmodell rechnet auf diesem Mac."),
                ("internaldrive", "Wenige hundert Byte je Beschreibung; ein paar Sekunden je Karte im Hintergrund, pausiert bei Energiesparmodus und Hitze."),
                ("trash", "Löschbar mit „Alle Vorschläge löschen“ ganz unten. Übernommene Kommentare bleiben, bis du sie änderst."),
            ],
            an: Binding(get: { modell.tagsKI }, set: { app.setzeTagsStufe(.ki, $0) }),
            sperre: grund
        ) {
            vorschlagStatus(aktiv: modell.tagsKI, teil: modell.tagsFortschritt.ki, einheit: "Karten beschrieben", leer: "Noch keine Karte mit genug Text")
        }
    }

    private func vorschlagStatus(aktiv: Bool, teil: TagFortschritt.Teil, einheit: String, leer: String) -> some View {
        let f = modell.tagsFortschritt
        let text = IntelligenzModell.tagsStatusText(aktiv: aktiv, teil: teil, laeuft: f.laeuft, einheit: einheit, leer: leer)
        return IntelligenzStatus(text: text ?? "Aus – es wird nichts analysiert.",
                                 fortschritt: aktiv ? SemantikFortschritt(erfasst: teil.erledigt, gesamt: teil.gesamt, laeuft: f.laeuft) : nil)
    }

    private var vorschlagAktionen: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Alle Vorschläge (Text, Bilder und Kurzbeschreibungen)")
                .font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                .padding(.horizontal, Design.abstand.l).padding(.top, Design.abstand.m)
            vorschlagKnoepfe
        }
    }

    private var vorschlagKnoepfe: some View {
        EinstellungsAktionen {
            Button("Neu berechnen") { app.tagsNeuBerechnen() }
                .buttonStyle(.fundus())
                .disabled(!(modell.tagsText || modell.tagsBild || modell.tagsKI))
                .help("Löscht die berechneten Vorschläge und rechnet alle Karten neu – etwa nach einem macOS-Update")
            Spacer(minLength: Design.abstand.s)
            Button("Alle Vorschläge löschen", role: .destructive) { app.tagsLoeschen() }
                .buttonStyle(.fundus())
                .help("Entfernt alle Vorschläge, verworfene Vorschläge, Kurzbeschreibungen und Bildmerkmale aus der Bibliotheksdatei. Deine Schlagworte und Kommentare bleiben.")
        }
    }
}

/// Eine einschaltbare Funktion: Schalter und Erklärung, darunter, was mit den Daten geschieht (Fakten mit Symbol), optional der
/// Grund, warum sie auf diesem Mac nicht geht (`sperre`: dann lässt sich nur noch ausschalten), und frei Status und Aktionen.
struct IntelligenzFunktion<Zusatz: View>: View {
    let titel: String
    let erklaerung: String
    let fakten: [(symbol: String, text: String)]
    @Binding var an: Bool
    var sperre: String? = nil
    @ViewBuilder let zusatz: () -> Zusatz

    var body: some View {
        EinstellungsZeile(titel: titel, detail: erklaerung) {
            Toggle(titel, isOn: $an)
                .labelsHidden().toggleStyle(.switch)
                .disabled(sperre != nil && !an)   // nach einem macOS-Update ohne Modell muss sich ein eingeschalteter Schalter noch ausschalten lassen
        }
        if let sperre {
            hinweis(sperre)
        }
        EinstellungsTrenner()
        VStack(alignment: .leading, spacing: Design.abstand.s) {
            ForEach(Array(fakten.enumerated()), id: \.offset) { _, f in
                HStack(alignment: .firstTextBaseline, spacing: Design.abstand.m) {
                    Image(systemName: f.symbol).font(Design.schrift.klein.weight(.medium))
                        .foregroundStyle(Design.text.sekundaer).frame(width: 16)
                        .accessibilityHidden(true)
                    Text(f.text).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        EinstellungsTrenner()
        zusatz()
    }

    /// Deutlicher Hinweis in Warnfarbe (Symbol + Text, nie nur Farbe), auf der eigenen Tönung.
    private func hinweis(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Design.abstand.m) {
            Image(systemName: "exclamationmark.triangle.fill").font(Design.schrift.text).foregroundStyle(Design.status.warnung)
                .accessibilityHidden(true)
            Text(text).font(Design.schrift.klein).foregroundStyle(Design.text.primaer)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Design.abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).fill(Design.status.warnung.opacity(0.12)))
        .padding(.horizontal, Design.abstand.l).padding(.bottom, Design.abstand.m)
        .accessibilityElement(children: .combine)
    }
}

/// Statuszeile einer Hintergrundarbeit: Text („12 von 14 Karten erfasst“) und – solange sie läuft oder unvollständig ist – ein Balken.
struct IntelligenzStatus: View {
    let text: String
    let fortschritt: SemantikFortschritt?
    @Environment(\.accessibilityReduceMotion) private var reduziert

    var body: some View {
        VStack(alignment: .leading, spacing: Design.abstand.xs) {
            Text(text).font(Design.schrift.klein.monospacedDigit()).foregroundStyle(Design.text.sekundaer)
            if let f = fortschritt, f.gesamt > 0, f.erfasst < f.gesamt {
                ProgressView(value: Double(f.erfasst), total: Double(f.gesamt))
                    .progressViewStyle(.linear).tint(Design.akzentFuellung)
                    .animation(reduziert ? nil : Design.bewegung.hover, value: f.erfasst)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
}
