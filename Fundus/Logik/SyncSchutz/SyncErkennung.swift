import Foundation
import Darwin

// Erkennt, ob der Sammlungsordner in einem Sync-/Netzordner liegt. Liest nur Metadaten und Ordnernamen, schreibt nichts.
// Zuverlässigkeit (auf diesem Mac gemessen): Marker im Ordnerbaum und isUbiquitousItem ▶ Pfadregeln ▶ Ordnernamen.
// Der klassische Nextcloud-Client ist über URLResourceValues NICHT sichtbar (isUbiquitousItem=nil, volumeIsLocal=true) – nur sein Marker verrät ihn.
// Doku: Werkzeuge/logik/p2-sync.md
enum SyncErkennung {
    struct Treffer: Equatable {
        let dienst: String
        let beleg: String      // „Marker“, „iCloud-API“, „Pfad“, „Ordnername“ (Ordnername = schwächstes Indiz)
    }

    struct Befund: Equatable {
        var treffer: [Treffer] = []
        var netzlaufwerk = false          // Volume nicht lokal (SMB/NFS/AFP/WebDAV …)
        var dateisystem = ""              // statfs f_fstypename, z. B. „apfs“
        var nurInCloud = false            // Fundus.db ist „dataless“: nicht lokal materialisiert (Optimierter Speicher)
        var istSync: Bool { !treffer.isEmpty }
        var namen: String { treffer.map(\.dienst).joined(separator: ", ") }
        /// Ordner, in dem außer FUNDUS auch ein Dienst oder ein anderer Rechner mitliest oder mitschreibt: dort kein WAL, Sperrdatei und Hinweise wichtig.
        var istGeteilt: Bool { istSync || netzlaufwerk || nurInCloud }
    }

    // MARK: Reine Logik

    /// Marker-Dateien im Ordner (nur Namen). `.sync_<hex>.db`/`._sync_<hex>.db`/`.csync_journal.db` = Journal des klassischen
    /// Nextcloud-/ownCloud-Clients (im Programm und im Wurzelordner ~/Nextcloud belegt); `.stfolder` = Syncthing
    /// (steht als „metadata files created by Syncthing“ in der Ausschlussliste des Nextcloud-Clients); `.dropbox` = Dropbox
    /// (Dokumentation, hier nicht prüfbar – nur zusätzlich zu den Pfadregeln für Dropbox-Ordner an anderem Ort).
    static func dienstAusNamen(_ namen: [String]) -> Treffer? {
        for n in namen {
            if n.range(of: #"^\._?sync_[0-9a-f]+\.db$|^\.csync_journal\.db$"#, options: .regularExpression) != nil {
                return Treffer(dienst: "Nextcloud", beleg: "Marker")
            }
        }
        if namen.contains(".stfolder") { return Treffer(dienst: "Syncthing", beleg: "Marker") }
        if namen.contains(".dropbox") { return Treffer(dienst: "Dropbox", beleg: "Marker") }
        return nil
    }

    /// Pfadregeln. iCloud-Pfad ist belegt; ~/Library/CloudStorage ist Apples Ort für File-Provider-Dienste (hier leer, nicht prüfbar);
    /// Ordnernamen direkt unter dem Home-Ordner sind nur Indizien.
    static func dienstAusPfad(_ pfad: String, home: String) -> Treffer? {
        let md = home + "/Library/Mobile Documents"
        if pfad == md || pfad.hasPrefix(md + "/") { return Treffer(dienst: "iCloud Drive", beleg: "Pfad") }
        let cs = home + "/Library/CloudStorage/"
        if pfad.hasPrefix(cs) {
            let anbieter = pfad.dropFirst(cs.count).prefix { $0 != "/" }.lowercased()
            let bekannt = [("dropbox", "Dropbox"), ("onedrive", "OneDrive"), ("googledrive", "Google Drive"),
                           ("nextcloud", "Nextcloud"), ("box", "Box"), ("icloud", "iCloud Drive")]
            return Treffer(dienst: bekannt.first { anbieter.hasPrefix($0.0) }?.1 ?? "Cloud-Dienst (File Provider)", beleg: "Pfad")
        }
        guard pfad.hasPrefix(home + "/") else { return nil }
        let erster = pfad.dropFirst(home.count + 1).prefix { $0 != "/" }.lowercased()
        let namen = [("dropbox", "Dropbox"), ("onedrive", "OneDrive"), ("google drive", "Google Drive"),
                     ("nextcloud", "Nextcloud"), ("owncloud", "Nextcloud"), ("kdrive", "kDrive")]
        if let t = namen.first(where: { erster.hasPrefix($0.0) }) { return Treffer(dienst: t.1, beleg: "Ordnername") }
        return nil
    }

    /// Dateisysteme, die kein lokales Volume sind (WAL und Dateisperren sind dort unzuverlässig bis unbenutzbar).
    static func istNetzDateisystem(typ: String, lokal: Bool) -> Bool {
        !lokal || ["smbfs", "nfs", "afpfs", "webdav", "cifs", "ftp"].contains(typ)
    }

    // MARK: Systemabfragen

    /// Dateizugriff (Metadaten, Ordnerlisten der Vorfahren): auf Netzlaufwerken oder bei Cloud-Platzhaltern kann er hängen –
    /// abseits des Main-Threads aufrufen. Kostet ca. 1 ms.
    static func pruefe(ordner: URL, home: String = NSHomeDirectory()) -> Befund {
        let fm = FileManager.default
        var b = Befund()
        // Je Dienst zählt der stärkste Beleg (ein Marker schlägt einen bloßen Ordnernamen).
        func melde(_ t: Treffer?) {
            guard let t else { return }
            let rang = ["Ordnername": 0, "Pfad": 1, "Marker": 2, "iCloud-API": 2]
            if let i = b.treffer.firstIndex(where: { $0.dienst == t.dienst }) {
                if rang[t.beleg, default: 0] > rang[b.treffer[i].beleg, default: 0] { b.treffer[i] = t }
            } else { b.treffer.append(t) }
        }

        let echt = ordner.resolvingSymlinksInPath().standardizedFileURL     // zuerst Symlinks auflösen, dann Präfixe vergleichen
        let homeEcht = URL(fileURLWithPath: home).resolvingSymlinksInPath().path
        // iCloud: gilt für den Ordner selbst und alles darunter (auch „Schreibtisch & Dokumente“, wenn eingeschaltet).
        // Die bloße Existenz von …/CloudDocs/Desktop beweist NICHTS (Altlast bei ausgeschalteter Option).
        if (try? echt.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true {
            melde(Treffer(dienst: "iCloud Drive", beleg: "iCloud-API"))
        }
        // Entlang der Vorfahren bis zum Home-Ordner (bzw. Volume-Wurzel): Pfadregeln + Marker.
        // Ein Pfadtreffer (iCloud, CloudStorage) genügt: dann wird nichts mehr aufgelistet (kein Zugriff auf ~/Library nötig, keine Rückfragen
        // des Systems). Ein bloßer Ordnername zählt nur als Indiz – der Marker weiter oben ist der stärkere Beleg, also weitersuchen.
        var u = echt
        while true {
            if let t = dienstAusPfad(u.path, home: homeEcht) {
                melde(t)
                if t.beleg == "Pfad" { break }
            }
            melde(dienstAusNamen((try? fm.contentsOfDirectory(atPath: u.path)) ?? []))
            let eltern = u.deletingLastPathComponent()
            if u.path == homeEcht || u.path == "/" || eltern.path == "/Volumes" || eltern.path == u.path { break }
            u = eltern
        }
        var s = statfs()
        if statfs(echt.path, &s) == 0 {
            b.dateisystem = withUnsafePointer(to: &s.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: 16) { String(cString: $0) } }
            b.netzlaufwerk = istNetzDateisystem(typ: b.dateisystem, lokal: (s.f_flags & UInt32(MNT_LOCAL)) != 0)
        }
        b.nurInCloud = istNurInCloud(echt.appendingPathComponent("Fundus.db"))
        return b
    }

    /// SF_DATALESS (sys/stat.h, 0x40000000): Datei besteht nur als Platzhalter; open()/read() lädt sie nach (blockiert, offline evtl. Fehler).
    static func istNurInCloud(_ datei: URL) -> Bool {
        var st = stat()
        return lstat(datei.path, &st) == 0 && (st.st_flags & 0x4000_0000) != 0
    }
}
