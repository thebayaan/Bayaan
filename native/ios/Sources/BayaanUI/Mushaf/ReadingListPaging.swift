import Foundation

/// Page arithmetic of the reading list: the sideways pager and the continuous vertical list.
enum ReadingListPaging {
    /// Pages to load around `page`: that page first, then outwards, the following page before the previous.
    static func wantedPages(around page: UInt16, radius: Int, totalPages: UInt16) -> [UInt16] {
        guard totalPages > 0 else { return [] }
        let center = Int(min(max(1, page), totalPages))
        var pages = [center]
        for distance in stride(from: 1, through: max(0, radius), by: 1) {
            pages.append(center + distance)
            pages.append(center - distance)
        }
        return pages.filter { $0 >= 1 && $0 <= Int(totalPages) }.map { UInt16($0) }
    }

    /// Unbroken run of loaded pages that holds `page`. The continuous list shows only such a run, so
    /// that verses are never missing between two rows.
    static func contiguousPages(around page: UInt16, loaded: Set<UInt16>) -> ClosedRange<UInt16>? {
        guard loaded.contains(page) else { return nil }
        var low = page
        var high = page
        while low > 1, loaded.contains(low - 1) { low -= 1 }
        while high < UInt16.max, loaded.contains(high + 1) { high += 1 }
        return low...high
    }

    /// Item of `page` in the left-to-right pager: page 1 is rightmost, so a swipe to the right turns forward.
    static func pagerIndex(ofPage page: UInt16, totalPages: Int) -> Int {
        let total = max(1, totalPages)
        return total - min(max(1, Int(page)), total)
    }

    static func page(atPagerIndex index: Int, totalPages: Int) -> UInt16 {
        let total = max(1, totalPages)
        return UInt16(total - min(max(0, index), total - 1))
    }

    /// Identity of a verse row in the continuous list. A verse divided over two pages has a row on both.
    static func rowID(page: UInt16, rowKey: String) -> String {
        "\(page)|\(rowKey)"
    }

    static func page(ofRowID rowID: String) -> UInt16? {
        guard let separator = rowID.firstIndex(of: "|") else { return nil }
        return UInt16(rowID[..<separator])
    }

    /// Page the reader has scrolled to, when it differs from the reader's current page. While a jump
    /// is being carried out the rows passing by are not where the reader is.
    static func pageToReport(topRowID: String?, currentPage: UInt16, isPositioning: Bool) -> UInt16? {
        guard !isPositioning, let topRowID, let page = page(ofRowID: topRowID), page != currentPage else {
            return nil
        }
        return page
    }
}
