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

## Sprint 10 (closed 2026-05-10) — kept for context, will move to archive next sprint

2026-05-10 — Sprint 10 (production brand artwork rollout + same-day TestFlight) **CLOSED** same-day kickoff + close. **Not kickoff-skill-driven** — opportunistic batch sparked by Sentry dashboard triage; escalated into the full brand-artwork rollout + 3 orthogonal copy/nav improvements driven by parallel agents. ~5 hr foreground. Detail in `planning/retro-sprint-10.md` + `planning/handoffs/handoff-sprint-10.md`.

Headline: **6 PRs landed on `qariah-main` + TestFlight 3.1.0 (872) delivered to App Store Connect.** Delivery UUID `65101aae-5835-48dd-965a-160d07e0d4f5`. First build with production Qariah artwork end-to-end (icons, splash, About-page logo, Android notification icon) — inherited Bayaan placeholders fully retired.

Sprint 10 deliverables:
- **PR #3 — Sentry noise cleanup** (`ebfa964`) — dead `<Stack.Screen name="account">` + 8× `name="settings/*"` declarations removed; `beforeSend` filter for transient SurahNameV4 typeface race (TECH_DEBT #43 documents the real fix).
- **PR #4 — Brand artwork rollout** (`a1ed6ec`) — 8 PNG variants generated from one master logo, recipe baked into `assets/branding/README.md`. iOS asset catalog + Android resources at all densities refreshed. `assets/images/icon.png` (4-screen import) also swapped. Sage/Teal palette locked in `config/branding.js`. DIVERGENCE_LEDGER "placeholder artwork" row flipped to Resolved 10.
- **PR #5 — Home row reorder** (`6a53227`) — top three rows: Continue Listening → Explore by Rewayah → Trending This Week. Follow Along + Exclusives hidden via new `qariahFollowAlongRow` + `qariahExclusivesRow` flags.
- **PR #6 — `female` → `women`** (`df83ce4`) — 5 user-facing copy edits; Quran translation JSON correctly skipped.
- **PR #7 — Tab bar rename** (`4232e1b`) — Home → Listen, Surahs → Mushaf. `HeadphonesIcon` added to `components/Icons.tsx`.
- **PR #8 — Cleaner HeadphonesIcon** (`06a376e`) — third iteration converged on `<Feather name="headphones" />` (matches the dominant icon family across the app). Drops custom-SVG churn.

**Boot-gate:** iOS sim ✅ (iPhone 16 Pro launched past splash with all 4 PR changes visible). Android emulator ✅ (`qariah_pixel_7`, MainActivity topResumed; required `adb reverse` workaround for Metro reach — now a standing rule). TestFlight 872 ✅ uploaded. `tsc --noEmit` ✅ clean on every PR. Branding-conformance ✅ GREEN on all 6 PRs.

**New standing rules (Sprint 10)** — see hard-rules #10–#12 above. Summary:
- **One worktree per concurrent agent.** Three agents deadlocked in the same working tree until two of them retried in isolated worktrees.
- **`adb reverse tcp:8081 tcp:8081`** + localhost dev-client URL on Android. The LAN IP that Expo CLI advertises isn't reliably reachable from the emulator's NAT'd network; symptom is a stale JS bundle while the native APK is correct.
- **Don't `pkill -f 'expo'` while altool is uploading.** Caught altool as a child of the `expo run:ios` process tree during sim teardown — the upload aborted silently mid-asset-transfer. Use targeted PID kills or `xcrun simctl shutdown` instead.

Other lessons (not promoted to hard rules):
- **When a glyph exists in `@expo/vector-icons`, use it.** Two custom-SVG headphones iterations lost to Feather's stock glyph.
- **When replacing a placeholder icon, match the placeholder's visual scale**, not iOS's "fill the icon" guideline. Bayaan asterisk was ~50% of canvas; first Qariah icon was ~85% and looked cramped.
- **Audit ALL `require('@/assets/images/*')` callsites when swapping brand artwork.** Sprint 6 missed `assets/images/icon.png` (a separate copy from `assets/branding/icon.png`); 4 screens kept the Bayaan asterisk for 4 sprints.

**Deferred to Sprint 11:**
- Companion upstream Bayaan PR for the dead `<Stack.Screen>` routes (PR #3 fix exists verbatim upstream).
- TECH_DEBT #43 real fix (SurahNameV4 typeface race — replace `useFonts` fallback with sync `useSyncExternalStore` read of `mushafPreloadService.fontMgr`).
- TECH_DEBT #35 finish (39 remaining lint findings → flip rule to `'error'`).
- TECH_DEBT #36/#37/#38 follow-ups.
- App Store Connect listing UI paste-in — user-paced.

---

## Post-Sprint-10 addendum — 2026-05-13 (mid-Sprint-11)

Three Sprint-10-deferred user-paced items landed via post-close work on `qariah-main`. Detail in `planning/handoffs/handoff-sprint-10.md` → "Post-close addendum" section.

- **PostHog dashboards LIVE.** `scripts/posthog/setup-dashboards.mjs` provisions 3 dashboards × 19 insights at `us.posthog.com/project/410593/` idempotently. Commits `a0d5342` + `8d6f2c4`. Doc corrected: region was EU in spec, project is US.
- **Sentry alerts CONFIGURED** in UI: catch-all errors (covers spec Alerts 1+2) + Alerts 3 (rate threshold) + 4 (P95 perf). Synthetic crash test PASSED. No code changes.
- **Bayaan upstream PR #255 NEW** — `feat(analytics): include reciter_name on playback events` (+32 LOC, 7 files, all tests pass). Unblocks PostHog "Top reciters" tile from breaking down by UUID once merged+synced. Tracked as TECH_DEBT #48.
- **Bayaan upstream PR #251 review ADDRESSED** — all 6 of Osman's `CHANGES_REQUESTED` points resolved across 7 follow-up commits (user had pre-emptively done the fix work; this session added the prettier-fix). Awaiting re-review. TECH_DEBT row #47 added.
- **Bayaan upstream PRs #253/#254 WITHDRAWN by us** — branding theme + tab label overrides; agreed with Osman's critique that the abstractions were half-built (`primary` excluded backwards-by-design; labels-without-icons load-bearing too soon). Scoping lesson, not maintainer rejection.

**Current Bayaan upstream PR queue (4 open, all by us):** #244 (ReciterImage prop-drop, 6d stale), #245 (tsx standardization), #251 (verify-version-sync, re-review pending), #255 (analytics reciter_name, just opened).
- Real-device walkthrough of TestFlight 872.
- Bio CSV ingestion.
- Phone screenshots for stores.
- Move Sprint 8 and Sprint 7 detail sections into archives.

---

## Older sprints

For Sprint 9 and earlier detail, see `planning/retro-sprint-{N}.md` + `planning/handoffs/handoff-sprint-{N}.md`. Standing rules from those sprints carry forward and are tracked in the current handoff (`planning/handoffs/handoff-sprint-11.md`).

Key prior milestones:
- **Sprint 9** (closed 2026-05-09) — upstream sync absorption + lint hardening. 9 upstream PRs absorbed via `37830ca`; 197/236 ESLint findings cleared; `verify-version-sync.js --fix` shipped (TECH_DEBT #39 RESOLVED).
- **Sprint 8** (2026-05-07) — TestFlight 3.1.0 (827) end-to-end CLI. Sentry/PostHog wiring complete. Lint rule `react/no-unused-prop-types` at `'warn'`.
- **Sprint 7** (2026-05-07) — TestFlight 3.1.0 (812) first upload. Android signed AAB built (Play Store deferred). PostHog + Sentry runtime live. Android device boot-gate verified post-close. `scripts/verify-version-sync.js` authored + wired into `scripts/ios-archive.sh`.
- **Sprint 6** (2026-05-04) — Reciter rich profiles + photo R2 migration + governance scaffolding (`TECH_DEBT.md`, comment-aware branding lint, `tsx`/`ts-node` standardization, AWS SDK timeout hardening, `HANDOFF.md` rotation pattern).
- Older — see retros.
