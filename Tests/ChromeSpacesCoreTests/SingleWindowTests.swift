import ChromeSpacesCore

private final class FakeWindows: WindowManaging {
    var live = [1, 2, 3, 4]
    var omitMinimized = false
    var windows: [Int] { omitMinimized ? live.filter { !minimized.contains($0) } : live }
    var minimized: Set<Int> = [3]
    var fullscreen: Set<Int> = []
    var rejected: Set<Int> = []
    var operations: [String] = []
    func sameWindow(_ lhs: Int, _ rhs: Int) -> Bool { lhs == rhs }
    func isStandardWindow(_ window: Int) -> Bool { live.contains(window) && window != 4 }
    func isBrowserWindow(_ window: Int) -> Bool { isStandardWindow(window) && window != 5 }
    func isMinimized(_ window: Int) -> Bool { minimized.contains(window) }
    func isFullscreen(_ window: Int) -> Bool { fullscreen.contains(window) }
    func setMinimized(_ value: Bool, window: Int) -> Bool {
        operations.append("\(window):\(value)")
        guard !rejected.contains(window) else { return false }
        if value { minimized.insert(window) } else { minimized.remove(window) }
        return true
    }
}

func checkSingleWindowMode() {
    let backend = FakeWindows()
    let mode = SingleWindowMode(backend: backend)
    XCTAssertEqual(mode.focusOnly(1), 0)
    XCTAssertEqual(backend.minimized, Set([2, 3])) // Doesn't minimize the dialog.
    XCTAssertEqual(mode.parkedCount, 1)
    XCTAssertEqual(mode.focusOnly(1), 0)
    XCTAssertEqual(backend.operations, ["2:true"]) // Repeated AX events don't repeat work.
    XCTAssertEqual(mode.focusOnly(2), 0)
    XCTAssertEqual(backend.operations, ["2:true", "2:false", "1:true"]) // Restore first.
    XCTAssertEqual(mode.restore(), 0)
    XCTAssertEqual(backend.minimized, Set([3])) // Preserve pre-existing minimization.

    backend.rejected = [3]
    let before = backend.operations.count
    XCTAssertEqual(mode.focusOnly(3), 1)
    XCTAssertEqual(backend.operations.count, before + 1) // Failed target restore hides nothing.
    XCTAssertEqual(backend.minimized, Set([3]))
    backend.rejected = []
    backend.fullscreen = [2]
    XCTAssertEqual(mode.focusOnly(1), 1)
    XCTAssertEqual(backend.minimized, Set([3])) // Never force a fullscreen exit.
    backend.fullscreen = []
    XCTAssertEqual(mode.focusOnly(1), 0)
    backend.live.removeAll { $0 == 2 }
    XCTAssertEqual(mode.restore(), 0) // Closed parked windows don't leak or cause errors.
    XCTAssertEqual(mode.parkedCount, 0)

    // A Document PiP popup has the standard subrole but no browser tabs.
    let meeting = FakeWindows()
    meeting.live.append(5)
    let duringCall = SingleWindowMode(backend: meeting)
    XCTAssertEqual(meeting.isStandardWindow(5), true)
    XCTAssertEqual(duringCall.focusOnly(5), 0)
    XCTAssertEqual(meeting.operations, [])
    XCTAssertEqual(duringCall.focusOnly(1), 0)
    XCTAssertEqual(duringCall.focusOnly(5), 0)
    XCTAssertEqual(meeting.operations, ["2:true"])
    XCTAssertEqual(duringCall.focusOnly(2), 0)
    XCTAssertEqual(meeting.operations, ["2:true", "2:false", "1:true"])
    XCTAssertEqual(duringCall.restore(), 0)
    XCTAssertEqual(meeting.minimized, Set([3]))
    print("PASS: picture-in-picture never parks the browser or gets parked on profile switches")

    let failed = FakeWindows()
    let retry = SingleWindowMode(backend: failed)
    XCTAssertEqual(retry.focusOnly(1), 0)
    failed.rejected = [2]
    XCTAssertEqual(retry.restore(), 1)
    failed.rejected = []
    XCTAssertEqual(retry.restore(), 0) // Keep failed restores tracked for retry.
    let chromeLike = FakeWindows()
    chromeLike.omitMinimized = true
    let retained = SingleWindowMode(backend: chromeLike)
    XCTAssertEqual(retained.focusOnly(1), 0)
    XCTAssertEqual(chromeLike.windows, [1, 4])
    XCTAssertEqual(retained.focusOnly(1), 0)
    XCTAssertEqual(retained.parkedCount, 1) // AXWindows dropping the minimized window must not lose ownership.
    XCTAssertEqual(retained.restore(), 0)
    XCTAssertEqual(chromeLike.minimized, Set([3]))
    print("PASS: single-window switching, idempotence, restore ownership, failure safety, fullscreen, closed windows, restore retry")
}
