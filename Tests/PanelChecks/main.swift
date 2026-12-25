import AppKit
import ChromeSpacesCore

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Exercise the status item's presentation without requesting or changing access.
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
item.isVisible = false
for trusted in [false, true, false] {
    item.showAccessibilityStatus(trusted: trusted)
    precondition(item.button?.image != nil)
    precondition(item.button?.title == (trusted ? "" : "Chrome Spaces"))
    precondition(item.button?.toolTip == (trusted ? "Chrome Spaces" : SwitchError.permission.localizedDescription))
}
NSStatusBar.system.removeStatusItem(item)
print("PASS: menu bar warning and restored icon")

// Nonuniform artwork with a red Dock badge and green lower half. Cropping
// above the badge used to shift the center of the portrait down and cut it off.
let launcher = NSImage(size: NSSize(width: 100, height: 100))
launcher.lockFocus()
NSColor.blue.setFill()
NSRect(x: 8, y: 8, width: 84, height: 84).fill()
NSColor.green.setFill()
NSRect(x: 8, y: 8, width: 84, height: 42).fill()
NSColor.red.setFill()
NSRect(x: 53, y: 6, width: 42, height: 29).fill()
launcher.unlockFocus()
let portrait = ProfileIcon.sidebarAvatar(from: launcher)
let pixels = NSBitmapImageRep(data: portrait.tiffRepresentation!)!
func portraitSample(_ x: Int, _ y: Int) -> NSColor {
    pixels.colorAt(x: x * pixels.pixelsWide / 64, y: y * pixels.pixelsHigh / 64)!.usingColorSpace(.sRGB)!
}
precondition(portraitSample(32, 28).blueComponent > 0.8)
precondition(portraitSample(32, 36).greenComponent > 0.8)
precondition(portraitSample(44, 50).greenComponent > 0.8)
print("PASS: launcher portrait stays centered without the Dock badge")

let model = SpacesModel()
model.profiles = MenuProfiles.parse(["Amber", "Sky", "Forest", "Violet", "Ocean", "Ruby", "", "Edit…"])
model.active = model.profiles[2].id
let panel = OverlayPanel(model: model)
for (name, appearance, width, backdrop) in [
    ("light", NSAppearance.Name.aqua, 224, true),
    ("dark", .darkAqua, 224, true),
    ("expanded", .aqua, 224, false),
    ("overflow", .darkAqua, 118, false),
    ("even overflow", .aqua, 144, false),
    ("compact", .darkAqua, 44, false)
] {
    panel.appearance = NSAppearance(named: appearance)
    model.rowWidth = CGFloat(width)
    model.needsBackdrop = backdrop
    panel.setFrame(NSRect(x: 0, y: 0, width: width, height: 48), display: true)
    let host = panel.contentView!
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
    let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let sample = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 12)!.usingColorSpace(.sRGB)!
    if width >= 84 {
        // The selection dash is centered under the active avatar, in the pinned leftmost cell.
        let layout = ProfileRowLayout(width: CGFloat(width), count: model.profiles.count)
        let center = CGFloat(width) / 2 + (-CGFloat(layout.visibleCount - 1) / 2) * layout.cellWidth
        let x = Int(center * CGFloat(bitmap.pixelsWide) / CGFloat(width))
        let marker = (41...43).contains { point in
            let pixel = bitmap.colorAt(x: x, y: bitmap.pixelsHigh * point / 48)!.usingColorSpace(.sRGB)!
            return pixel.blueComponent - pixel.redComponent > 0.35
        }
        precondition(marker, "Missing active marker in \(name)")
    }
    if backdrop {
        precondition(sample.alphaComponent > 0.9)
        precondition(appearance == .aqua ? sample.redComponent > 0.6 : sample.redComponent < 0.5)
    } else {
        precondition(bitmap.colorAt(x: 0, y: 0)!.alphaComponent < 0.05)
        let layout = ProfileRowLayout(width: CGFloat(width), count: model.profiles.count)
        let count = width < 84 ? 1 : layout.visibleCount
        for i in 0..<count {
            let center = CGFloat(width) / 2 + (CGFloat(i) - CGFloat(count - 1) / 2) * layout.cellWidth
            let x = Int(center * CGFloat(bitmap.pixelsWide) / CGFloat(width))
            precondition(bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)!.alphaComponent > 0.9)
        }
    }
    print("PASS: \(name) panel")
}

// The crowded-sidebar placement uses a solid backdrop over the page.
// Deliver events only to the synthetic panel, never to Chrome.
for width: CGFloat in [18, 32] {
    model.rowWidth = width
    panel.setFrame(NSRect(x: 0, y: 0, width: width, height: width), display: true)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
    let host = panel.contentView!
    let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: bitmap)
    precondition(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)!.alphaComponent > 0.9)
}
model.flyout = true
let expected = [model.profiles[2]] + model.profiles.filter { $0.id != model.active }
precondition(model.displayedProfiles == expected)
model.rowWidth = 224
model.needsBackdrop = true
var selections: [String] = []
model.select = { selections.append($0.id) }
// AppKit dispatches mouse events only to an ordered window.
panel.alphaValue = 0
panel.setFrame(NSRect(x: 240, y: 100, width: 224, height: 48), display: true)
panel.orderFrontRegardless()
panel.contentView!.layoutSubtreeIfNeeded()
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
for i in model.profiles.indices {
    let center = NSPoint(x: 22 + i * 36, y: 24)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(with: type, location: center, modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: panel.windowNumber, context: nil,
                                       eventNumber: 0, clickCount: 1, pressure: 1)!
        panel.sendEvent(event)
    }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.06))
}
panel.orderOut(nil)
precondition(selections == expected.map(\.id))
model.flyout = false
precondition(model.displayedProfiles == expected)
model.active = model.profiles.last!.id
precondition(model.displayedProfiles == [model.profiles.last!] + model.profiles.dropLast())
model.active = model.profiles[2].id
print("PASS: mini avatars, active-first buttons and stable order across switches")

// Sample real rendered frames without relying on wall-clock scheduling.
for size: CGFloat in [18, 32] {
    let folded = FlyoutMotion(progress: 0, spread: 0, originWidth: size)
    let opened = folded.sample(open: true, elapsed: 0.320)
    precondition(opened.progress == 1 && opened.spread == 1 && opened.reveal(5) == 1)
    let midway = folded.sample(open: true, elapsed: 0.10)
    precondition(midway.reveal(1) > midway.reveal(5))
    let closing = midway.sample(open: false, elapsed: 0.03)
    precondition(closing.spread < midway.spread)
    precondition(closing.sample(open: true, elapsed: 0).spread == closing.spread)
    precondition(opened.sample(open: false, elapsed: 0.210).spread == 0)
    model.flyout = true
    var previous = -1
    for t in [0.0, 0.04, 0.10, 0.32] {
        model.motion = folded.sample(open: true, elapsed: t)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        let host = panel.contentView!
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let y = bitmap.pixelsHigh / 2
        let pixels = (0..<bitmap.pixelsWide).filter { bitmap.colorAt(x: $0, y: y)!.alphaComponent > 0.5 }
        precondition(pixels.count > previous && pixels.count > 5)
        previous = pixels.count
    }
    model.resetFlyout()
}
model.animateFlyout(open: true, originWidth: 32, reduceMotion: true) {}
precondition(model.flyout && model.motion.progress == 1)
model.animateFlyout(open: false, originWidth: 32, reduceMotion: true) {}
precondition(!model.flyout)
model.animateFlyout(open: true, originWidth: 32, reduceMotion: false) {}
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.40))
precondition(model.flyout && model.motion.progress == 1)
var completed = false
model.animateFlyout(open: false, originWidth: 32, reduceMotion: false) { completed = true }
RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.30))
precondition(completed && !model.flyout)
print("PASS: rendered reveal, stagger, reversal, timing and Reduce Motion")

// The profile override must survive a fold and a change of active profile.
model.flyout = true
for theme in [OverlayTheme.dark, .light, .dark] {
    panel.applyTheme(theme)
    for time in [0.09, 0.32] {
        model.motion = FlyoutMotion(progress: 0, spread: 0).sample(open: true, elapsed: time)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        let host = panel.contentView!
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let pixel = bitmap.colorAt(x: bitmap.pixelsWide / 3, y: bitmap.pixelsHigh / 8)!.usingColorSpace(.sRGB)!
        precondition(pixel.alphaComponent > 0.9)
        precondition(theme == .dark ? pixel.redComponent < 0.3 : pixel.redComponent > 0.8)
    }
}
panel.applyTheme(.system)
precondition(panel.appearance == nil)
print("PASS: dark and light flyout pixels during and after unfold, system reset")

// Measure the avatar itself in screen coordinates, including the panel's origin.
// A solid green fixture isolates it from the selection ring and reveal mask.
let green = NSImage(size: NSSize(width: 32, height: 32))
green.lockFocus()
NSColor.green.setFill()
NSRect(x: 0, y: 0, width: 32, height: 32).fill()
green.unlockFocus()
model.images[model.active!] = green
func checkCenter(_ frame: CGRect, expected: CGPoint) {
    model.rowWidth = frame.width
    panel.setFrame(frame, display: true)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.06))
    let host = panel.contentView!
    let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: bitmap)
    var bounds = CGRect.null
    for x in 0..<min(bitmap.pixelsWide, 90) {
        for y in 0..<bitmap.pixelsHigh {
            let c = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
            if c.greenComponent > 0.85 && c.redComponent < 0.15 && c.blueComponent < 0.15 {
                bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
    }
    let x = panel.frame.minX + bounds.midX * frame.width / CGFloat(bitmap.pixelsWide)
    let y = panel.frame.maxY - bounds.midY * frame.height / CGFloat(bitmap.pixelsHigh)
    precondition(abs(x - expected.x) <= 0.5 && abs(y - expected.y) <= 0.5,
                 "Avatar moved to (\(x), \(y)) from \(expected) in \(frame)")
}
let browser = CGRect(x: 100, y: 100, width: 1000, height: 600)
model.resetFlyout()
for width: CGFloat in [56, 72, 118, 137, 160, 215, 239, 240, 56] {
    let frame = OverlayGeometry.frame(window: browser, sidebarWidth: width, profileCount: 6, bottomInset: 10)
    checkCenter(frame, expected: CGPoint(x: 128, y: 134))
}
for size: CGFloat in [18, 32, 44] {
    let anchor = CGRect(x: 200, y: 150, width: size, height: size == 44 ? 48 : size)
    let center = CGPoint(x: anchor.midX, y: anchor.midY)
    checkCenter(anchor, expected: center)
    let frame = OverlayGeometry.flyout(anchor: anchor, window: browser, profileCount: 6)
    model.flyout = true
    let start = FlyoutMotion(progress: 0, spread: 0, originWidth: size)
    for time in [0.0, 0.04, 0.16, 0.32, 0.08, 0.0] {
        model.motion = start.sample(open: true, elapsed: time)
        checkCenter(frame, expected: center)
    }
    model.resetFlyout()
    checkCenter(anchor, expected: center)
}
print("PASS: active avatar stays centered through sidebar resizing and flyout motion")
