#!/bin/bash
# Startet die DEV-Variante von FUNDUS gegen eine FRISCHE, synthetische Bibliothek, stellt per
# Startargument Szenarien her und nimmt auf Wunsch einen Screenshot NUR dieses Fensters auf.
# Berührt nie die echte App oder Bibliothek. Doku: Werkzeuge/LIESMICH.md
#
#   Werkzeuge/dev-run.sh --out shot.png [--hell|--dunkel] [--fenster BxH] [--warte SEK]
#                        [--fensternr N] [--behalten] [--lebensdauer SEK] [--trocken] [--eigenstaendig]
#                        [-- -Fundus… Wert …]
#   Werkzeuge/dev-run.sh [--bibliothek-kopie ORDNER] -- -FundusSelbsttest /pfad/ergebnis.json
#   (FUNDUS_DEV_CACHE / FUNDUS_DEV_ID wie bei dev-build.sh; App-Läufe mehrerer Stränge laufen über eine globale Sperre nacheinander)
#
# --eigenstaendig startet die App über Launch Services (ad-hoc signiert): Erlaubnisfragen von macOS (z. B. „Automation“ für die
# Schnellablage) gelten dann der Dev-App und nicht dem Programm, das dieses Skript aufruft. Nie mit Selbsttest oder Bibliothek-Kopie.
#
# Schreibziele: --out nur *.png, das Selbsttest-Ergebnis nur *.json, beide nur unter /private/tmp oder dem
# Cache und nie als Fundus.db*. Mit --bibliothek-kopie ist ausschließlich der Selbsttest erlaubt (keine Aufnahme).
# Exit-Codes: 0 ok · 1 Selbsttest fehlgeschlagen · 2 Aufruf/Voraussetzung · 3 falsche Bundle-ID
#   4 Demo verweigert (Ordner enthält fremde Fundus.db) · 5 Quelle/Ort/Ausgabe abgelehnt
#   6 App vorzeitig beendet, Lebensdauer abgelaufen oder Selbsttest ohne gültiges Ergebnis
#   7 nicht bereit bzw. nicht fertig nach 120 s · 8 Screenshot fehlgeschlagen
#   9 Szenario nicht (ganz) hergestellt: Die App meldete „WARNUNG: …“ (Tippfehler, nichts gefunden, nicht lesbarer Wert,
#     Zeitüberschreitung). Die Aufnahme liegt trotzdem vor, zeigt aber vermutlich den Grundzustand – nicht vergleichen.
set -u
set -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
. "$ROOT/Werkzeuge/gemeinsam.sh"
waehle_dev_id

hilfe() { sed -n '2,/^set -u/{/^set -u/!p;}' "$0"; }

OUT=""; ERSCH="dunkel"; FENSTER="1440x900"; WARTE="1"; FENSTERNR="1"; KOPIE=""
BEHALTEN=0; TROCKEN=0; LEBEN=180; EIGEN=0
EXTRA=()
while [ $# -gt 0 ]; do
    case "$1" in
        --out|--fenster|--warte|--fensternr|--bibliothek-kopie|--lebensdauer)
            [ $# -ge 2 ] || { fehler "$1 braucht einen Wert"; exit 2; }
            case "$1" in
                --out) OUT="$2" ;; --fenster) FENSTER="$2" ;; --warte) WARTE="$2" ;;
                --fensternr) FENSTERNR="$2" ;; --bibliothek-kopie) KOPIE="$2" ;; --lebensdauer) LEBEN="$2" ;;
            esac
            shift 2 ;;
        --hell) ERSCH="hell"; shift ;;
        --dunkel) ERSCH="dunkel"; shift ;;
        --behalten) BEHALTEN=1; shift ;;
        --trocken) TROCKEN=1; shift ;;
        --eigenstaendig) EIGEN=1; shift ;;
        -h|--hilfe|--help) hilfe; exit 0 ;;
        --) shift; EXTRA=("$@"); break ;;
        *) fehler "Unbekannte Option: $1 (Hilfe: --hilfe)"; exit 2 ;;
    esac
done

[[ "$FENSTER" =~ ^[0-9]+x[0-9]+$ ]] || { fehler "--fenster erwartet BxH (z. B. 1440x900)"; exit 2; }
[[ "$WARTE" =~ ^[0-9]+(\.[0-9]+)?$ ]] || { fehler "--warte erwartet Sekunden (z. B. 1.5)"; exit 2; }
[[ "$FENSTERNR" =~ ^[1-9][0-9]*$ ]] || { fehler "--fensternr erwartet eine Zahl ≥ 1"; exit 2; }
[[ "$LEBEN" =~ ^[1-9][0-9]*$ ]] || { fehler "--lebensdauer erwartet Sekunden"; exit 2; }
if [ -n "$OUT" ]; then case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac; fi

# --- Extra-Argumente: nur Paare „-Fundus… Wert“; was dev-run.sh selbst setzt, ist gesperrt ---------
# Welche Schlüssel und Werte es gibt, weiß nur die App (Entwicklung.bekannt): Sie meldet Tippfehler, unlesbare Zahlen und
# unbekannte Namen als WARNUNG (Exit 9). Das Skript sperrt nur, was es selbst setzt oder was gar nicht ankäme.
SELBSTTEST=0; JSON=""; n=${#EXTRA[@]}
[ $((n % 2)) -eq 0 ] || { fehler "Nach „--“ sind nur Paare „-Fundus… Wert“ erlaubt."; exit 2; }
i=0
while [ "$i" -lt "$n" ]; do
    case "${EXTRA[$((i + 1))]}" in   # UserDefaults verwirft „-Schlüssel -Wert“ und leere Werte stillschweigend → Szenario griffe nie
        ""|-*) fehler "Der Wert zu ${EXTRA[$i]} ist leer oder beginnt mit „-“ („${EXTRA[$((i + 1))]}“) – so käme er nie in der App an."; exit 2 ;;
    esac
    case "${EXTRA[$i]}" in
        -FundusSelbsttest)
            SELBSTTEST=1; JSON="${EXTRA[$((i + 1))]}"
            case "$JSON" in /*) ;; *) JSON="$PWD/$JSON" ;; esac
            EXTRA[$((i + 1))]="$JSON" ;;
        -FundusDemo|-FundusBereit|-FundusBeenden|-FundusFenster)
            fehler "${EXTRA[$i]} setzt dev-run.sh selbst (--fenster, --lebensdauer) – bitte nicht übergeben."; exit 2 ;;
        -FundusNetz)
            fehler "-FundusNetz gibt es nicht mehr: Die App bleibt in Tests immer offline (kein Netzwerkzugriff der App)."; exit 2 ;;
        -Fundus?*) ;;
        *) fehler "Nach „--“ sind nur -Fundus…-Argumente erlaubt, nicht „${EXTRA[$i]}“ (-dbOrt u. Ä. setzt dev-run.sh selbst)."; exit 2 ;;
    esac
    i=$((i + 2))
done

# Echte Daten – auch als Kopie – kommen nie ins Bild: mit --bibliothek-kopie nur der Selbsttest, sonst nichts.
if [ -n "$KOPIE" ] && { [ -n "$OUT" ] || [ "$BEHALTEN" -eq 1 ] || [ "$SELBSTTEST" -eq 0 ] || [ "$n" -ne 2 ]; }; then
    fehler "--bibliothek-kopie erlaubt nur „-- -FundusSelbsttest ergebnis.json“ – keine Aufnahme (--out), kein --behalten, keine weiteren Szenarien."
    exit 5
fi
if [ "$EIGEN" -eq 1 ] && { [ -n "$KOPIE" ] || [ "$SELBSTTEST" -eq 1 ]; }; then fehler "--eigenstaendig passt nicht zu Selbsttest oder --bibliothek-kopie."; exit 2; fi
if [ "$SELBSTTEST" -eq 1 ] && [ -n "$OUT" ]; then fehler "-FundusSelbsttest nimmt nichts auf – --out passt dazu nicht."; exit 2; fi

# --- Voraussetzungen -----------------------------------------------------------
waehle_cache
if [ "$TROCKEN" -eq 0 ]; then mkdir -p "$CACHE" || { fehler "Cache nicht anlegbar: $CACHE"; exit 2; }; fi
APP="$CACHE/dd/Build/Products/Debug/Fundus.app"
BIN="$APP/Contents/MacOS/Fundus"
if [ ! -x "$BIN" ]; then fehler "Dev-App fehlt ($APP) – erst Werkzeuge/dev-build.sh ausführen."; exit 2; fi
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)"
if [ "$ID" != "$DEV_ID" ]; then
    fehler "Bundle-ID der gebauten App ist „$ID“, erwartet $DEV_ID – NICHT gestartet."; exit 3
fi

# --- Quelle für --bibliothek-kopie prüfen (VOR jeder Dateioperation) ----------
QUELLE=""
if [ -n "$KOPIE" ]; then
    QUELLE="$( (cd "$KOPIE" 2>/dev/null && pwd -P) )" || { fehler "--bibliothek-kopie: „$KOPIE“ ist kein Ordner."; exit 5; }
    case "$QUELLE/" in
        /private/tmp/?*|"$CACHE"/?*) ;;
        *) fehler "--bibliothek-kopie nur aus /private/tmp oder $CACHE – abgelehnt: $QUELLE"; exit 5 ;;
    esac
    ECHT="$(defaults read de.dwbkd.fundus dbOrt 2>/dev/null)"
    if [ -n "$ECHT" ]; then
        ECHT_P="$( (cd "$ECHT" 2>/dev/null && pwd -P) || echo "$ECHT")"
        case "$QUELLE/" in "$ECHT_P"/*) fehler "Quelle liegt in der echten Bibliothek – abgelehnt."; exit 5 ;; esac
    fi
    [ -f "$QUELLE/Fundus.db" ] || { fehler "Quelle enthält keine Fundus.db: $QUELLE"; exit 5; }
    for f in Fundus.db Fundus.db-wal Fundus.db-shm .vorschau; do
        # Symlinks verweigern: sonst könnte ein untergeschobener Link die echte DB beschreiben.
        if [ -L "$QUELLE/$f" ]; then fehler "$QUELLE/$f ist ein Symlink – abgelehnt."; exit 5; fi
    done
    if [ -d "$QUELLE/.vorschau" ] && [ -n "$(find "$QUELLE/.vorschau" -type l 2>/dev/null | head -n 1)" ]; then
        fehler "$QUELLE/.vorschau enthält Symlinks – abgelehnt."; exit 5
    fi
fi

# --- Schreibziele prüfen (Aufnahme, Selbsttest-Ergebnis): sonst könnte ein Tippfehler die echte DB überschreiben ---
# Endung passt, kein „..“, nie Fundus.db*, kein Symlink, liegt (Symlinks aufgelöst) unter /private/tmp oder dem Cache,
# und eine vorhandene Datei ist vom selben Typ (PNG bzw. JSON) – nur solche werden später ersetzt.
pruefe_ausgabe() {   # PFAD ENDUNG
    local p="$1" name="${1##*/}" voll
    case "$p" in *"$2") ;; *) fehler "Die Ausgabedatei muss auf $2 enden: $p"; exit 5 ;; esac
    case "/$p/" in */../*) fehler "„..“ im Ausgabepfad nicht erlaubt: $p"; exit 5 ;; esac
    case "$name" in Fundus.db*) fehler "Der Dateiname „$name“ ist tabu (so heißt die echte Bibliothek)."; exit 5 ;; esac
    if [ -L "$p" ]; then fehler "$p ist ein Symlink – abgelehnt."; exit 5; fi
    voll="$(aufgeloest "$p")"
    case "$voll/" in
        /private/tmp/?*|"$CACHE"/?*) ;;
        *) fehler "Ausgabe nur unter /private/tmp oder $CACHE – abgelehnt: $voll"; exit 5 ;;
    esac
    if [ -e "$p" ]; then
        case "$2" in
            .png) [[ "$(file -b "$p")" == "PNG image data"* ]] ;;
            *) [ ! -s "$p" ] || [ "$(head -c 1 "$p")" = "{" ] ;;
        esac || { fehler "„$p“ gibt es schon und ist keine ${2#.}-Datei der Werkbank – nicht überschrieben."; exit 5; }
    fi
}
if [ -n "$OUT" ]; then pruefe_ausgabe "$OUT" .png; fi
if [ "$SELBSTTEST" -eq 1 ]; then pruefe_ausgabe "$JSON" .json; fi

LOG_ENDE=25
FID="$CACHE/fenster-id"
FSRC="$ROOT/Werkzeuge/fenster-id.swift"

if [ "$TROCKEN" -eq 1 ]; then
    echo "TROCKENLAUF – es wird nichts angelegt, kopiert, kompiliert oder gestartet."
    echo "App:          $BIN  (Bundle-ID $ID)"
    echo "Bibliothek:   $CACHE/lauf.XXXXXX (frisch, wird nach dem Lauf gelöscht)  ←  $( [ -n "$QUELLE" ] && echo "Kopie von $QUELLE (ohne Demo)" || echo "Demo-Bibliothek (-FundusDemo)" )"
    echo "Erscheinung:  $ERSCH · Fenster $FENSTER · Lebensdauer $LEBEN s (danach harter Abbruch, Exit 6)"
    [ -n "$OUT" ] && echo "Screenshot:   Fenster Nr. $FENSTERNR (nach $WARTE s) → $OUT   [screencapture -l<ID> -o -x]"
    [ "$SELBSTTEST" -eq 1 ] && echo "Selbsttest:   Ergebnis → $JSON; Exit 0 nur mit „alles ok“ im Log und ok=true im JSON."
    [ "$BEHALTEN" -eq 1 ] && echo "Danach:       App und Bibliothek bleiben (--behalten)."
    echo "Extra:        ${EXTRA[*]:-–}"
    exit 0
fi

# --- Sperre: Läufe und Builds nacheinander (sonst zeigt eine Aufnahme ein inaktives Fenster oder die App ist halb gebaut) ---
PID=""; RUNLIB=""; LOG=""; BEREIT=""

beende_app() {
    [ -n "$PID" ] || return 0
    kill -0 "$PID" 2>/dev/null || return 0
    # Nur beenden, was noch unser Dev-Binary ist (PID-Wiederverwendung).
    case "$(ps -p "$PID" -o command= 2>/dev/null)" in "$BIN"*) ;; *) return 0 ;; esac
    kill -TERM "$PID" 2>/dev/null
    w=0; while kill -0 "$PID" 2>/dev/null && [ "$w" -lt 50 ]; do sleep 0.1; w=$((w + 1)); done
    kill -0 "$PID" 2>/dev/null && kill -KILL "$PID" 2>/dev/null
    return 0
}
loesche_lauf() {
    case "$RUNLIB" in
        "$CACHE"/lauf.??????) rm -rf "$RUNLIB" "$LOG" "$BEREIT" ;;
    esac
}
HABE_APP_SPERRE=0
aufraeumen() {
    if [ "$BEHALTEN" -eq 0 ]; then beende_app; loesche_lauf; fi
    [ "$HABE_APP_SPERRE" -eq 1 ] && gib_sperre "$APP_SPERRE"
    gib_sperre
}
nimm_sperre 1800 || exit 2
trap aufraeumen EXIT
trap 'exit 130' INT TERM HUP
# Globale App-Sperre (andere Stränge mit eigenem Cache): zweiter Schritt NACH der Cache-Sperre, siehe gemeinsam.sh
mkdir -p "$(dirname "$APP_SPERRE")" || { fehler "Sperr-Ordner nicht anlegbar"; exit 2; }
nimm_sperre 3600 "$APP_SPERRE" || exit 2
HABE_APP_SPERRE=1

# Verwaiste Läufe (> 1 Tag) wegräumen – nur die Muster lauf.XXXXXX[.log|.bereit] direkt in $CACHE
find "$CACHE" -maxdepth 1 \( -name 'lauf.??????' -o -name 'lauf.??????.log' -o -name 'lauf.??????.bereit' \) \
    -mtime +1 -exec rm -rf {} + 2>/dev/null

if [ -n "$OUT" ]; then
    mkdir -p "$(dirname "$OUT")" || { fehler "Zielordner für $OUT nicht anlegbar"; exit 2; }
    if [ ! -x "$FID" ] || [ "$FSRC" -nt "$FID" ]; then
        swiftc -O "$FSRC" -o "$FID.$$" 2>"$CACHE/fenster-id.log" && mv -f "$FID.$$" "$FID" \
            || { cat "$CACHE/fenster-id.log" >&2; fehler "fenster-id ließ sich nicht kompilieren"; rm -f "$FID.$$"; exit 2; }
    fi
fi
if [ "$SELBSTTEST" -eq 1 ]; then   # ein altes Ergebnis darf nie als frisches durchgehen
    mkdir -p "$(dirname "$JSON")" || { fehler "Zielordner für $JSON nicht anlegbar"; exit 2; }
    rm -f "$JSON"
fi

# --- Lauf-Bibliothek anlegen ----------------------------------------------------
RUNLIB="$(mktemp -d "$CACHE/lauf.XXXXXX")" || { fehler "Lauf-Ordner nicht anlegbar"; exit 2; }
LOG="$RUNLIB.log"; BEREIT="$RUNLIB.bereit"

if [ -n "$QUELLE" ]; then
    cp "$QUELLE/Fundus.db" "$RUNLIB/Fundus.db" || { fehler "Kopieren fehlgeschlagen"; exit 5; }
    for f in Fundus.db-wal Fundus.db-shm; do [ -f "$QUELLE/$f" ] && cp "$QUELLE/$f" "$RUNLIB/$f"; done
    [ -d "$QUELLE/.vorschau" ] && cp -R "$QUELLE/.vorschau" "$RUNLIB/.vorschau"
fi

# --- App starten ----------------------------------------------------------------
ARGS=(-dbOrt "$RUNLIB" -haftungBestaetigt YES -erscheinung "$ERSCH" -backupAktiv NO
      -ApplePersistenceIgnoreState YES -NSQuitAlwaysKeepsWindows NO -AppleLanguages "(de)"
      -FundusFenster "$FENSTER" -FundusBereit "$BEREIT" -FundusBeenden "$LEBEN")
[ -z "$QUELLE" ] && ARGS+=(-FundusDemo YES)

if [ "$EIGEN" -eq 1 ]; then
    # Signiert kennt macOS die Kennung der App und die Begründung in ihrer Info.plist.
    codesign --force --sign - "$APP" >/dev/null 2>&1 || { fehler "Ad-hoc-Signieren fehlgeschlagen"; exit 2; }
    open -n -a "$APP" --stdout "$LOG" --stderr "$LOG" --args "${ARGS[@]}" ${EXTRA[@]+"${EXTRA[@]}"} || { fehler "Start fehlgeschlagen"; exit 6; }
    for _ in $(seq 1 50); do
        PID="$(pgrep -f -- "^$BIN -dbOrt $RUNLIB " | head -1)"
        [ -n "$PID" ] && break
        sleep 0.2
    done
    [ -n "$PID" ] || { fehler "Prozess der App nicht gefunden"; exit 6; }
else
# Eigene Sitzung (perl setsid, PID bleibt gleich), damit --behalten das Ende dieses Aufrufs übersteht.
# Arbeitsverzeichnis = Lauf-Ordner: relative Schreibzugriffe landen nie im Projekt (Nextcloud-Sync).
( cd "$RUNLIB" && exec perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die "exec: $!"' \
    "$BIN" "${ARGS[@]}" ${EXTRA[@]+"${EXTRA[@]}"} ) </dev/null >"$LOG" 2>&1 &
PID=$!
fi
echo "Gestartet: PID $PID, Bibliothek $RUNLIB"

# --- Warten: auf .bereit, bzw. bei Selbsttest auf das Prozessende -------------------
GRENZE=1200; [ "$SELBSTTEST" -eq 1 ] && GRENZE=$(( (LEBEN + 15) * 10 ))
BEREIT_OK=0; t=0
while [ "$t" -lt "$GRENZE" ]; do
    if [ "$SELBSTTEST" -eq 0 ] && [ -e "$BEREIT" ]; then BEREIT_OK=1; break; fi
    kill -0 "$PID" 2>/dev/null || break
    sleep 0.1; t=$((t + 1))
done

# Meldungen des Szenarios: Hat ein -Fundus…-Argument nicht gegriffen, schreibt die App „[Entwicklung] WARNUNG: …“ ins Log
# (Entwicklung.warne). Das Log wird beim Aufräumen gelöscht – darum hier ausgeben. WARNZAHL = Anzahl der Zeilen.
WARNZAHL=0
zeige_warnungen() {
    [ -f "$LOG" ] || return 0
    WARNZAHL="$(grep -ac '^\[Entwicklung\] WARNUNG: ' "$LOG")"
    [ "$WARNZAHL" -eq 0 ] || grep -a '^\[Entwicklung\] WARNUNG: ' "$LOG" | sed 's/^\[Entwicklung\] //' >&2
}

# Selbsttest: Exit 0 zählt nur mit „alles ok“ im Log UND frischem JSON mit ok=true – sonst ist es kein Bestehen.
# (Szenario-Warnungen werden dabei nur ausgegeben; das Urteil fällen allein die Tests.)
selbsttest_auswerten() {   # RC der App; beendet das Skript
    grep '^SELBSTTEST' "$LOG"
    case "$1" in
        0)
            if grep -q '^SELBSTTEST Ergebnis: alles ok' "$LOG" && [ -s "$JSON" ] \
               && [ "$(plutil -extract ok raw -o - "$JSON" 2>/dev/null)" = "true" ]; then zeige_warnungen; exit 0; fi
            fehler "App meldet Exit 0, aber ohne gültiges Ergebnis („alles ok“ im Log und $JSON mit ok=true). Log-Ende:"
            tail -n "$LOG_ENDE" "$LOG" >&2; exit 6 ;;
        1) tail -n "$LOG_ENDE" "$LOG" | grep -v '^SELBSTTEST'; exit 1 ;;
        4|5) tail -n "$LOG_ENDE" "$LOG" | grep -v '^SELBSTTEST' >&2; exit "$1" ;;
        *) fehler "App endete während des Selbsttests mit Exit $1 (6 = Lebensdauer abgelaufen, sonst Absturz). Log-Ende:"
           tail -n "$LOG_ENDE" "$LOG" >&2; exit 6 ;;
    esac
}

if kill -0 "$PID" 2>/dev/null; then
    if [ "$BEREIT_OK" -eq 0 ]; then
        [ "$SELBSTTEST" -eq 1 ] && fehler "Selbsttest nach $((GRENZE / 10)) s nicht fertig. Log-Ende:" \
                                || fehler "App nach $((GRENZE / 10)) s nicht bereit. Log-Ende:"
        tail -n "$LOG_ENDE" "$LOG" >&2; exit 7
    fi
else
    wait "$PID"; RC=$?
    [ "$SELBSTTEST" -eq 1 ] && selbsttest_auswerten "$RC"
    if [ "$BEREIT_OK" -eq 0 ]; then
        fehler "App vorzeitig beendet (Exit $RC). Log-Ende:"; tail -n "$LOG_ENDE" "$LOG" >&2
        case "$RC" in 4|5) exit "$RC" ;; *) exit 6 ;; esac   # 4 = Demo verweigert, 5 = Ort abgelehnt (App-Wächter)
    fi
    # bereit gemeldet und danach beendet: weiter zu den Screenshots (Fenster fehlt dann evtl.)
fi
echo "Bereit nach $((t / 10)),$((t % 10)) s."

sleep "$WARTE"

# --- Screenshot (nur dieses Fenster – niemals Vollbild) ---------------------------------
if [ -n "$OUT" ]; then
    WID=""
    for try in 1 2 3 4 5 6 7 8 9 10 11 12; do
        WID="$("$FID" "$PID" "$FENSTERNR" 2>/dev/null)" && [ -n "$WID" ] && break
        WID=""; sleep 0.5
    done
    if [ -z "$WID" ]; then
        fehler "kein sichtbares Fenster Nr. $FENSTERNR für PID $PID. Log-Ende:"; tail -n "$LOG_ENDE" "$LOG" >&2; exit 8
    fi
    rm -f "$OUT"   # geprüft: fehlt oder ist ein PNG (pruefe_ausgabe)
    if ! screencapture -l"$WID" -o -x "$OUT" || [ ! -s "$OUT" ]; then
        fehler "screencapture für Fenster $WID fehlgeschlagen."; exit 8
    fi
    # Das Profil der Aufnahme folgt der Bildschirmeinstellung (mal sRGB, mal Display P3); Viewer ohne Farbverwaltung zeigen
    # P3 blass, und Vorher-Nachher-Bilder wären nicht vergleichbar. Darum immer sRGB (bei sRGB bleibt das Bild pixelgleich).
    if ! sips -m "/System/Library/ColorSync/Profiles/sRGB Profile.icc" "$OUT" --out "$OUT" >/dev/null 2>&1; then
        fehler "Umrechnung der Aufnahme nach sRGB fehlgeschlagen: $OUT"; exit 8
    fi
    GROESSE="$(sips -g pixelWidth -g pixelHeight "$OUT" 2>/dev/null | awk '/pixelWidth/{b=$2} /pixelHeight/{h=$2} END{print b "x" h}')"
    echo "Screenshot: $OUT (${GROESSE} px, Fenster-ID $WID)"
fi

zeige_warnungen   # nach der Aufnahme: auch Meldungen aus der Wartezeit sind dabei
if [ "$BEHALTEN" -eq 1 ]; then
    echo "BEHALTEN: PID=$PID BIBLIOTHEK=$RUNLIB LOG=$LOG"
    echo "(beendet sich nach $LEBEN s hart mit Exit 6; vorher nur per PID: kill $PID; danach $RUNLIB, $LOG und $BEREIT löschen)"
fi
if [ "$WARNZAHL" -gt 0 ]; then
    fehler "$WARNZAHL Warnung(en): Das Szenario ist nicht (ganz) hergestellt${OUT:+ – das Bild liegt vor, zeigt aber vermutlich den Grundzustand} (Exit 9)."
    exit 9
fi
exit 0
