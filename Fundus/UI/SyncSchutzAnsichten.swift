import SwiftUI

/// Oberfläche des Sync-Schutzes (Logik: `Fundus/Logik/SyncSchutz`, Anbindung: `AppModell+SyncSchutz.swift`): die Sperr-Frage beim Öffnen,
/// das Banner oben im Fenster und das Details-Sheet. Die Einstellungen stehen in `Einstellungen.swift`.

// MARK: - Sperr-Frage

/// „Die Sammlung ist gerade woanders geöffnet“ – Sheet in `Wurzel` (erscheint auch während des Starts, wenn noch keine Leinwand steht).
/// Zwei Wege: „Abbrechen“ (Standard, Return und Esc) ändert nichts; „Trotzdem öffnen“ übernimmt die Sammlung. Die Sperrdatei ist nur ein
/// Hinweis, keine echte Sperre – das sagt der Text der Logik selbst; „Schreibgeschützt öffnen“ gibt es bewusst nicht (Stufe 4 ist nicht gebaut).
struct SperrFrageSheet: View {
    @EnvironmentObject var app: AppModell
    let frage: SyncSchutz.Frage

    var body: some View {
        SheetRahmen(symbol: "exclamationmark.triangle", titel: frage.titel, untertitel: "Sperrdatei „\(Sperrdatei.dateiname)“", maxHoehe: 300) {
            VStack(alignment: .leading, spacing: Design.abstand.m) {
                Text("Öffne die Bibliothek immer nur auf einem Mac gleichzeitig.")   // der entscheidende Satz zuerst
                    .font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                    .fixedSize(horizontal: false, vertical: true)
                Text(frage.text).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
                Text("„Abbrechen“ ändert nichts. „Trotzdem öffnen“ übernimmt die Bibliothek auf diesem Mac und ersetzt die Sperrdatei.")
                    .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } fuss: {
            Spacer()
            Button(SyncSchutz.Antwort.trotzdem.beschriftung, role: .destructive) { app.beantworteSperrFrage(.trotzdem) }
                .buttonStyle(.fundus(.sekundaer))
            Button(SyncSchutz.Antwort.abbrechen.beschriftung) { app.beantworteSperrFrage(.abbrechen) }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 520)
    }
}

// MARK: - Banner

/// Schmales Paneel oben in der Kontextzeile: die schwerste Meldung (Überschrift + eine Textzeile; der Volltext steht im Tooltip, bei
/// VoiceOver und unter „Details“). Nichts wird automatisch gelöscht oder behoben – die Knöpfe zeigen nur, öffnen Details oder blenden aus.
struct SyncBanner: View {
    @EnvironmentObject var app: AppModell
    let meldung: SyncAnzeige.Meldung
    let weitere: Int

    private var symbol: String {
        switch meldung.schwere {
        case .info: return "info.circle.fill"
        case .warnung: return "exclamationmark.triangle.fill"
        case .kritisch: return "exclamationmark.octagon.fill"
        }
    }
    private var farbe: Color {
        switch meldung.schwere {
        case .info: return Design.akzent
        case .warnung: return Design.status.warnung
        case .kritisch: return Design.status.fehler
        }
    }

    var body: some View {
        inhalt
            .frame(maxWidth: Chrome.inspektorBreite)
            .frame(height: Chrome.bannerHoehe)
            .paneel(radius: Design.radius.karte, dicht: true)
            .chromeFlaeche("syncBanner")
            .help(meldung.text)
            .task(id: meldung.schluessel) { AccessibilityNotification.Announcement(meldung.titel).post() }   // erscheint ohne Fokus: VoiceOver sagt es an
    }

    /// Die Zeile ohne den festen Rahmen (ein Selbsttest misst ihre natürliche Höhe gegen `Chrome.bannerHoehe`).
    var inhalt: some View {
        HStack(spacing: Design.abstand.m) {
            Image(systemName: symbol).font(Design.schrift.titel).foregroundStyle(farbe)
                .frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(meldung.titel).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.primaer).lineLimit(1)
                Text(meldung.text).font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer).lineLimit(2).truncationMode(.tail)   // zwei Zeilen: der Dateiname der Konfliktkopie ist die Kernaussage
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(meldung.titel)
            .accessibilityValue(meldung.text)
            Spacer(minLength: Design.abstand.s)
            if weitere > 0 {
                Chip("+\(weitere)", groesse: .klein).help("\(weitere) weitere Hinweise – unter „Details“")
            }
            if meldung.id == "sicherung" {
                SettingsLink { Text("Einstellungen") }
                    .buttonStyle(.fundus(.sekundaer, groesse: .klein))
            } else if meldung.id != "schreibfehler" {
                Button("Details") { app.zeigeSyncDetails = true }
                    .buttonStyle(.fundus(.sekundaer, groesse: .klein))
                    .help("Alle Hinweise im Volltext")
                IconKnopf(symbol: "folder", titel: "Im Finder zeigen", groesse: .klein) { app.zeigeImFinder(meldung) }
            }
            IconKnopf(symbol: "xmark", titel: "Hinweis ausblenden", groesse: .klein) { app.verbergeSyncMeldung(meldung) }
        }
        .padding(.horizontal, Design.abstand.m)
    }
}

// MARK: - Details

/// Alle Hinweise im Volltext (auch die ausgeblendeten) – die Texte sind Daten und werden nicht gekürzt.
struct SyncDetailsSheet: View {
    @EnvironmentObject var app: AppModell

    private var alle: [SyncAnzeige.Meldung] {
        SyncAnzeige.meldungen(hinweise: app.syncHinweise, vorab: app.vorabErgebnis, verborgen: [])
    }

    var body: some View {
        SheetRahmen(symbol: "arrow.triangle.2.circlepath", titel: "Sync & Sicherung",
                    untertitel: app.syncStatus.isEmpty ? nil : app.syncStatus, maxHoehe: 380) {
            if alle.isEmpty {
                LeerZustand(symbole: ["checkmark.seal"], titel: "Keine Hinweise",
                            hinweis: "FUNDUS hat an dieser Bibliothek nichts Auffälliges bemerkt.", groesse: .kompakt, ton: Design.status.ok)
                    .frame(maxWidth: .infinity).padding(.vertical, Design.abstand.l)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(alle.enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Trenner() }
                        zeile(m)
                    }
                }
                .insetFlaeche()
            }
        } fuss: {
            Button("Im Finder zeigen") { app.zeigeImFinder() }
                .buttonStyle(.fundus(.sekundaer))
            Spacer()
            Button("Fertig") { app.zeigeSyncDetails = false }
                .buttonStyle(.fundus(.primaer)).keyboardShortcut(.defaultAction)
        }
        .frame(width: 540)
    }

    private func zeile(_ m: SyncAnzeige.Meldung) -> some View {
        HStack(alignment: .top, spacing: Design.abstand.m) {
            Image(systemName: m.schwere == .kritisch ? "exclamationmark.octagon.fill" : (m.schwere == .warnung ? "exclamationmark.triangle.fill" : "info.circle.fill"))
                .font(Design.schrift.text)
                .foregroundStyle(m.schwere == .kritisch ? Design.status.fehler : (m.schwere == .warnung ? Design.status.warnung : Design.akzent))
                .frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Design.abstand.xs) {
                Text(m.titel).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                Text(m.text).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Design.abstand.m).padding(.vertical, Design.abstand.m)
        .accessibilityElement(children: .combine)
    }
}
