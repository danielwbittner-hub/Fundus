#if DEBUG
import SwiftUI
import Foundation

/// Selbsttests der zweiten Nachbesserung von 1.3 (Paket 39, Runde 2): Mehrfach-Löschen in einer Transaktion, Kamera-Entkopplung,
/// Kürzel-Bereinigung, Sperrdatei ohne Kontonamen, Wortlaut. Angemeldet in `gruppenIntegration()`. Alles auf eigenen Test-Bibliotheken
/// bzw. nur im Speicher; es wird nichts dauerhaft eingeschaltet.
extension Selbsttests {
    static func gruppeNachbessernR2() {
        registriereBeideModi("Nachbessern R2: Mehrfach-Löschen – ein Schnitt für Karten, Zettel, Mappen und Verbindungen, Mitglieder bleiben, schnell") {
            await basisTestordner("mehrfachloeschen") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Ablage nicht geöffnet" }
                func zahl(_ sql: String) -> Int { sicht.lies(sql, []) { $0.ganz(0) }.first ?? -1 }
                var karten: [Int] = []
                for i in 0..<600 {
                    guard let k = await a.fuegeWeblink(adresse: "https://beispiel.invalid/\(i)", titel: "K\(i)", x: Double(i % 30) * 230, y: Double(i / 30) * 100) else { return "Karte \(i) nicht angelegt" }
                    karten.append(k.id)
                    await a.setzeInhalt(k.id, name: k.name, inhalt: "Inhalt \(i)")
                }
                guard let mappe = await a.fuegeOrdner(board: 1, x: 0, y: 0), let zettel = await a.fuegeNotiz(board: 1, x: 0, y: 0) else { return "Mappe/Zettel nicht angelegt" }
                for id in karten.prefix(10) { await a.setzeKarteOrdner(id, ordnerID: mappe.id) }   // 5 davon werden mitgelöscht, 5 bleiben (ohne Mappe)
                for i in 0..<590 { _ = await a.fuegeVerbindung(board: 1, von: .karte(karten[i]), nach: .karte(karten[i + 3])) }
                _ = await a.fuegeVerbindung(board: 1, von: .karte(karten[599]), nach: .ordner(mappe.id))
                _ = await a.fuegeVerbindung(board: 1, von: .notiz(zettel.id), nach: .karte(karten[599]))
                let loeschen = Set(karten.prefix(5)).union(karten[10...])
                let t = Date()
                let ok = await a.entferneMarkierte(karten: loeschen, zettel: [zettel.id], mappen: [mappe.id])
                let dauer = Date().timeIntervalSince(t)
                var f: [String] = []
                if !ok { f.append("meldet Fehler") }
                if dauer > 3 { f.append(String(format: "dauert %.1f s für 590 Karten", dauer)) }
                if zahl("SELECT COUNT(*) FROM eintrag") != 5 { f.append("\(zahl("SELECT COUNT(*) FROM eintrag")) Karten übrig statt 5") }
                if zahl("SELECT COUNT(*) FROM eintrag WHERE ordner_id IS NOT NULL") != 0 { f.append("Mitglieder der gelöschten Mappe zeigen noch auf sie") }
                if zahl("SELECT COUNT(*) FROM ordner") != 0 || zahl("SELECT COUNT(*) FROM notiz") != 0 { f.append("Mappe oder Zettel noch da") }
                if zahl("SELECT COUNT(*) FROM volltext") != 5 { f.append("Volltext: \(zahl("SELECT COUNT(*) FROM volltext")) Zeilen statt 5") }
                // Es bleiben nur die beiden Verbindungen zwischen Bleibendem (5–8 und 6–9); alles mit einem gelöschten Ende geht mit.
                if zahl("SELECT COUNT(*) FROM verbindung") != 2 { f.append("\(zahl("SELECT COUNT(*) FROM verbindung")) Verbindungen übrig statt 2") }
                // Nur ein Teil: Verbindungen zwischen Gelöschtem und Bleibendem gehen weg, die zwischen Bleibendem bleiben.
                guard let x = await a.fuegeWeblink(adresse: "https://x.invalid", titel: "X", x: 0, y: 0), let y = await a.fuegeWeblink(adresse: "https://y.invalid", titel: "Y", x: 0, y: 0),
                      let z = await a.fuegeWeblink(adresse: "https://z.invalid", titel: "Z", x: 0, y: 0) else { return "Testkarten nicht angelegt" }
                _ = await a.fuegeVerbindung(board: 1, von: .karte(x.id), nach: .karte(y.id))
                _ = await a.fuegeVerbindung(board: 1, von: .karte(y.id), nach: .karte(z.id))
                _ = await a.entferneMarkierte(karten: [x.id], zettel: [], mappen: [])
                if zahl("SELECT COUNT(*) FROM verbindung") != 3 { f.append("Teil-Löschen: \(zahl("SELECT COUNT(*) FROM verbindung")) Verbindungen statt 3") }
                if await !a.entferneMarkierte(karten: [], zettel: [], mappen: []) { f.append("leere Menge meldet Fehler") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Nachbessern R2: Kürzel – ein eigenes Kürzel behält die Taste gegen einen neuen Standard") {
            // Sucht einen Befehl mit belegtem Standard und vergibt dessen Taste an einen anderen Befehl.
            let alle = Werkzeugbefehl.allCases.filter { $0.standard.belegt }
            guard alle.count >= 2 else { return "zu wenige Befehle" }
            let eigener = alle[0], opfer = alle[1]
            let m = Tastenkuerzel.bereinige([eigener.rawValue: opfer.standard])
            var f: [String] = []
            if m[eigener.rawValue] != opfer.standard { f.append("eigene Belegung verändert") }
            if m[opfer.rawValue]?.belegt != false { f.append("der Standard des anderen Befehls bleibt auf derselben Taste") }
            if Tastenkuerzel.bereinige([:]) != [:] { f.append("leere Belegung wird verändert") }
            let fremd = Tastenkuerzel.bereinige([eigener.rawValue: Kuerzel(taste: "ä", command: true, shift: true, option: true, control: true)])
            if fremd.count != 1 { f.append("ohne Doppelbelegung wird etwas verändert") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Nachbessern R2: Auswahlrahmen lässt Zettel in eingeklappten Mappen liegen, die Mappe nimmt sie weiter mit") {
            let app = kontext.app
            let (mappen, zettel, markiert, gewaehlt) = (app.ordnerListe, app.notizen, app.markierung, app.auswahl)
            defer { app.ordnerListe = mappen; app.notizen = zettel; app.markierung = markiert; app.auswahl = gewaehlt }
            app.ordnerListe = [Ordner(id: -40, name: "Zu", x: 90_000, y: 90_000, breite: 200, hoehe: 200, eingeklappt: true, farbe: 0)]
            app.notizen = [Notiz(id: -41, text: "innen", x: 90_000, y: 90_100, breite: 100, hoehe: 100, groesse: 13, farbe: 0, stil: 0, ordnerID: -40, zettel: true)]
            app.markiereBereich(CGRect(x: 89_000, y: 89_000, width: 2000, height: 2000))
            var f: [String] = []
            if app.markierung != [.ordner(-40)] { f.append("Rahmen markiert \(app.markierung)") }
            app.verschiebeMarkierung(dx: 10, dy: 0)
            if app.notizen.first?.x != 90_010 { f.append("Zettel zieht nicht mit der Mappe") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Nachbessern R2: Sperrdatei enthält keinen Kontonamen") {
            let u = Sperrdatei.Umgebung()
            let text = String(decoding: Sperrdatei.kodiere(Sperrdatei.neu(u, start: Date())), as: UTF8.self)
            let konto = NSUserName()
            var f: [String] = []
            if !konto.isEmpty, text.contains("\"\(konto)\"") { f.append("Kontoname steht in der Sperrdatei") }
            if !text.contains("\"benutzer\" : \"\"") && !text.contains("\"benutzer\":\"\"") { f.append("Schlüssel benutzer fehlt oder ist nicht leer") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
