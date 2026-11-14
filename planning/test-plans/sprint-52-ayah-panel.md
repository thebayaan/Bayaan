# Sprint 52 — Ayah side panel: feature test plan

**Status:** written 2026-11-07, before the build. Sources: Task 8 and "Rules for every task" in
`planning/sprint-52-tasks.md`, story S8 in `planning/sprint-52-plan.md`, the `reader` and `mushaf` entries of
`NOTES` in `planning/ux/385-ipad-native/review.src.html`, and the ten mocks that Task 8 names. The author did not
read the application code.
**Run step:** after the two reviews of Task 8, an agent runs this plan against the Task 8 commit on
`sprint-52-qariah-ipad`. It writes PASS, FAIL, BLOCKED or INFO in the Result column of § 1 and puts each evidence
file in `planning/test-plans/evidence/sprint-52-ayah-panel/`.
**Catalog:** Task 9 adds the ayah panel to `docs/operations/regression-test-plan.md`. § 4 gives a proposal.

## 0. How to run this plan

### 0.1 Rules for the run step

- Treat the app as a black box. Read the code only to explain a failure, and say so in the evidence.
- Do not change application code during the run. The run changes only this file (the results) and the evidence folder.
- Build the Task 8 commit as a Release simulator build with telemetry off: set `EXPO_PUBLIC_SENTRY_DSN` and
  `EXPO_PUBLIC_POSTHOG_API_KEY` empty. Follow `qariah-boot-gate-verify` for the simulator build. If you use Metro,
  start it without `CI=1`. Write `git rev-parse HEAD` and the build configuration in `evidence/.../run.md`.
- Do not write to the account of a real person. Stay signed out, except in the step that says "needs the QF test account".
- Write scratch files to `~/claude/.scratch/sprint-52-ayah-panel/`. Never write to `/tmp`.
- Start each case from a fresh launch: terminate the app, then launch it.
- Results: **PASS**, **FAIL**, **BLOCKED** (give the reason), **INFO** (record only; the spec does not fix the answer).
- Compare a screenshot with a mock by layout: position, size, order and text. Do not compare pixels. The mock page
  images are stand-ins (the notes say: crops of a DigitalKhatt capture; dark pages invert the light capture).
- Where an expected result depends on an open question (§ 3), the case names it, for example "(Q5)". Record what the
  build does. If the implementer answered the question differently, update the expected result before the run and
  say so in `run.md`.

### 0.2 Devices and widths

All iPads below are @2x: points = pixels ÷ 2. The iPhones are @3x.

| Code | Simulator (runtime) | Orientation | Window (pt) | Reader pane with the panel (pt) | Mushaf pages with the panel |
|---|---|---|---|---|---|
| L13 | iPad Pro 13-inch (M5) (iOS 26.5) | landscape | 1376 × 1032 | about 1016 | 2 (about 502 pt each) |
| P13 | iPad Pro 13-inch (M5) (iOS 26.5) | portrait | 1032 × 1376 | about 672 | 1 — 1032 ≥ 900, so a side panel |
| L11 | iPad Pro (11-inch) (4th generation) (iOS 26.5, create it) | landscape | 1194 × 834 | about 834 | 1 |
| P11 | the same as L11 | portrait | 834 × 1194 | — (centred card) | 1 |
| L11M | iPad Pro 11-inch (M5) (iOS 26.5) | landscape | 1210 × 834 | about 850 | 1 — boundary (Q10) |
| LA16 | iPad (A16) (iOS 26.5) | landscape | 1180 × 820 (the mock size) | about 820 | 1 |
| LA13 | iPad Air 13-inch (M4) (iOS 26.5) | landscape | 1366 × 1024 | about 1006 | 2 (497 pt each, the Jest case) |
| HALF | L13 with Qariah in a half-width window | landscape | about 680 × 1032 | — (centred card) | 1 |
| MINI | iPad mini (A17 Pro) (iOS 26.5) | portrait | 744 × 1133 | — (centred card) | 1 — the fallback for HALF |
| PH | iPhone 16 Pro (iOS 18.2) `boot-gate` | both | 402 × 874 | — (phone) | 1 |
| PHMAX | iPhone 17 Pro Max (iOS 26.5) | landscape | 956 × 440 | — (phone) | 1 — a phone wider than 900 pt (Q2) |

- Make L11: `xcrun simctl create "AP iPad Pro 11 4th" com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-4th-generation-8GB com.apple.CoreSimulator.SimRuntime.iOS-26-5`.
  Delete it after the run with `xcrun simctl delete <udid>`.
- Page width rule. Task 8 gives two points: a 1006 pt pane gives 497 pt pages, and an 820 pt pane gives 404 pt
  pages (today). So each page is about (pane − 12) ÷ 2. The table uses that rule. Measure each page width from the
  screenshot and record it.

### 0.3 Tools

- Screenshot: `xcrun simctl io <udid> screenshot <file>.png`. Video: `xcrun simctl io <udid> recordVideo --codec h264 <file>.mp4`.
- Rotate: the Simulator menu Device › Rotate Left (⌘←). Check the new size from the next screenshot.
- Open a page: `xcrun simctl openurl <udid> 'qariah://mushaf?page=50'` (the MSH-07 deep link).
- Taps and long-presses: Maestro (`tapOn`, `longPressOn` with a point or a text). Take a new screenshot before each point tap.
- Known trap (CLAUDE.md, 2026-10-28): on an iOS 26 iPad simulator in landscape, Maestro taps can land in the wrong
  place, and `setOrientation` does not turn the simulator. If a tap lands in the wrong place, make the same device
  type on iOS 18.6 and run the landscape steps there. Write the runtime in the evidence.
- Accessibility tree: `maestro hierarchy > <file>.json`. XCUITest sees what VoiceOver sees (CLAUDE.md, "Accessibility
  is the test surface on iOS"). The frames are in points.
- Android (AP-24 only): `~/Library/Android/sdk/platform-tools/adb`; wrap every Pixel 3 command in `scripts/with-device-lock.sh`.

### 0.4 Test data

- Settings › Mushaf Settings: Hafs. The page cases use Mushaf + Horizontal. The list cases use List + Vertical with
  Translation on (Saheeh International). English UI, light theme, signed out, network on, unless a case says otherwise.
- Before the cases, add two notes through the app: on 67:1 "Memorize ayahs 1–5 this week." (the text in the mock),
  and on 2:2 "AP seed note 2:2". Delete both after the run.
- Ayat: 2:2 and 2:3 on page 2, 1:3 on page 1 (the Mushaf mocks); 67:1 to 67:3 on page 562 (the reader mocks);
  2:255 (a long tafsir); pages 49, 50, 51 and 52 for the spread checks (the pairs are 49|50 and 51|52).

### 0.5 Order

1. AP-25 (the Tier 0 tests). If it fails, stop and report.
2. The L13 cases, then L11, then AP-08 on all five landscape devices.
3. P11, P13, HALF.
4. AP-19 (Arabic), AP-20 (dark), AP-21 and AP-22 (accessibility).
5. AP-23 and AP-24 (phones and Android).

### 0.6 Report

One table: id, result, evidence path, one line of detail. Then each FAIL with its impact in one sentence. Then the
answer that the run found for each open question in § 3.

## 1. Summary

| Id | Title | Runner | Pri | Evidence | Result |
|---|---|---|---|---|---|
| AP-01 | Tafsir opens in the side panel; 13-inch landscape keeps the spread | agent (iPad simulator: L13) | P0 | `ap-01-*.png`, `ap-01-open.mp4`, `ap-01-hierarchy.json` | PASS on e05078a66, a54eb3811 and b97b42b02 (run 3, English, `r3-ap-01-panel-en.png`): 360 dp panel, page 2 kept, 2:2 highlighted. Spread part BLOCKED (Android portrait lock). |
| AP-02 | Reflections opens in the side panel; 11-inch landscape changes to one page | agent (iPad simulator: L11) | P0 | `ap-02-*.png` | BLOCKED — Android portrait lock: no spread to change to one page. The Reflections open itself passed (10 reflections for 2:2, `ap-02-refl-1066.png`). |
| AP-03 | Personal Notes opens in the side panel from the list view | agent (iPad simulator: L11) | P0 | `ap-03-*.png`, `ap-03-hierarchy.json` | PASS (1066 dp) — the 67:1 ••• › "Add Personal Note" opens the Personal Notes tab with the inline editor; column 678 dp, centred; 67:1 filled; the list keeps its place. |
| AP-04 | Tafsir in the side panel from the list view on 13-inch | agent (iPad simulator: L13) | P1 | `ap-04-l13-list-tafsir.png` | PASS (1280 dp stand-in, pane 920 dp) — Tafseer of 67:1 in the panel; verse column 680 dp, centred (150 px each side); 67:1 filled. |
| AP-05 | 13-inch portrait (1032 pt) gets the side panel, not the card | agent (iPad simulator: P13) | P1 | `ap-05-*.png` | PASS — a 1066 dp portrait window gets the 360 dp side panel, not the card; one page (2) in the 706 dp pane. |
| AP-06 | Below 900 pt: the centred card (11-inch portrait) | agent (iPad simulator: P11) | P0 | `ap-06-*.png` | PASS (800 dp) — a centred card of 559 dp over a dimmed reader; title, subtitle, close, 3 tabs; reader not resized; close (and a tap outside) removes it; page 2 kept. |
| AP-07 | Below 900 pt in Split View: the window width decides | agent (iPad simulator: HALF, fallback MINI) | P1 | `ap-07-*.png` | BLOCKED — no Split View on the portrait-locked emulator; a density change resizes the whole screen and restarts the app, so it cannot show "window, not screen" or a live resize. |
| AP-08 | The spread rule: two pages only when each page is at least 420 pt | agent (iPad simulator: L13, LA13, L11, L11M, LA16) | P0 | `ap-08-spread.md`, `ap-08-*.png` | BLOCKED — Android portrait lock (no spread). Jest `spreadFloor.test.ts` covers 820, 850, 1006 and 1016 pt panes and passes (AP-25). |
| AP-09 | The selected ayah stays highlighted while the panel is open | agent (iPad simulator: L13) | P0 | `ap-09-step*.png` | PASS — 2:2 stays highlighted through tab changes, a panel scroll, 30 s, and a page turn and back (the panel stays on 2:2, Q5b); close clears it; page 2 kept. |
| AP-10 | A long-press on another ayah moves the panel and keeps the tab | agent (iPad simulator: L13, L11) | P0 | `ap-10-*.png`, `ap-10.mp4` | PASS — 2:3 and 1:3 (page 1) move the panel with Reflections kept and the highlight moved; list 67:1 → 67:2 keeps Personal Notes with no stale note; no verse-actions card in the video. |
| AP-11 | Fast moves show the last ayah, not an older one | agent (iPad simulator: L13) | P1 | `ap-11-*.png` | PASS — 1:4, 1:5, 1:6 within about 3 s end on "Ayah 1:6" with the 1:6 tafsir, stable after 8 s; the Reflections round ends on 1:3 with 1:3 content. |
| AP-12 | The tabs, and a long tafsir that scrolls inside the panel | agent (iPad simulator: L11) | P1 | `ap-12-*.png` | PASS (2:2 tafsir, not 2:255) — the panel content scrolls, the header and tabs stay at the top, the reader does not move; each tab shows its own content. |
| AP-13 | Close | agent (iPad simulator: L11, L13) | P0 | `ap-13-*.png`, `ap-13.mp4` | PASS on e05078a66; PASS again on a54eb3811 (run 2, `r2-ap-13*`): close keeps page 2, blank about 0.5 s (debug); reopen from Community Reflections opens Reflections; the panel is closed after leaving the reader (INFO). Spread part BLOCKED. |
| AP-14 | The ••• button opens the verse actions for the ayah of the panel | agent (iPad simulator: L13) | P1 | `ap-14-*.png`, `ap-14-hierarchy.json` | PASS (per Q4: no header •••) — each list ••• says "More options for ayah {key}"; with the panel open it opens the verse actions of 67:3, Bookmark runs and the panel stays on 67:2; Tafseer from that menu moves the one panel to 67:3. |
| AP-15 | Empty Reflections shows the hint | agent (iPad simulator: L11; iPhone simulator: PH) | P1 | `ap-15-keys.txt`, `ap-15-*.png` | BLOCKED — no empty ayah in 20 tries (2:214–2:230, 26:138–26:141: 1 to 10 reflections each); the RNTL test "shows the Reflections empty state with the hint" passes. |
| AP-16 | Add a Personal Note from the panel | agent (iPad simulator: L11); step 7: agent (needs the QF test account) | P1 | `ap-16-*.png`, `ap-16-qf.txt` | PASS — the editor opens inside the panel, the keyboard covers neither the field nor Save; the note shows with its date, follows 67:3 (not 67:2), and is listed in Collection › Personal Notes; deleted after. Step 7 BLOCKED (needs the QF test account). |
| AP-17 | The page stays across panel open and close | agent (iPad simulator: L11, L13) | P0 | `ap-17.md`, `ap-17-*.png` | PASS (one page) — page 50 kept through 5 open/close cycles, page 2 kept, the list keeps 67:13 at the top. Spread rows BLOCKED (portrait lock). See AP-19 for an Arabic page jump. |
| AP-18 | Rotation with the panel open | agent (iPad simulator: L13/P13, L11/P11) | P0 | `ap-18-*.png`, `ap-18-*.mp4` | BLOCKED — Android portrait lock; a density change restarts the app to Listen (`ap-18-dens240-from-card.png`), so it cannot stand in for a resize with the panel open. |
| AP-19 | Arabic UI mirrors the panel and the card | agent (iPad simulator: L13, P11) | P1 | `ap-19-*.png`, `ap-19-hierarchy-ar.json` | FAIL on e05078a66 and a54eb3811, PASS on b97b42b02 (run 3): 4 of 4 Arabic fresh launches kept page 2 with 2:2 highlighted beside the panel, and page 2 after close; English 1 of 1 kept. Mirroring passes. Evidence `r3-ap-19-*`. |
| AP-20 | Dark theme | agent (iPad simulator: L11, P11) | P1 | `ap-20-*.png`, `ap-20-open.mp4` | PASS — dark panel, tabs, Reflections and notes readable; border and highlight visible; no white frame on open (frame mean at most 20/255). The dark card (step 4) was not captured. |
| AP-21 | VoiceOver labels, and every control in the panel is reachable | agent (iPad simulator: L13, P11) | P1 | `ap-21-*-tree.json`, `ap-21-taps.log` | PASS — container `ayah-panel` (testID, Q9) is not one element; title "Ayah 2:2", "Close panel" button, 3 tabs with the selected state, content and "Add Personal Note" are elements; label taps act; the card has the same labels; the reader stays reachable. INFO: the "Add Personal Note" label starts with an icon glyph (U+F160). |
| AP-22 | Touch targets are 44 pt | agent (iPad simulator: L13, L11) | P1 | `ap-22-frames.md` | FAIL on e05078a66; PASS on a54eb3811 (run 2, `r2-ap-22-taps.txt`): a tap 2 dp (3 px) above or below each of the three 38 dp segments selects it. Close, Add Personal Note and the list ••• reach 44 dp. |
| AP-23 | Phones do not change | agent (iPhone simulator: PH, PHMAX) | P0 | `ap-23-*.png` | BLOCKED — the Pixel 3 and the A10s are in use and no iOS simulator can be driven; Jest "does not change phones, also a phone wider than 900 pt" and "never shows it on a phone" pass. |
| AP-24 | Android phone does not change; Android tablet gets the panel | agent (Pixel 3; `pixel_tablet` emulator) | P2 | `ap-24-*.png` | BLOCKED — phone part: devices in use. The tablet part passed in this run (the whole run is on the Pixel Tablet emulator: panel at 1066 dp, card at 800 dp, Arabic panel at the left). |
| AP-25 | The Tier 0 tests of Task 8 pass | agent (Jest) | P0 | `ap-25-jest.txt` | PASS — 57 suites, 581 tests, exit 0; `spreadFloor` has the 820 × 820, 850 × 834 (Q10) and 1006 × 1024 cases; the panel RNTL covers the header, tabs, empty Reflections and close. |

Every case is an agent case. No case needs a person: there is no sound, no feel, and no physical action, and the
accessibility tree replaces a VoiceOver listen (AP-21). Only AP-16 step 7 waits for the QF test account.

## 2. Cases

### AP-01 — Tafsir opens in the side panel; 13-inch landscape keeps the spread

- **Preconditions:** L13. Mushaf + Horizontal. Page 2 (`qariah://mushaf?page=2`). The reader shows pages 2 (left) and 1 (right).
- **Steps:**
  1. Take a screenshot (`ap-01-before.png`).
  2. Start a video. Long-press ayah 2:2 on page 2.
  3. In the verse-actions card, tap "Tafsir".
  4. Wait 3 s. Stop the video. Take a screenshot. Save the accessibility tree.
- **Expected:**
  - The verse-actions card closes. No sub-screen of the card shows, also not for one frame of the video.
  - A panel shows at the right edge. It is 360 pt wide (±1 pt), as high as the reader, with a border line on its left edge.
  - The panel header has the title "Ayah 2:2", a ••• button and a close button. The mocks also show the surah name
    under the title (Q12): record it.
  - Under the header is a segmented control, 44 pt high: Tafsir (selected), Reflections, Personal Notes.
  - The Tafsir tab shows the line "Ibn Kathir (Abridged)" and the tafsir of 2:2, as in `mocks/mushaf-l13-panel.png`.
  - The reader keeps two facing pages: page 2 on the left, page 1 on the right. Each page is at least 420 pt wide
    (about 500 pt). No part of a page is under the panel.
  - Ayah 2:2 has the selection highlight on page 2.
  - The header pill (surah, page, juz) and the bottom buttons stay in the reader pane. The play button is at the
    centre of the reader pane. The bottom right button is at the right edge of the reader pane, not under the panel.
- **Evidence:** `ap-01-before.png`, `ap-01-l13-panel.png`, `ap-01-open.mp4`, `ap-01-hierarchy.json`.

### AP-02 — Reflections opens in the side panel; 11-inch landscape changes to one page

- **Preconditions:** L11 (1194 × 834). Mushaf + Horizontal. Page 2. With no panel, the reader shows pages 2 and 1.
- **Steps:**
  1. Take a screenshot. Measure each page.
  2. Long-press ayah 2:2. In the verse-actions card, tap "Reflections".
  3. Wait 5 s. Take a screenshot.
- **Expected:**
  - Step 1: two pages of about 590 pt each.
  - Step 3: the side panel of AP-01, with Reflections selected. The tab shows the reflections of 2:2 or the empty
    state of AP-15. No spinner shows after 10 s.
  - The reader shows one page: page 2, the page of the selected ayah (Q7). The page fits the reader pane. It does
    not show two pages of about 411 pt.
  - Ayah 2:2 is highlighted. The layout agrees with `mocks/mushaf-l11-panel.png`.
- **Evidence:** `ap-02-before.png`, `ap-02-l11-panel.png`.

### AP-03 — Personal Notes opens in the side panel from the list view

- **Preconditions:** L11. List + Vertical, Translation on. Al-Mulk (page 562). The seed note on 67:1 exists.
- **Steps:**
  1. Take a screenshot. Write down the verse at the top of the list.
  2. Tap the ••• button of the 67:1 verse card.
  3. In the verse actions, tap "Personal Notes".
  4. Take a screenshot. Save the accessibility tree.
- **Expected:**
  - The side panel opens with Personal Notes selected. It shows the seed note (text and date) and an "Add Personal
    Note" button, as in `mocks/reader-l11-tabnotes.png`.
  - The verse column is at most 680 pt wide and centred in the reader pane (about 834 pt).
  - The 67:1 verse card has the selection fill.
  - The list keeps its scroll position: the same verse is at the top as in step 1.
- **Evidence:** `ap-03-before.png`, `ap-03-l11-list-notes.png`, `ap-03-hierarchy.json`.

### AP-04 — Tafsir in the side panel from the list view on 13-inch

- **Preconditions:** L13. List + Vertical, Translation on. Al-Mulk.
- **Steps:**
  1. Long-press the 67:1 verse card. Tap "Tafsir".
  2. Take a screenshot.
- **Expected:**
  - The side panel shows the tafsir of 67:1: "Ibn Kathir (Abridged)" and the heading "The Virtues of Surat Al-Mulk",
    as in `mocks/reader-l13.png`.
  - The verse column is at most 680 pt wide and centred in the reader pane (about 1016 pt).
  - The 67:1 card has the selection fill.
- **Evidence:** `ap-04-l13-list-tafsir.png`.

### AP-05 — 13-inch portrait (1032 pt) gets the side panel, not the card

- **Preconditions:** P13. Mushaf + Horizontal. Page 2.
- **Steps:**
  1. Long-press 2:2. Tap "Tafsir". Take a screenshot.
  2. Close the panel. Change to List + Vertical. Open Al-Mulk.
  3. Long-press 67:1. Tap "Tafsir". Take a screenshot.
- **Expected:**
  - The window is 1032 pt wide (≥ 900), so the 360 pt side panel shows. The centred card does not show.
  - Step 1: one page (page 2) in the reader pane of about 672 pt. 2:2 is highlighted.
  - Step 3: the verse column fills the reader pane, less the page margin, and is at most 680 pt wide.
- **Evidence:** `ap-05-p13-mushaf.png`, `ap-05-p13-list.png`.

### AP-06 — Below 900 pt: the centred card (11-inch portrait)

- **Preconditions:** P11 (834 × 1194). Mushaf + Horizontal. Page 2.
- **Steps:**
  1. Long-press 2:2. Tap "Tafsir". Take a screenshot.
  2. In the card, tap Reflections. Take a screenshot. Tap Personal Notes. Take a screenshot.
  3. Tap the close button. Take a screenshot.
  4. Change to List + Vertical, Al-Mulk. Do steps 1 and 3 with 67:1.
- **Expected** (from the mocks and the notes; Q1):
  - No side panel shows. A centred card, at most 560 pt wide, shows over a dimmed reader, as in
    `mocks/mushaf-p11-panel.png` and `mocks/reader-p11.png`.
  - The card has the title "Ayah 2:2", the close button and the three tabs. Each tab shows the same content as the side panel.
  - The reader does not change size behind the card. The page stays 2.
  - Close removes the card and the dim. The page is still 2.
  - Step 4: the same card for 67:1.
- **Evidence:** `ap-06-p11-tafsir.png`, `ap-06-p11-refl.png`, `ap-06-p11-notes.png`, `ap-06-p11-closed.png`, `ap-06-p11-list.png`.

### AP-07 — Below 900 pt in Split View: the window width decides

- **Preconditions:** L13 (the screen is 1376 pt wide). Put Qariah in a half-width window: Split View with Safari,
  or an iPadOS 26 window resize. Check the window width from a screenshot (about 680 pt).
- **Steps:**
  1. Mushaf + Horizontal, page 2. Long-press 2:2. Tap "Tafsir". Take a screenshot.
  2. Close. List + Vertical, Al-Mulk. Long-press 67:1. Tap "Tafsir". Take a screenshot.
  3. With the card open, make the window full width again. Take a screenshot.
- **Expected:**
  - Steps 1 and 2: the centred card, as in `mocks/reader-half.png`. The side panel does not show, though the screen is 1376 pt wide.
  - Step 3: record what shows (Q8). The ayah and the tab stay available, and the app does not crash.
  - If the agent cannot make a half-width window, mark the half-width part BLOCKED with the reason. Then do steps 1
    and 2 on MINI (744 pt, portrait). The expected result is the same card.
- **Evidence:** `ap-07-half-mushaf.png`, `ap-07-half-list.png`, `ap-07-full.png`.

### AP-08 — The spread rule: two pages only when each page is at least 420 pt

- **Preconditions:** L13, LA13, L11, L11M and LA16, each in landscape. Mushaf + Horizontal. Page 50.
- **Steps** (on each device):
  1. Take a screenshot with no panel. Measure the width of each page.
  2. Long-press an ayah on page 50. Tap "Tafsir". Take a screenshot. Measure.
  3. Close the panel. Take a screenshot.
  4. Write one row in `ap-08-spread.md`: device, window, reader pane, pages and page width with no panel, pages and
     page width with the panel, pages after close.
- **Expected:**

  | Device | No panel | Panel open | After close |
  |---|---|---|---|
  | L13 (1376) | 2 | 2, about 502 pt each | 2 |
  | LA13 (1366) | 2 | 2, about 497 pt each | 2 |
  | L11 (1194) | 2 | 1 (two pages would be about 411 pt) | 2 |
  | L11M (1210) | 2 | 1 (two pages would be about 419 pt; Q10) | 2 |
  | LA16 (1180) | 2 | 1 (today: two pages of 404 pt) | 2 |

  - No screenshot shows two pages that are less than 420 pt wide.
  - In each spread, the even page is on the left and the odd page is on the right: 50 on the left, 49 on the right.
- **Evidence:** `ap-08-spread.md`, `ap-08-<device>-none.png`, `ap-08-<device>-panel.png`, `ap-08-<device>-closed.png`.

### AP-09 — The selected ayah stays highlighted while the panel is open

- **Preconditions:** L13. Mushaf + Horizontal. Page 2. The panel is open on 2:2 (AP-01 steps 2–3).
- **Steps:**
  1. Tap Reflections, then Personal Notes, then Tafsir. Take a screenshot.
  2. Scroll the panel content to the end and back. Take a screenshot.
  3. Wait 30 s. Take a screenshot.
  4. Swipe one spread forward, then one spread back (Q5). Take a screenshot.
  5. Tap "Close panel". Take a screenshot.
- **Expected:**
  - After each of steps 1–4, 2:2 is highlighted and the panel shows "Ayah 2:2".
  - Step 5: the highlight goes (Q6). The page is still 2.
- **Evidence:** `ap-09-step1.png` … `ap-09-step5.png`.

### AP-10 — A long-press on another ayah moves the panel and keeps the tab

- **Preconditions:** L13. Mushaf + Horizontal. Page 2. The panel is open on 2:2 with Reflections selected.
- **Steps:**
  1. Start a video. Long-press 2:3 on page 2. Wait 3 s. Take a screenshot.
  2. Long-press 1:3 on page 1 (the right page). Wait 3 s. Take a screenshot. Stop the video.
  3. Change to L11, List + Vertical, Al-Mulk. Open the panel on 67:1 with Personal Notes.
  4. Long-press the 67:2 verse card. Take a screenshot.
- **Expected:**
  - Step 1: the title changes to "Ayah 2:3". Reflections stays selected. The content is for 2:3. Only 2:3 is
    highlighted; 2:2 is not.
  - Step 2: the title is "Ayah 1:3". The highlight is on page 1. The spread stays.
  - Step 4: the title is "Ayah 67:2". Personal Notes stays selected. The seed note of 67:1 does not show; only "Add
    Personal Note" shows. The 67:2 card has the selection fill; the 67:1 card does not.
  - In steps 1, 2 and 4 the verse-actions card does not open (Q5). The panel does not close and open again (no flash in the video).
- **Evidence:** `ap-10-step1.png`, `ap-10-step2.png`, `ap-10-step4.png`, `ap-10.mp4`.

### AP-11 — Fast moves show the last ayah, not an older one

- **Preconditions:** L13. Mushaf + Horizontal. Page 2. The panel is open on 2:2 with Tafsir selected.
- **Steps:**
  1. Long-press 2:3, 2:4 and 2:5 in less than 3 s.
  2. Wait 10 s. Take a screenshot.
  3. Select Reflections. Do steps 1 and 2 again.
  4. Close the panel. Open the panel on 2:5 only, with Tafsir. Take a screenshot (the reference).
- **Expected:**
  - Steps 2 and 3: the title is "Ayah 2:5", only 2:5 is highlighted, and the content is the content of 2:5.
  - The Tafsir text of step 2 is the same as the reference of step 4.
  - The content does not change after the 2:5 content shows (no late result for 2:3 or 2:4).
- **Evidence:** `ap-11-tafsir.png`, `ap-11-refl.png`, `ap-11-ref-2-5.png`.

### AP-12 — The tabs, and a long tafsir that scrolls inside the panel

- **Preconditions:** L11. List + Vertical. Al-Baqarah, with 2:255 visible.
- **Steps:**
  1. Open the panel on 2:255 with Tafsir. Write down the verse at the top of the list.
  2. Swipe up in the panel 10 times. Take a screenshot.
  3. Tap Reflections, then Personal Notes, then Tafsir. Take a screenshot after each tap.
- **Expected:**
  - Step 2: the panel content scrolls. The reader list does not move: the same verse is at the top as in step 1.
  - Record whether the panel header and the segmented control stay at the top while the content scrolls (INFO).
  - Step 3: each tap selects that segment and shows the content of that tab. No content of the previous tab stays.
- **Evidence:** `ap-12-scroll.png`, `ap-12-tab-refl.png`, `ap-12-tab-notes.png`, `ap-12-tab-tafsir.png`.

### AP-13 — Close

- **Preconditions:** L11. Mushaf + Horizontal. Page 2. The panel is open on 2:2 with Tafsir. Start a video.
- **Steps:**
  1. Tap "Close panel". Take a screenshot.
  2. Long-press 2:2. In the verse actions, tap "Personal Notes". Take a screenshot.
  3. Tap "Close panel". Stop the video.
  4. On L13, open and close the panel on 2:2. Take a screenshot.
  5. On L11, open the panel. Tap Back to leave the reader. Open the reader again. Take a screenshot.
- **Expected:**
  - Step 1: the panel closes and the reader takes the full width. On L11 the spread of pages 2 and 1 comes back.
  - Step 2: the panel opens with Personal Notes, the tab that you chose in the verse actions, not the tab from before.
  - In the video, the page is never blank for more than 1.5 s (the native stage timeout of ROT-01). Record the frame
    count from the tap to a stable page (INFO).
  - Step 4: the spread on L13 stays the same.
  - Step 5: record whether the panel is open (INFO). The app does not crash.
- **Evidence:** `ap-13-l11-closed.png`, `ap-13-l11-notes.png`, `ap-13-l13-closed.png`, `ap-13-reopen.png`, `ap-13.mp4`.

### AP-14 — The ••• button opens the verse actions for the ayah of the panel

- **Preconditions:** L13. Mushaf + Horizontal. Page 2. The panel is open on 2:2 with Tafsir.
- **Steps:**
  1. Save the accessibility tree. Read the label of the ••• button in the panel header.
  2. Tap •••. Take a screenshot.
  3. Tap "Bookmark". Take a screenshot.
  4. Tap ••• again. Tap "Personal Notes". Take a screenshot.
  5. Long-press 2:3. Save the accessibility tree. Read the ••• label again.
  6. Open Collection › Bookmarks. Take a screenshot. Remove the bookmark.
- **Expected:**
  - Step 1: the label is "More options for ayah 2:2". Step 5: "More options for ayah 2:3".
  - Step 2: the verse actions for 2:2 open (the card names 2:2). The panel stays open.
  - Step 3: the bookmark action runs. The panel stays open on 2:2.
  - Step 4: the panel changes to Personal Notes. One panel shows. No sub-screen opens in the verse actions.
  - Step 6: Bookmarks lists 2:2.
- **Evidence:** `ap-14-menu.png`, `ap-14-bookmark.png`, `ap-14-notes.png`, `ap-14-bookmarks.png`, `ap-14-hierarchy.json`.

### AP-15 — Empty Reflections shows the hint

- **Preconditions:** L11. Mushaf + Horizontal. Network on. Signed out.
- **Steps:**
  1. Open the panel on Reflections. Move it with a long-press through ayat until the tab is empty. Start in
     Al-Baqarah 2:200 to 2:215. Stop after 20 ayat. Write each key that you tried in `ap-15-keys.txt`.
  2. Take a screenshot of the empty state.
  3. On PH, open Reflections for the same ayah from the verse actions. Take a screenshot.
- **Expected:**
  - The panel shows the empty icon, "No reflections yet", and "Publish reflections from a verse long-press to share
    them on QuranReflect.", as in `mocks/reader-l11-tabrefl.png`.
  - The two lines are the same text as the phone shows in step 3 (the strings are reused).
  - If no ayah is empty after 20 tries, mark the case BLOCKED ("no empty ayah found"). The RNTL test of AP-25 covers the empty state.
- **Evidence:** `ap-15-keys.txt`, `ap-15-empty.png`, `ap-15-phone.png`.

### AP-16 — Add a Personal Note from the panel

- **Preconditions:** L11 in landscape (834 pt high, so the keyboard takes much of the height). List + Vertical.
  Al-Mulk. 67:3 has no note. Signed out.
- **Steps:**
  1. Open the panel on 67:3 with Personal Notes.
  2. Tap "Add Personal Note". Take a screenshot with the keyboard up.
  3. Type "AP-16 note 67:3". Save. Take a screenshot.
  4. Long-press 67:2 (the panel moves). Then long-press 67:3.
  5. Close the panel. Open Collection › Personal Notes. Take a screenshot.
  6. Delete the note.
  7. Needs the QF test account. Sign in. Do steps 1–3. Read the note on the account with a read-only call or on a
     second install. Delete the note. Sign out.
- **Expected:**
  - Step 2: the note editor opens (record where, Q11). The keyboard does not cover the text field or the save button.
  - Step 3: the panel shows the new note with today's date, above "Add Personal Note". The panel stays open on 67:3.
  - Step 4: the note shows for 67:3. It does not show for 67:2.
  - Step 5: Collection › Personal Notes lists the note for 67:3.
  - Step 7: the note reaches the QF account.
- **Evidence:** `ap-16-editor.png`, `ap-16-saved.png`, `ap-16-collection.png`, `ap-16-qf.txt`.

### AP-17 — The page stays across panel open and close

- **Preconditions:** L11 in landscape. Mushaf + Horizontal.
- **Steps:**
  1. Open page 50 (spread 49|50). Long-press an ayah on page 50 (left). Tap "Tafsir". Take a screenshot. Close. Take a screenshot.
  2. Long-press an ayah on page 49 (right). Tap "Tafsir". Take a screenshot. Close. Take a screenshot.
  3. Do steps 1 and 2 for page 2 (spread 1|2) and page 51 (spread 51|52).
  4. List + Vertical, Al-Mulk. Scroll until 67:10 is at the top. Open and close the panel on 67:11. Take a screenshot before and after.
  5. On L13: open page 50. Open and close the panel 5 times. Take a screenshot.
  6. Write a table in `ap-17.md`: start spread, page of the ayah, page with the panel, spread after close.
- **Expected:**
  - With the panel open, the one page shown is the page of the selected ayah: 50 in step 1, 49 in step 2 (Q7).
  - After close, the spread is the same as before: 49|50 in steps 1 and 2, not 50|51 or 47|48. The same for 1|2 and 51|52.
  - Step 4: 67:10 is still at the top after close.
  - Step 5: the spread is still 49|50 after 5 cycles.
- **Evidence:** `ap-17.md`, `ap-17-p50-open.png`, `ap-17-p50-closed.png`, `ap-17-p49-open.png`, `ap-17-p49-closed.png`, `ap-17-list-*.png`, `ap-17-l13.png`.

### AP-18 — Rotation with the panel open

- **Preconditions:** Mushaf + Horizontal. Page 50. Record a video for each step.
- **Steps:**
  1. L13 in landscape. Open the panel on an ayah of page 50 with Reflections. Rotate to portrait (P13). Wait 3 s.
     Rotate to landscape. Take a screenshot after each turn.
  2. L11 in landscape. Open the panel on an ayah of page 50 with Personal Notes. Rotate to portrait (P11, 834 pt,
     below 900). Take a screenshot. Rotate to landscape. Take a screenshot.
  3. Do step 1 in List + Vertical, Al-Mulk, with 67:10 at the top.
- **Expected:**
  - Step 1: the side panel stays (both widths are ≥ 900) with the same ayah, tab and highlight. Landscape: spread
    49|50. Portrait: one page, 50. Landscape again: 49|50 (the ROT-04 rule, with the panel open).
  - Step 2: in portrait, record whether the content moves to the centred card with the same ayah and tab, or the
    panel closes (Q8). In both cases the page is 50 and the app does not crash. Back in landscape, if the card was
    open, the side panel shows again with the same ayah and tab.
  - No bad frame shows for more than 1.5 s (ROT-01). No frame shows a page under the panel. Count the frames from the video.
  - Step 3: 67:10 stays at the top of the list.
- **Evidence:** `ap-18-l13-port.png`, `ap-18-l13-land.png`, `ap-18-l11-port.png`, `ap-18-l11-land.png`, `ap-18-list.png`, `ap-18-l13.mp4`, `ap-18-l11.mp4`.

### AP-19 — Arabic UI mirrors the panel and the card

- **Preconditions:** the app language is Arabic. L13 in landscape. Mushaf + Horizontal. Page 2.
- **Steps:**
  1. Open the panel on 2:2 with Tafsir. Take a screenshot. Save the accessibility tree.
  2. List + Vertical, Al-Mulk. Open the panel on 67:1 with Personal Notes. Take a screenshot.
  3. On P11, open the card on 2:2. Take a screenshot.
- **Expected:**
  - The panel is at the left edge of the screen, the trailing side in RTL (Q3). Its border line is on its right edge, against the reader.
  - The header mirrors: the title is at the right, the ••• and close buttons are at the left. The segments run from
    right to left, with Tafsir at the right.
  - The title and the three labels ("Ayah panel", "Close panel", "More options for ayah …") are in Arabic. No English
    text and no raw key (for example `ayahPanel.title`) shows on the screen or in the tree.
  - Record the digits of the ayah key (Arabic-Indic or Latin), and compare them with the Arabic verse actions on the phone (INFO).
  - The Mushaf spread keeps page 2 on the left and page 1 on the right. The UI language does not change the page order.
  - The list view and the card (step 3) mirror in the same way.
- **Evidence:** `ap-19-l13-ar.png`, `ap-19-list-ar.png`, `ap-19-p11-ar.png`, `ap-19-hierarchy-ar.json`.

### AP-20 — Dark theme

- **Preconditions:** the app theme is dark. L11. List + Vertical. Al-Mulk.
- **Steps:**
  1. Start a video. Open the panel on 67:1 with Personal Notes. Stop the video. Take a screenshot.
  2. Tap Tafsir, then Reflections. Take a screenshot after each tap.
  3. Mushaf + Horizontal, page 2. Open the panel on 2:2. Take a screenshot.
  4. On P11, open the card on 2:2. Take a screenshot.
- **Expected:**
  - Step 1 agrees with `mocks/reader-l11-dark-tabnotes.png`: a dark panel, a dark note card, a visible selected segment.
  - All text is readable. No dark text shows on a dark fill.
  - The border line between the reader and the panel is visible.
  - The selection highlight on 67:1 and on 2:2 is visible.
  - No white frame shows when the panel opens (video).
- **Evidence:** `ap-20-notes.png`, `ap-20-tafsir.png`, `ap-20-refl.png`, `ap-20-mushaf.png`, `ap-20-card.png`, `ap-20-open.mp4`.

### AP-21 — VoiceOver labels, and every control in the panel is reachable

- **Preconditions:** the panel is open on 2:2 on L13. The card is open on 2:2 on P11.
- **Steps:**
  1. Save the accessibility tree of the panel and of the card.
  2. Find each element below in the tree.
  3. Tap each control by its label with Maestro: "Close panel", "More options for ayah 2:2", "Tafsir", "Reflections",
     "Personal Notes", "Add Personal Note". Log each result in `ap-21-taps.log`. Open the panel again after the close tap.
  4. On L11 in the list view, with the panel open, tap the ••• of another verse card by its label.
- **Expected:**
  - The panel container carries "Ayah panel" (a label or an identifier, Q9).
  - The container is not one element. Each control inside it is its own element.
  - "Ayah 2:2" is an element. Record whether it has the header trait (INFO).
  - "Close panel" and "More options for ayah 2:2" are buttons.
  - "Tafsir", "Reflections" and "Personal Notes" are three elements. Only the selected one has the selected state.
  - The content of each tab and "Add Personal Note" are elements.
  - The card on P11 has the same labels and every control is reachable.
  - Every Maestro tap of step 3 acts.
  - Step 4: the reader stays reachable while the side panel is open; the verse-card ••• acts.
- **Evidence:** `ap-21-panel-tree.json`, `ap-21-card-tree.json`, `ap-21-taps.log`.

### AP-22 — Touch targets are 44 pt

- **Preconditions:** the trees of AP-03, AP-14 and AP-21.
- **Steps:**
  1. Read the frame of each control in the trees. Write them in `ap-22-frames.md`.
  2. For a control with a frame under 44 pt, tap 2 pt inside the edge of a 44 × 44 pt area with the control at its centre.
- **Expected:**
  - Each of these is at least 44 × 44 pt: "Close panel", the panel •••, "Add Personal Note", and each verse-card ••• in
    the list view. Each segment is at least 44 pt high.
  - Step 2: the tap acts (hitSlop brings the touch area to 44 pt). If it does not act, the case is FAIL.
- **Evidence:** `ap-22-frames.md`.

### AP-23 — Phones do not change

- **Preconditions:** two builds: the Task 8 commit and its parent commit (the A/B rule in CLAUDE.md, "Verification &
  testing"). Install one build, do all steps, then install the other build and do all steps again.
- **Steps:**
  1. PH in portrait. Mushaf + Horizontal, page 2. Long-press 2:2. Tap "Tafsir". Take a screenshot. Go back. Do the
     same for "Reflections" and "Personal Notes".
  2. PH in landscape (874 pt). Do step 1 for "Tafsir". Take a screenshot.
  3. PHMAX in landscape (956 pt, wider than 900). Do step 1 for "Tafsir". Take a screenshot.
  4. PH, List + Vertical, Al-Mulk. Tap the ••• of 67:1. Tap "Tafsir". Take a screenshot.
- **Expected:**
  - The two builds show the same flow and the same screens. The verse-actions card opens, and Tafsir, Reflections and
    Personal Notes open inside it as today. No side panel shows, and no new card shows.
  - Step 3 also shows the phone flow, though the window is wider than 900 pt (Q2).
- **Evidence:** `ap-23-base-ph-port.png`, `ap-23-task8-ph-port.png`, `ap-23-base-ph-land.png`, `ap-23-task8-ph-land.png`, `ap-23-base-max-land.png`, `ap-23-task8-max-land.png`, `ap-23-base-list.png`, `ap-23-task8-list.png`.

### AP-24 — Android phone does not change; Android tablet gets the panel

- **Preconditions:** a telemetry-off release APK of the Task 8 commit (the "android-archive.sh cannot make a
  telemetry-off test APK" rule in CLAUDE.md). The Pixel 3 under `scripts/with-device-lock.sh`. A `pixel_tablet` AVD
  on the android-34 image (the ROT-06 set-up).
- **Steps:**
  1. Pixel 3 in portrait and in landscape: page 2, long-press 2:2, tap "Tafsir". Take a screenshot.
  2. `pixel_tablet` in landscape (1280 × 800 dp): page 2, long-press 2:2, tap "Tafsir". Take a screenshot. Close.
  3. `pixel_tablet` in portrait (800 dp): do step 2.
  4. `pixel_tablet` in Arabic: do step 2.
- **Expected:**
  - Step 1: the phone flow of today (as in AP-23).
  - Step 2: the side panel, 360 dp wide. The spread stays (pane about 920 dp, pages about 454 dp).
  - Step 3: the centred card.
  - Step 4: the panel is at the left edge, with its border line on its right edge.
- **Evidence:** `ap-24-pixel3-port.png`, `ap-24-pixel3-land.png`, `ap-24-tablet-land.png`, `ap-24-tablet-port.png`, `ap-24-tablet-ar.png`.

### AP-25 — The Tier 0 tests of Task 8 pass

- **Preconditions:** the Task 8 commit is checked out in the worktree.
- **Steps:**
  1. Find the test files that Task 8 adds or changes: `git show --stat <Task 8 commit>`.
  2. Run them, and the existing Mushaf and VerseActions suites, with `BAYAAN_OVERLAY_DB_DIR=bundled npx jest <files>`.
     Save the output in `ap-25-jest.txt`.
- **Expected:**
  - A `getMushafLayout` test asserts 820 × 820 → one page and 1006 × 1024 → a spread of 497 pt pages. It passes.
  - An RNTL test of the panel asserts the tabs, the labels ("Ayah panel", "Close panel", "More options for ayah
    {key}", the title "Ayah {key}"), the empty Reflections state and close. It passes.
  - The existing Mushaf and VerseActions suites pass.
  - Record whether `getMushafLayout` also has a case for an 850 pt pane (L11M with the panel). If it has none, report it as a gap (Q10).
- **Evidence:** `ap-25-jest.txt`.

## 3. Open questions for the implementer

The plan uses the assumption in the last column until the implementer answers. Write the answer here before the run.

| Q | Question | Assumption of this plan | Cases |
|---|---|---|---|
| Q1 | Below 900 pt on a tablet, what opens? Task 8 item 1 says "the same content opens as today (the centred card)". The mocks (`reader-p11`, `reader-half`, `mushaf-p11-panel`) and the notes show a new card with the title "Ayah {key}", a close button and the three tabs. Is it today's sub-screen of the verse actions, or the new card? | The new card of the mocks. | AP-06, AP-07, AP-18, AP-19 |
| Q2 | An iPhone Pro Max in landscape is 932–956 pt wide, and some Android phones are about 915 dp wide in landscape. The Mushaf reader turns to landscape. Does the 900 pt rule also need a tablet check, so that phones do not change? | Yes: phones keep the phone flow at every width. | AP-23 |
| Q3 | Which side in Arabic? Task 8 says a trailing panel with `borderStartWidth` (mirror for RTL). That puts the panel at the left edge in Arabic (the trailing side in RTL). The brief for this plan said "the leading side". | The left edge, with the border on its right edge. | AP-19, AP-24 |
| Q4 | Task 8 asks for a ••• button in the panel header. The mocks show only the title and the close button. The mocks also show a panel button in the reader toolbar (a sidebar icon, filled when the panel is open), which Task 8 does not name. Is the toolbar button in scope? If it is, what does it do when no ayah is selected? | The ••• button is in scope. The toolbar button is not; record it if the build has one. | AP-01, AP-14 |
| Q5 | With the panel open: (a) does a long-press on another ayah also open the verse-actions card, or does it only move the panel? (b) When the user turns the page, does the panel stay on the selected ayah? | (a) It only moves the panel. (b) The panel stays. | AP-09, AP-10 |
| Q6 | Does the highlight go when the panel closes? | Yes, as when the verse-actions card closes today. | AP-09 |
| Q7 | On an 11-inch iPad the spread changes to one page when the panel opens. Which page shows: the page of the selected ayah, or the anchor page of `pageForSpread`? | The page of the selected ayah. After close, the same spread as before. | AP-02, AP-17 |
| Q8 | When the window goes below 900 pt with the panel open (a rotation of an 11-inch iPad, or a resize into Split View), does the panel become the centred card with the same ayah and tab, or does it close? And the reverse? | It becomes the card, and the reverse makes the panel again. The plan records the answer and fails only on a lost ayah, a lost page or a crash. | AP-07, AP-18 |
| Q9 | The container must be `accessible={false}` and carry the label "Ayah panel". VoiceOver does not speak the label of a view that is not an element. How does a VoiceOver user hear "Ayah panel": a group container type, a label on the title, or only an identifier for tests? | The label (or identifier) is in the tree; AP-21 records the form. | AP-21 |
| Q10 | The iPad Pro 11-inch (M4 and M5) is 1210 pt wide in landscape. With the panel the pane is about 850 pt, so two pages would be about 419 pt: 1 pt under the 420 pt floor. The result depends on the exact gap and the border width. Is one page correct there, and can the Jest suite add an 850 pt case? | One page. | AP-08, AP-25 |
| Q11 | Where does the note editor open from the panel: inside the panel, or as a card over the reader? | Either; the keyboard must not cover the field. | AP-16 |
| Q12 | The mocks show the surah name under the title ("Al-Mulk", "Al-Baqarah"). Task 8 names only "Ayah {key}". Is the line in scope? | Not required; record it. | AP-01 |

### Answers (controller, 2026-11-07, from the approved mocks and notes)

- **Q1:** the new card of the mocks: the same panel component (title, close, three tabs), shown as a centred card of at most 560 pt on a tablet below 900 pt. Phones keep today's verse-actions flow.
- **Q2:** yes. The panel and the card are for tablets only: `isTablet` and a window of 900 pt or more for the panel; `isTablet` below 900 pt for the card.
- **Q3:** the trailing side. In Arabic that is the left edge, with the border on the panel's right edge (`borderStartWidth`).
- **Q4:** the header has the title, a subtitle and the close button only (as in the mocks). No ••• in the header. The label "More options for ayah {{key}}" goes on the existing per-ayah ••• of the list view. The toolbar button is out of scope (TECH_DEBT #404).
- **Q5:** (a) it only moves the panel; (b) the panel stays on the selected ayah when the page turns.
- **Q6:** yes, the highlight clears when the panel closes.
- **Q7:** the page of the selected ayah. After close, the spread that holds that page.
- **Q8:** the panel becomes the card with the same ayah and tab, and the reverse makes the panel again.
- **Q9:** the container is `accessible={false}` with `testID="ayah-panel"`; VoiceOver hears the title, which has `accessibilityRole="header"`. The label "Ayah panel" is not required.
- **Q10:** one page. The Jest suite adds an 850 pt case.
- **Q11:** inside the panel (the Personal Notes tab shows the note editor inline); the keyboard must not cover the field.
- **Q12:** yes: the surah name under the title (the transliterated name in English, the Arabic name in Arabic; existing surah data, no new string).

### Known behaviour (implementer, 2026-11-07)

- Mushaf + Vertical reflows to the start of the page when the panel opens or closes (the list remounts at its page). List + Vertical keeps its verse while its column stays 680 pt.
- The Tafsir tab shows the existing string "Tafseer" (`sheets:verseActions.tafseer`).
- While the Personal Notes tab holds an unsaved note, a long-press on another ayah does not move the panel, and the verse actions for another ayah open their own Tafsir and Notes screens.
- An unsaved note is kept by ayah: it survives the change between the panel and the card at 900 pt, and a close (X, Esc, back, a tap outside). The Notes tab of that ayah shows it again. Save or Cancel drops it. A tab change away from Notes closes the keyboard.

## 4. Proposal for the case catalog (Task 9)

- Add one MSH case for the ayah panel (P1, agent (iPad simulator), Stage 2) from AP-01, AP-02, AP-06, AP-10 and AP-13.
- Add "with the panel open" to ROT-04 (AP-18 step 1).
- Name AP-23 in DEV-03, or add a line to it: a phone keeps the verse-actions card at every width.
- AP-01, AP-06 and AP-10 can become `.maestro` flows if the panel controls have labels that Maestro can find (AP-21).

## 5. Run 1 (2026-11-07)

Commit `e05078a66` (the Task 8 merge), debug dev client over Metro, on the Android Pixel Tablet emulator as the iPad stand-in (no iOS simulator can be driven on this Mac). Set-up, deviations and cleanup: `planning/test-plans/evidence/sprint-52-ayah-panel/run.md`.

**Counts:** 16 PASS, 2 FAIL, 7 BLOCKED, 0 INFO. After run 2 (§ 6, head `a54eb3811`): 17 PASS, 1 FAIL (AP-19), 7 BLOCKED, 0 INFO. After run 3 (§ 6, head `b97b42b02`): 18 PASS, 0 FAIL, 7 BLOCKED, 0 INFO.

**FAIL**
- AP-19: in Arabic, the first panel open after a fresh launch turns the reader from page 2 to page 1, so the selected ayah leaves the screen (2 of 2 fresh launches; English 0 of 2). The mechanism is not traced.
- AP-22: the Tafseer, Reflections and Personal Notes segments are 38 dp high with no hitSlop, under the 44 pt rule.

**BLOCKED:** the portrait lock on Android (AP-02, AP-07, AP-08, AP-18; Jest covers the spread floor), no empty Reflections ayah in 20 tries (AP-15; RNTL covers it), and the phones in use by other sessions (AP-23, AP-24 phone part; Jest covers the phone rule).

**Found outside the cases (INFO)**
- List view: the first `qariah://mushaf?page=562` deep link after a change of view type opened page 448 (English) or about page 457 (Arabic); the second link opened page 562. Not traced to Task 8.
- The tafsir range line "VERSES 67:1 – 67:5" shows in English in the Arabic UI (`TafseerContent`; Task 8 did not change it).
- The Expo dev-client "Tools" button sits on the panel close button and on the Mushaf settings button. Debug builds only.

## 6. Runs 2 and 3 (2026-11-07): re-checks of AP-19 and AP-22, with AP-01 and AP-13

Head `a54eb3811` (Merge sprint-52-task-8: reader-list gate hardening). The first runs of this round used `a8085d4cb`; the head moved during the round, so every result below is from `a54eb3811`. I force-stopped the app and relaunched the dev client before each fresh launch. Same emulator and densities as run 1. Log with the head of each run: `evidence/sprint-52-ayah-panel/r2-ap-19-runs.txt`.

**Counts after run 2:** 17 PASS, 1 FAIL, 7 BLOCKED, 0 INFO.

- AP-22: PASS. A tap 2 dp above or below each segment selects it (6 taps, `r2-ap-22-taps.txt`).
- AP-01 and AP-13 (English): PASS. Page 2 is kept on open and on close; the blank after close is about 0.5 s (debug build).
- AP-19: still FAIL. Arabic fresh launches: 2 of 4 showed page 1 (Al-Fatihah) beside the panel while the header said page 2 (`r2-ap-19-ar-open-212750.png`); after close the reader showed page 2. English fresh launches: 0 of 2. The symptom changed from run 1: the page state stays 2 and only the drawn page is wrong, and close repairs it.

**Run 3**, head `b97b42b02` (fix(mushaf): scroll a new Android RTL pager list to its start page). Force-stop and relaunch of the dev client before each fresh launch. Log with the head of each run: `evidence/sprint-52-ayah-panel/r3-ap-19-runs.txt`.

**Counts after run 3:** 18 PASS, 0 FAIL, 7 BLOCKED, 0 INFO.

- AP-19: PASS. Arabic fresh launches: 4 of 4 kept page 2 with 2:2 highlighted beside the panel (`r3-ap-19-open-*.png`), and page 2 after close. English fresh launch: 1 of 1 kept page 2.
- AP-01 (English): PASS (`r3-ap-01-panel-en.png`).
- Limit: 5 launches cannot prove that an intermittent race is gone (run 2 showed it in 2 of 4). A release build on the tablet emulator and on an iPad is the stronger check.

