import SwiftUI

/// Erkannte Farbe (deutscher Name, wie ihn die Bildanalyse als Schlagwort vorschlägt) → Platz in `Design.objektFarben`. Die Farben der
/// Palette sind die einzigen, die sich als Objektfarbe setzen lassen (und so mit dem Farbwähler und `linkFarbe` zusammenpassen);
/// schwarz, weiß und grau haben keinen Punkt, sie bleiben Schlagworte.
enum Vorschlagsfarbe {
    static func index(_ name: String) -> Int? {
        switch name.lowercased() {
        case "violett": return 0
        case "türkis": return 1
        case "grün": return 2
        case "orange", "gelb", "braun": return 3   // Bernstein
        case "rot", "rosa": return 4               // Rose
        case "blau": return 5
        default: return nil
        }
    }
}

/// Zweite Zeile des Inspektors einer Datei-Karte: „Vorschläge“ (Schlagwort-Chips zum Übernehmen oder Verwerfen) und „Beschreibung“
/// (Kurzbeschreibung, auf Wunsch als Kommentar). Erscheint nur, wenn eine Stufe der Tag-Vorschläge an ist und es etwas zu zeigen gibt.
/// Nichts davon ändert eine Karte ungefragt: Jede Änderung ist ein Klick und ein Schritt für „Widerrufen“.
struct VorschlagsZeile: View {
    @EnvironmentObject var app: AppModell
    @ObservedObject var modell: IntelligenzModell
    let karte: Eintrag

    @State private var vorschlaege: [Tagvorschlag] = []
    @State private var beschreibung: TagBeschreibung?
    /// Zu welcher Karte die geladenen Daten gehören: bis das Laden der neuen Karte fertig ist, zeigt die Zeile nichts (ein Klick auf einen
    /// Chip der vorigen Karte würde sonst ein fremdes Schlagwort setzen).
    @State private var geladenFuer: Int?
    @Environment(\.accessibilityReduceMotion) private var reduziert

    private struct Ladeschluessel: Hashable { let id: Int; let tags: String; let name: String; let stand: Int; let stufen: Int }

    private var stufen: Int { (modell.tagsText ? 1 : 0) + (modell.tagsBild ? 2 : 0) + (modell.tagsKI ? 4 : 0) }

    /// Nur Vorschläge, die die Karte noch nicht als Schlagwort trägt (nach dem Übernehmen, bis die Liste neu geladen ist).
    private var sichtbar: [Tagvorschlag] {
        guard geladenFuer == karte.id else { return [] }
        let da = Set(karte.tagListe.map { $0.lowercased() })
        return vorschlaege.filter { !da.contains($0.id) }
    }
    private var text: TagBeschreibung? { geladenFuer == karte.id ? beschreibung : nil }

    var body: some View {
        VStack(spacing: 0) {
            if stufen != 0, !sichtbar.isEmpty || text != nil {
                HStack(alignment: .top, spacing: Design.abstand.m) {
                    if !sichtbar.isEmpty {
                        vorschlagsGruppe(sichtbar).frame(width: Self.gruppenBreite, alignment: .leading)
                    }
                    if !sichtbar.isEmpty, text != nil { Trenner(.vertical, laenge: 40) }
                    if let t = text {
                        beschreibungsGruppe(t).frame(width: Self.gruppenBreite, alignment: .leading)
                    }
                }
                .padding(.horizontal, Design.abstand.m).padding(.vertical, Design.abstand.s)
                // Die Linie als Überlagerung: ein eigenes Element in der VStack nähme die ganze angebotene Breite (640) und dehnte das Paneel.
                .overlay(alignment: .top) { Trenner(.horizontal).padding(.horizontal, Design.abstand.m) }
            }
        }
        .animation(reduziert ? nil : Design.bewegung.hover, value: sichtbar.count)
        .task(id: Ladeschluessel(id: karte.id, tags: karte.tags, name: karte.name, stand: modell.tagsStand, stufen: stufen)) { await lade() }
    }

    /// Breite einer Gruppe: zwei davon + Trenner + Ränder bleiben unter `Chrome.inspektorBreite`.
    static let gruppenBreite: CGFloat = 290

    private func lade() async {
        guard stufen != 0, karte.istDatei, let t = app.tags else { vorschlaege = []; beschreibung = nil; geladenFuer = nil; return }
        let v = await t.vorschlaege(fuer: karte.id, vorhanden: karte.tagListe)
        let b = await t.beschreibung(fuer: karte.id)
        guard !Task.isCancelled else { return }   // eine neuere Karte oder ein neuer Stand hat übernommen
        vorschlaege = v; beschreibung = b; geladenFuer = karte.id
    }

    // MARK: Vorschläge

    private func vorschlagsGruppe(_ liste: [Tagvorschlag]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Design.abstand.s) {
                Text("Vorschläge").font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                Spacer(minLength: 0)
                if liste.count > 1 {
                    Button { app.uebernehmeAlleVorschlaege(karte, liste.map(\.tag)) } label: {
                        Text("Alle übernehmen").font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.akzent)
                    }
                    .buttonStyle(.plain)
                    .help("Übernimmt alle \(liste.count) Vorschläge als Schlagworte")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Design.abstand.xs) {
                    ForEach(liste) { v in
                        VorschlagsChip(vorschlag: v,
                                       uebernehmen: { app.uebernehmeVorschlaege(karte.id, [v.tag]) },
                                       verwerfen: {
                                           vorschlaege.removeAll { $0.id == v.id }
                                           app.verwirfVorschlag(karte.id, v.tag)
                                       },
                                       alsObjektfarbe: Vorschlagsfarbe.index(v.tag).map { i in { app.setzeKarteFarbhex(karte.id, Design.objektFarbe(i).hexString) } })
                    }
                }
                .padding(.trailing, Design.abstand.m)
            }
            .scrollBounceBehavior(.basedOnSize)
            .kantenAusblendung(.horizontal, anfang: false, breite: Design.abstand.m)
            .frame(height: 28)
        }
    }

    // MARK: Beschreibung

    private func beschreibungsGruppe(_ b: TagBeschreibung) -> some View {
        let uebernommen = karte.kommentar == b.text
        let ersetzt = !uebernommen && !karte.kommentar.isEmpty
        let titel = uebernommen ? "Kommentar entfernen" : ersetzt ? "Durch Beschreibung ersetzen" : "Als Kommentar übernehmen"
        return VStack(alignment: .leading, spacing: Design.abstand.xs) {
            HStack(spacing: Design.abstand.s) {
                Text("Beschreibung").font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.sekundaer)
                if let k = b.kennzeichnung { Chip(k, symbol: "sparkles", stil: .warnung, groesse: .klein) }
            }
            Text(b.text).font(Design.schrift.klein).foregroundStyle(Design.text.primaer)
                .lineLimit(3).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .help(b.text)
                .accessibilityLabel((b.kennzeichnung.map { $0 + ". " } ?? "") + b.text)
            Button { app.setzeKartenKommentar(karte.id, uebernommen ? "" : b.text) } label: {
                Text(titel).font(Design.schrift.mikro.weight(.medium)).lineLimit(1).frame(maxWidth: .infinity)
            }
            .buttonStyle(.fundus(.sekundaer, groesse: .klein))
            .help(uebernommen ? "Entfernt den Kommentar wieder (⌘Z stellt ihn her)"
                  : ersetzt ? "Ersetzt den vorhandenen Kommentar „\(karte.kommentar)“ (⌘Z stellt ihn her)"
                  : "Setzt die Beschreibung als Kommentar der Karte; sie steht dann unter dem Dateinamen")
            if ersetzt {   // vor der Entscheidung sichtbar, was überschrieben wird (der Tooltip allein fände auf dem Trackpad kaum jemand)
                Text("Dein Kommentar wird ersetzt: „\(karte.kommentar)“")
                    .font(Design.schrift.mikro).foregroundStyle(Design.text.sekundaer).lineLimit(1).truncationMode(.tail)
            }
        }
    }
}

/// Ein Vorschlag als Kapsel: Klick auf den Namen übernimmt ihn, „×“ verwirft ihn dauerhaft. Das kleine Symbol zeigt dezent die Quelle
/// (Text, Bild, ähnliche Karte, Farbe); ein Farbvorschlag trägt einen Punkt, der auf Klick die Objektfarbe der Karte setzt.
private struct VorschlagsChip: View {
    let vorschlag: Tagvorschlag
    let uebernehmen: () -> Void
    let verwerfen: () -> Void
    let alsObjektfarbe: (() -> Void)?
    @State private var hover = false

    private var quelle: (symbol: String, hilfe: String) {
        switch vorschlag.quelle {
        case "text": return ("text.alignleft", "aus dem Text der Karte")
        case "bild": return ("photo", "aus dem Bildinhalt")
        case "farbe": return ("paintpalette", "Hauptfarbe des Bildes")
        default: return ("rectangle.on.rectangle", "von ähnlichen Bildern")
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if let alsObjektfarbe, let i = Vorschlagsfarbe.index(vorschlag.tag) {
                Button(action: alsObjektfarbe) {
                    Circle().fill(Design.objektFarbe(i)).frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Design.kontur, lineWidth: 1))
                        .frame(width: 20, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Als Objektfarbe der Karte setzen (\(Design.objektNamen[i]))")
                .accessibilityLabel("Objektfarbe „\(Design.objektNamen[i])“ setzen")
            }
            Button(action: uebernehmen) {
                HStack(spacing: 4) {
                    Image(systemName: "plus").font(.system(size: 8, weight: .bold))
                    Text(vorschlag.tag).font(Design.schrift.klein.weight(.medium)).lineLimit(1)
                    if !(vorschlag.quelle == "farbe" && Vorschlagsfarbe.index(vorschlag.tag) != nil) {
                        Image(systemName: quelle.symbol).font(.system(size: 8.5, weight: .medium)).foregroundStyle(Design.text.sekundaer)
                    }
                }
                .foregroundStyle(Design.text.primaer)
                .padding(.leading, alsObjektfarbe == nil ? Design.abstand.s : 2).frame(height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("„\(vorschlag.tag)“ übernehmen – Vorschlag \(quelle.hilfe)")
            .accessibilityLabel("Schlagwort „\(vorschlag.tag)“ übernehmen, Vorschlag \(quelle.hilfe)")
            Button(action: verwerfen) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Design.text.sekundaer)
                    .frame(width: 20, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Vorschlag „\(vorschlag.tag)“ verwerfen – er kommt für diese Karte nicht wieder")
            .accessibilityLabel("Vorschlag „\(vorschlag.tag)“ verwerfen")
        }
        .padding(.trailing, 2)
        .background(Capsule().fill(hover ? Design.druckFlaeche : Design.hoverFlaeche))
        .overlay(Capsule().strokeBorder(Design.kontur, lineWidth: 1))
        .fixedSize()
        .onHover { hover = $0 }
        .hoverAnimation(value: hover)
    }
}
