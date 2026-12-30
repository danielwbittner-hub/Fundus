# Widerrufen/Wiederholen – Abdeckung (Paket U8)

Stand: Redesign 1.3. Tests: `Fundus/Debug/SelbsttestsUndo.swift` (`gruppeUndoUI`, nur auf der Demo-Bibliothek).

## Wie es funktioniert

- **Ein Schnappschuss je Schritt**: `AppModell.merke()` sichert VOR einer Änderung die fünf Listen der offenen Leinwand (Karten, Mappen,
  Textfelder, Verbindungen, Bereiche) plus die verworfenen Tag-Vorschläge. `beginneAktion()` = `merke()` am Anfang einer Ziehgeste,
  `gebuendelt { … }` macht aus mehreren Teilen einen Schritt. Höchstens 80 Schritte, der Stapel gilt nur für die offene Leinwand und
  endet beim Wechsel (`ladeBoardInhalt`).
- **Anwenden** (`wendeAn`): Speicher tauschen, dann `Ablage.ersetzeInhalt` (eine Transaktion, id-erhaltend), danach in DERSELBEN Aufgabe:
  zurückgeholte Karten neu indizieren (Volltext, Vorschau, Vektor), Bedeutungsvektor bei geändertem Text/Tags/Kommentar nachziehen,
  Seitenleisten-Sammlungen neu zählen. Gelöschte Karten kommen mit `erstellt`/`datei_geaendert` und abgelehnten Tag-Vorschlägen zurück
  (Merker der Ablage, im Speicher; bis 2.000 Karten).
- **Was die App selbst nachträgt, bleibt** (`behalteFremdfelder`): Vorschau, Lesezeichen, Zustand und – bei Dateien – Pfad/Name
  (Import, Heilung, Neu-Verknüpfen) sind kein Schritt und werden von einem Widerrufen älterer Schritte nicht zurückgedreht. Titel und
  Adresse eines Weblinks sind dagegen ein Schritt („Link bearbeiten“).
- **Sperren**: nie während der Präsentation und nie zwischen `wechsleBoard` und dem Ende des Ladens (sonst schriebe der Stapel der alten
  Leinwand in die neue und löschte deren Inhalt).
- Abgeleitete Tabellen (`vektor`, `tag_*`, Volltext) hängen per `ON DELETE CASCADE` an der Karte: ein Löschen räumt sie auf, ein
  Zurückholen berechnet sie neu. Sammlungen speichern keine Mitglieder (die Bedingungen werden bei jeder Abfrage ausgewertet) – nach einem
  Schritt ist nur der Zähler der Seitenleiste neu zu laden.

## Aktionen

| Aktion | Widerrufbar | Anmerkung / Test |
|---|---|---|
| Textfeld/Zettel anlegen, Text einfügen (⌘V), Text droppen | ja | getestet (⌘V-Text); `neueNotiz`/`neuerZettel` laufen über denselben Weg |
| Website-Link anlegen / einfügen / droppen | ja | getestet; das Vorschaubild der Seite kommt erst per Netz |
| Mappe, Bereich anlegen; „In Mappe fassen“ | ja | getestet (Kamera bleibt bewusst unberührt) |
| Datei importieren (Drop, ⌘V, Dialog), Bild/Screenshot einfügen | ja | getestet; die `.erfasst/`-PNG eines Screenshots bleibt liegen |
| ⌥-Kopie von Karte/Textfeld | ja | getestet; die Kopie ist beim Wiederholen neu indiziert (`indiziert` 1 statt 0) |
| Karte/Textfeld/Mappe/Bereich verschieben, skalieren (auch mehrere) | ja | getestet; Pfeiltasten verschieben nichts (gibt es nicht) |
| Karte in/aus Mappe ziehen | ja | getestet |
| Ausrichten, Verteilen, Raster, „Als Raster ordnen“ | ja | getestet |
| Farbe, eigene Farbe, Symbol, Stil (Karte, Mappe, Bereich, Textfeld) | ja | getestet |
| Tags setzen/hinzufügen/entfernen | ja | getestet; mehrere Tags auf einmal (Eingabefeld „a b c“) sind **ein** Schritt (neu) |
| Tag-Vorschläge übernehmen / verwerfen | ja | U3: ein Schritt, Verwerfen kommt mit zurück |
| Kommentar | ja | getestet |
| Link bearbeiten (Titel, Adresse, Kommentar) | ja | getestet |
| Mappe umbenennen, Bereich umbenennen | ja | **neu** (fehlte); getestet |
| Mappe ein-/ausklappen, Checkliste abhaken | ja | getestet |
| Text eines Textfelds | ja, **ein Schritt je Bearbeitung** | **neu** (fehlte); eine Bearbeitung, die alles zurücknimmt, hinterlässt keinen leeren Schritt; getestet |
| Textfeld-Größe/-Farbe (`setzeNotizGroesse`/`setzeNotizFarbe`) | ja | **neu**; kein Aufrufer in der Oberfläche |
| Verbindung anlegen, beschriften, löschen | ja | getestet |
| Löschen: Karte, Textfeld, Mappe, Bereich, Mehrfachauswahl | ja | getestet; Verbindungen kommen mit zurück, keine hängenden Zeilen; Karte kommt mit Zeiten, Volltext und neu erzeugter Vorschau zurück |
| Sammlung anlegen/ändern/löschen | nein | eigene Tabelle; Löschen mit Rückfrage, Bearbeiten im Editor mit „Abbrechen“ |
| **Leinwand löschen** | nein | **neu: Rückfrage** („Leinwand löschen?“, Originaldateien bleiben); Kontextmenü „Leinwand löschen …“ |
| Leinwand anlegen, duplizieren, umbenennen | nein | nicht im Schnappschuss (er gilt je Leinwand); die neue/duplizierte Leinwand lässt sich löschen (mit Rückfrage), Umbenennen ist umkehrbar |
| Zoom, Schwenk, Bereichs-Navigation | nein | Ansicht, kein Inhalt |
| „Alle reparieren“ | ja, ein Schritt | stellt Pfad, Zustand und Lesezeichen wieder her; verknüpft nur eindeutige Funde (gleiche Größe, sonst gleicher Elternordner) |
| Neu verknüpfen (einzeln), automatische Heilung | nein | ändern Pfad und Volltext; der Nutzer wählt die Datei bewusst. Ein Widerrufen anderer Schritte lässt sie stehen |
| Wiedervorlage oder Tags für mehrere Karten | ja, ein Schritt | getestet |
| Kanban: Karte auf anderes Board | ja, ein Schritt (Kanban-⌘Z) | getestet; Wiederholen ebenso |
| Sicherung zurückspielen | nein | mit Rückfrage; der bisherige Stand bleibt als `Fundus.db.vor-wiederherstellung-…` neben der Bibliothek |
| Vorschau, Lesezeichen, Zustand, Weblink-Metadaten | nein | automatisch, kein Nutzerschritt |
| „Alle Bedeutungsdaten löschen“, „Alle Vorschläge löschen“, Spotlight-Index entfernen | nein | abgeleitet und wiederberechenbar; „Alle Vorschläge löschen“ entfernt auch die **verworfenen** Vorschläge (Hilfetext sagt es), ohne Rückfrage |

## ⌘Z und Textfelder

Das Menü „Widerrufen“ ersetzt das System-Menü. Steht der Cursor in einem Textfeld (Notiz-Editor, Eingabefeld in einem Sheet), geht ⌘Z jetzt an
das Feld (`undo:`) und nicht mehr an die Leinwand dahinter (**neu**; vorher änderte ⌘Z im Link-Sheet oder im Editor die Leinwand). Die Tastenwege
lassen sich in der Testbench nicht prüfen und wurden nicht von Hand ausprobiert – bitte einmal im Link-Sheet und im Textfeld testen.

## Bekannte Grenzen

- Die Seitenleiste zählt ihre Sammlungen nur bei einer geänderten Kartenzahl neu (`.task(id: eintraege.count)`), nach Widerrufen/Wiederholen
  zusätzlich; ein normaler Edit (z. B. Tag setzen) ändert die Zahl erst beim nächsten Neuladen.
- Der Merker für `erstellt`/`datei_geaendert` gelöschter Karten liegt nur im Speicher: nach einem Neustart, bei mehr als 2.000 gelöschten
  Karten oder bei einer anderen Leinwand fehlt er; die Karte kommt dann mit „unbekannt“ als Datum zurück.
- Eine gelöschte Weblink-Karte verliert ihr Vorschaubild (die Datei wird beim Löschen entfernt); zurückgeholt braucht sie „Vorschau neu laden“ (Netz).
- Ein Widerrufen in den ersten Millisekunden nach einem Anlegen kann dem asynchronen Eintrag zuvorkommen.
