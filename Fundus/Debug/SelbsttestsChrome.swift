#if DEBUG
import SwiftUI
import AppKit

/// Selbsttests des Chromes (Kopfleiste, Dock, Seitenleiste, Toast, Mini-Karte): kein Überlappen in den üblichen Fenstergrößen,
/// Dock-Befehle gleich den früheren Werkzeugen, echte Größen der Paneele innerhalb ihrer Konstanten, Scroll-Entscheidung,
/// Breitenverteilung der Kopfleiste. Angemeldet in `gruppenDesign()` (SelbsttestsDesign.swift).
extension Selbsttests {
    static func gruppeChrome() {
        registriere("Chrome: Paneele überlappen sich in keiner Fenstergröße (Seitenleiste auf und zu)") {
            // Fenster = Inhaltsgröße (900×600 ist das Minimum); die Chrome-Ebene beginnt unter der Titelleiste (gemessen 32 pt).
            let groessen: [CGSize] = [CGSize(width: 900, height: 600), CGSize(width: 1100, height: 700), CGSize(width: 1440, height: 900),
                                      CGSize(width: 1920, height: 1200), CGSize(width: 2560, height: 1440)]
            var fehler: [String] = []
            for g in groessen {
                for offen in [true, false] {
                    let ebene = CGSize(width: g.width, height: g.height - 32)
                    let paneele = Chrome.paneele(ebene: ebene, seitenleisteOffen: offen)
                    let name = "\(Int(g.width))×\(Int(g.height))\(offen ? "" : " (Seitenleiste zu)")"
                    for p in paneele where p.rect.minX < 0 || p.rect.minY < 0 || p.rect.maxX > ebene.width || p.rect.maxY > ebene.height || p.rect.height <= 0 {
                        fehler.append("\(name): \(p.name) außerhalb/leer \(p.rect)")
                    }
                    for (i, a) in paneele.enumerated() {
                        for b in paneele[(i + 1)...] where a.rect.insetBy(dx: -4, dy: -4).intersects(b.rect) {
                            fehler.append("\(name): \(a.name) ↔ \(b.name)")
                        }
                    }
                }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: " · ")
        }

        registriere("Chrome: Dock enthält alle Objekt-Werkzeuge samt Widerrufen und Wiederholen") {
            let erwartet = Set(Werkzeugbefehl.allCases.filter { $0.gruppe == "Objekte anlegen" } + [.widerrufen, .wiederholen])
            let ist = Chrome.dockBefehle
            var fehler: [String] = []
            if Set(ist) != erwartet { fehler.append("Dock \(ist.map(\.rawValue)) ≠ \(erwartet.map(\.rawValue).sorted())") }
            if ist.count != Set(ist).count { fehler.append("ein Befehl doppelt im Dock") }
            if Chrome.dockObjekte.contains(.verbinden) { fehler.append("Verbinden gehört hinter den Trenner, nicht zu den Objekten") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        registriere("Chrome: echte Größe von Dock und Toast bleibt in den Konstanten") {
            let app = kontext.app
            @MainActor func groesse<V: View>(_ v: V) -> CGSize { NSHostingView(rootView: v.environmentObject(app).environmentObject(Tastenkuerzel())).fittingSize }
            var fehler: [String] = []
            let dock = groesse(WerkzeugDock())
            if dock.width > Chrome.dockBreite + 0.5 || dock.height > Chrome.dockHoehe + 0.5 {
                fehler.append("Dock \(dock) größer als \(Chrome.dockBreite)×\(Chrome.dockHoehe)")
            }
            let toast = groesse(ExportToast(meldung: String(repeating: "Ein sehr langer Satz in der Rückmeldung. ", count: 12)))
            if toast.width > Chrome.toastBreite + 0.5 || toast.height > 2 * Chrome.toastHoehe { fehler.append("Toast \(toast) zu groß (max. \(Chrome.toastBreite) breit, 2 Zeilen)") }
            let hinweis = groesse(VerbindenHinweis())
            if hinweis.width > Chrome.toastBreite || hinweis.height > Chrome.toastHoehe + 0.5 { fehler.append("Verbinden-Hinweis \(hinweis) zu groß") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        registriere("Chrome: Reiter mit sehr langem Namen bleibt schmal (kein Textüberlauf)") {
            struct Probe: View {
                @Namespace private var raum
                let name: String
                var body: some View { ReiterAnsicht(b: BoardInfo(id: -1, name: name), raum: raum) }
            }
            @MainActor func breite(_ name: String) -> CGFloat {
                NSHostingView(rootView: Probe(name: name).environmentObject(kontext.app)).fittingSize.width
            }
            let kurz = breite("Pinnwand"), lang = breite(String(repeating: "Sehr langer Leinwandname ", count: 8))
            var fehler: [String] = []
            if kurz < 40 || kurz > 140 { fehler.append("kurzer Reiter \(kurz) pt") }
            if lang > 160 + 40 { fehler.append("langer Reiter \(lang) pt – Text läuft über die 160-pt-Grenze") }
            if lang <= kurz { fehler.append("langer Name nicht breiter als kurzer (\(lang) ≤ \(kurz))") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        registriere("Chrome: Scroll-Entscheidung (Leinwand nur ohne Overlay, Texteingabe und Paneel unter dem Zeiger)") {
            var fehler: [String] = []
            for (bereit, overlay, imText, paneel) in [(true, false, false, false), (false, false, false, false), (true, true, false, false),
                                                      (true, false, true, false), (true, false, false, true)] {
                let soll = bereit && !overlay && !imText && !paneel
                if schwenkErlaubt(bereit: bereit, overlay: overlay, imText: imText, ueberPaneel: paneel) != soll {
                    fehler.append("bereit \(bereit) overlay \(overlay) imText \(imText) paneel \(paneel) → nicht \(soll)")
                }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        registriere("Chrome: Kopfleiste verteilt die Breite (Lupe unter 1000 pt, Reiter bekommen den Rest)") {
            var fehler: [String] = []
            let schmal = Chrome.kopfMasse(fensterBreite: 900, rechts: 320)
            let breit = Chrome.kopfMasse(fensterBreite: 1440, rechts: 480)
            let grenze = Chrome.kopfMasse(fensterBreite: Chrome.schmaleBreite, rechts: 480)
            if !schmal.kompakt { fehler.append("900 pt sollte kompakt sein") }
            if breit.kompakt || grenze.kompakt { fehler.append("ab \(Int(Chrome.schmaleBreite)) pt sollte die Suchkapsel voll sein") }
            if schmal.reiterMax <= 0 || schmal.reiterMax > 900 - 320 { fehler.append("Reiterbreite bei 900 pt: \(schmal.reiterMax)") }
            if breit.reiterMax <= schmal.reiterMax { fehler.append("mehr Fenster sollte mehr Reiterplatz geben") }
            if Chrome.kopfMasse(fensterBreite: 0, rechts: 0).kompakt { fehler.append("vor dem ersten Layout nicht kompakt rechnen") }
            // Die Zeile (Ränder + Reiter-Kapsel + 2 Abstände + rechte Gruppe) darf nie breiter sein als das Fenster, sonst läuft sie
            // beidseitig über (so geschehen bei zu kleinem Abzug: 8 pt zu breit, das Fenster wuchs mit jedem Layout).
            for (b, r) in [(900, 202), (900, 270), (1100, 480), (1440, 480), (2560, 480)] as [(CGFloat, CGFloat)] {
                let m = Chrome.kopfMasse(fensterBreite: b, rechts: r)
                let summe = 2 * Chrome.rand + (m.reiterMax + Chrome.reiterZusatz) + 2 * Chrome.abstand + r
                if summe > b + 0.01 { fehler.append("\(Int(b)) pt: Kopfleiste \(summe) pt breit") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        registriere("Chrome: Zoom-Beschriftung hat Platz für jede Stufe (kein Umbruch bei „160 %“, keine Breitenänderung)") {
            // Schrift wie `Design.schrift.zahl` (11.5 medium, gleich breite Ziffern): alle drei Ziffern sind gleich breit.
            let schrift = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            let noetig = ceil(("888 %" as NSString).size(withAttributes: [.font: schrift]).width)
            return noetig <= Chrome.zoomZahlBreite ? nil : "„888 %“ braucht \(noetig) pt, `Chrome.zoomZahlBreite` ist \(Chrome.zoomZahlBreite)"
        }
    }
}
#endif
