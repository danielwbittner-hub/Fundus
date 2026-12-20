import Foundation
import zlib

extension HTMLExport {

    struct ZipErgebnis { var bytes: Int; var ausgelassen: Int }

    /// Packt `ordner` mit seinem Namen als oberster Ebene unkomprimiert nach `ziel` (das darf noch nicht existieren).
    /// Eigener Schreiber statt `ditto`/`zip`: Beide schreiben Namen ohne das UTF-8-Kennzeichen (Bit 11); der Windows-Explorer liest
    /// Umlaute dann als CP437, und die Links im Betrachter liefen ins Leere (geprüft); `ditto` packt dazu ohne Extra-Schalter
    /// `._*`-Einträge mit den erweiterten Attributen (Download-Adresse) ein. Hier: NFC-Namen mit Kennzeichen, nur Namen relativ zum Ordner,
    /// keine Attribute, Rechte fest 644/755.
    /// shortcut: Zip32 ohne Kompression – Beilagen (PDF, Bilder) sind meist schon komprimiert, index.html liegt im einstelligen MB-Bereich;
    /// über 4 GB oder 65 535 Einträge → `Fehler.zipZuGross` (Ordner bleibt). Symbolische Verknüpfungen (z. B. in kopierten Paketen wie .key/.rtfd; Finder-Aliasse sind normale Dateien) werden ausgelassen und gezählt.
    /// Geschrieben wird in eine Teildatei, die erst am Ende umbenannt wird; bei Fehler/Abbruch bleibt nichts zurück.
    static func zippe(_ ordner: URL, nach ziel: URL) throws -> ZipErgebnis {
        let fm = FileManager.default
        var liste: [(name: String, pfad: String?, datum: Date)] = []     // pfad nil = Ordnereintrag
        var ausgelassen = 0, gesamt = 0
        func sammle(_ rel: String, _ pfad: String) throws {
            for n in try fm.contentsOfDirectory(atPath: pfad).sorted() where n != ".DS_Store" {
                try Task.checkCancellation()
                let p = pfad + "/" + n, r = rel + "/" + n.precomposedStringWithCanonicalMapping
                let attr = try fm.attributesOfItem(atPath: p)
                let datum = (attr[.modificationDate] as? Date) ?? Date()
                switch attr[.type] as? FileAttributeType {
                case .typeDirectory?: liste.append((r + "/", nil, datum)); try sammle(r, p)
                case .typeRegular?: liste.append((r, p, datum)); gesamt += (attr[.size] as? NSNumber)?.intValue ?? 0
                default: ausgelassen += 1
                }
            }
        }
        let wurzel = ordner.lastPathComponent.precomposedStringWithCanonicalMapping
        liste.append((wurzel + "/", nil, Date()))
        try sammle(wurzel, ordner.path)
        guard liste.count <= 0xFFFF, gesamt < 0xF000_0000 else { throw Fehler.zipZuGross }

        let teil = ziel.deletingLastPathComponent().appendingPathComponent("." + ziel.lastPathComponent + ".teil")
        guard fm.createFile(atPath: teil.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        var fertig = false
        defer { if !fertig { try? fm.removeItem(at: teil) } }
        let aus = try FileHandle(forWritingTo: teil)
        var pos = 0
        var zentral = Data()
        func schreibe(_ d: Data) throws { try aus.write(contentsOf: d); pos += d.count }

        for e in liste {
            try Task.checkCancellation()
            let name = Data(e.name.utf8)
            guard name.count <= 0xFFFF else { throw Fehler.zipZuGross }
            let dos = dosZeit(e.datum), kopfPos = pos
            // Lokaler Kopf: CRC und Größen sind noch nicht bekannt und werden nach dem Lesen nachgetragen.
            try schreibe(satz(u32(0x0403_4B50), u16(20), u16(0x0800), u16(0), u16(dos.zeit), u16(dos.datum), u32(0), u32(0), u32(0), u16(name.count), u16(0), name))
            var crc: UInt = 0, n = 0
            if let pfad = e.pfad {
                let quelle = try FileHandle(forReadingFrom: URL(fileURLWithPath: pfad))
                defer { try? quelle.close() }
                while let stueck = try quelle.read(upToCount: 1 << 20), !stueck.isEmpty {
                    try Task.checkCancellation()
                    crc = stueck.withUnsafeBytes { crc32(crc, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }
                    try schreibe(stueck)
                    n += stueck.count
                    guard pos < 0xF000_0000 else { throw Fehler.zipZuGross }     // die Datei ist während des Exports gewachsen
                }
                try aus.seek(toOffset: UInt64(kopfPos + 14))
                try aus.write(contentsOf: satz(u32(Int(crc)), u32(n), u32(n)))
                try aus.seekToEnd()
            }
            let modus = e.pfad == nil ? (0o040755 << 16) | 0x10 : 0o100644 << 16
            zentral += satz(u32(0x0201_4B50), u16(0x0314), u16(20), u16(0x0800), u16(0), u16(dos.zeit), u16(dos.datum),
                            u32(Int(crc)), u32(n), u32(n), u16(name.count), u16(0), u16(0), u16(0), u16(0), u32(modus), u32(kopfPos), name)
        }
        let zentralStart = pos
        try schreibe(zentral)
        try schreibe(satz(u32(0x0605_4B50), u16(0), u16(0), u16(liste.count), u16(liste.count), u32(zentral.count), u32(zentralStart), u16(0)))
        try aus.close()
        try fm.moveItem(at: teil, to: ziel)
        fertig = true
        return ZipErgebnis(bytes: pos, ausgelassen: ausgelassen)
    }

    private static func satz(_ teile: Data...) -> Data { teile.reduce(into: Data()) { $0 += $1 } }
    private static func u16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(truncatingIfNeeded: v).littleEndian) { Data($0) } }
    private static func u32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).littleEndian) { Data($0) } }

    /// MS-DOS-Zeitstempel in Ortszeit (Jahre 1980–2107).
    private static func dosZeit(_ d: Date) -> (zeit: Int, datum: Int) {
        let c = Calendar(identifier: .gregorian).dateComponents(in: .current, from: d)
        let jahr = min(max(c.year ?? 1980, 1980), 2107)
        return (((c.hour ?? 0) << 11) | ((c.minute ?? 0) << 5) | ((c.second ?? 0) / 2),
                ((jahr - 1980) << 9) | ((c.month ?? 1) << 5) | (c.day ?? 1))
    }
}
