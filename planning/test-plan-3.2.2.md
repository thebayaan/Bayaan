# Test plan — Qariah 3.2.2 (2579)

This is the release test plan for build 3.2.2 (2579). This build is the base of the first production release from `qariah-main`. The plan has three tiers. Tier 1 is short. Tier 3 is deep.
Each case has an id, steps, a result that you can see or measure, a priority, and a runner.

Revision 2 (2026-10-17) applies all 14 findings of an adversarial review. Merged cases: LST-01 → QP-03, RCP-01 → QP-04, PLY-05 → QP-08, MSH-06 → UPG-04, STB-04 → ROT-03, PERF-06 → ROT-01. Dropped cases: EDG-19, EDG-21, LNK-03, FLG-03 (now a note in §6). New cases: QP-00, DEV-01, DEV-02. The other ids did not change.

## 1. Header

| Item | Value |
|---|---|
| Build under test | 3.2.2 (2579), commit `f6f8df93`, branch `sprint-45-qariah-pre-pass-b`, PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583). Commits after `f6f8df93` change docs and scripts only. |
| Compared against | iOS 3.2.1 (1718), commit `beb35bb3`, App Store at 100%. Android 3.2.1 (vc2027), commit `b5b032f9`, Play production at 80%. vc1717 serves the other 20%. |
| Delta | `beb35bb3..HEAD`: 964 commits, 917 files. Expo SDK 55 → 56 (RN 0.83 → 0.85), Sprints 41, 42 and 45, daily-loop PRs, Pass A (`817bc20b`, 247 upstream commits) and the iOS rotation fix (`f6f8df93`). Sprints 43 and 44 are NOT in this build (git checked). CarPlay, Android Auto and widgets (Pass B) are NOT in this build. |
| iOS install | TestFlight → "Qariah Beta" (`com.qariah.app.beta`) 3.2.2 (2579). It installs beside the App Store app. It does not replace it. |
| Android install | **Use one channel for both builds.** Channel 1: Play production (vc2027), then the Play internal track (vc2579). Channel 2: the two local APKs with `adb install -r`. The local APKs carry the upload key (SHA-256 `eb2acaff…`). Play installs carry Play's app-signing key. A mixed upgrade fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. |
| Local APKs | Production: `~/qariah-releases/3.2.1-2027-anr-hotfix-v2/qariah-3.2.1-2027-b5b032f9-hotfix-v2-arm64.apk`. Beta: `~/qariah-releases/qariah-3.2.2-2579-f6f8df93.apk`. Both have the same signer, so `adb install -r` from one to the other is a real upgrade. |
| Check the version | Settings → About Qariah shows 3.2.2 and 2579. |

**Tiers and time cost**

| Tier | When | Time | Devices |
|---|---|---|---|
| Tier 1 — Quick path | Every new build | Agent first, about 10 min. Then the owner, about 25 min (QP-00 takes about 8 min of it). | An Android test phone (not your daily phone), and the emulator for the agent |
| Tier 2 — Release candidate | Before a production promotion | About 6 h of owner time in two sessions over 1–2 days (the RC-only cases need the RC build). About 3–4 h of agent time at the same time. | One iPhone and one Android test phone, plus a simulator and the emulator |
| Tier 3 — Deep checks | Before a production rollout, or after a risky change | 1–2 days, most of it unattended | The device matrix in §4.4 |

### 1.1 Rules for this build (read first)

1. **Do not promote build 2579 to production.** It uses QF **prelive**, the QF test environment. Production users then lose their QF session, and the app shows test-environment data.
   - Verdict (Claim A): CONFIRMED. Both 2579 build logs say `QF env: prelive`, because the branch is not `qariah-main`. Both bundles hold only the prelive client id.
   - The production candidate ("RC") is a new build of `qariah-main` after PR #583 merges. On `qariah-main`, both archive scripts select QF production and the bundle id `com.qariah.app`.
   - Run Tier 1, all `UPG` cases, all `AUTH` cases, RFL-02 and RFL-03 again on the RC.
   - Cases marked **RC only** give a false result on 2579. Run them on the RC only.
2. **Use a QF prelive account on 2579.** 2579 cannot show your production QF data.
3. **Run the iOS upgrade cases on the RC only.** "Qariah Beta" is a separate app, so it cannot upgrade the App Store app.
4. **Judge performance on release builds only (hard-rule #15).** Compare against the production build on the same device.
5. **Read telemetry from physical devices only.** Sentry drops simulator and emulator events (`contexts.device.simulator`). PostHog drops events when `!Device.isDevice`.
6. **Run upgrade tests on a dedicated test device, not on your daily phone.**
   - Reason 1: Play does not install a lower versionCode. A return to production needs an uninstall.
   - Reason 2: the account check compares the stored account with the new one. A prelive sign-in, then a production sign-in on the same device, gives `switched`. The app then removes the QF-linked notes from the device. The next pull restores the production-linked notes from the server.
   - Use a dedicated test device, or reinstall the app between the two environments.
7. **Before a session, copy your debug ID.** Go to Settings → PRIVACY → "Copy debug ID". Put it in each defect report with the device, the OS version, the steps and a screen video.

### 1.2 Legend and tools

| Field | Values |
|---|---|
| Priority | **P0** — a fail blocks the production promotion. **P1** — must pass, or the owner accepts the gap in a written decision. **P2** — record it; it does not block. |
| Who | **agent** — simulator, emulator, Maestro, `adb`, `simctl`; no physical touch. **owner** — needs a physical device, a real account, a store install or a physical action. **both** — the agent runs it on a simulator or the emulator, and the owner runs it on a physical device. A split value, for example "agent (Android), owner (iOS)", names the runner for each platform. |
| Maestro | The flow file that automates the case, or "—". Smoke: `.maestro/flows/smoke/`. Regression: `.maestro/flows/regression/`. |

Android agent checks (emulator `qariah_pixel_7` or the Pixel 3):

- Playback state and speed: `adb shell dumpsys media_session`.
- Media notification: `adb shell dumpsys notification`.
- Network: `adb shell cmd connectivity airplane-mode enable` and `… disable`.
- Media keys: `adb shell input keyevent KEYCODE_MEDIA_PAUSE` (also `KEYCODE_MEDIA_PLAY`, `KEYCODE_MEDIA_NEXT`).

Maestro commands (from `.maestro/README.md`):

- Android smoke: `scripts/with-device-lock.sh --label="t2-smoke" -- maestro test .maestro/flows/smoke/`.
- Android regression: `scripts/with-device-lock.sh --label="t2-regression" -- maestro test --include-tags=regression .maestro/`.
- iOS simulator: `maestro --device <sim-udid> test .maestro/flows/smoke/`. Use a Release simulator build of `f6f8df93`.
- iOS regression: 5 of 8 flows fail as written (TECH_DEBT #259). Use the wildcard copies in `~/claude/.scratch/sprint-45-tier2/ios-adapted-flows/`.
- iOS 26: `01-tabs.yaml` fails (TECH_DEBT #219). This is a flow fault, not an app fault.

> **WARNING:** Do not run a Maestro flow on a device that holds data set D. Every flow starts with `launchApp: {clearState: true}` (`.maestro/README.md`, gotcha 5). It erases the app data, and so data set D. Run Maestro on the emulator, or before you make data set D.

### 1.3 Risk order

The order uses two questions. How much of the app does the change touch? Can a rollback undo a defect? A native SDK change touches every screen. A rollback cannot undo a data migration. Telemetry has no user-visible effect. The order of each tier follows this list.

1. **Expo SDK 56 / RN 0.85 and the native libraries.** expo-audio 56, reanimated 4.3, Skia 2.6, react-native-screens 4.25 and gorhom 5.2.14 touch every screen and the audio engine. No production build has shipped them.
2. **Upgrade of persisted data.** A defect here loses user data, and a rollback cannot bring it back. The changes:
   - 17 zustand stores now go through the new hydration guard (`services/storage/hydrationGuardedStorage.ts`).
   - `mushaf-settings` goes from v16 to v18.
   - `verse-annotations.db` gets a notes-table fix.
   - The DigitalKhatt DBs import again under new names.
   - The v1-restore flags become per account.
3. **Pass A.** 247 upstream commits and 34 conflicted files. Rewayah verse units now drive the Mushaf, bookmarks, notes, share links and "Play from Here". The reflections UI changed.
4. **Player state.** The mini-player ✕ is gone. Also new: the `playOpId` guard, the early-play wait, Clear cache pauses first, `removeFromQueue`, the boot-restore order and the lock-screen clear.
5. **QF sign-in and sync.** One shared token refresh. Tokens stay on 5xx, 429 and network errors. A different account removes the previous account's QF-linked notes. Notes page with `limit` + `cursor`.
6. **New native modules.** `modules/rotation-stage` (iOS Swift), `modules/qariah-boot-splash` (Android), and changes to the ANR watchdog.
7. **Boot path.** Task 7 (TECH_DEBT #243) moved the Sentry, PostHog and root-effect code out of the upstream files.
8. **Native identity.** The `applinks:qariah.org` entitlement, the App Links filter, the share base URL, and the removal of `expo-auth-session`.
9. **Layout fixes.** Mushaf landscape, the iPad intro card and the iOS 26 mini player.
10. **Telemetry-only changes.** Low user risk. Stability checks read them.

---

## 2. Tier 1 — Quick path (one Android test phone)

1. The agent runs QP-01, QP-03, QP-04, QP-05 and QP-09 first, on the emulator, with the Maestro smoke flows. Stop if one fails.
2. The owner then runs all steps in order on an Android **test** phone. Make data set D on it from the 2027 APK or from Play production (one channel, §1).
3. On an iPhone, the beta is a fresh install. Skip QP-00 and QP-02 there.

Each step names the full case that it shortens. Tier 2 does not repeat these steps.

| # | Who | Do this | Pass when | Case |
|---|---|---|---|---|
| QP-00 | owner | On production (vc2027): make data set D1–D7 (§3.1). Write down the counts on the Collection cards. Sign out of QF. | You have the counts of Reciters, Downloads, Loved, Bookmarks and Personal Notes on paper. ACCOUNT shows "Sign in to Qariah". | UPG-01 |
| QP-01 | agent, then owner | Install 2579 over production. Open the app. Maestro: `smoke/00-launch.yaml`. | The splash ends and the Listen tab shows content in 10 s or less. Settings → About Qariah shows 3.2.2 and 2579. | UPG-01, UPG-06 |
| QP-02 | owner | Open Collection. | Each card shows the QP-00 count. The app does not show the first-run screens again. | UPG-01, UPG-02 |
| QP-03 | agent, then owner | Scroll the Listen tab to the end. Maestro: `smoke/01-tabs.yaml` ("Browse by"). | Under the "Browse by" card: "Continue Listening" first (after a play), then Browse by Rewaya, Browse by Country, Full Quran, Trending This Week (it hides when its data is empty), Newly Added, Honored Reciters, Paradise Reciters. No "Browse by Translation", "Your Favorites", "Most Played by You", "Featured Reciters" or "Your Playlists" row. The rows match production. P0. | — (was LST-01) |
| QP-04 | agent, then owner | "Browse by" → Reciters. Open a reciter with one rewayah (for example Zaynab Talha). Maestro: `smoke/02-browse-to-play.yaml`. | The header shows the recitation count. Surah rows and JUZ dividers show in 6 s or less. No skeleton stays on screen (#114). P0. | — (was RCP-01) |
| QP-05 | agent, then owner | Tap a surah. Pause. Play. Agent: read `dumpsys media_session`. | Audio starts in 3 s or less on Wi-Fi (agent: state `PLAYING`). The mini player shows the surah and the reciter. It has no ✕. | PLY-01 |
| QP-06 | owner | Lock the phone for 60 s. Pause and play from the notification. | The audio continues while locked. The controls pause and resume it. | BGA-01, BGA-02 |
| QP-07 | owner | Force-quit the app. Open it. Tap play in the mini player in the first second. | The audio starts. The button shows Pause. | PLY-04 |
| QP-08 | agent (Android), owner (iOS) | While audio plays, go to Settings → Storage → "Clear cache" → "Clear". Agent: read `dumpsys media_session` and `dumpsys notification`. iOS: lock the phone and look at the lock screen. Then play a surah again. | Audio stops in 1 s or less. The mini player goes away. Android: no Qariah media notification. iOS: no Qariah lock-screen card. "Cache has been cleared." shows. The new play works (#235). P0. | — (was PLY-05) |
| QP-09 | agent, then owner | Mushaf tab → Al-Baqarah. Swipe 5 pages. Long-press a verse → "Bookmark". Maestro: `smoke/03-mushaf-open.yaml`, `regression/mushaf/mushaf-open-reader.yaml`. | The page shows Arabic text, not boxes. The verse gets a teal tint. Collection → Bookmarks lists the verse. | MSH-01, VRS-02 |
| QP-10 | owner | In the reader, turn the phone to landscape, then back to portrait. | iOS: 0 bad frames in a screen video. Android: a blank of 0.4 s or less is known (#266). The page number is the same after the turn. | ROT-01 |
| QP-11 | owner | Settings → "Sign in to Qariah" → "Sign in with Quran Foundation". Sign in with a QF **prelive** account (on the RC: a production account). Then "Sign out" → "Sign out". | After sign-in, ACCOUNT shows "Signed in" and the email. After sign-out, it shows "Sign in to Qariah". Your favorites stay. | AUTH-01, AUTH-03 |
| QP-12 | owner | Settings → Mushaf Settings → REWAYAH → "Warsh 'an Nafi'". Open Al-Fatihah. Long-press verse 7. Then set Hafs again. | The page shows Warsh text with no box glyphs. The sheet names the Warsh verse. Hafs text comes back. | MSH-04, MSH-05 |

**Tier 1 fails** if one step fails. Stop and report it with the debug ID.

---

## 3. Tier 2 — Release candidate

1. Run Tier 1 first.
2. Run each **P0** case on iOS and on Android.
3. Run each **P1** and **P2** case on one platform: the platform that the case names. If the case names none, use Android for an `agent` case and iOS for an `owner` case.
4. Highest risk first: upgrade, player and audio, Mushaf and rotation, sign-in, verse actions, hidden features, then the other areas.

### 3.1 Upgrade and first install (`UPG`)

**Seed data set D.** Make it on the production build (iOS 1718 from the App Store; Android vc2027 from the same channel as the new build):

| # | Item to make |
|---|---|
| D1 | 3 favorite reciters (star). 2 loved surahs. 1 playlist with 2 surahs. |
| D2 | 2 downloaded surahs (surah ⋯ → "Download"). |
| D3 | 1 bookmark in Hafs. 1 personal note. If production allows a Warsh bookmark, add 1. |
| D4 | Settings → Mushaf Settings: List, Vertical, font Madani 1405, "Community Reflections" ON. Settings → APPEARANCE → Dark. |
| D5 | Settings → Translations & Tafaseer: download 1 more translation. |
| D6 | Play a surah, seek to 2:00, pause. Open the Mushaf at page 50 and leave it there. |
| D7 | Settings → PRIVACY: "Share anonymous usage data" OFF. |
| D8 | RC only: sign in to QF with a production account. Do the v1 restore if the account has v1 data. On 2579, sign out before the upgrade (QP-00). |

Persisted data that the upgrade must keep:

| Storage | Keys or files | Change in this build |
|---|---|---|
| AsyncStorage (zustand) | `mushaf-settings`, `player-store`, `player-favorite-reciters-storage`, `loved-tracks-store`, `downloads-store`, `player-recently-played-storage`, `play-count-storage`, `reciter-storage`, `settings-storage`, `theme-storage`, `tafseer-store` (v3), `analytics-consent-store`, `background-playback` (v2), `mushaf-player-store` | All go through the new hydration guard (PR #390, PR #459). `mushaf-settings` v16 → v18: v17 keeps a saved reflections opt-in; v18 moves IndoPak + a non-Hafs rewayah to Madani 1421. |
| AsyncStorage flags | `@qariah:onboarded`, the last-seen version, `@qariah:v1RestoreDone`, `@qariah:notesRestoredAt`, new `@qariah:qfAccountHash` | Restore flags are per account now. The first account that signs in on this build takes over the old device-wide flags (`services/userState/accountCleanup.ts`). |
| SQLite | `verse-annotations.db` (bookmarks, notes, highlights), `userState.db` (sync queue, QF caches), `playlists.db`, `translations.db`, `tafaseer.db` | `verse-annotations.db`: the app drops an empty orphan `notes_new` table and rebuilds `notes` only for a real UNIQUE constraint (Pass A `07387eb1`). |
| SQLite (bundled) | DigitalKhatt DBs (`digital-khatt-v2.db`, `dk_words_warsh.db`, …) | The app copies each one to `<base>.<sha8>.db` on the first launch, and deletes old copies (`services/mushaf/DigitalKhattDataService.ts`). |
| MMKV (pinned 4.2.0) | `mushaf-session` (last screen and page), `mushaf-layouts`, `qcf-layouts`, `analytics` (device id = debug ID) | The layout cache key now includes the text identity, so the first pages lay out again. |
| SecureStore | `qariah.auth.v2.access_token`, `…refresh_token`, `…id_token`, `…expires_at_ms` | No change to the keys. |
| Files | Downloaded audio | No change. |

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| UPG-01 | 1. Make data set D on production. 2. Install the new build over it (Android: one channel; iOS: the RC from TestFlight). 3. Open the app. 4. Open the Mushaf. | No first-run screens and no "What's New" card. Collection shows the D1 counts. Downloads lists the 2 surahs, and both play in airplane mode. The playlist has 2 surahs. The theme and the extra translation stay. The analytics switch stays OFF. The first Mushaf open after the upgrade shows text in 10 s or less (the DigitalKhatt DBs import again). Record the Pixel 3 time. | P0 | both | — |
| UPG-02 | 1. After UPG-01, open Collection → Bookmarks and Personal Notes. 2. Open each item. 3. Open Settings → Mushaf Settings. | The same bookmarks and notes, with the same verse labels. The reader shows each bookmark tint on its verse. Mushaf Settings shows List, Vertical, Madani 1405, and "Community Reflections" ON (v17 migration). | P0 | both | — |
| UPG-03 | 1. On production, choose IndoPak and Warsh (skip if production does not allow it). 2. Upgrade. 3. Open Mushaf Settings and the reader. | FONT shows Madani 1421. REWAYAH stays Warsh. The page shows Warsh text with no box glyphs (v18 migration). | P1 | both | — |
| UPG-04 | 1. After UPG-01, force-quit. 2. Open the app. 3. Tap play in the mini player. 4. Later, without an upgrade: open the reader at page 50, force-quit, open the app. | The app opens the Mushaf at page 50. No spinner stays on screen (`e68eeec7`). The reader shows the page in 3 s or less. The mini player shows the D6 surah. Play starts within 10 s of 2:00. | P0 | both | `regression/mushaf/mushaf-session-restore.yaml` (step 4 only) |
| UPG-05 | **RC only.** 1. Upgrade with data set D8. 2. Open Settings. 3. Open "Your data". 4. Edit the D3 note. | ACCOUNT shows "Signed in" and the same email. No "Restore favorites" card shows. "Your data" shows "Re-check Qariah v1 account" if D8 did the restore. The edit reaches QF (check on a second device or after a reinstall). | P0 | owner | — |
| UPG-06 | 1. Delete the app. 2. Install the build. 3. Open it on Wi-Fi. | The intro card shows (it can show over the welcome or the sign-in screen). "Welcome to Qariah" → "Get started" → "Sign in to sync your reading" → "Skip for now" → Listen. Android 13+ shows the notification permission dialog. Listen shows content in 10 s or less. | P0 | both | `smoke/00-launch.yaml` |
| UPG-07 | iPad, fresh install. Step through the intro card. | The "Next" / "Get Started" button sits inside the card, above the dots. It does not cover the welcome screen's "Get started" (PR #360, #351). | P1 | agent | — |

### 3.2 Player (`PLY`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| PLY-01 | 1. Open a reciter. 2. Tap a surah. 3. Pause and play from the mini player 3 times. Check iOS 18 (`FloatingPlayer`), iOS 26 (`MiniPlayer` in the tab-bar accessory) and Android. | Audio starts in 3 s or less on Wi-Fi. The button follows each tap. The mini player shows the title and the reciter. It has no ✕. No "Still loading…" text shows (PR #417 removed it). | P0 | both | — |
| PLY-02 | 1. Tap the mini player. 2. Drag the seek bar to the middle. 3. Tap next, then previous. 4. Set "Playback Speed" to 1.5×. 5. Set "Sleep Timer" to 5 min. Read `dumpsys media_session` after each step. | The full player opens. The position jumps. Next and previous change the track. The session shows speed 1.5. After 5 min the state is paused or stopped. "Turn Off Timer" cancels a timer. | P1 | agent | — |
| PLY-03 | Tap 3 different surahs in 2 s (`adb shell input tap`). Read `dumpsys media_session`. | Only the last surah plays. One media session only. The button shows Pause. The full player shows the last surah. | P0 | agent (Android), owner (iOS) | — |
| PLY-04 | 1. Play a surah. Pause it. 2. Force-quit. 3. Open the app. 4. Tap play in the mini player in the first second. | Audio starts in 3 s or less. The button shows Pause. The button never shows Pause with no sound (PR #425, PR #422, #218). | P0 | owner | — |
| PLY-06 | 1. Queue 3 or more surahs (surah ⋯ → "Add to Queue"). 2. Open the full player → the queue. 3. Tap the third row. | The queue lists the surahs in order. The queue marks the current row. The third surah plays. No row shows a ✕ (known #258). If a ✕ shows (for example on a tablet), remove the current track while the next loads: the controls stay live. | P1 | agent | — |
| PLY-07 | 1. Play a surah in Listen. 2. In the Mushaf, long-press a verse → "Play from Here". 3. Go back to Listen and play. | You hear one stream at a time. Each new play stops the other player. | P1 | owner | — |
| PLY-08 | 1. Play a Zaynab Talha surah. 2. Open the full player's Quran text. 3. Do the same with another reciter. | Zaynab Talha: the verse highlight moves with the audio (RFC-019 local timings, PR #264). Other reciters: the text shows "Verse tracking unavailable" or no highlight, and the audio plays. | P1 | owner | — |
| PLY-09 | 1. Collection → Playlists → make a playlist. 2. Add 2 surahs. 3. Play it. 4. Delete it. | The playlist plays both surahs in order. After the delete, Playlists does not list it. | P2 | agent | — |

### 3.3 Background audio and media controls (`BGA`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| BGA-01 | 1. Play a surah. 2. Go to the home screen for 2 min. 3. Lock the phone for 5 min. | The audio continues the whole time. | P0 | owner | — |
| BGA-02 | 1. Play a surah. 2. Lock the phone. 3. Pause, play and skip from the lock screen (iOS) or with `KEYCODE_MEDIA_PAUSE`, `KEYCODE_MEDIA_PLAY` and `KEYCODE_MEDIA_NEXT` (Android). 4. Open the app. | The card (Android: `dumpsys notification`) shows the surah, the reciter and the artwork. Each control acts on the audio. The in-app button shows the same state in 2 s or less. | P0 | agent (Android), owner (iOS) | — |
| BGA-03 | Android 13+ emulator (`qariah_pixel_7`, API 34). 1. Fresh install. 2. Deny the notification dialog. 3. Play, then go to the home screen. | The dialog shows at first launch. After the deny, the prompt "Allow notifications to play in the background" can show, with "Open Settings". The app does not crash. | P1 | agent | — |
| BGA-04 | 1. Play with wired headphones or Bluetooth. 2. Pull the plug or turn off Bluetooth. 3. Press the headset play button. | The audio does not move to the loudspeaker without a pause. The result matches production on the same phone. The headset button toggles play and pause. | P1 | owner | — |
| BGA-05 | 1. Set speed to 1.5×. 2. Play. 3. Get a phone call, then end it. 4. Use Siri or the Google Assistant. 5. Let an alarm ring. | The audio pauses for each interruption. After each one, the button shows the true state. A tap on play continues from the same point at 1.5×. | P1 | owner | — |
| BGA-06 | 1. Play in Qariah. 2. Play audio in another app. 3. Play Qariah again. | The other app stops Qariah. Qariah then stops the other app. You never hear two streams (`interruptionMode: 'doNotMix'`). | P1 | owner | — |

### 3.4 Mushaf reader (`MSH`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| MSH-01 | 1. Mushaf tab → Al-Baqarah. 2. Swipe 10 pages forward and 10 back. | The page shows Arabic glyphs in 3 s or less. Each page shows its page number and its surah and juz labels. No label is cut off. | P0 | both | `smoke/03-mushaf-open.yaml`, `regression/mushaf/mushaf-open-reader.yaml` |
| MSH-02 | Settings → Mushaf Settings. Try each mode: Mushaf + Horizontal, Mushaf + Vertical, List + Horizontal, List + Vertical. In Mushaf view, try PAGE DESIGN Fullscreen and Book. | Each mode shows text and scrolls. The reader keeps the page when you change the mode. | P0 | both | — |
| MSH-03 | For each FONT (Madani 1405, Madani 1421, IndoPak, Mushaf 1440), open pages 1, 2, 50 and 604. | Each page shows full text with no box glyphs. Pages 1 and 2 use their special layout. | P1 | agent | — |
| MSH-04 | 1. Settings → Mushaf Settings → REWAYAH → "Warsh 'an Nafi'". 2. Turn on "Show Differences". 3. Open Al-Fatihah and page 50. 4. Go back to Hafs. | The page shows Warsh text with tinted words and a legend. The verse numbers follow Warsh. Hafs text comes back. With IndoPak, the helper text says "IndoPak shows Hafs only. …" and Warsh moves the font to Madani 1421. | P0 | both | — |
| MSH-05 | In Warsh: 1. Long-press Al-Fatihah verse 7. 2. "Bookmark". 3. Share → "Share Link". 4. "Play from Here". | The sheet names the Warsh verse. Collection → Bookmarks shows the Warsh number. In dark mode, the link is `https://qariah.org/quran/1/7?rewayah=warsh&word=5`. In light mode, it starts with `?theme=light&` before `rewayah`. Play starts at that verse, or the app says why it cannot ("Can't start at this verse" or "Verse tracking unavailable"). | P1 | owner | — |
| MSH-07 | 1. In the reader, tap the search button ("Search surahs"). Type 604 in "Search surahs, pages, or juz...". Then type 1. 2. Search a surah name. 3. Run `xcrun simctl openurl booted qariah://mushaf/300` or `adb shell am start -a android.intent.action.VIEW -d qariah://mushaf/300`. | Each search opens the right page or surah. The link opens page 300. | P1 | agent | — |
| MSH-08 | Hafs. 1. Long-press a verse → "Play from Here". 2. Use "Repeat". 3. Open the Mushaf player options and look at the reciter list. | The verse highlight follows the audio. The repeat plays the verse again. The list shows Zaynab Talha only, the one reciter with verse timings (known #36). | P1 | owner | — |

### 3.5 Rotation (`ROT`)

Record a screen video for each turn. Step through it frame by frame. A "bad frame" is a blank, cropped, squeezed or doubled page.

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| ROT-01 | iPhone. Mushaf + Horizontal, page 50. Turn portrait → landscape → portrait 3 times. Wait 2 s between turns. Tap the page after each turn. Count the frames from the turn start to a stable live page in a 60 fps video. | 0 bad frames. The page number is 50 after each turn. The tap works at once. The live page is stable in 1.5 s or less (the native timeout), usually in 0.5 s or less. | P0 | both | — |
| ROT-02 | iPhone. Do ROT-01 in the other 3 modes and with each font. Use iOS 18.2 and iOS 26.5 simulators. | 0 bad frames, except known #264 (List and Vertical, landscape → portrait, 3–5 frames) and #265 (List + Horizontal in landscape, grey page). | P1 | agent | — |
| ROT-03 | 1. Turn the phone 5 times fast. Touch the page during a turn. 2. Turn the reader 20 times fast (Maestro `setOrientation` loop, or by hand). | The touch removes the cover at once. The live page shows in 1.5 s or less. No crash (QARIAHV2-3X, PR #468). After step 2, the page is the start page. | P1 | both | — |
| ROT-04 | iPad. Portrait page 50 → landscape → portrait. Then do it on page 2 and on page 51. | Landscape shows the spread with page 50. Back in portrait, the page is 50, not 49 (`pageForSpread`). Pages 2 and 51 also come back to the same page. 0 bad frames. | P0 | both | — |
| ROT-05 | Android phone. Do ROT-01. | The page is the same after each turn. Known: a blank of about 0.4 s (#266). No crash. | P1 | both | — |
| ROT-06 | Android tablet emulator (make a `pixel_tablet` AVD on the installed android-34 image). Do ROT-04. | The page stays the same after each turn. | P2 | agent | — |
| ROT-07 | Turn the device on Listen, Settings, the full player and the first-run screens. Leave the reader in landscape. | These screens stay in portrait. The app goes back to portrait when you leave the reader. | P1 | both | — |

### 3.6 QF sign-in and sync (`AUTH`)

Use QF prelive accounts on 2579. Use QF production accounts on the RC. Accounts A and B are two different accounts.

> **WARNING:** On Android, sign out before you install 2579 over a signed-in production install. Otherwise AUTH-01 gives a false pass: Settings shows "Signed in" with the old production tokens, every QF call fails, and the app signs out when the token expires (`services/auth/qfOAuth.ts:406`).

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| AUTH-01 | Settings → "Sign in to Qariah" → "Sign in with Quran Foundation". Sign in with account A. | The browser sheet closes and the app opens again. ACCOUNT shows "Signed in" and the email. "Your data" shows. On iOS, the sheet goes back to the app and the sign-in completes (the #207 defect class). | P0 | owner | — |
| AUTH-02 | Force-quit. Open the app. Wait 1 min. | ACCOUNT still shows "Signed in". | P0 | owner | — |
| AUTH-03 | "Sign out" → "Sign out of Qariah?" → "Sign out". | ACCOUNT shows "Sign in to Qariah". Favorites, downloads, bookmarks and notes stay. (Android: the closed sheet title under the tab bar is known #267.) | P0 | owner | — |
| AUTH-04 | Sign in with account A again. Wait 1 min. On the RC, use an account with 51 or more QF notes (the notes list pages at 50, #255). | QF notes and reflections come back with no duplicate. On the RC, all notes come back (the count matches QF). No "Restore favorites" card shows when the restore was done before. | P0 | owner | — |
| AUTH-05 | 1. Signed in as A, add a note (it syncs). 2. Sign out. 3. Sign in as B. 4. Sign out. 5. Sign in as A. | After step 3: A's QF-linked notes and their Mushaf markers are gone. Local-only notes, bookmarks and the player data stay. B's QF notes, if any, come back. After step 5: A's notes come back (the local rewayah and creation time can differ, by design). | P0 | owner | — |
| AUTH-06 | Two devices, account A. 1. Add a note on device 1. 2. Open the app on device 2. 3. Edit on device 1. 4. Delete on device 1. 5. Force-quit and open both. | Device 2 shows the note, then the edit. After the delete, neither device shows the note. It does not come back after the relaunch. | P1 | owner | — |
| AUTH-07 | **RC only** (on 2579 the post goes to prelive, but the links point to quranreflect.com). 1. Long-press a verse → "Publish Reflection". 2. Open Collection → Reflections. 3. Edit it. 4. "Remove Reflection". 5. Repeat in Warsh on a split verse. | The reflection shows in Reflections and on QuranReflect. The edit replaces it (a new post; likes go, known #256). After the remove, QuranReflect does not show it. After a relaunch, the Warsh verse sheet shows "Edit Reflection" and no duplicate note shows (`e7bdfa16`). | P1 | owner | — |
| AUTH-08 | Signed in. Set the clock 2 h ahead (or wait 1 h). Add a note. | ACCOUNT still shows "Signed in". The note reaches QF. | P1 | owner | — |
| AUTH-09 | Signed in. 1. Turn on airplane mode. 2. Set the clock 2 h ahead. 3. Open the app and add a note. 4. Turn off airplane mode and open the app again. | ACCOUNT stays "Signed in" offline (M1). The note syncs in 1 min or less after the network comes back. | P1 | owner | — |
| AUTH-10 | **RC only** (the v1 restore keys on sha256(email); on 2579 it passes only when the prelive account email is the v1 email). Account with v1 data, first sign-in on the device. Tap "Restore favorites". | The restore completes ("Restore complete"). Favorites show. "Your data" shows "Re-check Qariah v1 account". | P1 | owner | — |
| AUTH-11 | "Your data" → "Export my data". Then "Import from file" with that file. | "Export ready" shows and the share sheet has the file. "Import complete" shows. No item shows two times. | P2 | owner | — |
| AUTH-12 | 1. Start a sign-in and cancel the browser sheet. 2. On a fresh install, sign in from the first-run sign-in screen. | Step 1: the app shows the sign-in screen again, with no error loop. Step 2: the first-run screens end on Listen, signed in. | P1 | owner | — |

### 3.7 Verse actions and reflections (`VRS`, `RFL`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| VRS-01 | Long-press a verse, signed in. Then long-press a verse that has similar verses (for example Al-Baqarah 2:2). | The sheet shows "Play from Here", "Repeat", "Bookmark", "Add Personal Note", "Publish Reflection", "Translation", "Tafseer", "Theme", "Community Reflections", Copy and Share. The second verse also shows "Similar Verses". The sheet does NOT show "Highlight" or "Word by Word" (flags off). | P0 | both | — |
| VRS-02 | 1. "Bookmark" a verse. 2. Open Collection → Bookmarks → the item. 3. "Remove Bookmark". | The verse gets a teal tint (was yellow in production). Bookmarks lists it. The tap opens the reader at that verse. After the remove, the tint and the list item go. | P0 | both | — |
| VRS-03 | "Add Personal Note" → save. Then "Edit Personal Note". Then remove it. | Collection → Personal Notes shows the note, then the edit. After the remove, the note is gone. | P1 | owner | — |
| VRS-04 | Share → "Share as Text", "Share as Image", "Share Link". Also Copy. | Each opens the share sheet with the verse. The text has the Arabic, the translation and the verse reference. Copy puts the same text on the clipboard. | P1 | owner | — |
| VRS-05 | Open "Translation", "Tafseer", "Similar Verses" and "Shared Phrases". Drag-select 3 verses → "Play Selection". | Each screen shows content (Saheeh International by default). The selection plays the 3 verses. | P2 | both | — |
| RFL-01 | Settings → Mushaf Settings. Find "Community Reflections". | The switch sits after "Thematic Highlighting". The help text is "Show community reflections under each ayah in list view". No "Learn more about QuranReflect" link (Pass A, owner item (i)). | P1 | agent | — |
| RFL-02 | **RC only** (2579 reads reflections from apis-prelive, so an absent card is a false fail). List view, switch ON. Scroll Al-Baqarah. Tap "View N more". Turn the switch OFF. | A reflection card shows under the Arabic line of verses that have reflections. The link opens QuranReflect in the browser (home feed, known #99). OFF hides every card. | P1 | owner | — |
| RFL-03 | **RC only** (on 2579, "No reflections yet" is a false pass). Long-press a verse → "Community Reflections". Then do it for a verse with none. Then do it offline. | The popup lists reflections, with no Arabic verse and no "View all" footer. An empty verse shows "No reflections yet". Offline: no crash. | P1 | owner | — |

### 3.8 Hidden features (`FLG`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| FLG-01 | Visit each tab, a reciter profile, the full player, the verse sheet and Search → Browse All → filter. | No Adhkar row or screen. No "Uploads" card in Collection and no Uploads tab on a profile. No ambient-sounds control in the full player. The filter sheet "Filter Reciters" shows "Rewayat Types" and no "Recitation Styles". No DEVELOPER section in Settings. iOS shows no notification prompt (push is off). Android 13+ shows one prompt, for the media notification only. | P0 | agent | `regression/collection/collection-grid.yaml` (Collection cards) |
| FLG-02 | Take screenshots of the same screens on production and on 2579: Listen, Collection, Settings, Mushaf Settings, verse sheet, full player, reciter profile. Compare them. | The only differences are the expected ones: the "Download all surahs" button, "Copy debug ID", "Remove Reflection", the reflections switch place and the teal bookmark tint. Any other new control is a Pass A leak: report it. | P0 | agent (Android), owner (iOS: 1718 is only in the App Store) | — |

### 3.9 Listen, reciter profile, search and downloads (`LST`, `RCP`, `SRC`, `DLD`)

QP-03 covers the Listen rows. QP-04 covers the single-rewayah profile.

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| LST-02 | "Browse by" → Reciters, then Surahs, then Shuffle. | Reciters opens the reciter grid. Surahs opens the surah list. Shuffle plays a recitation in 5 s or less. Android shows a toast. iOS shows nothing (known #220). | P1 | both | — |
| LST-03 | Tap a "Browse by Rewaya" card (Warsh). Go back. Tap a "Browse by Country" card (Algeria). | Each card opens a reciter list with the count on its card (Warsh: 21 on 2026-10-13; Algeria: 5). | P1 | agent | — |
| LST-04 | Search → Browse All → filter → Warsh → Apply. Then Reset. | Browse All lists reciters. After Apply, only Warsh reciters show. Reset shows all again. | P1 | agent | `regression/search/browse-all.yaml` |
| RCP-02 | Open a reciter with 2 or more rewayat (for example Saima Yaqoob, 5). Change tabs. | Each tab shows its surah list. | P1 | agent | — |
| RCP-03 | Tap the star. Force-quit and open the app. | The star turns gold. Collection → Reciters counts it, after the relaunch too. | P1 | both | — |
| RCP-04 | New feature. 1. Tap the download button ("Download all surahs") on a reciter with few surahs. 2. On a second reciter, start it and tap again. 3. Start it on a third reciter and go back. 4. Turn on airplane mode and play the step 1 surahs. | Step 1: a percent shows, then "Download Complete" and a check mark. Step 2: "Download Stopped" with the count. Step 3: the batch stops with no alert. Step 4: all finished surahs play offline. | P1 | agent | — |
| SRC-01 | Search tab → "Search surahs or reciters" → type `baqara`. With the keyboard still open, tap the result. | Al-Baqarah shows with "Hafs". One tap opens it (Bayaan #298). | P1 | agent | `regression/search/search-results.yaml` |
| SRC-02 | Search a reciter name (for example `Zaynab`). Tap the result. | The reciter profile opens. | P2 | agent | — |
| DLD-01 | 1. Surah ⋯ → "Download". 2. Open Collection → Downloads. 3. Turn on airplane mode (Android: `cmd connectivity airplane-mode enable`). Play the surah and seek. | The surah options show "Downloading N%", then "Downloaded". Downloads lists it. It plays and seeks offline. | P0 | agent (Android), owner (iOS) | — |
| DLD-02 | Remove one download. Then Settings → Storage → "Remove all downloads". | Each removal deletes the item. The Storage numbers go down. "All downloads have been removed." shows. | P1 | agent | — |
| DLD-03 | Settings → Translations & Tafaseer. Start a translation download. Start a second one at once. | The second shows "Please wait until the current download completes before starting another." The first completes. | P1 | agent | — |

### 3.10 Links and Settings (`LNK`, `SET`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| LNK-01 | Share a reciter, a surah and a verse. Open each link from Notes or Messages. | Links start with `https://qariah.org/` (PR #515), for example `https://qariah.org/reciter/<slug>`. Each opens the browser at qariah.org (#516: the `.well-known` files are not live). | P1 | owner | — |
| LNK-02 | With the app closed, then open: `qariah://quran/2/255`, `qariah://mushaf/50`, `qariah://reciter/zaynab-talha/1` (use `xcrun simctl openurl booted <url>` or `adb shell am start -a android.intent.action.VIEW -d <url>`). | Each opens the right screen. The reciter link plays Al-Fatihah by Zaynab Talha and opens her profile. Cold and warm opens both work. | P1 | agent | — |
| SET-01 | Open Settings. Scroll to the end. | Sections: ACCOUNT, APPEARANCE, QURAN, AUDIO & PLAYBACK (Android also shows "Background Playback"), APP & DATA, FEEDBACK, ABOUT QARIAH, PRIVACY. No DEVELOPER section. Mushaf Settings opens. | P0 | agent | `regression/settings/settings-subscreens.yaml` (Android) |
| SET-02 | APPEARANCE → Dark, then Light, then Auto. Change the system theme. | Dark makes the app dark. Light makes it light (upstream fix `21cdef93`). Auto follows the system. | P1 | agent | `regression/settings/theme.yaml` |
| SET-03 | Turn "Share anonymous usage data" OFF. Force-quit and open the app. | The switch is still OFF. | P1 | both | — |
| SET-04 | Tap "Copy debug ID". Then "Help & Support". | "Debug ID copied" shows. The mail draft has the debug ID block in the body. | P2 | owner | — |
| SET-05 | Open About Qariah, Credits, What's New, Terms of Service, Privacy Policy, Write a Review, Feature Requests. | About shows 3.2.2 and 2579. Each page or link opens. No crash. | P2 | both | — |

---

## 4. Tier 3 — Deep checks

### 4.1 Edge cases (`EDG`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| EDG-01 | Device storage full (QARIAHV2-20). Android emulator: fill the disk with `adb shell dd if=/dev/zero of=/sdcard/fill.bin bs=1048576 count=<N>` until 30 MB or less is free. Change the theme, add a favorite and a bookmark. Free the space. Relaunch. | The toast "Your device is out of storage" / "Changes aren't being saved. Free up space." shows one time only. No crash. Data from before the fill is still there after the relaunch (no reset to defaults). | P0 | agent | — |
| EDG-02 | Upgrade 2027 → 2579 with 300 MB or less free. Open the Mushaf in Hafs, then in Warsh. | The page shows, or "Couldn't load the mushaf" with "Try again" (no spinner that never ends). After you free space, "Try again" shows the page. A Warsh failure shows "Couldn't load Warsh" / "Showing Hafs instead." | P1 | agent | — |
| EDG-03 | Airplane mode on, app used before. Cold start. Open a reciter. Tap a surah that you did not download. Play a downloaded surah. | Listen shows the cached catalog in 10 s or less. The stream does not play, with no crash; the result matches production. The downloaded surah plays. | P1 | both | — |
| EDG-04 | Fresh install with no network. Go through the first-run screens. | Listen shows the bundled catalog (`bundleFirstCatalog`). Sign-in fails with a message or a cancel. No crash. | P1 | agent | — |
| EDG-05 | Turn on airplane mode (`cmd connectivity airplane-mode enable`) during a single download, then during "Download all surahs". Turn the network on and try again. | The single download stops with no crash and no false "Downloaded". The batch shows "Download Finished" with the failed count. The second try completes. | P1 | agent | — |
| EDG-06 | Airplane mode on while the QF sign-in page is open. Close it. Turn the network on. Sign in. | The app stays signed out with no spinner that stays. The second sign-in works. | P1 | owner | — |
| EDG-07 | Slow network: `adb emu network delay gprs` and `adb emu network speed edge`; on iOS, the Network Link Conditioner "Very Bad Network". Play a stream, open a profile, open reflections. | Each screen shows a load state, then content or a message. No crash. No freeze longer than 1 s. | P2 | both | — |
| EDG-08 | QF 401, 5xx and 429 (no device trigger without a proxy). Run `BAYAAN_OVERLAY_DB_DIR=bundled npx jest services/auth services/userState`. | All suites pass. They hold the H1, M1, M2, M4 and notes page-size rules (`qfOAuth.test.ts`, `AuthContext.test.tsx`, `syncQueue.test.ts`, `accountCleanup.test.ts`, `notes.listNotes.test.ts`). | P1 | agent | — |
| EDG-09 | Start "Download all surahs". Force-stop the app in the middle (`adb shell am force-stop com.qariah.app`, or swipe it away on iOS). Relaunch. | No crash. A surah marked "Downloaded" plays offline. A new "Download all surahs" completes the rest. | P1 | both | — |
| EDG-10 | Signed in. Add a note. Force-quit in 1 s or less. Relaunch. | The note is on the device. It syncs in 1 min or less, with no duplicate. | P1 | owner | — |
| EDG-11 | Android: `adb shell settings put global always_finish_activities 1`. Open a profile, the full player and the reader at page 50. Go home and back each time. Set it back to 0 after. | No crash. The app shows the same screen or Listen. Audio that played continues. | P1 | agent | — |
| EDG-12 | Android: pause, go home, run `adb shell am kill com.qariah.app`. Open the app. | A cold start shows the last screen and the mini-player track. | P1 | agent | — |
| EDG-13 | OEM kill (Samsung One UI, Xiaomi). Play, lock for 30 min. | The audio continues, or the prompt "Keep audio playing in the background" shows at the next open, with "Open Settings". | P1 | owner | — |
| EDG-14 | Low Power Mode (iOS) or Battery Saver (Android). Play 10 min in the background. Turn 20 Mushaf pages. | The audio continues. The pages turn with no freeze. | P2 | owner | — |
| EDG-15 | System dark mode, theme Auto. Visit each tab, the reader, the full player and the sheets. Relaunch. | Every screen is dark. No white flash between screens. The splash uses the dark style. | P1 | both | — |
| EDG-16 | Largest text: iOS Larger Text at the maximum, Android `adb shell settings put system font_scale 1.3`. Visit Listen, Settings, the full player, the sign-out sheet and the verse sheet. | No key text is cut off. You can tap every button. | P1 | both | — |
| EDG-17 | Device language Arabic. Visit each tab and the reader. Compare with production on the same device. | The layout direction is the same as production. Mushaf pages turn in the same direction. No crash. (Arabic UI comes in Pass C.) | P2 | both | — |
| EDG-18 | VoiceOver (iOS) and TalkBack (Android). Move through the mini player, the full player and the verse sheet. | iOS: each mini-player control is its own element with a label (#404). Android: record whether TalkBack reaches the full-player controls (open check #260). | P1 | owner | — |
| EDG-20 | iPad. The archived `ios/Qariah/Info.plist` (lines 94–95) sets `UIRequiresFullScreen` to false, so Split View and Stage Manager work (`app.config.ts:70` says true, but the committed plist wins). 1. Open the reader in Split View. 2. Drag the divider to 3 widths. 3. In a Stage Manager window, resize the window 3 times. | Each live resize shows 0 bad frames and keeps the page. The page fits the new width in 1.5 s or less. No crash (open check #269). | P1 | owner | — |

### 4.2 Stability (`STB`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| STB-01 | Each day of the soak, read Sentry release `com.qariah.app@3.2.2+2579` (or filter `dist:2579`). Run `node scripts/release-health.mjs --release=3.2.2+2579 --dry-run`. Run `node scripts/play-vitals.mjs rates --dims=versionCode --days=7`. | No new fatal issue first seen in 2579 on a real device without a known cause. Record the crash-free rates and the session count (an internal beta rarely reaches 50 sessions; see exit criterion 6). Play: an absent row means "too few users", not a pass. | P0 | owner | — |
| STB-02 | Soak: play Full Quran (Zaynab Talha) or a playlist of 10 or more surahs, screen off, for 2 h. On Android, run `adb shell dumpsys meminfo com.qariah.app` at the start and at the end. | The audio still plays after 2 h, and the track moved on. No crash. The PSS grew 20% or less. Record the battery drop next to production on the same device. | P0 | owner | — |
| STB-03 | Pixel 3 (low RAM). Tap play on 10 surah rows fast. Open and close the full player 20 times. Change tabs 30 times fast. Open and close the verse sheet 20 times. | No freeze: a tap gets a response in 1 s or less. One stream only. No crash. | P1 | both | — |
| STB-05 | Android release build. Swipe 100 Mushaf pages in 10 min. Read `dumpsys meminfo` TOTAL PSS at pages 20, 50 and 100. | PSS at page 100 is 15% or less above page 20. No low-memory kill. | P1 | agent | — |
| STB-06 | Android: `adb shell am crash com.qariah.app`. Open the app 3 times. | Each launch reaches Listen. Data stays. No crash loop. | P1 | agent | — |
| STB-07 | Pixel 3: cold start 10 times. Press BACK or VOLUME while the splash shows. | No "isn't responding" dialog. No `ANR in com.qariah.app` in `adb logcat`. A physical device sends one `boot_splash_flag_resolved` per process, and its variant is not `treatment` (the flag targets build 2027 only). | P1 | both | — |
| STB-08 | Physical device, release build, analytics ON. Launch, play, open the Mushaf. | PostHog gets `cold_start_began` and `splash_hidden` with `$app_build` 2579. Sentry events carry the boot breadcrumbs (checks the Task 7 moves). With analytics OFF, no new PostHog events arrive. | P1 | owner | — |

### 4.3 Performance (`PERF`)

Release builds only. Same device, same data, production first. Do one warm-up launch after each install. On Android, use `scripts/perf-measure-android.sh --label prod-2027`, then install 2579 with `adb install -r` and run `--label beta-2579`. ROT-01 holds the rotation-time bar.

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| PERF-01 | Pixel 3 cold start: section 1 of the script (`am start -W -S`, 5 runs). Read the TTI from the screenshot set (the first frame with content). Before the 2027 run, record the device's `nonblocking_splash_v2` variant (PostHog `boot_splash_flag_resolved` for that device, or `cold_start_began` property `prev_process_boot_splash_mode`). | 2579 median TotalTime is 10% or less above 2027. TTI is 300 ms or less above 2027. If 2027 ran `treatment`, record it next to the result: the two splash paths differ. | P0 | agent | — |
| PERF-02 | Warm start: home, then `adb shell am start -W -n com.qariah.app/.MainActivity`, 5 runs. | 2579 median is 10% or less above 2027. | P1 | agent | — |
| PERF-03 | iPhone cold start: screen video from the icon tap to Listen content, 5 runs, 1718 and then 2579 on the same phone. | 2579 median is 10% or less above 1718. | P1 | owner | — |
| PERF-04 | Listen scroll: section 4 of the script (`dumpsys gfxinfo`, 4 swipe cycles). | Janky frames are 5 points or less above 2027. The 90th percentile is 4 ms or less above 2027. | P1 | agent | — |
| PERF-05 | Mushaf page turn: reader page 50, reset `gfxinfo`, 20 swipes, read `gfxinfo`. iOS: screen video. | Android janky frames are 5 points or less above 2027. iOS shows no visible stall. | P1 | both | — |
| PERF-07 | Memory: the script with `--mushaf` (PSS on a page in the reader), then 10 min in the reader. | 2579 PSS is 15% or less above 2027 on the same page. | P1 | agent | — |
| PERF-08 | Cold start, then open the Mushaf in the first 5 s. Record the install size on each build. | The page shows in 3 s or less (`deferMushafPreload`). Record the size; it does not gate. | P2 | both | — |

### 4.4 Device matrix (`DEV`)

| ID | Steps | Pass when | Pri | Who | Maestro |
|---|---|---|---|---|---|
| DEV-01 | Install the oldest iOS simulator runtime that Xcode 26.5 accepts (Xcode → Settings → Components, or `xcodebuild -downloadPlatform iOS -buildVersion <version>`). Run the smoke flows and ROT-01 on a Release simulator build. | The smoke flows pass (except #219 on iOS 26). ROT-01 passes. Record the runtime version. If it is above 16.4, record the gap from 16.4. | P1 | agent | `smoke/` |
| DEV-02 | In PostHog, query the share of distinct iOS devices on build 1718 in the last 30 days with `$os_version` below 16.4. | Record the share. These users cannot get 3.2.2 (minimum iOS 16.4) and stay on 1718. Above 2%: the owner decides before the release. | P1 | agent | — |

| Device | OS | Team has it? | Cases that need it |
|---|---|---|---|
| iPhone on the minimum OS | iOS 16.4 | **No** physical device. Installed simulator runtimes: iOS 18.2, 18.4, 18.6, 26.5. DEV-01 adds the oldest runtime that Xcode accepts. | DEV-01, DEV-02, UPG-06, PLY-01, BGA-01, ROT-01 (#269) |
| iPhone, iOS 18 | 18.x | Simulator "iPhone 16 Pro (iOS 18.2) boot-gate" — yes. Physical — not known. | All iOS `agent` cases; PLY-01 (`FloatingPlayer`) |
| iPhone, iOS 26 | 26.x | Simulators on 26.5 — yes. Owner's physical iPhone — yes (iOS version not recorded). | All iOS `owner` cases; PLY-01 (`MiniPlayer`) |
| iPad | iPadOS 26 | Simulators (iPad Pro 11/13 M5, iPad mini, iPad Air) — yes. Physical iPad — **not confirmed** (#269). | UPG-07, ROT-04, EDG-20 |
| Low-RAM Android | Pixel 3, Android 12, 4 GB | Yes (one, `8BNX1CU9Z`; not attached on 2026-10-17). | PERF-01–05, PERF-07, STB-03, STB-07 |
| Recent Pixel | Android 14 | Emulator `qariah_pixel_7` (API 34, Google APIs image, no Play Store) — yes. Physical — **no**. | BGA-03 (Android 13+ dialog), most Android `agent` cases |
| Android 15 or 16 phone | 15–16 | **No.** The Mac has only the android-34 image. | EDG-15, EDG-16 on the OS where Play reports most ANRs |
| Samsung One UI | A-series, One UI 6–7 | **No** (beta testers on the roster: A55, A35). | EDG-13, BGA-01, EDG-17 (RTL #140) |
| Xiaomi / Redmi | MIUI / HyperOS | **No** (tester Redmi Note 9 on the roster). | EDG-13, STB-03 |
| itel / TECNO | Android 11–13, low end | **No** (the vc1717 ANR cluster). | STB-07 |
| Android tablet | Android 14 | No physical. An agent can make a `pixel_tablet` AVD on the installed android-34 image. | ROT-06 |
| BrowserStack App Automate | — | **No minutes since 2026-09-07.** It also has no audio, no A-series and no lock screen. | None today |

---

## 5. Exit criteria (go / no-go for a production promotion)

**Go** only when all of these are true:

1. The RC is a `qariah-main` build after PR #583 merges, with QF production and `com.qariah.app`. Its build log says `QF env: production`. Its build number is above 2579 (the Play floor).
2. The Tier-2 release boot gate passes on the RC on both platforms (hard-rule #5). Android smoke is 4/4. iOS 18 smoke is 4/4.
3. Tier 1 passes on the RC on one iPhone and one Android test phone.
4. Every P0 case passes on both platforms. Each P1 fail has a written owner decision.
5. UPG-01 to UPG-05 pass on the RC with real production data on both platforms. Any data loss is a no-go.
6. Two parts:
   - Internal beta: a soak of 3 days or more with no new fatal issue (STB-01). An internal beta cannot give 50 organic sessions, so the crash-free rates do not gate here.
   - Production ramp: at the first step (Play) and on the first days of the iOS phased release, crash-free sessions are 99.5% or more and crash-free users 99.0% or more, from 50 or more organic sessions (`node scripts/release-health.mjs --release=<version>+<build>`). Do not go to the next step before this is true.
7. No new fatal Sentry issue (crash or ANR) first seen in 2579 or the RC on a real device, unless it has a known cause.
8. No rise against production, per 1,000 sessions, in these Sentry messages:
   - `slow-cold-start`, `splash-hide-timeout` and `reciter-profile-surahs-stalled`: `scripts/sentry-triage.mjs` reads them.
   - `screen-content-stalled`, `mushaf-settings-hydration-timeout`, `persist-read-failed` and `persist-write-suppressed`: no script reads them. In Sentry Issues, search `message:"<name>" release:com.qariah.app@<version>+<build>` for each name. Divide the event count by the release's session count from Release Health. Do the same for the production release.
9. At each staged-rollout step on Play: the user-perceived ANR rate stays below 0.47% and the crash rate below 1.09% for the RC versionCode. Neither is above vc2027 in the same window. Otherwise, stop the ramp.
10. PERF-01 to PERF-05, PERF-07 and the ROT-01 time bar pass on the Pixel 3 and on one iPhone.
11. `node scripts/asc-phased-release.mjs status` does not say NOT CONFIGURED for the new iOS version (TECH_DEBT #188).
12. The owner closed the GATE 2 items: Pass A visible changes (i), the sign-out dialog copy (j), the H3 trade-off (g, #256).
13. The owner recorded a decision on DEV-02 (the users below iOS 16.4).

**No-go** at once for any of these: data loss after an upgrade; a crash at launch on any matrix device; audio that stops in the background on the Pixel 3 or the iPhone; a failed QF sign-in on the RC; a Mushaf font that does not show text.

---

## 6. Known issues (do not report again)

| ID | What you see | Platform |
|---|---|---|
| #258 | The queue shows no remove ✕ on any row. | Both |
| #262 | The mini player shows a placeholder image for some reciters (for example Zaynab Talha). | Both |
| #264 | List and Vertical modes: a landscape → portrait turn shows an image that gets smaller over an empty page for 3–5 frames. | iOS |
| #265 | List view + Horizontal in landscape shows an empty grey page all the time (production too). | Both |
| #266 | A portrait → landscape turn shows a blank of about 0.4 s. | Android |
| #267 | The closed sign-out sheet shows "Sign out of Qariah?" at the bottom of Settings, under the tab bar. | Android |
| #269 | Rotation on a physical iPad, in a Stage Manager window and on iOS 16.4–17 is not proven. **Do report your result.** | iOS |
| #261 | A deep link that arrives while the Mushaf settings sheet is open opens under the sheet. | iOS |
| #260 | Android tools cannot see the full-player controls. **Do report what TalkBack does.** | Android |
| #220 | Shuffle shows no message. | iOS |
| #213 | Mushaf playback shows the Listen reciter on the lock screen (production too). | Both |
| #49 / #166 | The Mushaf player and the Listen player are separate. | Both |
| #99 | "View N more" opens the QuranReflect home feed, not the verse. | Both |
| #36 | The Mushaf player offers Zaynab Talha only, the one reciter with verse timings. In the full player, other reciters show "Verse tracking unavailable" or no highlight. | Both |
| #256 | An edit of a reflection pulled from QF makes a new post. Its likes and comments go. | Both |
| #255 | When the notes list stops at its page cap, the app lists the notes again at each launch. | Both |
| #251 | When the token refresh fails again and again, the app shows no message. | Both |
| #215 / #192 | The out-of-storage toast shows once per session only. After a failed first read, a store saves nothing until the next launch. | Both |
| #516 | Share links open the browser, not the app. | Both |
| #70 | A partial recitation that the ops console uploaded plays no audio. | Both |
| #111 / #71 | The Android splash shows no logo. The splash logo has a faint line. | Android / both |
| #219 / #259 | Maestro flow faults on iOS (not app faults). | iOS |
| Note (no id) | An audio file shared into Qariah (Android share sheet, iOS share extension) imports and opens the "organize recitation" sheet, although `userUploads` is false. Production does the same. | Both |

**Beta-only behaviour (not defects in 2579):**

| Ref | What you see |
|---|---|
| B-1 | QF data is prelive (the QF test environment). Your production notes and reflections do not show. |
| B-2 | iOS "Qariah Beta" is a separate app with its own data. |
| B-3 | Verdict (Claim B): an upgrade on a production-environment build is SAFE for user data. The token keys `qariah.auth.v2.*` do not change. Production never wrote `@qariah:qfAccountHash`, so the first check calls `adoptLegacyFlags` and returns `first` (`services/userState/accountCleanup.ts:231-233`). Only the `switched` branch (`:234-236`) deletes notes. A `/userinfo` error or no network returns `{error, stage: 'userinfo'}` and deletes nothing (`:214-220`; `UserStateContext.tsx:180`). A refresh clears the tokens only on 400 or 401 (`services/auth/qfOAuth.ts:406`). On prelive 2579, an upgrade over a signed-in production install gives a sign-out only. For the environment switch on one device, read rule 1.1 #6. |
| B-4 | The non-blocking splash (#223) is off: `nonblocking_splash_v2` targets build 2027 only. |
| B-5 | "Word by Word", Highlight, Adhkar, Uploads and ambient sounds are hidden by flags. |

---

## 7. Coverage appendix

### 7.1 Changes and the cases that cover them

| Change in the delta | Ref | Cases |
|---|---|---|
| Expo SDK 55 → 56, RN 0.85, React 19.2.3, native libraries | PR #257 (`ffe3f8fb`) | All; first UPG, PLY, BGA, MSH, ROT, PERF, STB |
| iOS deployment target 15.1 → 16.4 | PR #257 | DEV-01, DEV-02, UPG-06 |
| "Download all surahs" for a reciter (upstream #307) | PR #257 | RCP-04, EDG-05, EDG-09 |
| RFC-019 bundled timings (Zaynab Talha follow-along) | PR #264 (`d5d9ff86`) | PLY-08, MSH-08 |
| `SurahItem` and `SurahCard` scalar selectors; `PlayerSheet` mount gate; backdrop touch fix | PR #264 (`b1e3b3f2`), PR #274 (`2f03e8ae`) | PLY-03, STB-03, PERF-04 |
| Share-intent manifest dedup | PR #264 (`3d644b9a`) | §6 note (share import) |
| Sprint 41 and 42 upstream batches: Skia paragraph disposal, page-cache bound, analytics opt-out race, `orientationKey` merge fix | `f8811e29`, `3b7d4765` | STB-05, PERF-07, SET-03, ROT-01 |
| Mini-player ✕ added, then removed (net: no ✕); space between items; iOS 26 center position | PR #274, `55405337`, PR #445 | QP-05, PLY-01 |
| `playOpId` load-race guard; check after `play()` | PR #274 (`8a85e5f0`), `3885b659` | PLY-03, PLY-04 |
| Reflections external-link guard | PR #299 | RFL-02 |
| Copyable debug ID in Settings and in feedback mail | `abc54961` | SET-04, FLG-02 |
| "Still loading…" stall work removed | PR #417 (reverts `74a571ff`, `ba71aa80`, `81cdc406`, `a5a8004a`, `25b90da6`, `ab5624d1`, and parts of `c9d7ba1f` and `3c06b537`) | PLY-01 |
| Intro card button on iPad; iPad intro card overlap | PR #360, PR #386 (#351) | UPG-06, UPG-07 |
| Mushaf landscape: safe area, QCF metrics, blank page, page labels | PR #386 (#349, #364, #358), PR #485 (#484) | MSH-01, MSH-03, ROT-02 |
| Hydration guard on all persisted stores; write replay | PR #390 (#331), PR #459 | UPG-01–04, EDG-01 |
| v1 restore: zero-merge alarm, write loss | PR #390 (#389), PR #406 (#403) | AUTH-10 |
| iOS mini-player accessibility | PR #406 (#404) | EDG-18 |
| Out-of-storage toast | PR #406 (#405) | EDG-01 |
| Boot restore waits for the player | PR #422 | QP-07, PLY-04, UPG-04 |
| Android non-blocking boot splash (flag) and ANR v2 port | PR #451, PR #507 (`cde7a184`), PR #471 | STB-07, PERF-01 |
| Root error boundary with a recovery screen | PR #468 (#456) | Not on device (§7.2) |
| Skia paragraph dispose barrier (rotate crash QARIAHV2-3X) | PR #468 (#466) | ROT-03, ROT-05 |
| Share base URL `https://qariah.org` | PR #515 | LNK-01, MSH-05 |
| Dead flags and lint undo; 24 files back to upstream format | PR #581, `3a11aac4` (#229, #230) | QP-03, FLG-01, FLG-02 |
| Pass A — rewayah verse units in the Mushaf (select, paint, list modes, scroll to a verse) | `817bc20b` (`0087254f`, `a54cbe78`, `d1f247b4`, `bedf2742`) | QP-12, MSH-04, MSH-05 |
| Pass A — marks, notes and Collection in the rewayah's own verse numbers | `817bc20b` (`34041594`, `7d744e63`, `c58a3707`, `80978dc7`, `926c0f85`) | MSH-05, VRS-02, VRS-03, UPG-02 |
| Pass A — player and audio for rewayat (Play from Here, follow, repeat, "Verse tracking unavailable", pause on a new start) | `817bc20b` (`ca0939a1`, `86394073`, `d835f194`, `697b8445`, `12324179`) | MSH-08, PLY-07, PLY-08 |
| Pass A — share and copy name the exact rewayah verse | `817bc20b` (`2b5f6093`, `4a45b289`, `e47dfb1d`, `e520c1a7`) | MSH-05, VRS-04 |
| Pass A — search in the rewayah on screen; bookmark chips | `817bc20b` (`789f0718`, `8aa6c2fc`, `19ab246a`) | MSH-07 |
| Pass A — rewayah DBs (official texts, content-addressed copies, load error and retry, fallback notice, basmala) | `817bc20b` (`3f38914d`, `b92736a0`, `aa5dc73d`, `e77808e4`, `dffe9b3e`, `a02222a8`) | UPG-01, QP-12, MSH-04, EDG-02 |
| Pass A — page draw (span model, "Show Differences" legend, Hafs-only tajweed, IndoPak gate, layout cache key) | `817bc20b` (`76f073c6`, `e012aa6b`, `87d759e7`, `76371217`, `ee43933f`) | MSH-03, MSH-04, UPG-03 |
| Pass A — notes table fix; ordered annotation writes | `817bc20b` (`07387eb1`, `893a3047`, `4bce5eaa`) | UPG-02, VRS-02, VRS-03 |
| Pass A — RFC-018 reflections seam; switch moved; popup changed; v17 migration | `817bc20b` (`49f81098`, `48aef0de`), Sprint 45 T3 | RFL-01–03, UPG-02 |
| Pass A — Qariah fixes back from upstream: teal bookmark tint, theme picker, translations download guard, Mushaf header on shared pages | `817bc20b` (`b61354cc`, `21cdef93`, `e6908ba2`, `79eb23ec`) | VRS-02, SET-02, DLD-03, MSH-07 |
| Pass A — `keyboardShouldPersistTaps` (Bayaan #298) | Sprint 45 T3 | SRC-01 |
| Clear cache pauses first | `0daa40d1` (#235) | QP-08 |
| Early play waits for the player | PR #425 (`70cf5383`, #218 part 5) | QP-07, PLY-04 |
| `removeFromQueue` state; pause and lock-screen clear on an empty queue | `ef9c53ff`, `8c13a7a2`, `4a2f2a9d` (#237) | QP-08, PLY-06 (✕ blocked, #258) |
| Boot code moved out of upstream files | Task 7 (#243) | UPG-06, STB-08 |
| QF fixes H1, M1, M2, H3, M4; notes page size and cursor | Task 8 (#244), `ef9fc07d`, `c8282180` | AUTH-04–09, EDG-08 |
| Pulled post linked to a split-verse note | `e7bdfa16` | AUTH-07 |
| `expo-auth-session` removed; MMKV pinned 4.2.0 | `75e4c326` (#231, #232) | AUTH-01, UPG-04 |
| Associated domains and App Links filter | `c1c4e592` (PR #518) | LNK-01 |
| Mushaf DK readiness; settings hydration timeout | `e68eeec7`, `f2ebfc6a` | UPG-04, EDG-01 |
| iOS rotation stage; iPad spread page | `f6f8df93` (`modules/rotation-stage`, `pageForSpread`) | QP-10, ROT-01–07, EDG-20, DEV-01 |

### 7.2 Changes not tested on a device, with the reason

| Change | Reason |
|---|---|
| Daily-loop, ops, rollout, CI and docs PRs: #262, #280, #281, #297, #298, #300, #310, #311, #315, #318, #319, #333, #334, #336, #342, #345, #359, #361, #362, #367, #370, #374–#377, #380, #381, #383, #384, #393, #395, #408, #413, #418, #444, #448, #460, #461, #464, #465, #467, #469, #470, #487, #489, #490, #493, #498–#503, #505, #508, #509, #511–#514, #524–#530, #537–#545, #549, #554, #559–#561, #572–#575, #577, #582, #598 | Scripts, workflows, docs and git settings only. #370 and #418 change code comments and tests only. The app binary does not change. |
| Sprint 45 T11 (Play token helper, script helpers), T13 (upstream drafts), T14 (decisions) | Tools and docs only. |
| Telemetry: v1-restore and sign-in funnel events (PR #302, #304, #306, #309), `signed_in` super property (PR #576), Sentry per-signature cap (PR #406, #399), stall buffer (PR #420), memory-probe budget and fail-closed (PR #352, #411), playback-health events (PR #417) | Report-only, with no UI. STB-08 checks that events arrive; the dashboards check the content. |
| Root error boundary recovery screen (PR #468, #456) | No safe way to cause a render error in a release build. Jest covers it (`components/__tests__/ErrorBoundary.test.tsx`). |
| Non-blocking splash treatment arm (PR #451, #507) | The flag targets build 2027 only, so 2579 never runs the treatment. |
| Flag-off features: `adhkar`, `userUploads`, `ambientAudioOverlay`, `wordByWordTransliteration`, `pushNotifications`, `coloredHighlights` | Off in `config/featureFlags.ts`. FLG-01 checks only that they stay hidden. |
| Pass A test, CI and data-gate commits (goldens, sqlite adapter, Argent flows, Quran data gates, `native-build.yml` `bb92f5b7`) | Tests and CI only (#252 is an owner decision). |
| Upstream version bump to 2.3.0 (`e6b4d1e6`) | The app version comes from `scripts/generate-version.js`. SET-05 checks 3.2.2. |
| `removeFromQueue` on a device | Blocked by #258 (no ✕). `playerStore.removeFromQueue.test.ts` covers it. |
| Cases dropped in review: EDG-19 (date and time zone), EDG-21 (car head unit; Pass B is not in this build), LNK-03 (App Links state; #516 tracks it), FLG-03 (share import; now a note in §6) | Low value for the time they cost. |

