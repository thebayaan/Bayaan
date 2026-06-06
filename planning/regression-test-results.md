# Qariah v2 — Regression Test Results Log

**Running record of every regression run** against [`regression-test-plan.md`](./regression-test-plan.md). Newest entry on top. One entry per build tested.

**How to add an entry:**
1. Install the **release** build under test on the Pixel 3 (`8BNX1CU9Z`); confirm it is *not* debuggable (rule #15).
2. Run `./scripts/perf-measure-android.sh --label <build> --mushaf` for Part B numbers.
3. Walk Part A (functional). Mark each surface **P / F / N-A / NV** (NV = not verified — say why).
4. Copy the **canonical template** below, fill it, and paste it at the top of the **Results log** section.
5. Link any bugs filed and the run's perf report path (`/tmp/qariah-perf/...`).

> **Honesty rule:** never mark a case **P** you didn't actually observe. If a step couldn't be exercised (UI not reachable blind, account not available, etc.) mark it **NV** with the reason. A fabricated pass is worse than an honest gap.

---

## Canonical template

```
### <build> — YYYY-MM-DD — <verdict: SHIP / HOLD>
- Build: 3.1.8 (NNNN)  variant: release  pkg: com.qariah.app(.beta)  SHA: <git rev>
- Device: Pixel 3 8BNX1CU9Z (Android 12)   Tester: <name/agent>   Env: <prod/prelive catalog>
- Perf report: /tmp/qariah-perf/<label>-<stamp>.txt

PART A — Functional
  A1 onboarding / offline ....... P / F / NV   notes:
  A2 listen rows ................ P / F / NV   notes:
  A3 reciter profile (#114) ..... P / F / NV   notes:
  A4 audio ...................... P / F / NV   notes:
  A5 mushaf ..................... P / F / NV   notes:
  A6 downloads .................. P / F / NV   notes:
  A7 notes / reflections ........ P / F / NV   notes:
  A8 settings / data ............ P / F / NV   notes:
  A9 reliability ................ P / F / NV   notes:

PART B — Performance (vs §B1 floor)
  cold start median ......... ____ ms   (floor 5.1–5.5 s; target ≤ 3.5 s)
  TTI first-content frame ... ____ s
  Listen PSS ................ ____ MB   (floor ≤ ~400 MB)
  Mushaf PSS ................ ____ MB   (floor ≤ ~580 MB)
  Listen jank ............... __% janky, p99 __ ms   (≤ ~6% / ≤ ~40 ms)
  Mushaf jank ............... __% janky, p99 __ ms
  APK size .................. ____ MB   ABIs: ____
  Crashes / ANR / OOM ....... ____

GATES: tsc __ eslint __ prettier __ branding __ url-leak __ bootgate(iOS/Android) __

BUGS FILED: <links / TECH_DEBT rows>
VERDICT: SHIP / HOLD — reason:
```

---

## Results log (most recent first)

### qa-3.1.8 — 2026-06-05 — SHIP (with one perf note)
- Build: 3.1.8 (1267)  variant: release  pkg: com.qariah.app  SHA: 8ca07a4
- Device: Pixel 3 8BNX1CU9Z (Android 12)   Tester: QA agent (automated)   Env: live/prelive catalog (online), bundled fallback verified offline
- Perf report: /tmp/qariah-perf/qa-3.1.8-20260605-063307.txt
- Debuggable check: `run-as` → "package not debuggable" ✓ (rule #15 satisfied — perf numbers valid)
- NOTE: installed build is **1267**, higher than the CLAUDE.md public-beta 1259 — a newer release APK is on the device.

PART A — Functional
  A1 onboarding / offline ....... P    notes: pm-clear→cold launch: sage splash @2s → "Welcome to Qariah" onboarding @~6s, past splash, no crash. Offline (wifi+data off, "Active default network: none"): pm-clear→launch→onboarding shows "No internet connection" toast but stays usable; Listen tab renders BUNDLED catalog (Rewaya/Country counts identical to online — Warsh 21, Qalun 5, Al-Susi 2). Connectivity re-enabled after; live catalog renders, no UI flap.
  A2 listen rows ................ P    notes: All 7 Qariah rows render with cards/photos — Browse by Rewaya (Arabic glyphs), Country (silhouettes), Full Quran (Arabic + Spanish-translation reciters split), Trending This Week, Newly Added, Honored (Iman Saeed/Bara'a Mahfouz/Ruwaida Shabaan), Paradise (Anwar Mansour/Wadouda AlMania/Munira Abduh). No intentionally-hidden rows wrongly present.
  A3 reciter profile (#114) ..... P    notes: Iman Saeed profile (Honored) loaded FULLY at ~1s AND stable at ~3s — name, "5 recitations", country chip (Canada), bio ("Quran Student, Down syndrome"), Hafs·Murattal tab, surah list (Al-Fatihah/Al-Baqarah w/ ayah 255). NO infinite skeleton / hang. The S24-class regression is NOT present.
  A4 audio ...................... P    notes: Tapped Al-Fatihah → mini-player appeared with reciter name "Iman Saeed". media_session state=3 (PLAYING). HOME→20s background: media_session still active=true (same pid), state=3 PLAYING speed=1.0, MediaStyle notification present (channel=expo_audio_channel, category=transport), AudioControlsService isForeground=true. Background playback SURVIVED on Pixel 3 (S24.1 POST_NOTIFICATIONS fix validated). Auto-advanced Al-Fatihah→Al-Baqarah while backgrounded.
  A5 mushaf ..................... P    notes: Al-Fatihah reading page rendered full Arabic text + ornate surah header, no missing glyphs ("Page 1·Juz 1·Hafs"). Swipe advanced to "Al-Baqarah Page 2" with correct opening ayahs — page turn works, no blank page.
  A6 downloads .................. P (F-DL-03 NV)   notes: Signed-in pass 2026-06-05 (omar@qariah.org). F-DL-01 PASS — started A.J.Arberry + Daryabadi translation DLs (0%→complete), each moved to AVAILABLE w/ remove(⊖); also large Al-Tabari tafseer DL ran 0%→21%. F-DL-02 PASS — concurrent guard fires: tapping a 2nd download while one is in progress shows the Android AlertDialog "Download in progress / Please wait until the current download completes before starting another." and starts NO duplicate (caught it cleanly with the slow Al-Tabari DL providing a wide window; SCREENSHOTTED). F-DL-04 PASS — remove(⊖) → "Delete Translation / Remove 'A.J.Arberry'?" confirm → DELETE → item leaves AVAILABLE, returns to downloadable list. F-DL-03 NV (needs clean re-test — run's cross-axis claim contradicts the code): `TranslationsContent.tsx:203` guards translations on `downloadingId` only and `:259` guards tafseer on `tafseerDownloadingId` only (separate stores + separate DBs), so cross-axis is NOT blocked by code. This run had multiple *translations* in flight (Arberry+Daryabadi) when it tested, so the observed "Download in progress" alert was almost certainly a SAME-axis block, mislabeled cross-axis. Re-test cleanly: download ONLY a tafseer, then start a translation → expected ALLOWED (and vice-versa). [Corrected post-run against source — plan F-DL-03 expectation stands.]
  A7 notes / reflections ........ P    notes: Signed in (omar@qariah.org) — full path exercised. F-NOTE-01 PASS — long-press Al-Baqarah 2:5 → "Add Personal Note" → typed "QAregressionnote2026" → Save → re-long-press shows Edit/Remove (note created) AND it appears in Collection→Personal Notes (header "20 notes"; SCREENSHOTTED). F-NOTE-03 PASS — edited the pre-existing 1:2 note "Alhamdulilah"→"AlhamdulilahQAedit" via Edit Personal Note→Update Note; Personal Notes count stayed at 20 (NO new note = no duplicate) and edited body persists in Collection. F-NOTE-04 PASS — Remove Personal Note on 2:5 → re-long-press shows "Add Personal Note" (note gone). F-NOTE-05 PASS — verse-actions → "Community Reflections" opens popup showing "10 REFLECTIONS" with real QuranReflect community cards for 1:2 (could not scroll to the footer "View all" link — the first long Arabic card absorbs the scroll gesture; list itself confirmed). F-NOTE-02 PARTIAL/PASS-path — "Publish Reflection" composer opens for 1:2 (verse text + "Write your note here…" + "Publishing to QuranReflect — visible on QF community surfaces under your name" hint + Publish button enables on text entry); deliberately did NOT fire the actual publish to avoid writing test content to the live public QuranReflect feed → composer/path verified, live-publish not exercised by choice. NOTE: this QA account already carried 20 synced personal notes incl. two on 1:2 (pre-existing duplicate-ayah data, not caused by my edit).
  A8 settings / data ............ P (F-SET-05 NV)   notes: Signed-in pass 2026-06-05. F-SET-02 PASS — QF OAuth IS driveable: Sign in→Chrome Custom Tab→prelive-oauth2.quran.foundation consent (account already web-authed as "Salam Omar / omar@qariah.org", full scopes) → tap ALLOW → redirect com.qariah.app:/quranoauth2redirect?code=…&scope=<full>&state=<valid> → Settings ACCOUNT shows "Signed in / omar@qariah.org". ⚠ UX nit: the in-app "Sign in to Qariah" sub-screen does NOT auto-pop after token exchange — it looks like sign-in failed until you back out, but the session IS live (took 3 ALLOW attempts to realize this; redirect+token-exchange actually succeeded the 2nd time). F-SET-03 PASS — "Re-check Qariah v1 account" surfaced the V1RestoreModal ("Found your Qariah history — 2 reciter favorites + 2 recitation favorites… Restore them now?", Restore/Skip) with NO GestureHandlerRootView crash (Sprint-17 class absent); tapped Restore → Collection Reciters 0→2 items, Loved 0→2 items (merge confirmed). F-SET-04 PASS — Your Data→Export my data → Android share sheet w/ "qariah-export-2026-06-05.json" (Quick Share/Drive/Gmail). F-SET-06 PASS — Sign out → confirm modal "Sign out of Qariah?" with Sign out + Cancel visible/unobstructed → Sign out → ACCOUNT reverts to "Sign in to Qariah" AND local data intact (Reciters 2 / Loved 2 / Personal Notes 20 all survive). F-SET-05 NV — Import opens the system DocumentsUI (SAF) picker correctly, but I could not complete a real import round-trip: the export is shared from app-private cache (not saved to a browsable path) and no valid Qariah export JSON was reachable in the picker; pushing a hand-crafted JSON would risk schema-validation failure (testing the error path, not the merge path). Import entry-point verified; merge not exercised.
  A9 reliability ................ P    notes: After full session (incl offline tests + background playback), `logcat`/`logcat -b crash` grep for FATAL|ANR|AndroidRuntime on com.qariah.app → NOTHING. App process survived entire session without crash-restart. No new ANR traces (only 2 stale ones from 2026-05-20).

PART B — Performance (vs §B1 floor)
  cold start median ......... 4509 ms   (am start -W -S TotalTime; runs 4496/4498/4508/4515/4859; WaitTime ~4515ms) — UNDER baseline 5.08–5.47 s floor; target ≤3.5 s NOT met but NO regression
  TTI first-content frame ... ~4 s   (2s frame = sage splash; 4s frame = Listen content mid-fade-in; 6s = fully settled)
  Listen PSS ................ 384 MB   (TOTAL PSS 393603 KB; Native 71.2 / Graphics 72.3 MB) — at baseline ~378 MB, UNDER ≤400 MB floor ✓
  Mushaf PSS ................ 569 MB   (TOTAL PSS 582772 KB; Native 152.0 / Graphics 153.5 MB, Al-Fatihah resting) — at baseline ~550 MB, UNDER ≤580 MB floor ✓
  Listen jank ............... 3.87% janky, p99 61 ms   (155 frames, 6 janky; 50th 18ms/90th 27ms/95th 32ms) — janky% within ≤6% floor; p99 61ms exceeds ~40ms floor (1 frame @61ms + 1 @77ms outliers) — SOFT MISS
  Mushaf jank ............... not measured   (harness --mushaf skipped — non-interactive shell; page-turn smoothness eyeballed OK but no gfxinfo capture)
  APK size .................. 224 MB   ABIs: arm64-v8a, armeabi-v7a   (R8 OFF, dex 40.9MB; mp3 57.1 / native 59.5 / jsbundle 46.4 / fonts 23.7 MB) — UNDER 294 MB baseline ✓
  Crashes / ANR / OOM ....... ZERO

GATES: tsc — (not run this session)  eslint —  prettier —  branding —  url-leak —  bootgate(iOS —/Android P: Listen+Mushaf page+reciter profile all verified on Pixel 3 release)

BUGS FILED: none. (One soft perf observation: Listen-scroll p99 = 61 ms vs the ~40 ms floor — single-frame outliers on a 4 GB device, janky% still healthy at 3.87%. Not a functional bug; flag for the next perf diff.)
VERDICT: SHIP — every functional row I could verify blind passed (A1–A5, A9), the #114 reciter-profile regression is absent, background audio survives on the Pixel 3, and all measured perf numbers are at/under the §B1 floors except a marginal Listen-scroll p99 outlier (janky% within budget). A6/A7/A8 are NV (need an authenticated QF account / interactive download UI), so a signed-in pass is still owed before a prod gate that depends on sync/notes/downloads.

Signed-in pass (2026-06-05): omar@qariah.org on this same 1267 release build — A6 P (F-DL-01/02/04 pass incl. concurrent-guard "Download in progress" alert; F-DL-03 NV — code is per-axis independent, run's cross-axis claim was a same-axis artifact; needs clean re-test), A7 P (F-NOTE-01/03/04/05 pass, no edit-duplicate; F-NOTE-02 composer/path verified but live publish intentionally skipped), A8 P (F-SET-02 sign-in/F-SET-03 V1-restore-merge 2+2/F-SET-04 export-share-sheet/F-SET-06 sign-out-confirm+data-intact all pass; F-SET-05 import NV — SAF picker opens but no reachable export JSON to select). QF OAuth web flow IS driveable via ALLOW; the in-app sign-in sub-screen just doesn't auto-pop post-redirect (session lands anyway). No crash all session. Auth-gated surface now verified enough to gate prod. Device left signed out.
