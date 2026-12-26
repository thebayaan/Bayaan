/// A line the Mushaf says about a take: its locale key and the text it falls back to.
struct HifzReaderNotice: Equatable, Sendable {
    let key: String
    let en: String
    let ar: String

    static let micOff = HifzReaderNotice(
        key: "reader:recitation.micPermission",
        en: "Allow microphone access for Bayaan in Settings to recite.",
        ar: "اسمح لبيان باستخدام الميكروفون من الإعدادات لتتمكن من التلاوة."
    )

    static let micSilent = HifzReaderNotice(
        key: "reader:recitation.errorMicSilent",
        en: "The microphone stopped. Tap the mic to start again.",
        ar: "توقف الميكروفون. اضغط على الميكروفون للبدء من جديد."
    )

    static let interrupted = HifzReaderNotice(
        key: "reader:recitation.errorInterruption",
        en: "Recitation stopped because another app used audio.",
        ar: "توقفت المتابعة لأن تطبيقًا آخر استخدم الصوت."
    )

    /// What to say after a take that ended for `reason`, or `nil` for a stop that needs no word
    /// (`STOP_ERRORS` in `services/recitation/RecitationTrackingService.ts`).
    static func afterStop(_ reason: HifzStopReason) -> HifzReaderNotice? {
        switch reason {
        case .micSilent: micSilent
        case .interruption: interrupted
        case .user, .completed, .notFound, .background, .superseded, .modelRemoved, .mushafClosed: nil
        }
    }
}
