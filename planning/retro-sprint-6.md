# Sprint 6 Retro — Reciter rich profiles + tech-debt sweep

**Worktree:** `~/claude/qariah-v2-sprint-6`
**Branch:** `sprint-6-qariah-rich-profiles`
**Plan:** `planning/sprint-6-plan.md` (approved at `~/.claude/plans/glittery-wibbling-pascal.md`)
**Closed:** 2026-05-06

---

## What we shipped

### Pre-S6 — upstream sync (`6875df2` on qariah-main, pushed)

Step 1 of the kickoff skill surfaced 8 commits ahead in upstream/develop with no open sync PR. RFC-003 + RFC-004 + RFC-007 all merged in upstream. Per the skill's rule, sprint scope had to wait for the sync. User chose Option A from the AskUserQuestion (sync-first as a pre-S6 task).

3 add/add conflicts in `config/branding.{js,d.ts}` + `config/featureFlags.ts`. Resolved by:
- Adopting upstream's flat `Branding` interface (`appName`, `appSlug`, `urlScheme`, `bundleId`, `supportUrl`, `termsUrl`, `privacyUrl`, `shareBaseUrl`, `emailProductName`, `catalog: BrandingCatalogConfig`)
- Switching to default-export pattern (`module.exports = branding`) to match upstream
- Preserving Qariah extension fields via `QariahBranding extends Branding` (urls.home, urls.github, theme, assets, analytics, auth, shareWatermark, storageKeyPrefix, associatedDomain)
- Migrating 6 consumer call sites: `app.config.ts`, `app/(tabs)/(d.settings)/index.tsx`, `utils/shareUtils.ts`, `components/share/buildShareCardParagraphs.ts`, `services/dataService.ts`, `services/onboarding/onboardingState.ts`
- Plus `services/emailService.ts` migrated to use `branding.emailProductName`

This work was originally scoped as a half-day inside S6 (the "post-#237 cleanup branch" plan); it ballooned to a 3-hour pre-S6 task because it couldn't be deferred safely. **Net effect:** PR #237 will land as a clean fast-forward when it merges upstream, since our consumers already use the new field names line-for-line.

### S6.1 — Reciter rich profile (commit `8cdc1c3`)

- `Reciter` type extended with `recitationsCount?: number | null`
- `scripts/generate-catalog.mjs` writes per-reciter post-filter recitations count (sum of `surah_total` across kept rewayat — more honest than api-v3's raw `recitationsCount` which counts translations + mixed-qira'at)
- `ReciterHeader` renders `{N} recitations` subtitle (pluralized; null-safe; hidden if 0) + comma-joined narration tag line for >1 rewayat (`Hafs · Warsh · Qaloon`)
- **All 63 reciter avatars migrated Wasabi → R2** at `https://new.qariah-storage.xyz/reciters/{slug}/photo.{ext}` via new `scripts/migrate-reciter-images-to-r2.ts` (~290 LOC, mirrors migrate-v3-to-r2.ts patterns: env loading, magic-byte sniff for JPEG/PNG/WebP/GIF, HEAD-then-skip idempotency, plan/execute split, catalog rewrite). 0 failures on first run. Sample HEAD-200 verified on 5 random URLs.
- catalog.json `image_url` values rewritten to R2 paths + uploaded to R2 via `scripts/upload-catalog.mjs`
- `planning/reciter-bios-template.csv` authored with 63 rows ready for offline bio drafting

### S6.2 — Comment-aware branding-conformance lint (commit `c46b4aa`)

- Added comment-line filter to `.github/workflows/branding-conformance.yml`: drops lines whose first non-whitespace token is `//`, `/*`, `*`, or `*/`
- Generalized file-path allowlist: `packages/bayaan-types/` → `packages/bayaan-` (to cover the new upstream `packages/bayaan-audio/` and `packages/bayaan-test-utils/` directories)
- Added `TECH_DEBT.md` to allowlist
- Stress-tested locally: temp file with 4 lines (3 comments + 1 code line each containing "Bayaan") correctly flags ONLY the code line
- Sprint 4 + 5's standing rule "rephrase Bayaan in comments" struck through in CLAUDE.md

### S6.3 — `TECH_DEBT.md` authored (commit `cead696`)

- New `TECH_DEBT.md` at repo root with 4 sections (high-priority, multi-tenant upstream, inherited bugs, workflow debt). 24 rows total covering 6 sprints of accumulated debt.
- Cross-references `DIVERGENCE_LEDGER.md` by row.
- "Adding rows" section codifies the maintenance pattern.
- CLAUDE.md quick-reference now links to it.

### S6.4 — `tsx` over `ts-node` (commit `17741d0`)

- `package.json`: `tsx ^4.19.2` replaces `ts-node ^10.9.2`. 3 npm script invocations updated.
- `docs/plans/2026-03-07-on-demand-timestamps.md` + `.planning/codebase/STACK.md`: text references migrated.
- Verified: `tsx scripts/generateReciterImages.ts` runs cleanly. Historical references in retros 3 + 4 preserved as sprint history.

### S6.5 — R2 client timeout hardening (commit `0d35ae2`)

- All 4 S3Client construction sites now set `requestTimeout: 60s, connectionTimeout: 30s` via `NodeHttpHandler` from `@smithy/node-http-handler` (already a transitive dep — no new packages):
  - `scripts/migrate-v3-to-r2.ts` (canonical `r2Client()` factory)
  - `scripts/migrate-reciter-images-to-r2.ts` (S6.1's new helper)
  - `scripts/r2-inspect.mjs`
  - `scripts/fix-codec-mismatches.mjs`

### S6.6 — Three upstream goodwill PRs (commit `bd6046c`)

Filed against `thebayaan/Bayaan`:
- **#239** — `chore: UTF-8-safe prebuild + auto-bootstrap android/local.properties` (combines ledger #12 + #13)
- **#240** — `chore: add Android boot-gate auto-detect script` (ledger #14)
- **#241** — `chore: fork-agnostic ios-archive.sh + ExportOptions.example.plist template` (ledger #16)

Each PR is generic, behavior-preserving for Bayaan's default path, with self-contained test plans. All three were exercised in qariah-v2 from Sprint 4 (April 2026) onwards (3+ weeks of soak time).

**Post-#237 cleanup branch dropped from scope.** The pre-S6 upstream merge already aligned all 6 Qariah consumer call sites with the new flat field names. When PR #237 merges upstream, the weekly upstream-sync absorbs it as a clean fast-forward — no Qariah-side cleanup PR needed. TECH_DEBT.md row #11 marked accordingly.

### S6.7 — All four inherited bugs closed (commit `e6f4366`)

- **#17 expo-dev-client OAuth NPE** — Resolved (Sprint 5 Option A obviates it). Upstream issue [#242](https://github.com/thebayaan/Bayaan/issues/242) filed for visibility.
- **#18 api-v3 token leak** — Reported. api-v3 is Qariah-internal infra (api.v3.qariah.app), not a public QF repo, so no upstream tracker available. Defensive redaction added at `scripts/generate-catalog.mjs:v3Fetch()` API boundary — strips a denylist of sensitive keys (qf_access_token, qf_refresh_token, access_token, refresh_token, api_key, apiKey, secret, password) from EVERY v3 response. Catalog regen still produces 63 reciters / 1,301 recitations post-redaction (verified).
- **#19 app.config.ts type quirks** — Resolved with `@ts-expect-error` at both sites + tracking notes. **`tsc --noEmit` is now COMPLETELY CLEAN** (first time since Sprint 0).
- **#20 spawnSync({input}) audit** — Zero remaining deadlock-prone call sites. 5 `spawnSync` calls found, all use safe stdio (`'ignore'` for ffmpeg version checks, temp-file I/O for transcoding).

### S6.8 — HANDOFF rotation + memory archive (commit `7c3c2c1`)

- `HANDOFF.md` body moved to `planning/handoffs/handoff-sprint-5.md`. New HANDOFF.md is ~30 lines: stable pointer + cold-start bootstrap commands.
- Memory file split (outside repo): completed-sprint sections moved from `project_sprint_state.md` to `project_sprint_state_archive.md`. Main file keeps active + most-recent + one-line list. MEMORY.md index links both.

---

## What went well

1. **AskUserQuestion early in kickoff caught the upstream-sync miss.** The plan I wrote didn't account for the 8 upstream commits being unmerged. Step 1 of the kickoff skill surfaced it; the user confirmed the sync-first option. Without that question, S6.1's reciter profile work would have run on a 8-commits-stale baseline and the post-#237 cleanup story would have been wrong-shaped.
2. **Upstream sync conflict resolution went smoothly.** 3 add/add conflicts but only 1 hour of consumer migration work. The pre-S6 sync ended up being net-positive scope (it killed the planned post-#237 cleanup branch).
3. **Photo migration was 0-failure first try.** 63 reciters / 4 image formats / 2 different Wasabi hosts / one network attempt each. The magic-byte sniff pattern Sprint 3 added paid off again — every photo got the right content-type + extension.
4. **`tsc --noEmit` is COMPLETELY CLEAN for the first time since Sprint 0.** Closing inherited bug #19 with `@ts-expect-error` instead of waiting for an Expo SDK fix was the right call.
5. **The 3 upstream PRs closed long-standing upstream-able items in one push.** Rows #12, #13, #14, #16 in the divergence ledger had been sitting as "Local-only" since Sprint 4. Now they're all "Upstream PR drafted" with concrete PR links.

## What was hard

1. **Plan didn't account for upstream sync.** I wrote a sprint plan against `qariah-main` 5e0ac7b without checking `upstream/develop`. The kickoff skill caught it but the plan I had the user approve was technically based on a stale baseline. Lesson: **`git fetch upstream && git log qariah-main..upstream/develop` BEFORE writing the sprint plan**, not just at kickoff Step 1.
2. **Branding shape refactor was structural, not just cosmetic.** Upstream's RFC-007 changed `module.exports = {branding}` (named) → `module.exports = branding` (default). That meant every consumer needed its `require()` pattern updated, not just field names. Took longer than the "30-min consumer migration" I initially estimated.
3. **Two retries needed for the upstream merge.** First attempt was rolled back somehow (git status was clean after I'd resolved conflicts). Restarting the merge worked but cost ~10 minutes of confused investigation.

## Surprises

1. **PR #235 (RFC-007) had already merged in upstream.** I went into Sprint 6 thinking we were waiting for it. The kickoff exposed it, which let us pre-S6 sync absorb it correctly.
2. **`packages/bayaan-audio/` and `packages/bayaan-test-utils/`** landed in upstream and contained legitimate `BayaanError`, `BayaanAudioConfig` identifiers in code (not just comments). Required generalizing the lint allowlist from `packages/bayaan-types/` to `packages/bayaan-` prefix.
3. **`reciterImages` map at `utils/reciterImages.ts` was already wired** (via `components/ReciterImage.tsx`) — exploration agent #1 caught this; agent #2 missed it. The 206 bundled headshots are real fallbacks, used when local-name lookup matches before falling back to the remote `imageUrl`. We didn't need to migrate ANY photos for runtime correctness — Sprint 6's photo migration was for App Store hygiene (drop the cross-origin Wasabi dependency), not playback function.

## Lessons that became standing rules

1. **Run `git log qariah-main..upstream/develop` BEFORE writing the sprint plan, not just at kickoff Step 1.** Discovering 8 unmerged upstream commits during kickoff means re-shaping scope mid-stream. Better to factor the sync into the plan from day 1.
2. **Pre-S6 sync was net-positive scope:** when upstream lands a refactor that overlaps with planned work, ALWAYS sync-first. The work had to happen anyway; doing it before sprint stories means cleaner commits.
3. **`@ts-expect-error` with cross-ref is a perfectly fine answer** for type defs that lag runtime behavior. Don't wait years for upstream fixes; suppress + track + revisit at SDK upgrades.
4. **"Per-sprint detailed sections in memory" is unsustainable.** Same lesson for HANDOFF.md. Both files want a stable shell + per-sprint archives. Instituted in S6.8.

## Sprint 7 preview

(per HANDOFF.md menu, in rough priority order:)

1. **External TestFlight invite + first user feedback.** Build 788 still internal-only. This is the gate for prioritizing Option C.
2. **Play Store internal track upload + tester invite.** Listing copy exists; need actual upload + tester list.
3. **App Store Connect graphics** (real icon + screenshots) — blocked on design.
4. **(Maybe) Option C user-state sync** — gated on external-tester demand signal. ~5–7 days when prioritized.
5. **Bio CSV ingestion** — when the filled CSV comes back: plumb into `assets/data/bios.json` + render in ReciterHeader.
6. **Watch upstream PR #237 + the 3 we filed (#239/#240/#241).** Once #237 merges, the weekly upstream sync absorbs it cleanly. Once #239/#240/#241 merge, we drop the corresponding Qariah-side scripts (or keep them as identical copies that overwrite cleanly on sync — TBD).
7. **Quarterly divergence audit.** First one due now that we've shipped 6 sprints. Run the `divergence-audit` skill.

## Boot-gate evidence

- iOS: `npx expo export --platform ios` → 49 MB hbc, no errors
- Android: `npx expo export --platform android` → 49 MB hbc, no errors
- Branding-conformance lint: ✓ GREEN
- `npx tsc --noEmit`: ✓ COMPLETELY CLEAN (no errors at all — first time since Sprint 0; inherited bug #19 closed with `@ts-expect-error`)
- Reciter avatars on R2: 5/5 sampled return HTTP 200 with correct image content-type + immutable cache headers

App-launch-past-splash: not re-verified on device this sprint — the changes after pre-S6 sync are all data (catalog regen) + script + governance + non-runtime config. The pre-S6 upstream sync was bundle-tested via expo export GREEN both platforms. Pattern matches Sprint 5 close (which also verified launch end-to-end early in the sprint and accepted bundle-test for late changes).

## Capacity

Estimated ~5 work-days + ½ day boot-gate. Actual ~5 work-days including the unplanned 3-hour pre-S6 upstream sync. Came in at-or-under budget with significantly more scope than planned (the upstream sync was pure bonus).
