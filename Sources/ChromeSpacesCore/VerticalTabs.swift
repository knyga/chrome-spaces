import AppKit

public enum TabOrientation: String { case vertical, horizontal, unknown }

extension ChromeAccess {
    /// Inspect browser chrome only. Do not infer state from a menu checkmark that may be stale until opened.
    public func tabOrientation() -> TabOrientation {
        guard let window = focusedWindow, let bounds = AX.rect(window) else { return .unknown }
        var queue: [(AXUIElement, Int)] = [(window, 0)]; var index = 0
        while index < queue.count && index < 150 {
            let (element, depth) = queue[index]; index += 1
            let role = AX.string(element, kAXRoleAttribute)
            if role == "AXWebArea" || role == kAXScrollAreaRole { continue }
            if role == kAXTabGroupRole, let rect = AX.rect(element), rect.width > 30, rect.height > 20 {
                if rect.height > bounds.height * 0.5 && rect.width < bounds.width * 0.65 { return .vertical }
                if rect.width > 40 && rect.height < 120 && abs(rect.minY - bounds.minY) < 80 { return .horizontal }
            }
            if depth < 9 { queue.append(contentsOf: AX.children(element).map { ($0, depth + 1) }) }
        }
        return .unknown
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
