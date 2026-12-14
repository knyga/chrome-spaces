import AppKit

public enum LauncherDock {
    /// Only called for an already validated generated launcher absent from two profile snapshots.
    public static func remove(_ url: URL) throws {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        let items = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [[String: Any]] ?? []
        let remaining = items.filter { item in
            guard let tile = item["tile-data"] as? [String: Any], let file = tile["file-data"] as? [String: Any],
                  let path = file["_CFURLString"] as? String, let candidate = URL(string: path) else { return true }
            return candidate.standardizedFileURL.path != url.standardizedFileURL.path
        }
        if remaining.count != items.count {
            CFPreferencesSetAppValue("persistent-apps" as CFString, remaining as CFArray, domain)
            guard CFPreferencesAppSynchronize(domain) else { throw NSError(domain: "ChromeSpaces.Dock", code: 1) }

        }
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    }
    public static func reconcile(directory: URL) throws -> Bool {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        let items = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [[String: Any]] ?? []
        var changed = false
        let result = items.compactMap { original -> [String: Any]? in
            var item = original
            guard var tile = item["tile-data"] as? [String: Any], let file = tile["file-data"] as? [String: Any],
                  let text = file["_CFURLString"] as? String, let url = URL(string: text),
                  url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path else { return item }
            guard FileManager.default.fileExists(atPath: url.path) else { changed = true; return nil }
            if let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
               let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               let id = info["CFBundleIdentifier"] as? String, id.hasPrefix("dev.chromespaces.launcher."),
               let label = info["CFBundleDisplayName"] as? String, tile["file-label"] as? String != label {
                tile["file-label"] = label; item["tile-data"] = tile; changed = true
            }
            return item
        }
        if changed {
            CFPreferencesSetAppValue("persistent-apps" as CFString, result as CFArray, domain)
            guard CFPreferencesAppSynchronize(domain) else { throw NSError(domain: "ChromeSpaces.Dock", code: 1) }
        }
        return changed
    }
    public static func reload() throws {
        let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/bin/killall"); task.arguments = ["Dock"]
        try task.run(); task.waitUntilExit()
    }

}
