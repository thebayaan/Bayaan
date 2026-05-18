# Active Sprints — Live Manifest

Single source of truth for which Qariah-v2 sprint worktrees are currently in flight. **Every kickoff reads this file before scoping** to detect collisions; every close updates it.

This file exists because parallel sprints have historically collided on two distinct axes that need different handling:

- **Git-file footprint overlap** is recoverable — branch off the overlapping sprint's HEAD (the Sprint-18-off-Sprint-17 pattern). Conflicts surface inside a worktree, not at merge time.
- **External-state-write overlap** (R2 catalog mutations, ops-console writes, upstream PR queue, TestFlight bundle) is NOT git-mergeable — it's last-writer-wins on live state. The Sprint-19-main / Sprint-19-off-sprint R2-v11→v12 incident is the case study: live R2 was inconsistent for ~30 min because both branches wrote the catalog without first verifying main HEAD.

Branching strategy choices, in order of preference, are picked automatically by the kickoff skill based on the overlap type:

1. No overlap → branch off `qariah-main`.
2. Git-file footprint overlap only → branch off the overlapping sprint's HEAD; cherry-pick or rebase at close.
3. External-state-write overlap → pause kickoff and surface to the user; either sequence (wait for the other sprint to close + verify HEAD) or carve scope.

---

## Schema

Every active sprint declares the following at kickoff:

- **Status:** `Active` | `Closing` (PR open, awaiting merge) | `Closed` (merged + manifest still showing for cross-reference window)
- **Branch:** sprint branch name on `origin`.
- **Worktree:** absolute path on local disk.
- **Kickoff date.**
- **Story IDs.**
- **File footprint (claimed at kickoff):** paths the sprint expects to heavily touch. Best-effort, not exhaustive — the value is in catching the obvious overlaps (`config/featureFlags.ts`, `assets/data/catalog.json`, `services/dataService.ts`, hot component files, etc.).
- **External-state-write claims:** R2 prefixes, ops-console operations, upstream PR targets, TestFlight bundle variants. **This is the load-bearing field for collision avoidance** — git can resolve file conflicts, it cannot un-write R2.
- **Reserved counter ranges:** `DIVERGENCE_LEDGER` row #s, `TECH_DEBT` row #s, `DATA_VERSION` bumps the sprint plans to use. Reserving up-front avoids numbering races.
- **TestFlight beta:** build number + Delivery UUID once uploaded, or `pending` / `n/a`.

---

## Active

*(no currently-active sprints — Sprint 19 main is Closing pending PR #26 merge; off-sprint patch is Closed)*

---

## Closing

### Sprint 19 — Browse-by V1 redesign + Bucket A tech-debt sweep
- **Status:** Closing — PR [#26](https://github.com/omar-zarka/qariah-v2/pull/26) awaits user merge; off-sprint patch already landed on `qariah-main`.
- **Branch:** `sprint-19-listen-tab-top-browse-by`
- **Worktree:** `~/claude/qariah-v2-sprint-19/`
- **Kickoff:** 2026-05-17
- **Story IDs:** S19.1–S19.6
- **File footprint:**
  - `components/hero/ListenTabTopGrid.tsx`
  - `components/cards/SurahPill.tsx` (deletion)
  - `scripts/apply-reciter-metadata.ts`
  - `scripts/backfill-catalog-slugs.ts` (new)
  - `assets/data/catalog.json`
  - `services/dataService.ts` (DATA_VERSION 7 → 8)
  - `DIVERGENCE_LEDGER.md`
  - `TECH_DEBT.md`
  - `CLAUDE.md` "Last updated"
- **External-state-write claims:**
  - R2 catalog v7 → v8 (slug backfill, write via `mutateCatalog` chokepoint)
  - Ops-console PR [omar-zarka/qariah-ops-console#1](https://github.com/omar-zarka/qariah-ops-console/pull/1) — slug-emit fallback
  - GH issue [quran/api-js#59](https://github.com/quran/api-js/issues/59)
  - Bayaan PR [#251](https://github.com/thebayaan/Bayaan/pull/251) — Tier 2 grouped ping
- **Reserved counters:**
  - TECH_DEBT rows #58, #62, #67, #68 (close)
  - No new DIVERGENCE_LEDGER rows
  - DATA_VERSION 7 → 8
- **TestFlight beta:** `3.1.4 (975)` on `com.qariah.app.beta` (Delivery UUID `062210bb-151a-4571-8885-2f2436ae9148`)

---

## Closed (last 30 days)

### Sprint 19 — Off-sprint patch (v1 recitations is_full/range backfill + ops console UI + photo cache-bust)
- **Status:** Closed 2026-05-18 — landed directly on `qariah-main` (no PR; off-sprint exception path).
- **Branch:** `qariah-main` (direct)
- **Kickoff:** 2026-05-18
- **File footprint:** `data/reciterData.ts`, `services/dataService.ts` (DATA_VERSION 7 → 8 — **collision with main S19 sprint, same number reserved**), `assets/data/catalog.json`, 7 new scripts.
- **External-state-write claims:**
  - R2 catalog v9 → v10 (surah_metadata backfill bundle) → v11 (photo cache-bust)
  - Ops-console: photo cache-bust, single-upload modal
- **Collision case study:** between v11 (slug backfill from S19 main) and v12 (off-sprint bundle), R2 live state was inconsistent for ~30 min. Recovered via 3-way merge of catalog JSON, but live R2 had stale slug data during the window. **Root cause:** off-sprint patch pushed its R2 bundle without re-pulling main + checking that S19's pending v8 → v11 chain wasn't in flight. **Standing rule:** before any R2 write, verify `qariah-main` HEAD matches the base your branch was cut from, OR confirm no other active sprint's external-state-write claim overlaps. Codified in `qariah-post-sprint` Step 14 pre-flight.

---

## How to register a new sprint

Run `/qariah-sprint-kickoff`. Step 0 reads this file before any other action. Step 5 appends the new sprint's row to **Active**.

## How to close a sprint

Run `/qariah-post-sprint`. Step 14 (TestFlight publish) runs the external-state HEAD-check against this file first; Step 13 (handoff) moves the sprint's row from **Closing** to **Closed (last 30 days)** after the PR merges. Rows older than 30 days are pruned at the next sprint kickoff to keep the file readable.
