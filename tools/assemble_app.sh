#!/bin/bash
# Assembles and signs the .app bundle. Used by build.sh and release.sh.
# Usage: tools/assemble_app.sh <path/to/App.app> <swift bin dir> [devid identity]
set -e
APP="$1"; BINDIR="$2"; DEVID="$3"
BIN_NAME="GesturesForMacOS"

rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BINDIR/$BIN_NAME" "$APP/Contents/MacOS/$BIN_NAME"
cp Info.plist "$APP/Contents/Info.plist"
# Sparkle (automatic updates)
ditto "$BINDIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"

# App icon (generated once if it does not exist yet)
ICNS="$PWD/Resources/AppIcon.icns"
if [ ! -f "$ICNS" ] && [ -f tools/make_icon.swift ]; then
  rm -rf build/AppIcon.iconset
  swift tools/make_icon.swift build/AppIcon.iconset 2>&1 | tail -3
  iconutil -c icns build/AppIcon.iconset -o "$ICNS" 2>&1
fi
[ -f "$ICNS" ] && cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
# App name in each language (Hebrew on Hebrew systems: "מחוות macOS")
cp -R Resources/en.lproj Resources/he.lproj "$APP/Contents/Resources/"

# Signing: inside-out. A stable certificate keeps the granted permissions between versions.
# Hardened runtime only with a real certificate (it blocks injected libraries). With an ad-hoc
# signature ("-") it stays off: library validation would refuse to load Sparkle.framework (no Team ID)
# and the app would crash at launch. --timestamp needs a Developer ID.
# RELEASE=1 (set by release.sh): stop instead of falling back to an ad-hoc signature.
if [ -n "$DEVID" ]; then
  SIGN="$DEVID"; OPTS=(--options runtime --timestamp)
else
  SIGN=$(security find-identity -v -p codesigning | grep -m1 "Apple Development" | awk '{print $2}')
  SIGN="${SIGN:--}"; OPTS=(--options runtime)
  if [ "$SIGN" = "-" ]; then
    OPTS=()
    if [ "${RELEASE:-0}" = "1" ]; then
      echo "❌ No signing certificate found. A release signed without a certificate would reset the permissions of every user. Stopping."
      echo "❌ לא נמצאה תעודת חתימה. גרסה בלי תעודה תאפס את ההרשאות אצל כל המשתמשים. עוצרים."
      exit 1
    fi
    echo "⚠️  No signing certificate found. Permissions may need to be granted again after every build."
  fi
fi
# Sparkle components, as in Sparkle's signing guide (no --deep). The XPC services keep their own entitlements.
SP="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for item in "$SP/XPCServices/Installer.xpc" "$SP/XPCServices/Downloader.xpc"; do
  [ -e "$item" ] && codesign --force ${OPTS[@]+"${OPTS[@]}"} --preserve-metadata=entitlements --sign "$SIGN" "$item"
done
for item in "$SP/Autoupdate" "$SP/Updater.app" "$APP/Contents/Frameworks/Sparkle.framework"; do
  [ -e "$item" ] && codesign --force ${OPTS[@]+"${OPTS[@]}"} --sign "$SIGN" "$item"
done
codesign --force ${OPTS[@]+"${OPTS[@]}"} --sign "$SIGN" "$APP"
codesign --verify --deep --strict "$APP"
