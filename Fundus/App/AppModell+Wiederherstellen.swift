import AppKit

/// „Sicherung zurückspielen“ (Einstellungen). Die Dateiarbeit steht in `Speicher/Wiederherstellung.swift`.
extension AppModell {
    func waehleSicherungZumZurueckspielen() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Zurückspielen"
        panel.message = "Eine Sicherung wählen: eine Datei „Fundus-….db“ (regulär) oder den Ordner einer Wochen-Sicherung."
        panel.directoryURL = backupOrt?.appendingPathComponent("Fundus-Sicherung", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let frage = NSAlert()
        frage.messageText = "Sicherung „\(url.lastPathComponent)“ zurückspielen?"
        frage.informativeText = "Die geöffnete Bibliothek wird auf den Stand der Sicherung gesetzt. Alles, was danach entstanden ist, "
            + "steht dann nicht mehr darin. Der jetzige Stand wird vorher als Kopie im Bibliotheksordner abgelegt."
        frage.addButton(withTitle: "Abbrechen")
        frage.addButton(withTitle: "Zurückspielen").hasDestructiveAction = true
        guard frage.runModal() == .alertSecondButtonReturn else { return }

        Task {
            let meldung = await spieleSicherungZurueck(url)
            let ergebnis = NSAlert()
            ergebnis.messageText = meldung.ok ? "Sicherung zurückgespielt" : "Nicht zurückgespielt"
            ergebnis.informativeText = meldung.text
            ergebnis.runModal()
        }
    }
}
