import Foundation

/// Nachsehen bei den Verknüpfungen der Kanban-Boards. Nur lesend: Fundus kopiert, verschiebt, schreibt und löscht keine
/// verknüpfte Datei. Alles hier liest die Platte (womöglich ein langsames Netzlaufwerk) – nie auf dem Hauptthread aufrufen.
extension KanbanVerweis {
    /// Neue Verknüpfung; nil = das Ziel gibt es nicht.
    static func von(_ url: URL) -> KanbanVerweis? {
        let url = url.standardizedFileURL
        guard let ordner = istEchterOrdner(url.path) else { return nil }
        return KanbanVerweis(pfad: url.path, lesezeichen: Lesezeichen.erzeuge(url), istOrdner: ordner)
    }

    /// Pakete (.pages, .app …) zählen als Datei, wie auf der Leinwand. nil = gibt es nicht.
    private static func istEchterOrdner(_ pfad: String) -> Bool? {
        guard let w = try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { return nil }
        return w.isDirectory == true && w.isPackage != true
    }

    /// Wo das Ziel jetzt liegt: am gemerkten Pfad, sonst dort, wohin das Lesezeichen es verfolgt (verschoben, umbenannt).
    /// nil = es fehlt (auch: liegt im Papierkorb). Ohne Rückfrage und ohne ein Laufwerk einzuhängen.
    /// shortcut: der neue Ort steht nur im Stand, nicht in der Bibliothek; nachtragen, falls Lesezeichen dafür nicht reichen.
    func fundort() -> String? {
        if Self.istEchterOrdner(pfad) == istOrdner { return pfad }
        var veraltet = false   // nach jedem Umbenennen wahr – kein Grund, den Treffer zu verwerfen
        guard let daten = lesezeichen.flatMap({ Data(base64Encoded: $0) }),
              let neu = try? URL(resolvingBookmarkData: daten, options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &veraltet),
              !neu.path.contains("/.Trash"), Self.istEchterOrdner(neu.path) == istOrdner else { return nil }
        return neu.path
    }

    func stand() -> KanbanVerweisStand {
        guard let ort = fundort() else { return KanbanVerweisStand(fehlt: true) }
        let url = URL(fileURLWithPath: ort)
        let werte = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        var s = KanbanVerweisStand(ort: ort, geaendert: werte?.contentModificationDate)
        guard istOrdner else {
            s.groesse = werte?.fileSize.map(Int64.init)
            return s
        }
        let (liste, anzahl) = OrdnerInhalt.uebersicht(url, maximal: 3)
        // „0“ kann auch „nicht lesbar“ heißen (fehlende Freigabe) – dann lieber keine Zahl.
        if anzahl > 0 || (try? FileManager.default.contentsOfDirectory(atPath: ort)) != nil { s.anzahl = anzahl }
        s.inhalt = liste.map { e in
            let groesse = e.istOrdner ? nil : (try? url.appendingPathComponent(e.name).resourceValues(forKeys: [.fileSizeKey]))?.fileSize
            return KanbanVerweisStand.Zeile(name: e.name, istOrdner: e.istOrdner, groesse: groesse.map(Int64.init))
        }
        return s
    }
}
