import Foundation
import ChromeSpacesCore

func checkDockProfiles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let host = root.appendingPathComponent("Host.app")
    let shortcut = root.appendingPathComponent("Example.app")
    let contents = shortcut.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let info = ["ChromeSpacesProfileID": "Default", "ChromeSpacesAppPath": host.path,
                "CFBundleIdentifier": "dev.chromespaces.launcher.default",
                "CFBundleDisplayName": "Chrome · Work"]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
    try JSONEncoder().encode([shortcut.path]).write(to: root.appendingPathComponent("launchers.json"))
    let installed = DockProfile.installed(in: root, host: host)
    XCTAssertEqual(installed.count, 1)
    XCTAssertEqual(DockProfile.installed(in: root, host: shortcut).count, 0)
    let link = ProfileLink.url(profileID: "Default")
    let id = ProfileLink.profileID(from: link)!
    let menu = MenuProfiles.parse(["Home", "Alex (Work)", "", "Edit…"])
    let fallback = try DockProfile(id: id, profiles: [], usingMenu: true, launchers: installed)
    let discovered = try CoreTests().profiles(["Default": ["name": "Work"]])
    let normal = try DockProfile(id: id, profiles: discovered, usingMenu: false, launchers: [])
    for request in [normal, fallback] {
        XCTAssertEqual(try request.action(running: false, hasBrowser: false, menu: []), .launch("Default"))
        XCTAssertEqual(try request.action(running: true, hasBrowser: false, menu: []), .launch("Default"))
    }
    XCTAssertEqual(try fallback.target(in: menu), menu[1])
    XCTAssertEqual(try fallback.action(running: true, hasBrowser: true, menu: menu), .select(menu[1]))
    XCTAssertEqual(try normal.action(running: true, hasBrowser: true, menu: discovered), .select(discovered[0]))
    XCTAssertThrowsError(try fallback.action(running: true, hasBrowser: true, menu: []))
    XCTAssertThrowsError(try fallback.target(in: MenuProfiles.parse(["Alex (Work)", "Sam (Work)", ""])))
    let duplicate = try DockProfile(id: id, profiles: [], usingMenu: true, launchers: installed + [("Profile 1", "Work")])
    XCTAssertThrowsError(try duplicate.target(in: menu))
    XCTAssertThrowsError(try DockProfile(id: "Unknown", profiles: [], usingMenu: true, launchers: installed))
    XCTAssertThrowsError(try DockProfile(id: id, profiles: [], usingMenu: false, launchers: installed))
    XCTAssertThrowsError(try DockProfile(id: "../escape", profiles: [], usingMenu: true, launchers: [("../escape", "Work")]))
    print("PASS: Dock shortcuts with Chrome closed, chooser only, active browser, missing or ambiguous metadata")
}
