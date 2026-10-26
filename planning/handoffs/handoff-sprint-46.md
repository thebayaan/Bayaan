# Handoff — Sprint 46 (Pass B: CarPlay, Android Auto and native widgets)

## Status

**DONE (2026-10-18).** The sprint closed with all 13 tasks done and the Tier-2 release gate PASS on both platforms at
`7d5b5ec6`, 3.2.2 (2877). PR #617 merged (`ee9d4fdd`). Both internal betas are out: Play internal vc2877 and
TestFlight 3.2.2 (2881), after the owner created the widget App IDs (O3).

**What Omar must do:**
1. **Create the widget App IDs (O3)** in the Apple Developer portal (Certificates, Identifiers & Profiles →
   Identifiers → +): `com.qariah.app.widget` and `com.qariah.app.beta.widget`, each with the App Groups capability
   set to `group.com.qariah.app`. Or sign in to Xcode → Settings → Accounts with the team Apple ID, so automatic
   signing can create them. Then reply "go" and the agent runs `VERIFY_FIX=1 ./scripts/ios-archive.sh --upload
   --beta -y` from this branch.
2. **Test the Android beta** (Play internal, vc2877) with the owner cases below.
3. **Review and merge the sprint PR** with a merge commit (never squash). The PR link is in "Where".
4. **For Pass C (#242):** collect the Arabic names of the 67 catalog reciters and get a native-speaker review of
   the Qariah Arabic copy (O8). The Pass C beta waits for it.

**Where:**
- Branch `sprint-46-qariah-pass-b`; sprint PR: see `planning/ACTIVE_SPRINTS.md` (Sprint 46 row).
- Plan `planning/sprint-46-plan.md`; tasks `planning/sprint-46-tasks.md`; retro `planning/retro-sprint-46.md`.
- Tier-2 evidence: `~/claude/.scratch/sprint-46/tier2/RESULTS.md`; publish logs:
  `~/claude/.scratch/sprint-46/publish/`.
- Divergences: `DIVERGENCE_LEDGER.md` → "2026-10-18 — Sprint 46 Pass B".

## Headline

Pass B is merged into the sprint branch with a merge commit (`c2cddd43` of upstream `fca03eed`), with Qariah's
boot instrumentation re-homed into upstream's `services/appBoot.ts`, a core set of six widgets with the Qariah mark,
and nine Pass-B and UI fixes. CarPlay and Android Auto are in the code but cannot reach users yet (entitlement off,
no Play opt-in).

## What landed

See `planning/retro-sprint-46.md` → "What landed". Commits after the merge, in order: `d759febb`, `8a111b49`,
`0dd59fdf`, `e359d1e3` (widgets, mark, apple-targets patch, iOS native), `b7045d5e` (car uploads gate),
`8b25ec10`, `32b284a1`, `1d1dc948`, `fcbc43a7` (boot test, branding, release tooling, tsc), `3586f16e`,
`34618f97`, `84e8bdbf`, `be244ce7`, `e82d572d` (#250, #267, #258, #265, #259), `65b73292` (#265 cutouts),
`c1413e52`, `7d5b5ec6` (review fixes).

## What did not land

- **The iOS beta** (O3, above).
- **CarPlay / Android Auto checks:** not runnable until Apple grants the CarPlay audio entitlement (O1) and the
  owner decides on Android Auto (O4).
- **Car artwork on Qariah R2:** the widgets and the car hotlink Bayaan's CDN (#286); a copy needs Osman's
  agreement.

## Owner decisions (GATE 2)

- **(a) O3:** create the widget App IDs (above).
- **(b) The six-widget core set:** check it on the beta (names, the Q mark, each tap). Ask for more surfaces if
  you want them (`config/nativeWidgets.config.js`).
- **(c) #289:** should the beta get its own App Group (`group.com.qariah.app.beta`) before the first qariah-main
  production release? It needs a portal change and a beta data move.
- **(d) #286:** ask Osman whether Qariah may copy the car surah tiles to its R2.
- **Still open from Sprint 45:** the Pass A visible changes, the sign-out copy (j), #256 (H3 trade-off) and #252
  (upstream `native-build.yml`).

## Deferred to Sprint 47

1. **Pass C (TECH_DEBT #242)** — Expo SDK 57 + the Arabic UI. Gate: the Pass B PR is merged and its beta is
   healthy; O8 before the Pass C beta. Pass C also retires the temporary `CarTemplateBuilder.swift` fix.
2. **The link and reader set (Bucket A), one story:** #281 (a page link does not move an open reader), #282 (a
   `mushaf/N` link or the Continue Reading widget stacks a second reader), #283 (iOS: no way back after a cold link).
   The widgets make these frequent. Upstream candidates.
3. **#285** — Android widget Play starts at 0:00 (reproduce first).
4. **#284** — Android landscape pager offset; **#295** — the queue header under the player top bar.
5. **#291, #292, #293, #294** — prebuild and toolchain debt (#293: check Sentry for Android source maps).
6. **#287, #288, #290** — Bucket B/C.
7. **Upstream drafts (owner first)** — `planning/upstream-drafts/sprint-45/` (unchanged), plus new candidates from
   this sprint: the `restoreSession` car-gate `try` placement, the car uploads gate, the App Group seam (RFC-021
   follow-up), the #258 queue layout, the #265 reading page size, the #267 sheet mount rule, the tsc exclude.
8. **#233** — carry.
9. **#297 + #296 (owner request, 2026-10-18)** — analytics events for creating verse notes and highlights, by ayah
   (`hooks/useVerseActions.ts`), and `rewayah_id` on `playback_completed`. The engagement dashboard counts notes,
   highlights and the finish rate per riwayah only from the build that ships them. Check the upstream seam first (#297).

## New standing rules

Folded into CLAUDE.md "Standing rules" (Sprint 46): check the team's bundle ids with the API before the first
archive of a new extension; review an Android prebuild diff before you commit it; read a component's tests before
you change its callback contract.

## Boot-gate result

**Tier 2 PASS on both platforms** at `7d5b5ec6`, 3.2.2 (2877). Detail in `planning/retro-sprint-46.md` →
"Verification". 71 PASS, 10 FAIL (five defects, none P0: #281–#285), 2 KNOWN (#219), 39 NOT RUN.

## Owner test cases

Owner test cases for 3.2.2 (2877), Android beta now, iOS after O3:

- **Stage 1 path:** QP-00 to QP-12 (iPhone: skip QP-00 and QP-02).
- **This sprint:**
  - #267 signed in: Settings → Sign out → Cancel; Your data → Import → Cancel (Android).
  - #265 and ROT-01: List + Horizontal in landscape on a physical iPhone with a Dynamic Island.
  - EDG-20, ROT-04: a physical iPad in Split View and Stage Manager (#269).
  - MSH-04 / QP-12 (Warsh) on iOS.
  - WID cases on iOS: add Continue Listening, Continue Reading, Quick Surah and Ayah of the Day, and tap each one.
    Check the Live Activity (expanded and lock screen), PlaybackControl in Control Center, and the share intent.
- **The triggered areas:** AUTH-01 to AUTH-12, BGA-01, BGA-04 to BGA-06, PLY-04, PLY-07, PLY-08, STB-01, STB-02,
  STB-03, STB-07, STB-08, PERF-03, EDG-06, EDG-10, EDG-13, EDG-14, EDG-18, LNK-01.

The estimate is about 2 h 30 min, plus the STB-02 soak (2 h).

**Run on the RC:** UPG-01, UPG-02 and UPG-05 on iOS.

## TestFlight build

- **iOS:** TestFlight `com.qariah.app.beta` **3.2.2 (2881)**, Delivery UUID `69fa6e5c-2188-4cd2-84a9-7d78c5ab8e92`,
  QF prelive, built from `f2120f29` (the sprint tip; code-identical to `7d5b5ec6` and to the merge `ee9d4fdd`). Log:
  `~/claude/.scratch/sprint-46/publish/ios-archive-2.log`. The first try stopped at signing ("No profiles for
  'com.qariah.app.beta.widget'" after "Authentication failed … bearer token"; log `ios-archive.log`); it worked after
  the owner created the widget App IDs (O3).
- **Android:** Play internal track, versionCode **2877** (3.2.2), QF prelive, built from `7d5b5ec6`. Edit
  `12441736900746956460` committed; the script printed no "NOT in review" warning. AAB 244 MB
  (`android/app/build/outputs/bundle/release/app-release.aab`); log `~/claude/.scratch/sprint-46/publish/android-archive.log`;
  audit row in `build/last-play-upload.ndjson`. The Play floor is now 2877, so a future `hotfix/3.2.0-anr-splash`
  build must derive above 2877.

## Fixed-in stamp (Step 14b)

Not run: no Sprint 46 commit or PR refers to a GitHub issue (the `Refs:` lines name TECH_DEBT rows, and
`stamp-fixed-in.mjs` would read them as issue numbers). `daily-card.mjs --release-watch` will name 2877 as a build
that no issue claims; that is expected. 2877 is in `engagement.buildsToWatch`.
