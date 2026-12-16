#!/bin/zsh -l
# Fabrique PerfectDisplay.app (version optimisée), la signe pour cette machine,
# l'installe dans ~/Applications et la lance. À relancer après chaque modification du code.
#
# La compilation se fait dans ~/Library/Caches/PerfectDisplay,
# pour garder le dossier du projet léger (et hors de toute synchro type iCloud).
cd "$(dirname "$0")" || exit 1
set -e

TRAVAIL="$HOME/Library/Caches/PerfectDisplay"
swift build -c release --scratch-path "$TRAVAIL/build" 2>&1 | tee journal.txt

APP="$TRAVAIL/PerfectDisplay.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$TRAVAIL/build/release/PerfectDisplay" "$APP/Contents/MacOS/"
cp Ressources/Info.plist "$APP/Contents/"
[[ -f Ressources/AppIcon.icns ]] && cp Ressources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"   # signature locale (ad hoc), suffisante sur ce Mac

pkill -f "$HOME/Applications/PerfectDisplay.app/Contents/MacOS/PerfectDisplay" || true   # seulement l'app installée
mkdir -p ~/Applications
rm -rf ~/Applications/PerfectDisplay.app
cp -R "$APP" ~/Applications/
open ~/Applications/PerfectDisplay.app
echo "PerfectDisplay installée dans ~/Applications et lancée."
