import Foundation
import ChromeSpacesCore

func checkOverlayAnchor() {
    // Two tabs occupy only 62 points, inside the old horizontal detector's 80pt band.
    let meetWindow = CGRect(x: 776, y: 30, width: 1730, height: 1133)
    for width: CGFloat in [56, 240] {
        for height: CGFloat in [30, 62, 94, 560] {
            let group = CGRect(x: 776, y: 85, width: width, height: height)
            XCTAssertEqual(TabOrientation.classify(group: group, window: meetWindow), .vertical)
        }
    }
    let top = CGRect(x: 896, y: 32, width: 480, height: 36)
    XCTAssertEqual(TabOrientation.classify(group: top, window: meetWindow), .horizontal)
    XCTAssertEqual(TabOrientation.classify(group: top.offsetBy(dx: 0, dy: 53), window: meetWindow), .unknown)
    print("PASS: short vertical lists never trigger the horizontal tab command")
    let browser = CGRect(x: 1589, y: 25, width: 971, height: 1415)
    for width: CGFloat in [56, 240] {
        let shortList = CGRect(x: 1589, y: 193, width: width, height: 62)
        guard OverlayGeometry.isSidebar(shortList, browser) else {
            print("FAIL: short vertical tab list hides Chrome Spaces")
            exit(1)
        }
        assert(!OverlayGeometry.isSidebar(shortList.offsetBy(dx: 300, dy: 0), browser))
        assert(!OverlayGeometry.isSidebar(shortList.offsetBy(dx: 0, dy: -168), browser))
    }
    assert(!OverlayGeometry.isSidebar(CGRect(x: 1589, y: 25, width: 971, height: 48), browser))

    // Chrome's AXTabGroup can end at the last tab instead of the window bottom.
    let window = CGRect(x: 100, y: 50, width: 1100, height: 1000)
    let tabs = CGRect(x: 100, y: 110, width: 240, height: 560)
    let frame = OverlayGeometry.frame(axWindow: window, sidebar: tabs, primaryScreenHeight: 1200,
                                      profileCount: 8, bottomInset: 10)
    let expectedBottom = 1200 - window.maxY + 10
    guard frame.minY == expectedBottom else {
        print("FAIL: overlay is \(Int(frame.minY - expectedBottom))pt above the browser bottom when the tab list is shorter than its window")
        exit(1)
    }
    for window in [window, CGRect(x: -1200, y: -900, width: 1100, height: 1000)] {
        for height: CGFloat in [560, 750, 940] {
            let tabs = CGRect(x: window.minX + 12, y: window.minY + 60, width: 240, height: height)
            let actual = OverlayGeometry.frame(axWindow: window, sidebar: tabs, primaryScreenHeight: 1200,
                                               profileCount: 8, bottomInset: 10)
            assert(actual.minY == 1200 - window.maxY + 10, "Tab count moved the overlay vertically")
            assert(actual.minX == tabs.minX + 8, "Sidebar horizontal offset was lost")
            assert(actual.maxX <= tabs.maxX, "Overlay extends outside the sidebar")
        }
    }
    print("PASS: overlay stays at browser bottom as tab-list height changes, including monitors above/left")
}
