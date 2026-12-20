import SwiftUI
import AppKit

/// Die Ebene der Präsentation über der Leinwand (das Chrome ist dann ausgeblendet, `app.chromeSichtbar == false`): eine durchsichtige
/// Klickfläche (Klick = weiter), die dezente Anzeige „3 / 12 · Titel“ unten mittig (blendet nach 2 s aus, erscheint bei Mausbewegung wieder),
/// die Tastenübersicht („?“) und – als Letztes – das schwarze Bild („B“). Zustand und Tasten: `AppModell+Praesentation.swift`.
struct PraesentationEbene: View {
    @EnvironmentObject var app: AppModell
    @State private var sichtbar = true
    @State private var uhr = Ruhe()

    /// Sekunden ohne Mausbewegung, bis die Anzeige verschwindet (und der Zeiger mit ihr).
    static let ruheSekunden = 2.0

    /// Wann zuletzt etwas geregt hat. Eine Klasse statt `@State`-Wert: Mausbewegungen (60 × pro Sekunde) sollen nichts neu zeichnen.
    final class Ruhe { var letzteRegung = Date() }

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .onTapGesture(perform: tippe)
                .onContinuousHover { if case .active = $0 { rege() } }
                .accessibilityLabel("Nächste Folie")
                .accessibilityAddTraits(.isButton)
            if sichtbar || !app.praesentationZahl.isEmpty { anzeige.transition(.opacity) }
            if app.praesentationHilfe { hilfe.transition(.opacity) }
            if app.praesentationSchwarz { Color.black.ignoresSafeArea().onTapGesture(perform: tippe) }   // „Bild schwarz“: das einzige feste Schwarz
        }
        .hoverAnimation(value: sichtbar)
        .hoverAnimation(value: app.praesentationHilfe)
        .onAppear { rege(); sageAn() }
        .onChange(of: app.praesentation?.index) { _, _ in rege(); sageAn() }
        .onChange(of: app.praesentationZahl) { _, _ in rege() }
        .onChange(of: app.praesentationHilfe) { _, _ in rege() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if festgehalten == nil, sichtbar, Date().timeIntervalSince(uhr.letzteRegung) >= Self.ruheSekunden {
                    sichtbar = false
                    NSCursor.setHiddenUntilMouseMoves(true)   // der Zeiger kommt mit der nächsten Bewegung von selbst zurück
                }
            }
        }
        .onDisappear { NSCursor.setHiddenUntilMouseMoves(false) }
    }

    /// Nur Debug (`-FundusPraesentationZustand`): true = Anzeige bleibt stehen, false = sie bleibt weg, nil = wie im Betrieb.
    private var festgehalten: Bool? {
        #if DEBUG
        return Entwicklung.praesentationAnzeigeFest
        #else
        return nil
        #endif
    }

    private func rege() {
        uhr.letzteRegung = Date()
        sichtbar = festgehalten != false
    }

    /// Klick: Hilfe schließen, „Bild schwarz“ aufheben, sonst weiter.
    private func tippe() {
        if app.praesentationHilfe { app.praesentationHilfe = false }
        else if app.praesentationSchwarz { app.praesentationSchwarz = false }
        else { app.praesentationBefehl(.weiter) }
    }

    /// Die Anzeige verschwindet; VoiceOver bekommt die Folie deshalb angesagt.
    private func sageAn() {
        guard let l = app.praesentation, let f = l.aktuell else { return }
        AccessibilityNotification.Announcement("Folie \(f.nummer) von \(l.anzahl): \(f.anzeigetitel)").post()
    }

    // MARK: Anzeige „3 / 12 · Titel“

    private var anzeige: some View {
        VStack {
            Spacer()
            HStack(spacing: Design.abstand.m) {
                if app.praesentationZahl.isEmpty, let l = app.praesentation {
                    Text(l.fortschritt).font(Design.schrift.zahl).foregroundStyle(Design.text.primaer)
                    if let titel = l.aktuell?.anzeigetitel {
                        Trenner(.vertical, laenge: 14)
                        Text(titel).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                            .lineLimit(1).truncationMode(.tail)
                    }
                    if l.index == 0 {   // beim Start einmal sagen, wo die Tasten stehen
                        Trenner(.vertical, laenge: 14)
                        PraesentationTaste("?")
                        Text("Tasten").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    }
                } else {
                    Text("Zu Folie").font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                    Text(app.praesentationZahl).font(Design.schrift.zahl).foregroundStyle(Design.text.primaer)
                    PraesentationTaste("↩")
                }
            }
            .padding(.horizontal, Design.abstand.l).frame(height: Chrome.pilleHoehe)
            .frame(maxWidth: 520)
            .fixedSize(horizontal: true, vertical: false)
            .paneel(in: Capsule(), dicht: true)
            .padding(.bottom, Chrome.rand)
            .accessibilityElement(children: .combine)
        }
        .allowsHitTesting(false)   // Klicks gehen zur Klickfläche darunter
    }

    // MARK: Tastenübersicht („?“)

    private var hilfe: some View {
        ZStack {
            Design.scrim.ignoresSafeArea().onTapGesture { app.praesentationHilfe = false }
            VStack(alignment: .leading, spacing: Design.abstand.m) {
                HStack(spacing: Design.abstand.s) {
                    Image(systemName: "play.rectangle").font(.system(size: 14, weight: .medium)).foregroundStyle(Design.akzent)
                    Text("Präsentation").font(Design.schrift.titel).foregroundStyle(Design.text.primaer)
                    Spacer(minLength: 0)
                    PraesentationTaste("?")
                }
                VStack(spacing: 2) {
                    zeile("Nächste Folie", ["→", "↓", "Leertaste", "Klick"])
                    zeile("Vorige Folie", ["←", "↑", "⇧ Leertaste", "⌫"])
                    zeile("Erste · letzte Folie", ["Pos 1", "Ende"])
                    zeile("Zu Folie springen", ["Zahl", "↩"])
                    zeile("Bild schwarz", ["B"])
                    zeile("Beenden", ["Esc"])
                }
                Text("Kommentare, Schlagworte und Dateigrößen der Karten bleiben ausgeblendet. Wischen und Zoomen sind gesperrt; Esc stellt die Leinwand und die Auswahl wieder her.")
                    .font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Design.abstand.xl)
            .frame(width: 420)
            .paneel(radius: Design.radius.sheet, dicht: true)
            .background(Design.erhoeht, in: RoundedRectangle(cornerRadius: Design.radius.sheet, style: .continuous))   // deckend: kein Folieninhalt unter den Tastenkappen
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Tasten der Präsentation")
        }
    }

    private func zeile(_ titel: String, _ tasten: [String]) -> some View {
        HStack(spacing: Design.abstand.xs) {
            Text(titel).font(Design.schrift.text).foregroundStyle(Design.text.primaer)
            Spacer(minLength: Design.abstand.s)
            ForEach(tasten, id: \.self) { PraesentationTaste($0) }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

/// Eine Tastenkappe der Präsentation (Hilfe und Sprung-Anzeige): wie die Kappen der Kürzel-Übersicht, aber so breit wie ihr Zeichen.
private struct PraesentationTaste: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        let form = RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous)
        Text(text)
            .font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.primaer)
            .padding(.horizontal, Design.abstand.s).padding(.vertical, 3)
            .frame(minWidth: 24)
            .background(form.fill(Design.hoverFlaeche))
            .overlay(form.strokeBorder(Design.kontur))
    }
}
