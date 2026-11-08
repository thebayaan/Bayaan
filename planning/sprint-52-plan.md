# Sprint 52 — Qariah on iPad

**Goal:** Qariah gets an iPad-native layout: absorb upstream Bayaan's iPad set with Expo SDK 58, then fit the Qariah-only screens to the same rules and add the ayah side panel.

**Source:** TECH_DEBT #385 (option 3, a full iPad design). Owner request 2026-11-07. Proposal and mocks: `planning/ux/385-ipad-native/` (artifact https://claude.ai/artifact/KijMfxnwcJ6fKXdDorW7zK). GATE 1: the owner chose path **A** on 2026-11-07 ("A: absorb upstream (Recommended)").

**Base:** `qariah-main` `f1d86d8f`. No overlap with an `Active` or `Closing` sprint (`auto/2026-11-03` merged its PRs on 2026-11-04).

## Stories

### S1 — Absorb `upstream/develop` (Pass D)
Merge `upstream/develop` `64f675a5` (2026-11-06) as a merge commit. It brings Expo SDK 58 (`expo` ^58.0.21, React Native 0.88.1) and Bayaan's iPad set (PRs #425–#466 and the menu set of 2026-10-30; standard `docs/design/ipad-standards.md`).
- 137 files conflict at kickoff (`git merge-tree --write-tree`, 2026-11-07). Two are Qariah seams: `config/branding.js`, `config/branding.d.ts`. No conflict in `services/auth/` or `services/userState/`.
- Rules: keep every Qariah seam (branding, catalog provider, QF sign-in and sync, `homeRowConfig`, the Listen top card, i18n `qariah` namespace and overrides); take upstream for the iPad layout files; check each file with `git show <ref>:<file>` on both sides (S29 rule).
- iOS native: `expo prebuild --platform ios --no-clean`, then verify the OAuth scheme strip, the App Group, the Sentry phase and the icons (S40 rule). Android: prebuild with `--no-clean` and restore the comments (TECH_DEBT #291).
- `npm ci` from the merged lockfile. tsc, the full Jest suite (`BAYAAN_OVERLAY_DB_DIR=bundled`), the branding check and the duplicate-key check green.
- DIVERGENCE_LEDGER: retire D2 (#789), record each re-applied Qariah piece. After the merge: `node scripts/generate-version.js` (S48 tag rule).
- **Acceptance:** the merge commit on the sprint branch; Tier 0 green; no lost Qariah piece (content spot-checks of the seams).

### S2 — Listen tab on iPad
`components/hero/ListenTabTopGrid.tsx` (Qariah seam through `branding.listenTabTopComponent`): from 900 pt the three tiles sit in one row beside the title; one caption line each with an ellipsis: "{{count}} qariahs", "{{count}} surahs", "Random recitation" (new strings, en + ar from the review pack). The Qariah rows (Newly Added Recitations, Browse by Rewaya, Browse by Country, Full Quran, Honored, Paradise) use upstream's `computeShelfLayout()`.
- **Acceptance:** mock `planning/ux/385-ipad-native/mocks/listen-*.png`; phones unchanged (Stage 1 screenshots match).

### S3 — Qariah profile hero
Upstream's iPad hero (#436) keeps the Qariah country chip and bio line. One rewayah stays one tab.
- **Acceptance:** mock `profile-*.png`; RCP-06 passes.

### S4 — Collection in the sidebar
`components/tablet/sidebarNav.ts` lists Personal Notes and Reflections (Qariah's `collection/notes?type=`) in the Collection section, in today's order; no Uploads, no Adhkar (flags off). The Collection hub tiles include them.
- **Acceptance:** mock `collection-*.png`.

### S5 — Settings split
Qariah rows (Sign in with Quran Foundation, Notifications, Background Playback, Your Data, the analytics switch) join upstream's split (#440). In the split the list shows titles only.
- **Acceptance:** mock `settings-*.png`.

### S6 — Mushaf tab carousel
`components/hero/RecentReadingCarousel.tsx` (RFC-011, Qariah-only) sizes from the measured pane, not the window.

### S7 — Qariah cards and prompts
`NotificationSoftPrompt`, `V1RestoreModal`, `ImportConfirmModal` and the onboarding screens render as centred cards of at most 560 pt on tablets (upstream `TabletDialog` / `AdaptiveActionSheet` card). Gate the Upload row in `AddToCollectionSheet` on `userUploads`.

### S8 — Ayah side panel (new)
From 900 pt, a 360 pt trailing panel beside the verse view and the Mushaf with Tafsir, Reflections and Personal Notes for the selected ayah; a centred card below 900 pt. Reuses `TafseerContent`, the community reflections content and the note editor. Upstream's standard asks for it (§8, "not built yet"): build it behind a seam so it can go upstream after (`upstream-first-refactor-check` first). New strings: "Ayah {{key}}", and the labels "Ayah panel", "Close panel", "More options for ayah {{key}}".
- **Acceptance:** mock `reader-*.png`.

### S9 — Regression plan for the iPad layout
`docs/operations/regression-test-plan.md`: update DEV-03 (the 720 pt column is gone) and add iPad cases for the Listen shelves, the profile hero, the sidebar sections, the Settings split, the ayah panel and the player panes, on the iPad Pro 13-inch and iPad (A16) simulators, both orientations, Split View and Arabic.

## Divergences planned
S2, S4, S5, S7 change upstream files or Qariah seams: run `upstream-first-refactor-check` for each before the code. S8 is a new component behind a seam (upstream candidate). Every change gets its DIVERGENCE_LEDGER row in the same commit.

## Upstream PRs planned
None this sprint. Candidates after it: the ayah side panel (an RFC), and the card bidi truncation fix.

## TECH_DEBT
- Used #402–#410 (reserved #400–#409 on the unpushed branch; qariah-main took #400–#401 on 2026-11-07, so the rows were renumbered at the base merge).
- New at kickoff: #402 — a card cuts a Latin name with an Arabic honorific inside the honorific ("Anwar Mansour رحمها الله (~2010s)"), on phones and tablets (critique round 2, finding 4).

## Loop-drafted PRs to adopt
None (an interactive sprint; GATE 1 named none).

## Boot-gate plan
Baseline (debug, both platforms) before S1; Tier 2 release boot gate on both platforms at close (Pixel 3, Galaxy A10s, test iPhone), plus the iPad simulators.

## Test cases
- S1 fires two risk triggers: **Expo / React Native SDK upgrade** (every area of the case catalog; UPG, PLY, BGA, MSH, ROT, PERF and STB first; DEV-01 and DEV-02 if the minimum OS changes) and **upstream absorption** (FLG plus the areas of each hand-resolved file). It also adds a **native module** (`modules/bayaan-keyboard`: STB, PERF).
- S2–S9: LST-08, RCP-06, ROT-04, UPG-07, EDG-20, DEV-03 (agent, iPad simulators), plus the new iPad cases of S9.
- Owner cases: a real-iPad look (feel, Pencil, trackpad) — no physical iPad here.

## Outcome (2026-11-08)

All stories S1–S9 met their acceptance, except S3's pinned hero (TECH_DEBT #403). Tier 1 and Tier 2 pass on both platforms; the ayah-panel test plan has 18 PASS, 0 FAIL, 7 BLOCKED. Retro: `planning/retro-sprint-52.md`.
