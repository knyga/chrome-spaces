import AppKit
import ChromeSpacesCore

let args = CommandLine.arguments
if args.contains("--runtime-status") {
    let nonce = UUID().uuidString
    var received = false
    let center = DistributedNotificationCenter.default()
    let token = center.addObserver(forName: .init("dev.chromespaces.status.response"), object: nonce, queue: .main) { note in
        if let info = note.userInfo, let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]), let text = String(data: data, encoding: .utf8) { print(text); received = true }
    }
    center.postNotificationName(.init("dev.chromespaces.status.request"), object: nil, userInfo: ["nonce": nonce], deliverImmediately: true)
    let deadline = Date().addingTimeInterval(3)
    while !received && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    center.removeObserver(token)
    if !received { fputs("Chrome Spaces did not respond. Launch the app first.\n", stderr); exit(1) }
} else if args.contains("--list-profiles") {
    do { for p in try ProfileDiscovery().discover() { print("\(p.id)\t\(p.menuName)\t\(p.avatarURL?.path ?? "monogram")") } }
    catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
} else if args.contains("--diagnose") || args.contains("--switch") || args.contains("--test-single-window") {
    do {
        let profiles = try ProfileDiscovery().discover()
        let access = ChromeAccess()
        let placement = WindowPlacement<AXUIElement>(sameWindow: { CFEqual($0, $1) })
        if args.contains("--test-single-window") {
            let original = access.activeProfile(profiles)
            guard let testIndex = args.firstIndex(of: "--test-single-window"), args.count > testIndex + 2 else { throw SwitchError.unavailable }
            let ids = Array(args[(testIndex + 1)...(testIndex + 2)])
            func settle(_ condition: () -> Bool) throws {
                let deadline = Date().addingTimeInterval(8)
                while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
                guard condition() else { throw SwitchError.timeout }
            }
            func activate(_ id: String) throws {
                guard let profile = profiles.first(where: { $0.id == id }) else { throw SwitchError.unavailable }
                try access.switchProfile(profile, profiles: profiles)
                try settle { access.activeProfile(profiles) == id && access.focusedWindow.map { !access.isMinimized($0) } == true }
            }
            for id in ids { try activate(id) }
            try settle { access.windows.filter { !access.isMinimized($0) && access.isBrowserWindow($0) }.count >= 2 }
            let mode = SingleWindowMode(backend: access)
            defer { mode.restore(); if let original { try? activate(original) } }
            for _ in 0..<3 {
                for id in ids {
                    try activate(id)
                    guard let window = access.focusedWindow, mode.focusOnly(window) == 0 else { throw SwitchError.unavailable }
                    try settle { access.windows.filter { !access.isMinimized($0) && access.isBrowserWindow($0) }.count == 1 }
                    print("PASS: \(id), one visible window, \(mode.parkedCount) retained minimized window(s)")
                }
            }
            guard mode.restore() == 0 else { throw SwitchError.unavailable }
            try settle { access.windows.filter { !access.isMinimized($0) && access.isBrowserWindow($0) }.count >= 2 }
            print("PASS: disabling mode restored the minimized windows")
        }
        if let index = args.firstIndex(of: "--switch"), index + 1 < args.count {
            guard let p = profiles.first(where: { $0.id == args[index + 1] }) else { throw SwitchError.unavailable }
            if args.contains("--preserve-frame"), let window = access.focusedWindow, access.isBrowserWindow(window), let rect = AX.rect(window) {
                placement.record(window, frame: rect, fullscreen: access.isFullscreen(window))
            }
            if access.application == nil { try access.launch(p) } else { try access.switchProfile(p, profiles: profiles) }
            let deadline = Date().addingTimeInterval(8)
            while access.activeProfile(profiles) != p.id && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
            guard access.activeProfile(profiles) == p.id else { throw SwitchError.timeout }
            if args.contains("--preserve-frame"), let window = access.focusedWindow, access.isBrowserWindow(window), let rect = AX.rect(window),
               let destination = placement.destination(for: window, currentFrame: rect, fullscreen: access.isFullscreen(window)) {
                guard access.setFrame(destination, window: window) else { throw SwitchError.unavailable }
                let deadline = Date().addingTimeInterval(3)
                while AX.rect(window) != destination && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
                guard AX.rect(window) == destination else { throw SwitchError.timeout }
                print("Preserved frame: \(NSStringFromRect(destination))")
            }
        }
        if args.contains("--vertical-tabs") {
            try access.preferVerticalTabs()
            let deadline = Date().addingTimeInterval(3)
            while access.tabOrientation() != .vertical && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            guard access.tabOrientation() == .vertical else { throw SwitchError.timeout }
        }
        print("Tab orientation: \(access.tabOrientation().rawValue)")
        if args.contains("--single-window"), let window = access.focusedWindow, access.activeProfile(profiles) != nil {
            let mode = SingleWindowMode(backend: access)
            guard mode.focusOnly(window) == 0 else { throw SwitchError.unavailable }
            // AX accepts minimization before the Dock animation/state transition finishes.
            let settled = Date().addingTimeInterval(3)
            while access.windows.filter({ !access.isMinimized($0) && access.isBrowserWindow($0) }).count != 1 && Date() < settled {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            guard access.windows.filter({ !access.isMinimized($0) && access.isBrowserWindow($0) }).count == 1 else { throw SwitchError.timeout }
        }
        print("Visible windows: \(access.windows.filter { !access.isMinimized($0) && access.isBrowserWindow($0) }.count)")
        print("Accessibility: \(AXIsProcessTrusted())")
        print("Profiles: \(profiles.count); menu items: \(access.profileItems(profiles).count); windows: \(access.windows.count)")
        print("Active: \(access.activeProfile(profiles) ?? "unknown")")
    } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
