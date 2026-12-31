import BayaanCoreModels
import SwiftUI

/// The time picker's dates and locale (`reminderTime.ts`).
enum ReminderClock {
    /// A time on a day in mid January, which no time zone skips an hour of.
    static func date(minutes: UInt16, calendar: Calendar = .current) -> Date {
        let day = Date(timeIntervalSinceReferenceDate: 14 * 86_400 + 43_200)
        return calendar.date(
            bySettingHour: Int(minutes) / 60,
            minute: Int(minutes) % 60,
            second: 0,
            of: day
        ) ?? day
    }

    static func minutes(of date: Date, calendar: Calendar = .current) -> UInt16 {
        UInt16(calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date))
    }

    /// The app language's wording with the phone's 12 or 24 hour clock.
    static func locale(
        language: LanguageCode,
        hourCycle: Locale.HourCycle = Locale.autoupdatingCurrent.hourCycle
    ) -> Locale {
        var components = Locale.Components(identifier: language == .en ? "en_US" : language.rawValue)
        components.hourCycle = hourCycle
        return Locale(components: components)
    }
}

/// `app/(tabs)/(d.settings)/reminders.tsx` with `components/reminders/ReminderSettingsList.tsx`: the daily
/// reading reminder, Surat Al-Kahf on Fridays, and what to do when the phone does not allow notifications.
/// The React Native footnote about Quran ID is left out: the choices do not sync here.
public struct RemindersSettingsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @Bindable public var settingsStore: AppSettingsStore
    public let hideBackButtonInSplit: Bool
    @State private var reminders: BayaanReminders

    public init(
        settingsStore: AppSettingsStore,
        reminders: BayaanReminders? = nil,
        hideBackButtonInSplit: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.hideBackButtonInSplit = hideBackButtonInSplit
        self._reminders = State(
            initialValue: reminders ?? BayaanReminders.current ?? BayaanReminders(engine: settingsStore.engine)
        )
    }

    public var body: some View {
        let title = string("settings:layout.reminders", en: "Reminders", ar: "التذكيرات")

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                description(
                    string(
                        "settings:reminders.subtitle",
                        en: "Gentle reminders to spend time with the Quran. Nothing else is ever sent.",
                        ar: "تذكيرات لطيفة لتخصيص وقت للقرآن. لن يُرسَل إليك أي شيء آخر."
                    ),
                    size: 11.5,
                    lineHeight: 18
                )
                .padding(.bottom, BayaanScale.ms(24))

                if reminders.showsPermissionNotice {
                    permissionNotice
                        .padding(.bottom, BayaanScale.ms(8))
                }
                reminderCard(
                    .daily,
                    title: string("settings:reminders.daily.title", en: "Daily reading", ar: "القراءة اليومية"),
                    about: string(
                        "settings:reminders.daily.description",
                        en: "Skipped on days you've already read or listened.",
                        ar: "لا يصلك التذكير في يوم قرأت فيه أو استمعت."
                    ),
                    timeLabel: string("settings:reminders.time", en: "Time", ar: "الوقت")
                )
                .padding(.bottom, BayaanScale.ms(8))
                reminderCard(
                    .kahf,
                    title: string(
                        "settings:reminders.kahf.title",
                        en: "Surat Al-Kahf on Fridays",
                        ar: "سورة الكهف يوم الجمعة"
                    ),
                    about: string(
                        "settings:reminders.kahf.description",
                        en: "A reminder to read Al-Kahf each Friday.",
                        ar: "تذكير بقراءة سورة الكهف كل جمعة."
                    ),
                    timeLabel: string("settings:reminders.fridayTime", en: "Friday at", ar: "يوم الجمعة الساعة")
                )
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, BayaanScale.ms(12))
            .padding(.bottom, BayaanScale.ms(160))
            .settingsPageColumnCap()
        }
        .background(theme.background.ignoresSafeArea())
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .task { await reminders.refresh() }
        // The person may have changed it in the phone's Settings.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await reminders.refresh() }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_reminders")
    }

    private func reminderCard(
        _ kind: ReminderKindModel,
        title: String,
        about: String,
        timeLabel: String
    ) -> some View {
        let enabled = reminders.preferences.isEnabled(kind)
        return card {
            VStack(spacing: 0) {
                HStack(spacing: BayaanScale.ms(12)) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        heading(title)
                        description(about, size: 11.5, lineHeight: 17)
                    }
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { reminders.preferences.isEnabled(kind) },
                            set: { reminders.setEnabled($0, for: kind) }
                        )
                    )
                    .labelsHidden()
                    .tint(theme.text.opacity(0.65))
                    .scaleEffect(0.80, anchor: .center)
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("reminders_\(kind.rawValue)_switch")
                }

                if enabled {
                    Rectangle()
                        .fill(theme.text.opacity(0.06))
                        .frame(height: 1)
                        .padding(.vertical, BayaanScale.ms(12))
                    timeRow(kind, title: title, label: timeLabel)
                }
            }
        }
    }

    private func timeRow(_ kind: ReminderKindModel, title: String, label: String) -> some View {
        HStack(spacing: BayaanScale.ms(12)) {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: settingsStore.language))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            DatePicker(
                label,
                selection: Binding(
                    get: { ReminderClock.date(minutes: reminders.preferences.minutes(kind)) },
                    set: { reminders.setMinutes(ReminderClock.minutes(of: $0), for: kind) }
                ),
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            .tint(theme.text)
            .environment(\.locale, ReminderClock.locale(language: settingsStore.language))
            .accessibilityLabel("\(title), \(label)")
            .accessibilityIdentifier("reminders_\(kind.rawValue)_time")
        }
    }

    private var permissionNotice: some View {
        let appName = settingsStore.engine.settingsAboutMetadata().appName
        let isBlocked = reminders.permission == .blocked
        let offTitle = settingsStore.translateWithLocalized(
            "settings:reminders.permission.offTitle",
            params: [TranslationParam(key: "appName", value: appName)],
            fallback: settingsStore.language == .ar
                ? "الإشعارات متوقفة لتطبيق \(appName)"
                : "Notifications are off for \(appName)"
        )
        let buttonTitle = isBlocked
            ? string("settings:reminders.permission.openSettings", en: "Open Settings", ar: "فتح الإعدادات")
            : string("settings:reminders.permission.allow", en: "Allow notifications", ar: "السماح بالإشعارات")
        return card {
            HStack(alignment: .top, spacing: BayaanScale.ms(12)) {
                SettingsVectorIconView(.featherBellOff, size: BayaanScale.ms(18), color: theme.text)
                    .padding(.top, BayaanScale.ms(2))

                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    heading(offTitle)
                    description(
                        string(
                            "settings:reminders.permission.offDescription",
                            en: "Your reminders won't appear on this phone until notifications are allowed.",
                            ar: "لن تظهر تذكيراتك على هذا الهاتف حتى تسمح بالإشعارات."
                        ),
                        size: 11.5,
                        lineHeight: 17
                    )
                    Button {
                        allowNotifications(isBlocked: isBlocked)
                    } label: {
                        Text(buttonTitle)
                            .font(BayaanFont.ui(
                                size: BayaanScale.ms(12.5),
                                weight: .semibold,
                                language: settingsStore.language
                            ))
                            .foregroundStyle(theme.text)
                            .padding(.horizontal, BayaanScale.ms(12))
                            .padding(.vertical, BayaanScale.ms(7))
                            .background(
                                theme.text.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, BayaanScale.ms(8))
                    .accessibilityIdentifier("reminders_permission_button")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reminders_permission")
    }

    /// The system asks only once; after a refusal only the phone's Settings can allow them.
    private func allowNotifications(isBlocked: Bool) {
        if isBlocked {
            SettingsExternalLinkOpener.openSystemAppSettings(openURL: openURL)
            return
        }
        Task { await reminders.askForPermission() }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
        return content()
            .padding(BayaanScale.ms(14))
            .background(theme.text.opacity(0.04), in: shape)
            .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: settingsStore.language))
            .foregroundStyle(theme.text.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func description(_ text: String, size: CGFloat, lineHeight: CGFloat) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(size), weight: .regular, language: settingsStore.language))
            .lineSpacing(BayaanLineHeight.spacing(
                targetLineHeight: BayaanScale.ms(lineHeight),
                fontSize: BayaanScale.ms(size),
                weight: .regular,
                language: settingsStore.language
            ))
            .foregroundStyle(theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func string(_ key: String, en: String, ar: String) -> String {
        settingsStore.translateLocalized(key, fallback: settingsStore.language == .ar ? ar : en)
    }
}
