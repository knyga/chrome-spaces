import Darwin
func XCTAssertEqual<T: Equatable>(_ lhs: T, _ rhs: T, file: StaticString = #file, line: UInt = #line) { if lhs != rhs { fatalError("Expected \(rhs), got \(lhs)", file: file, line: line) } }
func XCTAssertNil<T>(_ value: T?, file: StaticString = #file, line: UInt = #line) { if value != nil { fatalError("Expected nil", file: file, line: line) } }
func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T) { do { _ = try expression() } catch { return }; fatalError("Expected an error") }
import Foundation
import ChromeSpacesCore

final class CoreTests {
    func profiles(_ cache: [String: [String: Any]]) throws -> [ChromeProfile] {
        try ProfileDiscovery.parse(JSONSerialization.data(withJSONObject: ["profile": ["info_cache": cache]]), root: URL(fileURLWithPath: "/nonexistent"))
    }
    func testChromeDisplayNamesAndOmittedProfiles() throws {
        let result = try profiles([
            "Default": ["name": "Work", "gaia_given_name": "Alex", "is_using_default_name": false],
            "Profile 1": ["name": "Alex", "gaia_given_name": "Alex"],
            "Profile 2": ["name": "Hidden", "is_omitted": true],
            "../escape": ["name": "Unsafe"]
        ])
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.first(where: { $0.id == "Default" })?.menuName, "Alex (Work)")
        XCTAssertEqual(result.first(where: { $0.id == "Profile 1" })?.menuName, "Alex")
    }
    func testDefaultNamesDisambiguatedLikeChrome() throws {
        let result = try profiles([
            "Default": ["name": "Person 1", "gaia_given_name": "Alex", "is_using_default_name": true],
            "Profile 1": ["name": "Person 2", "gaia_given_name": "Alex", "is_using_default_name": true]
        ])
        XCTAssertEqual(Set(result.map(\.menuName)), Set(["Alex (Person 1)", "Alex (Person 2)"]))
        let single = try profiles(["Default": ["name": "Person 1", "gaia_given_name": "Alex", "is_using_default_name": true]])
        XCTAssertEqual(single[0].menuName, "Alex")
    }
    func testAmbiguousNamesFailClosed() throws {
        let result = try profiles(["Default": ["name": "Work"], "Profile 1": ["name": "Work"]])
        XCTAssertNil(ProfileMatching.uniqueID(for: "Work", profiles: result))
        XCTAssertNil(ProfileMatching.uniqueID(for: "Unknown", profiles: result))
    }
    func testMalformedMetadataFails() {
        XCTAssertThrowsError(try ProfileDiscovery.parse(Data("{}".utf8), root: URL(fileURLWithPath: "/tmp")))
    }
    func testAvatarOnlyUsesExistingSafeFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Default"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let picture = root.appendingPathComponent("Default/Avatar.png")
        try Data([1]).write(to: picture)
        func parse(_ filename: String, useDefault: Bool) throws -> ChromeProfile {
            let data = try JSONSerialization.data(withJSONObject: ["profile": ["info_cache": ["Default": ["name": "Work", "gaia_picture_file_name": filename, "is_using_default_avatar": useDefault]]]])
            return try ProfileDiscovery.parse(data, root: root)[0]
        }
        XCTAssertEqual(try parse("Avatar.png", useDefault: true).avatarURL, picture)
        XCTAssertNil(try parse("../Avatar.png", useDefault: true).avatarURL)
        XCTAssertNil(try parse("Avatar.png", useDefault: false).avatarURL)
    }
    func testCachedBuiltInAvatar() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Avatars"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let picture = root.appendingPathComponent("Avatars/avatar_origami_cat.png")
        try Data([1]).write(to: picture)
        let data = try JSONSerialization.data(withJSONObject: ["profile": ["info_cache": ["Default": ["name": "Work", "avatar_icon": "chrome://theme/IDR_PROFILE_AVATAR_27"]]]])
        XCTAssertEqual(try ProfileDiscovery.parse(data, root: root)[0].avatarURL, picture)
    }
    func testMultiMonitorCoordinatesAndNarrowSidebar() {
        let above = OverlayGeometry.cocoaRect(axRect: CGRect(x: -1200, y: -900, width: 1000, height: 800), primaryScreenHeight: 900)
        XCTAssertEqual(above, CGRect(x: -1200, y: 1000, width: 1000, height: 800))
        let frame = OverlayGeometry.frame(window: above, sidebarWidth: 80, profileCount: 8, bottomInset: 10)
        XCTAssertEqual(frame.width, 44)
        XCTAssertEqual(frame.minX, -1194)
        XCTAssertEqual(frame.minY, 1010)
    }
}

@main struct Checks {
    static func main() throws {
        for (major, minor, expected) in [(26, 6, "Accessibility"), (27, 2, "Device Control and Data Access"),
                                         (27, 3, "System & App Protection Override")] {
            XCTAssertEqual(ChromePermission.pane(for: .init(majorVersion: major, minorVersion: minor, patchVersion: 1)), expected)
        }
        print("PASS: privacy pane names across macOS versions")
        try checkLauncherSync()
        checkPlacementAndLinks()
        try checkDockProfiles()
        checkProfilePagination()
        checkOverlayAnchor()
        checkSingleWindowMode()
        let fallback = MenuProfiles.parse(["Alex (Work)", "Home", "Home", "", "Edit…", "", "Add Profile…"])
        XCTAssertEqual(fallback.map(\.name), ["Work", "Home", "Home"])
        XCTAssertEqual(Set(fallback.map(\.id)).count, 3)
        XCTAssertEqual(fallback.contains { ProfileDiscovery.isSafeComponent($0.id) }, false)
        XCTAssertNil(ProfileMatching.uniqueID(for: "Home", profiles: fallback))
        XCTAssertEqual(MenuProfiles.parse(["Edit…"]), [])
        let tests = CoreTests()
        try tests.testChromeDisplayNamesAndOmittedProfiles()
        try tests.testDefaultNamesDisambiguatedLikeChrome()
        try tests.testAmbiguousNamesFailClosed()
        tests.testMalformedMetadataFails()
        try tests.testAvatarOnlyUsesExistingSafeFile()
        try tests.testCachedBuiltInAvatar()
        tests.testMultiMonitorCoordinatesAndNarrowSidebar()
        print("PASS: 7 core checks (names, collisions, malformed state, avatars, multi-monitor geometry)")
    }
}
