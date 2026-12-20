# Gemeinsame Helfer von dev-build.sh und dev-run.sh – nur per „source“ einbinden (kein eigener Aufruf).
# Setzt/benutzt die Variable CACHE. Läuft unter bash 3.2 (macOS).

fehler() { echo "Fehler: $*" >&2; }

# Löst einen absoluten Pfad auf, auch wenn er noch nicht existiert: Der vorhandene Teil wird per pwd -P
# (Symlinks!) aufgelöst, der fehlende Rest unverändert angehängt. „..“ vorher ausschließen (case "/$p/" in */../*).
aufgeloest() {
    local rest="" d="$1" basis
    while [ ! -d "$d" ]; do rest="/${d##*/}$rest"; d="${d%/*}"; [ -n "$d" ] || d="/"; done
    basis="$(cd "$d" && pwd -P)"
    case "$basis$rest" in /) echo / ;; *) echo "${basis%/}$rest" ;; esac
}

# Setzt CACHE (aufgelöst). Standard ~/Library/Caches/Fundus-Dev. FUNDUS_DEV_CACHE gilt nur unterhalb von
# ~/Library/Caches oder /private/tmp – sonst zeigten Aufräumen und Ausgabe-Sperren in einen Nutzerordner.
waehle_cache() {
    CACHE="${FUNDUS_DEV_CACHE:-$HOME/Library/Caches/Fundus-Dev}"
    case "$CACHE" in /*) ;; *) fehler "Cache-Pfad muss absolut sein: $CACHE"; exit 2 ;; esac
    case "/$CACHE/" in */../*) fehler "„..“ im Cache-Pfad nicht erlaubt: $CACHE"; exit 2 ;; esac
    CACHE="$(aufgeloest "$CACHE")"
    case "$CACHE/" in
        "$(aufgeloest "$HOME/Library/Caches")"/?*|/private/tmp/?*) ;;
        *) fehler "Cache-Ordner nur unterhalb von ~/Library/Caches oder /private/tmp (FUNDUS_DEV_CACHE): $CACHE"; exit 2 ;;
    esac
}

# Gemeinsame Sperre von Build und Lauf (Verzeichnis im Cache, mkdir ist atomar): Wer baut oder die App startet, wartet auf
# den anderen – sonst startet ein Lauf mit halbfertiger App, oder zwei Aufnahmen stören sich (inaktives Fenster).
#   nimm_sperre MAX_SEKUNDEN [PFAD]   → 0 = gehalten, 1 = nach MAX_SEKUNDEN nicht frei geworden;   gib_sperre [PFAD]
#   (Standard-Pfad: $CACHE/werkbank.lock)
nimm_sperre() {
    local sperre="${2:-$CACHE/werkbank.lock}" gewartet=0 pid
    while ! mkdir "$sperre" 2>/dev/null; do
        pid="$(cat "$sperre/pid" 2>/dev/null)"
        if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then rm -rf "$sperre"; continue; fi   # verwaist
        if [ -z "$pid" ] && [ -n "$(find "$sperre" -maxdepth 0 -mmin +30 2>/dev/null)" ]; then rm -rf "$sperre"; continue; fi
        [ "$gewartet" -eq 0 ] && echo "Warte auf einen anderen laufenden Build oder Lauf …"
        sleep 2; gewartet=$((gewartet + 2))
        if [ "$gewartet" -ge "$1" ]; then fehler "Sperre $sperre nach $1 s nicht frei."; return 1; fi
    done
    echo $$ > "$sperre/pid"
}
gib_sperre() { rm -rf "${1:-$CACHE/werkbank.lock}"; }

# Globale Sperre für App-LÄUFE (unabhängig von FUNDUS_DEV_CACHE): Zwei parallele Stränge mit eigenem Cache dürfen nie
# gleichzeitig ein App-Fenster haben (inaktive Fenster verfälschen Aufnahmen). Reihenfolge immer: erst die Cache-Sperre
# (nimm_sperre), dann diese – so gibt es keine Verklemmung. Nur dev-run.sh hält sie, und nur während die App läuft.
APP_SPERRE="$HOME/Library/Caches/Fundus-Dev/app.lock"

# Setzt DEV_ID: Standard de.dwbkd.fundus.dev. FUNDUS_DEV_ID erlaubt nur Varianten mit diesem Präfix (nie die echte ID
# de.dwbkd.fundus) – so haben parallel arbeitende Stränge eigene Einstellungen und eigene LaunchServices-Einträge.
waehle_dev_id() {
    DEV_ID="${FUNDUS_DEV_ID:-de.dwbkd.fundus.dev}"
    case "$DEV_ID" in *[!A-Za-z0-9.]*) fehler "FUNDUS_DEV_ID enthält unerlaubte Zeichen: $DEV_ID"; exit 2 ;; esac
    case "$DEV_ID" in
        de.dwbkd.fundus.dev|de.dwbkd.fundus.dev[a-z0-9]*|de.dwbkd.fundus.dev.?*) ;;
        *) fehler "FUNDUS_DEV_ID muss mit „de.dwbkd.fundus.dev“ beginnen (nie die echte ID de.dwbkd.fundus): $DEV_ID"; exit 2 ;;
    esac
}
