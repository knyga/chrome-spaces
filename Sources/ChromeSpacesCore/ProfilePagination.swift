import Foundation

public struct ProfileRowLayout {
    public let cellWidth: CGFloat
    public let scrolls: Bool

    public init(width: CGFloat, count: Int) {
        cellWidth = max(30, min(40, floor(width / CGFloat(max(1, count)))))
        scrolls = cellWidth * CGFloat(count) > width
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
