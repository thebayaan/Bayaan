import BayaanCoreModels
import Foundation

/// One stay in the reader (`components/mushaf/main.tsx`, "Analytics: mushaf page tracking").
struct MushafReadingAnalytics: Sendable {
    struct Page: Equatable, Sendable {
        let number: Int
        let surahId: Int
        let juzNumber: Int
    }

    /// A page shown this long counts as read.
    static let readAfterMs = 15_000

    private let openedMs: Int64
    private var page: Page
    private var shownMs: Int64
    /// RN counts from 1 and adds the first page too, so this is one more than the pages opened.
    private var pagesOpened = 1
    private var pagesRead = 0

    init(page: Page, nowMs: Int64) {
        openedMs = nowMs
        self.page = page
        shownMs = nowMs
        pagesOpened += 1
    }

    var openedEvent: BayaanAnalyticsEvent {
        .mushafPageOpened(pageNumber: page.number, surahId: page.surahId, juzNumber: page.juzNumber)
    }

    mutating func show(_ next: Page, nowMs: Int64) -> BayaanAnalyticsEvent? {
        guard next.number != page.number else { return nil }
        page = next
        shownMs = nowMs
        pagesOpened += 1
        return openedEvent
    }

    /// The current page stayed for `readAfterMs`.
    mutating func pageRead(nowMs: Int64) -> BayaanAnalyticsEvent {
        pagesRead += 1
        return .mushafPageRead(pageNumber: page.number, durationMs: Int(nowMs - shownMs), surahId: page.surahId)
    }

    func ended(nowMs: Int64) -> BayaanAnalyticsEvent {
        .mushafSessionEnded(pagesOpened: pagesOpened, pagesRead: pagesRead, totalDurationMs: Int(nowMs - openedMs))
    }
}

/// Runs the reading session of one window and its page-read timer.
@MainActor
final class MushafReadingSession {
    private var reading: MushafReadingAnalytics?
    private var readTimer: Task<Void, Never>?

    /// - Parameter page: `nil` while the reader is closed.
    func show(_ page: MushafReadingAnalytics.Page?) {
        guard let page else {
            readTimer?.cancel()
            if let reading {
                BayaanAnalytics.track(reading.ended(nowMs: Self.nowMs()))
            }
            reading = nil
            return
        }
        if reading == nil {
            let opened = MushafReadingAnalytics(page: page, nowMs: Self.nowMs())
            reading = opened
            BayaanAnalytics.track(opened.openedEvent)
        } else if let event = reading?.show(page, nowMs: Self.nowMs()) {
            BayaanAnalytics.track(event)
        } else {
            return
        }
        readTimer?.cancel()
        readTimer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(MushafReadingAnalytics.readAfterMs))
            guard !Task.isCancelled, let self, let event = self.reading?.pageRead(nowMs: Self.nowMs()) else { return }
            BayaanAnalytics.track(event)
            // Read today, whether or not analytics may be sent.
            BayaanReminders.current?.noteActivity()
        }
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
