import SwiftUI

/// Die Sheets der Hauptansicht und der Wurzel: Tastaturbefehle, Reparatur, Link, Haftung und Hilfe. Alle bauen auf `SheetRahmen`
/// (Kopf, scrollbarer Inhalt, Fuß) und den Knopf- und Feldstilen aus `Formulare.swift`; der Gesundheits-Check steht in
/// `GesundheitsPanel.swift`. Return löst die Hauptaktion aus (`.defaultAction`), Esc bricht ab (`.cancelAction`).

// MARK: - Tastaturbefehle

/// Übersicht aller Tastaturbefehle – jedes Kürzel ist per Klick neu belegbar.
struct KuerzelUebersicht: View {
    @EnvironmentObject var app: AppModell
    @EnvironmentObject var kuerzel: Tastenkuerzel

    var body: some View {
        SheetRahmen(symbol: "keyboard", titel: "Tastaturbefehle", untertitel: "Klick auf ein Kürzel → neue Taste drücken") {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                ForEach(Werkzeugbefehl.gruppen, id: \.self) { gruppe in
                    let befehle = Werkzeugbefehl.allCases.filter { $0.gruppe == gruppe }
                    if !befehle.isEmpty {
                        VStack(alignment: .leading, spacing: Design.abstand.xs) {
                            AbschnittsKopf(titel: gruppe).padding(.leading, Design.abstand.s)
                            ForEach(befehle) { b in zeile(b) }
                        }
                    }
                }
                // Maus- und Trackpad-Gesten (nicht einzeln belegbar).
                VStack(alignment: .leading, spacing: Design.abstand.xs) {
                    AbschnittsKopf(titel: "Maus & Trackpad").padding(.leading, Design.abstand.s)
                    gesteZeile("hand.draw", "Leinwand schwenken", "Leertaste halten + ziehen")
                    gesteZeile("rectangle.dashed", "Bereich verschieben", "⌥ (Option) halten + ziehen")
                    gesteZeile("plus.magnifyingglass", "Zoomen", "⌘ + Scrollrad")
                    gesteZeile("lasso", "Mehrfachauswahl", "⇧ + klicken · leere Fläche ziehen")
                    gesteZeile("checkmark.circle", "Alles auswählen", "⌘A")
                    gesteZeile("eye", "Schnellvorschau (QuickLook)", "Leertaste antippen (Karte gewählt)")
                }
                // Feste Menübefehle (nicht belegbar).
                VStack(alignment: .leading, spacing: Design.abstand.xs) {
                    AbschnittsKopf(titel: "Weitere Befehle (fest)").padding(.leading, Design.abstand.s)
                    ForEach(FesteKuerzel.menue, id: \.titel) { gesteZeile($0.symbol, $0.titel, $0.kuerzel.anzeige) }
                    gesteZeile("tray.and.arrow.down", "Schnellablage aus Mail, Safari, Chrome (in den Einstellungen)", Schnellablage.anzeige)
                }
                // Feste Tasten der Präsentation (nicht belegbar; „?“ zeigt sie dort auch).
                VStack(alignment: .leading, spacing: Design.abstand.xs) {
                    AbschnittsKopf(titel: "Während der Präsentation").padding(.leading, Design.abstand.s)
                    gesteZeile("arrow.right", "Nächste Folie", "→ ↓ Leertaste · Klick")
                    gesteZeile("arrow.left", "Vorige Folie", "← ↑ ⇧ Leertaste ⌫")
                    gesteZeile("backward.end", "Erste · letzte Folie", "Pos 1 · Ende")
                    gesteZeile("number", "Zu Folie springen", "Zahl + ↩")
                    gesteZeile("rectangle.fill", "Bild schwarz", "B")
                    gesteZeile("questionmark.circle", "Tastenübersicht", "?")
                    gesteZeile("escape", "Beenden", "Esc · ⌘W")
                }
            }
        } fuss: {
            Button("Alle auf Standard zurücksetzen") { kuerzel.allesZuruecksetzen(); kuerzel.aufnahme = nil }
                .buttonStyle(.fundus(.sekundaer, groesse: .klein))
            Spacer()
            Button("Fertig") { kuerzel.aufnahme = nil; app.zeigeKuerzel = false }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 460, height: 560)
        .onDisappear { kuerzel.aufnahme = nil }
    }

    /// Informationszeile für eine Maus-/Trackpad-Geste (nicht belegbar).
    private func gesteZeile(_ symbol: String, _ titel: String, _ geste: String) -> some View {
        HStack(spacing: Design.abstand.m) {
            Image(systemName: symbol).font(Design.schrift.text).foregroundStyle(Design.text.sekundaer).frame(width: 22)
            Text(titel).font(Design.schrift.text).foregroundStyle(Design.text.primaer)
            Spacer(minLength: Design.abstand.s)
            Text(geste).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
        }
        .padding(.horizontal, Design.abstand.s).padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func zeile(_ b: Werkzeugbefehl) -> some View {
        let aktiv = kuerzel.aufnahme == b
        let k = kuerzel.kuerzel(b)
        return HStack(spacing: Design.abstand.m) {
            Image(systemName: b.symbol).font(Design.schrift.text).foregroundStyle(Design.text.sekundaer).frame(width: 22)
            Text(b.titel).font(Design.schrift.text).foregroundStyle(Design.text.primaer)
            Spacer(minLength: Design.abstand.s)
            if kuerzel.istEigen(b) {
                IconKnopf(symbol: "arrow.counterclockwise", titel: "Auf Standard zurücksetzen", groesse: .klein) {
                    kuerzel.zuruecksetzen(b)
                }
            }
            Button { kuerzel.aufnahme = aktiv ? nil : b } label: {
                Tastenkappe(text: aktiv ? "Taste drücken … (Esc bricht ab)" : k.anzeige, aufnahme: aktiv, belegt: k.belegt)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(b.titel): \(k.belegt ? k.anzeige : "nicht belegt")")
            .accessibilityHint("Aktivieren, dann die neue Taste drücken")
        }
        .padding(.horizontal, Design.abstand.s).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous)
            .fill(aktiv ? Design.akzentTint : Color.clear))
        .hoverAnimation(value: aktiv)
    }
}

/// Anzeige eines Kürzels als Tastenkappe; bei der Aufnahme in Akzent-Füllung.
private struct Tastenkappe: View {
    let text: String
    let aufnahme: Bool
    let belegt: Bool
    @State private var hover = false

    var body: some View {
        let form = RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous)
        Text(text)
            .font(Design.schrift.klein.weight(.semibold))
            .foregroundStyle(aufnahme ? Design.text.aufFuellung : (belegt || hover ? Design.text.primaer : Design.text.sekundaer))
            .frame(minWidth: 56)
            .padding(.horizontal, Design.abstand.m - 2).padding(.vertical, 4)
            .background(form.fill(aufnahme ? Design.akzentFuellung : (hover ? Design.druckFlaeche : Design.hoverFlaeche)))
            .overlay { if !aufnahme { form.strokeBorder(Design.kontur) } }
            .onHover { hover = $0 }
            .hoverAnimation(value: hover)
            .hoverAnimation(value: aufnahme)
    }
}

// MARK: - Reparatur

/// Panel für defekte Verknüpfungen: Sammel-Relink per Ordnersuche oder einzeln.
struct ReparaturPanel: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        SheetRahmen(symbol: "bandage", titel: "Verknüpfungen reparieren",
                    untertitel: app.defekteEintraege.isEmpty ? nil : "\(app.defekteEintraege.count) Karte(n) zeigen auf fehlende Dateien.") {
            if let m = app.reparaturMeldung {
                Chip(m, stil: .akzent)
                    .task(id: m) { AccessibilityNotification.Announcement(m).post() }   // VoiceOver sagt das Ergebnis an – der Chip erscheint ohne Fokus
            }
        } inhalt: {
            if app.defekteEintraege.isEmpty {
                LeerZustand(symbole: ["checkmark.seal"], titel: "Alle Verknüpfungen sind in Ordnung",
                            hinweis: "Keine Karte zeigt auf eine fehlende Datei.", groesse: .kompakt, ton: Design.status.ok)
                    .frame(maxWidth: .infinity).padding(.vertical, Design.abstand.xl)
            } else {
                VStack(alignment: .leading, spacing: Design.abstand.l) {
                    Button {
                        app.waehleReparaturOrdner()
                    } label: {
                        Label("Ordner wählen und automatisch neu verknüpfen …", systemImage: "folder.badge.gearshape")
                    }
                    .buttonStyle(.fundus(.sekundaer))

                    VStack(spacing: 0) {
                        ForEach(Array(app.defekteEintraege.enumerated()), id: \.element.id) { i, e in
                            if i > 0 { Trenner() }
                            ProblemZeile(symbol: "doc.badge.ellipsis", titel: e.name, unter: e.pfad) {
                                Button("Datei wählen …") {
                                    if let url = Dateiauswahl.datei() { app.neuVerknuepfe(e, mit: url) }
                                }
                                .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                            }
                        }
                    }
                    .insetFlaeche()
                }
            }
        } fuss: {
            Spacer()
            Button("Fertig") { app.zeigeReparatur = false }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 520, height: 480)
    }
}

// MARK: - Link

/// Eingabe-Sheet für einen Website-Link (neu oder bearbeiten).
struct LinkEingabe: View {
    @EnvironmentObject var app: AppModell

    private var adresseLeer: Bool { app.linkEntwurfAdresse.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        SheetRahmen(symbol: "globe", titel: app.linkBearbeiteID == nil ? "Website-Link hinterlegen" : "Link bearbeiten") {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                feld("Adresse") {
                    FundusTextFeld(platzhalter: "example.com", text: $app.linkEntwurfAdresse, beschriftung: "Adresse",
                                   autofokus: true, beiEingabe: { app.bestaetigeLinkEingabe() })
                }
                feld("Titel (optional)") {
                    FundusTextFeld(platzhalter: "Wird sonst aus der Adresse übernommen", text: $app.linkEntwurfTitel,
                                   beschriftung: "Titel", beiEingabe: { app.bestaetigeLinkEingabe() })
                }
                feld("Notiz (optional)") {
                    FundusTextEditor(text: $app.linkEntwurfKommentar, beschriftung: "Notiz")
                }
            }
        } fuss: {
            Spacer()
            Button("Abbrechen") { app.linkSheet = false }
                .buttonStyle(.fundus(.sekundaer)).keyboardShortcut(.cancelAction)
            Button(app.linkBearbeiteID == nil ? "Hinzufügen" : "Sichern") { app.bestaetigeLinkEingabe() }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
                .disabled(adresseLeer)
        }
        .frame(width: 440)
    }

    private func feld<Inhalt: View>(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titel).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.text.sekundaer)
            inhalt()
        }
    }
}

// MARK: - Haftung

/// Haftungsausschluss – wird beim allerersten Start gezeigt.
struct HaftungAnsicht: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        SheetRahmen(symbol: "hand.raised", titel: "Willkommen bei FUNDUS", maxHoehe: 320) {
            VStack(alignment: .leading, spacing: Design.abstand.m) {
                absatz("FUNDUS hilft, Dokumente zu sammeln, zu verknüpfen und für die Freigabe "
                     + "zu ordnen. Die App merkt sich nur den Ort (Pfad) Ihrer Dateien – sie "
                     + "kopiert und verändert die Originale nicht.")
                absatz("Bereitstellung ohne Gewähr: FUNDUS wird „wie besehen“ bereitgestellt, "
                     + "ohne jede ausdrückliche oder stillschweigende Zusicherung. Die Nutzung "
                     + "erfolgt auf eigene Verantwortung.")
                absatz("Keine Haftung für Datenverlust: Für den Verlust, die Beschädigung oder "
                     + "die fehlerhafte Verknüpfung von Daten wird keine Haftung übernommen. "
                     + "Sichern Sie Ihre Originaldateien und die Bibliothek regelmäßig selbst – "
                     + "am besten zusätzlich auf einem externen oder Netz-Laufwerk.")
                absatz("Verantwortung für Inhalte: Für die abgelegten Dokumente, erteilte "
                     + "Freigaben und deren Weitergabe sind allein Sie verantwortlich. Prüfen "
                     + "Sie Freigaben stets eigenständig, bevor Sie darauf vertrauen.")
                absatz("Mit „Verstanden“ bestätigen Sie, diesen Hinweis gelesen zu haben.")
            }
        } fuss: {
            Spacer()
            Button("Verstanden") { app.bestaetigeHaftung() }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 520)
        .interactiveDismissDisabled(true)
    }

    private func absatz(_ t: String) -> some View {
        Text(t).font(Design.schrift.text).foregroundStyle(Design.text.primaer)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Hilfe

/// Kurze, einfache Anleitung – erreichbar über das Menü „Hilfe".
struct HilfeAnsicht: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        SheetRahmen(symbol: "questionmark.circle", titel: "FUNDUS – kurze Anleitung", maxHoehe: 440) {
            HStack(spacing: Design.abstand.xs) {
                Button("Neu in FUNDUS \(NeuInVersion.seite)") {
                    app.zeigeHilfe = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.zeigeNeueSeite() }   // erst nach dem Schließen: zwei Sheets zugleich gehen nicht
                }
                Button("Über FUNDUS") { app.zeigeHilfe = false; app.zeigeUeber() }
            }
            .buttonStyle(.fundus(.leise, groesse: .klein))
            .fixedSize()   // sonst bricht der Name um, wenn der Titel Platz braucht
        } inhalt: {
            VStack(alignment: .leading, spacing: Design.abstand.l) {
                hilfe("tray.and.arrow.down", "Dokumente hinzufügen",
                      "Dateien oder Ordner einfach aus dem Finder auf die Leinwand ziehen. "
                    + "Alternativ Ablage → Dateien hinzufügen (⌘O), ⌘V (Zwischenablage) oder der Dienst „An FUNDUS senden“ "
                    + "(Finder-Rechtsklick → Dienste). FUNDUS verweist nur auf den Ort – das "
                    + "Original bleibt, wo es ist.")
                hilfe("hand.draw", "Bewegen & Zoomen",
                      "Mit zwei Fingern auf dem Trackpad wischen schwenkt die Leinwand – ebenso "
                    + "Leertaste halten und ziehen. ⌘ + Scrollrad/Wischen zoomt. Objekte zieht man "
                    + "direkt mit der Maus; ⌥ (Option) halten und ziehen legt eine Kopie an.")
                hilfe("folder", "Mappen & Bereiche",
                      "Eine Mappe (Dock unten oder ⇧⌘O) gruppiert Karten – beim Verschieben "
                    + "wandert der Inhalt mit, ein-/ausklappbar. Ein Bereich (⇧⌘B) rahmt größere "
                    + "Abschnitte und erscheint links in der Seitenleiste „Bereiche“ (einklappbar).")
                hilfe("folder.badge.gearshape", "Finder-Ordner-Karten",
                      "Zieht man einen echten Ordner auf die Leinwand, zeigt die Karte seinen "
                    + "Inhalt. In der Liste öffnet ein Klick das Element direkt, ⌥-Klick zeigt "
                    + "es im Finder. Die Karte selbst wählt und verschiebt man über ihre Titelzeile.")
                hilfe("textformat", "Textfelder & Zettel",
                      "Textfeld (⌘T) für Überschriften und Notizen, farbiger Zettel (⇧⌘T) als "
                    + "Post-it. Doppelklick bearbeitet den Text, die Leiste oben ändert "
                    + "Stil und Farbe.")
                hilfe("tag", "Schlagworte & Symbole",
                      "Ein ausgewähltes Objekt lässt sich mit Schlagworten und einem Symbol "
                    + "versehen (Leiste oben). Ein Klick auf ein Symbol oder Schlagwort filtert "
                    + "die Leinwand danach.")
                hilfe("align.horizontal.center", "Andocken & Ausrichten",
                      "Beim Ziehen rasten Karten an Kanten und Mitten anderer Objekte ein; "
                    + "gestrichelte Hilfslinien zeigen die Ausrichtung. Im Menü „Mehr“ (⋯ oben rechts) "
                    + "schaltet „Andocken & Ausrichten“ das an und aus.")
                hilfe("link", "Verbinden",
                      "Mit „Verbinden“ (⌘U) zwei Objekte nacheinander anklicken – eine "
                    + "beschriftbare Linie entsteht. Esc beendet den Modus.")
                hilfe("magnifyingglass", "Suchen",
                      "Die Suchkapsel oben (⌘K) durchsucht Namen, Inhalte (PDF, OCR, IDML, Office, "
                    + "Ordnerinhalte), Kommentare, Notizzettel und Textfelder über alle Leinwände hinweg. "
                    + "„Auf Leinwand filtern“ blendet nicht passende Karten der aktuellen Leinwand aus.")
                hilfe("tray.full", "Sammlungen, Aktivität & Versionen",
                      "Die Seitenleiste hat drei Abschnitte (⌘1 bis ⌘3). Eine Sammlung ist eine gespeicherte Abfrage über alle "
                    + "Leinwände, etwa „Bilder ohne Schlagwort“; ein Klick auf eine Karte springt dorthin, „Auf Leinwand "
                    + "hervorheben“ dunkelt den Rest ab (Esc beendet das). „Aktivität“ ordnet Karten nach Datum. Gibt es "
                    + "mehrere Fassungen einer Datei (v1, v2, final), zeigt die Leiste oben sie unter „Versionen“.")
                hilfe("play.rectangle", "Präsentation",
                      "Ansicht → Präsentation starten (⌘⌥P) zeigt die Bereiche einer Leinwand der Reihe nach im Vollbild, ⇧⌘⌥P beginnt "
                    + "beim gewählten Bereich. Weiter mit → oder Klick, zurück mit ←, „B“ schwärzt das Bild, „?“ zeigt alle Tasten, "
                    + "Esc beendet. Kommentare, Schlagworte und Dateigrößen der Karten bleiben dabei ausgeblendet.")
                hilfe("square.stack.3d.up", "Mehrere Leinwände",
                      "Oben links je Leinwand ein Reiter; „+“ legt eine neue an. Doppelklick "
                    + "benennt um, das Kontextmenü dupliziert oder löscht.")
                hilfe("rectangle.split.3x1", "Kanban-Boards",
                      "Das „+“ neben den Reitern legt auch ein Board an, auf Wunsch gleich mit Projektordner. Karten zieht man zwischen "
                    + "den Spalten; ihr Kontextmenü setzt Fälligkeit und Labels oder dupliziert sie. Ordner und Dateien lassen sich an "
                    + "Board oder Karte hängen. Ein Weblink aus dem Browser wird beim Ziehen zur neuen Karte oder landet in ihrer Notiz; "
                    + "„Auf anderes Board“ verschiebt eine Karte. „Auf Board setzen“ im Kontextmenü der Leinwand macht aus Dateien, Zetteln und Mappen "
                    + "Karten, und über das Dock liegt ein Board auch auf der Leinwand. Im Board oben rechts „…“: duplizieren, "
                    + "Übersicht als Text kopieren, Termine als Kalenderdatei sichern.")
                hilfe("map", "Übersicht & Export",
                      "Die Mini-Karte unten rechts zeigt alle Objekte und den sichtbaren "
                    + "Ausschnitt – Klick/Ziehen schwenkt. Über das Menü „Mehr“ (⋯ oben rechts) "
                    + "exportierst du Bild, PDF oder ein Paket oder druckst die Leinwand.")
                hilfe("square.and.arrow.up", "HTML-Paket zum Weitergeben",
                      "Ablage → Exportieren → Als HTML-Paket (auch im Menü „…“ oben rechts) legt einen Ordner mit Betrachter an, "
                    + "der in jedem Browser ohne FUNDUS läuft. Den Ordner als Ganzes weitergeben; Kommentare sind nur auf Wunsch dabei.")
                hilfe("brain.head.profile", "Ähnliche Bedeutung & Vorschläge",
                      "Einstellungen → „Intelligenz & Datenschutz“ (zunächst aus): Die Schnellsuche zeigt dann auch Karten mit ähnlicher "
                    + "Bedeutung, der Inspektor schlägt Schlagworte und Farben vor und – ab macOS 26 mit Apple Intelligence – eine "
                    + "Kurzbeschreibung. Alles rechnet auf diesem Mac.")
                hilfe("magnifyingglass.circle", "Spotlight & Kurzbefehle",
                      "Einstellungen → „Spotlight & Kurzbefehle“ (zunächst aus): Karten und Leinwände erscheinen in der Spotlight-Suche, "
                    + "Kurzbefehle und Siri können suchen, Dateien und Links ablegen und Leinwände öffnen.")
                hilfe("arrow.uturn.backward", "Widerrufen",
                      "⌘Z nimmt die letzten Schritte der offenen Leinwand zurück (bis zu 80), ⇧⌘Z stellt sie wieder her – auch Text- und "
                    + "Namensänderungen bei Textfeldern, Mappen und Bereichen. Eine Leinwand oder Sammlung zu löschen fragt vorher nach und lässt sich nicht widerrufen.")
                hilfe("externaldrive", "Sicherung & Sync",
                      "In den Einstellungen (⌘,) ein Backup-Ziel wählen – FUNDUS sichert die "
                    + "Bibliothek regelmäßig und spielt eine Sicherung dort auch wieder zurück. Verschobene Dateien lassen sich über den "
                    + "Gesundheits-Check und „reparieren“ wieder verknüpfen. Liegt die Bibliothek in einer Cloud, öffne sie nie auf zwei "
                    + "Macs gleichzeitig: FUNDUS warnt bei Konfliktkopien und fremder Sperre, gleicht aber nichts ab.")
            }
        } fuss: {
            Text("Tastaturbefehle: Menü „Ansicht“ → Tastaturbefehle (frei belegbar).")
                .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
            Spacer()
            Button("Fertig") { app.zeigeHilfe = false }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 560)
    }

    private func hilfe(_ symbol: String, _ titel: String, _ text: String) -> some View {
        InfoZeile(symbol: symbol, titel: titel, text: text) { EmptyView() }
    }
}

/// Eine Zeile mit Symbol-Kachel, Titel und Text für Hilfe und „Neu in FUNDUS 1.5.1“; `zusatz` (z. B. ein Knopf) steht unter dem Text.
struct InfoZeile<Zusatz: View>: View {
    let symbol: String
    let titel: String
    let text: String
    @ViewBuilder let zusatz: () -> Zusatz

    var body: some View {
        HStack(alignment: .top, spacing: Design.abstand.m) {
            Image(systemName: symbol).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.akzent)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous).fill(Design.akzentTint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(titel).font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                Text(text).font(Design.schrift.text).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
                zusatz()
            }
        }
        .accessibilityElement(children: Zusatz.self == EmptyView.self ? .combine : .contain)   // ein Knopf darin bleibt einzeln erreichbar
    }
}
