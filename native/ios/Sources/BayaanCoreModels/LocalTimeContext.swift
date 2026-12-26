import Foundation

/// Deterministic local wall-clock time context bridged 1:1 to Rust `FfiLocalTimeContext`.
///
/// Passed from iOS `Calendar` / `TimeZone` so Rust evaluates Friday Al-Kahf,
/// Bedtime Al-Mulk, Morning/Evening Adhkar windows, and daily streak rollovers
/// deterministically with zero platform clock calls inside Rust.
///
/// `localWeekday` follows Gregorian `Calendar.component(.weekday)` numbering:
/// `1 = Sun .. 7 = Sat`.
public struct LocalTimeContext: Hashable, Codable, Sendable {
    public let nowUnixMs: Int64
    public let localYmd: String
    public let localHour: UInt8
    public let localWeekday: UInt8
    public let tzOffsetMinutes: Int32

    public init(
        nowUnixMs: Int64,
        localYmd: String,
        localHour: UInt8,
        localWeekday: UInt8,
        tzOffsetMinutes: Int32
    ) {
        self.nowUnixMs = nowUnixMs
        self.localYmd = localYmd
        self.localHour = localHour
        self.localWeekday = localWeekday
        self.tzOffsetMinutes = tzOffsetMinutes
    }

    /// Captures the local wall-clock context for `date` in `timeZone` using the Gregorian calendar.
    public static func now(
        date: Date = Date(),
        timeZone: TimeZone = .current
    ) -> LocalTimeContext {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let hour = UInt8(max(0, min(23, comps.hour ?? 0)))
        let weekday = UInt8(max(1, min(7, comps.weekday ?? 1)))
        let ymd = String(format: "%04d-%02d-%02d", year, month, day)
        let tzOffsetMinutes = Int32(timeZone.secondsFromGMT(for: date) / 60)
        let unixMs = Int64((date.timeIntervalSince1970 * 1000.0).rounded())
        return LocalTimeContext(
            nowUnixMs: unixMs,
            localYmd: ymd,
            localHour: hour,
            localWeekday: weekday,
            tzOffsetMinutes: tzOffsetMinutes
        )
    }
}
