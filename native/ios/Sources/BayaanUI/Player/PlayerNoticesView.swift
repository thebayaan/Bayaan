import BayaanCoreModels
import SwiftUI

// MARK: - Playback Failure Notice & Rewayah Switch / Fallback Toasts

/// Inline / floating toast banner matching `PlaybackFailureNotice.tsx`, `rewayahFallbackNotice.ts`,
/// `usePlayingRewayahObserver.ts`, and `MushafPlayerBar.tsx` (`audio_contract_reference.json:701-764`).
///
/// Renders:
/// - **Playback Failure Notice** (`preset: .error`, `"Couldn't play this recitation"`) with one-tap **Retry** CTA.
/// - **Rewayah Switch Toast** (`preset: .done`, `"Now reading"` / `"Showing in Hafs"`).
/// - **Saved Rewayah Fallback Notice** (`preset: .error`, `"Couldn't load {{rewayah}}"` / `"Showing Hafs instead."`).
/// - **Untracked Surah Notice** (`preset: .none`, `"Verse tracking unavailable"`).
public struct AudioNoticeToastBanner: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let notice: AudioNoticeModel
    public let onRetry: (() -> Void)?
    public let onDismiss: () -> Void

    public init(
        notice: AudioNoticeModel,
        onRetry: (() -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.notice = notice
        self.onRetry = onRetry
        self.onDismiss = onDismiss
    }

    private var iconName: String? {
        switch notice.preset {
        case .done:
            return "checkmark"
        case .error:
            return "xmark"
        case .none:
            return nil
        }
    }

    private var iconColor: Color {
        switch notice.preset {
        case .done:
            return theme.text
        case .error:
            return theme.error
        case .none:
            return theme.textSecondary
        }
    }

    static func accessibilityText(for notice: AudioNoticeModel, language: LanguageCode) -> String {
        guard let message = notice.message, !message.isEmpty else { return notice.title }
        return notice.title + (language == .ar ? "، " : ", ") + message
    }

    public var body: some View {
        // Native iOS SPIndicator / burnt top pill toast (`VISUAL_SPEC_M2_M3_M4.json:1632-1654`)
        Button {
            if notice.kind == .playbackFailure, let onRetry {
                onRetry()
            } else {
                onDismiss()
            }
        } label: {
            HStack(spacing: 10) {
                if let iconName {
                    Image(systemName: iconName)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(iconColor)
                }

                VStack(alignment: .center, spacing: 1) {
                    Text(notice.title)
                        .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(notice.preset == .error ? 2 : 1)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier(
                            notice.kind == .playbackFailure
                                ? "playback_failure_notice"
                                : "audio_notice_toast"
                        )

                    if let message = notice.message, !message.isEmpty {
                        Text(message)
                            .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(theme.text.opacity(0.08), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color.black.opacity(theme.isDarkMode ? 0.35 : 0.12), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.accessibilityText(for: notice, language: language))
        .accessibilityHint(
            notice.kind == .playbackFailure && onRetry != nil
                ? (language == .ar ? "اضغط لإعادة محاولة التشغيل" : "Tap to retry playback")
                : (language == .ar ? "اضغط للإغلاق" : "Tap to dismiss")
        )
    }
}

// MARK: - VoiceOver

/// Says a notice once, although the host of every page and sheet in the window shows it.
@MainActor
struct PlayerNoticeAnnouncer {
    static var shared = PlayerNoticeAnnouncer()

    private var saidId: String?

    /// Whether the notice on show is still to be said. Nil, when none is, lets the same one be said again.
    mutating func shouldSay(_ id: String?) -> Bool {
        guard id != saidId else { return false }
        saidId = id
        return id != nil
    }

    static func update(_ notice: AudioNoticeModel?, language: LanguageCode) {
        guard shared.shouldSay(notice?.id), let notice else { return }
        #if os(iOS)
        var text = AttributedString(AudioNoticeToastBanner.accessibilityText(for: notice, language: language))
        // Else the name of the button just tapped cuts it off.
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
        #endif
    }
}

// MARK: - Playback Failure Notice & Playing Rewayah Observer Host

/// Mountable overlay host observing Rust-emitted `player.activeNotice` & `player.playbackFailureMessage`
/// (`PlaybackFailureNotice`, `playingRewayahSwitch`, `playingRewayahFallbackToHafs`,
/// `savedRewayahFallback`, and `mushafUntrackedSurah`) with auto-dismissal and one-tap Retry.
///
/// Zero rewayah-observation logic is duplicated in Swift; Rust's `UnifiedAudioState` is the sole
/// authority for track-switch and fallback notices (`usePlayingRewayahObserver.ts` parity).
public struct PlayerNoticesOverlayHost: View {
    @Environment(\.bayaanLanguage) private var language

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol

    @State private var autoDismissTask: Task<Void, Never>?

    public init(player: BayaanAudioPlayer, engine: any BayaanEngineProtocol) {
        self.player = player
        self.engine = engine
    }

    private var displayedNotice: AudioNoticeModel? {
        if let active = player.activeNotice {
            return Self.localized(active, engine: engine, language: language)
        }
        if let failureMsg = player.playbackFailureMessage, !failureMsg.isEmpty {
            let failure = AudioNoticeModel(
                kind: .playbackFailure,
                preset: .error,
                title: "",
                message: failureMsg,
                dedupeKey: "failure|\(player.playbackFailureCounter)"
            )
            return Self.localized(failure, engine: engine, language: language)
        }
        return nil
    }

    /// Rust words its notices in English. The app words the ones it posts itself, some of them as
    /// `mushafUntrackedSurah`, so only the dedupe key tells that kind of Rust's apart.
    static func localized(
        _ notice: AudioNoticeModel,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> AudioNoticeModel {
        func text(_ key: String, en: String, ar: String, params: [TranslationParam] = []) -> String {
            BayaanPlayerStudyL10n.tWith(key, params: params, engine: engine, language: language, en: en, ar: ar)
        }
        func rewayahName(_ rewayah: RewayahId) -> String {
            BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language)
        }
        let title: String
        var message = notice.message
        switch notice.kind {
        case .playingRewayahSwitch:
            title = text("content:toasts.nowReading", en: "Now reading", ar: "الرواية الحالية")
            message = notice.rewayah.map { rewayahName($0) } ?? notice.message
        case .playingRewayahFallbackToHafs:
            title = text("content:toasts.showingInHafs", en: "Showing in Hafs", ar: "العرض برواية حفص")
        case .savedRewayahFallback:
            guard let rewayah = notice.rewayah else { return notice }
            title = text(
                "settings:mushafSettings.fallback.title",
                en: "Couldn't load {{rewayah}}",
                ar: "تعذّر تحميل رواية {{rewayah}}",
                params: [TranslationParam(key: "rewayah", value: rewayahName(rewayah))]
            )
            message = text(
                "settings:mushafSettings.rewayahNotice.showingInstead",
                en: "Showing {{rewayah}} instead.",
                ar: "تُعرض رواية {{rewayah}} بدلًا منها.",
                params: [TranslationParam(key: "rewayah", value: rewayahName(.hafs))]
            )
        case .playbackFailure:
            title = text(
                "player:playback.failedTitle",
                en: "Couldn't play this recitation",
                ar: "تعذّر تشغيل هذه التلاوة"
            )
            message = text(
                "player:playback.failedHint",
                en: "Check your internet connection and try again.",
                ar: "يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
            )
        case .mushafUntrackedSurah:
            guard notice.dedupeKey.hasPrefix("untracked|") else { return notice }
            title = text(
                "reader:playback.trackingUnavailable",
                en: "Verse tracking unavailable",
                ar: "تتبّع الآيات غير متاح"
            )
            let surah = notice.surah.flatMap { try? engine.surah(number: $0) }
            let name = surah.map { M5Formatting.surahDisplayName($0, language: language) }
                ?? text("reader:playback.surah", en: "This surah", ar: "هذه السورة")
            let params = [TranslationParam(key: "surah", value: name)]
            if notice.message?.contains("from the beginning") == true {
                message = text(
                    "reader:playback.fromBeginning",
                    en: "{{surah}} plays from the beginning without verse tracking for this reciter.",
                    ar: "تُشغّل {{surah}} من البداية دون تتبّع الآيات لهذا القارئ.",
                    params: params
                )
            } else {
                message = text(
                    "reader:playback.untracked",
                    en: "{{surah}} plays without verse highlighting for this reciter.",
                    ar: "تُشغّل {{surah}} دون تمييز الآيات لهذا القارئ.",
                    params: params
                )
            }
        }
        return AudioNoticeModel(
            kind: notice.kind,
            preset: notice.preset,
            title: title,
            message: message,
            rewayah: notice.rewayah,
            surah: notice.surah,
            dedupeKey: notice.dedupeKey
        )
    }

    public var body: some View {
        VStack(spacing: 8) {
            if let notice = displayedNotice {
                AudioNoticeToastBanner(
                    notice: notice,
                    onRetry: notice.kind == .playbackFailure && canRetryPlayback ? { retryPlayback() } : nil,
                    onDismiss: { dismissCurrentNotice() }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .allowsHitTesting(displayedNotice != nil)
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: displayedNotice?.id)
        .onAppear {
            PlayerNoticeAnnouncer.update(displayedNotice, language: language)
            scheduleAutoDismiss(for: displayedNotice, id: displayedNotice?.id)
        }
        .onChange(of: displayedNotice?.id) { _, newId in
            PlayerNoticeAnnouncer.update(displayedNotice, language: language)
            scheduleAutoDismiss(for: displayedNotice, id: newId)
        }
        .onDisappear {
            autoDismissTask?.cancel()
            autoDismissTask = nil
        }
    }

    /// A failed Mushaf session has already ended and handed playback back to the source it interrupted,
    /// so playing then would start other audio. As in RN, that notice only informs.
    var canRetryPlayback: Bool {
        player.playbackState.status == .error
    }

    /// Reloads the failed track at the position it reached.
    func retryPlayback() {
        player.dismissActiveNotice()
        player.dismissPlaybackFailure()
        guard canRetryPlayback else { return }
        player.dispatch(.play)
    }

    private func dismissCurrentNotice() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        player.dismissActiveNotice()
        player.dismissPlaybackFailure()
    }

    private func scheduleAutoDismiss(for notice: AudioNoticeModel?, id: String?) {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        guard let notice, let id else { return }
        // Errors stay visible longer so user can read & tap Retry.
        let delaySeconds: Double = notice.preset == .error ? 6.0 : 4.0
        autoDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard !Task.isCancelled else { return }
            if displayedNotice?.id == id {
                dismissCurrentNotice()
            }
        }
    }
}
