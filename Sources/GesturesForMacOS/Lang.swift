import Foundation
import SwiftUI

/// Interface language. Hebrew when the Mac's preferred language is Hebrew, English otherwise.
/// Can be forced from the app menu (stored in UserDefaults under "appLanguage": "he" / "en").
enum Lang {
    static let overrideKey = "appLanguage"

    static let isHebrew: Bool = {
        if let forced = UserDefaults.standard.string(forKey: overrideKey) { return forced == "he" }
        let preferred = Bundle.preferredLocalizations(from: ["en", "he"], forPreferences: Locale.preferredLanguages)
        return preferred.first == "he"
    }()

    static var direction: LayoutDirection { isHebrew ? .rightToLeft : .leftToRight }
}

/// Returns the English or the Hebrew text, according to the interface language.
func L(_ en: String, _ he: String) -> String { Lang.isHebrew ? he : en }

/// Where settings are stored: ~/Library/Application Support/GesturesForMacOS
enum AppPaths {
    static let folderName = "GesturesForMacOS"
    /// The folder used by the old Hebrew-only build (bundle id com.local.gesturemapper)
    static let legacyFolderName = "GestureMapper"
    static let legacyDefaultsDomain = "com.local.gesturemapper"

    /// Replaces the settings folder. Used only by the tests, so they never touch the real settings.
    nonisolated(unsafe) static var supportOverride: URL? = nil

    static var support: URL {
        if let supportOverride { return supportOverride }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// One-time move of settings from the old Hebrew-only build, so nothing has to be set up again.
    /// Runs before anything reads the settings. Never overwrites existing settings.
    static func migrateLegacyIfNeeded() {
        let fm = FileManager.default
        let defaults = UserDefaults.standard
        let marker = "migratedFromGestureMapper"
        guard !defaults.bool(forKey: marker) else { return }
        defer { defaults.set(true, forKey: marker) }

        let legacy = support.deletingLastPathComponent().appendingPathComponent(legacyFolderName, isDirectory: true)
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: support.appendingPathComponent("apps.json").path) {
            for name in ["apps.json", "custom-gestures.json"] {
                let from = legacy.appendingPathComponent(name)
                let to = support.appendingPathComponent(name)
                if fm.fileExists(atPath: from.path) && !fm.fileExists(atPath: to.path) {
                    try? fm.copyItem(at: from, to: to)
                }
            }
        }
        if let old = defaults.persistentDomain(forName: legacyDefaultsDomain) {
            for (key, value) in old where defaults.object(forKey: key) == nil && !key.hasPrefix("NS") {
                defaults.set(value, forKey: key)
            }
        }
    }
}

extension AppEntry {
    /// The name shown in the interface. "All Apps" always follows the interface language.
    var displayName: String { bundleID == globalAppID ? L("All Apps", "כל האפליקציות") : name }
}
