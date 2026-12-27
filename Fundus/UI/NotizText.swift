import SwiftUI
import AppKit

/// Zeigt den (Markdown-)Text einer Notiz formatiert an: **fett**, *kursiv*,
/// Aufzählungen („- ") und abhakbare Checklisten („- [ ] " / „- [x] ").
struct NotizInhalt: View {
    let text: String
    let font: Font
    let farbe: Color
    var platzhalter: String = ""
    let toggle: (Int) -> Void          // Checklisten-Zeile i an-/abhaken

    private var zeilen: [String] { text.components(separatedBy: "\n") }

    var body: some View {
        if text.isEmpty {
            Text(platzhalter).font(font).foregroundStyle(farbe.opacity(0.75))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(zeilen.enumerated()), id: \.offset) { i, z in
                    zeile(i, z)
                }
            }
            .fixedSize(horizontal: false, vertical: true)   // natürliche Höhe: zu viel Text läuft über (das Blatt schneidet ab), statt Zeilen mit „…“ zu quetschen
            .font(font)
            .foregroundStyle(farbe)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder private func zeile(_ i: Int, _ z: String) -> some View {
        if let (an, rest) = Self.checkliste(z) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Button { toggle(i) } label: {
                    Image(systemName: an ? "checkmark.square.fill" : "square")
                        .foregroundStyle(an ? farbe : farbe.opacity(0.8))   // Textfarbe: auf Pastell und Leinwand gleich lesbar
                }
                .buttonStyle(.plain)
                .help(an ? "Häkchen entfernen" : "Abhaken")
                .accessibilityLabel(an ? "Erledigt" : "Offen")
                .accessibilityHint(an ? "Häkchen entfernen" : "Abhaken")
                inline(rest).strikethrough(an, color: farbe.opacity(0.6))   // „erledigt“ trägt das Durchstreichen, nicht eine Abblendung (Kontrast)
                Spacer(minLength: 0)
            }
        } else if let rest = Self.aufzaehlung(z) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("•")
                inline(rest)
                Spacer(minLength: 0)
            }
        } else if z.isEmpty {
            Text(" ")
        } else {
            inline(z)
        }
    }

    /// Inline-Markdown (fett/kursiv) – Rest bleibt als Klartext.
    private func inline(_ s: String) -> Text {
        if let a = try? AttributedString(
            markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(a)
        }
        return Text(s)
    }

    // MARK: Zeilen erkennen

    /// Text mit umgeschaltetem Häkchen in Zeile `index`; nil, wenn dort keine Checkliste steht.
    static func abgehakt(_ text: String, zeile index: Int) -> String? {
        var zeilen = text.components(separatedBy: "\n")
        guard zeilen.indices.contains(index),
              let r = zeilen[index].range(of: #"^(\s*)-\s\[( |x|X)\]\s"#, options: .regularExpression) else { return nil }
        let marke = zeilen[index][r]
        let neu = marke.contains("[ ]") ? marke.replacingOccurrences(of: "[ ]", with: "[x]")
            : marke.replacingOccurrences(of: "[x]", with: "[ ]").replacingOccurrences(of: "[X]", with: "[ ]")
        zeilen[index].replaceSubrange(r, with: neu)
        return zeilen.joined(separator: "\n")
    }

    /// Checkliste: liefert (abgehakt, Resttext) oder nil.
    static func checkliste(_ z: String) -> (Bool, String)? {
        let t = z.drop(while: { $0 == " " })
        guard t.hasPrefix("- [") else { return nil }
        let nach = t.dropFirst(2)   // nach „- "
        if nach.hasPrefix("[ ] ") || nach == "[ ]" { return (false, String(nach.dropFirst(min(4, nach.count)))) }
        let lower = nach.lowercased()
        if lower.hasPrefix("[x] ") || lower == "[x]" { return (true, String(nach.dropFirst(min(4, nach.count)))) }
        return nil
    }

    /// Aufzählung („- "/„* "/„• "), aber KEINE Checkliste: liefert Resttext oder nil.
    static func aufzaehlung(_ z: String) -> String? {
        if checkliste(z) != nil { return nil }
        let t = z.drop(while: { $0 == " " })
        for marke in ["- ", "* ", "• "] where t.hasPrefix(marke) {
            return String(t.dropFirst(marke.count))
        }
        return nil
    }
}

/// AppKit-gestützter Editor für den Notiz-Rohtext (Markdown). Bietet echte
/// Textauswahl, über die die Formatierungsleiste **fett**/*kursiv*/Listen setzt.
struct RichNotizEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var befehl: NotizFormat?
    var groesse: CGFloat
    var farbe: NSColor
    var fokusBeiStart: Bool = true
    var onEnde: () -> Void = {}
    /// Gesetzt: hineingezogene Dateien gehen hierhin statt als Pfad in den Text.
    var dateien: (([URL]) -> Void)?
    var dateiSchwebt: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = NotizTextView()
        tv.dateien = dateien; tv.schwebt = dateiSchwebt
        if dateien != nil {   // langer Text in fester Höhe: mitwachsen und rollen
            tv.setAccessibilityLabel("Notiz")
            tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            tv.autoresizingMask = [.width]
        }
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.font = .systemFont(ofSize: groesse)
        tv.textColor = farbe
        tv.insertionPointColor = farbe
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.string = text
        context.coordinator.textView = tv

        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none

        if fokusBeiStart {
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            }
        }
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let tv = nsView.documentView as? NotizTextView else { return }
        context.coordinator.parent = self
        tv.dateien = dateien; tv.schwebt = dateiSchwebt
        if tv.string != text {
            tv.string = text
            // Von außen ersetzt (Checkliste, Widerrufen des Boards): Die alten Schritte zeigen auf Stellen, die es nicht mehr gibt.
            if dateien != nil { context.coordinator.widerrufen.removeAllActions() }
        }
        if tv.font?.pointSize != groesse { tv.font = .systemFont(ofSize: groesse) }
        tv.textColor = farbe
        tv.insertionPointColor = farbe
        if let b = befehl {
            context.coordinator.wende(b, auf: tv)
            DispatchQueue.main.async {
                self.befehl = nil
                self.text = tv.string
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichNotizEditor
        weak var textView: NSTextView?
        /// Karten-Notiz (mit `dateien`): eigener Stapel je Feld statt des gemeinsamen Stapels des Fensters.
        let widerrufen = UndoManager()
        init(_ p: RichNotizEditor) { parent = p }
        func undoManager(for view: NSTextView) -> UndoManager? { parent.dateien == nil ? view.window?.undoManager : widerrufen }

        func textDidChange(_ note: Notification) {
            guard let tv = note.object as? NSTextView else { return }
            parent.text = tv.string
        }
        func textDidEndEditing(_ note: Notification) { parent.onEnde() }

        func wende(_ b: NotizFormat, auf tv: NSTextView) {
            switch b {
            case .fett:       umschliesse(tv, "**")
            case .kursiv:     umschliesse(tv, "*")
            case .liste:      zeilenPrefix(tv, "- ")
            case .checkliste: zeilenPrefix(tv, "- [ ] ")
            }
        }

        /// Auswahl mit einer Marke umschließen (oder Marken am Cursor einsetzen).
        private func umschliesse(_ tv: NSTextView, _ marke: String) {
            let s = tv.string as NSString
            let sel = tv.selectedRange()
            let innen = s.substring(with: sel)
            let neu = marke + innen + marke
            if tv.shouldChangeText(in: sel, replacementString: neu) {
                tv.replaceCharacters(in: sel, with: neu)
                tv.didChangeText()
            }
            let m = (marke as NSString).length
            if innen.isEmpty {
                tv.setSelectedRange(NSRange(location: sel.location + m, length: 0))
            } else {
                tv.setSelectedRange(NSRange(location: sel.location + m, length: (innen as NSString).length))
            }
        }

        /// Jede Zeile der Auswahl (bzw. die Cursorzeile) mit einem Präfix versehen.
        private func zeilenPrefix(_ tv: NSTextView, _ prefix: String) {
            let s = tv.string as NSString
            let bereich = s.lineRange(for: tv.selectedRange())
            let block = s.substring(with: bereich)
            let hatNL = block.hasSuffix("\n")
            var zeilen = block.components(separatedBy: "\n")
            if hatNL { zeilen.removeLast() }
            zeilen = zeilen.map { prefix + $0 }
            var neu = zeilen.joined(separator: "\n")
            if hatNL { neu += "\n" }
            if tv.shouldChangeText(in: bereich, replacementString: neu) {
                tv.replaceCharacters(in: bereich, with: neu)
                tv.didChangeText()
            }
        }
    }
}

/// AppKit fügt beim Ablegen einer Datei ihren Pfad in den Text ein. Ist `dateien` gesetzt, nimmt das Feld sie stattdessen selbst.
final class NotizTextView: NSTextView {
    var dateien: (([URL]) -> Void)?
    var schwebt: (Bool) -> Void = { _ in }

    private func urls(_ zug: NSDraggingInfo) -> [URL] {
        guard dateien != nil else { return [] }
        return zug.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ zug: NSDraggingInfo) -> NSDragOperation {
        if urls(zug).isEmpty { return super.draggingEntered(zug) }
        schwebt(true); return .link
    }
    override func draggingUpdated(_ zug: NSDraggingInfo) -> NSDragOperation { urls(zug).isEmpty ? super.draggingUpdated(zug) : .link }
    override func draggingExited(_ zug: NSDraggingInfo?) { schwebt(false); super.draggingExited(zug) }
    override func prepareForDragOperation(_ zug: NSDraggingInfo) -> Bool { urls(zug).isEmpty ? super.prepareForDragOperation(zug) : true }
    override func performDragOperation(_ zug: NSDraggingInfo) -> Bool {
        let gezogen = urls(zug)
        if gezogen.isEmpty { return super.performDragOperation(zug) }
        schwebt(false); dateien?(gezogen); return true
    }
}
