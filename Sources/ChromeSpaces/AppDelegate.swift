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
    private let hotKeys = HotKeys()
    private var statusItem: NSStatusItem!
    private var shortcutMap: [String: Shortcut] = [:]
    private var watcher: DispatchSourceFileSystemObject?
    private var reloadWork: DispatchWorkItem?
    private var switchWork: DispatchWorkItem?
    private var message: String?
    private var lastReload = Date.distantPast
    private var recorder: Any?
    private var recordingAlert: NSAlert?
    private var diagnosticToken: NSObjectProtocol?
    private var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "overlayEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "overlayEnabled") }
    }
    private var lastVerticalAttempt = Date.distantPast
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
        statusItem.button?.image = NSImage(systemSymbolName: "person.crop.square.filled.and.at.rectangle", accessibilityDescription: "Chrome Spaces")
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
        watchProfiles()
        diagnosticToken = DistributedNotificationCenter.default().addObserver(forName: .init("dev.chromespaces.status.request"), object: nil, queue: .main) { [weak self] note in
            guard let self, let nonce = note.userInfo?["nonce"] as? String else { return }
            DistributedNotificationCenter.default().postNotificationName(.init("dev.chromespaces.status.response"), object: nonce, userInfo: [
                "trusted": AXIsProcessTrusted(), "overlayVisible": self.panel.isVisible,
                "frame": NSStringFromRect(self.panel.frame), "activeProfile": self.model.active ?? "unknown",
                "profileCount": self.model.profiles.count, "chromeForeground": self.tracker.isChromeFront,
                "message": self.message ?? "", "shortcutCount": self.shortcutMap.count,
                "preserveWindowFrame": true, "focusedWindowFrame": self.access.focusedWindow.flatMap { AX.rect($0) }.map { NSStringFromRect($0) } ?? "",
                "preferVerticalTabs": self.preferVerticalTabs, "singleWindowMode": self.singleWindowEnabled, "parkedWindowCount": self.singleWindow.parkedCount,
                "visibleChromeWindows": self.access.windows.filter { self.access.isStandardWindow($0) && !self.access.isMinimized($0) }.count
            ], deliverImmediately: true)
        }
        updateOverlay()
        if !AXIsProcessTrusted() { message = SwitchError.permission.localizedDescription }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let id = urls.compactMap({ ProfileLink.profileID(from: $0) }).last,
              let profile = model.profiles.first(where: { $0.id == id }) else { return }
        select(profile)
    }
    func applicationWillTerminate(_ notification: Notification) {
        watcher?.cancel(); reloadWork?.cancel(); switchWork?.cancel()
        singleWindow.restore()
        if let diagnosticToken { DistributedNotificationCenter.default().removeObserver(diagnosticToken) }
        if let recorder { NSEvent.removeMonitor(recorder) }
    }
    @objc private func refreshProfiles() {
        do {
            let profiles = try ProfileDiscovery().discover()
            model.images = Dictionary(uniqueKeysWithValues: profiles.compactMap { p in
                guard let url = p.avatarURL, let image = NSImage(contentsOf: url) else { return nil }
                image.size = NSSize(width: 32, height: 32)
                return (p.id, image)
            })
            model.profiles = profiles
            lastReload = Date(); message = nil
        } catch { message = error.localizedDescription }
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
        guard tracker.isChromeFront, AXIsProcessTrusted() else { panel.orderOut(nil); return }
        tracker.refreshWindowObservers()
        guard let window = access.focusedWindow, AX.value(window, kAXMinimizedAttribute) as? Bool != true,
              let rect = AX.rect(window), rect.width > 100, rect.height > 100 else {
            model.active = nil; panel.orderOut(nil); return
        }
        let active = access.activeProfile(model.profiles)
        if !model.busy && active != nil && access.isStandardWindow(window) {
            if let destination = placement.destination(for: window, currentFrame: rect, fullscreen: access.isFullscreen(window)) {
                if !access.setFrame(destination, window: window) { message = "Chrome could not preserve the window position." }
                tracker.schedule()
            }
        }
        if model.active != active { model.active = active }
        if preferVerticalTabs && !model.busy && active != nil && Date().timeIntervalSince(lastVerticalAttempt) > 2 {
            lastVerticalAttempt = Date()
            if access.tabOrientation() == .horizontal {
                do { try access.preferVerticalTabs(); tracker.schedule() }
                catch { message = "Could not enable vertical tabs. Choose View → Show Tabs Vertically in Chrome." }
            }
        }
        if singleWindowEnabled && !model.busy && active != nil {
            let failures = singleWindow.focusOnly(window)
            if failures > 0 { message = "Some Chrome windows could not be minimized (for example, fullscreen windows)." }
        }
        guard enabled, !model.profiles.isEmpty, let sidebar = tracker.sidebarRect(window: window, windowRect: rect),
              let primary = NSScreen.screens.first else { panel.orderOut(nil); return }
        let cocoa = OverlayGeometry.cocoaRect(axRect: sidebar, primaryScreenHeight: primary.frame.height)
        let frame = OverlayGeometry.frame(window: cocoa, sidebarWidth: sidebar.width, profileCount: model.profiles.count, bottomInset: bottomInset)
        guard NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) else { panel.orderOut(nil); return }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
    private func select(_ profile: ChromeProfile) {
        guard !model.busy else { return }
        do {
            if let window = access.focusedWindow, access.isStandardWindow(window), let rect = AX.rect(window) {
                placement.record(window, frame: rect, fullscreen: access.isFullscreen(window))
            }
            if access.application == nil { try access.launch(profile) }
            else { try access.switchProfile(profile, profiles: model.profiles) }
            model.busy = true; message = nil
            confirmSwitch(profile.id, deadline: Date().addingTimeInterval(8))
        } catch { report(error.localizedDescription) }
    }
    private func confirmSwitch(_ id: String, deadline: Date) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.access.activeProfile(self.model.profiles) == id {
                self.model.busy = false; self.tracker.connect(); self.updateOverlay()
            } else if Date() >= deadline {
                self.model.busy = false; self.report(SwitchError.timeout.localizedDescription)
            } else { self.confirmSwitch(id, deadline: deadline) }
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
        if let message {
            let item = NSMenuItem(title: message, action: nil, keyEquivalent: ""); item.isEnabled = false; menu.addItem(item)
        }
        if !AXIsProcessTrusted() { add("Enable Accessibility…", action: #selector(enableAccessibility), to: menu) }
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
        add("Accessibility Settings…", action: #selector(enableAccessibility), to: menu)
        menu.addItem(.separator())
        let quit = add("Quit Chrome Spaces", action: #selector(quit), to: menu); quit.keyEquivalent = "q"
    }
    @discardableResult private func add(_ title: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item); return item
    }
    @objc private func selectMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String, let profile = model.profiles.first(where: { $0.id == id }) { select(profile) }
    }
    @objc private func toggleVerticalTabs() { preferVerticalTabs.toggle(); lastVerticalAttempt = .distantPast; updateOverlay() }
    @objc private func toggleSingleWindow() {
        singleWindowEnabled.toggle()
        if !singleWindowEnabled {
            if singleWindow.restore() > 0 { report("Some minimized windows could not be restored. You can restore them from Chrome’s Window menu.") }
        }
        updateOverlay()
    }
    @objc private func toggleOverlay() { enabled.toggle(); updateOverlay() }
    @objc private func setInset(_ sender: NSMenuItem) { bottomInset = Double(sender.tag); updateOverlay() }
    @objc private func enableAccessibility() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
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
