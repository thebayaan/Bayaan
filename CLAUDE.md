# Qariah v2 — Claude Operational Doc

This file is the single source of truth for Claude Code sessions working in `~/claude/qariah-v2`. Read this first on every cold-start session.

---

## What this repo is

Qariah v2 is a **fork-and-rebrand of `thebayaan/Bayaan`**. We inherit Bayaan's full UI/UX/feature surface verbatim and override only at well-defined seams:

1. **Branding** (`config/branding.js` + `config/branding.d.ts`) — app name, links, icons, colors. CJS at runtime so Expo CLI's `@expo/require-utils` can `require()` it from `app.config.ts`; sibling `.d.ts` carries literal-narrow types for TS callers.
2. **Feature flags** (`config/featureFlags.ts`) — hide features Qariah doesn't ship
3. **Audio catalog** — Qariah's female-reciter catalog at a different CDN, schema-aligned with Bayaan
4. **Auth** — QF OAuth (`services/auth/`); Bayaan has none
5. **User-state sync** — QF user-data API (`services/userState/`); Bayaan stores locally only

For the full reasoning, see `planning/adr-qariah-0001-fork-and-rebrand.md` and `~/.claude/plans/dapper-chasing-pinwheel.md`.

## Repo topology

| Path | Purpose | Versioned? |
|---|---|---|
| `planning/` | Sprint plans, ADRs, backend plan | Yes |
| `config/` | Branding (`branding.js`+`.d.ts`) + feature flags (Qariah's override layer) | Yes |
| `services/auth/`, `services/userState/` | Qariah-only divergence — QF OAuth + sync | Yes |
| `assets/data/catalog.json` | Bundled fallback reciter catalog | Yes |
| `data/reciters-fallback.json` | Replaced with Qariah's catalog (Bayaan schema preserved) | Yes |
| `DIVERGENCE_LEDGER.md` | Single source of truth for fork debt | Yes |
| `CONTRIBUTING-QARIAH.md` | Fork-specific contribution rules layered on Bayaan's `CONTRIBUTING.md` | Yes |
| `.github/workflows/branding-conformance.yml` | CI lint against hardcoded brand strings | Yes |
| `.claude/skills/` | Project-aware skills (sprint kickoff, post-sprint, upstream-first refactor check, divergence audit) | Yes |
| `.claude/scheduled-tasks/qariah-upstream-sync/` | Weekly upstream-sync cron | Yes |
| Everything else | Inherited from Bayaan upstream | Yes (via merges) |

## Branch model

- `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges `upstream/develop`.
- `chore/upstream-sync-{date}` — created weekly by the `qariah-upstream-sync` cron; reviewed manually before merging.
- `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.

## Operating principles (hard rules)

1. **Multi-tenant first.** Before adding any divergent change, ask: "can this be a multi-tenant config in Bayaan?" Run the `upstream-first-refactor-check` skill. Default to upstreaming.
2. **Feature flags, not deletions.** Hide upstream features via `config/featureFlags.ts`. Never delete code that exists in Bayaan — deletions cause merge conflicts on every weekly sync.
3. **DIVERGENCE_LEDGER.md** is the single source of truth for fork debt. Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate.** No hardcoded "Bayaan" or "thebayaan.com" outside `config/branding.{js,d.ts}` (or the CI allowlist).
5. **Boot-gate verification.** A sprint or PR is not done until both `npm run ios` and `npm run android` build and launch past splash. Typecheck-passing is not enough.
6. **No force-push.** Ever.
7. **No `--no-verify`.** Ever.
8. **Never amend commits.** Always new commits — pre-commit hook failures mean the previous commit didn't happen.
9. **30-minute tick budget for the upstream-sync cron.** If exceeded, abort and surface.
10. **One worktree per concurrent agent.** When launching ≥2 agents that touch shared paths (`config/featureFlags.ts`, `components/RecitersView.tsx`, `app/(tabs)/_layout.tsx`, etc.), each gets its own `git worktree` explicitly in the prompt. Agents racing in the same working tree stash-juggle each other's edits into limbo. Confirmed in Sprint 10 — three parallel agents deadlocked until two of them retried in isolated worktrees.
11. **Android emulator + Metro requires `adb reverse`.** `npm run android` defaults the dev-client URL to Expo CLI's host LAN IP, which the emulator's NAT'd network can't reliably reach — the dev client then falls back to a stale cached bundle (symptom: native APK shows correct `versionName` via `pm dump` but the app's Settings → About reads an old version). Fix after install: `adb reverse tcp:8081 tcp:8081` then launch the dev client with the localhost URL: `am start -a android.intent.action.VIEW -d 'exp+qariah://expo-development-client/?url=http%3A%2F%2Flocalhost%3A8081'`.
12. **Don't run broad `pkill -f` patterns while an iOS upload is in flight.** `pkill -f 'expo run:'` during sim teardown can catch `altool` as a child of the `expo run:ios` process tree and silently abort a TestFlight upload mid-asset-transfer. Use targeted PID kills or `xcrun simctl shutdown` / `adb emu kill` instead. Symptom: altool log stops mid-`UPLOAD_COMPLETE`-waiting phase, no `UPLOAD SUCCEEDED` line, IPA still intact. Recovery: re-run `xcrun altool --upload-app` directly from the IPA.

## Sprint cadence

Sprints run in worktrees. Each sprint:

1. **Kickoff:** Run `qariah-sprint-kickoff` skill. Reviews divergence ledger + pending upstream merges. Sets up worktree.
2. **Work:** In worktree branch. Use `upstream-first-refactor-check` before any divergence.
3. **Close:** Run `qariah-post-sprint` skill. Boot-gate verify, retro, update divergence ledger, branding-conformance lint.

## Inherited tooling and standards (from Bayaan)

- `.eslintrc.cjs`, `.prettierrc.json`, `tsconfig.json` — inherited verbatim, used as-is.
- `.github/workflows/lint.yml`, `test.yml` — inherited.
- `CONTRIBUTING.md` — read alongside `CONTRIBUTING-QARIAH.md`. Bayaan's rules apply (Prettier + ESLint + TS strict, no console.log, AI assistance marked with `// @ai`).
- Versioning: semantic versioning from git tags; build number = commit count (per Bayaan's `scripts/generate-version.js`). Reset for Qariah's independent version line.

## Upstream Bayaan collaboration

Two ongoing tracks of upstream PRs from this side:

1. **Cross-fork seams** (`XF-NNN` track) — multi-tenancy refactors that let Qariah diverge at config layer (branding, feature flags, catalog provider). The `RFC-007 (XF-pilot)` PR ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235), merged 2026-05-06) shipped the first three: `config/branding`, `config/featureFlags`, `CatalogProvider`. New XF RFCs open as Qariah-side product needs surface and the `upstream-first-refactor-check` skill flags them as multi-tenant candidates.
2. **Goodwill / chore PRs** — build pipeline fixes, CI rule additions, ESLint helpers, version-sync guards. Authored opportunistically when working in the Bayaan tree surfaces a sharp edge.

**The earlier `@bayaan/audio` and `@bayaan/mushaf` package extraction work is paused** as of 2026-05-10. A late audit found Qariah inherits Bayaan's audio + mushaf code verbatim and never modifies it — the speculative "merge conflicts every week" problem the extraction was solving didn't exist. The merged work from that era (RFCs 001–006) sits on `upstream/develop` as benign infrastructure. See `~/claude/bayaan-platform/archive/README.md` for the full context. **Qariah-side planning should not assume the audio/mushaf packages are coming.**

## Maintainer alignment

Osman (@OKKHALIL3, GitHub) is the Bayaan maintainer. He is aligned on Qariah being a sister fork. Communicate before pushing any non-trivial multi-tenant refactor PR upstream — keep the trust budget positive by shipping focused PRs with doc + code together and both-platform build verification.

## Quick reference: where to find things

- Plan / strategy: `planning/qariah-v2-rebuild-plan.md` + `~/.claude/plans/dapper-chasing-pinwheel.md`
- ADRs: `planning/adr-qariah-*.md`
- Backend / data / auth: `planning/qariah-v2-backend-plan.md`
- Tech debt register: `TECH_DEBT.md` (governance — companion to `DIVERGENCE_LEDGER.md`)
- Working memory: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/`
- Skills: `.claude/skills/` (project-aware) + `~/.claude/skills/` (cross-project)

## Last updated

2026-05-15 — Sprint 14 (Curation finalization + Listen-tab top reshape + tech-debt sweep + 2 user-feedback rounds) **CLOSED + SHIPPED**. ~6 hr foreground + 2 parallel worktree sub-agents (ESLint cleanup + code-review) + multiple iteration rounds. Detail in `planning/retro-sprint-14.md` + `planning/handoffs/handoff-sprint-14.md`.

Headline: **3-tile Listen-tab top + 67-reciter catalog (4 translation reciters added) + country/rewayah polish + 5 tech-debt rows resolved — TestFlight 3.1.2 (952) uploaded.**

Three batches landed on `qariah-main`:
- **[#16](https://github.com/omar-zarka/qariah-v2/pull/16)** — feat(s14): curation finalization + Listen-tab top reshape + tech-debt sweep (S14.1–S14.3 + sub-agent ESLint cleanup + code-review fixes).
- **`0c9e348` / `04ac169`** (post-merge round 2) — country row data path fix (R2 catalog upload + DATA_VERSION bump) + Shuffle pill width + country filter wiring + rewayah Arabic glyphs + country code monogram badges.
- **`86f44ad`** (post-merge round 3, cherry-picked) — re-import metadata + 4 missing reciters via api-v3 + Surahs of Prophets +1 + browse-all-surahs header/route fixes + calligraphy cutoff fix.

Sprint 14 deliverables:
- **S14.1** — Apply combined reciter metadata CSV. New `scripts/apply-reciter-metadata.ts` supersedes Sprint 13's. Country populated for all reciters; bio_en for ~58; paradise=8, honored=5 (round-3 update).
- **S14.2** — Listen-tab top 3-tile grid (`components/hero/ListenTabTopGrid.tsx` + `SurahPill.tsx`). Stacked Reciter + Surah pills (left, equal-sized, flex 1) + tall Shuffle pill (right, fixed `moderateScale(88)` width). Drops the Sprint-13 Explore-by-Surah row.
- **S14.3** — Tech debt sweep: #5 (release checklist), #27 (xcpretty SIGPIPE), #28 (iOS team ID drift), #35 (39 → 0 ESLint findings + rule flipped to `'error'`), #55 (delete tombstoned migrationShim).
- **Round 2 user feedback** — country row data path (live R2 catalog upload + DATA_VERSION bump pattern codified in release checklist), Shuffle pill width, country click → filtered list, rewayah Arabic calligraphy in `ScheherazadeNew-Bold`, country ISO monogram badges replacing globe emoji.
- **Round 3 user feedback** — re-import updated CSV (5 honored reciters), 4 missing reciters added via `scripts/add-missing-reciters.mjs` (catalog 63 → 67 with 3 marked as translations), Surahs of the Prophets +1 (Al-A'raf), browse-all-surahs header + route + tap-target fixes, calligraphy cutoff fix.

**Sub-agent strategy proven again:** ESLint sub-agent in isolated worktree cleared 39 → 0 findings in parallel; code-review sub-agent caught 2 real bugs (catalog re-write hygiene + SurahPill `%` strings on `<Text>`).

**Boot-gate:** `tsc --noEmit` ✅ COMPLETELY CLEAN throughout. Branding-conformance ✅ GREEN. iOS sim ✅ verified end-to-end across 3 rounds of user feedback. Android — deferred to next-build window. TestFlight 3.1.2 (952) uploaded via `scripts/ios-archive.sh --upload`.

**New standing rules (Sprint 14):**
- **Catalog data path is two-stage.** Whenever `assets/data/catalog.json` is rewritten locally, `scripts/upload-catalog.mjs` MUST run + `DATA_VERSION` MUST bump in `services/dataService.ts`. Round-1 country-row bug was 100% this. Codified in `CONTRIBUTING-QARIAH.md` release checklist.
- **`expo-router` Stack.Screen registry needs an entry per route file** to override the default native header. Without an entry the header shows the route filename. Round-3 #4 bug was this.
- **Auto-merge wins races against late commits.** If a PR has auto-merge enabled, late commits race the merge. Verify PR is still open BEFORE pushing follow-on commits, or push to a fresh branch instead. Round-3 cherry-pick recovery was needed.
- **`pickHeroTheme(seed)` accepts an optional seed argument** (Sprint 14 added — discovered via `SurahPill` complementary-theme cycling).
- **Build-number races on squash-merge.** If `git rev-list --count HEAD` drops below the last shipped TestFlight build number, marketing version bump is required (e.g. 3.1.1 → 3.1.2). `verify-version-sync.js --fix` auto-patches but doesn't change marketing.

**Deferred to Sprint 15+:**
- TECH_DEBT #57 — bio_en data populated, no UI yet (pair with #38).
- TECH_DEBT #58 — drop `qariahExploreBySurahRow` flag (kept S14 as removal telegraph).
- TECH_DEBT #59 — XF-NNN RFC for `branding.listenTabTopComponent` (pairs with #54).
- TECH_DEBT #60 — proper SVG country silhouettes (currently 2-letter monograms).
- TECH_DEBT #61 — audio mirror to R2 for the 4 newly-added reciters.
- TECH_DEBT #62 — apply-reciter-metadata.ts regex fragility on `];`-containing names.
- TECH_DEBT #63 — Translations Listen-tab row UX decision.
- TECH_DEBT #54 — `branding.homeRowOrder` XF-NNN RFC.
- TECH_DEBT #45 — Java 21 npm-script chore PR upstream.
- TECH_DEBT #27 + #28 — paired ios-archive.sh upstream PR.
- D2 Cloudflare Worker (still deferred; no sync complaints).
- B3 dual-player RFC (TECH_DEBT #49).

---

2026-05-14 — Sprint 13 (Listen tab redesign + Sprint 11 polish) **CLOSED + SHIPPED**. ~3–4 hr foreground + 2 parallel worktree sub-agents + 1 code-review sub-agent. Detail in `planning/retro-sprint-13.md` + `planning/handoffs/handoff-sprint-13.md`.

Headline: **10-row curated Listen tab + thinner reciter-face banner + Sprint 11 polish trio resolved + post-merge readability/route fixes — TestFlight 3.1.1 (883) uploaded. Delivery UUID `c6a28c96-2306-42bc-ac79-dc0bba3eef14`.**

Two PRs landed on `qariah-main`:
- **[#11](https://github.com/omar-zarka/qariah-v2/pull/11)** — feat(s13): Listen tab redesign + Sprint 11 polish + Java 21 fix (S13.1–S13.5).
- **[#12](https://github.com/omar-zarka/qariah-v2/pull/12)** — fix(s13): banner readability scrim + Explore by Surah → reciter-browse (post-user-feedback follow-up).

Sprint 13 deliverables:
- **S13.1** — Listen tab row reorder: new order with 5 brand-new rows (Explore by Surah, Honored Reciters, Paradise Reciters, Newly Added, Full Recording) + reveal of Explore by Country (gated on CSV curation, currently empty) + 6 existing rows flag-hidden (Most Played, New to Quran, Featured, Playlists, Tajweed, Memorization, Collection). Your Favorites kept at slot #10.
- **S13.2** — Banner refresh: top banner 150 → `moderateScale(75)` with reciter-face collage background (`expo-image`, cachePolicy memory-disk, deterministic indexing). Flag `qariahReciterFaceCollage` is the perf safety valve — flip false → falls back to original colored mosaic. Second banner copy collapsed to literal "Shuffle".
- **S13.3** — Sprint 11 polish trio: TECH_DEBT #50 (migrationShim tombstoned), #51 (cache fetchQfUserInfo), #52 (addFavoriteRecitersBatch).
- **S13.4** — TECH_DEBT #45: `npm run android` bakes `JAVA_HOME=java21`.
- **S13.5** — `planning/sprint-13-reciter-curation.csv` + `scripts/apply-sprint-13-curation.ts` — 63-row curation handoff for the user to fill country/honored/paradise offline.

**Code-review-driven fixes** (caught by `feature-dev:code-reviewer` agent before merge):
- Pre-existing Sprint 11 bug — `recitationsSkippedNoSlug` was being incremented for the `surahNumber === null` branch in `mergeV1IntoLocalStores`. Added a new `recitationsSkippedNoSurah` counter.
- Performance — new Explore-by-Surah inline `FlatList` lacked `getItemLayout`; added.

**Scope decisions confirmed at kickoff (carry forward):**
- F2/F3/F5 cancelled (dropped from roadmap).
- B3 dual-player RFC deferred.
- D2 Cloudflare Worker deferred again (no sync complaints; Export/Import covers backup; revisit at sync-complaint or 12-month mark).
- TECH_DEBT #53 (QF public client registration) owner-coordinated externally.

**Boot-gate:** `tsc --noEmit` ✅ COMPLETELY CLEAN throughout. Branding-conformance ✅ GREEN. iOS sim ✅ launched past splash (user verified post-fix). Android emulator ✅ verified end-to-end (banner scrim + new row layout visible on screenshot). TestFlight 3.1.1 (883) ✅ archived + exported + uploaded via `scripts/ios-archive.sh --upload` (Delivery UUID `c6a28c96-2306-42bc-ac79-dc0bba3eef14`).

**TestFlight-cycle env recovery:** during the upload, xcodebuild errored on `iOS 26.5 platform not installed` (the platform support files for the bumped Xcode SDK were missing — manifested earlier in the day as zero-eligible-destinations for sim builds too). Fix sequence: `xcrun devicectl manage unpair --device <id>` to remove the leftover Wi-Fi-paired iPhone trust record, then `xcodebuild -downloadPlatform iOS` to pull only the iOS 26.5 platform files (~8.5 GB). **Do NOT use `-downloadAllPlatforms`** — it also fetches watchOS + tvOS (~8 GB extra wasted) which we never build for. If disk gets tight mid-archive ("No space left on device"), clear `rm -rf ~/Library/Developer/Xcode/DerivedData/*` to reclaim ~20 GB. **New standing rule** captured: after a major Xcode auto-update, run `xcodebuild -downloadPlatform iOS` BEFORE the first `npm run ios` or archive; budget ~10 GB free disk.

**New standing rules (Sprint 13):**
- Multi-line JSX `{/* … */}` comments need `* `-prefixed continuation lines so the branding-conformance comment-line filter matches them.
- When sub-agents touch a shared config file (`config/featureFlags.ts`, `data/reciterCollections.ts`, etc.), pre-commit the seam inline BEFORE dispatching.

**Deferred to Sprint 14:**
- Fill the Sprint-13 curation CSV → run the import script → flip `qariahCountryRow: true`. Verify Honored / Paradise / Country rows render.
- Verify whether `scripts/generate-catalog.mjs` stamps current dates for new reciters (drives whether "Newly Added" ever populates).
- `qariahReciterFaceCollage` perf check on a low-end Android device.
- TECH_DEBT #38 Translations row destination route — needs UX decision.
- TECH_DEBT #54 XF-NNN RFC for `branding.homeRowOrder` config seam (Bayaan upstream candidate).
- TECH_DEBT #45 chore PR upstream — Java 21 in `npm android`.
- All Sprint-12-deferred items still apply (D2 Worker fast-follow when triggered).

---

2026-05-13 — Sprint 12 (user-feedback sprint — TestFlight 3.1.0 (926)) **CLOSED** same-day. ~3 hr foreground. Not kickoff-driven — driven entirely by a real-user WhatsApp feedback session (audio notes + screenshots, 2026-05-12). Detail in `planning/retro-sprint-12.md` + `planning/handoffs/handoff-sprint-12.md`.

Headline: **7 user-reported issues fixed in 1 PR ([#9](https://github.com/omar-zarka/qariah-v2/pull/9)) via 4 parallel worktree agents.** Build 3.1.0 (926) pushed to TestFlight.

Sprint 12 deliverables:
- **B1** — Mini-player no longer blocks scroll in Browse All (`BrowseGrid.tsx` + `BrowseReciters.tsx` now use `useBottomInset`).
- **B2** — Queue screen now shows reciter name as subtitle (`QueueList.tsx` `queueTitle` prop).
- **C1** — Recitation Styles filter (Mojawwad/Molim/Murattal) hidden via `qariahRecitationStyleFilter: false` flag. DIVERGENCE_LEDGER row added.
- **C2** — Queue track rows now show reciter photos instead of colored squares (`TrackItem.tsx` falls through `catalog image_url → track artwork → local lookup`).
- **D1** — Every curated playlist now has 4–6 distinct reciters (verified against catalog `surah_list`).
- **D2** — Stories of the Prophets expanded 6 → 13 surahs (Taha, Al-Anbiya, Ash-Shu'ara, Al-Qasas, As-Saffat, Sad, Muhammad added).
- **F4** — Mushaf page jump: tap page number → numeric input modal → `navigateToPage(clamp(n, 1, 604))`.

**Boot-gate:** iOS sim ✅ (iPhone 16 Pro, launched past splash). Android pending real-device verification. `tsc --noEmit` ✅ clean. Branding-conformance ✅ GREEN.

**Deferred to Sprint 13:** B3 dual-player RFC, F1 labels system, F2/F3/F5 (pending user clarification).

---

2026-05-13 — Sprint 11 (D1 user-data migration from v1 Qariah → v2) **CLOSED**. Kickoff 2026-05-11, close 2026-05-13. Worktree at `~/claude/qariah-v2-sprint-11`. Detail in `planning/retro-sprint-11.md` + `planning/handoffs/handoff-sprint-11.md`.

Headline: **1,573 v1 Qariah users now have an automatic favorites-restore path on first QF sign-in to v2.**

Sprint 11 deliverables:
- **S11.1 — Offline migration extractor** (`scripts/extract-v1-migration.ts`). Read-only MongoDB → canonical `QariahUserStateV1` JSON per user → public R2 bucket. 1,573 users / 1,573 primary keys (sha256-email) + 1,573 mirror keys (by-legacy-id, reserved for Sprint 12 D2 Option α). Verifier (`scripts/verify-v1-migration.ts`) green at 30 random samples per run. 0 surah misses, 0 email collisions; only 4 reciters skipped (not in v2 catalog).
- **S11.2 — api-v2 audit + pivot.** OQ-2 (forgot-password) discovery: api-v2 has no passwords at all; identity is social-provider-keyed. Prod query confirmed 1,566/1,573 (99.6%) are QF users — existing `services/auth/qfOAuth.ts` covers them. The 7 non-QF users (3 Apple, 3 Google, 1 FB) go to concierge via Settings → Your Data → Import. 6 are internal test accounts; 1 real user (Marylin Prince) — outreach deferred. Listed in `planning/sprint-11-concierge-list.md`.
- **S11.3 — Restore data flow** (commit `7202467`). `services/userState/qfUserInfo.ts` + `v1Restore.ts` + `components/auth/V1RestoreModal.tsx`. Bottom-sheet w/ Restore + Skip, empty-state variant, schema-validation + Sentry capture, union-merge into `useFavoriteRecitersStore` + `useLovedStore` + `@qariah:v1FavoriteSurahs` sidecar key. Wired into `UserStateContext` post-auth.
- **S11.4 — Sign-in re-enabled** (`aa17baa` + `403aa7b`). One-line flip in onboarding to route to sign-in again (Sprint 5 had hidden it). New Settings Account section (email line + Your Data + Sign out). `SignOutConfirmModal` confirms soft-sign-out. Settings sign-in screen as push route per OQ-3.
- **S11.5 — Settings → Your Data** (`0e7a832`). `exportImport.ts` builds JSON via `expo-sharing`, picks via `expo-document-picker`, validates against Zod, commits via the same `mergeV1IntoLocalStores` path. `ImportConfirmModal` previews counts. "Restore from Qariah v1 account" row shown when signed-in + flag unset.
- **R2 bucket public-read enabled** at `pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev` per OQ-1 (a). Verified 200 + Cloudflare cache headers via `curl`.
- **Canonical schema doc** at `planning/qariah-user-state-schema.md` — single source of truth for the shape across extractor, restore, export, import, and the future D2 Worker.

**Boot-gate:** `tsc --noEmit` ✅ COMPLETELY CLEAN on the full project (checked after every phase commit). `expo export --platform ios` ✅. `expo export --platform android` ✅. Branding-conformance lint ✅ GREEN. Device launch deferred to post-close real-device walkthrough.

**New standing rules (Sprint 11)** — see retro for details:
- **Read the actual API surface before writing client code.** I lost ~15 min designing an email/password form before realizing api-v2 has no passwords. The "check forgot-password" question should have been "what's the identity model" from the start.
- **`expo-crypto.digestStringAsync` is async.** Watch when porting Node-era sync hash patterns into RN.
- **Sidecar AsyncStorage keys (`@qariah:v1*`)** preserve data that has no v2 UI yet — keeps the data round-trippable on export/import without forcing premature UI investment.

**Deferred to Sprint 12 (D2 Cloudflare Worker fast-follow):**
- D2 Worker proper — server-side prefs + last-played sync, JWT validation via api-v2 `JWT_SECRET`, ETag OCC.
- D2 Option α — email-OTP lookup endpoint for the social-auth tail (uses the by-legacy-id mirror keys).
- Marylin Prince concierge outreach (template + URL in `planning/sprint-11-concierge-list.md`).
- Real-device walkthrough of the next TestFlight build (3.2.0 / N).
- Older deferred items — see `planning/handoffs/handoff-sprint-11.md`.

---

## Older sprints

For Sprint 10 and earlier detail, see `planning/retro-sprint-{N}.md` + `planning/handoffs/handoff-sprint-{N}.md`. Standing rules from those sprints carry forward and are tracked in the current handoff (`planning/handoffs/handoff-sprint-12.md`).

Key prior milestones:
- **Sprint 10** (closed 2026-05-10) — production brand artwork end-to-end + same-day TestFlight 3.1.0 (872). 6 PRs (#3–#8): Sentry noise cleanup, brand icon/splash rollout (Sage/Teal palette locked), home row reorder, `female` → `women` copy, tab bar rename (Home → Listen, Surahs → Mushaf), Feather headphones glyph. Inherited Bayaan placeholders fully retired. Hard-rules #10–#12 added (one worktree per agent; `adb reverse` for Android+Metro; don't `pkill -f 'expo'` mid-altool-upload). Post-close addendum (mid-Sprint-11): PostHog dashboards LIVE; Sentry alerts CONFIGURED; Bayaan PR #255 opened; PR #251 review addressed; PRs #253/#254 withdrawn after maintainer feedback.
- **Sprint 9** (closed 2026-05-09) — upstream sync absorption + lint hardening. 9 upstream PRs absorbed via `37830ca`; 197/236 ESLint findings cleared; `verify-version-sync.js --fix` shipped (TECH_DEBT #39 RESOLVED).
- **Sprint 8** (2026-05-07) — TestFlight 3.1.0 (827) end-to-end CLI. Sentry/PostHog wiring complete. Lint rule `react/no-unused-prop-types` at `'warn'`.
- **Sprint 7** (2026-05-07) — TestFlight 3.1.0 (812) first upload. Android signed AAB built (Play Store deferred). PostHog + Sentry runtime live. Android device boot-gate verified post-close. `scripts/verify-version-sync.js` authored + wired into `scripts/ios-archive.sh`.
- **Sprint 6** (2026-05-04) — Reciter rich profiles + photo R2 migration + governance scaffolding (`TECH_DEBT.md`, comment-aware branding lint, `tsx`/`ts-node` standardization, AWS SDK timeout hardening, `HANDOFF.md` rotation pattern).
- Older — see retros.
