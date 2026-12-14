import AppKit
import ChromeSpacesCore

final class WindowTracker {
    let access: ChromeAccess
    var changed: (() -> Void)?
    private var observer: AXObserver?
    private var pid: pid_t?
    private var watched: [AXUIElement] = []
    private var pending: DispatchWorkItem?
    private var tokens: [NSObjectProtocol] = []
    private var fallback: Timer?
    private var sidebar: AXUIElement?
    private var lastWindow: AXUIElement?

    init(access: ChromeAccess) {
        self.access = access
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didWakeNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.connect(); self?.schedule()
            })
        }
        tokens.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.schedule() })
        // Low-frequency recovery for AX permission grants / missed Chrome notifications. No background AX traversal.
        fallback = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.isChromeFront { self.connect(); self.schedule() }
        }
        fallback?.tolerance = 0.5
        connect()
    }
    var isChromeFront: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChromeAccess.bundleID }
    func connect() {
        guard AXIsProcessTrusted(), let app = access.application else { disconnect(); return }
        if pid == app.processIdentifier, observer != nil { return }
        disconnect()
        var result: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<WindowTracker>.fromOpaque(context).takeUnretainedValue().schedule()
        }
        guard AXObserverCreate(app.processIdentifier, callback, &result) == .success, let result else { return }
        observer = result; pid = app.processIdentifier
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(result), .commonModes)
        if let element = access.axApplication {
            for name in [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification, kAXMainWindowChangedNotification] {
                AXObserverAddNotification(result, element, name as CFString, Unmanaged.passUnretained(self).toOpaque())
            }
        }
        refreshWindowObservers()
    }
    func refreshWindowObservers() {
        guard let observer else { return }
        let windows = access.windows
        if windows.count == watched.count && zip(windows, watched).allSatisfy({ CFEqual($0, $1) }) { return }
        for window in watched { for name in Self.windowEvents { AXObserverRemoveNotification(observer, window, name as CFString) } }
        watched = windows
        for window in watched { for name in Self.windowEvents {
            AXObserverAddNotification(observer, window, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        } }
    }
    private static let windowEvents = [kAXMovedNotification, kAXResizedNotification, kAXUIElementDestroyedNotification,
                                      kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification]
    func schedule() {
        guard pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.changed?()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025, execute: work)
    }
    func sidebarRect(window: AXUIElement, windowRect: CGRect) -> CGRect? {
        if let lastWindow, CFEqual(lastWindow, window), let sidebar, let rect = AX.rect(sidebar), isSidebar(rect, windowRect) { return rect }
        sidebar = nil; lastWindow = window
        // Search browser chrome only, never web content or tab children. Hard bound protects large trees.
        var queue: [(AXUIElement, Int)] = [(window, 0)]; var index = 0
        while index < queue.count && index < 100 {
            let (element, depth) = queue[index]; index += 1
            let role = AX.string(element, kAXRoleAttribute)
            if role == "AXWebArea" || role == kAXScrollAreaRole { continue }
            if role == kAXTabGroupRole, let rect = AX.rect(element), isSidebar(rect, windowRect) {
                sidebar = element
                return rect
            }
            if depth < 7 { queue.append(contentsOf: AX.children(element).map { ($0, depth + 1) }) }
        }
        return nil
    }
    private func isSidebar(_ rect: CGRect, _ window: CGRect) -> Bool {
        rect.width >= 40 && rect.width < window.width * 0.65 && rect.height > window.height * 0.5 && abs(rect.minX - window.minX) < 30
    }
    private func disconnect() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil; pid = nil; watched = []; sidebar = nil; lastWindow = nil
    }
    deinit {
        disconnect(); fallback?.invalidate(); pending?.cancel()
        for token in tokens { NSWorkspace.shared.notificationCenter.removeObserver(token); NotificationCenter.default.removeObserver(token) }
    }
}
