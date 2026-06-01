# Sprint 28 — Asset access gating (Tier 1)

**Kicked off:** 2026-05-31 (autonomous kickoff via `/qariah-sprint-kickoff`).
**Branch:** `sprint-28-qariah-asset-access-gating` off `qariah-main` (no active-sprint collision).
**Worktree:** `~/claude/qariah-v2-sprint-28`.

## Goal

No Qariah asset (audio, reciter photo, catalog) is reachable by a durable public URL — all served through a Cloudflare Worker fronting a now-**private** R2 bucket with per-IP rate limiting, rolled out so the installed base never loses access.

## Context (kickoff findings)

- Follows Sprint 27 (community reflections) — prod live iOS `3.1.8 (1121)` / Android `3.1.8 (1251)`.
- **Collision check:** zero Active/Closing sprints → branched off `qariah-main`. All external-state writes (catalog rewrite, bucket flip) are gated on the user at go-live, so no autonomous external-write collision risk.
- **Upstream backlog:** `upstream/develop` is **119 commits ahead** of `qariah-main` (includes our merged RFC-014/015 PRs #285/#286 + Expo SDK 56 roadmap + a `rewayat-db` hotfix branch). **An upstream-sync sprint is overdue** — flagged for a near-future sprint; out of scope here because Sprint 28's footprint is a new Worker repo + an additive `branding` field + a focused `dataService` edit (low conflict).
- Architecture + sequence: [`asset-access-gating-tier1-plan.md`](./asset-access-gating-tier1-plan.md). User runbook: [`./asset-gating-cloudflare-runbook.md`](./asset-gating-cloudflare-runbook.md).

## Stories

### S28.1 — `qariah-media-proxy` Worker (new repo)
Cloudflare Worker: R2-binding stream from `qariah-audio`, `Range`-request passthrough (206 for audio seeking), prefix allowlist (`reciters/|catalog/|timestamps/|stats/`), per-class cache headers. `wrangler.toml` + dashboard-pasteable single-file variant.
**Acceptance:** `media.qariah-storage.xyz/...` returns byte-identical responses to the public bucket; `Range` returns 206; non-allowlisted prefix returns 403. (Deploy by user.)

### S28.2 — App-side `branding.audioStreamProxy` seam + URL rewrite
`config/branding.{js,d.ts}`: `audioStreamProxy?: { host: string; enabled: boolean }` (default-off / undefined). `services/dataService.ts`: rewrite audio (`${server}/${surah}.mp3`) + photo (`image_url`) host to the proxy host when enabled.
**Acceptance:** flag undefined → byte-identical behavior to today (no rewrite); `tsc --noEmit` clean; boot-gate both platforms. DIVERGENCE_LEDGER row.

### S28.3 — Ops-console writer emits proxy host
`qariah-ops-console` `mutateCatalog` (or the slug/URL emit step): when a dormant `EMIT_PROXY_HOST` flag is set, written `rewayat[].server` + `image_url` use `media.qariah-storage.xyz`. Dormant until go-live.
**Acceptance:** flag off → writes unchanged; flag on → new rows carry proxy host. (Deploy by user — manual, TECH_DEBT #97.)

### S28.4 — Live-catalog rewrite script + DATA_VERSION bump
`scripts/rewrite-catalog-to-proxy.mjs`: repoint every `rewayat[].server` + `image_url` to `media.qariah-storage.xyz`; honor the ops-console 4-key R2 chokepoint contract (live `catalog-v1.json` → `catalog/history/v{N}.json` → `catalog-version.json` → audit log); bump `DATA_VERSION` 8→9.
**Acceptance:** dry-run diff shows only host swaps; idempotent; **execution gated on user** after Worker is live + soaked (hard-rule #14 HEAD-check). Reverse script path documented.

### S28.5 — Cloudflare go-live runbook
`asset-gating-cloudflare-runbook.md` — the user's Phase-A provision + Phase-B reversible cutover steps, with rollback per step. ✅ drafted at kickoff.

### S28.6 — Boot-gate + governance close
`qariah-boot-gate-verify` both platforms after S28.2 lands and again at close (hard-rule #5). DIVERGENCE_LEDGER "Sprint 28" section; TECH_DEBT #104–#106; retro + handoff; ACTIVE_SPRINTS close row; TestFlight beta.

## Divergences planned

- `branding.audioStreamProxy` field (new — XF-NNN RFC candidate, TECH_DEBT #105).
- `services/dataService.ts` URL-rewrite branch (small, gated on the seam).
- `qariah-media-proxy` Worker repo (Qariah-only infra; not a Bayaan concept).
- Cross-ref TECH_DEBT #70 (partial-audio-path) — unaffected; the `{server}/{surah}.mp3` shape still resolves through the proxy.

## Upstream PRs planned

- None required for the sprint. `branding.audioStreamProxy` RFC (doc-only) is a *post-soak* candidate (TECH_DEBT #105), not gating.

## Reserved counters

- DIVERGENCE_LEDGER: new "2026-05-31 — Sprint 28" section.
- TECH_DEBT: **#104** (Tier 2 HMAC), **#105** (`audioStreamProxy` RFC), **#106** (Tier 3 attestation).
- DATA_VERSION: **8 → 9** (S28.4, at go-live).

## Boot-gate verification plan

- Baseline: `tsc --noEmit` at kickoff (baseline = `qariah-main` = shipped prod 3.1.8, known-good). Full native both-platform `qariah-boot-gate-verify` runs when S28.2 lands (first app-code change) and again at close — **not skipped, not deferred** (hard-rule #5; the app change is pure-JS config/URL-rewrite, low risk, but the rule stands).

## External-state-write claims (for ACTIVE_SPRINTS manifest)

- R2: `qariah-audio` catalog rewrite (S28.4) — **deferred to user-gated go-live**, not during autonomous sprint work.
- R2 bucket config (public→private) — user action at go-live.
- ops-console: code change (S28.3), user deploys.
- No TestFlight contention; no upstream PR queue contention.
