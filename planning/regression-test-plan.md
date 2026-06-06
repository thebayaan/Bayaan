# Qariah v2 — Android Regression Test Plan

**Purpose:** a reusable, device-runnable checklist that proves no functionality regressed **and** no performance regressed before a build ships. Run it on the attached **Pixel 3** against a **release** build.

**Results are logged over time** in [`regression-test-results.md`](./regression-test-results.md) — one filled entry per build tested (template in the Appendix below + that file).

**When to run:**
- Before every prod/public-beta promotion (full suite).
- After any boot-sequence, Mushaf, audio, catalog, or store-selector change (full suite — these are the high-blast-radius surfaces).
- After a routine upstream-sync sprint (full suite — the merge conflict surface is exactly where silent regressions hide; Sprint-29 rule #5).
- After a small Qariah-only UI change (the affected functional rows + the perf smoke run).

**Device under test:** Pixel 3 (`8BNX1CU9Z`, blueline) — Android 12 / SDK 31, ~3.66 GB RAM, arm64-v8a. A 2018 / 4 GB device is the deliberate floor: if it's smooth here, it's smooth everywhere.

> **HARD RULE #15 — build variant matters.** All performance judgements (cold start, jank, scroll, memory) MUST come from a **release** APK (standalone, no Metro). Debug-over-Metro runs JS 5–10× slower and balloons PSS (~1.45 GB vs a few hundred MB) — on this device it reads as "unusable" even when the code is fine. Functional pass/fail is OK on debug; perf numbers are not.

---

## 0. Setup

```bash
# 1. Confirm the device
adb devices -l                       # expect 8BNX1CU9Z ... model:Pixel_3

# 2. Build + install a RELEASE APK (sideload, arm-only — fast, real timings)
cd ~/claude/qariah-v2
SIDELOAD_ARCHS=arm64-v8a ./scripts/android-archive.sh        # -> /tmp/qariah-*.apk
adb -s 8BNX1CU9Z install -r /tmp/qariah-<ver>-<build>.apk

# 3. Sanity: it must NOT be debuggable (rule #15)
adb -s 8BNX1CU9Z shell run-as com.qariah.app id   # MUST print "run-as: package not debuggable"

# 4. Note the build under test
adb -s 8BNX1CU9Z shell dumpsys package com.qariah.app | grep -m1 versionName

# 5. WAKE + UNLOCK the device before any perf run (see below — a locked screen silently invalidates the whole run)
adb -s 8BNX1CU9Z shell input keyevent KEYCODE_WAKEUP
adb -s 8BNX1CU9Z shell wm dismiss-keyguard
```

- **Package:** `com.qariah.app` (public beta / prod) or `com.qariah.app.beta` (internal beta — pass `--pkg` to the perf script).
- **⚠️ Unlock the device first.** A locked/keyguard screen makes `am start` launch *behind* the lockscreen → empty cold-start times, bogus PSS (~92 MB), zero captured frames — and the run still reports "success." The perf script now wakes + dismisses keyguard + checks the activity reached `RESUMED` and warns if not, but confirm the screen is on and unlocked before trusting any numbers. (Caught in the 2026-06-05 QA run.)
- **Metro / `adb reverse` is only for debug builds.** A release APK is self-contained; do not start Metro for this suite.
- **Auth-gated rows (A6 downloads / A7 notes & reflections / A8 sign-in & data) use the QA test account** `omar@qariah.org` — password in gitignored `.env.local` (`QA_TEST_PASSWORD`), **never committed**. Run a **signed-in pass** for these in addition to the anonymous pass. Sign-in is QF OAuth (Chrome Custom Tab → consent → ALLOW → redirect); **verified driveable 2026-06-05** via `adb -s 8BNX1CU9Z shell input text "$QA_TEST_EMAIL"`. (A6 downloads needs no auth — only the notes/reflections/sync rows do.)
  - **⚠ Known false-fail trap (F-SET-02):** the screen *is* coded to auto-pop on success (`sign-in.tsx:31` — `useEffect status==='authenticated' → router.back()`), but the 2026-06-05 run needed ~3 ALLOW taps before the session landed, and on the non-completing taps the screen correctly stays on "Sign in to Qariah" — which *looks* like failure. Back out and confirm Settings → Account shows the email **before** marking F-SET-02 fail. The thing to actually watch for is **flaky QF OAuth completion on Android Chrome Custom Tabs** (`openAuthSessionAsync`/token-exchange not resolving on the first ALLOW) — candidate TECH_DEBT: repro + harden completion, *not* a missing auto-dismiss.

---

## Part A — Functional regression suite

Mark each **P** (pass) / **F** (fail, file a bug) / **N/A**. A change is not done until every row it touches passes here **and** on the iOS sim (hard-rule #5 is both platforms).

> **Flag-aware note (don't false-fail) — verified against `config/featureFlags.ts`:** Qariah intentionally hides some Bayaan-inherited surfaces. **Expected ABSENT** (do NOT report as bugs): Adhkar tab/audio (`adhkar:false`), **Ambient Sounds overlay** (`ambientAudioOverlay:false` — Qariah ships it off), the **word-by-word transliteration overlay** (`wordByWordTransliteration:false`), Recitation-Style filter (Mojawwad/Murattal), the Listen-tab Most-Played / New-to-Quran / Featured / Playlists / Tajweed / Memorization rows, "My Uploads" tab unless signed in with upload rights. Qariah's Listen tab ships **7 rows**: Browse by Rewaya · Country · Full Quran · Trending This Week · Newly Added · Honored · Paradise.
>
> **Expected PRESENT — test, don't skip:** Follow-along highlight ships (`ayahFollowAlong:true`) → F-MUS-04. Sleep timer ships (`sleepTimer:true`) → F-AUD-10. The **Search tab** is always-visible and ungated → A2.5.

### A1. First launch / onboarding / offline
| ID | Step | Expected |
|---|---|---|
| F-ONB-01 | `pm clear com.qariah.app` → cold launch | Splash → onboarding (no crash); past splash < ~6 s |
| F-ONB-02 | Complete onboarding to Listen tab | All 7 rows populate with reciter/surah cards + photos |
| F-ONB-03 | `pm clear` then **enable airplane mode** → launch | App still usable: bundled catalog renders, can browse (bundle-first catalog, B2) |
| F-ONB-04 | Airplane-mode launch → tap a reciter → play a **downloaded/cached** surah | Plays; uncached surah shows a graceful network error, not a crash |
| F-ONB-05 | Re-enable network after F-ONB-03 | Catalog silently upgrades to live (no UI flap, no duplicate rows) |
| F-ONB-06 | `pm clear` → onboard → **first** QF sign-in | V1RestoreModal mounts with **no `GestureHandlerRootView` crash** (Sprint-17 crash class); restore merges |
| F-ONB-07 | Cold-launch via **deep link / shared audio intent** (share an audio file to Qariah, or open a `qariah://` / applink) | Routes to the target screen; no crash (different init order than tab-launch) |

### A2. Listen tab — browse rows
| ID | Step | Expected |
|---|---|---|
| F-LST-01 | Scroll the full Listen tab top→bottom | Smooth; all 7 rows render; gradient-mesh cards correct |
| F-LST-02 | "Browse by Rewaya" → tap a narration (e.g. Warsh) | Filtered recitation list opens; Arabic rewaya glyphs render |
| F-LST-03 | "Browse by Country" → tap a country | Country silhouette renders; filtered reciter list |
| F-LST-04 | "Full Quran" row | Splits Arabic vs translation reciters; both groups present |
| F-LST-05 | Trending / Newly Added / Honored / Paradise rows | Each non-empty, tappable, opens correct destination |
| F-LST-06 | Shuffle entry (top grid) | Starts a random recitation, mini-player appears |

### A2.5. Search (always-visible 5th tab, ungated — exercises the catalog index downstream of B2)
| ID | Step | Expected |
|---|---|---|
| F-SRCH-01 | Open the Search tab | Renders; input focusable |
| F-SRCH-02 | Query a reciter name | Results return; tap navigates to the reciter |
| F-SRCH-03 | Query a surah | Result returns; tap navigates to the right surah |
| F-SRCH-04 | Query gibberish / clear the field | Graceful empty/no-match state — not blank, not a crash |
| F-SRCH-05 | In-reader Mushaf search (`MushafSearchView`) | Returns matches and jumps to the verse |

### A3. Reciter profile (TECH_DEBT #114 — mandatory in every boot-gate)
| ID | Step | Expected |
|---|---|---|
| F-RCP-01 | Open a **single-recitation** reciter profile | Loads fully — **no infinite skeleton / hang** (the S24/hotfix regression) |
| F-RCP-02 | Open a **Full-Quran** reciter profile | Surah list (up to 114) renders; scroll all the way |
| F-RCP-03 | Switch rewayat tabs on a multi-narration reciter | List updates per tab; scroll position sane |
| F-RCP-04 | Tap any surah row | Plays; Mushaf nav lands on the right page (partials at their start ayah) |
| F-RCP-05 | Bio / country / translation chips + "Read more" | Render; "Read more" expands |

### A4. Audio playback
| ID | Step | Expected |
|---|---|---|
| F-AUD-01 | Play a surah → mini-player | Shows reciter name + photo; progress advances |
| F-AUD-02 | Open full player → scrub, pause, resume, next/prev | All controls work; no audio glitch |
| F-AUD-03 | Queue screen | Track rows show reciter **photo + name** (not colored squares) |
| F-AUD-04 | **Background playback:** play → home → wait 30 s | Audio continues; media notification present (POST_NOTIFICATIONS) |
| F-AUD-05 | Lock screen controls | Play/pause/seek from lock screen work |
| F-AUD-06 | Background on Pixel 3 specifically | Foreground service not killed within seconds (Android-13+ notif perm) |
| F-AUD-07 | Mini-player does **not** block scroll in Browse-All grids | Can scroll the last row past the mini-player (bottom inset) |
| F-AUD-08 | **Ambient Sounds stays OFF** (`ambientAudioOverlay:false`) — open the full player + verse-actions sheet | **No** Ambient Sounds entry/sheet anywhere (regression guard against an accidental re-enable) |
| F-AUD-09 | **Audio interruption** (`interruptionMode:'doNotMix'`): play → take a call / let another media app grab focus → return | Recitation pauses on focus loss and resumes (or stays paused per policy) — **no glitch, no double-audio** |
| F-AUD-10 | **Sleep timer** (`sleepTimer:true`) | Timer counts down; playback stops at zero |

### A5. Mushaf (highest blast radius — exercise fully after any boot/Mushaf change)
| ID | Step | Expected |
|---|---|---|
| F-MUS-01 | **Cold launch → tap Mushaf within ~3 s** (before deferred preload would finish) | Page renders, **no blank/no missing glyphs/no crash** (B1 defer guard) |
| F-MUS-02 | Open Al-Baqarah → turn 10+ pages forward and back | Correct text; no blank pages; no crash |
| F-MUS-03 | **Partial-ayah seek:** Hajar Boussaq Al-Baqarah **Warsh (197–286)** | Mushaf opens at ayah **197**, not ayah 1 (S23/S24 regression class) |
| F-MUS-04 | Follow-along: play with highlight on | Highlight + auto-scroll track the playing ayah |
| F-MUS-05 | Arabic render correctness on a dense page (e.g. Al-Baqarah) | Diacritics + Arabic-Indic ayah numerals render correctly; no tofu/missing glyphs; RTL order correct |
| F-MUS-06 | Rewayah switch + font-size change in reader | Re-layout correct; no crash; glyphs intact |
| F-MUS-07 | Continuous (vertical) reading mode | Scrolls; text correct |
| F-MUS-08 | Page-jump: tap page number → enter N → go | Navigates to clamped page [1,604] |
| F-MUS-09 | Inline community reflections (Mushaf list view) | One top card under the ayah + "View N more" link (when signed-in scope allows) |

### A6. Downloads — Translations & Tafseer
| ID | Step | Expected |
|---|---|---|
| F-DL-01 | Download a translation | Progress → completes → usable in reader |
| F-DL-02 | **Double-tap a download** rapidly (concurrent guard, PR #292) | Second tap shows "Download in progress…", does **not** start a duplicate |
| F-DL-03 | Start a tafseer **while only a translation is downloading** (and vice-versa) — *not* a 2nd item on the same axis | **Allowed** — guards are per-axis independent (separate stores + DBs; `TranslationsContent.tsx:203/259`). NB: a 2nd item on the *same* axis correctly blocks — that's F-DL-02, don't conflate (the 2026-06-05 run mislabeled a same-axis block as cross-axis). |
| F-DL-04 | Delete a downloaded item | Removed; reader falls back gracefully |

### A7. Notes & reflections (signed-in)
| ID | Step | Expected |
|---|---|---|
| F-NOTE-01 | Long-press ayah → Add Personal Note → save | Saved locally; appears in Collection → Personal Notes |
| F-NOTE-02 | Long-press ayah → Publish Reflection | Published to QuranReflect; appears in Reflections |
| F-NOTE-03 | Edit a note | Single edit; **no duplicate** local row or QF post; body syncs to QF |
| F-NOTE-04 | Remove a note | Gone locally **and** propagated to QF (won't return on fresh-install restore) |
| F-NOTE-05 | Reflections popup from verse-actions sheet | Full list + "View all on QuranReflect" link |

### A8. Settings / account / data
| ID | Step | Expected |
|---|---|---|
| F-SET-01 | Settings → back arrow on sub-screens | Feather arrow renders; back works |
| F-SET-02 | Sign in (QF OAuth) | Completes; account email shows in Settings |
| F-SET-03 | First sign-in → V1 restore modal | Offers Restore/Skip; Restore merges favorites (reciters/recitations/surahs) |
| F-SET-04 | Your Data → Export | Produces a JSON via share sheet |
| F-SET-05 | Your Data → Import that JSON | Preview counts → merges without dupes |
| F-SET-06 | Sign out (confirm modal) | Buttons visible above mini-player; signs out; local data intact |

### A9. Cross-cutting reliability
| ID | Step | Expected |
|---|---|---|
| F-REL-01 | Run a 5-min session touching all tabs | `adb logcat | grep -iE "FATAL|ANR|AndroidRuntime"` → nothing for `com.qariah.app` |
| F-REL-02 | Rotate / background / foreground repeatedly | No crash, state retained |
| F-REL-03 | Low-memory: open Mushaf, background heavy app, return | App resumes (or cold-restarts cleanly to last state), no corrupt UI |

---

## Part B — Performance regression suite (scripted)

Run the harness on the **baseline** (current `qariah-main` release APK) and on the **branch** release APK, **same device + same env (catalog env, screen on, idle)**, then diff.

```bash
# baseline (qariah-main build installed):
./scripts/perf-measure-android.sh --label baseline --mushaf

# branch build installed (same flags/env):
./scripts/perf-measure-android.sh --label branch --mushaf

# compare:
diff /tmp/qariah-perf/baseline-*.txt /tmp/qariah-perf/branch-*.txt
```

The script captures: cold start ×5 (`am start -W -S` median), OS `Displayed` first-frame time + TTI screenshot bracket, Listen-tab PSS, optional Mushaf PSS, Listen-tab scroll jank + GC churn, and APK composition (summed across all split APKs).

> **Caveats baked into the harness:** (1) it **hard-aborts on a debuggable build** (rule #15); (2) it wakes + dismisses keyguard + warns if the app isn't `RESUMED` (a locked screen silently invalidates a run); (3) `--mushaf` PSS/jank is **interactive-only** — from a non-TTY (e.g. an automated agent) it skips, so **Mushaf page-turn jank must be captured manually** until a deep-link + scripted-swipe path is added (backlog §B3).

### B1. Baseline + living comparison (Pixel 3, **release** only)
Baseline = `3.1.8 (1259)` pre-Sprint-30 (the regression floor). "Latest" = most recent logged run in [`regression-test-results.md`](./regression-test-results.md). **A branch must not regress past the pass criterion.**

| Metric | Baseline (1259) | Latest measured (1267, 2026-06-05) | Pass criterion |
|---|---|---|---|
| **TTI → first content frame** ⟵ *gated headline* | ~5–6 s | ~4 s | **≤ baseline; target ≤ 3.5 s** |
| Cold start `am start -W -S` median (secondary — ≈ time-to-first-*frame*, often a blank splash) | 5.08–5.47 s | 4509 ms | ≤ baseline (informational, not the gate) |
| PSS — Listen tab | 378 MB | 384 MB | **≤ ~400 MB** |
| PSS — Al-Baqarah/reading page (resting) | ~550 MB (620 peak) | 569 MB | **≤ ~580 MB** (≤ ~480 after Track-A A1/A2) |
| Listen scroll jank | 3.5% janky, p99 38 ms | 3.87% janky, **p99 61 ms** ⚠ | **≤ ~6% janky, p99 ≤ ~40 ms** |
| Mushaf page-turn jank | 5.3% janky, p99 26 ms | not measured (non-TTY) | **≤ ~6% janky, p99 ≤ ~40 ms** |
| GC pause during Mushaf | ~76 ms explicit, native 164 MB | — | no new GC-pause increase |
| APK (universal sideload) | 294 MB | 224 MB | **≤ baseline** |
| Crashes / ANR / OOM (session) | none | none | **zero** |

> ⚠ The 1267 run's Listen p99 (61 ms) is over the 40 ms floor — two single-frame outliers (61/77 ms) on a 4 GB device while janky% stayed healthy at 3.87%. **Soft miss, not a functional bug** — re-check on the next diff; if p99 climbs further or janky% breaches 6%, it's a real regression.

### B2. Interpreting results
- **TTI (first content frame) is the gated headline**, not `am start`. On this app the first frame is a blank sage splash (~5 s), so `am start -W -S` TotalTime measures *time-to-blank-splash* and is blind to the B1/B2 TTI wins — keep it as a secondary signal only. The harness now also parses the OS `Displayed …: +Xms` line for an exact first-frame number.
- **Compare medians, not single runs** (the device thermal-throttles).
- **Reading-page PSS** is the OOM-risk proxy on a 4 GB device — a rise means more background-kills → more slow cold starts.
- **Jank must not regress** even if cold start improves — a faster boot that drops frames is a net loss.
- A change that **moves a number the wrong way is a regression even if every functional row passes** — flag it.

### B3. Metrics backlog (add to the harness when scoped — from the 2026-06-05 review)
Not yet captured; each is a known blind spot:
- **Sustained-playback memory growth** — `dumpsys meminfo` at t=0/5/10 min of continuous playback (the real OOM-on-4 GB path; resting PSS under-proxies it).
- **Jank *during* playback** — `gfxinfo reset` → play → scroll Listen (directly catches the F7 playback-tick re-render storm that B3 fixed).
- **Continuous-Mushaf scroll jank** (only page-turn is measured today) + a non-interactive Mushaf-jank path (deep-link + scripted swipes) so the harness can fill the row unattended.
- **dex2oat / install time** on first post-install launch (R8 is OFF, so install + first-run cost is a moving baseline — parse `Displayed` on the very first launch).

---

## Part C — Release gates (in order)

1. **Static gates** (every commit): `tsc --noEmit` · `eslint .` · `prettier --check` (via `node node_modules/prettier/bin/prettier.cjs`) · branding-conformance · `check-url-leaks.sh --dry-run` · **bundled-catalog freshness** — since B2 serves `assets/data/catalog.json` on first launch, confirm it was regenerated this build and its `DATA_VERSION` matches live, so a stale bundle can't pass functional tests while diverging from production.
2. **Functional suite (Part A)** — full, both platforms, on the **post-close commit** (Sprint-26 rule #7).
3. **Performance suite (Part B)** — baseline-vs-branch diff; no regression past §B1 floors.
4. **Boot-gate (hard-rule #5)** — iOS sim (Listen tab) + Pixel 3 **release** APK (Listen tab + open a Mushaf page **+ open a reciter profile**, TECH_DEBT #114). Run after the final commit.
5. **Internal beta before prod (Sprint-29 rule #5)** — boot-sequence / Mushaf / audio / catalog changes get an internal verification beta (`com.qariah.app.beta` + Play `beta` track) and a real-device shake-out **before** public/prod. Pre-flight the external-state HEAD check (hard-rule #14) before any catalog rewrite.
6. **Rollback levers** — perf changes ride feature flags (`deferMushafPreload`, `bundleFirstCatalog`) → flip OFF without a rebuild; build/asset-only changes revert by commit; Track-A upstream fixes never block Qariah prod (they arrive via a future sync).

---

## Teardown — after every run (leave the device idle)

Both suites leave the device **playing audio with the screen on**: the functional pass starts playback in A4 (Shuffle / tap-to-play), and the perf pass cold-launches repeatedly. On the shared Pixel 3 this loops recitation indefinitely and drains the battery between sessions (observed 2026-06-05 — audio was still playing well after the run had finished). Always close a run with:

```bash
PKG=com.qariah.app   # or com.qariah.app.beta when testing the internal beta
adb -s 8BNX1CU9Z shell input keyevent KEYCODE_MEDIA_PAUSE   # graceful pause
adb -s 8BNX1CU9Z shell am force-stop "$PKG"                 # kills the foreground AUDIO service (a bare pause leaves it alive)
adb -s 8BNX1CU9Z shell input keyevent KEYCODE_SLEEP         # screen off
# verify:
adb -s 8BNX1CU9Z shell pidof "$PKG"                         # → empty (process gone = audio stopped)
adb -s 8BNX1CU9Z shell dumpsys power | grep mWakefulness    # → Dozing / Asleep (screen off)
```

- **`am force-stop` is the load-bearing step.** `KEYCODE_MEDIA_PAUSE` alone pauses the track but leaves the foreground media service + notification alive, so audio can resume on the next media-key / Bluetooth / headset event. Force-stop tears the service down for good.
- **Ignore the stale `media_session` dump.** After force-stop, `dumpsys media_session` still prints the last `PlaybackState` (frozen — identical `updated=` timestamp) because the owning process is dead; that is **not** live playback. Trust `pidof` (empty) instead.
- Use `KEYCODE_SLEEP` (223), **not** `KEYCODE_POWER` (26) — power *toggles* the display and can wake an already-off screen back on.

---

## Appendix — per-release record template

Copy this into the sprint handoff / retro for each run:

```
Build under test: 3.1.8 (NNNN)  [release / com.qariah.app(.beta)]  SHA: <git rev>
Device: Pixel 3 8BNX1CU9Z   Date: YYYY-MM-DD   Tester:

PART A — Functional
  A1 onboarding/offline ...... P / F  (notes)
  A2 listen rows ............. P / F
  A3 reciter profile ......... P / F   <-- #114 mandatory
  A4 audio ................... P / F
  A5 mushaf .................. P / F
  A6 downloads ............... P / F
  A7 notes/reflections ....... P / F
  A8 settings/data ........... P / F
  A9 reliability ............. P / F

PART B — Performance (diff baseline vs this build)
  cold start median: ____ ms (baseline 5.1–5.5 s)
  TTI first-content frame: ____ s
  Listen PSS: ____ MB    Mushaf PSS: ____ MB
  Listen jank: __% p99 __ms   Mushaf jank: __% p99 __ms
  APK size: ____ MB   ABIs: ____
  Crashes/ANR/OOM: ____

Gates: tsc __ eslint __ prettier __ branding __ url-leak __ boot-gate(iOS/Android) __
Teardown: audio stopped (force-stop) __  screen off __
Verdict: SHIP / HOLD  —  reason:
```
