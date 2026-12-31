// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
import UserNotifications
import XCTest

@testable import BayaanUI

/// Stands in for the system's notification center.
private actor FakeReminderCenter: ReminderNotificationCenter {
    private var current: ReminderPermission
    private let answer: ReminderPermission
    private(set) var prompts = 0
    private(set) var pending: [String]
    private(set) var added: [ReminderNotificationModel] = []

    init(permission: ReminderPermission = .granted, answer: ReminderPermission = .granted, pending: [String] = []) {
        current = permission
        self.answer = answer
        self.pending = pending
    }

    func permission() -> ReminderPermission { current }

    func requestPermission() {
        prompts += 1
        current = answer
    }

    func pendingIdentifiers() -> [String] { pending }

    func removePending(_ identifiers: [String]) {
        pending.removeAll { identifiers.contains($0) }
        added.removeAll { identifiers.contains($0.identifier) }
    }

    func add(_ reminder: ReminderNotificationModel) throws {
        pending.append(reminder.identifier)
        added.append(reminder)
    }

    func scheduled(_ kind: ReminderKindModel) -> [ReminderNotificationModel] {
        added.filter { $0.kind == kind }
    }
}

/// Monday 5 January 2026, 08:00 UTC.
private let mondayMorning = Date(timeIntervalSince1970: 1_767_600_000)

/// The reminders against the Rust planner (`reminderScheduler.ts`, `ReminderSettingsList.tsx`).
@MainActor
final class ParityReminderTests: XCTestCase {
    private func makeReminders(
        _ center: FakeReminderCenter,
        engine: UniFfiBayaanEngine? = nil
    ) throws -> BayaanReminders {
        let opened = try engine ?? UniFfiBayaanEngine.inMemory()
        return BayaanReminders(
            engine: opened,
            center: center,
            now: { mondayMorning },
            timeZone: { TimeZone(secondsFromGMT: 0) ?? .current }
        )
    }

    func testSettingsListRemindersAfterTranslations() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let sections = SettingsHubCatalog.sections(engine: engine)
        XCTAssertEqual(sections.first?.items.map(\.id), ["mushafSettings", "translations", "reminders"])
    }

    func testAllOffClearsWhatTheOldAppScheduledAndNothingElse() async throws {
        let center = FakeReminderCenter(pending: ["bayaan-reminder:daily:2026-01-05", "another"])
        let reminders = try makeReminders(center)
        XCTAssertEqual(reminders.preferences, ReminderPreferencesModel())

        await reminders.sync().value

        let pending = await center.pending
        XCTAssertEqual(pending, ["another"])
        let prompts = await center.prompts
        XCTAssertEqual(prompts, 0)
    }

    func testTheOldAppsRemindersStayWhileItsDataIsLeftOutAndNothingIsChosen() async throws {
        let old = "bayaan-reminder:daily:2026-01-05"
        let center = FakeReminderCenter(pending: [old, "another"])
        let reminders = BayaanReminders(
            engine: try UniFfiBayaanEngine.inMemory(),
            center: center,
            now: { mondayMorning },
            timeZone: { TimeZone(secondsFromGMT: 0) ?? .current },
            oldDataIsLeftOut: { true }
        )

        await reminders.sync().value
        var pending = await center.pending
        XCTAssertEqual(pending, [old, "another"])

        // A choice made here takes their place, also the choice to have none.
        await reminders.setEnabled(true, for: .kahf).value
        await reminders.setEnabled(false, for: .kahf).value
        pending = await center.pending
        XCTAssertEqual(pending, ["another"])
    }

    func testATimePassedInTheRepeatedHourIsNotSetAgain() async throws {
        let center = FakeReminderCenter()
        // 1 November 2026, 06:10 UTC: 1:10 AM in New York for the second time. 1:30 AM has passed once.
        let secondPass = Date(timeIntervalSince1970: 1_793_513_400)
        let reminders = BayaanReminders(
            engine: try UniFfiBayaanEngine.inMemory(),
            center: center,
            now: { secondPass },
            timeZone: { TimeZone(identifier: "America/New_York") ?? .current }
        )

        await reminders.setMinutes(90, for: .daily).value
        await reminders.setEnabled(true, for: .daily).value

        let daily = await center.scheduled(.daily)
        XCTAssertEqual(daily.first?.identifier, "bayaan-reminder:daily:2026-11-02")
        XCTAssertEqual(daily.count, 29)
    }

    func testTheRepeatSheetOffersAQuarterSpeedForTheReaderOnly() {
        let main = BayaanPlaybackConstants.playbackSpeeds
        XCTAssertEqual(VerseRepeatStudioSheet.speedOptions(forReader: false, mainPresets: main), main)
        XCTAssertEqual(VerseRepeatStudioSheet.speedOptions(forReader: false, mainPresets: []), main)
        XCTAssertEqual(VerseRepeatStudioSheet.speedOptions(forReader: true, mainPresets: main).first, 0.25)
    }

    func testBothRemindersScheduleThirtyDaysAndFiveFridays() async throws {
        let center = FakeReminderCenter(pending: ["bayaan-reminder:daily:2026-01-05"])
        let reminders = try makeReminders(center)

        await reminders.setEnabled(true, for: .daily).value
        await reminders.setEnabled(true, for: .kahf).value

        let daily = await center.scheduled(.daily)
        XCTAssertEqual(daily.count, 30)
        XCTAssertEqual(daily.first?.identifier, "bayaan-reminder:daily:2026-01-05")
        XCTAssertEqual(daily.first?.hour, 20)
        XCTAssertEqual(daily.first?.title, "Time with the Quran")
        let fridays = await center.scheduled(.kahf)
        XCTAssertEqual(fridays.count, 5)
        XCTAssertEqual(fridays.first?.identifier, "bayaan-reminder:kahf:2026-01-09")
        XCTAssertEqual(fridays.first?.hour, 10)
        let pending = await center.pending
        XCTAssertEqual(pending.count, 35)
        let prompts = await center.prompts
        XCTAssertEqual(prompts, 0, "Notifications were allowed already")
    }

    func testARefusalKeepsTheChoiceAndSchedulesNothing() async throws {
        let center = FakeReminderCenter(
            permission: .undetermined,
            answer: .blocked,
            pending: ["bayaan-reminder:kahf:2026-01-09"]
        )
        let reminders = try makeReminders(center)

        await reminders.setEnabled(true, for: .kahf).value
        await reminders.setEnabled(true, for: .daily).value

        XCTAssertTrue(reminders.preferences.kahfEnabled)
        XCTAssertTrue(reminders.preferences.dailyEnabled)
        XCTAssertEqual(reminders.permission, .blocked)
        XCTAssertTrue(reminders.showsPermissionNotice)
        let prompts = await center.prompts
        XCTAssertEqual(prompts, 1)
        let pending = await center.pending
        XCTAssertEqual(pending, [])
    }

    func testReadingDropsTodaysDailyReminderOnce() async throws {
        let center = FakeReminderCenter()
        let reminders = try makeReminders(center)
        await reminders.setEnabled(true, for: .daily).value

        let replanned = reminders.noteActivity()
        XCTAssertNotNil(replanned)
        await replanned?.value

        let daily = await center.scheduled(.daily)
        XCTAssertEqual(daily.count, 29)
        XCTAssertEqual(daily.first?.identifier, "bayaan-reminder:daily:2026-01-06")
        XCTAssertNil(reminders.noteActivity(), "The day counts once")
    }

    func testANewTimeReplacesWhatWasScheduled() async throws {
        let center = FakeReminderCenter()
        let reminders = try makeReminders(center)
        await reminders.setEnabled(true, for: .daily).value

        await reminders.setMinutes(7 * 60 + 30, for: .daily).value

        // Half past seven has passed today.
        let daily = await center.scheduled(.daily)
        XCTAssertEqual(daily.count, 29)
        XCTAssertTrue(daily.allSatisfy { $0.hour == 7 && $0.minute == 30 })
        let pending = await center.pending
        XCTAssertEqual(pending.count, 29)
    }

    func testATapOpensWhatTheReactNativeAppOpens() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let reminders = try makeReminders(FakeReminderCenter(), engine: engine)

        let kahf = try XCTUnwrap(reminders.link(forReminder: "bayaan-reminder:kahf:2026-01-09"))
        let daily = try XCTUnwrap(reminders.link(forReminder: "bayaan-reminder:daily:2026-01-05"))
        XCTAssertNil(reminders.link(forReminder: "another"))

        for isInitial in [true, false] {
            XCTAssertEqual(
                BayaanDeepLinkRouter.parse(kahf, engine: engine, isInitial: isInitial),
                .quran(surah: 18, ayah: nil)
            )
            // Nothing was read yet.
            XCTAssertEqual(
                BayaanDeepLinkRouter.parse(daily, engine: engine, isInitial: isInitial),
                .quran(surah: 1, ayah: nil)
            )
        }
    }

    func testATapWaitsUntilTheAppCanOpenIt() {
        let inbox = ReminderTapInbox()
        var opened: [String] = []

        inbox.receive("bayaan-reminder:daily:2026-01-05")
        inbox.attach { opened.append($0) }
        inbox.receive("bayaan-reminder:kahf:2026-01-09")

        XCTAssertEqual(opened, ["bayaan-reminder:daily:2026-01-05", "bayaan-reminder:kahf:2026-01-09"])
    }

    func testOnlyATapOnAReminderOpensItAndNoneShowsOverTheApp() {
        let reminder = "bayaan-reminder:daily:2026-01-05"
        XCTAssertTrue(ReminderNotificationDelegate.isReminderTap(
            identifier: reminder,
            actionIdentifier: UNNotificationDefaultActionIdentifier
        ))
        XCTAssertFalse(ReminderNotificationDelegate.isReminderTap(
            identifier: reminder,
            actionIdentifier: UNNotificationDismissActionIdentifier
        ))
        XCTAssertFalse(ReminderNotificationDelegate.isReminderTap(
            identifier: "another",
            actionIdentifier: UNNotificationDefaultActionIdentifier
        ))
        XCTAssertEqual(ReminderNotificationDelegate.presentation(for: reminder), [])
    }

    func testTheRequestNamesAGregorianDateAndTime() throws {
        let request = SystemReminderNotificationCenter.request(for: ReminderNotificationModel(
            kind: .daily,
            identifier: "bayaan-reminder:daily:2026-01-05",
            year: 2026,
            month: 1,
            day: 5,
            hour: 20,
            minute: 15,
            title: "Title",
            body: "Body"
        ))

        XCTAssertEqual(request.identifier, "bayaan-reminder:daily:2026-01-05")
        XCTAssertEqual(request.content.title, "Title")
        XCTAssertEqual(request.content.body, "Body")
        XCTAssertNotNil(request.content.sound)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        let time = trigger.dateComponents
        XCTAssertEqual(time.calendar?.identifier, .gregorian)
        XCTAssertEqual([time.year, time.month, time.day, time.hour, time.minute], [2026, 1, 5, 20, 15])
    }

    func testPermissionAsTheReactNativeAppReadsIt() {
        XCTAssertEqual(SystemReminderNotificationCenter.permission(for: .notDetermined), .undetermined)
        XCTAssertEqual(SystemReminderNotificationCenter.permission(for: .authorized), .granted)
        XCTAssertEqual(SystemReminderNotificationCenter.permission(for: .provisional), .granted)
        XCTAssertEqual(SystemReminderNotificationCenter.permission(for: .denied), .blocked)
    }

    func testThePickerKeepsTheMinutesAndThePhonesClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 3 * 3600))
        for minutes: UInt16 in [0, 450, 1200, 1439] {
            let date = ReminderClock.date(minutes: minutes, calendar: calendar)
            XCTAssertEqual(ReminderClock.minutes(of: date, calendar: calendar), minutes)
        }
        let locale = ReminderClock.locale(language: .ar, hourCycle: .zeroToTwentyThree)
        XCTAssertEqual(locale.language.languageCode?.identifier, "ar")
        XCTAssertEqual(locale.hourCycle, .zeroToTwentyThree)
    }
}
