#!/bin/bash
# Creates a distributable installer (DMG): dist/Gestures-for-macOS-<version>.dmg
# Usage (from the project folder): ./release.sh
#   If a "Developer ID Application" certificate is installed it is used for signing.
#   To also notarize with Apple: NOTARY_PROFILE="profile-name" bash release.sh
cd "$(dirname "$0")" || exit 1

NAME="Gestures for macOS"
BIN_NAME="GesturesForMacOS"
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist 2>/dev/null || echo "1.0")
OUT="$PWD/dist"
mkdir -p "$OUT"
STAGE="$PWD/build/stage"
APP="$STAGE/$NAME.app"
DMG="$OUT/Gestures-for-macOS-$VER.dmg"

# ---------- Build for all Macs (Apple Silicon and Intel) ----------
echo "Building version $VER… (takes a few minutes)"
FLAGS=""; BUILT=0
for TRY in "--arch arm64 --arch x86_64" \
           "--arch arm64 --arch x86_64 -Xswiftc -DNO_LIQUID_GLASS" \
           "-Xswiftc -DNO_LIQUID_GLASS"; do
  swift build -c release $TRY 2>&1 | tee build.log
  if [ "${PIPESTATUS[0]}" -eq 0 ]; then FLAGS="$TRY"; BUILT=1; break; fi
  echo ""; echo "Retrying with a different configuration…"
done
if [ "$BUILT" -ne 1 ]; then
  echo ""; echo "❌ Build failed. The full log is in build.log."
  grep -A3 "error:" build.log | head -20
  exit 1
fi
case "$FLAGS" in
  *x86_64*) echo "✔ Built for all Macs (Apple Silicon and Intel)";;
  *) echo "⚠️  Built for Apple Silicon only";;
esac

# ---------- Assemble and sign the app ----------
IDS="$(security find-identity -v -p codesigning 2>/dev/null)"
DEVID=$(echo "$IDS" | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)".*/\1/')
rm -rf "$STAGE"; mkdir -p "$STAGE"
tools/assemble_app.sh "$APP" "$(swift build -c release $FLAGS --show-bin-path)" "$DEVID" || { echo "❌ Assembling or signing the app failed"; exit 1; }
echo "✔ Signature is valid"
if [ -n "$DEVID" ]; then SIGNED="devid"; else SIGNED="local"; fi

# ---------- Installer image ----------
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/READ ME - Install and first launch.txt" <<'EOF_README'
Gestures for macOS
==================

Install
1. Drag "Gestures for macOS" to the Applications folder (shown next to it).
2. Open the app from Applications.

If macOS blocks the first launch
- Open System Settings → Privacy & Security, scroll down and click "Open Anyway" next to the app name.
  (Right-click the app → Open also works on some versions.)

Permissions (one time)
The app needs two permissions to detect gestures and run actions:
- System Settings → Privacy & Security → Accessibility: enable "Gestures for macOS".
- System Settings → Privacy & Security → Input Monitoring: enable "Gestures for macOS".
After granting the permissions, click "Restart" in the app window.

Usage
- "All Apps": gestures that work in every app.
- "Add App": different gestures for a specific app.
- The app stays out of the Dock and runs in the background. Open its window from the hand icon in the menu bar, or open the app again from Applications or Spotlight.
- Settings are stored in Application Support; removing the app does not delete them.
EOF_README

cat > "$STAGE/קרא אותי - התקנה והפעלה ראשונה.txt" <<'EOF_README_HE'
מחוות macOS
===========

התקנה
1. גרור את "מחוות macOS" אל התיקייה Applications (התיקייה שמופיעה לידה).
2. פתח את האפליקציה מתוך Applications.

אם macOS חוסמת את הפתיחה הראשונה
- היכנס להגדרות מערכת ← פרטיות ואבטחה, גלול למטה ולחץ "פתח בכל זאת" ליד שם האפליקציה.

אישורים (פעם אחת)
- הגדרות מערכת ← פרטיות ואבטחה ← נגישות: הפעל את "מחוות macOS".
- הגדרות מערכת ← פרטיות ואבטחה ← ניטור קלט: הפעל את "מחוות macOS".
אחרי מתן האישורים לחץ בחלון האפליקציה על "הפעל מחדש".

שימוש
- "כל האפליקציות": מחוות שפועלות בכל אפליקציה, גם באפליקציות שיותקנו בהמשך.
- "הוסף אפליקציה": מחוות שונות לאפליקציה מסוימת.
- האפליקציה לא מופיעה ב-Dock ורצה ברקע. את החלון, השפה ובדיקת העדכונים פותחים מסמל היד בשורת התפריטים למעלה, או פשוט פותחים את האפליקציה שוב מ-Applications או מ-Spotlight.
- השפה נקבעת לפי שפת המערכת, ואפשר לשנות אותה בתפריט של סמל היד ← שפה.
EOF_README_HE

rm -f "$DMG"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null || { echo "❌ Creating the DMG failed"; exit 1; }
[ "$SIGNED" = "devid" ] && codesign --force --timestamp --sign "$DEVID" "$DMG"

# ---------- Notarization (optional) ----------
NOTARIZED=0
if [ "$SIGNED" = "devid" ] && [ -n "$NOTARY_PROFILE" ]; then
  echo "Submitting to Apple for notarization… (takes a few minutes)"
  if xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait && xcrun stapler staple "$DMG"; then
    NOTARIZED=1
  else
    echo "⚠️  Notarization failed. The file was created but is not notarized."
  fi
fi

( cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256" )

# ---------- Automatic updates: sign the DMG and write appcast.xml ----------
# The private key is in the login keychain (account "gestures-for-macos").
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Info.plist)
SPARKLE_BIN="$(dirname "$(swift build -c release --show-bin-path)")/../artifacts/sparkle/Sparkle/bin"
[ -d "$SPARKLE_BIN" ] || SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
SIG=$("$SPARKLE_BIN/sign_update" --account gestures-for-macos "$DMG") || { echo "❌ Signing the update failed"; exit 1; }
URL="https://github.com/daniel-trackpad-apps/Gestures-for-macOS/releases/download/v$VER/$(basename "$DMG")"
cat > appcast.xml <<EOF_APPCAST
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Gestures for macOS</title>
    <item>
      <title>Version $VER</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VER</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>https://github.com/daniel-trackpad-apps/Gestures-for-macOS/releases/tag/v$VER</sparkle:releaseNotesLink>
      <enclosure url="$URL" type="application/octet-stream" $SIG />
    </item>
  </channel>
</rss>
EOF_APPCAST
echo "✔ appcast.xml updated. It takes effect once the release v$VER is published on GitHub and appcast.xml is pushed."

# Copy for the local distribution folder (only on the developer's Mac)
LOCAL_DIST="$PWD/../להפצה"
[ -d "$LOCAL_DIST" ] && cp "$DMG" "$LOCAL_DIST/"

echo ""
echo "✅ Created: $DMG"
echo "   Size: $(du -h "$DMG" | cut -f1)"
if [ "$NOTARIZED" -eq 1 ]; then
  echo "   Status: signed and notarized by Apple. Ready for everyone."
elif [ "$SIGNED" = "devid" ]; then
  echo "   Status: signed but not notarized. To notarize: NOTARY_PROFILE=\"name\" bash release.sh"
else
  echo "   Status: not signed for distribution. Users will need to click \"Open Anyway\" on first launch."
  echo "   To avoid the warning you need an Apple Developer account (\$99/year)."
fi
