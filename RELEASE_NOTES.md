# Gestures for macOS 2.6

## What's new
- **Exclude apps from All Apps.** On the **All Apps** page, click **Exclude App** and choose where the gestures for all apps should not work. Gestures you set up just for that app still work.
- An app that is already in your list can also be excluded, or included again, from its **…** menu. A small sign next to its name shows that it is excluded.

## מה חדש
- **החרגת אפליקציות מ"כל האפליקציות".** במסך **כל האפליקציות** לוחצים על **החרג אפליקציה** ובוחרים איפה המחוות הכלליות לא יפעלו. מחוות שהגדרת לאפליקציה הזו בנפרד ימשיכו לפעול.
- אפליקציה שכבר נמצאת ברשימה אפשר להחריג, או לבטל את ההחרגה, גם מתפריט **…** שלה. סימן קטן ליד השם מראה שהיא מוחרגת.

---

# Gestures for macOS 2.5

## What's new
- **Open at Login.** Gestures can start automatically when you log in. Turn it on from the hand icon in the menu bar, or from the one-time suggestion in the window.
- **See what your last gesture did.** The window now shows the last gesture and what happened, or why it didn't run, right below the on/off switch.
- **Clearer status.** A green dot shows that gestures are on. If no trackpad is found, or two-finger gestures need Input Monitoring, the window says exactly that.
- **Gentle update reminders.** When an update is ready, a small dot appears on the hand icon and the menu shows **Update Available…**. After updating, the window tells you which version you now have.
- **Safer when locked.** Gestures don't run actions while the screen is locked, or from the touch that wakes the display.
- **Easier to add a gesture.**
  - Recorded shortcuts are shown as keys and named by them (for example ⌘1 or F5), and re-recording keeps the name you typed.
  - The gesture sheet tells you when no trackpad is found, and shows a hint if nothing is detected after 15 seconds.
  - Gestures that macOS also uses are marked in the gesture list.
  - After saving, a short message reminds you to switch to another app to try it.
- **A quick start.** An empty **All Apps** page suggests up to three gestures you can add with one click, none of which clash with macOS.
- **Linked apps.** Removing an app, or adding one to a group, now names the other apps that are affected. Removing the main app of a group keeps the gestures for the other apps.
- **Your settings are safer.** If a settings file can't be fully read, the rest still loads, a backup copy is kept, and the window tells you with a button to show it in Finder. Gestures saved by a newer version are kept and marked **Needs a newer version**.
- **More reliable.**
  - A menu action in an app that isn't responding no longer freezes Gestures.
  - Clicking the trackpad no longer triggers a tap or corner gesture by mistake.
  - Three- and four-finger gestures work even without Input Monitoring.
  - Closing the window brings back the app you were using, so the next gesture works right away.
  - Opening the app a second time shows the window of the copy that's already running.
- **Better feedback.** **Send Feedback…** fills in your version and system details and copies recent diagnostic lines so you can paste them. The diagnostic log uses your local time and keeps recent history when it gets long.
- Small text is darker and easier to read, and a focused gesture card can be deleted with the Delete key.

---

# Gestures for macOS 2.4.1

## What's new
- No more popup when a gesture runs. The small bubble that showed the action on every gesture has been removed.

---

# Gestures for macOS 2.4

## What's new
- **A new look.** Warm, calm colors, and every gesture is a card with a small trackpad that shows the movement when you point at it.
- **Easier to add a gesture.** Pick it from a list of cards, or click **Detect on Trackpad** and just perform it. Then choose what it does from cards: common actions, system and media, keyboard shortcuts, or any item from the app's own menus.
- **Record any shortcut.** The Shortcuts tab starts with **Record a Shortcut**: press any key combination and the gesture will send it.
- **One search** finds actions, shortcuts and menu items together.
- **Always in the background.** The app no longer appears in the Dock. Open its window, pause gestures or change the language from the hand icon in the menu bar. If the icon is hidden (for example behind the camera notch), just open the app again from Applications or Spotlight and its window appears.
- Deleting a gesture now asks first.
- More reliable: gestures keep working when a trackpad is connected or reconnected, and swipes are recognized more consistently.

---

# Gestures for macOS 2.3

## What's new
- **Gestures keep working after sleep.** After closing the lid long enough for the Mac to fully sleep, actions could stop running until listening was turned off and on again. The app now reconnects to the trackpad on its own when the Mac wakes up. Thanks for the detailed bug report!
- **Send Feedback.** A new item in the Help menu and in the menu-bar icon, to report a problem or suggest an idea.
- **Quiet launch.** When the app starts in the background, for example at login, its window no longer pops up.
- Apps added through an alias now show their real icon, without the alias arrow.
- The window buttons follow the language chosen in the app.
- Shorter English label: **Add Similar App**.

---

# Gestures for macOS 2.2

## What's new
- Apps in a linked group now show their icons stacked together, both in the apps list and on the app's screen.

---

# Gestures for macOS 2.1

## What's new
- **Linked apps.** Similar apps, like browsers, can now share the same gestures. Open an app, click **Add an App That Works the Same**, and pick another app. Any change you make later applies to every app in the group. Remove an app from the group with its ✕.
- Actions taken from an app's menus are marked in groups, since they work in the other apps only if those have a menu item with the same name.

## Requirements
- macOS 14 or later
- A trackpad (Magic Mouse is not supported)

---

# Gestures for macOS 2.0

## What's new
- **Hebrew and English in one app.** The interface follows your Mac's language (Hebrew is shown right-to-left). You can also pick a language from **Gestures → Language**.
- **Automatic updates.** The app checks for new versions and offers to install them. You can also check yourself from **Gestures for macOS → Check for Updates…**.
- Settings from the previous Hebrew-only build (מחוות macOS) are moved over automatically on first launch.

Note: versions 1.x don't include automatic updates, so this one update has to be installed by hand. From 2.0 on, updates arrive automatically.

## Requirements
- macOS 14 or later
- A trackpad (Magic Mouse is not supported)
- Accessibility permission (Input Monitoring is optional)

## Note: the app is not signed
This app is not signed or notarized by Apple, so macOS will warn you the first time you open it. To open it anyway: System Settings > Privacy & Security > scroll down and click "Open Anyway".

---

# Gestures for macOS 1.1

## What's new
- Gestures set for **All Apps** now work reliably in every app, including apps you install or open after setting them up. The app in front is checked at the moment of each gesture, so no app is missed.
- Apps that don't report a bundle ID also get the All Apps gestures.
- The All Apps screen now says clearly that its gestures also apply to new apps.

## Requirements
- macOS 14 or later
- A trackpad (Magic Mouse is not supported)
- Accessibility permission (Input Monitoring is optional)

## Note: the app is not signed
This app is not signed or notarized by Apple, so macOS will warn you the first time you open it. To open it anyway: System Settings > Privacy & Security > scroll down and click "Open Anyway".

---

# Gestures for macOS 1.0

First public release.

## What it does
Gestures for macOS listens to your trackpad and runs a different action depending on which app is in front. For example, a two-finger swipe can switch tabs in Safari and go back a folder in Finder.

## Features
- Gestures: swipes (2/3/4 fingers), pinch, rotate, taps and holds, swipes along the trackpad edge, corner taps, and your own recorded custom gestures
- Actions: common shortcuts (Back, Forward, Close Window, New Tab, and more), system actions (volume, brightness, play/pause, screenshot, switch desktops), items from the active app's menus, and recorded keyboard shortcuts
- Set gestures for all apps, or for a specific app (app settings take priority)
- Warns you when a gesture conflicts with a built-in macOS gesture
- Diagnostic log

## Requirements
- macOS 14 or later
- A trackpad (Magic Mouse is not supported)
- Accessibility permission (Input Monitoring is optional)

## Note: the app is not signed
This app is not signed or notarized by Apple, so macOS will warn you the first time you open it. To open it anyway: System Settings > Privacy & Security > scroll down and click "Open Anyway".
