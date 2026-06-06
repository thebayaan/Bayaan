# User-feedback triage — June 2026 tester round

**Source:** [Feedback sheet](https://docs.google.com/spreadsheets/d/1RVv0LeCwlpklXxx8HERv4xTP_C1uDbcqCGeM3fCo7uI) (10 Android + 2 iOS respondents, ~May 27–30).
**Sentry:** project `qariah/qariahv2` (EU region), 14-day window (free-plan cap). 15 issues seen.
**Builds in the wild during this round:** public beta `3.1.8 (1259/1261)`, internal `3.1.8 (1252/1267/1270)`.

---

## Headline findings

1. **"Stuck on the logo / won't open" is the #1 theme (5 of 10 Android testers: #4, #5, #8, #9, #10) — and it is almost entirely INVISIBLE in Sentry.** Only one related event exists (an ANR, `QARIAHV2-F`, on a single Redmi). A hang at the splash screen happens before/around JS+Sentry init, so it isn't captured. This is both our highest-severity bug cluster **and** our biggest observability gap.
2. **Android release tagging is broken.** The one captured ANR has `release: None`. We cannot tie Android crashes/ANRs to a build number — this blinds us exactly where we're hurting most.
3. **Real, ongoing, Samsung-specific production error correlates with the audio-stops-mid-ayah reports:** `QARIAHV2-C` (`ExpoKeepAwake.deactivate … current activity is no longer available`), 8 events / 4 users on Galaxy A23/A52 + Pixel 3, builds 1128→1270. This is the OS killing the activity out from under playback — the same foreground-service-kill class we hardened in Sprint 24.
4. **Most high-count Sentry issues are noise, not the reported bugs:** the loud ones (`-7`, `-A`, `-B`, `-8`, `-E`) are best-effort QuranReflect sync failures (Network failed / 403 / 502). They don't match any tester complaint and should be filtered/resolved so real signal isn't buried.
5. **The marquee fatal (`QARIAHV2-5`, SIGABRT, "3 users") is simulator-only dev noise** — confirmed `environment: development`, all on an iOS simulator (`iPhone18,1`). It does NOT explain any tester crash. (Matches the CLAUDE.md note.)

---

## Sentry snapshot (14d), triaged

| ShortID | Level | Events / Users | Env | Real signal? | What it is |
|---|---|---|---|---|---|
| `QARIAHV2-F` | fatal | 2 / 1 | **production** | ✅ **boot/hang** | ANR on Redmi Note 9 Pro / Android 12, main thread in `Choreographer.scheduleTraversals`. `release: None`. Only capture of the "stuck/frozen" class. |
| `QARIAHV2-C` | error | 8 / 4 | **production** | ✅ **audio** | `ExpoKeepAwake.deactivate rejected — current activity no longer available`. Galaxy A23 (SM-A235F), A52 (SM-A525F), Pixel 3. Android 12/14. Builds 1128–1270. OS killed the activity during playback. |
| `QARIAHV2-9` | fatal | 1 / 1 | production | ✅ iOS native | `EXC_BAD_ACCESS` in `RuntimeScheduler` on iPhone 16 Pro Max, iOS 26.5, build `3.1.6+1065`. Rare RN render crash. |
| `QARIAHV2-3` | error | 52 / 2 | mixed | ⚠️ Mushaf font | `Couldn't create typeface for DigitalKhattV2` (May 9–11). Mushaf font-load race (the `useMushafFontMgr` class). Old window; watch for recurrence. |
| `QARIAHV2-5` | fatal | 9 / 3 | **development** | ❌ dev-only | SIGABRT `swift_abortRetainUnowned`. iOS **simulator** only. DerivedData/ABI skew artifact. Ignore for prod. |
| `QARIAHV2-7` | warning | 135 / 27 | mixed | ❌ noise | `postsRestore … /posts/my-posts … Network request failed`. Best-effort QF sync. Loudest issue, not user-facing. |
| `QARIAHV2-A/B` | error | 75 / 55 | prod | ❌ noise | `/posts/feed 403` — community-reflections feed auth (the cc-token issue fixed post-Sprint-27). Should be resolved in Sentry. |
| `QARIAHV2-8` | warning | 1 / 1 | prod | ❌ noise | `/posts/my-posts 403`. Same family as `-7`. |
| `QARIAHV2-E` | error | 1 / 1 | prod | ❌ transient | Cloudflare `502` on reflections feed. Infra blip. |
| `QARIAHV2-D` | error | 1 / 1 | prod | ❌ generic | `Network request failed` (whatwg-fetch). |
| `QARIAHV2-4` | error | 20 / 1 | dev | ❌ dev-only | Metro asset 404 (`192.168.x:8081`). Local dev. |
| `QARIAHV2-6` | fatal | 1 / 1 | dev | ❌ dev-only | `CommunityReflectionsSheet doesn't exist` — sprint-21 dev path. |
| `QARIAHV2-1/2` | error | 1 / 1 | dev | ❌ test | Synthetic crash tests (Sprint 8). |

**Cleanup actions implied:** resolve `-A/-B/-6` (fixed), downgrade/ignore `-7/-8/-E/-D` as best-effort sync noise (or wrap in a single fingerprint), and make sure the `environment===development` `beforeSend` drop is actually live so `-4/-5/-6` stop landing.

---

## Android feedback — categorized

| # | Report | Category | Sev | Sentry correlation / status |
|---|---|---|---|---|
| 1 | "App crashes sometimes" | 🐞 Bug (vague) | Med | No clear match. Not the sim-only `-5`. Need device+time to find the event. |
| 2a | Can't scroll Mushaf while listening (Hajjah Mariah Ulfah, Baqarah) | 🐞 Bug / UX | High | Likely the player-Mushaf scroll-lock for non-timestamp reciters (`playerMushafScrollBehavior`). No crash in Sentry — interaction bug. |
| 2b | Playback (follow-along) settings only work for Zaynab Talha | 🟡 Feature gap (by design) | — | **Expected:** follow-along needs per-reciter timestamps; only Zaynab has them. Onboarding already says "expanding soon." Communicate, don't "fix." |
| 3a | Recitation stops mid-ayah then surah restarts (Anbiya) | 🐞 Bug | **High** | ✅ Correlates with `QARIAHV2-C` (Samsung activity-kill during playback) + Sprint-24 FB-1 foreground-service class. |
| 3b | Tafseer moved behind 3-dot menu | 🟡 UX regression complaint | Low | Intentional upstream UI change. Product decision. |
| 3c | Only Ibn Kathir tafseer available (was multiple) | 🐞 Bug (likely) | Med | Possible regression in tafseer download/availability (the #292 download-guard area). Verify whether other tafseer downloads fail. |
| 4 | Stuck on logo — won't open (**Galaxy S25 Ultra**) | 🐞 Bug | **Critical** | ❌ Not in Sentry. Boot hang. |
| 5 | Doesn't open at all (many tries) | 🐞 Bug | **Critical** | ❌ Not in Sentry. |
| 6 | No issues 🎉 | ✅ Positive | — | — |
| 7 | Detailed UX list (see below) | Mixed | — | See breakdown. |
| 8 | Never opens past logo, 10+ min; reinstall + beta didn't fix (**new Samsung**) | 🐞 Bug | **Critical** | Possibly the captured ANR class (`-F`), but on a different device. |
| 9 | Stuck on green logo; reinstall didn't help | 🐞 Bug | **Critical** | ❌ Not in Sentry. |
| 10 | New version won't open; no "install"/"beta" option in Play Store | 🟣 Distribution (not a code bug) | Med | Play track / tester-enrollment issue, not a crash. |

### User 7 — detailed UX breakdown
| Item | Category |
|---|---|
| "Browse by" banner needs an attention-grabber (e.g. "Salaam") | 🟡 Feature/copy |
| Browse by rewaya: only 4 riwayat show | 🐞 Data/Bug — confirm whether a display cap or only 4 have reciters |
| Browse by country: add sorting (alpha, # reciters) | 🟡 Feature |
| "Trending this week" unclear → featured rotation | 🟡 Feature/copy |
| Honored reciters: Munira Abduh missing? | 🐞 Catalog data — verify honored flag |
| Playback: bottom controls under nav bar; top banner covers first ayah; no scroll; too many controls | 🐞 Bug (safe-area + scroll) + 🟡 UX |
| Qariah screen: asc/desc/rev buttons confusing | 🟡 UX |
| Mushaf: need a delete option for "continue reading" | 🟡 Feature |

---

## iOS feedback — categorized

| # | Report | Category | Sev | Sentry correlation |
|---|---|---|---|---|
| 1 | Outside "regular mushaf", viewing translations doesn't land on first ayah — must scroll up | 🐞 Bug | High | Scroll-to-index / `neighborsReady` race — same class as the Sprint-23/24 `initialScrollIndex` partial-ayah seek bug. **Has a screen recording.** |
| 2 | Floating player shows wrong reciter name after switching reciter from the Mushaf banner | 🐞 Bug | Med | Mini-player / `recentlyPlayedStore` state desync. **Has a screenshot.** No crash. |

---

## Cross-reference highlights (the matches that matter)

- **Audio stops mid-ayah (Android #3a)** ↔ **`QARIAHV2-C` ExpoKeepAwake on Samsung** ↔ Sprint-24 FB-1 (Samsung/OnePlus/Xiaomi kill the foreground service). Strongest feedback↔Sentry link. Action: confirm POST_NOTIFICATIONS grant + foreground-service hardening shipped in the build these testers ran (release tagging would tell us — it's broken).
- **Stuck on logo (Android #4/#5/#8/#9)** ↔ **`QARIAHV2-F` ANR (only 1 capture)**. The gap is the story: heavy cold-start (catalog network fetch w/ 10s timeout + Mushaf Skia/SQLite preload + bundled DB imports — the exact Sprint 30/31 perf targets) can hang on slower/low-RAM Samsungs. `bundleFirstCatalog` (B2) addresses the offline-hang; verify it's in the testers' build.
- **iOS translations don't land on first ayah (#1)** ↔ known `initialScrollIndex`/FlashList pre-measurement no-op (Sprint 23 standing rule #6). Likely the same fix pattern in the translations view.

---

## Deliverable 2 — questions to ask each person

> All respondents are numbered testers, so each can be followed up directly. Lead with the 3 fields that let us find their event in Sentry: **exact device model, OS version, app build number** (Settings → About), plus **roughly when** it happened.

### Android
- **#1 (crashes sometimes):** Which screen/action right before each crash? Does it crash on launch or mid-use? Device model + Android version + build number? Roughly what date/time was the last crash (so we can match it in Sentry)? On Wi-Fi or cellular?
- **#2 (can't scroll Mushaf while listening / playback settings):** When you say "can't scroll" — is the page frozen, or does it snap back? Does it happen with *every* reciter or only some? Can you scroll the Mushaf when audio is paused? (Set expectation: follow-along/auto-scroll currently only ships for Zaynab Talha.)
- **#3 (stops mid-ayah / tafseer):** Does the audio stop only when the screen is off or the app is backgrounded, or also with the app open in front? Which reciter besides Anbiya? For tafseer: did the other versions used to be downloaded and now show as gone, or do they fail when you try to download them? Build number?
- **#4 (S25 Ultra stuck on logo):** Exact build number from the Play Store listing? Does it hang forever or eventually open? Does force-stop + reopen help? Wi-Fi vs cellular vs offline? Could you grab a screen recording of the launch? (S25 Ultra is high-end — rules out low-RAM; points at a network/init hang.)
- **#5 (doesn't open at all):** Device model + Android version? Did it *ever* open (first install), or never? Anything on screen, or instant close? Build/version number?
- **#6 (no issues):** Which device + Android version + build? (Anchors a "known-good" baseline.) Anything that felt slow even if not broken?
- **#7 (detailed UX):** Browse-by-rewaya "only 4" — do you expect specific missing riwayat (which)? Munira Abduh — which spelling/which reciter exactly? Playback "controls under the nav bar" — can you send a screenshot? Device + build for the safe-area issue.
- **#8 (10+ min stuck, new Samsung):** Exact Samsung model + Android version? Was this the public beta or internal? Does the green logo animate or is it frozen? On the same Wi-Fi, does the website/other apps load? Screen recording if possible.
- **#9 (stuck on green logo):** Device model + Android version + build? Reinstall from Play Store or sideloaded APK? Offline or online when it hung?
- **#10 (no install/beta option in Play Store):** Which Google account/email is enrolled? What does the Play listing show (screenshot)? Are they on the internal vs public beta link? (This is enrollment, not a crash — likely fixable by re-sending the opt-in link.)

### iOS
- **#1 (translations don't land on first ayah):** Please share the screen recording (Drive link). Which surah + reciter? Does it happen on first open of that surah or every time? iOS version + build number? Does it also happen in "regular mushaf" or only the other view?
- **#2 (wrong reciter name in floating player):** Share the screenshot. Repro steps: which reciter did you start with, which did you switch to from the banner? Does the name correct itself if you reopen the full player, or stay wrong? Does the *audio* match the name, or is the audio also wrong? Build number?

---

## Deliverable 3 — standard bug-intake questionnaire (+ Sentry linking)

### A. The form (every bug report should capture)

**Required (these are what let us find your event in Sentry):**
1. **Device model** (e.g. "Samsung Galaxy S25 Ultra", "iPhone 15 Pro")
2. **OS version** (e.g. "Android 14", "iOS 26.5")
3. **App build number** — Settings → About → tap the version (e.g. "3.1.8 (1261)")
4. **Date & approximate time it happened** (with timezone) — used to locate the event
5. **Platform** (Android / iOS) and install source (Play Store / TestFlight / sideload)

**The bug:**
6. **What happened** vs **what you expected**
7. **Exact steps to reproduce** (numbered)
8. **Specific content involved** — reciter name + surah + ayah (most of our bugs are reciter/surah-specific)
9. **Frequency** — every time / sometimes / once
10. **Network** — Wi-Fi / cellular / offline
11. **Attachment** — screenshot or, ideally, a screen recording (several testers already volunteered these — make it standard)

> Keep it to ~6 quick fields in the actual UI; items 1–3 can be auto-filled by the app (see C).

### B. Bug classes worth a tailored micro-question

| If the report is about… | Ask specifically |
|---|---|
| App won't open / stuck on logo | Build number; hangs forever vs eventually opens; offline or online; does force-stop+reopen help; screen recording of launch |
| Audio stops / restarts | App in foreground or backgrounded/screen-off; which reciter+surah; every time or sometimes; phone battery-optimization settings for the app |
| Mushaf / scroll / "wrong ayah" | Which surah+reciter; first open vs every time; "regular mushaf" or another view; screen recording |
| Wrong reciter name / player state | Start reciter → switched-to reciter; does audio match the name; does reopening fix it |
| Missing reciter / wrong catalog data | Exact reciter name + spelling; where they expected to see them (which row) |

### C. Making bug reports auto-link to Sentry (recommended build work)

Right now feedback (this sheet) and Sentry are two disconnected systems, and Android events aren't even release-tagged. To close the loop:

1. **Set Sentry user context on sign-in.** `Sentry.setUser({ id, email })` at QF auth (currently `user: null`). Then a named tester's feedback can be pivoted to their events with `query=user.email:<them>`. *(Privacy: tester cohort only / hashed id.)*
2. **Fix Android release tagging.** The ANR landed with `release: None`. Ensure `dist`/`release` are set in `Sentry.init` (or the gradle plugin injects them) so Android crashes tie to a build — without this, items 3/4 of the form can't be matched.
3. **Wire an in-app "Report a problem" → Sentry User Feedback.** `@sentry/react-native` supports `Sentry.captureFeedback({ message, name, email, associatedEventId })`. If we attach it to the most recent error event id, the report lands **on** the crash in Sentry — feedback and stack trace in one place. For "stuck on logo" this won't catch the pre-init hang, but it covers the in-app classes (audio, scroll, player).
4. **Breadcrumb the cold-start sequence.** Add `Sentry.addBreadcrumb` at each boot step (catalog fetch start/end, Mushaf preload, DB import). Then if an ANR fires during boot, the breadcrumbs show *where* it stalled — directly attacking the #1 theme's blind spot.
5. **Capture a non-fatal "slow boot" signal.** If `prepare()` exceeds, say, 8s, fire `Sentry.captureMessage('slow-cold-start', {extra:{elapsed, lastStep}})`. Turns the invisible "stuck on logo" hang into a queryable Sentry signal even when it doesn't hard-crash.
6. **Add build number to the share/Settings screen prominently** so testers can copy it into reports (item 3).

### D. Cheapest interim (no build change)

Add three columns to the feedback sheet — **Device model · OS version · Build number · Date/time** — and require them. With device + time we can already locate most events in Sentry by `query=device:<model>` + sorting by date. That alone would have let us match Android #1/#4/#8 today.

---

## Suggested priority order

1. **P0 — Boot hang on Samsung** (#4/#5/#8/#9): add boot breadcrumbs + slow-boot capture + fix Android release tagging, then chase with the device/build answers. Verify `bundleFirstCatalog` is in the testers' build.
2. **P0/P1 — Audio stops mid-ayah** (#3a / `QARIAHV2-C`): confirm Sprint-24 foreground-service + POST_NOTIFICATIONS hardening shipped to these builds; check battery-optimization guidance.
3. **P1 — iOS scroll-to-first-ayah** (#1, has recording) and **wrong reciter name** (#2, has screenshot): both reproducible, both have artifacts.
4. **P2 — Catalog/data** (Munira Abduh, "only 4 riwayat", only-Ibn-Kathir tafseer).
5. **P2 — UX** (User 7 list), **distribution** (#10 enrollment).
6. **Sentry hygiene:** resolve fixed issues (`-A/-B/-6`), fingerprint/ignore sync noise (`-7/-8/-E/-D`), confirm dev-event drop is live.
