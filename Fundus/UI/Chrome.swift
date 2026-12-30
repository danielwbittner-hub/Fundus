import SwiftUI
import AppKit

/// Maße des schwebenden Chromes – die EINE Quelle für Ränder, Höhen und freie Bereiche der Leinwand.
///
/// Anordnung (alles schwebende Paneele, die Zwischenräume bleiben Leinwand):
///   oben   Kopfleiste (Reiter · Suche · Zoom/Mehr), darunter die Kontextzeile (Sync-Banner, Filter-Pillen, Inspektor)
///   links  Seitenleiste unter der Kopfleiste (eingeklappt nur ein Griff); die Kontextzeile liegt rechts daneben
///   unten  mittig das Dock (Werkzeuge), darüber Verbinden-Hinweis und Export-Toast; rechts unten die Mini-Karte
/// Alle Längen beginnen an der Unterkante der Titelleiste (Ursprung der Chrome-Ebene in `HauptAnsicht`). Wer ein Paneel
/// verschiebt oder in der Größe ändert, ändert es HIER – `-FundusEinpassen` und der Selbsttest „Chrome: kein Überlappen“
/// lesen dieselben Werte. Die Ansichten dürfen diese Größen nicht überschreiten (Toast, Inspektor und Dock kappen sich selbst).
enum Chrome {
    // MARK: Ränder und Abstände
    static let rand: CGFloat = 16
    static let kopfOben: CGFloat = 12
    /// Höhe aller Kapseln der Kopfleiste (Reiter, Suche, Zoom-Gruppe).
    static let kopfHoehe: CGFloat = 36
    /// Abstand benachbarter Paneele.
    static let abstand: CGFloat = 8
    /// Abstand zwischen Kopfleiste und Kontextzeile/Seitenleiste – gleich dem Abstand der Kopfleiste zum Fensterrand (`kopfOben`),
    /// damit die Ränder um die Kopfleiste herum gleich groß sind.
    static let kontextAbstand: CGFloat = 12

    // MARK: Dock
    static let dockKnopf: KnopfGroesse = .gross
    static let dockPadding: CGFloat = 6
    static let dockAbstand: CGFloat = 2
    /// Breite eines Trenners im Dock (Linie + Luft links und rechts).
    static let dockTrenner: CGFloat = 13
    static var dockHoehe: CGFloat { dockKnopf.kante + 2 * dockPadding }
    /// Objekt-Werkzeuge im Dock, danach (nach einem Trenner) Verbinden, dann (nach einem Trenner) Widerrufen/Wiederholen.
    /// Tooltip, Symbol und Kürzel kommen aus `Werkzeugbefehl`/`Tastenkuerzel`.
    static let dockObjekte: [Werkzeugbefehl] = [.dateien, .textfeld, .zettel, .link, .ordner, .bereich, .board]
    /// „Board“ trägt als einziger Knopf auch seinen Namen.
    static let dockBoardBreite: CGFloat = 80
    static let dockBefehle: [Werkzeugbefehl] = dockObjekte + [.verbinden, .widerrufen, .wiederholen]
    static var dockBreite: CGFloat {
        let n = CGFloat(dockBefehle.count)
        return n * dockKnopf.kante + (dockBoardBreite - dockKnopf.kante) + (n + 1) * dockAbstand + 2 * dockTrenner + 2 * dockPadding
    }

    // MARK: Toast und Hinweis über dem Dock
    static let toastBreite: CGFloat = 420
    static let toastHoehe: CGFloat = 34
    /// Obergrenze für den Stand des HTML-Exports (`HTMLExportToast`, zwei Zeilen); ein Selbsttest misst die echte Ansicht dagegen.
    static let exportStatusHoehe: CGFloat = 80

    // MARK: Seitenleiste
    static let seitenleisteBreite: CGFloat = 196
    /// Zeilen der Ergebnislisten (Sammlungen, Aktivität): Miniatur und Gesamthöhe.
    static let miniaturKante: CGFloat = 28
    static let kartenZeileHoehe: CGFloat = 38
    static let griffBreite: CGFloat = 20
    static let griffHoehe: CGFloat = 44

    // MARK: Mini-Karte
    static let miniFeldBreite: CGFloat = 148
    static let miniFeldHoehe: CGFloat = 100
    static let miniPadding: CGFloat = 9
    static let miniKopf: CGFloat = 24
    static var miniBreite: CGFloat { miniFeldBreite + 2 * miniPadding }
    static var miniHoehe: CGFloat { miniKopf + 6 + miniFeldHoehe + 2 * miniPadding }

    // MARK: Kopfleiste
    /// Unter dieser Fensterbreite schrumpft die Suchkapsel zur Lupe.
    static let schmaleBreite: CGFloat = 1000
    static let sucheBreite: CGFloat = 260
    /// Zoom-Beschriftung: Platz für „000 %“ (gleich breite Ziffern), Gesamtbreite mit Pfeil und Innenrand – steht fest, damit sich
    /// die rechte Kopfgruppe zwischen „60 %“ und „160 %“ nicht verschiebt.
    static let zoomZahlBreite: CGFloat = 38
    static let zoomBreite: CGFloat = zoomZahlBreite + 3 + 8 + 2 * Design.abstand.s
    /// Platz neben dem scrollenden Reiterstreifen: „+“-Knopf, Abstand und Innenrand der Kapsel.
    static let reiterZusatz: CGFloat = 28 + 2 + 8

    // MARK: Kontextzeile (Filter-Pillen, Inspektor)
    static let pilleHoehe: CGFloat = 32
    /// Obere Schranke der Inspektor-Breite (Notiz ≈ 600, Ordnen ≈ 500).
    static let inspektorBreite: CGFloat = 640
    static let inspektorHoehe: CGFloat = 64
    /// Zweite Zeile des Datei-Inspektors (Vorschläge, Beschreibung) samt Trennlinie – nur sichtbar, wenn sie etwas zeigt.
    static let vorschlagsZeile: CGFloat = 68   // gemessen: 66,5 pt (Aufnahme, Dunkel, 1440×900)
    /// Sync-Banner (Überschrift + eine Textzeile, „Details“, Finder, Schließen) – oberste Zeile der Kontextzeile, nur bei einem Hinweis.
    /// Ein Selbsttest misst die echte Ansicht dagegen; bei 900×600 ist die Reserve unter der Kontextzeile nur ≈ 8 pt größer.
    static let bannerHoehe: CGFloat = 48

    // MARK: Abgeleitete Lagen
    /// Oberkante von Kontextzeile und Seitenleiste.
    static var kontextOben: CGFloat { kopfOben + kopfHoehe + kontextAbstand }
    /// Höhe der Kontextzeile mit Sync-Banner, beiden Pillen und dem Inspektor (samt zweiter Zeile) gleichzeitig.
    static var kontextHoehe: CGFloat { bannerHoehe + 2 * pilleHoehe + inspektorHoehe + vorschlagsZeile + 3 * abstand }
    /// Unten freizuhaltender Streifen für Seitenleiste und Kontextzeile (Dock samt Rand).
    static var untenFrei: CGFloat { rand + dockHoehe + abstand }
    /// Abstand der Schnellsuche vom oberen Rand (unter der Kopfleiste).
    static var paletteOben: CGFloat { kontextOben + 2 * abstand }

    /// Breite der Seitenleisten-Spalte: nichts (kein Abschnitt hat Inhalt – „Bereiche“ gibt es immer, heute also nie), nur der Griff
    /// (eingeklappt) oder die volle Leiste.
    static func seitenspalte(offen: Bool, vorhanden: Bool) -> CGFloat {
        vorhanden ? (offen ? seitenleisteBreite : griffBreite) : 0
    }

    /// Linker Rand der Kontextzeile (neben der Seitenleisten-Spalte, sonst der Fensterrand).
    static func kontextLinks(offen: Bool, vorhanden: Bool) -> CGFloat {
        rand + (vorhanden ? seitenspalte(offen: offen, vorhanden: true) + abstand : 0)
    }

    /// Rechter Rand der Kontextzeile: Bleibt neben der Seitenleiste genug Platz für den Inspektor, rückt die Zeile rechts
    /// spiegelbildlich ein – er steht dann mittig im Fenster (wie das Dock). Wird es enger, wandert der Rand stetig nach außen
    /// (die Zeile bleibt `inspektorBreite` breit und legt sich an die Seitenleiste), bis er nur noch `rand` beträgt – ohne Sprung
    /// beim Ziehen der Fensterkante.
    static func kontextRechts(fensterBreite b: CGFloat, offen: Bool, vorhanden: Bool) -> CGFloat {
        let links = kontextLinks(offen: offen, vorhanden: vorhanden)
        return min(links, max(rand, b - inspektorBreite - links))
    }

    /// Freier Bereich der Leinwand ohne die schwebenden Paneele (ohne Inspektor, der nur bei Auswahl erscheint), in Koordinaten
    /// der Leinwand. `leinwand` ist deren Größe; sie beginnt wie die Chrome-Ebene unter der Titelleiste.
    static func freierBereich(leinwand: CGSize, offen: Bool, vorhanden: Bool) -> CGRect {
        let links = kontextLinks(offen: offen, vorhanden: vorhanden)
        let rechts = rand + miniBreite + abstand
        let oben = kontextOben
        let unten = untenFrei + abstand
        return CGRect(x: links, y: oben, width: max(0, leinwand.width - links - rechts), height: max(0, leinwand.height - oben - unten))
    }

    // MARK: Kopfleiste: Breitenverteilung

    /// Unter `schmaleBreite` ist die Suche nur eine Lupe. `reiterMax` ist die Breite des scrollenden Reiterstreifens: das Fenster
    /// minus Ränder minus der (gemessenen) rechten Gruppe – längere Reihen scrollen. Die Kopfleiste ist eine HStack aus Reiter-Kapsel,
    /// Spacer und rechter Gruppe, also zwei Abstände (ein zu kleiner Abzug machte die Zeile breiter als das Fenster).
    static func kopfMasse(fensterBreite b: CGFloat, rechts: CGFloat) -> (kompakt: Bool, reiterMax: CGFloat) {
        guard b > 0 else { return (false, 10_000) }   // vor dem ersten Layout
        return (b < schmaleBreite, max(80, b - 2 * rand - rechts - 2 * abstand - reiterZusatz))
    }

    #if DEBUG
    // MARK: Kollisionsprüfung (Selbsttest)

    /// Die größtmöglichen Rechtecke aller Paneele für eine Chrome-Ebene der Größe `ebene` (Fenster ohne Titelleiste).
    /// Annahme: Inspektor, beide Pillen, Hinweis, Export-Status und Toast gleichzeitig sichtbar, Seitenleiste mit Bereichen.
    static func paneele(ebene: CGSize, seitenleisteOffen offen: Bool = true) -> [(name: String, rect: CGRect)] {
        let b = ebene.width, h = ebene.height
        let links = kontextLinks(offen: offen, vorhanden: true)
        let mitteBreite = b - kontextRechts(fensterBreite: b, offen: offen, vorhanden: true) - links
        let inspektorB = min(inspektorBreite, mitteBreite)
        let stapelX = (b - toastBreite) / 2
        let dockOben = h - rand - dockHoehe
        return [
            ("Kopfleiste", CGRect(x: rand, y: kopfOben, width: b - 2 * rand, height: kopfHoehe)),
            ("Seitenleiste", CGRect(x: rand, y: kontextOben, width: seitenspalte(offen: offen, vorhanden: true), height: h - kontextOben - untenFrei)),
            ("Kontextzeile", CGRect(x: links + (mitteBreite - inspektorB) / 2, y: kontextOben, width: inspektorB, height: kontextHoehe)),
            ("Mini-Karte", CGRect(x: b - rand - miniBreite, y: h - rand - miniHoehe, width: miniBreite, height: miniHoehe)),
            ("Hinweis", CGRect(x: stapelX, y: dockOben - abstand - toastHoehe, width: toastBreite, height: toastHoehe)),
            ("Export-Status", CGRect(x: stapelX, y: dockOben - 2 * abstand - toastHoehe - exportStatusHoehe, width: toastBreite, height: exportStatusHoehe)),
            ("Toast", CGRect(x: stapelX, y: dockOben - 3 * abstand - 2 * toastHoehe - exportStatusHoehe, width: toastBreite, height: toastHoehe)),
            ("Dock", CGRect(x: (b - dockBreite) / 2, y: dockOben, width: dockBreite, height: dockHoehe)),
        ]
    }
    #endif
}

// MARK: - Hover-Register für den Scroll-Monitor

/// Welche schwebenden Paneele gerade unter dem Mauszeiger liegen. Der Scroll-Monitor in `HauptAnsicht` schwenkt die Leinwand nur,
/// wenn keines darunter liegt – Zwei-Finger-Wischen über Reitern, Dock oder Seitenleiste soll dort scrollen, nicht schwenken.
/// Beim Wischen bewegt sich der Zeiger nicht, der Zustand ist also verlässlich. Bewusst kein `@Published`: der Monitor liest
/// nur, nichts muss neu zeichnen.
@MainActor
enum ChromeHover {
    private(set) static var innen: Set<String> = []
    static var istDarueber: Bool { !innen.isEmpty }
    static func setze(_ name: String, _ darueber: Bool) {
        if darueber { innen.insert(name) } else { innen.remove(name) }
    }
}

extension View {
    /// Meldet dem Scroll-Monitor, dass dieses Paneel unter dem Zeiger liegt (und räumt beim Verschwinden auf).
    func chromeFlaeche(_ name: String) -> some View {
        onHover { darueber in MainActor.assumeIsolated { ChromeHover.setze(name, darueber) } }
            .onDisappear { MainActor.assumeIsolated { ChromeHover.setze(name, false) } }
    }

    /// Schreibt die Größe dieser View in `groesse` – für Kapseln und Listen, die sich am Inhalt messen und nur bei Platzmangel scrollen.
    func misst(_ groesse: Binding<CGSize>) -> some View {
        onGeometryChange(for: CGSize.self) { $0.size } action: { neu in
            if abs(groesse.wrappedValue.width - neu.width) > 0.5 || abs(groesse.wrappedValue.height - neu.height) > 0.5 { groesse.wrappedValue = neu }
        }
    }
}

/// Schwenken oder nicht? Der Scroll-Monitor schwenkt nur auf der Leinwand: nicht unter offenen Sheets/Schnellsuche, nicht beim
/// Texteingeben und nicht über einem schwebenden Paneel.
func schwenkErlaubt(bereit: Bool, overlay: Bool, imText: Bool, ueberPaneel: Bool) -> Bool {
    bereit && !overlay && !imText && !ueberPaneel
}

// MARK: - Fenster-Bezug

/// Merkt sich das Fenster, in dem die Leinwand liegt. Der Scroll-Monitor sieht die Ereignisse ALLER Fenster der App – ohne
/// diesen Bezug schwenkte (und verschluckte) er auch Wischen in Einstellungen und Popovern.
final class FensterBezug {
    weak var fenster: NSWindow?
}

/// Nur ein vorhandenes Fenster wird gemerkt: Beim Neuaufbau (Wechsel der Gestaltung) meldet sonst die entfernte Ansicht danach „keines“.
struct FensterMerker: NSViewRepresentable {
    let bezug: FensterBezug

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { [weak v] in if let w = v?.window { bezug.fenster = w } }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { [weak v] in if let w = v?.window { bezug.fenster = w } }
    }
}

/// Titelleiste im Ton der Leinwand: durchsichtig und ohne Haarlinie, der Fensterhintergrund trägt die Leinwandfarbe (hell wie dunkel) –
/// so liegt über der schwebenden Kopfleiste kein zweiter, fremd getönter Streifen. Titel und Ampelknöpfe bleiben, die Höhe der Leiste
/// auch: alle Maße in `Chrome` gelten unverändert. Gehört an die Wurzel (auch die Begrüßung hat dieses Fenster), **zusammen mit**
/// `.toolbarBackground(.hidden, for: .windowToolbar)`: das ist der Schalter, den SwiftUI selbst verwaltet. Setzt man
/// `titlebarAppearsTransparent` nur per AppKit, setzt SwiftUI es bei jedem Update zurück (gemessen: bei jedem Schwenk-/Zoom-Schritt, also
/// ≈ 60 × pro Sekunde). Die Leinwand beginnt unter der Titelleiste (`HauptAnsicht`): Karten laufen nie unter dem Titeltext durch.
struct FensterStil: NSViewRepresentable {
    final class Halter: NSView {
        private var wacht: Any?
        private var zuvor: NSRect?              // Größe vor dem Maximieren
        private var schluckeLoslassen = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let wacht { NSEvent.removeMonitor(wacht); self.wacht = nil }
            guard let w = window else { return }
            w.titlebarSeparatorStyle = .none
            w.backgroundColor = Design.leinwandNS
            // Auch das Loslassen: je nach System löst AppKit den Titelzeilen-Doppelklick erst dort aus.
            wacht = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] e in
                guard let self else { return e }
                if e.type == .leftMouseUp {
                    defer { self.schluckeLoslassen = false }
                    return self.schluckeLoslassen ? nil : e
                }
                self.schluckeLoslassen = self.doppelklick(e)
                return self.schluckeLoslassen ? nil : e
            }
        }

        /// Doppelklick in die Titelzeile → ganze nutzbare Bildschirmfläche, noch einmal → zurück. Ersetzt das Zoomen des Systems;
        /// wer dort „Im Dock ablegen“ oder „Nichts“ eingestellt hat, behält das.
        private func doppelklick(_ e: NSEvent) -> Bool {
            guard e.clickCount == 2, let w = window, e.window === w, w.attachedSheet == nil, !w.styleMask.contains(.fullScreen),
                  let schirm = w.screen, e.locationInWindow.y > w.contentLayoutRect.maxY,
                  !["Minimize", "None"].contains(UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "") else { return false }
            for knopf in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                if let b = w.standardWindowButton(knopf), b.convert(b.bounds, to: nil).contains(e.locationInWindow) { return false }
            }
            let neu = titelDoppelklickRahmen(jetzt: w.frame, sichtbar: schirm.visibleFrame, zuvor: zuvor)
            if neu == schirm.visibleFrame { zuvor = w.frame }
            w.setFrame(neu, display: true, animate: true)
            return true
        }
    }

    func makeNSView(context: Context) -> NSView { Halter() }
    func updateNSView(_ v: NSView, context: Context) {}
}

/// Neuer Fensterrahmen nach einem Doppelklick in die Titelzeile: die ganze nutzbare Fläche, beim nächsten Mal wieder die alte Größe
/// (ohne gemerkte Größe, etwa nach einem Neustart in voller Größe: 80 %, zentriert). Reine Rechnung, vom Selbsttest geprüft.
func titelDoppelklickRahmen(jetzt: CGRect, sichtbar: CGRect, zuvor: CGRect?) -> CGRect {
    let voll = abs(jetzt.minX - sichtbar.minX) < 2 && abs(jetzt.minY - sichtbar.minY) < 2
        && abs(jetzt.width - sichtbar.width) < 2 && abs(jetzt.height - sichtbar.height) < 2
    guard voll else { return sichtbar }
    return zuvor ?? sichtbar.insetBy(dx: sichtbar.width * 0.1, dy: sichtbar.height * 0.1)
}

// MARK: - Inspektor-Gruppe

/// Gruppe im Inspektor: kleiner Abschnittskopf über den Steuerelementen. Neue Gruppen („Vorschläge“, „Beschreibung“,
/// „Versionen“ …) hängen sich als weiterer `InspektorGruppe` in `InspektorLeiste` ein – kein Umbau der Leiste nötig.
struct InspektorGruppe<Inhalt: View>: View {
    let titel: String
    @ViewBuilder let inhalt: () -> Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titel).font(Design.schrift.mikro.weight(.medium)).foregroundStyle(Design.text.sekundaer)
            HStack(spacing: Design.abstand.xs) { inhalt() }.frame(minHeight: 28)
        }
    }
}
