# Run 1 — sprint-52 ayah panel (2026-11-07)

- **Commit:** `e05078a66` (Merge sprint-52-task-8) on `sprint-52-qariah-ipad`. Metro serves this worktree.
- **Build:** the debug dev-client `com.qariah.app` (JS over Metro on localhost:8081, `adb reverse`). Not a Release build: timing results are not a signal (hard rule #15).
- **Device:** the Android emulator `emulator-5554` (Pixel Tablet, 2560 × 1600 px, portrait, `user_rotation 1`, accelerometer off) as the iPad stand-in. The coordinator gave this device: no iOS simulator can be driven on this Mac (Xcode 26.6 cannot start a UI-test runner; Apple events are refused).
- **Window classes by density:** `wm density 240` → 1066 × 1706 dp (≥ 900: the side panel; the stand-in for P13); `wm density 320` → 800 dp (< 900: the centred card; the stand-in for P11 and HALF). Reset with `wm density reset` at the end.
- **Accessibility tree:** `uiautomator dump` (TalkBack labels = `content-desc`; `testID` = `resource-id`). It replaces `maestro hierarchy`.
- **Deviations from the plan:**
  - The app is portrait-locked on Android, so no case can show a two-page spread or turn the device. Spread and rotation parts are BLOCKED; Jest covers `getMushafLayout` (`components/mushaf/__tests__/spreadFloor.test.ts`, AP-25).
  - The design answers (§ 3 Answers) change three expectations: no ••• in the panel header (Q4: the label "More options for ayah {key}" is on the list-view ••• of each ayah); no "Ayah panel" label (Q9: `testID="ayah-panel"` and a header title); the tab label is "Tafseer" (Known behaviour).
  - The Pixel 3 and the Galaxy A10s are in use by other sessions: the phone cases are not run on a device.
  - The dev-client floating "Tools" button sat on the panel close button (1066 dp) and on the Mushaf settings button (1280 dp). I dragged it to the lower left during the run and back at the end (a dev-client position only, not app state).
  - `wm density 200` (1280 dp, pane 920 dp beside the panel) stood in for the 13-inch list view in AP-04.
  - A density change restarts the app, so it cannot stand in for a live resize with the panel open (AP-07, AP-18).
- **Data written:** one Personal Note on 67:1 ("Memorize ayahs 1-5 this week."), one on 67:3 (AP-16), and a bookmark on 67:3 (AP-14). All local; signed out. Cleanup: see the end of this file.
- **Cleanup done:** the two notes and the bookmark are deleted; Mushaf view is Mushaf + Horizontal + Book again; the app language is English; Appearance is Auto; `wm density reset` (320, 800 dp); the dev-client Tools button is back at the top right; the app relaunched. Rotation settings were not changed.
- **Counts:** 16 PASS, 2 FAIL (AP-19, AP-22), 7 BLOCKED, 0 INFO. Results are in the Result column of § 1 of the plan, and § 5.
