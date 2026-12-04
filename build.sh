#!/bin/bash
# Builds the app, signs it, installs it to ~/Applications and launches it.
cd "$(dirname "$0")" || exit 1

APP_NAME="Gestures for macOS"
BIN_NAME="GesturesForMacOS"

echo "Building… (the first build takes about a minute)"
EXTRA=""
swift build -c release 2>&1 | tee build.log; OK=${PIPESTATUS[0]}
if [ "$OK" -ne 0 ]; then
  echo ""; echo "Retrying without the newer system glass effect…"
  EXTRA="-Xswiftc -DNO_LIQUID_GLASS"
  swift build -c release $EXTRA 2>&1 | tee build.log; OK=${PIPESTATUS[0]}
fi
if [ "$OK" -ne 0 ]; then
  echo ""; echo "❌ Build failed. The full log is in build.log."
  grep -A3 "error:" build.log | head -20
  exit 1
fi

APP="$PWD/build/$APP_NAME.app"
tools/assemble_app.sh "$APP" "$(swift build -c release $EXTRA --show-bin-path)" || { echo "❌ Assembling or signing the app failed"; exit 1; }

pkill -x "$BIN_NAME" 2>/dev/null
# Replace the copy that is already installed (usually /Applications); otherwise install to ~/Applications
DEST="/Applications"
[ -d "/Applications/$APP_NAME.app" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
rm -rf "$DEST/$APP_NAME.app"
ditto "$APP" "$DEST/$APP_NAME.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/$APP_NAME.app" 2>/dev/null
open "$DEST/$APP_NAME.app"
echo "✅ The app is installed in $DEST and running."
