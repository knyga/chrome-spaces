import Foundation

public struct ChromeProfile: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let menuName: String
    public let avatarURL: URL?
    public let avatarIcon: String?
}

public enum DiscoveryError: LocalizedError {
    case invalidState
    public var errorDescription: String? { "Chrome’s profile metadata could not be read. Open Chrome and try Refresh Profiles." }
}

public struct ProfileDiscovery {
    public static let defaultRoot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
    // Chromium's locally cached high-resolution avatar filenames; no downloads.
    private static let avatarFiles: [Int: String] = [
        27: "avatar_origami_cat.png",
        28: "avatar_origami_corgi.png",
        29: "avatar_origami_dragon.png",
        30: "avatar_origami_elephant.png",
        31: "avatar_origami_fox.png",
        32: "avatar_origami_monkey.png",
        33: "avatar_origami_panda.png",
        34: "avatar_origami_penguin.png",
        35: "avatar_origami_pinkbutterfly.png",
        36: "avatar_origami_rabbit.png",
        37: "avatar_origami_unicorn.png",
        38: "avatar_illustration_basketball.png",
        39: "avatar_illustration_bike.png",
        40: "avatar_illustration_bird.png",
        41: "avatar_illustration_cheese.png",
        42: "avatar_illustration_football.png",
        43: "avatar_illustration_ramen.png",
        44: "avatar_illustration_sunglasses.png",
        45: "avatar_illustration_sushi.png",
        46: "avatar_illustration_tamagotchi.png",
        47: "avatar_illustration_vinyl.png",
        48: "avatar_abstract_avocado.png",
        49: "avatar_abstract_cappuccino.png",
        50: "avatar_abstract_icecream.png",
        51: "avatar_abstract_icewater.png",
        52: "avatar_abstract_melon.png",
        53: "avatar_abstract_onigiri.png",
        54: "avatar_abstract_pizza.png",
        55: "avatar_abstract_sandwich.png",
    ]
    public let root: URL
    public init(root: URL = Self.defaultRoot) { self.root = root }
    public func discover() throws -> [ChromeProfile] {
        try Self.parse(Data(contentsOf: root.appendingPathComponent("Local State")), root: root)
    }
    public static func parse(_ data: Data, root: URL) throws -> [ChromeProfile] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = json["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: [String: Any]] else { throw DiscoveryError.invalidState }
        func string(_ v: [String: Any], _ key: String) -> String { v[key] as? String ?? "" }
        func local(_ v: [String: Any]) -> String {
            let label = string(v, "enterprise_label")
            return label.isEmpty ? string(v, "name") : label
        }
        func gaia(_ v: [String: Any]) -> String {
            let given = string(v, "gaia_given_name")
            return given.isEmpty ? string(v, "gaia_name") : given
        }
        return cache.compactMap { id, v in
            guard isSafeComponent(id), v["is_omitted"] as? Bool != true else { return nil }
            let name = local(v).isEmpty ? id : local(v)
            let given = gaia(v)
            let sameName = given.caseInsensitiveCompare(name) == .orderedSame
            let disambiguateDefault = cache.contains { otherID, other in
                otherID != id && gaia(other) == given &&
                (gaia(other).caseInsensitiveCompare(local(other)) == .orderedSame || other["is_using_default_name"] as? Bool == true)
            }
            let showLocal = !sameName && (v["is_using_default_name"] as? Bool != true || !string(v,"enterprise_label").isEmpty || disambiguateDefault)
            let menuName = given.isEmpty ? name : (showLocal ? "\(given) (\(name))" : given)
            let picture = string(v, "gaia_picture_file_name")
            let usePicture = v["use_gaia_picture"] as? Bool == true || v["is_using_default_avatar"] as? Bool == true
            var avatar: URL?
            if usePicture && isSafeComponent(picture) {
                let candidate = root.appendingPathComponent(id).appendingPathComponent(picture)
                if FileManager.default.fileExists(atPath: candidate.path) { avatar = candidate }
            }
            let icon = string(v, "avatar_icon")
            let prefix = "chrome://theme/IDR_PROFILE_AVATAR_"
            if avatar == nil, icon.hasPrefix(prefix), let index = Int(icon.dropFirst(prefix.count)), let filename = avatarFiles[index] {
                let candidate = root.appendingPathComponent("Avatars").appendingPathComponent(filename)
                if FileManager.default.fileExists(atPath: candidate.path) { avatar = candidate }
            }
            return ChromeProfile(id: id, name: name, menuName: menuName, avatarURL: avatar, avatarIcon: icon)
        }.sorted { $0.menuName.localizedStandardCompare($1.menuName) == .orderedAscending }
    }
    public static func isSafeComponent(_ value: String) -> Bool {
        !value.isEmpty && value != "." && value != ".." && !value.contains("/") && !value.contains("\0")
    }
}

public enum ProfileMatching {
    // Never choose arbitrarily when Chrome exposes indistinguishable labels.
    public static func uniqueID(for title: String, profiles: [ChromeProfile]) -> String? {
        let matches = profiles.filter { $0.menuName == title }
        return matches.count == 1 ? matches.first?.id : nil
    }
}

public enum OverlayGeometry {
    public static func isSidebar(_ rect: CGRect, _ window: CGRect) -> Bool {
        guard rect.width >= 40, rect.width < window.width * 0.65,
              abs(rect.minX - window.minX) < 30, rect.intersects(window) else { return false }
        // Short vertical lists start below the toolbar. Horizontal tabs sit at the top.
        return rect.height > window.height * 0.5 ||
            (rect.height > 0 && rect.minY >= window.minY + 40)
    }

    /// Use the right end of the New Tab row when the normal bottom anchor is occupied.
    /// AX coordinates increase downwards. The animated rail can be wider than the
    /// settled width used for laying out whole profile buttons.
    public static func frame(axWindow: CGRect, sidebar: CGRect, primaryScreenHeight: CGFloat,
                             profileCount: Int, bottomInset: CGFloat, footer: CGRect? = nil,
                             rowSidebarWidth: CGFloat? = nil) -> CGRect {
        let width = rowSidebarWidth ?? sidebar.width
        let window = cocoaRect(axRect: axWindow, primaryScreenHeight: primaryScreenHeight)
        var row = frame(window: window, sidebarWidth: width, profileCount: profileCount, bottomInset: bottomInset)
        row.origin.x += sidebar.minX - axWindow.minX
        // Allow for an 8pt gap and 32pt button even when AX omits the footer.
        let occupiedBottom = max(sidebar.maxY + 40, footer?.maxY ?? sidebar.maxY)
        guard primaryScreenHeight - row.maxY < occupiedBottom + 4 else { return row }
        // Leave the central + and its click target clear, even on a 56pt rail.
        let size = min(32, max(12, floor(sidebar.width / 2) - 10))
        let rightInset: CGFloat = sidebar.width >= 100 ? 12 : 1
        let center = min(footer?.midY ?? sidebar.maxY + 24, axWindow.maxY - size / 2 - 4)
        return CGRect(x: sidebar.maxX - rightInset - size,
                      y: primaryScreenHeight - center - size / 2, width: size, height: size)
    }

    public static func flyout(anchor: CGRect, window: CGRect, profileCount: Int) -> CGRect {
        let available = floor((window.maxX - anchor.minX - 4) / 2) * 2
        let width = min(available, min(408, max(84, CGFloat(profileCount) * 36 + 8)))
        let layout = ProfileRowLayout(width: width, count: profileCount)
        // A tiny avatar shares the + row. Keep its left edge clear of the native button.
        let x = anchor.width < 32 ? anchor.minX : anchor.midX - layout.firstCenter
        return CGRect(x: x, y: max(window.minY, anchor.midY - 24), width: width, height: 48)
    }

    public static func cocoaRect(axRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: axRect.minX, y: primaryScreenHeight - axRect.maxY, width: axRect.width, height: axRect.height)
    }
    public static func frame(window: CGRect, sidebarWidth: CGFloat, profileCount: Int, bottomInset: CGFloat) -> CGRect {
        let available = max(44, min(sidebarWidth, window.width) - 16)
        let proposed = min(available, CGFloat(profileCount) * 40 + 12)
        // Chrome's collapsed rail is 56pt wide. Keep the first avatar on its
        // centerline through intermediate widths, even when cell spacing changes.
        let width: CGFloat = proposed < 84 ? 44 : floor(proposed / 2) * 2
        let layout = ProfileRowLayout(width: width, count: profileCount)
        return CGRect(x: window.minX + 28 - layout.firstCenter, y: window.minY + bottomInset,
                      width: width, height: 48)
    }
}
