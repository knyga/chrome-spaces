import AppKit
import SwiftUI
import Carbon
import ChromeSpacesCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let access = ChromeAccess()
    private let model = SpacesModel()
    private let placement = WindowPlacement<AXUIElement>(sameWindow: { CFEqual($0, $1) })
    private lazy var singleWindow = SingleWindowMode(backend: access)
    private var panel: OverlayPanel!
    private var tracker: WindowTracker!
    private var rail = SidebarWidth()
    private var trackedWindow: CGRect?
    private var lastPointer = CGPoint.zero
    private var nextVisibilityCheck: TimeInterval = 0
    private var sampleUntil: TimeInterval = 0
    private var railTimer: Timer?
    private let hotKeys = HotKeys()
    private var statusItem: NSStatusItem!
    private var shortcutMap: [String: Shortcut] = [:]
    private var watcher: DispatchSourceFileSystemObject?
    private var reloadWork: DispatchWorkItem?
    private var switchWork: DispatchWorkItem?
    private var message: String?
    private var usingMenu = false
    private var pendingDockID: String?
    private var dockRetry: DispatchWorkItem?
    private var trusted = AXIsProcessTrusted()
    private func statusMessage(trusted: Bool, menuBarReadable: Bool?) -> String? {
        if !trusted { return SwitchError.permission.localizedDescription }
        if menuBarReadable == false {
            return "Chrome’s menu bar is unavailable. Check Google Chrome access in \(ChromePermission.pane())."
        }
        if let message { return message }
        guard usingMenu else { return nil }
        return model.profiles.isEmpty
            ? "Open a Chrome window with an English Profiles menu to show the switcher."
            : "Using Chrome’s Profiles menu and installed Dock shortcuts."
    }
    private var recorder: Any?
    private var recordingAlert: NSAlert?
    private var diagnosticToken: NSObjectProtocol?
    private var profileThemes: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "profileThemes") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "profileThemes") }
    }
    private var currentTheme: OverlayTheme {
        guard let id = model.active, let raw = profileThemes[id] else { return .system }
        return OverlayTheme(rawValue: raw) ?? .system
    }
    private var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "overlayEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "overlayEnabled") }
    }
    // Chrome's menu command can toggle the layout. Never repeat it on timer ticks.
    private var verticalAttemptWindow: AXUIElement?
    private var preferVerticalTabs: Bool {
        get { UserDefaults.standard.object(forKey: "preferVerticalTabs") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "preferVerticalTabs") }
    }
    private var singleWindowEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "singleWindowMode") }
        set { UserDefaults.standard.set(newValue, forKey: "singleWindowMode") }
    }
    private var bottomInset: Double {
        get { UserDefaults.standard.object(forKey: "bottomInset") as? Double ?? 10 }
        set { UserDefaults.standard.set(newValue, forKey: "bottomInset") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "dev.chromespaces.app").filter({ $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }).count > 0 {
            NSApp.terminate(nil); return
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.showAccessibilityStatus(trusted: trusted)
        let menu = NSMenu(); menu.delegate = self; statusItem.menu = menu
        panel = OverlayPanel(model: model)
        model.select = { [weak self] in self?.select($0) }
        if let data = UserDefaults.standard.data(forKey: "shortcuts"), let saved = try? JSONDecoder().decode([String: Shortcut].self, from: data) { shortcutMap = saved }
        refreshProfiles()
        hotKeys.onPress = { [weak self] id in
            guard let self, let profile = self.model.profiles.first(where: { $0.id == id }) else { return }
            self.select(profile)
        }
        registerShortcuts()
        tracker = WindowTracker(access: access)
        tracker.changed = { [weak self] in self?.updateOverlay() }
        railTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            self?.trackFold()
        }
        watchProfiles()
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self else { return }
            // Grants can change while Chrome is already open, without an AX event.
            let current = AXIsProcessTrusted()
            if current != self.trusted {
                self.trusted = current
                self.statusItem.showAccessibilityStatus(trusted: current)
                self.tracker.connect()
                if current { self.refreshProfiles() }
                else { self.updateOverlay() }
                return
            }
            guard current, self.usingMenu, !self.model.busy else { return }
            self.refreshMenuProfiles()
        }
        diagnosticToken = DistributedNotificationCenter.default().addObserver(forName: .init("dev.chromespaces.status.request"), object: nil, queue: .main) { [weak self] note in
            guard let self, let nonce = note.userInfo?["nonce"] as? String else { return }
            let trusted = AXIsProcessTrusted()
            let readable = self.access.menuBarReadable
            DistributedNotificationCenter.default().postNotificationName(.init("dev.chromespaces.status.response"), object: nonce, userInfo: [
                "trusted": trusted, "overlayVisible": self.panel.isVisible,
                "chromeMenuBar": readable.map { $0 ? "readable" : "unavailable" } ?? "unchecked",
                "overlayAppearance": self.panel.effectiveAppearance.name.rawValue,
                "frame": NSStringFromRect(self.panel.frame), "activeProfile": self.model.active ?? "unknown",
                "profileCount": self.model.profiles.count, "chromeForeground": self.tracker.isChromeFront,
                "message": self.statusMessage(trusted: trusted, menuBarReadable: readable) ?? "", "shortcutCount": self.shortcutMap.count,
                "preserveWindowFrame": true, "focusedWindowFrame": self.access.focusedWindow.flatMap { AX.rect($0) }.map { NSStringFromRect($0) } ?? "",
                "preferVerticalTabs": self.preferVerticalTabs, "singleWindowMode": self.singleWindowEnabled, "parkedWindowCount": self.singleWindow.parkedCount,
                "visibleChromeWindows": self.access.windows.filter { !self.access.isMinimized($0) && self.access.isBrowserWindow($0) }.count
            ], deliverImmediately: true)
        }
        updateOverlay()
        if let id = pendingDockID {
            pendingDockID = nil
            openDockProfile(id)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let id = urls.compactMap({ ProfileLink.profileID(from: $0) }).last else { return }
        // Launch Services can deliver the shortcut before didFinishLaunching.
        guard tracker != nil else { pendingDockID = id; return }
        openDockProfile(id)
    }

    private func openDockProfile(_ id: String) {
        dockRetry?.cancel()
        guard !model.busy else { pendingDockID = id; return }
        do {
            let launchers = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications/Chrome Spaces Profiles")
            let request = try DockProfile(id: id, profiles: model.profiles, usingMenu: usingMenu,
                launchers: usingMenu ? DockProfile.installed(in: launchers, host: Bundle.main.bundleURL) : [])
            routeDockProfile(request, retries: 6)
        } catch { report(error.localizedDescription) }
    }

    private func routeDockProfile(_ request: DockProfile, retries: Int) {
        guard !model.busy else { pendingDockID = request.id; return }
        do {
            let running = access.application != nil
            let hasBrowser = running ? try access.hasBrowserWindow() : false
            if usingMenu && hasBrowser { refreshMenuProfiles() }
            switch try request.action(running: running, hasBrowser: hasBrowser, menu: model.profiles) {
            case .launch(let directory):
                try access.openDirectory(directory)
                model.busy = true
                message = nil
                confirmSwitch(nil, started: Date())
            case .select(let profile):
                try performSelection(profile, fromDock: true)
            }
        } catch SwitchError.unavailable where retries > 0 {
            // Chrome may expose a window before its menu. Only lookup failures
            // are retryable. AXPress failures and timeouts never come here.
            let retry = DispatchWorkItem { [weak self] in
                self?.routeDockProfile(request, retries: retries - 1)
            }
            dockRetry = retry
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: retry)
        } catch { report(error.localizedDescription) }
    }

    private func refreshMenuProfiles() {
        let profiles = access.menuProfiles()
        if profiles != model.profiles { applyProfiles(profiles) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        watcher?.cancel(); reloadWork?.cancel(); switchWork?.cancel(); dockRetry?.cancel()
        singleWindow.restore()
        if let diagnosticToken { DistributedNotificationCenter.default().removeObserver(diagnosticToken) }
        if let recorder { NSEvent.removeMonitor(recorder) }
    }
    @objc private func refreshProfiles() {
        do {
            let profiles = try ProfileDiscovery().discover()
            usingMenu = false
            message = nil
            applyProfiles(profiles)
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            usingMenu = true
            message = nil
            applyProfiles(access.menuProfiles())
        } catch { message = error.localizedDescription }
    }
    private func applyProfiles(_ profiles: [ChromeProfile]) {
        let icons = usingMenu ? MenuProfiles.icons() : [:]
        model.images = Dictionary(uniqueKeysWithValues: profiles.compactMap { p in
            guard let url = p.avatarURL ?? icons[p.name], let image = NSImage(contentsOf: url) else { return nil }
            image.size = NSSize(width: 128, height: 128)
            return (p.id, usingMenu ? ProfileIcon.sidebarAvatar(from: image) : image)
        })
        model.profiles = profiles
        if tracker != nil { registerShortcuts(); updateOverlay() }
    }
    private func watchProfiles() {
        let descriptor = open(ProfileDiscovery.defaultRoot.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.reloadWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.refreshProfiles() }
            self.reloadWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }
        source.setCancelHandler { close(descriptor) }
        source.resume(); watcher = source
    }
    private func updateOverlay() {
        guard enabled, AXIsProcessTrusted(), !model.profiles.isEmpty else {
            trackedWindow = nil
            panel.orderOut(nil)
            return
        }
        let foreground = tracker.isChromeFront
        tracker.refreshWindowObservers()
        let focused = access.focusedWindow
        // Never float another profile's overlay over an unrecognized focused window.
        guard let window = focused, access.isBrowserWindow(window), AX.value(window, kAXMinimizedAttribute) as? Bool != true,
              let rect = AX.rect(window), rect.width > 100, rect.height > 100 else {
            trackedWindow = nil; model.active = nil; panel.orderOut(nil); return
        }
        let active = access.activeProfile(model.profiles)
        let manageWindow = foreground
        if manageWindow && !model.busy && active != nil {
            if let destination = placement.destination(for: window, currentFrame: rect, fullscreen: access.isFullscreen(window)) {
                if !access.setFrame(destination, window: window) { message = "Chrome could not preserve the window position." }
                if destination != rect {
                    trackedWindow = nil
                    panel.orderOut(nil)
                    tracker.schedule()
                    return
                }
            }
        }
        if model.active != active {
            model.active = active
            if active != nil { panel.applyTheme(currentTheme) }
        }
        let sidebar = tracker.sidebarRect(window: window, windowRect: rect)
        if manageWindow && preferVerticalTabs && !model.busy && active != nil {
            if let previous = verticalAttemptWindow, !CFEqual(previous, window) {
                verticalAttemptWindow = nil
            }
            if sidebar == nil, verticalAttemptWindow == nil, access.tabOrientation() == .horizontal {
                verticalAttemptWindow = window
                do { try access.preferVerticalTabs(); tracker.schedule() }
                catch { message = "Could not enable vertical tabs. Choose View → Show Tabs Vertically in Chrome." }
            }
        }
        if manageWindow && singleWindowEnabled && !model.busy && active != nil {
            let failures = singleWindow.focusOnly(window)
            if failures > 0 { message = "Some Chrome windows could not be minimized (for example, fullscreen windows)." }
        }
        guard let sidebar,
              let primary = NSScreen.screens.first else { trackedWindow = nil; panel.orderOut(nil); return }
        if trackedWindow != rect { rail = SidebarWidth(); model.resetFlyout() }
        trackedWindow = rect
        nextVisibilityCheck = 0
        sampleUntil = ProcessInfo.processInfo.systemUptime + 0.8
        positionOverlay(rect, sidebar, primary)
    }

    // Hover expansion does not generate a window resize. Sample only the cached
    // tab group during pointer transitions, without rescanning profiles or windows.
    private func trackFold() {
        guard let rect = trackedWindow, let primary = NSScreen.screens.first else { return }
        let pointer = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        if pointer != lastPointer {
            let bounds = OverlayGeometry.cocoaRect(axRect: rect, primaryScreenHeight: primary.frame.height)
            let edge = CGRect(x: bounds.minX, y: bounds.minY, width: rect.width * 0.65, height: bounds.height)
            if model.flyout || edge.contains(pointer) || edge.contains(lastPointer) { sampleUntil = now + 0.8 }
            lastPointer = pointer
        }
        let checkExposure = now >= nextVisibilityCheck && !tracker.isChromeFront
        guard (now < sampleUntil || checkExposure), let sidebar = tracker.cachedSidebarRect,
              OverlayGeometry.isSidebar(sidebar, rect) else { return }
        positionOverlay(rect, sidebar, primary)
    }

    private func positionOverlay(_ rect: CGRect, _ sidebar: CGRect, _ primary: NSScreen) {
        // The floating panel receives mouse entry instead of Chrome. Chrome then
        // folds its rail, so retain the hit targets until the pointer leaves.
        let pointer = NSEvent.mouseLocation
        let hovering = panel.isVisible && panel.frame.contains(pointer)
        let holdRow = hovering && !model.flyout && model.rowWidth >= 84 && rail.width >= 100
        let width = holdRow ? rail.width : rail.observe(sidebar.width)
        let anchor = OverlayGeometry.frame(axWindow: rect, sidebar: sidebar, primaryScreenHeight: primary.frame.height,
                                           profileCount: model.profiles.count, bottomInset: bottomInset,
                                           footer: tracker.cachedFooterRect, rowSidebarWidth: width)
        // Keep the flyout stationary if Chrome folds behind it during mouse entry.
        let holdFlyout = model.flyout && hovering
        let expand = holdFlyout || (anchor.width < 84 && anchor.contains(pointer) && panel.isVisible)
        let window = OverlayGeometry.cocoaRect(axRect: rect, primaryScreenHeight: primary.frame.height)
        let wasOpen = model.flyout
        if !panel.isVisible || (!hovering && anchor.width >= 84) {
            model.resetFlyout()
        } else {
            model.animateFlyout(open: expand, originWidth: anchor.width,
                                 reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) { [weak self] in
                self?.trackFold()
            }
        }
        var frame = anchor
        if model.flyout {
            frame = wasOpen ? panel.frame : OverlayGeometry.flyout(anchor: anchor, window: window,
                                                                    profileCount: model.profiles.count)
        }
        guard frame.width >= 12, NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) else {
            panel.orderOut(nil)
            return
        }
        let needsBackdrop = model.flyout || frame.maxX > sidebar.maxX
        if model.needsBackdrop != needsBackdrop { model.needsBackdrop = needsBackdrop }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextVisibilityCheck || panel.frame != frame {
            nextVisibilityCheck = now + 0.25
            if !tracker.isChromeFront && !isExposed(frame, window: rect, primary: primary) {
                if panel.isVisible { panel.orderOut(nil) }
                return
            }
        } else if !panel.isVisible { return }
        panel.ignoresMouseEvents = frame.width < 84 && frame.height == 48
        if model.rowWidth != frame.width { model.rowWidth = frame.width }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
    // WindowServer returns front-to-back bounds. Never draw over a covering app.
    private func isExposed(_ frame: CGRect, window: CGRect, primary: NSScreen) -> Bool {
        let target = OverlayGeometry.cocoaRect(axRect: frame, primaryScreenHeight: primary.frame.height)
        guard let pid = access.application?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        for info in windows {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t,
                  owner != ProcessInfo.processInfo.processIdentifier,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let area = CGRect(dictionaryRepresentation: bounds), area.intersects(target),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            return owner == pid && area.insetBy(dx: -2, dy: -2).contains(window)
        }
        return false
    }

    private func select(_ profile: ChromeProfile) {
        guard !model.busy else { return }
        do { try performSelection(profile, fromDock: false) }
        catch { report(error.localizedDescription) }
    }
    private func performSelection(_ profile: ChromeProfile, fromDock: Bool) throws {
        if let window = access.focusedWindow, access.isBrowserWindow(window), let rect = AX.rect(window) {
            placement.record(window, frame: rect, fullscreen: access.isFullscreen(window))
        }
        if access.application == nil { try access.launch(profile) }
        else { try access.switchProfile(profile, profiles: model.profiles) }
        model.busy = true; message = nil
        confirmSwitch(profile.id, started: Date(), fromDock: fromDock)
    }
    // A directory launch starts without a browser window. Chrome may leave
    // every menu item unchecked until the first profile change.
    private func confirmSwitch(_ id: String?, started: Date, fromDock: Bool = false) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let elapsed = Date().timeIntervalSince(started)
            let ready = self.access.focusedWindow.map {
                self.access.isBrowserWindow($0) && !self.access.isMinimized($0)
            } == true
            let active = ready && id != nil ? self.access.activeProfile(self.model.profiles) : nil
            if ready && (id == nil || active == id) {
                if id == nil {
                    self.access.application?.activate(options: [])
                    if self.usingMenu { self.refreshMenuProfiles() }
                }
            } else if ready && fromDock && active == nil && elapsed >= 1 {
                // AXPress succeeded, but there is no checkmark. Don't guess an
                // active profile or retry with a duplicate command-line launch.
                self.message = "Chrome accepted the shortcut but has not marked an active profile."
            } else if elapsed >= (id == nil ? 15 : 8) {
                self.report(SwitchError.timeout.localizedDescription)
            } else {
                self.confirmSwitch(id, started: started, fromDock: fromDock)
                return
            }
            self.model.busy = false
            self.tracker.connect()
            self.updateOverlay()
            if let next = self.pendingDockID {
                self.pendingDockID = nil
                self.openDockProfile(next)
            }
        }
        switchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }
    private func report(_ text: String) {
        message = text
        statusItem.button?.toolTip = text
        NSSound.beep()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let heading = NSMenuItem(title: "Chrome Spaces", action: nil, keyEquivalent: ""); heading.isEnabled = false; menu.addItem(heading)
        let trusted = AXIsProcessTrusted()
        if let statusMessage = statusMessage(trusted: trusted, menuBarReadable: access.menuBarReadable) {
            let item = NSMenuItem(title: statusMessage, action: nil, keyEquivalent: ""); item.isEnabled = false; menu.addItem(item)
        }
        if !trusted { add("Allow Chrome Control…", action: #selector(enableAccessibility), to: menu) }
        menu.addItem(.separator())
        for profile in model.profiles {
            let item = add(profile.menuName, action: #selector(selectMenu(_:)), to: menu)
            item.representedObject = profile.id
            item.state = profile.id == model.active ? .on : .off
            if let image = model.images[profile.id]?.copy() as? NSImage { image.size = NSSize(width: 18,height: 18); item.image = image }
        }
        menu.addItem(.separator())
        let toggle = add("Show Sidebar Overlay", action: #selector(toggleOverlay), to: menu); toggle.state = enabled ? .on : .off
        let single = add("Show Only Active Profile", action: #selector(toggleSingleWindow), to: menu)
        single.state = singleWindowEnabled ? .on : .off
        single.toolTip = "Keep the selected Chrome window visible and minimize other regular Chrome windows. Tabs stay open."
        let vertical = add("Prefer Vertical Tabs", action: #selector(toggleVerticalTabs), to: menu)
        vertical.state = preferVerticalTabs ? .on : .off
        let themeItem = NSMenuItem(title: "Overlay Theme for This Profile", action: nil, keyEquivalent: "")
        let themes = NSMenu()
        for theme in OverlayTheme.allCases {
            let item = add(theme.rawValue, action: #selector(setTheme(_:)), to: themes)
            item.state = currentTheme == theme ? .on : .off
            item.representedObject = model.active
        }
        themeItem.submenu = themes
        themeItem.isEnabled = model.active != nil
        menu.addItem(themeItem)
        let inset = NSMenuItem(title: "Bottom Spacing", action: nil, keyEquivalent: "")
        let insetMenu = NSMenu()
        for value in [10, 24, 48, 72] {
            let item = add("\(value) pt", action: #selector(setInset(_:)), to: insetMenu); item.tag = value
            item.state = bottomInset == Double(value) ? .on : .off
        }
        inset.submenu = insetMenu; menu.addItem(inset)
        let shortcuts = NSMenuItem(title: "Keyboard Shortcuts", action: nil, keyEquivalent: "")
        let shortcutMenu = NSMenu()
        for profile in model.profiles {
            let item = NSMenuItem(title: profile.name, action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            let record = add(shortcutMap[profile.id].map { "Record Shortcut… (\($0.label))" } ?? "Record Shortcut…", action: #selector(recordShortcut(_:)), to: submenu)
            record.representedObject = profile.id
            let clear = add("Remove Shortcut", action: #selector(clearShortcut(_:)), to: submenu)
            clear.representedObject = profile.id; clear.isEnabled = shortcutMap[profile.id] != nil
            item.submenu = submenu; shortcutMenu.addItem(item)
        }
        add("Set ⌃⌥1–9 Defaults", action: #selector(defaultShortcuts), to: shortcutMenu)
        shortcuts.submenu = shortcutMenu; menu.addItem(shortcuts)
        add("Refresh Profiles", action: #selector(refreshProfiles), to: menu)
        add("\(ChromePermission.pane()) Settings…", action: #selector(openPermissionSettings), to: menu)
        menu.addItem(.separator())
        let quit = add("Quit Chrome Spaces", action: #selector(quit), to: menu); quit.keyEquivalent = "q"
    }
    @discardableResult private func add(_ title: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item); return item
    }
    @objc private func selectMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String, let profile = model.profiles.first(where: { $0.id == id }) { select(profile) }
    }
    @objc private func toggleVerticalTabs() { preferVerticalTabs.toggle(); verticalAttemptWindow = nil; updateOverlay() }
    @objc private func toggleSingleWindow() {
        singleWindowEnabled.toggle()
        if !singleWindowEnabled {
            if singleWindow.restore() > 0 { report("Some minimized windows could not be restored. You can restore them from Chrome’s Window menu.") }
        }
        updateOverlay()
    }
    @objc private func toggleOverlay() { enabled.toggle(); updateOverlay() }
    @objc private func setTheme(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let theme = OverlayTheme(rawValue: sender.title) else { return }
        profileThemes[id] = theme == .system ? nil : theme.rawValue
        if id == model.active { panel.applyTheme(theme) }
    }
    @objc private func setInset(_ sender: NSMenuItem) { bottomInset = Double(sender.tag); updateOverlay() }
    @objc private func enableAccessibility() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        openPermissionSettings()
    }
    @objc private func openPermissionSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    private func registerShortcuts() {
        let available = shortcutMap.filter { id, _ in model.profiles.contains(where: { $0.id == id }) }
        let failed = hotKeys.register(available)
        if !failed.isEmpty { message = "Some shortcuts are already in use. Record a different shortcut." }
    }
    private func saveShortcuts() {
        if let data = try? JSONEncoder().encode(shortcutMap) { UserDefaults.standard.set(data, forKey: "shortcuts") }
        registerShortcuts()
    }
    @objc private func clearShortcut(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { shortcutMap.removeValue(forKey: id); saveShortcuts() }
    }
    @objc private func defaultShortcuts() {
        let keyCodes: [UInt32] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        shortcutMap = [:]
        for (index, profile) in model.profiles.prefix(9).enumerated() {
            shortcutMap[profile.id] = Shortcut(keyCode: keyCodes[index], modifiers: UInt32(controlKey | optionKey), label: "⌃⌥\(index + 1)")
        }
        saveShortcuts()
    }
    @objc private func recordShortcut(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let alert = NSAlert()
        alert.messageText = "Record a shortcut"
        alert.informativeText = "Press a key with Control, Option, or Command. Escape cancels."
        alert.addButton(withTitle: "Cancel")
        recordingAlert = alert
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { NSApp.stopModal(); return nil }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard !flags.intersection([.control, .option, .command]).isEmpty else { return nil }
            var modifiers: UInt32 = 0; var label = ""
            if flags.contains(.control) { modifiers |= UInt32(controlKey); label += "⌃" }
            if flags.contains(.option) { modifiers |= UInt32(optionKey); label += "⌥" }
            if flags.contains(.shift) { modifiers |= UInt32(shiftKey); label += "⇧" }
            if flags.contains(.command) { modifiers |= UInt32(cmdKey); label += "⌘" }
            label += event.charactersIgnoringModifiers?.uppercased() ?? "Key \(event.keyCode)"
            let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers, label: label)
            guard !self.shortcutMap.contains(where: { $0.key != id && $0.value.keyCode == shortcut.keyCode && $0.value.modifiers == shortcut.modifiers }) else {
                alert.informativeText = "That shortcut is already assigned to another profile. Try another."; return nil
            }
            self.shortcutMap[id] = shortcut; self.saveShortcuts(); NSApp.stopModal()
            return nil
        }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal(); alert.window.orderOut(nil)
        if let recorder { NSEvent.removeMonitor(recorder) }; recorder = nil; recordingAlert = nil
    }
}
