# Sprint 6 — Reciter rich profiles + tech-debt sweep

**Worktree:** `~/claude/qariah-v2-sprint-6`
**Branch:** `sprint-6-qariah-rich-profiles` off `qariah-main`
**Capacity:** ~5 work-days + ½ day boot-gate
**Approved plan:** `~/.claude/plans/glittery-wibbling-pascal.md`

## Goal

First post-launch-ramp sprint. Begin v2.x feature surface (reciter rich profiles), pay down high-friction tech debt, and close lingering inherited-bug + workflow-debt rows from Sprints 0–5.

## Pre-Sprint-6 work (already landed on qariah-main)

- **Upstream merge** (`6875df2 chore: merge upstream/develop`). Brought RFC-003 + RFC-004 + RFC-007 into qariah-main. Resolved 3 add/add conflicts in `config/branding.{js,d.ts}` + `config/featureFlags.ts`. Refactored 6 consumer call sites to upstream's flat shape (`appSlug`, `urlScheme`, `supportUrl`, `termsUrl`, `privacyUrl`, `shareBaseUrl`, `emailProductName`). Default-export shape (`module.exports = branding`). Qariah extension fields preserved via `QariahBranding extends Branding`. Typecheck clean modulo the two pre-existing app.config.ts quirks; `expo export --platform ios` GREEN (49 MB hbc).

## Stories

### S6.1 — Reciter rich profile enhancement (~1.5–2 days)

**Goal:** Surface recitations-count in `ReciterHeader`; migrate reciter photos from old Wasabi CDN to R2; produce a CSV template for offline bio authoring.

Bio plumbing + follower count are explicitly **out of scope** (per user direction).

Acceptance:
- `Reciter` type in `data/reciterData.ts` extended with `recitationsCount: number | null`
- `scripts/generate-catalog.mjs` writes `recitationsCount` per entry
- Catalog regenerated + uploaded to R2 via `scripts/upload-catalog.mjs`
- `components/reciter-profile/components/ReciterHeader/index.tsx` renders `{N} recitations` subtitle (pluralized; hidden if null)
- New `scripts/migrate-reciter-images-to-r2.ts` migrates Wasabi `image_url`s to `https://new.qariah-storage.xyz/reciters/{slug}/photo.{ext}`
- Catalog `image_url` values rewritten to R2 paths
- `scripts/verify-catalog-urls.ts` GREEN on rewritten catalog (HEAD-200 + magic-byte sniff)
- `planning/reciter-bios-template.csv` authored with `slug, name, image_url, recitations_count, bio_en` columns

### S6.2 — Tech debt #1: comment-aware branding-conformance lint (~30 min)

**Goal:** Stop tripping the lint on `Bayaan` mentions inside `// /* */` source comments. Caught us in S4 + S5.

Acceptance:
- `.github/workflows/branding-conformance.yml` extended with comment-line filter (`grep -vE '^[^:]+:[0-9]+:\\s*(//|/\\*|\\*|\\*/)'` after the file-path allowlist)
- "Rephrase Bayaan in comments" standing rule deleted from `CLAUDE.md` + `HANDOFF.md` + `DIVERGENCE_LEDGER.md` Sprint 5 row
- Verification: temp `// upstream Bayaan convention` comment in a tracked file does NOT trip the lint locally

### S6.3 — Tech debt #2: author `TECH_DEBT.md` (~1 hour)

**Goal:** Replace 6-sprints-of-debt-living-in-retros with a single tracked register at repo root. Required by the close-out workflow step #8.

Acceptance:
- `TECH_DEBT.md` exists at repo root with 4 sections (high-priority, multi-tenant upstream, inherited bugs, workflow debt)
- Each row has: description, source sprint, cost-of-delay, status, ledger cross-ref where applicable
- `CLAUDE.md` quick-reference links to it
- Divergence-ledger row added (`❌ No — Qariah-only governance doc`)

### S6.4 — Tech debt #3: standardize `tsx` vs `ts-node` (~30 min)

**Goal:** End the `package.json` (uses `ts-node`) vs HANDOFF/docstrings (says `npx tsx`) mismatch. Adopt `tsx`.

Acceptance:
- `tsx` in devDeps; `ts-node` removed (after verifying nothing else needs it)
- `package.json` scripts use `tsx`
- All docstrings + planning docs use `tsx`
- `npm run generate-reciter-images` + `npm run fetch-reciters` execute cleanly via `tsx`

### S6.5 — Tech debt #4: AWS SDK timeout hardening (~30 min)

**Goal:** Add `requestTimeout: 60000, connectionTimeout: 30000` to all 3 R2 client construction sites. Sprint 3 hit `read ETIMEDOUT` once at SDK defaults.

Files:
- `scripts/migrate-v3-to-r2.ts:253` (canonical `r2Client()`)
- `scripts/r2-inspect.mjs:11`
- `scripts/fix-codec-mismatches.mjs:135`

Inline at each — no shared lib extraction this sprint (`.ts`/`.mjs` mix; defer).

### S6.6 — RFC-007 follow-on: upstream goodwill PRs (~½ day)

**Goal:** Draft 3 small generic upstream PRs (independent of PR #237) + pre-stage the post-#237 cleanup branch.

Upstream PRs against `thebayaan/Bayaan`:
- PR A: "Make `prebuild` UTF-8-safe + auto-bootstrap `android/local.properties`" (combines ledger #12 + #13)
- PR B: "Add Android boot-gate auto-detect script" (ledger #14)
- PR C: "Add fork-agnostic iOS archive helper" (ledger #16)

No upstream PR for #15 (`spawnSync` pipe → temp-file fix) — Bayaan doesn't use the migrate script. Instead: doc note in Bayaan's CONTRIBUTING.md as a standing-rule callout.

Local Qariah branch staged: `qariah/post-rfc-007-cleanup` (NOT merged in S6) — when PR #237 merges, that branch becomes the "drop the diff" PR for ledger items #7–#11.

### S6.7 — Inherited bugs #17–#20: close all four (~½ day)

- **#17 — `expo-dev-client` OAuth NPE.** Mark Resolved (Option A obviates it). One-line upstream issue for visibility.
- **#18 — api-v3 leaks `qf_access_token`.** File security disclosure with QF api-v3 team. Document runtime/regen decoupling (app fetches catalog from R2 at runtime; api-v3 only used by regen script). Optionally add a redaction step to `scripts/generate-catalog.mjs`.
- **#19 — `app.config.ts` Expo type quirks.** Check Expo SDK; if not fixed, add `// @ts-expect-error` with tracking link.
- **#20 — Project-wide `spawnSync({input})` audit.** Grep + remediate any findings; document the audit result.

### S6.8 — Workflow debt #23–#24 (~1 hour)

- **#23:** Move current `HANDOFF.md` body → `planning/handoffs/handoff-sprint-5.md`. Replace `HANDOFF.md` with short pointer + bootstrap command block.
- **#24:** Move "Recently closed: Sprint N" sections from `~/.claude/projects/.../memory/project_sprint_state.md` into a new `project_sprint_state_archive.md`. Update `MEMORY.md` index to link both.

### S6.9 — Boot-gate + retro (~½ day)

- `npx expo export --platform ios|android` GREEN both
- `npm run ios` + `npm run android` build + launch + render the new reciter profile header
- `planning/retro-sprint-6.md`
- Branding-conformance lint GREEN (extra-meaningful since we modified the workflow itself in S6.2)
- Divergence ledger: add Sprint 6 rows

## Divergences planned (cross-ref ledger)

New rows expected:
- `Reciter` type extension with `recitationsCount` (Qariah-only ahead of upstream; could PR upstream as a generic field)
- `scripts/migrate-reciter-images-to-r2.ts` (Qariah-only)
- `planning/reciter-bios-template.csv` (Qariah-only governance)
- Lint comment-aware regex (Qariah-only CI workflow change; Bayaan doesn't have this lint)
- `TECH_DEBT.md` (Qariah-only governance)
- `tsx` swap (potentially upstream-able if Bayaan also wants the migration)
- R2 client timeout config (potentially upstream-able as the bug-fix benefits any consumer)
- `planning/handoffs/` directory pattern (Qariah-only)

Status changes for existing rows:
- Rows #7–#11 (multi-tenant branding refactor): "Upstream PR drafted" → "Upstream PR merged (PR #235)" or "Resolved (Bayaan upstreamed; Qariah delta is only the values)" once we drop the post-#237 cleanup branch
- Rows #12 + #13 + #14 + #16: "Local-only" → "Upstream PR drafted (3 PRs, S6.6)"

## Upstream PRs planned

Three against `thebayaan/Bayaan`:
- "Make `prebuild` UTF-8-safe + auto-bootstrap `android/local.properties`"
- "Add Android boot-gate auto-detect script"
- "Add fork-agnostic iOS archive helper"

## Boot-gate verification plan

- `expo export` GREEN both platforms (cheap pre-build smoke)
- `npm run ios` build + launch on iPhone simulator; navigate to a reciter; verify header renders new recitations count + R2-loaded photo
- `npm run android` build + launch on emulator; same navigation
- Branding-conformance lint GREEN locally + on CI
- `tsc --noEmit` clean modulo inherited bug #19 quirks (closed in S6.7)

## Out of scope (explicitly)

External TestFlight invite; Play Store internal track upload; App Store / Play Store graphics; Option C user-state sync; bio rendering in `ReciterHeader`; follower count; multi-tenant branding-string PRs (#7–#11) — gated on PR #237 merge, pre-staged but not pushed; shared `r2-client` lib extraction; Wikipedia bio auto-fetch.
