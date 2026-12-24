import AppKit

public enum TabOrientation: String {
    case vertical, horizontal, unknown

    public static func classify(group: CGRect, window: CGRect) -> TabOrientation {
        // Short vertical lists can be just one or two rows high below the toolbar.
        if OverlayGeometry.isSidebar(group, window) { return .vertical }
        guard group.intersects(window), abs(group.minY - window.minY) < 40,
              group.width > 40, group.height > 20, group.height < 120 else { return .unknown }
        return .horizontal
    }
}

extension ChromeAccess {
    /// Inspect browser chrome only. Do not infer state from a menu checkmark that may be stale until opened.
    public func tabOrientation() -> TabOrientation {
        guard let window = focusedWindow else { return .unknown }
        return tabOrientation(in: window)
    }

    // Document PiP also reports AXStandardWindow. Only a native tab strip
    // identifies a browser eligible to donate or receive a frame.
    public func isBrowserWindow(_ window: AXUIElement) -> Bool {
        isStandardWindow(window) && tabOrientation(in: window) != .unknown
    }

    // After a display change Chrome can report all child frames relative
    // to the previous screen origin. Use the full-size root as their reference.
    public func chromeBounds(in window: AXUIElement, windowRect: CGRect) -> CGRect {
        for child in AX.children(window) where AX.string(child, kAXRoleAttribute) == kAXGroupRole {
            if let root = AX.rect(child), root.size == windowRect.size { return root }
        }
        return windowRect
    }

    private func tabOrientation(in window: AXUIElement) -> TabOrientation {
        guard let rect = AX.rect(window) else { return .unknown }
        let bounds = chromeBounds(in: window, windowRect: rect)
        var queue: [(AXUIElement, Int)] = [(window, 0)]; var index = 0
        var result = TabOrientation.unknown
        while index < queue.count && index < 150 {
            let (element, depth) = queue[index]; index += 1
            let role = AX.string(element, kAXRoleAttribute)
            // Never descend into page content, toolbar controls or individual tabs.
            guard role == kAXWindowRole || role == kAXGroupRole || role == kAXTabGroupRole else { continue }
            if role == kAXTabGroupRole {
                guard let rect = AX.rect(element) else { continue }
                switch TabOrientation.classify(group: rect, window: bounds) {
                case .vertical: return .vertical
                case .horizontal: result = .horizontal
                case .unknown: break
                }
                continue
            }
            if depth < 9 { queue.append(contentsOf: AX.children(element).map { ($0, depth + 1) }) }
        }
        return result
    }
    /// Uses Chrome's own setting command; never writes Preferences/Local State.
    @discardableResult public func preferVerticalTabs() throws -> Bool {
        switch tabOrientation() {
        case .vertical: return false
        case .unknown: throw SwitchError.unavailable
        case .horizontal: break
        }
        guard let app = axApplication, let bar = AX.element(app, kAXMenuBarAttribute) else { throw SwitchError.unavailable }
        let matches = AX.children(bar).flatMap { AX.children($0).flatMap { AX.children($0) } }
            .filter { AX.string($0, kAXTitleAttribute) == "Show Tabs Vertically" }
        guard matches.count == 1 else { throw SwitchError.unavailable }
        let result = AXUIElementPerformAction(matches[0], kAXPressAction as CFString)
        guard result == .success else { throw SwitchError.failed(result.rawValue) }
        return true
    }
}
