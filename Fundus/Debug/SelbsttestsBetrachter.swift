#if DEBUG
import Foundation
import JavaScriptCore

/// Der HTML-Betrachter rechnet die Verbindungslinien in JavaScript nach (`geometrie()` in `viewer-template.html`). Wich diese Rechnung
/// einmal von der App ab (Pfeilspitzen schwebten neben den Karten), und nichts hat es bemerkt: Dieser Test führt die echte Funktion
/// aus der Vorlage aus und vergleicht sie mit `LinienGeometrie.zwischen`. Angemeldet in `gruppenIntegration()`.
extension Selbsttests {
    static func gruppeBetrachter() {
        registriere("Betrachter: Verbindungsgeometrie in JavaScript = LinienGeometrie.zwischen (nebeneinander, übereinander, überlappend, schräg)") {
            guard let t = try? HTMLExport.template(), let a = t.range(of: "function geometrie("), let e = t.range(of: "\n}\n", range: a.upperBound..<t.endIndex)
            else { return "geometrie() steht nicht in der Betrachter-Vorlage" }
            guard let js = JSContext() else { return "kein JavaScript-Kontext" }
            js.evaluateScript(String(t[a.lowerBound..<e.upperBound]))
            guard let f = js.objectForKeyedSubscript("geometrie"), !f.isUndefined else { return "geometrie() lässt sich nicht auswerten" }
            let paare: [(CGRect, CGRect)] = [
                (CGRect(x: 0, y: 0, width: 160, height: 200), CGRect(x: 400, y: 30, width: 160, height: 200)),     // rechts daneben
                (CGRect(x: 400, y: 30, width: 160, height: 200), CGRect(x: 0, y: 0, width: 160, height: 200)),     // links daneben
                (CGRect(x: 0, y: 0, width: 160, height: 200), CGRect(x: 20, y: 500, width: 160, height: 200)),     // darunter (senkrecht)
                (CGRect(x: 20, y: 500, width: 160, height: 200), CGRect(x: 0, y: 0, width: 160, height: 200)),     // darüber
                (CGRect(x: 0, y: 0, width: 160, height: 200), CGRect(x: 100, y: 120, width: 160, height: 200)),    // überlappend
                (CGRect(x: 0, y: 0, width: 160, height: 200), CGRect(x: 300, y: 400, width: 160, height: 200)),    // schräg, Lücke in y größer als in x
                (CGRect(x: 0, y: 0, width: 160, height: 200), CGRect(x: 170, y: 300, width: 160, height: 200)),    // schräg, Lücke in x kleiner
                (CGRect(x: 10, y: 10, width: 140, height: 46), CGRect(x: 10, y: 120, width: 140, height: 46)),     // Mappen-Kapseln übereinander
            ]
            var fehler: [String] = []
            for (i, p) in paare.enumerated() {
                let g = LinienGeometrie.zwischen(p.0, p.1)
                func box(_ r: CGRect) -> [String: Double] { ["x": r.minX, "y": r.minY, "w": r.width, "h": r.height] }
                guard let r = f.call(withArguments: [box(p.0), box(p.1)]), let d = r.toDictionary() as? [String: [String: Double]] else { fehler.append("Paar \(i): keine Antwort"); continue }
                for (name, soll) in [("p0", g.p0), ("c1", g.c1), ("c2", g.c2), ("p3", g.p3), ("mitte", g.mitte)] {
                    guard let ist = d[name], let x = ist["x"], let y = ist["y"] else { fehler.append("Paar \(i): \(name) fehlt"); continue }
                    if abs(x - soll.x) > 0.001 || abs(y - soll.y) > 0.001 { fehler.append("Paar \(i): \(name) JS (\(x), \(y)) statt (\(soll.x), \(soll.y))") }
                }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}
#endif
