import AppKit
import CryptoKit
import CoreServices

/// Refreshes existing launcher icons without changing their executables or main-app signature.
public final class LauncherIconSync {
    private let root: URL
    private let launchers: URL
    private let stateURL: URL
    private var applied: [String: String]
    private var lastSourceStamp: String?
    private var missingSince: [String: Date] = [:]
    private let removeLauncher: (URL) throws -> Void
    private let applyIcon: (ChromeProfile, URL) throws -> Void
    private let now: () -> Date
    public private(set) var removedProfiles: [String] = []
    public private(set) var refreshCount = 0

    public init(root: URL = ProfileDiscovery.defaultRoot, launchers: URL, stateURL: URL,
                removeLauncher: @escaping (URL) throws -> Void,
                applyIcon: @escaping (ChromeProfile, URL) throws -> Void = LauncherIconSync.setIcon,
                now: @escaping () -> Date = Date.init) {
        self.removeLauncher = removeLauncher; self.applyIcon = applyIcon; self.now = now
        self.root = root; self.launchers = launchers; self.stateURL = stateURL
        self.applied = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: stateURL))) ?? [:]
    }

    /// A cheap stat-only pass on unchanged files; image decoding/rendering happens only for changed content.
    @discardableResult public func refresh(force: Bool = false) throws -> [String] {
        let manifest = launchers.appendingPathComponent("launchers.json")
        guard FileManager.default.fileExists(atPath: manifest.path) else { return [] }
        let state = root.appendingPathComponent("Local State")
        // Remember selected source paths so replacement at the same pathname is detected.
        let sourcePaths = [state.path, manifest.path, root.appendingPathComponent("Avatars").path] + watchedAvatars + watchedParents
        let stamp = sourcePaths.map(fileStamp).joined(separator: "|")
        removedProfiles = []
        if !force && stamp == lastSourceStamp && missingSince.isEmpty { return [] }
        let stateData = try Data(contentsOf: state)
        let profiles = try ProfileDiscovery.parse(stateData, root: root)
        let json = try JSONSerialization.jsonObject(with: stateData) as! [String: Any]
        let profileData = json["profile"] as! [String: Any]
        let knownIDs = Set((profileData["info_cache"] as! [String: Any]).keys)
        watchedAvatars = profiles.compactMap { $0.avatarURL?.path }
        watchedParents = profiles.map { root.appendingPathComponent($0.id).path }
        let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: manifest))
        let observedStamp = ([state.path, manifest.path, root.appendingPathComponent("Avatars").path] + watchedAvatars + watchedParents).map(fileStamp).joined(separator: "|")
        var updated: [String] = []
        var removedPaths = Set<String>()
        for path in paths {
            let bundleURL = URL(fileURLWithPath: path).standardizedFileURL
            // Only manage direct children in our launcher directory, not arbitrary manifest destinations.
            guard bundleURL.deletingLastPathComponent() == launchers.standardizedFileURL,
                  bundleURL.resolvingSymlinksInPath().deletingLastPathComponent() == launchers.resolvingSymlinksInPath(),
                  bundleURL.pathExtension == "app",
                  let data = try? Data(contentsOf: bundleURL.appendingPathComponent("Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let identifier = info["CFBundleIdentifier"] as? String, identifier.hasPrefix("dev.chromespaces.launcher."),
                  let id = info["ChromeSpacesProfileID"] as? String else { continue }
            if !knownIDs.contains(id) {
                if let since = missingSince[path], now().timeIntervalSince(since) >= 3 {
                    try removeLauncher(bundleURL)
                    removedPaths.insert(path); removedProfiles.append(id)
                    missingSince.removeValue(forKey: path); applied.removeValue(forKey: path)
                } else if missingSince[path] == nil { missingSince[path] = now() }
                continue
            }
            missingSince.removeValue(forKey: path)
            guard let profile = profiles.first(where: { $0.id == id }) else { continue }
            let imageData = try profile.avatarURL.map { try Data(contentsOf: $0) } ?? Data()
            if profile.avatarURL != nil && NSImage(data: imageData) == nil {
                // A partially written image must not replace a valid Dock avatar with a placeholder.
                throw NSError(domain: "ChromeSpaces.IconSync", code: 1, userInfo: [NSLocalizedDescriptionKey: "Avatar is not ready for \(id)"])
            }
            let metadata = try JSONEncoder().encode([profile.id, profile.name, profile.avatarIcon ?? "", "renderer-v2-signed"])
            let fingerprint = SHA256.hash(data: metadata + imageData).map { String(format: "%02x", $0) }.joined()
            guard applied[path] != fingerprint else { continue }
            try applyIcon(profile, bundleURL)
            applied[path] = fingerprint
            updated.append(id)
        }
        if !removedPaths.isEmpty {
            try JSONEncoder().encode(paths.filter { !removedPaths.contains($0) }).write(to: manifest, options: .atomic)
        }
        if !updated.isEmpty || !removedPaths.isEmpty {
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(applied).write(to: stateURL, options: .atomic)
        }
        lastSourceStamp = observedStamp
        refreshCount += 1
        return updated
    }
    public static func setIcon(profile: ChromeProfile, bundleURL: URL) throws {
        func run(_ path: String, _ args: [String], required: Bool = true) throws {
            let task = Process(); task.executableURL = URL(fileURLWithPath: path); task.arguments = args
            task.standardOutput = FileHandle.nullDevice; task.standardError = FileHandle.nullDevice
            try task.run(); task.waitUntilExit()
            if required && task.terminationStatus != 0 { throw NSError(domain: "ChromeSpaces.IconSync", code: Int(task.terminationStatus)) }
        }
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        for size in [16, 32, 128, 256, 512] {
            try ProfileIcon.png(profile: profile, pixels: size).write(to: temp.appendingPathComponent("icon_\(size)x\(size).png"))
            try ProfileIcon.png(profile: profile, pixels: size * 2).write(to: temp.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
        }
        let contents = bundleURL.appendingPathComponent("Contents")
        let resources = contents.appendingPathComponent("Resources")
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        let iconName = "ProfileSync-" + UUID().uuidString
        let newIcon = resources.appendingPathComponent(iconName + ".icns")
        try run("/usr/bin/iconutil", ["-c", "icns", temp.path, "-o", newIcon.path])
        // Remove only the custom icon metadata created by the previous sync implementation.
        NSWorkspace.shared.setIcon(nil, forFile: bundleURL.path, options: [])
        let finderIcon = bundleURL.appendingPathComponent("Icon\r")
        if fm.fileExists(atPath: finderIcon.path) { try fm.removeItem(at: finderIcon) }
        try run("/usr/bin/xattr", ["-d", "com.apple.FinderInfo", bundleURL.path], required: false)
        let plistURL = contents.appendingPathComponent("Info.plist")
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plistURL), format: nil) as! [String: Any]
        let oldIcon = info["CFBundleIconFile"] as? String
        info["CFBundleIconFile"] = iconName
        info["CFBundleDisplayName"] = "Chrome · \(profile.name)"
        info["CFBundleName"] = "Chrome · \(profile.name)"
        info["CFBundleVersion"] = String((Int(info["CFBundleVersion"] as? String ?? "1") ?? 1) + 1)
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plistURL, options: .atomic)
        if let oldIcon, oldIcon.hasPrefix("ProfileSync-"), ProfileDiscovery.isSafeComponent(oldIcon) {
            try? fm.removeItem(at: resources.appendingPathComponent(oldIcon + ".icns"))
        }
        try run("/usr/bin/codesign", ["--force", "--sign", "-", bundleURL.path])
        try run("/usr/bin/codesign", ["--verify", "--strict", bundleURL.path])
        LSRegisterURL(bundleURL as CFURL, true)
    }
    private var watchedAvatars: [String] = []
    private var watchedParents: [String] = []
    private func fileStamp(_ path: String) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return path + ":missing" }
        return "\(path):\((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0):\(attrs[.size] ?? ""):\(attrs[.systemFileNumber] ?? "")"
    }
}
