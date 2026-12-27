import SwiftUI
import QuickLookThumbnailing

/// Verknüpfungen mit dem Finder: auf der Karte, in der offenen Karte und im Kopf des Boards.
struct KanbanKartenVerweise: View {
    let karte: KanbanKarte
    @EnvironmentObject private var app: AppModell

    var body: some View {
        if !karte.verweise.isEmpty { KanbanKartenZiele(kanban: app.kanban, verweise: karte.verweise) }
    }
}

/// Eigene Ansicht, die das Board-Modell beobachtet: Der Stand (Anzahl, fehlt) kommt erst nach dem Nachsehen.
private struct KanbanKartenZiele: View {
    @ObservedObject var kanban: KanbanModell
    let verweise: [KanbanVerweis]
    @EnvironmentObject private var app: AppModell

    var body: some View {
        let fehlt = { (v: KanbanVerweis) in kanban.verweisStand[v.id]?.fehlt == true }
        let dateien = verweise.filter { !$0.istOrdner && !fehlt($0) }
        VStack(alignment: .leading, spacing: 4) {
            if !dateien.isEmpty {
                HStack(spacing: 6) {
                    ForEach(dateien.prefix(2)) { KanbanMiniatur(kanban: kanban, verweis: $0, kante: 48) }
                }
            }
            ForEach(verweise.filter { $0.istOrdner || fehlt($0) }) { zeile($0) }
        }
        .task(id: verweise) { kanban.sehNach(verweise.filter { kanban.verweisStand[$0.id] == nil }) }
    }

    @ViewBuilder private func zeile(_ v: KanbanVerweis) -> some View {
        let stand = kanban.verweisStand[v.id], fehlt = stand?.fehlt == true
        HStack(spacing: 6) {
            Image(systemName: fehlt ? "exclamationmark.triangle" : "folder.fill")
                .foregroundStyle(fehlt ? Design.status.warnung : Design.objektFarbe(3))
                .accessibilityHidden(true)
            Text(kanban.ort(v).lastPathComponent).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(fehlt ? Design.status.warnung : Design.text.primaer)
            Spacer(minLength: 4)
            Text(fehlt ? (v.istOrdner ? "Ordner fehlt" : "Datei fehlt") : stand?.anzahl.map(KanbanText.objekte) ?? "")
                .foregroundStyle(fehlt ? Design.status.warnung : Design.text.sekundaer)
                .layoutPriority(1)
        }
        .font(Design.schrift.klein)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous)
            .fill(fehlt ? Design.status.warnung.opacity(0.12) : Design.hoverFlaeche))
        if fehlt {
            Button("Neu verknüpfen …") { app.verknuepfeKanbanNeu(v) }
                .buttonStyle(.plain).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent)
        }
    }
}

struct KanbanKopfVerweise: View {
    @ObservedObject var kanban: KanbanModell
    let board: KanbanBoard
    @EnvironmentObject private var app: AppModell

    var body: some View {
        let stand = board.fortschritt
        FlussLayout(abstand: Design.abstand.s) {
            ForEach(board.verweise) { chip($0) }
            if stand.gesamt > 0 { fortschritt(stand.erledigt, stand.gesamt) }
        }
    }

    private func chip(_ v: KanbanVerweis) -> some View {
        let stand = kanban.verweisStand[v.id], fehlt = stand?.fehlt == true, url = kanban.ort(v)
        let zusatz = fehlt ? " · fehlt · Neu verknüpfen …" : stand?.anzahl.map { " · " + KanbanText.objekte($0) } ?? ""
        return Button {
            if fehlt { app.verknuepfeKanbanNeu(v) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: fehlt ? "exclamationmark.triangle" : v.istOrdner ? "folder.fill" : "doc.fill")
                    .foregroundStyle(fehlt ? Design.status.warnung : Design.objektFarbe(3))
                Text(KanbanText.kurz(url.lastPathComponent)).foregroundStyle(fehlt ? Design.status.warnung : Design.text.primaer)
                    + Text(zusatz).foregroundStyle(fehlt ? Design.status.warnung : Design.text.sekundaer)
            }
            .font(Design.schrift.klein.weight(.medium)).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 24)
            .background(Capsule().fill(fehlt ? Design.status.warnung.opacity(0.12) : Design.hoverFlaeche))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(fehlt ? "Fehlt: \(v.pfad)" : "Im Finder zeigen: \(url.path)")
        .contextMenu {
            if !fehlt { Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
            Button("Neu verknüpfen …") { app.verknuepfeKanbanNeu(v) }
            Button("Verknüpfung lösen") { kanban.aendere { $0.loese(verweis: v.id) } }
        }
    }

    private func fortschritt(_ erledigt: Int, _ gesamt: Int) -> some View {
        HStack(spacing: 7) {
            ZStack(alignment: .leading) {
                Capsule().fill(Design.hoverFlaeche)
                Capsule().fill(Design.status.ok).frame(width: 54 * CGFloat(erledigt) / CGFloat(gesamt))
            }
            .frame(width: 54, height: 5)
            Text("\(erledigt) von \(gesamt) erledigt").font(Design.schrift.zahl).foregroundStyle(Design.text.sekundaer)
        }
        .padding(.horizontal, 10).frame(height: 24)
        .background(Capsule().fill(Design.hoverFlaeche))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(erledigt) von \(gesamt) Karten erledigt")
    }
}

/// „Finder-Ordner“ und „Dateien“ in der offenen Karte.
struct KanbanDetailVerweise: View {
    @ObservedObject var kanban: KanbanModell
    let karte: KanbanKarte
    @EnvironmentObject private var app: AppModell

    var body: some View {
        let ordner = karte.verweise.filter(\.istOrdner), dateien = karte.verweise.filter { !$0.istOrdner }
        VStack(alignment: .leading, spacing: Design.abstand.l) {
            abschnitt("Finder-Ordner", knopf: ordner.isEmpty ? "Verknüpfen" : "Weiteren verknüpfen", ordner: true) {
                ForEach(ordner) { kasten($0) }
            }
            abschnitt("Dateien", knopf: "Hinzufügen", ordner: false) {
                ForEach(dateien) { dateiZeile($0) }
            }
        }
    }

    private func abschnitt<Inhalt: View>(_ titel: String, knopf: String, ordner: Bool, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(titel).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.text.sekundaer)
                Spacer()
                Button(knopf) { app.waehleKanbanVerweise(ordner: ordner, an: .karte(karte.id)) }
                    .buttonStyle(.plain).font(Design.schrift.klein.weight(.semibold)).foregroundStyle(Design.akzent)
                    .accessibilityLabel("\(titel): \(knopf)")
            }
            inhalt()
        }
    }

    private func kasten(_ v: KanbanVerweis) -> some View {
        let stand = kanban.verweisStand[v.id], fehlt = stand?.fehlt == true, url = kanban.ort(v)
        let farbe = fehlt ? Design.status.warnung : Design.objektFarbe(3)
        let inhalt = stand?.inhalt ?? []
        let rest = (stand?.anzahl ?? 0) - inhalt.count
        let unter = fehlt ? "Ordner fehlt" : [stand?.anzahl.map(KanbanText.objekte), stand?.geaendert.map { "geändert " + KanbanText.zeit($0) }]
            .compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Design.abstand.s) {
                Image(systemName: fehlt ? "exclamationmark.triangle" : "folder.fill").font(.system(size: 18)).foregroundStyle(farbe)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.lastPathComponent).font(Design.schrift.text.weight(.semibold)).foregroundStyle(Design.text.primaer)
                        .lineLimit(1).truncationMode(.middle)
                    Text(unter).font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(Design.abstand.s)
            .background(farbe.opacity(0.12))
            .help(url.path)
            .accessibilityElement(children: .combine)
            ForEach(Array(inhalt.enumerated()), id: \.offset) { _, e in
                HStack(spacing: 7) {
                    Image(systemName: e.istOrdner ? "folder" : "doc").foregroundStyle(Design.text.sekundaer).accessibilityHidden(true)
                    Text(e.name).foregroundStyle(Design.text.primaer).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    if let g = e.groesse { Text(KanbanText.groesse(g)).foregroundStyle(Design.text.sekundaer).layoutPriority(1) }
                }
                .font(Design.schrift.klein)
                .padding(.horizontal, Design.abstand.s).padding(.vertical, 3)
                .accessibilityElement(children: .combine)
            }
            if rest > 0 {
                Text("+ \(rest) weitere").font(Design.schrift.klein).foregroundStyle(Design.text.sekundaer)
                    .padding(.horizontal, Design.abstand.s).padding(.vertical, 3)
            }
            Trenner(.horizontal).padding(.top, 3)
            HStack(spacing: Design.abstand.s) {
                if fehlt { Button("Neu verknüpfen …") { app.verknuepfeKanbanNeu(v) } }
                else { Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                Button("Verknüpfung lösen") { kanban.aendere { $0.loese(verweis: v.id) } }
            }
            .controlSize(.small)
            .padding(Design.abstand.s)
        }
        .clipShape(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Design.radius.control, style: .continuous).strokeBorder(Design.kontur))
    }

    private func dateiZeile(_ v: KanbanVerweis) -> some View {
        let stand = kanban.verweisStand[v.id], fehlt = stand?.fehlt == true, url = kanban.ort(v)
        let oeffne = { if !fehlt { NSWorkspace.shared.open(url) } }
        let zeile = HStack(spacing: Design.abstand.s) {
            HStack(spacing: Design.abstand.s) {
                KanbanMiniatur(kanban: kanban, verweis: v, kante: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.lastPathComponent).font(Design.schrift.text.weight(.medium)).foregroundStyle(Design.text.primaer)
                        .lineLimit(1).truncationMode(.middle)
                    Text(fehlt ? "Datei fehlt" : stand?.groesse.map(KanbanText.groesse) ?? " ")
                        .font(Design.schrift.klein).foregroundStyle(fehlt ? Design.status.warnung : Design.text.sekundaer)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: oeffne)
            .help(fehlt ? "Fehlt: \(v.pfad)" : "Doppelklick öffnet: \(url.path)")
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Öffnen", oeffne)
            if !fehlt {
                IconKnopf(symbol: "folder", titel: "Im Finder zeigen", groesse: .klein) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            IconKnopf(symbol: "minus.circle", titel: "Verknüpfung lösen", groesse: .klein) { kanban.aendere { $0.loese(verweis: v.id) } }
        }
        return VStack(alignment: .leading, spacing: 2) {
            zeile
            if fehlt {
                Button("Neu verknüpfen …") { app.verknuepfeKanbanNeu(v) }
                    .buttonStyle(.plain).font(Design.schrift.klein.weight(.medium)).foregroundStyle(Design.akzent)
                    .padding(.leading, 40 + Design.abstand.s)   // unter dem Namen (Miniatur 34 + Rand)
            }
        }
        .contextMenu {
            if !fehlt {
                Button("Öffnen", action: oeffne)
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Button("Neu verknüpfen …") { app.verknuepfeKanbanNeu(v) }
            Button("Verknüpfung lösen") { kanban.aendere { $0.loese(verweis: v.id) } }
        }
    }
}

/// Vorschaubild einer verknüpften Datei – nur im Speicher, nichts landet in der Bibliothek.
struct KanbanMiniatur: View {
    @ObservedObject var kanban: KanbanModell
    let verweis: KanbanVerweis
    let kante: CGFloat
    @State private var bild: NSImage?

    private static let speicher: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 200; return c }()

    /// Ort und Änderungszeit; nil, solange noch nicht nachgesehen wurde oder das Ziel fehlt.
    private var schluessel: String? {
        guard let s = kanban.verweisStand[verweis.id], !s.fehlt, let ort = s.ort else { return nil }
        return "\(ort)|\(s.geaendert?.timeIntervalSince1970 ?? 0)"
    }

    static func lade(_ url: URL, schluessel: String) async -> NSImage? {
        if let gemerkt = speicher.object(forKey: schluessel as NSString) { return gemerkt }
        let anfrage = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 96, height: 96), scale: 2,
                                                   representationTypes: [.thumbnail, .icon])
        guard let neu = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: anfrage).nsImage else { return nil }
        speicher.setObject(neu, forKey: schluessel as NSString)
        return neu
    }

    var body: some View {
        Group {
            // Der Speicher wird gleich gelesen: Sonst flackerte die Karte beim Ziehen, und der Bild-Export bliebe leer.
            if let b = bild ?? schluessel.flatMap({ Self.speicher.object(forKey: $0 as NSString) }) {
                Image(nsImage: b).resizable().scaledToFit()
            } else {
                Image(systemName: kanban.verweisStand[verweis.id]?.fehlt == true ? "exclamationmark.triangle" : "doc")
                    .foregroundStyle(Design.text.sekundaer)
            }
        }
        .frame(width: kante, height: kante)
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Design.radius.chip, style: .continuous).fill(Design.hoverFlaeche))
        .accessibilityLabel(kanban.ort(verweis).lastPathComponent)
        .task(id: schluessel) {
            if let schluessel { bild = await Self.lade(kanban.ort(verweis), schluessel: schluessel) }
        }
    }
}

private enum KanbanText {
    static func objekte(_ n: Int) -> String { n == 1 ? "1 Objekt" : "\(n) Objekte" }
    static func groesse(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    /// Lange Namen im Kopf in der Mitte kürzen (dort gibt es keine feste Breite, an der der Text selbst kürzte).
    static func kurz(_ name: String) -> String { name.count <= 32 ? name : name.prefix(18) + "…" + name.suffix(12) }

    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateStyle = .medium; f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        f.formattingContext = .middleOfSentence   // „geändert heute“, nicht „Heute“
        return f
    }()
    static func zeit(_ d: Date) -> String { format.string(from: d) }
}
