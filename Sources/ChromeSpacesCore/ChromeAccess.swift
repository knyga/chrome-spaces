import AppKit
import ApplicationServices

public enum AX {
    public static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }
    public static func string(_ element: AXUIElement, _ attribute: String) -> String { value(element, attribute) as? String ?? "" }
    public static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    public static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    public static func rect(_ element: AXUIElement) -> CGRect? {
        guard let p = value(element, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = value(element, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero; var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
}

public enum ChromePermission {
    public static func pane(for version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> String {
        if version.majorVersion > 27 || (version.majorVersion == 27 && version.minorVersion >= 3) {
            return "System & App Protection Override"
        }
        return version.majorVersion == 27 ? "Device Control and Data Access" : "Accessibility"
    }
}

public enum SwitchError: LocalizedError {
    case permission, unavailable, ambiguous, failed(Int32), timeout
    public var errorDescription: String? {
        switch self {
        case .permission: return "Allow Chrome Spaces to control Google Chrome in Privacy & Security → \(ChromePermission.pane())."
        case .unavailable: return "Chrome’s Profiles menu is unavailable. Open a regular Chrome window and refresh profiles."
        case .ambiguous: return "This profile cannot be identified uniquely in Chrome’s menu. Give duplicate profiles distinct names in Chrome."
        case .failed(let code): return "Chrome did not accept the profile switch (Accessibility error \(code))."
        case .timeout: return "Chrome did not confirm the selected profile. A profile may be locked or awaiting sign-in."
        }
    }
}

public final class ChromeAccess {
    public static let bundleID = "com.google.Chrome"
    public init() {}
    public var application: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first }
    public var axApplication: AXUIElement? {
        guard let app = application else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        return element
    }
    // Global trust alone does not demonstrate access to this specific app.
    // An absent menu bar can also mean Chrome is still starting up.
    public var menuBarReadable: Bool? {
        guard AXIsProcessTrusted(), let app = axApplication else { return nil }
        return AX.element(app, kAXMenuBarAttribute) != nil
    }
    public var focusedWindow: AXUIElement? {
        guard let app = axApplication else { return nil }
        return AX.element(app, kAXFocusedWindowAttribute)
    }
    public var windows: [AXUIElement] {
        guard let app = axApplication else { return [] }
        return AX.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    }
    public func profileItems(_ profiles: [ChromeProfile]) -> [AXUIElement] {
        guard let app = axApplication, let bar = AX.element(app, kAXMenuBarAttribute) else { return [] }
        let names = Set(profiles.map(\.menuName))
        // Match menu contents, not a localized “Profiles” label. Only inspect top-level menus.
        let candidates = AX.children(bar).compactMap { menu -> [AXUIElement]? in
            guard let submenu = AX.children(menu).first else { return nil }
            let items = AX.children(submenu)
            let leading = Array(items.prefix { !AX.string($0, kAXTitleAttribute).isEmpty })
            guard !leading.isEmpty, leading.allSatisfy({ names.contains(AX.string($0,kAXTitleAttribute)) }) else { return nil }
            return leading
        }
        return candidates.count == 1 ? candidates[0] : []
    }
    public func activeProfile(_ profiles: [ChromeProfile]) -> String? {
        // No active highlight when Chrome has no focused browser window.
        guard focusedWindow != nil else { return nil }
        let checked = profileItems(profiles).filter { !AX.string($0, "AXMenuItemMarkChar").isEmpty }
        guard checked.count == 1 else { return nil }
        return ProfileMatching.uniqueID(for: AX.string(checked[0], kAXTitleAttribute), profiles: profiles)
    }
    public func switchProfile(_ profile: ChromeProfile, profiles: [ChromeProfile]) throws {
        guard AXIsProcessTrusted() else { throw SwitchError.permission }
        guard ProfileMatching.uniqueID(for: profile.menuName, profiles: profiles) == profile.id else { throw SwitchError.ambiguous }
        let items = profileItems(profiles).filter { AX.string($0, kAXTitleAttribute) == profile.menuName }
        guard items.count == 1 else { throw SwitchError.unavailable }
        // Chrome's native action calls SwitchToProfile(path, always_create: false).
        let result = AXUIElementPerformAction(items[0], kAXPressAction as CFString)
        guard result == .success else { throw SwitchError.failed(result.rawValue) }
        application?.activate(options: [])
    }
    public func launch(_ profile: ChromeProfile) throws {
        guard application == nil else { throw SwitchError.unavailable }
        try openDirectory(profile.id)
    }

    // An unreadable AX tree is not evidence that only the chooser is open.
    public func hasBrowserWindow() throws -> Bool {
        guard AXIsProcessTrusted() else { throw SwitchError.permission }
        guard let app = axApplication, let windows = AX.value(app, kAXWindowsAttribute) as? [AXUIElement]
        else { throw SwitchError.unavailable }
        return windows.contains { isBrowserWindow($0) }
    }

    public func openDirectory(_ id: String) throws {
        guard ProfileDiscovery.isSafeComponent(id) else { throw SwitchError.unavailable }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { throw SwitchError.unavailable }
        let process = Process()
        process.executableURL = url.appendingPathComponent("Contents/MacOS/Google Chrome")
        process.arguments = ["--profile-directory=\(id)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}

extension ChromeAccess: WindowManaging {
    public func sameWindow(_ lhs: AXUIElement, _ rhs: AXUIElement) -> Bool { CFEqual(lhs, rhs) }
    public func isStandardWindow(_ window: AXUIElement) -> Bool {
        AX.string(window, kAXSubroleAttribute) == kAXStandardWindowSubrole
    }
    public func isMinimized(_ window: AXUIElement) -> Bool { AX.value(window, kAXMinimizedAttribute) as? Bool == true }
    public func isFullscreen(_ window: AXUIElement) -> Bool { AX.value(window, "AXFullScreen") as? Bool == true }
    public func setMinimized(_ minimized: Bool, window: AXUIElement) -> Bool {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, minimized ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }
}

extension ChromeAccess {
    @discardableResult public func setFrame(_ rect: CGRect, window: AXUIElement) -> Bool {
        guard isBrowserWindow(window), !isFullscreen(window) else { return false }
        var point = rect.origin; var size = rect.size
        guard let position = AXValueCreate(.cgPoint, &point), let dimensions = AXValueCreate(.cgSize, &size) else { return false }
        // Set location first to move to the intended display before applying the size.
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        let resized = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
        return moved == .success && resized == .success
    }
}
