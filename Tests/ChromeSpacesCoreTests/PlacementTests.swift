import Foundation
import ChromeSpacesCore

func checkPlacementAndLinks() {
    let placement = WindowPlacement<Int>(sameWindow: ==)
    let first = CGRect(x: 700, y: 80, width: 900, height: 1000)
    let moved = CGRect(x: -1300, y: -500, width: 1100, height: 800)
    XCTAssertNil(placement.destination(for: 1, currentFrame: first, fullscreen: false))
    XCTAssertNil(placement.destination(for: 1, currentFrame: moved, fullscreen: false))
    XCTAssertEqual(placement.destination(for: 2, currentFrame: first, fullscreen: false), moved)
    XCTAssertNil(placement.destination(for: 2, currentFrame: moved, fullscreen: false))
    XCTAssertEqual(placement.destination(for: 3, currentFrame: first, fullscreen: false), moved)
    XCTAssertNil(placement.destination(for: 3, currentFrame: first, fullscreen: true))
    XCTAssertNil(placement.destination(for: 1, currentFrame: first, fullscreen: false))
    placement.record(1, frame: moved, fullscreen: false)
    XCTAssertEqual(placement.destination(for: 2, currentFrame: first, fullscreen: false), moved)
    placement.reset()
    XCTAssertNil(placement.destination(for: 3, currentFrame: first, fullscreen: false))
    for id in ["Default", "Profile 7", "Work & Projects"] {
        XCTAssertEqual(ProfileLink.profileID(from: ProfileLink.url(profileID: id)), id)
    }
    for link in ["https://switch?profile=Default", "chromespaces://delete?profile=Default", "chromespaces://switch?profile=../bad", "chromespaces://switch?profile=Default&profile=Profile%201", "chromespaces://switch/path?profile=Default"] {
        XCTAssertNil(ProfileLink.profileID(from: URL(string: link)!))
    }
    print("PASS: window placement, drag/resize updates, negative monitor coordinates, fullscreen reset, launcher URL validation")
}
