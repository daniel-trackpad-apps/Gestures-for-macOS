#!/bin/bash
# Creates a distributable installer (DMG): dist/Gestures-for-macOS-<version>.dmg
# Usage (from the project folder): ./release.sh
#   If a "Developer ID Application" certificate is installed it is used for signing.
#   To also notarize with Apple: NOTARY_PROFILE="profile-name" bash release.sh
# Safety gates (each one stops before anything is created). Overrides, only when you are sure:
#   ALLOW_DIRTY=1         build even though git has uncommitted changes
#   ALLOW_ARM_ONLY=1      allow an Apple Silicon only build (Intel Macs are then not offered the update)
#   ALLOW_NEW_IDENTITY=1  allow a different signing identity (every user must grant permissions again)
# This script publishes nothing. It prints the safe publishing steps at the end.
cd "$(dirname "$0")" || exit 1

NAME="Gestures for macOS"
BIN_NAME="GesturesForMacOS"
REPO="daniel-trackpad-apps/Gestures-for-macOS"

fail() { echo ""; echo "❌ $1"; [ -n "$2" ] && echo "❌ $2"; exit 1; }

# Returns 0 when version $1 is greater than version $2 (numeric parts separated by dots).
version_gt() {
  local IFS=. i x y n
  local -a a b
  read -r -a a <<< "$1"; read -r -a b <<< "$2"
  n=${#a[@]}; [ ${#b[@]} -gt "$n" ] && n=${#b[@]}
  for ((i = 0; i < n; i++)); do
    x=${a[i]:-0}; y=${b[i]:-0}
    if ((10#$x > 10#$y)); then return 0; fi
    if ((10#$x < 10#$y)); then return 1; fi
  done
  return 1
}
is_version() { [[ "$1" =~ ^[0-9]+(\.[0-9]+)*$ ]]; }

# ---------- Gate: everything is committed ----------
git rev-parse HEAD >/dev/null 2>&1 || fail "This folder is not a git repository." "התיקייה הזו אינה מאגר git."
if [ -n "$(git status --porcelain)" ]; then
  if [ "${ALLOW_DIRTY:-0}" = "1" ]; then
    echo "⚠️  There are uncommitted changes (ALLOW_DIRTY=1). The build will not match the recorded commit exactly."
  else
    git status --short
    fail "There are uncommitted changes. Commit them first, so the release can be traced to a commit (or ALLOW_DIRTY=1)." \
         "יש שינויים שלא נשמרו ב-git. צריך לעשות commit קודם (או ALLOW_DIRTY=1)."
  fi
fi
COMMIT=$(git rev-parse HEAD)

# ---------- Gate: version numbers ----------
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist 2>/dev/null) \
  || fail "Could not read CFBundleShortVersionString from Info.plist." "לא הצלחתי לקרוא את מספר הגרסה מ-Info.plist."
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Info.plist 2>/dev/null) \
  || fail "Could not read CFBundleVersion from Info.plist." "לא הצלחתי לקרוא את מספר ה-build מ-Info.plist."
is_version "$VER" || fail "Invalid version in Info.plist: '$VER'." "מספר גרסה לא תקין ב-Info.plist."
is_version "$BUILD" || fail "Invalid build number in Info.plist: '$BUILD'." "מספר build לא תקין ב-Info.plist."

if [ -f appcast.xml ]; then
  PREV_BUILD=$(sed -n 's|.*<sparkle:version>\([^<]*\)</sparkle:version>.*|\1|p' appcast.xml | head -1)
  PREV_VER=$(sed -n 's|.*<sparkle:shortVersionString>\([^<]*\)</sparkle:shortVersionString>.*|\1|p' appcast.xml | head -1)
  is_version "$PREV_BUILD" || fail "Could not read the previous build number from appcast.xml." "לא הצלחתי לקרוא את מספר ה-build הקודם מ-appcast.xml."
  version_gt "$BUILD" "$PREV_BUILD" \
    || fail "CFBundleVersion ($BUILD) must be greater than the published build ($PREV_BUILD), otherwise nobody is offered the update." \
            "צריך להעלות את CFBundleVersion ב-Info.plist (עכשיו $BUILD, בגרסה הקודמת $PREV_BUILD)."
  if [ "$VER" = "$PREV_VER" ]; then
    fail "Version $VER is already published. Raise CFBundleShortVersionString in Info.plist." \
         "גרסה $VER כבר פורסמה. צריך להעלות את מספר הגרסה ב-Info.plist."
  fi
else
  echo "⚠️  appcast.xml not found; skipping the comparison with the previous version."
fi

# ---------- Gate: the GitHub release does not exist yet ----------
if command -v gh >/dev/null 2>&1; then
  if gh release view "v$VER" --repo "$REPO" >/dev/null 2>&1; then
    fail "The release v$VER already exists on GitHub." "הגרסה v$VER כבר קיימת בגיטהב."
  fi
else
  echo "⚠️  gh is not installed; could not check whether v$VER already exists on GitHub."
fi

OUT="$PWD/dist"
mkdir -p "$OUT"
STAGE="$PWD/build/stage"
APP="$STAGE/$NAME.app"
DMG="$OUT/Gestures-for-macOS-$VER.dmg"
# The designated requirement includes the certificate's personal details; dist/ is not in git.
DR_FILE="$OUT/.designated-requirement"

# ---------- Build for all Macs (Apple Silicon and Intel) ----------
echo "Building version $VER (build $BUILD)… (takes a few minutes)"
FLAGS="--arch arm64 --arch x86_64"
swift build -c release $FLAGS 2>&1 | tee build.log; OK=${PIPESTATUS[0]}
if [ "$OK" -ne 0 ] && [ "${ALLOW_ARM_ONLY:-0}" = "1" ]; then
  echo ""; echo "Universal build failed. Retrying for this Mac only (ALLOW_ARM_ONLY=1)…"
  FLAGS=""
  swift build -c release 2>&1 | tee build.log; OK=${PIPESTATUS[0]}
fi
if [ "$OK" -ne 0 ]; then
  echo ""; echo "❌ Build failed. The full log is in build.log."
  grep -A3 "error:" build.log | head -20
  exit 1
fi
BINDIR=$(swift build -c release $FLAGS --show-bin-path) || fail "Could not find the build folder."

# ---------- Assemble and sign the app ----------
IDS="$(security find-identity -v -p codesigning 2>/dev/null)"
DEVID=$(echo "$IDS" | grep -m1 "Developer ID Application" | sed -E 's/.*"(.*)".*/\1/')
rm -rf "$STAGE"; mkdir -p "$STAGE"
RELEASE=1 tools/assemble_app.sh "$APP" "$BINDIR" "$DEVID" \
  || fail "Assembling or signing the app failed." "הרכבת האפליקציה או החתימה נכשלו."
echo "✔ Signature is valid"
if [ -n "$DEVID" ]; then SIGNED="devid"; else SIGNED="local"; fi

# ---------- Gate: built for both Intel and Apple Silicon ----------
ARCHS=$(lipo -archs "$APP/Contents/MacOS/$BIN_NAME" 2>/dev/null) || fail "lipo could not read the app binary."
HW_REQ=""
has_arch() { case " $ARCHS " in *" $1 "*) return 0;; esac; return 1; }
if has_arch arm64 && has_arch x86_64; then ARCH_CASE=both
elif has_arch arm64; then ARCH_CASE=arm
else ARCH_CASE=none; fi
case "$ARCH_CASE" in
  both)
    echo "✔ Built for all Macs (Apple Silicon and Intel): $ARCHS";;
  arm)
    if [ "${ALLOW_ARM_ONLY:-0}" = "1" ]; then
      echo "⚠️  Built for Apple Silicon only (ALLOW_ARM_ONLY=1). Intel Macs will not be offered this update."
      # Supported by Sparkle 2.9+; Intel Macs then skip this update instead of installing an app that does not open.
      HW_REQ=$'\n      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>'
    else
      fail "The app was built only for: $ARCHS. On Intel Macs it would not open (or ALLOW_ARM_ONLY=1)." \
           "האפליקציה נבנתה רק ל-$ARCHS. במחשבי Intel היא לא תיפתח. עוצרים."
    fi;;
  *)
    fail "The app was built only for: $ARCHS. Apple Silicon is missing." "חסרה תמיכה ב-Apple Silicon ($ARCHS). עוצרים.";;
esac

# ---------- Gate: same signing identity as before (keeps the users' permissions) ----------
dr_of() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/^designated => //p'; }
NEW_DR=$(dr_of "$APP")
[ -n "$NEW_DR" ] || fail "Could not read the designated requirement of the new app." "לא הצלחתי לקרוא את זהות החתימה של האפליקציה החדשה."
OLD_DR=""; OLD_DR_SRC=""
if [ -f "$DR_FILE" ]; then
  OLD_DR=$(cat "$DR_FILE"); OLD_DR_SRC="$DR_FILE"
elif [ -d "/Applications/$NAME.app" ]; then
  OLD_DR=$(dr_of "/Applications/$NAME.app"); OLD_DR_SRC="the app installed in /Applications"
fi
if [ -z "$OLD_DR" ]; then
  echo "⚠️  No previous signing identity to compare with. This one will be saved at the end of the run."
elif [ "$OLD_DR" != "$NEW_DR" ]; then
  echo ""
  echo "Previous ($OLD_DR_SRC): $OLD_DR"
  echo "New: $NEW_DR"
  if [ "${ALLOW_NEW_IDENTITY:-0}" = "1" ]; then
    echo "⚠️  The signing identity changed (ALLOW_NEW_IDENTITY=1). Every user will have to grant Accessibility and Input Monitoring again."
  else
    fail "The signing identity changed. This update would reset Accessibility and Input Monitoring for every user (or ALLOW_NEW_IDENTITY=1)." \
         "זהות החתימה השתנתה. העדכון יאפס את ההרשאות (נגישות וניטור קלט) אצל כל המשתמשים. עוצרים."
  fi
else
  echo "✔ Same signing identity as the previous version"
fi

# ---------- Gate: smoke test (the signed app still loads MultitouchSupport and Sparkle) ----------
SMOKE_LOG="$PWD/build/smoke.log"
SMOKE_BIN="$APP/Contents/MacOS/$BIN_NAME"
if command -v timeout >/dev/null 2>&1; then
  timeout 20 "$SMOKE_BIN" --smoke-test >"$SMOKE_LOG" 2>&1; SMOKE_RC=$?
else
  "$SMOKE_BIN" --smoke-test >"$SMOKE_LOG" 2>&1 &
  SMOKE_PID=$!
  ( sleep 20; kill -9 "$SMOKE_PID" 2>/dev/null ) &
  WATCH_PID=$!
  wait "$SMOKE_PID"; SMOKE_RC=$?
  kill "$WATCH_PID" 2>/dev/null; wait "$WATCH_PID" 2>/dev/null
fi
if [ "$SMOKE_RC" -ne 0 ] || ! grep -q '^SMOKE OK' "$SMOKE_LOG"; then
  tail -20 "$SMOKE_LOG"
  fail "Smoke test failed (exit code $SMOKE_RC). The signed app does not start correctly. Log: $SMOKE_LOG" \
       "בדיקת העשן נכשלה: האפליקציה החתומה לא נטענת כמו שצריך. עוצרים."
fi
echo "✔ Smoke test passed: $(grep -m1 '^SMOKE OK' "$SMOKE_LOG")"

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
# The commit this release was built from (for a later rollback or rebuild)
echo "$COMMIT" > "$OUT/Gestures-for-macOS-$VER.commit"

# ---------- Automatic updates: sign the DMG and write appcast.xml ----------
# The private key is in the login keychain (account "gestures-for-macos").
SPARKLE_BIN="$(dirname "$BINDIR")/../artifacts/sparkle/Sparkle/bin"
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
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>$HW_REQ
      <sparkle:releaseNotesLink>https://github.com/daniel-trackpad-apps/Gestures-for-macOS/releases/tag/v$VER</sparkle:releaseNotesLink>
      <enclosure url="$URL" type="application/octet-stream" $SIG />
    </item>
  </channel>
</rss>
EOF_APPCAST
echo "✔ appcast.xml updated. It takes effect once the release v$VER is published on GitHub and appcast.xml is pushed."
# Remember the signing identity, so the next release is compared with this one.
echo "$NEW_DR" > "$DR_FILE"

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

# ---------- Safe publishing steps (not done by this script) ----------
echo ""
echo "Publish in this order. appcast.xml goes last, so users are never offered a file that is not online yet:"
echo "  1) gh release create \"v$VER\" \"$DMG\" --repo $REPO --target $COMMIT --title \"Version $VER\" --notes-file RELEASE_NOTES.md"
echo "  2) curl -sfIL \"$URL\" >/dev/null && echo \"The DMG is online\""
echo "  3) Only if step 2 succeeded: git add appcast.xml && git commit -m \"appcast: $VER\" && git push"
echo "  Built from commit $COMMIT (saved in $OUT/Gestures-for-macOS-$VER.commit)"
