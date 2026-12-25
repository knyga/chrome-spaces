import AppKit

extension ChromeAccess {
    public func menuProfiles() -> [ChromeProfile] {
        guard AXIsProcessTrusted(), let app = axApplication, let bar = AX.element(app, kAXMenuBarAttribute),
              let menu = AX.children(bar).first(where: { AX.string($0, kAXTitleAttribute) == "Profiles" }),
              let list = AX.children(menu).first else { return [] }
        return MenuProfiles.parse(AX.children(list).map { AX.string($0, kAXTitleAttribute) })
    }
}

public enum MenuProfiles {
    // The first separator ends the profile list. Never include Edit or Add Profile.
    public static func parse(_ titles: [String]) -> [ChromeProfile] {
        guard let end = titles.firstIndex(of: "") else { return [] }
        let names = titles[..<end]
        return names.enumerated().map { index, title in
            let label: String
            if title.hasSuffix(")"), let split = title.range(of: " (", options: .backwards) {
                label = String(title[split.upperBound...].dropLast())
            } else { label = title }
            let occurrence = names.prefix(index).filter { $0 == title }.count
            return ChromeProfile(id: "/menu/\(occurrence)/\(title)", name: label, menuName: title,
                                 avatarURL: nil, avatarIcon: nil)
        }
    }

    // Artwork lookup only. Dock requests separately validate the launcher manifest and directory ID.
    public static func icons() -> [String: URL] {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Chrome Spaces Profiles")
        let apps = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var icons: [String: URL] = [:]
        var seen = Set<String>()
        for app in apps where app.pathExtension == "app" {
            guard let bundle = Bundle(url: app), bundle.bundleIdentifier?.hasPrefix("dev.chromespaces.launcher.") == true,
                  let name = bundle.infoDictionary?["CFBundleDisplayName"] as? String, name.hasPrefix("Chrome · "),
                  let icon = bundle.infoDictionary?["CFBundleIconFile"] as? String, ProfileDiscovery.isSafeComponent(icon),
                  let url = bundle.url(forResource: icon, withExtension: "icns") else { continue }
            let label = String(name.dropFirst("Chrome · ".count))
            icons[label] = seen.insert(label).inserted ? url : nil
        }
        return icons
    }
}
