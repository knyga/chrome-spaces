import Foundation

/// The window operations needed for a reversible single-window presentation.
public protocol WindowManaging: AnyObject {
    associatedtype Window
    var windows: [Window] { get }
    func sameWindow(_ lhs: Window, _ rhs: Window) -> Bool
    func isStandardWindow(_ window: Window) -> Bool
    func isBrowserWindow(_ window: Window) -> Bool
    func isMinimized(_ window: Window) -> Bool
    func isFullscreen(_ window: Window) -> Bool
    func setMinimized(_ minimized: Bool, window: Window) -> Bool
}

public final class SingleWindowMode<Backend: WindowManaging> {
    private let backend: Backend
    private var parked: [Backend.Window] = []
    public var parkedCount: Int { parked.count }
    public init(backend: Backend) { self.backend = backend }

    /// Call only after confirming the selected profile has a focused window.
    /// Restore the target before minimizing anything, so failure cannot hide everything.
    @discardableResult public func focusOnly(_ target: Backend.Window) -> Int {
        let windows = backend.windows
        // Chrome may omit minimized windows from AXWindows. Test the retained element,
        // not membership in the currently visible window list.
        parked.removeAll { !backend.isStandardWindow($0) }
        guard windows.contains(where: { backend.sameWindow($0, target) }), backend.isBrowserWindow(target) else { return 0 }
        if backend.isMinimized(target) && !backend.setMinimized(false, window: target) { return 1 }
        parked.removeAll { backend.sameWindow($0, target) }
        var failures = 0
        for window in windows where !backend.sameWindow(window, target) && !backend.isMinimized(window) && backend.isBrowserWindow(window) {
            // macOS does not allow minimization in native fullscreen. Never exit fullscreen on the user's behalf.
            if backend.isFullscreen(window) { failures += 1; continue }
            if backend.setMinimized(true, window: window) {
                if !parked.contains(where: { backend.sameWindow($0, window) }) { parked.append(window) }
            } else { failures += 1 }
        }
        return failures
    }

    /// Restore only windows this mode minimized, leaving manually minimized windows alone.
    @discardableResult public func restore() -> Int {
        parked.removeAll { !backend.isStandardWindow($0) }
        parked.removeAll { window in !backend.isMinimized(window) || backend.setMinimized(false, window: window) }
        return parked.count
    }
}
