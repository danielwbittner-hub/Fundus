import SwiftUI

/// Erste Begrüßung, solange noch kein Datenbank-Ordner gewählt ist. Ruhig und zentriert: Logo, Name, ein Satz, eine Hauptaktion.
/// Der Marken-Verlauf (`Design.marke`) erscheint nur als dünner Indikator unter dem Namen.
/// Bewusst ohne Einblend-Animation: `Wurzel` zeigt die Begrüßung bei jedem normalen Start kurz, bis die Sammlung geöffnet ist.
struct OnboardingView: View {
    @EnvironmentObject var app: AppModell

    var body: some View {
        ZStack {
            Design.leinwand.ignoresSafeArea()
            RasterHintergrund(zoom: 1, schwenk: .zero).ignoresSafeArea()

            VStack(spacing: 0) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().interpolation(.high)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("FUNDUS")
                    .font(Design.schrift.display).foregroundStyle(Design.text.primaer)
                    .padding(.top, Design.abstand.l)
                Text("Dokumente sammeln, verknüpfen und freigeben.")
                    .font(Design.schrift.titel.weight(.regular)).foregroundStyle(Design.text.sekundaer)
                    .padding(.top, Design.abstand.xs)
                Kapsel().fill(Design.marke).frame(width: 40, height: 3)
                    .padding(.top, Design.abstand.l).accessibilityHidden(true)

                Text("Zieh Dokumente auf die Leinwand – sie bleiben an ihrem Ort, FUNDUS merkt "
                     + "sich nur den Pfad und macht den Inhalt durchsuchbar.")
                    .font(Design.schrift.text).foregroundStyle(Design.text.sekundaer)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 440)
                    .padding(.top, Design.abstand.l)

                VStack(spacing: Design.abstand.s) {
                    Button {
                        if let u = Dateiauswahl.neueDatenbank() { Task { await app.legeNeueDatenbankAn(u) } }
                    } label: {
                        Label("Neue Bibliothek anlegen …", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.fundus(.primaer, groesse: .gross))
                    .keyboardShortcut(.defaultAction)

                    Button {
                        if let u = Dateiauswahl.ordner() { Task { await app.waehleOrt(u) } }
                    } label: {
                        Text("… oder eine bestehende Bibliothek öffnen").foregroundStyle(Design.akzent)
                    }
                    .buttonStyle(.fundus(.leise))
                }
                .padding(.top, Design.abstand.xl)

                Text("FUNDUS legt für eine neue Bibliothek einen eigenen Ordner an. " + SyncAnzeige.cloudHinweis)
                    .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 500)
                    .padding(.top, Design.abstand.xl)

                if let f = app.fehler {
                    Text(f).font(Design.schrift.klein).foregroundStyle(Design.status.fehler)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 420)
                        .padding(.top, Design.abstand.m)
                        .task(id: f) { AccessibilityNotification.Announcement(f).post() }   // erscheint ohne Fokus: VoiceOver sagt den Fehler an
                }
            }
            .padding(Design.abstand.xl)
        }
    }
}

/// Einstellungen (⌘,): gruppierte Abschnitte (`EinstellungsAbschnitt`) auf der Leinwandfarbe. Weitere Gruppen – etwa
/// „Sync & Sicherung“ – hängen sich als weiterer Aufruf in `body` ein; „Intelligenz & Datenschutz“ (`IntelligenzAbschnitt`) sammelt
/// die einschaltbaren KI-Funktionen, „Spotlight & Kurzbefehle“ (`SpotlightAbschnitt`) die Systemintegration.
struct EinstellungenView: View {
    @EnvironmentObject var app: AppModell
    @State private var sperrdateiMehr = false
    @AppStorage("rasterStil") private var rasterStil: RasterStil = .punkte

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Design.abstand.xl) {
                    datenbank
                    darstellung.id("darstellung")
                    schriftgroessen
                    indizierung
                    IntelligenzAbschnitt(modell: app.intelligenz).id("intelligenz")
                    SpotlightAbschnitt(dienst: SpotlightDienst.aktuell).id("spotlight")
                    SchnellablageAbschnitt().id("schnellablage")
                    sicherung.id("sync")
                }
                .padding(Design.abstand.xl)
            }
            .onChange(of: app.einstellungenZiel) { _, ziel in springe(zu: ziel, proxy) }   // Fenster schon offen („Neu in FUNDUS 1.5.1“, Sprung zu einer Gruppe)
            .task { try? await Task.sleep(nanoseconds: 300_000_000); springe(zu: app.einstellungenZiel, proxy) }   // Fenster frisch geöffnet: erst nach dem Layout
        }
        .id(app.gestaltung)
        .frame(width: 560, height: 640)
        .background(Design.leinwand)
        .font(Design.schlicht ? Design.font(13) : nil)
        .tint(Design.schalter)
    }

    /// Scrollt zur Gruppe mit dieser `.id` und leert den Wunsch, damit derselbe Sprung später wieder wirkt.
    private func springe(zu ziel: String?, _ proxy: ScrollViewProxy) {
        guard let ziel else { return }
        app.einstellungenZiel = nil
        proxy.scrollTo(ziel, anchor: .top)
    }

    // MARK: Abschnitte

    private var datenbank: some View {
        EinstellungsAbschnitt(titel: "Datenbank", symbol: "cylinder.split.1x2",
                              fuss: "„Neue Bibliothek“ legt am gewählten Ort einen eigenen Ordner mit der Datenbank an.") {
            EinstellungsZeile(titel: "Ordner") { pfad(app.dbOrt) }
            EinstellungsTrenner()
            EinstellungsAktionen {
                Button("Neue Bibliothek anlegen …") {
                    if let u = Dateiauswahl.neueDatenbank() { Task { await app.legeNeueDatenbankAn(u) } }
                }
                .buttonStyle(.fundus())
                Button("Vorhandene öffnen …") {
                    if let u = Dateiauswahl.ordner() { Task { await app.waehleOrt(u) } }
                }
                .buttonStyle(.fundus())
            }
        }
    }

    private var darstellung: some View {
        EinstellungsAbschnitt(titel: "Darstellung", symbol: "circle.lefthalf.filled") {
            EinstellungsZeile(titel: "Erscheinungsbild",
                              detail: "Hell und Dunkel gelten für die ganze App, auch für die schwebenden "
                                    + "Bedien-Paneele. „System“ folgt dem Mac.") {
                SegmentSchalter(titel: "Erscheinungsbild",
                                eintraege: AppModell.Erscheinung.allCases.map { .init(id: $0, titel: $0.titel) },
                                auswahl: Binding(get: { app.erscheinung }, set: { app.erscheinung = $0 }))
            }
            EinstellungsTrenner()
            EinstellungsZeile(titel: "Gestaltung",
                              detail: "„Schlicht“ sieht aus wie dwbkd.de: Papierweiß und Tinte, Space Grotesk, eckig, feine Linien. "
                                    + "Die Farben deiner Mappen, Bereiche und Zettel bleiben.") {
                SegmentSchalter(titel: "Gestaltung",
                                eintraege: Gestaltung.allCases.map { .init(id: $0, titel: $0.titel) },
                                auswahl: Binding(get: { app.gestaltung }, set: { app.gestaltung = $0 }))
            }
            EinstellungsTrenner()
            EinstellungsZeile(titel: "Raster der Leinwand",
                              detail: "Dezentes Hilfsraster hinter den Karten – als Punkte, als feine Linien oder ganz ausgeblendet.") {
                SegmentSchalter(titel: "Raster der Leinwand",
                                eintraege: RasterStil.allCases.map { .init(id: $0, titel: $0.titel) },
                                auswahl: $rasterStil)
            }
        }
    }

    private var schriftgroessen: some View {
        EinstellungsAbschnitt(titel: "Schriftgrößen", symbol: "textformat.size",
                              fuss: "Gilt für alle Leinwände – Notiz-Überschriften H1–H3 und Text sowie die "
                                  + "Beschriftungen auf Karten und Mappen lassen sich einzeln festlegen.") {
            groesseZeile("Textfeld – Text", $app.szText, 10...48)
            EinstellungsTrenner()
            groesseZeile("Textfeld – Überschrift H1", $app.szH1, 14...80)
            EinstellungsTrenner()
            groesseZeile("Textfeld – Überschrift H2", $app.szH2, 12...64)
            EinstellungsTrenner()
            groesseZeile("Textfeld – Überschrift H3", $app.szH3, 11...56)
            EinstellungsTrenner()
            groesseZeile("Ordner-/Mappentitel", $app.szOrdnerTitel, 8...28)
            EinstellungsTrenner()
            groesseZeile("Dateiname", $app.szDateiname, 8...28)
            EinstellungsTrenner()
            groesseZeile("Ordnerinhalt / Pfade", $app.szOrdnerInhalt, 7...22)
            EinstellungsTrenner()
            EinstellungsAktionen {
                Button("Auf Standard zurücksetzen") { app.schriftgroessenZuruecksetzen() }
                    .buttonStyle(.fundus())
            }
        }
    }

    private var indizierung: some View {
        EinstellungsAbschnitt(titel: "Indizierung", symbol: "text.magnifyingglass") {
            EinstellungsZeile(titel: "Gescannte PDFs und Bilder per Texterkennung (OCR) durchsuchbar machen",
                              detail: "Ohne OCR wird nur echter, eingebetteter Text erfasst – der Import ist dann schneller.") {
                Toggle("Texterkennung (OCR)", isOn: $app.ocrAktiv)
                    .labelsHidden().toggleStyle(.switch)
                    .onChange(of: app.ocrAktiv) { _, neu in
                        UserDefaults.standard.set(neu, forKey: "ocrAktiv")
                    }
            }
        }
    }

    private var sicherung: some View {
        EinstellungsAbschnitt(titel: "Sync & Sicherung", symbol: "externaldrive",
                              fuss: "Regulär alle 2 Tage (Datenbank und neu eingefügte Bilder), zusätzlich einmal pro Woche ein "
                                  + "große Sicherung mit Vorschauen – jeweils als eigene, datierte Kopie. "
                                  + "Es bleiben die letzten 10 regulären und 8 großen Sicherungen, ältere werden automatisch gelöscht. "
                                  + "Geprüft wird beim Start und beim Aktivieren.") {
            syncZeilen
            EinstellungsTrenner()
            EinstellungsZeile(titel: "Automatische Sicherung auf ein externes/Netz-Laufwerk") {
                Toggle("Automatische Sicherung", isOn: Binding(get: { app.backupAktiv }, set: { app.setzeBackupAktiv($0) }))
                    .labelsHidden().toggleStyle(.switch)
            }
            EinstellungsTrenner()
            EinstellungsZeile(titel: "Ziel") { pfad(app.backupOrt) }
            EinstellungsTrenner()
            EinstellungsAktionen {
                Button("Ordner wählen …") { app.waehleBackupOrt() }
                    .buttonStyle(.fundus())
                Spacer(minLength: Design.abstand.s)
                Button("Jetzt sichern") { app.sichereJetzt(gross: false) }
                    .buttonStyle(.fundus()).disabled(app.backupOrt == nil)
                Button("Große Sicherung jetzt") { app.sichereJetzt(gross: true) }
                    .buttonStyle(.fundus()).disabled(app.backupOrt == nil)
            }
            EinstellungsTrenner()
            EinstellungsZeile(titel: "Sicherung zurückspielen", detail: "Setzt die geöffnete Bibliothek auf einen gesicherten Stand. Der jetzige bleibt als Kopie erhalten.") {
                Button("Sicherung wählen …") { app.waehleSicherungZumZurueckspielen() }
                    .buttonStyle(.fundus(.sekundaer, groesse: .klein)).disabled(!app.bereit)
            }
            if let s = app.backupStatus {
                EinstellungsTrenner()
                Text(s).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent)
                    .padding(.horizontal, Design.abstand.l).padding(.vertical, Design.abstand.m)
            }
            if let r = app.backupLetzteRegulaer {
                EinstellungsTrenner()
                EinstellungsZeile(titel: "Letzte reguläre Sicherung") { datum(r) }
            }
            if let w = app.backupLetzteWoche {
                EinstellungsTrenner()
                EinstellungsZeile(titel: "Letzte Wochen-Sicherung") { datum(w) }
            }
        }
    }

    /// Ort der Sammlung, Journal-Modus, Sperrdatei und Vorab-Kopie – der obere Teil von „Sync & Sicherung“.
    @ViewBuilder private var syncZeilen: some View {
        EinstellungsZeile(titel: "Geöffnete Bibliothek", detail: SyncAnzeige.ortHinweis(app.syncBefund)) {
            Text(app.syncStatus.isEmpty ? "– keine geöffnet –" : app.syncStatus)
                .font(Design.schrift.klein).foregroundStyle(app.syncBefund?.istGeteilt == true ? Design.status.warnung : Design.text.sekundaer)
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
        EinstellungsTrenner()
        EinstellungsZeile(titel: "Journal", detail: app.journalWahl.erklaerung) {
            SegmentSchalter(titel: "Journal-Modus",
                            eintraege: SyncSchutz.JournalWahl.allCases.map { .init(id: $0, titel: $0.kurz) },
                            auswahl: Binding(get: { app.journalWahl }, set: { app.setzeJournalWahl($0) }))
        }
        EinstellungsTrenner()
        EinstellungsZeile(titel: "Sperrdatei",
                          detail: sperrdateiMehr ? Sperrdatei.erklaerung
                              : "Ein Hinweis, keine echte Sperre: Neben der Datenbank liegt eine kleine Datei, die den Computernamen und die FUNDUS-Version nennt, aber keinen Kontonamen. "
                              + "In einem Cloud-Ordner sehen das auch die anderen Teilnehmer der Freigabe.") {
            Button(sperrdateiMehr ? "Weniger" : "Mehr erfahren") { sperrdateiMehr.toggle() }
                .buttonStyle(.fundus(.leise, groesse: .klein))
        }
        EinstellungsTrenner()
        EinstellungsZeile(titel: "Sicherung vor Version 1.3",
                          detail: app.vorabKopieDa
                              ? "Beim ersten Öffnen mit FUNDUS 1.3 wurde die Datenbank einmalig als „Fundus.db.vor-1.3“ neben „Fundus.db“ gesichert. Sie bleibt unverändert dort liegen."
                              : "Beim ersten Öffnen mit FUNDUS 1.3 sichert FUNDUS die Datenbank einmalig als „Fundus.db.vor-1.3“ neben „Fundus.db“. Für die geöffnete Bibliothek liegt keine solche Kopie vor – etwa weil sie neu ist oder schon mit 1.3 geöffnet wurde.") {
            Button("Im Finder zeigen") { app.zeigeVorabKopie() }
                .buttonStyle(.fundus(.sekundaer, groesse: .klein)).disabled(!app.vorabKopieDa)
        }
    }

    // MARK: Bausteine

    /// Pfad rechts in einer Zeile: sekundär, in der Mitte gekürzt, voller Pfad als Tooltip.
    private func pfad(_ url: URL?) -> some View {
        Text(url?.path ?? "– noch nicht gewählt –")
            .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
            .lineLimit(1).truncationMode(.middle)
            .help(url?.path ?? "")
    }

    private func datum(_ d: Date) -> some View {
        Text(d.formatted(date: .abbreviated, time: .shortened))
            .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
    }

    /// Eine Schriftgrößen-Zeile mit Stepper und Punkt-Anzeige.
    private func groesseZeile(_ titel: String, _ wert: Binding<Double>, _ bereich: ClosedRange<Double>) -> some View {
        EinstellungsZeile(titel: titel) {
            HStack(spacing: Design.abstand.s) {
                Text(wert.wrappedValue.formatted(.number.precision(.fractionLength(0...1))) + " pt")
                    .font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)
                Stepper(titel, value: wert, in: bereich, step: 0.5).labelsHidden()
            }
        }
    }
}
