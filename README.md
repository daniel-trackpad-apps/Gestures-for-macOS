# Gestures for macOS

![Gestures for macOS: gestures for all apps and per app](docs/main-window-2026.png)

Run actions with trackpad gestures, and choose a different action for each app.

<a href="https://macnative.io/apps/gestures-for-macos?utm_source=macnative-badge&utm_medium=referral" target="_blank" rel="noopener"><img src="https://macnative.io/badge?kind=week-2&theme=default&slug=gestures-for-macos" alt="#2 Launch of the Week on MacNative" width="212" height="58" /></a> <a href="https://macpip.com/apps/gestures-for-macos?ref=badge"><img src="https://macpip.com/badge/gestures-for-macos.svg" height="58" alt="Listed on MacPip"></a> <a href="#tip-jar"><img src="docs/bitcoin-badge.svg" height="58" alt="Tip in Bitcoin"></a>

Gestures for macOS is a small native Mac app that lets you swipe, pinch, tap or hold on the trackpad to trigger actions. What happens depends on the app in front: the same gesture can go Back in Finder and switch tabs in Safari, and you decide which. The app does not replace the gestures macOS already has. It adds your own on top of them.

Requires macOS 14 or later and a trackpad (Magic Mouse is not supported).

## Tip jar

<img src="docs/bitcoin-qr.svg" width="150" align="right" alt="Bitcoin QR code: scan to tip">

**Saved you a few clicks? Swipe a few sats this way.**

Gestures for macOS is free and open source, with no ads and no tracking. If it earned a spot on your Mac, drop a few sats in the jar <img src="docs/bitcoin-coin.svg" height="20" alt="₿" align="top">

```
bc1qzr9dywd2un4ff2xuhyqak0gs779cdrrfvsah9f
```

<sub>Click the copy icon on the address, or scan the code. Prefer fiat? [Buy me a coffee on Ko-fi](https://ko-fi.com/daniel553).</sub>

<br clear="right">

## Screenshots

<p align="center">
  <img src="docs/linked-apps-2026.png" alt="Linked apps: Safari and Chrome share the same gestures" width="49%">
  <img src="docs/add-gesture-2026.png" alt="Adding a gesture" width="49%">
</p>

## Features

- **Many gestures.** Swipes with two, three or four fingers, pinch in and out, rotate, taps and holds with several fingers, slides along the trackpad edge, and corner taps. You can also record a gesture: perform it on the trackpad and the app recognizes it.
- **Simple actions.** A short list of basics: Back, Forward, Close Window, New Window, New Tab, Tab to the Left or Right, Reload, Copy and Paste. You can also pick any item from the menus of the app in front, or record any keyboard shortcut.
- **Hebrew and English.** The interface follows your Mac's language, or pick one from the hand icon in the menu bar → **Language**.
- **Automatic updates.** New versions are offered from inside the app.
- **Per-app or global.** Set a gesture for all apps, or only for one app. Gestures set for all apps also work automatically in apps you install later. When both exist for the same gesture, the app-specific one wins. You can also exclude apps from the global gestures.
- **Linked apps.** Let similar apps, like browsers, share one set of gestures. Changes apply to all of them.
- **Light on resources.** Nothing runs while you are not using a gesture.
- **Lives in the menu bar.** No Dock icon. Everything is in the small hand icon, including **Open at Login**.
- **Native look.** A native SwiftUI app with a warm, calm look and real app icons.
- **Private.** No account and no data collection. The only network access is the update check against this GitHub repository.

## Examples

- **In Safari:** two-finger swipe left or right switches tabs.
- **In Finder:** two-finger swipe goes back to the previous folder, or forward.
- **In every app:** three-finger pinch closes the window.
- **In every app:** four-finger tap opens a new tab or window.
- **Something buried in the menus:** give it a gesture so you never have to look for it again.

## Install

### Download

Download the latest `.dmg` from the [Releases](../../releases) page, open it, and drag **Gestures for macOS** to the **Applications** folder.

### Build from source

You need the Xcode command line tools (`xcode-select --install`).

```bash
git clone https://github.com/daniel-trackpad-apps/Gestures-for-macOS.git
cd Gestures-for-macOS
./build.sh
```

This builds the app and launches it. If the app is already in `/Applications`, that copy is replaced; otherwise it is installed to `~/Applications`. A build you make yourself is signed differently from the official one, so macOS may ask for the permissions again. To create a distributable DMG, run `./release.sh` (the result is in `dist/`).

### First launch

The app is not notarized by Apple, so macOS asks for a one-time approval the first time you open it:

- **macOS 15 or later:** try to open the app, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. Confirm with your password or fingerprint.
- **macOS 14:** right-click the app, choose **Open**, then **Open** again.

### Permissions

The app needs two permissions. On first launch its window shows two buttons, **Open Input Monitoring** and **Open Accessibility**:

- **Accessibility:** to send keyboard shortcuts and read the menus of other apps.
- **Input Monitoring:** to detect gestures on the trackpad.

Each button opens **System Settings → Privacy & Security**. Enable Gestures for macOS in both lists. After granting Input Monitoring, click **Restart the app** in the app's window.

Is it safe? The app listens to trackpad gestures and mouse clicks, not to the keyboard, so it does not see what you type. The code is open, and updates are signed, so the app installs only updates that come from this project.

### Set up your first gesture

1. On the main screen click **All Apps**, or click **Add App** and pick a specific app.
2. Click **New Gesture**.
3. Choose the gesture from the list, or click **Detect on Trackpad** and perform it.
4. Pick an action and click **Save**.
5. Switch to another app and try it.

After the first setup, the app offers once to open automatically when you log in. You can turn this on or off any time from the hand icon → **Open at Login**.

## Good to know

- Actions do not run while the Gestures for macOS window itself is in front. To test, switch to another app.
- If a gesture is already used by macOS, the app warns you. To use it anyway, turn the system gesture off in **System Settings → Trackpad**.
- The app stays out of the Dock and has no menus at the top of the screen. It keeps running in the background. Everything is in the small hand icon in the menu bar: **Open Gestures Window**, **Listen for Gestures**, **Language**, **Open at Login**, **Check for Updates…**, **Send Feedback…** and **Quit**. Under **More** you find the two permissions, **Open Diagnostic Log** and **Restart App**.
- You can also open the app again (from Applications or Spotlight) to bring its window back.
- The main window shows the last gesture and what happened with it.

## Troubleshooting

- **It says "Gestures aren't working":** check that Gestures for macOS is enabled under both Accessibility and Input Monitoring, then click **Restart the app** in the window (or hand icon → **More** → **Restart App**).
- **It says "Trackpad not found":** three- and four-finger gestures, taps and corners need the trackpad. Reconnect it (or turn on the Magic Trackpad), then open the window again.
- **A gesture does nothing:** look at the last gesture line in the main window. It tells you if the gesture was recognized and what happened. Make sure the app in front is not Gestures for macOS itself, and that no system gesture conflicts. For more detail, open the hand icon → **More** → **Open Diagnostic Log**.
- **The app quits by itself:** in Finder choose **Go → Go to Folder**, paste `~/Library/Logs/DiagnosticReports`, and attach the newest file whose name starts with `GesturesForMacOS` to your report.
- **Reporting a problem:** hand icon → **Send Feedback…** opens a new issue on GitHub with the app version and system details filled in. You need a free GitHub account.

## Privacy

No account, no tracking and no data collection. The only network access is a daily update check against this GitHub repository (you can also check manually from the hand icon → **Check for Updates…**). Settings and the log are stored only on your Mac, in `~/Library/Application Support/GesturesForMacOS`.

## Uninstall

1. If **Open at Login** is on, turn it off from the hand icon in the menu bar.
2. Quit the app: hand icon → **Quit**.
3. Delete **Gestures for macOS** from the Applications folder.
4. Optionally remove what it left behind:
   - the folder `~/Library/Application Support/GesturesForMacOS` (settings and log),
   - the file `~/Library/Preferences/com.gesturesformacos.app.plist`,
   - the folder `~/Library/Caches/com.gesturesformacos.app`, if it exists,
   - the permissions: remove the app from the Accessibility and Input Monitoring lists in System Settings, or run `tccutil reset All com.gesturesformacos.app` in Terminal.

## License

MIT. See [LICENSE](LICENSE).
