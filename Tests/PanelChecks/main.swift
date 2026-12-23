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

let model = SpacesModel()
model.profiles = MenuProfiles.parse(["Amber", "Sky", "Forest", "Violet", "Ocean", "Ruby", "", "Edit…"])
model.active = model.profiles[2].id
let panel = OverlayPanel(model: model)
for (name, appearance, width, backdrop) in [
    ("light", NSAppearance.Name.aqua, 224, true),
    ("dark", .darkAqua, 224, true),
    ("expanded", .aqua, 224, false),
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
    if backdrop {
        precondition(sample.alphaComponent > 0.9)
        precondition(appearance == .aqua ? sample.redComponent > 0.6 : sample.redComponent < 0.5)
    } else {
        precondition(sample.alphaComponent < 0.05)
        let count = width < 84 ? 1 : model.profiles.count
        for i in 0..<count {
            let x = (2 * i + 1) * bitmap.pixelsWide / (2 * count)
            precondition(bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)!.alphaComponent > 0.9)
        }
    }
    print("PASS: \(name) panel")
}
