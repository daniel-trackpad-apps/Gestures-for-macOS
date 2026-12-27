import Foundation

/// Special identifier for the "All Apps" entry. Gestures defined in it work in every app.
let globalAppID = "*"

extension AppStore {
    /// Makes sure a global entry is always at the top of the list
    func ensureGlobal() {
        guard app(globalAppID) == nil else { return }
        apps.insert(AppEntry(bundleID: globalAppID, name: L("All Apps", "כל האפליקציות"), path: ""), at: 0)
        save()
    }

    /// The action for a gesture: first the app's own setup, otherwise the global one
    /// (`useGlobal` is false for an app excluded from "All Apps").
    /// An action saved by a newer version, of a type this version does not know, is never performed
    /// (and does not fall back to the global action either).
    func effectiveAction(bundleID: String, gestureID: String, useGlobal: Bool = true) -> GestureAction? {
        let found = action(bundleID: bundleID, gestureID: gestureID)
            ?? (useGlobal ? action(bundleID: globalAppID, gestureID: gestureID) : nil)
        guard let found, found.isRunnable else {
            if let found {
                DebugLog.write("\(gestureID) · action \"\(found.unknownKind ?? found.menuPath.joined(separator: "/"))\" is not supported in this version")
            }
            return nil
        }
        return found
    }

    /// Removes every setup that uses a given gesture (e.g. after deleting a custom gesture)
    func removeMappings(gestureID: String) {
        for i in apps.indices {
            apps[i].mappings.removeAll { $0.gestureID == gestureID }
        }
        save()
    }
}
