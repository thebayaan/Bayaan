# Sprint 15 — Upstream RFCs + fork-hygiene + reciter-profile polish

**Kickoff:** 2026-05-15
**Worktree:** `~/claude/qariah-v2-sprint-15` on branch `sprint-15-qariah-rfcs-and-polish`
**Baseline:** qariah-main @ `0fecbe3` (Sprint 14 + EAS CI fixes absorbed; 0 commits ahead of upstream/develop)

## Goal

**Pay down the two highest-leverage fork-conflict-prone divergences (RFCs #54 + #59), formally retire D2 Worker, prune accumulated ledger debt, and ship reciter-profile polish + audio-mirror cleanup.**

## Context

Post-Sprint-14 strategic review (see prior session) confirmed the fork is healthy: 132 commits ahead of upstream / 0 behind, RFC-007 multi-tenant seam shipped, 9+ goodwill upstream PRs merged, weekly upstream-sync cron clean. The two remaining merge-conflict-prone divergences are `RecitersView.tsx` (Listen-tab row order) and the Listen-tab-top hero injection point — both upstreamable via the multi-tenant-config seam pattern.

Sprint 15 lands both RFCs upstream, does a quarterly divergence audit (last run was Sprint ~8), formally decides D2 Worker (retire, not build — Export/Import is the durable answer and zero sync-complaints have surfaced in 5 sprints), bundles three related reciter-profile polish items, and closes the audio-divergence row by mirroring 4 reciters' MP3s to R2.

User override on E: real-device Android boot-gate runs at sprint END, not start, this once.

---

## Stories

### S15.1 — XF-NNN RFC #54: `branding.homeRowOrder` (UPSTREAM-FIRST, lead with this)

**Goal:** Add a multi-tenant config seam for Listen-tab home-row order. Bayaan default reproduces today's behavior exactly. Qariah swaps in its own array.

**Why this lands well with Osman:** Single file (`components/RecitersView.tsx`), focused, doc + code together, default preserves Bayaan behavior verbatim. This is the shape his merged PRs (#239–#248) have all shared.

**Acceptance:**
- Upstream PR opened against `thebayaan/Bayaan`. Title: `feat: branding.homeRowConfig — multi-tenant Listen-tab row order`.
- New `Branding.homeRowConfig?: { id: string; enabled: boolean }[]` interface field in upstream.
- `RecitersView.tsx` maps the array → JSX in declared order; falls back to today's hardcoded order when the field is absent (zero-change behavior for Bayaan).
- Qariah side: `config/branding.js` declares its `homeRowConfig`, retires its inline JSX divergence; DIVERGENCE_LEDGER row for `RecitersView.tsx` updates from "Local" → "Pending upstream merge".
- PR body links to TECH_DEBT #54, references RFC-007 as the precedent, includes screenshots showing identical Bayaan behavior.

**Files (Bayaan side):**
- `config/branding.js`, `config/branding.d.ts` — add `homeRowConfig` field with default.
- `components/RecitersView.tsx` — read array, render in order, preserve fallback.

**Files (Qariah side, after upstream PR opens):**
- `config/branding.js` — declare Qariah's row order.
- `components/RecitersView.tsx` — keep diff minimal; ideally zero diff once upstream-config-driven.

**Effort:** ~1 day (½ day Bayaan PR + ½ day Qariah-side migration).

---

### S15.2 — XF-NNN RFC #59: `branding.listenTabTopComponent` (DOC-FIRST upstream, then code)

**Goal:** Add a config slot for the Listen-tab top region so forks can override the BrowseAllHero with their own component (Qariah's `ListenTabTopGrid`).

**Strategy:** Component-as-config is the pattern Osman scrutinized hardest (see PR #251's six-issue review). De-risk by opening a **doc-only PR first** containing the RFC, the API shape, alternatives considered, and a Bayaan-side default that's a no-op. Get design signed off, *then* PR the code.

**Acceptance:**
- Doc PR opened: `docs/rfc-xf-NNN-listen-tab-top-slot.md`. Includes:
  - Problem statement (forks must fork RecitersView JSX to swap the hero).
  - Three options considered (component slot / declarative tile schema / string enum). Recommendation: **component slot** for flexibility.
  - Fallback option B: `branding.listenTabTopMode?: 'browse-all-hero' | 'custom'` if component-as-config is rejected.
  - Bayaan-side behavior: unchanged (defaults to existing `BrowseAllHero`).
  - Qariah-side: declares `listenTabTopComponent: ListenTabTopGrid`.
- If doc-PR feedback is constructive within sprint window → open code PR; otherwise hold for next sprint.

**Files (doc-PR):**
- `docs/rfc-xf-NNN-listen-tab-top-slot.md` (Bayaan side, NEW).

**Effort:** ~½ day doc-PR; +½ day code-PR if doc-PR clears review in time.

---

### S15.3 — Quarterly divergence audit + ledger prune

**Goal:** First quarterly fork audit since Sprint ~8 (6+ sprints of accumulated churn). Prune resolved rows, surface hidden divergences from Sprints 9–14 not yet captured, identify divergences Bayaan independently upstreamed (free wins — drop the diff).

**Acceptance:**
- Run `divergence-audit` skill end-to-end.
- DIVERGENCE_LEDGER.md row count audited; resolved rows older than Sprint 10 either pruned or marked with archive disposition.
- New hidden divergences from Sprints 9–14 captured (e.g., `assets/data/timings/index.ts`, `data/changelog.json` Qariah ownership, `data/systemPlaylists.ts` curation, etc.).
- Cross-reference TECH_DEBT.md statuses — close any drift.
- `planning/divergence-audit-sprint-15.md` documents the audit run + findings.

**Effort:** ~½ day.

---

### S15.4 — Formally retire the D2 Cloudflare Worker plan

**Goal:** End the 5-sprint deferral. Update planning docs to designate Export/Import as the durable answer for cross-device data portability. Remove D2 from the active roadmap.

**Acceptance:**
- `planning/qariah-v2-backend-plan.md` updated: D2 section moved to "Decisions deferred indefinitely" with rationale (zero sync-complaints in 5 sprints; Export/Import covers backup; v1-restore covers migration; Worker adds ops surface for unclear gain).
- TECH_DEBT rows referencing "D2 fast-follow" updated to "RETIRED Sprint 15 (S15.4)".
- `planning/handoffs/handoff-sprint-N.md` template note: no future sprint should re-propose D2 without new user-reported sync evidence.

**Files:**
- `planning/qariah-v2-backend-plan.md`
- `TECH_DEBT.md` (D2-mentioning rows, if any)

**Effort:** ½ day decision-doc + paperwork.

---

### S15.5 — Reciter-profile polish bundle (TECH_DEBT #38 + #57 + #63)

**Goal:** Three related profile-surface improvements ship together as one cohesive story.

**Sub-stories:**

**S15.5a — `Reciter.bio_en` UI surface (TECH_DEBT #57)**
- 58/67 reciters have `bio_en` populated; render it on the profile screen.
- Pick a surface: header subtitle (1-line truncated) + expandable "About" section beneath the rewayat tabs.
- Hide gracefully when `bio_en` is null/empty.

**S15.5b — Translations Listen-tab row + destination route (TECH_DEBT #38 + #63)**
- Decide UX: per-language Listen-tab row vs single combined "Translations" row vs filter chip on existing browse screens.
- Recommendation: **single combined "Translations" row** on Listen tab (matches the existing Honored / Paradise / Country pattern). Tap → filtered reciter-list view via `country=*&translation=true` or a new `translations` route param.
- `qariahTranslationsRow` flag flipped `true`.

**Files:**
- `components/reciter-profile/components/ReciterHeader/index.tsx` — bio render.
- New `components/reciter-profile/components/ReciterBio.tsx` if the "About" section warrants its own component.
- `components/cards/TranslationCard.tsx` — wire press → filtered browse route.
- `data/translationCollections.ts` — populate `CURATED_TRANSLATIONS`.
- `config/featureFlags.ts` — `qariahTranslationsRow: true`.
- `components/RecitersView.tsx` — Translations row enabled.

**Effort:** ~1.5 days.

---

### S15.6 — Audio mirror to R2 for 4 translation reciters (TECH_DEBT #61)

**Goal:** Stop streaming the 4 newly-added reciters' MP3s from the legacy Wasabi origin (`qariahaudio.s3.us-east-1.wasabisys.com`). Mirror to R2 under the canonical `reciters/{slug}/{narration}/{NNN}.mp3` pattern.

**Reciters:**
- Maryam Elgo Academy (Spanish translation) — 114 surahs
- Ameera Al-Mutawakil (English translation) — 56 surahs
- Hayrunnisa Yengilmes (Hafs, regular) — 25 surahs
- Elizaveta Skulskaia (Russian translation) — 17 surahs

Total: ~212 MP3 files (rough estimate; verify against catalog).

**Acceptance:**
- New script `scripts/migrate-translation-reciters-to-r2.ts` (or extend `scripts/migrate-v3-to-r2.ts` with a per-reciter targeted mode). Reuses Sprint 5's patterns: HEAD-then-skip idempotency, S3Client timeout config (TECH_DEBT #4), magic-byte sniff, transcode-via-temp-file (TECH_DEBT #15).
- Catalog rewritten: `rewayat[].server` URLs point at `new.qariah-storage.xyz/reciters/{slug}/{rewayat-slug}/`.
- `scripts/upload-catalog.mjs` re-runs.
- `DATA_VERSION` bumped in `services/dataService.ts` (Sprint 14 standing rule).
- Verifier `scripts/verify-catalog-urls.ts` green.
- TECH_DEBT #61 → RESOLVED.

**Files:**
- `scripts/migrate-translation-reciters-to-r2.ts` (NEW).
- `assets/data/catalog.json` (rewritten).
- `services/dataService.ts` (DATA_VERSION bump).

**Effort:** ~½ day script + transfer time (network-bound, ~10-20 min for ~212 files).

---

### S15.7 — Real-device Android boot-gate (SPRINT END, per user override)

**Goal:** Land the Android boot-gate that's been deferred 3 sprints. New CLAUDE.md hard rule #5 forbids the "deferred to next-build window" excuse, but the user explicitly authorized end-of-sprint placement *this once*.

**Acceptance:**
- `qariah_pixel_7` emulator booted.
- `npm run android` builds + installs.
- `adb reverse tcp:8081 tcp:8081` (CLAUDE.md hard rule #11).
- App launches past splash. Listen tab renders with new row order (post S15.1 if landed). Country row + Rewayah Arabic glyphs render. Reciter profile shows bio if S15.5a landed.
- Result captured in `planning/retro-sprint-15.md` device-verification section.

**Effort:** ~30 min if the build is clean; +30-60 min if there's any surprise.

---

## Out of scope (explicitly)

- **Build/ship D2 Worker** — S15.4 formally retires it.
- **Re-extracting `@bayaan/audio` / `@bayaan/mushaf` packages** — paused per Sprint 10 audit; confirmed strategically correct in pre-S15 review.
- **TECH_DEBT #53 (QF public-client registration)** — user-tracked; will address before public launch. Not Sprint 15.
- **TECH_DEBT #60 (proper SVG country silhouettes)** — visual polish only; defer.
- **TECH_DEBT #62 (apply-reciter-metadata regex fragility)** — defer; no current row triggers the bug.
- **Marylin Prince concierge outreach** — operational; tracked separately.
- **Real iOS device boot-gate** — covered by S15.7 on Android; iOS verified end-to-end in Sprint 14 round 3 walkthrough.

---

## Divergences planned (cross-ref ledger)

| Story | Ledger row | Upstream-able? |
|---|---|---|
| S15.1 | `components/RecitersView.tsx` Listen-tab row order | ✅ Yes — XF-NNN RFC #54 |
| S15.2 | `components/hero/ListenTabTopGrid.tsx` injection | ✅ Yes — XF-NNN RFC #59 (doc-first) |
| S15.5b | `data/translationCollections.ts` curated list | ⚠️ Partial — pattern upstream-able, content Qariah-only |
| S15.5b | `qariahTranslationsRow` flag | ❌ No — Qariah-only flag |
| S15.6 | `scripts/migrate-translation-reciters-to-r2.ts` | ⚠️ Partial — script pattern is generic; content Qariah-only |

---

## Upstream PRs planned

| # | Target PR title | Sprint side |
|---|---|---|
| 1 | `feat: branding.homeRowConfig — multi-tenant Listen-tab row order` | S15.1 |
| 2 | `docs: RFC XF-NNN — listen-tab-top component slot` (doc-only) | S15.2 |
| 3 | (Conditional on doc-PR clearing) `feat: branding.listenTabTopComponent` | S15.2 |

---

## Sprint 15 capacity + risk

**Estimated:** ~4 work-days + 30 min end-of-sprint gate.

**Risk hotspots:**

- **S15.2 doc-PR cycle time** — depends on Osman's review cadence. If he doesn't engage within the sprint window, code-PR doesn't ship. Mitigation: keep code-PR ready to fire when doc-PR is approved; sprint closes regardless.
- **S15.5b UX call** — single-row vs per-language route is a small product decision. Default to single-row to avoid bikeshedding; can split later.
- **S15.6 transfer surprises** — 4 reciters, 4 narration codecs; possibility of encountering api-v3 audio-format variants. Mitigation: reuse Sprint 5's magic-byte-sniff + temp-file transcode patterns; verifier catches mismatches.
- **S15.7 Android boot-gate** — historically the cliff. Mitigation: kickoff baseline typecheck passed; no inherited Bayaan source changed; build should be clean.

**Pre-conditions:**
- `.env.local` has CF_* keys (R2 upload for S15.6). ✓ (confirmed prior sprint).
- `qariah_pixel_7` emulator AVD created. ✓ (used Sprint 14).
- `~/.appstoreconnect/private_keys/AuthKey_*.p8` present (not needed this sprint — no archive scheduled).

---

## Critical files to modify (summary index)

**Upstream Bayaan side (cross-fork seams):**
- `config/branding.{js,d.ts}` — add `homeRowConfig`, eventually `listenTabTopComponent`.
- `components/RecitersView.tsx` — array-driven row rendering.
- `docs/rfc-xf-NNN-listen-tab-top-slot.md` (NEW).

**Qariah side:**
- `config/branding.js` — declare `homeRowConfig` array.
- `config/featureFlags.ts` — `qariahTranslationsRow: true`.
- `components/reciter-profile/components/ReciterHeader/index.tsx` — bio render.
- `components/cards/TranslationCard.tsx` — press destination wired.
- `data/translationCollections.ts` — populate.
- `data/changelog.json` — Sprint 15 entry (3.1.4 or 3.2.0).
- `assets/data/catalog.json` — server URL rewrites.
- `services/dataService.ts` — `DATA_VERSION` bump.

**Scripts (NEW):**
- `scripts/migrate-translation-reciters-to-r2.ts`.

**Docs / governance:**
- `planning/sprint-15-plan.md` (this file).
- `planning/divergence-audit-sprint-15.md` (NEW).
- `planning/qariah-v2-backend-plan.md` (D2 retired).
- `DIVERGENCE_LEDGER.md` (prune + new rows for S15 additions).
- `TECH_DEBT.md` (#38, #57, #61, #63 → RESOLVED; D2-mentions retired).
- `planning/retro-sprint-15.md` (sprint close).
- `planning/handoffs/handoff-sprint-15.md` (sprint close).
- `CLAUDE.md` — append Sprint 15 "Last updated" section at close.

**Memory:**
- `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/project_sprint_state.md` — Sprint 15 active section.
