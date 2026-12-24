import Foundation

public struct ProfileRowLayout {
    public let cellWidth: CGFloat
    public let scrolls: Bool
    public let visibleCount: Int

    public init(width: CGFloat, count: Int) {
        let available = max(0, width - 8) // inset the buttons from both capsule ends
        visibleCount = min(count, max(1, Int(available / 30)))
        cellWidth = max(30, min(40, floor(available / CGFloat(max(1, visibleCount)))))
        scrolls = count > visibleCount
    }
}

/// Chrome animates the rail through several widths without resizing the window.
public struct SidebarWidth {
    public private(set) var width: CGFloat = 56
    private var previous: CGFloat?
    public init() {}

    public mutating func observe(_ sample: CGFloat) -> CGFloat {
        defer { previous = sample }
        // Keep one avatar during motion, then reveal whole cells at the settled width.
        if sample < 100 || sample == previous {
            width = sample
        } else if sample < width {
            width = 56
        }
        return width
    }
}
