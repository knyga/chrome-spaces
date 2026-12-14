import AppKit
import ChromeSpacesCore

func checkLauncherSync() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: base) }
    let root = base.appendingPathComponent("Chrome")
    let launchers = base.appendingPathComponent("Launchers")
    let bundle = launchers.appendingPathComponent("Work.app")
    try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("Default"), withIntermediateDirectories: true)
    let info: [String: String] = ["CFBundleIdentifier": "dev.chromespaces.launcher.default", "ChromeSpacesProfileID": "Default"]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: bundle.appendingPathComponent("Contents/Info.plist"))
    let manifest = launchers.appendingPathComponent("launchers.json")
    try JSONEncoder().encode([bundle.path]).write(to: manifest)
    let image = root.appendingPathComponent("Default/Avatar.png")
    func png(_ red: CGFloat) -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for x in 0..<2 { for y in 0..<2 { bitmap.setColor(NSColor(calibratedRed: red, green: 0.2, blue: 0.4, alpha: 1), atX: x, y: y) } }
        return bitmap.representation(using: .png, properties: [:])!
    }
    func state(present: Bool = true, omitted: Bool = false, name: String = "Work") throws {
        let cache: [String: Any] = present ? ["Default": ["name": name, "is_omitted": omitted, "is_using_default_avatar": true, "gaia_picture_file_name": "Avatar.png"]] : [:]
        try JSONSerialization.data(withJSONObject: ["profile": ["info_cache": cache]]).write(to: root.appendingPathComponent("Local State"), options: .atomic)
    }
    try png(0.3).write(to: image); try state()
    var clock = Date(timeIntervalSince1970: 100)
    var writes = 0; var removed: [URL] = []
    let sync = LauncherIconSync(root: root, launchers: launchers, stateURL: base.appendingPathComponent("sync.json"),
        removeLauncher: { removed.append($0) }, applyIcon: { _, _ in writes += 1 }, now: { clock })
    XCTAssertEqual(try sync.refresh(), ["Default"])
    let count = sync.refreshCount
    XCTAssertEqual(try sync.refresh(), [])
    XCTAssertEqual(sync.refreshCount, count)
    try png(0.8).write(to: image) // Same filename, in-place replacement.
    XCTAssertEqual(try sync.refresh(), ["Default"])
    try png(0.4).write(to: image, options: .atomic)
    XCTAssertEqual(try sync.refresh(), ["Default"])
    try state(name: "Personal")
    XCTAssertEqual(try sync.refresh(), ["Default"])
    XCTAssertEqual(writes, 4)
    try Data("partial".utf8).write(to: image)
    XCTAssertThrowsError(try sync.refresh())
    XCTAssertEqual(writes, 4)
    try png(0.4).write(to: image)
    XCTAssertEqual(try sync.refresh(), [])
    try state(present: false)
    try sync.refresh()
    XCTAssertEqual(removed.count, 0)
    clock += 2
    try sync.refresh()
    XCTAssertEqual(removed.count, 0)
    try state(omitted: true)
    clock += 2
    try sync.refresh()
    XCTAssertEqual(removed.count, 0) // Hidden/omitted is not deleted; reappearance resets grace period.
    try Data("{}".utf8).write(to: root.appendingPathComponent("Local State"))
    XCTAssertThrowsError(try sync.refresh())
    XCTAssertEqual(removed.count, 0)
    try state(present: false)
    try sync.refresh()
    XCTAssertEqual(removed.count, 0)
    clock += 4
    try sync.refresh()
    XCTAssertEqual(removed.map(\.path), [bundle.path])
    XCTAssertEqual(sync.removedProfiles, ["Default"])
    XCTAssertEqual(try JSONDecoder().decode([String].self, from: Data(contentsOf: manifest)), [])
    print("PASS: icon sync content changes, no-op refresh, partial-write retry, rename, deletion grace, omitted profiles, corrupt metadata")
}
