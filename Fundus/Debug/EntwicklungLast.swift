#if DEBUG
import AppKit
import Foundation
import Darwin

// Lastprobe für große Leinwände (Leistung): ein künstlich gefüllter Lauf plus ein Wächter, der jede Runloop-Runde des Haupt-Threads
// über 50 ms ins Wächter-Log schreibt. Alles nur in der Lauf-Bibliothek (Demo) – nie in einer echten.
//   -FundusViele N       legt zusätzlich N Karten (+ N/10 Zettel, N/100 Mappen, N/10 Verbindungen) in Leinwand 1 an
//   -FundusWache PFAD    Wächter-Log (*.log unter /private/tmp oder dem Cache)
//   -FundusStress NAME   Reihe schneller Aktionen: schwenken | zoomen | tippen | ziehen | alleloeschen | export | alles
// Beispiel (Messung nur mit einer -O-Kopie sinnvoll, Debug ist um ein Vielfaches langsamer):
//   dev-run.sh --behalten --lebensdauer 400 -- -FundusViele 1000 -FundusWache /private/tmp/x/wache.log -FundusStress schwenken

final class WachLog: @unchecked Sendable {
    static let shared = WachLog()
    private let schloss = NSLock()
    private var datei: FileHandle?
    private let t0 = CFAbsoluteTimeGetCurrent()

    func oeffne(_ pfad: String) {
        FileManager.default.createFile(atPath: pfad, contents: nil)
        datei = FileHandle(forWritingAtPath: pfad)
    }
    func schreibe(_ s: String) {
        schloss.lock(); defer { schloss.unlock() }
        datei?.write(Data((String(format: "%8.3f ", CFAbsoluteTimeGetCurrent() - t0) + s + "\n").utf8))
    }
}

private final class WachKasten {
    var start = CFAbsoluteTimeGetCurrent()
    var schritt = "-"
    var schwelle = 50.0
    var laengste: [String: Double] = [:]
    var summe: [String: Double] = [:]
    var ueber200: [String: Int] = [:]
}

@MainActor
enum Last {
    private static let kasten = WachKasten()
    private static var wacheAn = false

    static func log(_ s: String) { WachLog.shared.schreibe(s) }

    private static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var anzahl = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(anzahl)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &anzahl) }
        }
        return ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    static func starteWache() {
        guard !wacheAn, let pfad = UserDefaults.standard.string(forKey: "FundusWache") else { return }
        wacheAn = true
        WachLog.shared.oeffne(pfad)
        log("WACHE an, Footprint \(Int(footprintMB())) MB")
        let k = kasten
        let anfang = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, Int(Int32.min)) { _, _ in
            k.start = CFAbsoluteTimeGetCurrent()
        }
        let ende = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, Int(Int32.max)) { _, _ in
            let ms = (CFAbsoluteTimeGetCurrent() - k.start) * 1000
            k.summe[k.schritt, default: 0] += ms
            k.laengste[k.schritt] = max(k.laengste[k.schritt] ?? 0, ms)
            if ms > 200 { k.ueber200[k.schritt, default: 0] += 1 }
            if ms > k.schwelle { WachLog.shared.schreibe(String(format: "BUSY %.0f ms [%@]", ms, k.schritt)) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), anfang, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), ende, .commonModes)
    }

    // MARK: Große Bibliothek

    static func fuelle(_ app: AppModell) async {
        let d = UserDefaults.standard
        guard let wert = d.string(forKey: "FundusViele") else { return }
        guard let n = Int(wert), n > 0, n <= 20000 else { Entwicklung.warne("-FundusViele „\(wert)“: erwartet eine Zahl von 1 bis 20000"); return }
        guard let ort = app.dbOrt, let ablage = try? Ablage(dbURL: ort.appendingPathComponent("Fundus.db")) else {
            Entwicklung.warne("-FundusViele: Bibliothek nicht zu öffnen"); return
        }
        let t0 = Date()
        let vorlage = await ablage.ladeBoard(1).eintraege.first { $0.vorschau != nil && $0.istDatei }
        let dir = ort.appendingPathComponent("Grossdateien", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var ids: [Int] = []
        for i in 0..<n {
            let url = dir.appendingPathComponent(String(format: "Dokument_%05d.txt", i))
            try? Data("Dokument \(i) Konzept Angebot\n".utf8).write(to: url)
            guard let e = await ablage.fuegeEin(url: url, board: 1, x: 3000 + Double(i % 70) * 230, y: Double(i / 70) * 250) else { continue }
            ids.append(e.id)
            if i % 5 != 4, let v = vorlage?.vorschau { await ablage.setzeVorschau(e.id, v) }
            await ablage.setzeInhalt(e.id, name: e.name, inhalt: "Dokument \(i) Konzept Angebot wort\(i % 50) kunde\(i % 40)")
            if i % 3 != 0 { _ = await ablage.setzeTags(e.id, "projekt\(i % 12) kunde\(i % 40)") }
        }
        for m in 0..<max(n / 100, 1) {
            guard let o = await ablage.fuegeOrdner(board: 1, x: 3000 + Double(m % 20) * 500, y: -900 - Double(m / 20) * 400) else { continue }
            for k in 0..<20 where m * 20 + k < ids.count { await ablage.setzeKarteOrdner(ids[m * 20 + k], ordnerID: o.id) }
            if m % 2 == 0 { await ablage.setzeOrdnerEingeklappt(o.id, true) }
        }
        for z in 0..<(n / 10) {
            if let nz = await ablage.fuegeNotiz(board: 1, x: 3000 + Double(z % 50) * 300, y: -2000 - Double(z / 50) * 200, zettel: z % 2 == 0, farbe: z % 6) {
                await ablage.setzeNotizText(nz.id, "Zettel \(z): synthetischer Text")
            }
        }
        var verbunden = 0
        for k in 0..<max(ids.count - 1, 0) where verbunden < n / 10 {
            if await ablage.fuegeVerbindung(board: 1, von: .karte(ids[k]), nach: .karte(ids[min(k + 3, ids.count - 1)])) != nil { verbunden += 1 }
        }
        await ablage.checkpoint()
        Entwicklung.logge(String(format: "Last: %d Karten, %d Verbindungen in %.1f s angelegt", ids.count, verbunden, Date().timeIntervalSince(t0)))
    }

    // MARK: Stress

    /// `n` Aktionen im Abstand `intervall`; die Wächter-Zahlen stehen danach unter `name` im Log.
    private static func lauf(_ name: String, _ n: Int, intervall: Double = 0.016, _ aktion: (Int) -> Void) async {
        kasten.schritt = name
        kasten.summe[name] = 0
        log(String(format: "SCHRITT %@ | Footprint %.0f MB", name, footprintMB()))
        let t = Date()
        for i in 0..<n {
            aktion(i)
            try? await Task.sleep(nanoseconds: UInt64(intervall * 1e9))
        }
        try? await Task.sleep(nanoseconds: 400_000_000)
        log(String(format: "ERGEBNIS %@: Dauer %.2f s, längste Runde %.0f ms, >200 ms: %d, Summe aller Runden %.0f ms (%.0f ms je Schritt), Footprint %.0f MB",
                   name, Date().timeIntervalSince(t) - 0.4, kasten.laengste[name] ?? 0, kasten.ueber200[name] ?? 0,
                   kasten.summe[name] ?? 0, (kasten.summe[name] ?? 0) / Double(max(n, 1)), footprintMB()))
    }

    static func stress(_ app: AppModell) async {
        guard let name = UserDefaults.standard.string(forKey: "FundusStress") else { return }
        let bekannt = ["schwenken", "zoomen", "tippen", "ziehen", "alleloeschen", "export", "alles"]
        guard bekannt.contains(name) else { Entwicklung.warne("-FundusStress „\(name)“: erwartet \(bekannt.joined(separator: "|"))"); return }
        starteWache()
        log("STRESS \(name): Karten \(app.eintraege.count), Zettel \(app.notizen.count), Mappen \(app.ordnerListe.count), Verbindungen \(app.verbindungen.count)")
        await Entwicklung.pause(1.5)
        let mitte = CGPoint(x: 3000 + 35.0 * 230, y: Double(app.eintraege.count / 70 / 2) * 250)
        func will(_ s: String) -> Bool { name == "alles" || name == s }
        if will("schwenken") {
            for z in [1.0, 0.5, 0.25] {
                app.zoomStufe(z / app.zoom)
                app.zentriereLeinwand(mitte)
                await Entwicklung.pause(2)
                await lauf("schwenken-\(Int(z * 100))", 120) { i in app.schwenkeUm(dx: i < 60 ? 30 : -30, dy: i < 60 ? 18 : -18) }
            }
        }
        if will("zoomen") {
            app.zoom = 1; app.zentriereLeinwand(mitte)
            await Entwicklung.pause(1)
            let p = CGPoint(x: app.leinwandGroesse.width / 2, y: app.leinwandGroesse.height / 2)
            await lauf("zoomen", 80) { i in app.zoomAnPunkt(i < 40 ? 0.93 : 1 / 0.93, punkt: p) }
        }
        if will("tippen") {
            app.zoom = 1; app.zentriereLeinwand(mitte)
            await Entwicklung.pause(2)
            app.oeffnePalette()
            await Entwicklung.pause(1)
            let text = "Dokument 12"
            await lauf("tippen", text.count, intervall: 0.5) { i in app.paletteText = String(text.prefix(i + 1)) }
            app.zeigePalette = false
        }
        if will("ziehen") {
            app.zoom = 0.5; app.zentriereLeinwand(mitte)
            await Entwicklung.pause(2)
            // Die 300 Karten rund um die Bildmitte markieren und wie mit der Maus in 60 Schritten ziehen, dann loslassen.
            let nah = app.eintraege.sorted { hypot($0.x - mitte.x, $0.y - mitte.y) < hypot($1.x - mitte.x, $1.y - mitte.y) }.prefix(300)
            app.markierung = Set(nah.map { .karte($0.id) })
            await Entwicklung.pause(2)
            await lauf("ziehen", 60) { i in app.ziehe(um: CGSize(width: Double(i + 1) * 4, height: Double(i + 1) * 2)) }
            await lauf("loslassen", 1, intervall: 0) { _ in app.beendeZug() }
            await Entwicklung.pause(5)
            await vergleiche(app, "nach dem Ziehen")
        }
        if will("alleloeschen") {
            let vorher = app.eintraege.count
            app.markiereBereich(CGRect(x: -100_000, y: -100_000, width: 1_000_000, height: 1_000_000))
            await Entwicklung.pause(1.5)
            await lauf("loeschen", 1, intervall: 0) { _ in app.entferneMarkierung() }
            await Entwicklung.pause(8)
            await vergleiche(app, "nach dem Löschen (vorher \(vorher), jetzt \(app.eintraege.count))")
            await lauf("widerrufen", 1, intervall: 0) { _ in app.rueckgaengig() }
            await Entwicklung.pause(10)
            await vergleiche(app, "nach dem Widerrufen (erwartet \(vorher), im Speicher \(app.eintraege.count))")
        }
        if will("export"), let inhalt = app.inhaltRechteck() {
            let rect = inhalt.insetBy(dx: -48, dy: -48)
            let t = Date()
            let png = LeinwandExport.bild(app, rect: rect, skala: CGFloat(Exportgroesse.skala(fuer: rect.size).skala ?? 0.25))
            log(String(format: "EXPORT PNG: %d KB in %.2f s, Footprint %.0f MB", (png?.count ?? 0) / 1024, Date().timeIntervalSince(t), footprintMB()))
        }
        log(String(format: "STRESS %@ fertig. Footprint %.0f MB", name, footprintMB()))
        try? await Task.sleep(nanoseconds: 300_000_000)
        exit(0)
    }

    /// Stimmt die Datenbank mit dem Speicher überein? (Anzahl und Position aller Karten der aktiven Leinwand.)
    private static func vergleiche(_ app: AppModell, _ wann: String) async {
        guard let ort = app.dbOrt, let db = try? Datenbank(pfad: ort.appendingPathComponent("Fundus.db").path) else { return }
        let zeilen = db.lies("SELECT id,x,y FROM eintrag WHERE board_id=?", [.ganz(app.aktivBoard)]) { ($0.ganz(0), $0.komma(1), $0.komma(2)) }
        let inDB = Dictionary(zeilen.map { ($0.0, ($0.1, $0.2)) }, uniquingKeysWith: { a, _ in a })
        let abweichend = app.eintraege.filter { e in inDB[e.id].map { abs($0.0 - e.x) > 0.5 || abs($0.1 - e.y) > 0.5 } ?? true }.count
        log("VERGLEICH \(wann): Speicher \(app.eintraege.count) Karten, Datenbank \(zeilen.count), abweichend \(abweichend)")
    }
}
#endif
