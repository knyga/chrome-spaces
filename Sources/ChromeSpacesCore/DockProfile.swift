import Foundation

/// A directory ID comes from Local State, or from a generated shortcut when
/// Chrome's profile files are inaccessible. Never launch an arbitrary URL value.
public struct DockProfile {
    public let id: String
    private let known: ChromeProfile?
    private let label: String?

    public init(id: String, profiles: [ChromeProfile], usingMenu: Bool,
                launchers: [(id: String, label: String)]) throws {
        guard ProfileDiscovery.isSafeComponent(id) else { throw SwitchError.unavailable }
        self.id = id
        if !usingMenu {
            guard let profile = profiles.first(where: { $0.id == id }) else { throw SwitchError.unavailable }
            known = profile
            label = nil
            return
        }
        let matches = launchers.filter { $0.id == id }
        guard matches.count == 1, let launcher = matches.first else { throw SwitchError.unavailable }
        known = nil
        label = launchers.filter { $0.label == launcher.label }.count == 1 ? launcher.label : nil
    }

    public enum Action: Equatable {
        case launch(String)
        case select(ChromeProfile)
    }

    public func action(running: Bool, hasBrowser: Bool, menu: [ChromeProfile]) throws -> Action {
        // A chooser has no tab strip. An explicit directory works even before
        // the Profiles menu exists. Never repeat this on a switch timeout.
        guard running && hasBrowser else { return .launch(id) }
        return .select(try target(in: menu))
    }

    public func target(in menu: [ChromeProfile]) throws -> ChromeProfile {
        if let known { return known }
        guard let label else { throw SwitchError.ambiguous }
        let matches = menu.filter { $0.name == label || $0.menuName == label }
        guard !matches.isEmpty else { throw SwitchError.unavailable }
        guard matches.count == 1 else { throw SwitchError.ambiguous }
        return matches[0]
    }

    public static func installed(in directory: URL, host: URL) -> [(id: String, label: String)] {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        guard let data = try? Data(contentsOf: root.appendingPathComponent("launchers.json")),
              let paths = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return paths.compactMap { path in
            let app = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
            guard app.pathExtension == "app", app.deletingLastPathComponent().path == root.path,
                  let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let id = info["ChromeSpacesProfileID"] as? String, ProfileDiscovery.isSafeComponent(id),
                  info["ChromeSpacesAppPath"] as? String == host.path,
                  info["CFBundleIdentifier"] as? String == "dev.chromespaces.launcher." + id.replacingOccurrences(of: " ", with: "-").lowercased(),
                  let title = info["CFBundleDisplayName"] as? String, title.hasPrefix("Chrome · ") else { return nil }
            let label = String(title.dropFirst("Chrome · ".count))
            return label.isEmpty ? nil : (id, label)
        }
    }
}
