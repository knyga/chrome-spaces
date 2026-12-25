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
        for height: CGFloat in [560, 750] {
            let tabs = CGRect(x: window.minX + 12, y: window.minY + 60, width: 240, height: height)
            let actual = OverlayGeometry.frame(axWindow: window, sidebar: tabs, primaryScreenHeight: 1200,
                                               profileCount: 8, bottomInset: 10)
            assert(actual.minY == 1200 - window.maxY + 10, "Tab count moved the overlay vertically")
            assert(actual.minX + ProfileRowLayout(width: actual.width, count: 8).firstCenter == tabs.minX + 28)
            assert(actual.maxX <= tabs.maxX, "Overlay extends outside the sidebar")
        }
    }
    for width in 56...360 {
        for count in [2, 4, 6, 8, 20] {
            let row = OverlayGeometry.frame(window: window, sidebarWidth: CGFloat(width), profileCount: count, bottomInset: 10)
            let layout = ProfileRowLayout(width: row.width, count: count)
            precondition(row.minX + layout.firstCenter == window.minX + 28)
            precondition(row.midY == window.minY + 34)
        }
    }
    // Chrome's full expanded and folded rails, including pinned tabs.
    let crowded = CGRect(x: 748, y: 33, width: 954, height: 630)
    for (tabs, button) in [
        (CGRect(x: 748, y: 88, width: 240, height: 523), CGRect(x: 760, y: 619, width: 216, height: 32)),
        (CGRect(x: 748, y: 201, width: 56, height: 412), CGRect(x: 760, y: 621, width: 32, height: 30))
    ] {
        for inset: CGFloat in [10, 24, 48, 72] {
            for footer in [button, nil] {
                for width in [tabs.width, 56, 240] {
                    let row = OverlayGeometry.frame(axWindow: crowded, sidebar: tabs, primaryScreenHeight: 1200,
                                                    profileCount: 20, bottomInset: inset, footer: footer,
                                                    rowSidebarWidth: width)
                    let ax = OverlayGeometry.cocoaRect(axRect: row, primaryScreenHeight: 1200)
                    precondition(crowded.contains(ax) && ax.maxX <= tabs.maxX)
                    precondition(!ax.intersects(tabs) && ax.minX >= button.midX + 8)
                    precondition(abs(ax.midY - button.midY) <= 2)
                    precondition(row.width == (tabs.width == 56 ? 18 : 32))
                    let window = OverlayGeometry.cocoaRect(axRect: crowded, primaryScreenHeight: 1200)
                    let flyout = OverlayGeometry.flyout(anchor: row, window: window, profileCount: 20)
                    precondition(window.contains(flyout) && flyout.contains(row))
                    let center = row.width < 32 ? row.width / 2 : ProfileRowLayout(width: flyout.width, count: 20).firstCenter
                    precondition(flyout.minX + center == row.midX && flyout.midY == row.midY)
                    precondition(flyout.minX >= button.midX + 8)
                }
            }
        }
        // A separately anchored footer can still be at the bottom after tabs close.
        var short = tabs
        short.size.height = 62
        let row = OverlayGeometry.frame(axWindow: crowded, sidebar: short, primaryScreenHeight: 1200,
                                        profileCount: 6, bottomInset: 10, footer: button)
        precondition(row.maxX <= tabs.maxX && row.minX > button.midX)
    }
    print("PASS: short lists stay anchored, crowded rails clear tabs and New Tab during folds")
}
