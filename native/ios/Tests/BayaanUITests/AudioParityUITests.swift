import UIKit
import XCTest

/// End-to-end Milestone 4 Audio & Player UI Parity test suite runnable on BOTH
/// `Bayaan iPhone 17 Pro` AND `Bayaan iPad Pro`:
/// 1. Mini-Player (phone floating/accessory capsule) & iPad Docked Player: play/pause, next,
///    LTR transport ordering, tap-to-expand Full Player, and dismiss/close semantics.
/// 2. Native `PlaybackSpeedMenu` & `SleepTimerMenu` (`ListeningMenus.swift`) + `PlaybackSpeedSheet`
///    and `SleepTimerSheet` (countdown + End of Surah + Turn Off).
/// 3. 7-Track `AmbientMixerSheet` / iPad Popover (`rain..wind`, None, volume sliders, `pauseWithMain` toggle).
/// 4. Repeat cycle, `OptionsMenuView` (iPad native `UIMenu` / phone `PlayerOptionsSheet` + Surah Info),
///    `VerseRepeatStudioSheet` (Single Verse / A-B Range / finite & infinite loop), and `QueueSheet` /
///    inline `PlayerQueueListView` (`Repeat`, `Shuffle`, `Clear Up Next`, Now Playing & Up Next).
/// 5. Follow-Along `PlayerQuranView` display options (`Translation`, `Word by Word`, Arabic size)
///    and Word tap opening Word Study (`verse_actions_sheet`).
@MainActor
final class AudioParityUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private func launchApp(startTab: String = "home", extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartTab", startTab] + extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "Bayaan must reach foreground.")
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15), "Primary window must exist.")
        return app
    }

    /// Starts a live 114-surah multi-track queue cleanly via `PlayerReciterSwitcherSheet`
    /// (also verifying reciter search + rewayah selection end-to-end) and collapses back to the
    /// root shell so `MiniPlayerView` (iPhone) or `TabletDockedPlayer` (iPad) can be tested directly.
    private func startMultiTrackPlaybackAndCollapseToMiniPlayer(in app: XCUIApplication) {
        let switcherBtn = app.buttons["player_reciter_switcher_button"]
        XCTAssertTrue(
            switcherBtn.waitForExistence(timeout: 12),
            "FullPlayerView must expose Reciter/Rewayah switcher button."
        )
        switcherBtn.tap()

        let searchField = app.textFields["reciter_switcher_search"]
        XCTAssertTrue(
            searchField.waitForExistence(timeout: 8),
            "PlayerReciterSwitcherSheet must expose reciter search field."
        )
        searchField.tap()
        searchField.typeText("Zaki")

        let streamPredicate = NSPredicate(format: "identifier BEGINSWITH 'reciter_switcher_stream_'")
        let streamBtn = app.buttons.matching(streamPredicate).firstMatch
        XCTAssertTrue(
            streamBtn.waitForExistence(timeout: 8),
            "Searching 'Zaki' must render a selectable Rewayah stream chip."
        )
        streamBtn.tap()

        // Collapse Full Player back to root shell so MiniPlayer / TabletDockedPlayer surfaces
        let closeBtn = app.buttons["player_close_button"]
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 8))
        closeBtn.tap()
    }

    /// Expands the Full Player after starting playback (tapping MiniPlayer on iPhone or Docked Player on iPad).
    private func expandFullPlayerAfterPlaybackStart(in app: XCUIApplication) {
        if isPad {
            let fallback = app.buttons["tablet_docked_expand_button"]
            if fallback.waitForExistence(timeout: 3) {
                fallback.tap()
            } else {
                // TabletDockedPlayer sits at the bottom of the leading sidebar rail once playback starts.
                let dockedPredicate = NSPredicate { obj, _ in
                    guard let el = obj as? XCUIElement else { return false }
                    return el.exists && el.frame.maxX <= 280 && el.frame.minY >= 580 && el.frame.height >= 40
                }
                let deadline = Date().addingTimeInterval(10)
                var tapped = false
                while Date() < deadline && !tapped {
                    let candidates = app.buttons.allElementsBoundByIndex.filter { dockedPredicate.evaluate(with: $0) }
                    if let bottomMost = candidates.max(by: { $0.frame.minY < $1.frame.minY }) {
                        bottomMost.tap()
                        tapped = true
                        break
                    }
                    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
                }
                XCTAssertTrue(tapped, "Expected docked player button at bottom of iPad sidebar rail.")
            }
            XCTAssertTrue(
                app.buttons["player_close_button"].waitForExistence(timeout: 10)
                    || app.buttons["tablet_pane_queue"].waitForExistence(timeout: 10),
                "Tapping iPad docked player must open TabletPlayerLayout."
            )
        } else {
            let miniExpand = app.buttons["mini_player_expand_button"]
            XCTAssertTrue(
                miniExpand.waitForExistence(timeout: 12),
                "MiniPlayer must appear after starting playback on iPhone."
            )
            miniExpand.tap()
            XCTAssertTrue(
                app.buttons["player_close_button"].waitForExistence(timeout: 10),
                "Tapping MiniPlayer must expand FullPlayerView."
            )
        }
    }

    @discardableResult
    private func scrollToElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        preferredScrollViewId: String? = nil,
        maxSwipes: Int = 5
    ) -> Bool {
        if element.exists && element.isHittable { return true }
        let preferred = preferredScrollViewId.map { app.scrollViews[$0] }
        let scroll: XCUIElement = {
            if let preferred, preferred.exists { return preferred }
            return app.scrollViews.allElementsBoundByIndex.max(by: { $0.frame.height < $1.frame.height })
                ?? app.scrollViews.firstMatch
        }()
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            if scroll.exists {
                scroll.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        return element.exists
    }

    private func dismissPresentedSheetOrPopover(in app: XCUIApplication) {
        if isPad {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).tap()
        } else {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        }
        if !app.buttons["player_close_button"].waitForExistence(timeout: 3) {
            app.swipeDown()
        }
    }

    // MARK: - 1. Mini-Player / Docked Player, LTR Transport Controls, Expand & Close

    func testMiniPlayerTransportExpandAndDismiss() throws {
        let app = launchApp(startTab: "player")
        startMultiTrackPlaybackAndCollapseToMiniPlayer(in: app)

        if !isPad {
            // Exact origin/develop MiniPlayer (`develop-ref/components/player/v2/MiniPlayer/index.tsx:76-133`
            // & `FloatingPlayer/index.tsx:123-179`): strictly 2 hit targets — leading expand body and
            // trailing single Play/Pause button (zero X close button, zero Next button).
            let expandBtn = app.buttons["mini_player_expand_button"]
            let playPauseBtn = app.buttons["mini_player_play_pause_button"]

            XCTAssertTrue(expandBtn.waitForExistence(timeout: 12), "MiniPlayer body must appear after starting playback.")
            XCTAssertTrue(playPauseBtn.waitForExistence(timeout: 6), "MiniPlayer Play/Pause button must be individually focusable.")

            // Verify LTR layout order on MiniPlayer (expand body left of Play/Pause)
            XCTAssertLessThan(
                expandBtn.frame.minX,
                playPauseBtn.frame.minX,
                "MiniPlayer expand body must sit to the left of Play/Pause (LTR-preserved)."
            )

            // Interact with Play/Pause directly on MiniPlayer
            if playPauseBtn.isEnabled {
                playPauseBtn.tap()
            }

            // Expand into Full Player
            expandBtn.tap()
        } else {
            expandFullPlayerAfterPlaybackStart(in: app)
        }

        // Verify Full Player / TabletPlayerLayout LTR 5-button transport row
        let seekBack = app.buttons["player_seek_back_15"]
        let prevBtn = app.buttons["player_prev_button"]
        let playBtn = app.buttons["player_play_pause_button"]
        let nextFullBtn = app.buttons["player_next_button"]
        let seekFwd = app.buttons["player_seek_forward_15"]

        XCTAssertTrue(seekBack.waitForExistence(timeout: 10), "Expected -15s transport button.")
        XCTAssertTrue(prevBtn.exists, "Expected Previous track button.")
        XCTAssertTrue(playBtn.exists, "Expected Play/Pause button.")
        XCTAssertTrue(nextFullBtn.exists, "Expected Next track button.")
        XCTAssertTrue(seekFwd.exists, "Expected +15s transport button.")

        XCTAssertLessThan(seekBack.frame.minX, prevBtn.frame.minX, "Transport must remain strictly LTR (-15s < Prev).")
        XCTAssertLessThan(prevBtn.frame.minX, playBtn.frame.minX, "Transport must remain strictly LTR (Prev < Play).")
        XCTAssertLessThan(playBtn.frame.minX, nextFullBtn.frame.minX, "Transport must remain strictly LTR (Play < Next).")
        XCTAssertLessThan(nextFullBtn.frame.minX, seekFwd.frame.minX, "Transport must remain strictly LTR (Next < +15s).")

        // Tap ±15s and Love
        seekFwd.tap()
        seekBack.tap()
        let loveBtn = app.buttons["player_love_button"]
        XCTAssertTrue(loveBtn.exists)
        loveBtn.tap()

        // Close Full Player
        let closeFull = app.buttons["player_close_button"]
        XCTAssertTrue(closeFull.exists)
        closeFull.tap()

        if !isPad {
            // Dismiss MiniPlayer via downward swipe gesture (`MiniPlayerView.swift:124-133`) -> must stop and hide MiniPlayer
            let miniExpand = app.buttons["mini_player_expand_button"]
            XCTAssertTrue(miniExpand.waitForExistence(timeout: 8), "MiniPlayer must reappear after closing FullPlayer.")
            let start = miniExpand.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = start.withOffset(CGVector(dx: 0, dy: 80))
            start.press(forDuration: 0.05, thenDragTo: end)

            let dismissed = expectation(
                for: NSPredicate(format: "exists == false"),
                evaluatedWith: miniExpand,
                handler: nil
            )
            XCTAssertEqual(
                XCTWaiter.wait(for: [dismissed], timeout: 6),
                .completed,
                "Swiping down on MiniPlayer must stop playback and hide MiniPlayer."
            )
        }
    }

    // MARK: - 2. Native PlaybackSpeedMenu & SleepTimerMenu + Sheet Fallbacks

    func testNativeSpeedAndSleepTimerMenusAndSheets() throws {
        let app = launchApp(startTab: "player")
        startMultiTrackPlaybackAndCollapseToMiniPlayer(in: app)
        expandFullPlayerAfterPlaybackStart(in: app)

        // A. Native PlaybackSpeedMenu (`develop-ref/components/player/v2/ListeningMenus.tsx:24-61`
        //    & `constants/playback.ts:3`): strictly the 7 canonical speeds (`0.5x..2x`, zero Fine Adjust item).
        let speedMenu = app.buttons["player_speed_menu"]
        XCTAssertTrue(speedMenu.waitForExistence(timeout: 12), "Expected PlaybackSpeedMenu trigger.")
        speedMenu.tap()

        let option125 = app.buttons["1.25x"]
        XCTAssertTrue(option125.waitForExistence(timeout: 6), "Native Speed Menu must display canonical 1.25x option.")
        XCTAssertTrue(app.buttons["0.5x"].exists, "Native Speed Menu must include 0.5x option.")
        XCTAssertTrue(app.buttons["2x"].exists, "Native Speed Menu must include 2x option.")
        option125.tap()

        // Verify trigger updates to 1.25x, then re-open and reset cleanly back to 1x
        let updatedSpeedPredicate = NSPredicate(format: "label CONTAINS '1.25x'")
        let speedUpdated = expectation(for: updatedSpeedPredicate, evaluatedWith: speedMenu, handler: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [speedUpdated], timeout: 6),
            .completed,
            "Selecting 1.25x from PlaybackSpeedMenu must update playback rate trigger to 1.25x."
        )
        speedMenu.tap()
        let option1x = app.buttons["1x"]
        XCTAssertTrue(option1x.waitForExistence(timeout: 6), "Native Speed Menu must display canonical 1x option.")
        option1x.tap()

        // B. Native SleepTimerMenu (`develop-ref/components/player/v2/ListeningMenus.tsx:63-124`
        //    & `constants/playback.ts:6`): strictly 5..60 min presets + destructive "Turn Off Timer" when active.
        let sleepMenu = app.buttons["player_sleep_timer_menu"]
        XCTAssertTrue(sleepMenu.waitForExistence(timeout: 8), "Expected SleepTimerMenu trigger.")
        sleepMenu.tap()

        let opt15 = app.buttons["15 min"]
        XCTAssertTrue(opt15.waitForExistence(timeout: 6), "Native Sleep Timer Menu must present 15 min preset.")
        XCTAssertTrue(app.buttons["5 min"].exists, "Native Sleep Timer Menu must present 5 min preset.")
        XCTAssertTrue(app.buttons["60 min"].exists, "Native Sleep Timer Menu must present 60 min preset.")
        opt15.tap()

        // Re-open SleepTimerMenu -> active timer must surface destructive "Turn Off Timer" and cancel cleanly
        XCTAssertTrue(sleepMenu.waitForExistence(timeout: 6))
        sleepMenu.tap()
        let turnOffBtn = app.buttons["Turn Off Timer"]
        XCTAssertTrue(
            turnOffBtn.waitForExistence(timeout: 6),
            "Active Sleep Timer menu must include destructive 'Turn Off Timer' action."
        )
        turnOffBtn.tap()

        // Verify turning off timer removes "Turn Off Timer" when re-opened
        XCTAssertTrue(sleepMenu.waitForExistence(timeout: 6))
        sleepMenu.tap()
        XCTAssertTrue(app.buttons["15 min"].waitForExistence(timeout: 6))
        XCTAssertFalse(
            app.buttons["Turn Off Timer"].exists,
            "After cancelling Sleep Timer, 'Turn Off Timer' must no longer appear."
        )
        dismissPresentedSheetOrPopover(in: app)
    }

    // MARK: - 3. 7-Track Ambient Mixer & `pauseWithMain` Toggle

    func testAmbientSevenTrackMixerAndPauseWithMainToggle() throws {
        let app = launchApp(startTab: "player")

        let ambientBtn = app.buttons["player_ambient_button"]
        XCTAssertTrue(ambientBtn.waitForExistence(timeout: 12), "Expected Ambient Sounds button.")
        ambientBtn.tap()

        let noneTile = app.buttons["ambient_tile_none"]
        let rainTile = app.buttons["ambient_tile_rain"]
        let windTile = app.buttons["ambient_tile_wind"]
        XCTAssertTrue(noneTile.waitForExistence(timeout: 8), "Ambient mixer must show None tile.")
        XCTAssertTrue(rainTile.exists, "Ambient mixer must show Rain tile.")
        XCTAssertTrue(app.buttons["ambient_tile_forest"].exists, "Ambient mixer must show Forest tile.")
        XCTAssertTrue(app.buttons["ambient_tile_ocean"].exists, "Ambient mixer must show Ocean tile.")
        XCTAssertTrue(scrollToElement(windTile, in: app, preferredScrollViewId: "ambient_mixer_scroll", maxSwipes: 3), "Ambient mixer must include all 7 tracks through Wind.")

        // Exact origin/develop AmbientSoundsPanel (`develop-ref/components/sheets/AmbientSoundsPanel.tsx:50-169`
        // & `store/ambientStore.ts:22-38`): strictly single-sound selector (`None` + 7 nature sounds)
        // with a single Volume slider revealed only while a sound is active (zero Pause with Recitation toggle).
        let masterSlider = app.sliders["ambient_master_volume_slider"]
        XCTAssertFalse(
            masterSlider.exists,
            "Volume slider must remain hidden while Ambient Sounds is set to None."
        )

        // Enable Rain -> Volume slider must appear
        let ambientScroll = app.scrollViews["ambient_mixer_scroll"]
        if !rainTile.isHittable {
            (ambientScroll.exists ? ambientScroll : app.scrollViews.firstMatch).swipeDown()
        }
        rainTile.tap()
        XCTAssertTrue(
            scrollToElement(masterSlider, in: app, preferredScrollViewId: "ambient_mixer_scroll", maxSwipes: 4)
                || masterSlider.waitForExistence(timeout: 6),
            "Selecting Rain must reveal the single Ambient Volume slider."
        )
        masterSlider.adjust(toNormalizedSliderPosition: 0.65)

        // Switch single active sound to Ocean -> Volume slider stays visible
        let oceanTile = app.buttons["ambient_tile_ocean"]
        if !oceanTile.isHittable {
            (ambientScroll.exists ? ambientScroll : app.scrollViews.firstMatch).swipeDown()
        }
        oceanTile.tap()
        XCTAssertTrue(
            scrollToElement(masterSlider, in: app, preferredScrollViewId: "ambient_mixer_scroll", maxSwipes: 3)
                || masterSlider.exists,
            "Switching active ambient sound to Ocean must keep Volume slider visible."
        )

        // Reset back to None -> Volume slider must disappear
        if !noneTile.isHittable {
            (ambientScroll.exists ? ambientScroll : app.scrollViews.firstMatch).swipeDown()
        }
        XCTAssertTrue(noneTile.waitForExistence(timeout: 4))
        noneTile.tap()
        let sliderHidden = expectation(
            for: NSPredicate(format: "exists == false"),
            evaluatedWith: masterSlider,
            handler: nil
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [sliderHidden], timeout: 5),
            .completed,
            "Selecting None must disable ambient audio and hide Volume slider."
        )
        dismissPresentedSheetOrPopover(in: app)
    }

    // MARK: - 4. Repeat Cycle, OptionsMenu, Verse Repeat Studio & Queue Controls

    func testRepeatOptionsRepeatStudioAndQueueControls() throws {
        let app = launchApp(startTab: "player")
        startMultiTrackPlaybackAndCollapseToMiniPlayer(in: app)
        expandFullPlayerAfterPlaybackStart(in: app)

        // Cycle repeat mode (`off -> queue -> track -> off`)
        let repeatBtn = app.buttons["player_repeat_button"]
        XCTAssertTrue(repeatBtn.waitForExistence(timeout: 10))
        repeatBtn.tap()
        repeatBtn.tap()
        repeatBtn.tap()

        // Open Options Menu (iPad native UIMenu / phone PlayerOptionsSheet) matching exact origin/develop
        // (`develop-ref/components/sheets/PlayerOptionsSheet.tsx:167-347` & `options/playerOptions.tsx:227-309`:
        // Download, Add to Collection, Loved, Share, Go to Reciter, Learn About Surah).
        let optionsBtn = app.buttons["player_options_button"]
        XCTAssertTrue(optionsBtn.waitForExistence(timeout: 8), "Expected More Options (•••) button.")
        optionsBtn.tap()

        if isPad {
            let learnAboutSurah = app.buttons["Learn About Surah"]
            XCTAssertTrue(
                learnAboutSurah.waitForExistence(timeout: 6),
                "iPad native PlayerOptionsMenu must expose 'Learn About Surah'."
            )
            XCTAssertTrue(
                app.buttons["Add to Loved"].exists || app.buttons["Remove from Loved"].exists,
                "iPad native PlayerOptionsMenu must expose Loved toggle."
            )
            learnAboutSurah.tap()
            // Dismiss About Surah sheet
            XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout: 6))
            dismissPresentedSheetOrPopover(in: app)
        } else {
            let surahInfoRow = app.buttons["player_option_surah_info"]
            XCTAssertTrue(
                surahInfoRow.waitForExistence(timeout: 8),
                "Phone PlayerOptionsSheet must expose 'Learn About Surah'."
            )
            XCTAssertTrue(app.buttons["player_option_love"].exists, "Phone PlayerOptionsSheet must expose Loved toggle.")
            surahInfoRow.tap()
            dismissPresentedSheetOrPopover(in: app)
        }

        // Open Verse A-B Repeat Studio via long-press on Repeat button
        // (`FullPlayerView.swift:865-869` / `TabletPlayerLayout.swift:732-736`).
        XCTAssertTrue(repeatBtn.waitForExistence(timeout: 8))
        repeatBtn.press(forDuration: 0.70)

        // Configure Verse A-B Repeat Studio (`Single Verse` / `A-B Range` / `2x` / `Loop` / Start)
        let startRepeatBtn = app.buttons["repeat_studio_start_button"]
        XCTAssertTrue(startRepeatBtn.waitForExistence(timeout: 8), "VerseRepeatStudioSheet must present with Start Repeat CTA.")
        XCTAssertTrue(app.buttons["repeat_mode_single"].exists)
        XCTAssertTrue(app.buttons["repeat_mode_range"].exists)
        app.buttons["repeat_mode_range"].tap()
        app.buttons["repeat_verse_2"].tap()
        app.buttons["repeat_range_0"].tap()
        // @ai-start
        // Start is disabled for a recitation without verse timings.
        if startRepeatBtn.isEnabled {
            startRepeatBtn.tap()
        } else {
            XCTAssertTrue(app.staticTexts["repeat_studio_unavailable"].exists)
            dismissPresentedSheetOrPopover(in: app)
        }
        // @ai-end

        // Exercise Queue View (inline Queue toggle on iPhone; Queue Pane segment on iPad)
        if isPad {
            let queueSegment = app.buttons["tablet_pane_queue"]
            XCTAssertTrue(queueSegment.waitForExistence(timeout: 8), "iPad TabletPlayerLayout must expose Queue pane switcher.")
            queueSegment.tap()
        } else {
            let queueBtn = app.buttons["player_queue_button"]
            XCTAssertTrue(queueBtn.waitForExistence(timeout: 8), "Phone FullPlayerView must expose Queue toggle button.")
            queueBtn.tap()
        }

        XCTAssertTrue(
            app.buttons["queue_repeat_chip"].waitForExistence(timeout: 8),
            "Queue view must render Repeat chip."
        )
        XCTAssertTrue(app.buttons["queue_shuffle_chip"].exists, "Queue view must render Shuffle Up Next chip.")
        XCTAssertTrue(app.buttons["queue_clear_up_next"].exists, "Queue view must render Clear Up Next button.")

        app.buttons["queue_repeat_chip"].tap()
        let shuffleChip = app.buttons["queue_shuffle_chip"]
        if shuffleChip.isEnabled {
            shuffleChip.tap()
        }

        if isPad {
            // Also verify Reciters & Text pane switches in iPad TabletPlayerLayout
            let recitersPane = app.buttons["tablet_pane_reciters"]
            if recitersPane.exists {
                recitersPane.tap()
                XCTAssertTrue(
                    app.buttons["tablet_reciter_switch_button"].waitForExistence(timeout: 6),
                    "iPad Reciters pane must expose Switch Reciter control."
                )
            }
            let textPane = app.buttons["tablet_pane_text"]
            XCTAssertTrue(textPane.exists)
            textPane.tap()
        }
    }

    // MARK: - 5. Follow-Along QuranView Display Options & Word Study Opening

    func testFollowAlongDisplayOptionsAndWordStudy() throws {
        let app = launchApp(startTab: "player")

        // Ensure verse row renders inside follow-along QuranView
        let firstVerseRow = app.otherElements["player_verse_row_1_1"]
        let firstVerseSeek = app.buttons["player_verse_seek_1_1"]
        XCTAssertTrue(
            firstVerseSeek.waitForExistence(timeout: 12) || firstVerseRow.waitForExistence(timeout: 4),
            "FullPlayerView must render follow-along QuranView verses."
        )

        // Open Display Options
        let displayBtn = app.buttons["player_display_options_button"]
        XCTAssertTrue(displayBtn.waitForExistence(timeout: 8), "Expected Display Options button.")
        displayBtn.tap()

        // @ai-start
        let settingsSheet = app.descendants(matching: .any)["mushaf_settings_sheet"]
        XCTAssertTrue(settingsSheet.waitForExistence(timeout: 8), "Display Options must open the mushaf settings, as in the reader.")
        let translationToggle = app.switches["settings_show_translation_toggle"]
        for _ in 0..<6 where !translationToggle.exists { app.swipeUp() }
        XCTAssertTrue(translationToggle.exists, "The settings must expose the Translation toggle.")
        // @ai-end
        dismissPresentedSheetOrPopover(in: app)

        // Tap verse actions button (`•••`) on 1:1 -> opens VerseActionsSheetView with Word Study entry
        let verseActionsBtn = app.buttons["player_verse_actions_1_1"]
        XCTAssertTrue(verseActionsBtn.waitForExistence(timeout: 8), "Verse row must expose Verse Actions button.")
        verseActionsBtn.tap()
        let wordStudyBtn = app.buttons["verse_action_word_study"]
        XCTAssertTrue(
            app.scrollViews["verse_actions_sheet"].waitForExistence(timeout: 10)
                || wordStudyBtn.waitForExistence(timeout: 4),
            "Tapping verse actions in FullPlayerView must present VerseActionsSheetView."
        )
        XCTAssertTrue(wordStudyBtn.exists, "VerseActionsSheetView must expose Word Study.")
        wordStudyBtn.tap()
        XCTAssertTrue(
            app.buttons["verse_actions_back"].waitForExistence(timeout: 8),
            "Tapping Word Study inside VerseActionsSheetView must open Word Study screen."
        )
    }
}
