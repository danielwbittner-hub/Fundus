#if DEBUG
import AppKit
import SwiftUI
import Foundation

/// Selbsttests von Paket U9: „Neu in FUNDUS 1.5.1“ (einmalig, ohne Wirkung in der Werkbank), Hilfe und Kürzel-Übersicht (Kollisionen, Größe in
/// beiden Erscheinungen) und die Version. Angemeldet in `gruppenIntegration()`. Kein Test schreibt den Merker in die echten Einstellungen.
extension Selbsttests {
    static func gruppeNeuUI() {
        registriere("Neu in 1.5.1: fällig genau einmal (Merker je Version), neue Installation bekommt sie nie, die Werkbank zeigt sie nie ungefragt") {
            var f: [String] = []
            for (gesehen, soll) in [(nil, true), ("1.3", true), ("", true), (NeuInVersion.seite, false)] as [(String?, Bool)] {
                if NeuInVersion.faellig(gesehen: gesehen) != soll { f.append("faellig(\(gesehen ?? "nil")) ≠ \(soll)") }
            }
            if NeuInVersion.seite != "1.5.1" { f.append("Seite „\(NeuInVersion.seite)“ passt nicht zur Version 1.5.1") }
            let ergebnis: String? = await basisTestordner("neu") { @MainActor ordner in
                let suite = ordner.appendingPathComponent("einstellungen").path
                guard let ein = UserDefaults(suiteName: suite) else { return "Einstellungen nicht angelegt" }
                defer { ein.removePersistentDomain(forName: suite) }
                if NeuInVersion.gesehen(in: ein) != nil { f.append("frische Einstellungen kennen schon einen Stand") }
                NeuInVersion.merke(in: ein)
                if NeuInVersion.faellig(gesehen: NeuInVersion.gesehen(in: ein)) { f.append("nach dem Merken noch fällig") }
                return nil
            }
            if let ergebnis { f.append(ergebnis) }
            // Der Weg, den ein Nutzer nach dem Update geht: Merker fehlt → die Seite erscheint einmal (hier mit eigenen Einstellungen, ohne Wartezeit,
            // Werkbank-Sperre aus); mit gemerktem Stand oder bei einem offenen Overlay bleibt sie aus und der Merker unberührt.
            let weg: String? = await basisTestordner("neu-weg") { @MainActor ordner in
                let app = kontext.app
                guard app.bereit, !app.zeigeNeu, !HauptAnsicht.ueberlagerungOffen(app) else { return "Bibliothek nicht bereit oder ein Overlay liegt schon offen (die Tests davor haben aufgeräumt?)" }
                let suite = ordner.appendingPathComponent("einstellungen-weg").path
                guard let ein = UserDefaults(suiteName: suite) else { return "Einstellungen nicht angelegt" }
                defer { ein.removePersistentDomain(forName: suite); app.zeigeNeu = false; app.zeigePalette = false }
                var g: [String] = []
                app.zeigePalette = true
                await app.zeigeNeuFallsFaellig(einstellungen: ein, wartezeit: 0, werkbank: false)
                if app.zeigeNeu { g.append("erscheint trotz offenem Overlay") }
                if NeuInVersion.gesehen(in: ein) != nil { g.append("merkt sich den Stand trotz offenem Overlay") }
                app.zeigePalette = false
                await app.zeigeNeuFallsFaellig(einstellungen: ein, wartezeit: 0, werkbank: false)
                if !app.zeigeNeu { g.append("erscheint für einen Nutzer ohne Merker nicht") }
                if NeuInVersion.gesehen(in: ein) != NeuInVersion.seite { g.append("merkt sich den Stand nicht") }
                app.zeigeNeu = false
                await app.zeigeNeuFallsFaellig(einstellungen: ein, wartezeit: 0, werkbank: false)
                if app.zeigeNeu { g.append("erscheint ein zweites Mal") }
                return g.isEmpty ? nil : g.joined(separator: "; ")
            }
            if let weg { f.append(weg) }
            // Läuft das Szenario der Werkbank, bleibt der Hinweis aus und der Merker der Dev-App unberührt.
            let app = kontext.app
            let vorher = NeuInVersion.gesehen(), offen = app.zeigeNeu
            await app.zeigeNeuFallsFaellig()
            if app.zeigeNeu != offen { f.append("zeigeNeuFallsFaellig öffnet die Seite in der Werkbank") }
            if NeuInVersion.gesehen() != vorher { f.append("zeigeNeuFallsFaellig ändert den Merker in den Einstellungen der App") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Neu in 1.5.1: Punkte vollständig – Titel eindeutig, Symbole vorhanden, Opt-ins mit Sprung in die Einstellungen und dem Hinweis „nur auf diesem Mac“") {
            var f: [String] = []
            let alle = NeuInVersion.neu + NeuInVersion.optIn
            if Set(alle.map(\.titel)).count != alle.count { f.append("Titel doppelt") }
            for p in alle {
                if p.titel.isEmpty || p.text.count < 40 { f.append("\(p.titel): Text fehlt oder ist zu kurz") }
                if p.text.count > 260 { f.append("\(p.titel): \(p.text.count) Zeichen – Seite soll knapp bleiben") }
                if NSImage(systemSymbolName: p.symbol, accessibilityDescription: nil) == nil { f.append("\(p.titel): Symbol „\(p.symbol)“ gibt es nicht") }
            }
            for p in NeuInVersion.optIn {
                if p.ziel == nil { f.append("\(p.titel): kein Sprung in die Einstellungen") }
                if !p.text.contains("Einstellungen") && !p.text.contains("Mac") { f.append("\(p.titel): sagt nicht, wo es steht oder dass es lokal bleibt") }
            }
            if NeuInVersion.optIn.map(\.ziel) != [.schnellablage] { f.append("Opt-ins zeigen auf \(NeuInVersion.optIn.map { $0.ziel?.rawValue ?? "-" })") }
            if NeuInVersion.neu.first(where: { $0.ziel == .sync }) == nil { f.append("Sync-Schutz ohne Sprung zu „Sync & Sicherung“") }
            if !NeuInVersion.neu.map(\.text).joined(separator: " ").contains("beide brauchen FUNDUS 1.5") { f.append("Sync-Hinweis „beide Macs brauchen 1.5“ fehlt") }
            if NeuInVersion.Ziel.allCases.map(\.rawValue).sorted() != ["darstellung", "schnellablage", "sync"] { f.append("Ziele geändert: Gruppen-IDs der Einstellungen mitziehen") }
            for z in NeuInVersion.Ziel.allCases where z.titel.isEmpty { f.append("Ziel \(z.rawValue) ohne Titel") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Kürzel: Standardbelegungen kollidieren weder untereinander noch mit festen Menübefehlen oder dem System; Übersicht und Präsentationstasten stimmen mit dem Code") {
            var f: [String] = []
            func schluessel(_ k: Kuerzel) -> String { "\(k.taste)|\(k.command)|\(k.shift)|\(k.option)|\(k.control)" }
            let fest = Dictionary(FesteKuerzel.menue.map { (schluessel($0.kuerzel), $0.titel) } + FesteKuerzel.system.map { (schluessel($0), "System") },
                                  uniquingKeysWith: { a, _ in a })
            if fest.count != FesteKuerzel.menue.count + FesteKuerzel.system.count { f.append("feste Kürzel doppelt") }
            var gesehen: [String: Werkzeugbefehl] = [:]
            for b in Werkzeugbefehl.allCases where b.standard.belegt {
                let s = schluessel(b.standard)
                if let a = gesehen[s] { f.append("\(b.rawValue) und \(a.rawValue) teilen \(b.standard.anzeige)") }
                gesehen[s] = b
                if let t = fest[s] { f.append("\(b.rawValue) (\(b.standard.anzeige)) kollidiert mit „\(t)“") }
                if !Werkzeugbefehl.gruppen.contains(b.gruppe) { f.append("\(b.rawValue): Gruppe „\(b.gruppe)“ steht nicht in der Übersicht") }
                if NSImage(systemSymbolName: b.symbol, accessibilityDescription: nil) == nil { f.append("\(b.rawValue): Symbol „\(b.symbol)“ gibt es nicht") }
            }
            for g in Werkzeugbefehl.gruppen where !Werkzeugbefehl.allCases.contains(where: { $0.gruppe == g }) { f.append("Gruppe „\(g)“ ist leer") }
            for m in FesteKuerzel.menue {
                if !m.kuerzel.belegt || m.kuerzel.anzeige == "—" { f.append("\(m.titel): ohne Anzeige") }
                if NSImage(systemSymbolName: m.symbol, accessibilityDescription: nil) == nil { f.append("\(m.titel): Symbol „\(m.symbol)“ gibt es nicht") }
            }
            // Die Zeilen „Während der Präsentation“ in der Übersicht dürfen nichts versprechen, was der Code nicht tut.
            func aktion(_ taste: UInt16, _ z: String = "", umschalt: Bool = false) -> PraesentationEingabe.Aktion {
                PraesentationEingabe.aktion(taste: taste, zeichen: z, umschalt: umschalt, hilfeOffen: false, zahlOffen: false)
            }
            let soll: [(String, PraesentationEingabe.Aktion, PraesentationEingabe.Aktion)] = [
                ("→", aktion(124), .befehl(.weiter)), ("↓", aktion(125), .befehl(.weiter)), ("Leertaste", aktion(49, " "), .befehl(.weiter)),
                ("←", aktion(123), .befehl(.zurueck)), ("↑", aktion(126), .befehl(.zurueck)), ("⇧ Leertaste", aktion(49, " ", umschalt: true), .befehl(.zurueck)),
                ("⌫", aktion(51), .befehl(.zurueck)), ("Pos 1", aktion(115), .befehl(.erste)), ("Ende", aktion(119), .befehl(.letzte)),
                ("B", aktion(11, "b"), .befehl(.schwarz)), ("?", aktion(44, "?"), .hilfeZeigen), ("Esc", aktion(53), .befehl(.beenden)),
            ]
            for (taste, ist, erwartet) in soll where ist != erwartet { f.append("Taste „\(taste)“ der Übersicht tut \(ist) statt \(erwartet)") }
            if PraesentationEingabe.systemtaste(zeichen: "w", control: false) != .beenden { f.append("⌘W beendet die Präsentation nicht mehr (Übersicht sagt es)") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Hilfe, Kürzel-Übersicht und „Neu in 1.5“: Größe in Hell und Dunkel (Sheet passt in ein Fenster von 900 × 600, nichts läuft über die Breite)") {
            let app = kontext.app
            let kuerzel = Tastenkuerzel()
            var f: [String] = []
            let leinwand = app.leinwandGroesse
            app.leinwandGroesse = CGSize(width: 900, height: 570)   // ein Fenster von 900 × 600: die Sheet-Höhe folgt der Leinwandhöhe (`SheetHoehe`)
            defer { app.leinwandGroesse = leinwand }
            @MainActor func miss<V: View>(_ name: String, _ ansicht: V, breite: CGFloat, hoechstens: CGFloat) {
                for (modus, erscheinung) in [("Hell", NSAppearance.Name.aqua), ("Dunkel", .darkAqua)] {
                    let host = NSHostingView(rootView: ansicht.environmentObject(app).environmentObject(kuerzel))
                    host.appearance = NSAppearance(named: erscheinung)
                    host.layoutSubtreeIfNeeded()
                    let g = host.fittingSize
                    if abs(g.width - breite) > 1 { f.append("\(name) \(modus): \(Int(g.width)) pt breit statt \(Int(breite))") }
                    if g.height > hoechstens { f.append("\(name) \(modus): \(Int(g.height)) pt hoch (höchstens \(Int(hoechstens)))") }
                    if g.height < 200 { f.append("\(name) \(modus): nur \(Int(g.height)) pt hoch") }
                }
            }
            miss("Neu in 1.5", NeuInVersionSheet(), breite: 560, hoechstens: 580)
            miss("Hilfe", HilfeAnsicht(), breite: 560, hoechstens: 580)
            miss("Kürzel", KuerzelUebersicht(), breite: 460, hoechstens: 580)
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Fenster: Doppelklick in die Titelzeile füllt den Bildschirm und geht wieder zurück") {
            var f: [String] = []
            let s = CGRect(x: 0, y: 25, width: 1500, height: 900), k = CGRect(x: 100, y: 100, width: 1000, height: 700)
            if titelDoppelklickRahmen(jetzt: k, sichtbar: s, zuvor: nil) != s { f.append("Rechnung: kleines Fenster wird nicht voll") }
            if titelDoppelklickRahmen(jetzt: s, sichtbar: s, zuvor: k) != k { f.append("Rechnung: volles Fenster geht nicht zurück") }
            if !s.contains(titelDoppelklickRahmen(jetzt: s, sichtbar: s, zuvor: nil)) { f.append("Rechnung: ohne gemerkte Größe außerhalb") }

            guard let w = Entwicklung.hauptFenster(), let schirm = w.screen else { return "kein Hauptfenster" }
            let anfang = w.frame
            defer { w.setFrame(anfang, display: true) }
            let klein = CGRect(x: schirm.visibleFrame.minX + 40, y: schirm.visibleFrame.minY + 40, width: 1000, height: 700)
            @MainActor func doppelklick() async {
                let p = NSPoint(x: w.frame.width / 2, y: (w.contentLayoutRect.maxY + w.frame.height) / 2)
                for typ in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: typ, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1) { NSApp.sendEvent(e) }
                }
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
            w.setFrame(klein, display: true)
            let vorher = w.frame
            await doppelklick()
            if w.frame != schirm.visibleFrame { f.append("nach dem Doppelklick \(w.frame) statt \(schirm.visibleFrame)") }
            await doppelklick()
            if w.frame != vorher { f.append("nach dem zweiten \(w.frame) statt \(vorher)") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Version: App meldet 1.5.1 (Build 9), wie in project.yml") {
            let info = Bundle.main.infoDictionary ?? [:]
            let kurz = info["CFBundleShortVersionString"] as? String, build = info["CFBundleVersion"] as? String
            var f: [String] = []
            if kurz != "1.5.1" { f.append("CFBundleShortVersionString „\(kurz ?? "nil")“ statt 1.5.1") }
            if build != "9" { f.append("CFBundleVersion „\(build ?? "nil")“ statt 9") }
            // die Seite „Neu in …“ gehört zur laufenden Version (eine Zwischenversion ohne Neuerungen behält die alte Seite)
            if kurz?.hasPrefix(NeuInVersion.seite) != true { f.append("Seite „Neu in …“ gehört zu \(NeuInVersion.seite), die App ist \(kurz ?? "nil")") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}

#endif
