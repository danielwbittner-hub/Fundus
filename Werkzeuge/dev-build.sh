#!/bin/bash
# Baut die DEV-Variante von FUNDUS (Bundle-ID de.dwbkd.fundus.dev) nach $CACHE/dd.
# Fasst weder build/ noch dist/ noch die installierte App an. Doku: Werkzeuge/LIESMICH.md
#
#   Werkzeuge/dev-build.sh [--basis-neu]
#   FUNDUS_CONFIG=Release Werkzeuge/dev-build.sh      (Release muss ebenfalls kompilieren)
#   FUNDUS_DEV_CACHE=/anderer/pfad                    (Standard: ~/Library/Caches/Fundus-Dev;
#                                                      nur unterhalb von ~/Library/Caches oder /private/tmp)
#   FUNDUS_DEV_ID=de.dwbkd.fundus.devXYZ              (Standard: de.dwbkd.fundus.dev; für einen parallelen Strang mit
#                                                      eigenen Einstellungen – nur Präfix de.dwbkd.fundus.dev erlaubt)
#
# Ausgabe nur: error:-Zeilen, Projektwarnungen, "Neue Projektwarnungen: N", zuletzt
# BUILD SUCCEEDED / BUILD FAILED. Exit-Code = der von xcodebuild (3 = falsche Bundle-ID,
# 2 = Vorbereitung gescheitert/Cache-Pfad abgelehnt, 4 = Build-Sperre nicht frei geworden).
set -u
set -o pipefail

BASIS_NEU=0
case "${1:-}" in
    "") ;;
    --basis-neu) BASIS_NEU=1 ;;
    -h|--hilfe|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Unbekannte Option: $1 (erlaubt: --basis-neu)" >&2; exit 2 ;;
esac

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
. "$ROOT/Werkzeuge/gemeinsam.sh"
CONFIG="${FUNDUS_CONFIG:-Debug}"
waehle_dev_id

waehle_cache
mkdir -p "$CACHE" || { echo "Cache-Ordner nicht anlegbar: $CACHE" >&2; exit 2; }
case "$CACHE/" in
    "$ROOT/"*) echo "Cache liegt im Projekt ($CACHE) – verweigert, es darf nie nach build/ o. Ä. gebaut werden." >&2; exit 2 ;;
esac

LOG="$CACHE/build.log"
BASIS="$CACHE/warnungen-basis.txt"

# --- Sperre (parallele Agenten bauen und starten nacheinander, auch mit dev-run.sh) ---------
nimm_sperre 1800 || exit 4
trap gib_sperre EXIT

cd "$ROOT" || exit 2

# --- Projekt neu erzeugen (nimmt neue .swift-Dateien auf) --------------------
if ! xcodegen generate >"$CACHE/xcodegen.log" 2>&1; then
    cat "$CACHE/xcodegen.log"
    echo "xcodegen fehlgeschlagen."
    echo "BUILD FAILED"
    exit 2
fi

# --- Bauen -------------------------------------------------------------------
AKTIONEN="build"
[ "$BASIS_NEU" -eq 1 ] && AKTIONEN="clean build"      # nur $CACHE/dd – Basis soll aus vollem Lauf stammen
EXTRA=""
[ "$CONFIG" != "Debug" ] && EXTRA="ONLY_ACTIVE_ARCH=YES"
# shellcheck disable=SC2086
xcodebuild -project Fundus.xcodeproj -scheme Fundus -configuration "$CONFIG" \
    -destination 'platform=macOS' -derivedDataPath "$CACHE/dd" \
    CODE_SIGNING_ALLOWED=NO PRODUCT_BUNDLE_IDENTIFIER="$DEV_ID" FUNDUS_URL_SCHEMA=fundus-dev $EXTRA \
    $AKTIONEN >"$LOG" 2>&1
STATUS=$?

# --- Auswertung --------------------------------------------------------------
# Compiler-/Linker-Fehler (ohne Doppelte; Xcode-Plugin-Rauschen mit „error:" mittendrin zählt nicht)
FEHLER='(^|: )(fatal )?error: '
grep -E "$FEHLER" "$LOG" | awk '!gesehen[$0]++'
LOGROOT="${ROOT#/private}"   # xcodebuild meldet für /private/tmp/… den Pfad /tmp/… (sonst ist das Gate unter /private/tmp blind)
grep -E ': warning: ' "$LOG" | grep -F -e "$ROOT/Fundus/" -e "$LOGROOT/Fundus/" -e "/Fundus/Fundus/" \
    | sed -E -e "s#^$ROOT/##" -e "s#^$LOGROOT/##" | sort -u >"$CACHE/warnungen-aktuell.txt"
cat "$CACHE/warnungen-aktuell.txt"

if [ "$STATUS" -ne 0 ]; then
    if ! grep -qE "$FEHLER" "$LOG"; then tail -n 15 "$LOG"; fi
    echo "(Volles Log: $LOG, ${SECONDS}s)"
    echo "BUILD FAILED"
    exit "$STATUS"
fi

APP="$CACHE/dd/Build/Products/$CONFIG/Fundus.app"
PLIST="$APP/Contents/Info.plist"
PB=/usr/libexec/PlistBuddy
# Der Dienst „An Fundus senden" (NSServices, Port FUNDUS) würde sonst mit der echten App kollidieren.
"$PB" -c 'Delete :NSServices' "$PLIST" >/dev/null 2>&1
ID="$("$PB" -c 'Print :CFBundleIdentifier' "$PLIST" 2>/dev/null)"
if [ "$ID" != "$DEV_ID" ]; then
    echo "!!! ACHTUNG: gebaute App hat Bundle-ID „$ID“ statt $DEV_ID – NICHT starten (könnte die echte Bibliothek berühren)."
    echo "BUILD FAILED"
    exit 3
fi

SCHEMA="$("$PB" -c 'Print :CFBundleURLTypes:0:CFBundleURLSchemes:0' "$PLIST" 2>/dev/null)"
if [ "$SCHEMA" != "fundus-dev" ]; then
    echo "!!! ACHTUNG: gebaute App nimmt Links für „$SCHEMA“ an statt fundus-dev – sie würde der echten App Links wegnehmen."
    "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister" -u "$APP" >/dev/null 2>&1
    echo "BUILD FAILED"
    exit 3
fi

# xcodebuild hat die App schon VOR dem Entfernen von NSServices bei Launch Services angemeldet (samt Dienst).
# Debug: neu einlesen. Andere Konfigurationen (Release-Prüfbau, gleiche Dev-Bundle-ID): gleich wieder abmelden.
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [ "$CONFIG" = "Debug" ]; then "$LSREG" -f "$APP"; else "$LSREG" -u "$APP"; fi >/dev/null 2>&1

# Warnungen: Zeilen-/Spaltennummern entfernen, damit verschobene Zeilen nicht als neu gelten
normal() { sed -E 's#:[0-9]+:[0-9]+: #: #' "$1" | sort -u; }
normal "$CACHE/warnungen-aktuell.txt" >"$CACHE/warnungen-norm.txt"
if [ ! -f "$BASIS" ] || [ "$BASIS_NEU" -eq 1 ]; then
    cp "$CACHE/warnungen-norm.txt" "$BASIS"
    echo "Warnungs-Basis gesetzt ($(wc -l <"$BASIS" | tr -d ' ') Projektwarnungen)."
else
    NEU="$(comm -13 "$BASIS" "$CACHE/warnungen-norm.txt")"
    if [ -n "$NEU" ]; then
        echo "Neue Projektwarnungen: $(printf '%s\n' "$NEU" | wc -l | tr -d ' ')"
        printf '%s\n' "$NEU"
    else
        echo "Neue Projektwarnungen: 0"
    fi
fi
echo "($CONFIG, ${SECONDS}s, Log: $LOG)"
echo "BUILD SUCCEEDED"
exit 0
