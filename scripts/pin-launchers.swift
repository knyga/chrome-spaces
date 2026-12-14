import Foundation
import CoreFoundation

let args = CommandLine.arguments
guard args.count == 3 else { fatalError("Usage: swift scripts/pin-launchers.swift <launchers.json> <backup.plist>") }
let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let domain = "com.apple.dock" as CFString
let before = CFPreferencesCopyMultiple(nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
let backup = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
if !FileManager.default.fileExists(atPath: backup.path) {
    try PropertyListSerialization.data(fromPropertyList: before, format: .xml, options: 0).write(to: backup)
}
let urls = paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
var tiles = before["persistent-apps"] as? [[String: Any]] ?? []
tiles.removeAll { tile in
    guard let data = tile["tile-data"] as? [String: Any], let file = data["file-data"] as? [String: Any],
          let text = file["_CFURLString"] as? String, let url = URL(string: text) else { return false }
    return urls.contains(url.standardizedFileURL)
}
for url in urls {
    let label = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? url.deletingPathExtension().lastPathComponent
    tiles.append(["GUID": UInt32.random(in: 1...UInt32.max), "tile-type": "file-tile", "tile-data": [
        "file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15],
        "file-label": label, "file-type": 41
    ]])
}
CFPreferencesSetValue("persistent-apps" as CFString, tiles as CFArray, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
CFPreferencesSetValue("minimize-to-application" as CFString, kCFBooleanTrue, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { fatalError("Could not save Dock settings") }
print("Pinned \(urls.count) profile launchers; minimize-to-application enabled. Existing Dock items preserved.")
