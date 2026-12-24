import Foundation
import ChromeSpacesCore

func checkProfilePagination() {
    var rail = SidebarWidth()
    for _ in 0..<10 {
        for sample: CGFloat in [56, 64, 104, 143, 199, 233, 240] {
            assert(rail.observe(sample) < 100, "Partial page during unfold")
        }
        assert(rail.observe(240) == 240)
        for sample: CGFloat in [222, 189, 120, 72, 56] {
            assert(rail.observe(sample) < 100, "Overflow during fold")
        }
    }
    for width in 84...600 {
        for count in 1...40 {
            let layout = ProfileRowLayout(width: CGFloat(width), count: count)
            assert(layout.scrolls == (count * 30 > width - 8))
            assert(layout.cellWidth >= 30 && layout.cellWidth <= 40)
            assert(layout.cellWidth * CGFloat(layout.visibleCount) <= CGFloat(width - 8))
            assert(layout.visibleCount == min(count, (width - 8) / 30))
        }
    }
    let expanded = ProfileRowLayout(width: 224, count: 6)
    assert(!expanded.scrolls && expanded.cellWidth == 36)
    print("PASS: repeated folds, all six avatars at 224pt, scroll only for overflow")
}
