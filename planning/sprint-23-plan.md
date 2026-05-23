# Sprint 23 Plan — Upstream-RFC absorption + cold-start stabilization

**Kickoff:** 2026-05-22
**Branch:** `sprint-23-qariah-upstream-rfc-absorption` (off `qariah-main` @ `8a06191`)
**Worktree:** `~/claude/qariah-v2-sprint-23/`

## Goal

Absorb the five Qariah-authored RFC PRs that merged upstream since Sprint 21, land their Qariah-side adoptions + code-PR follow-ups, fix the cold-start `postsRestore` red toast, and clear straightforward cosmetic/upstream debt.

## Collision check (Step 0.5)

`ACTIVE_SPRINTS.md` shows zero other `Active` sprints (Sprint 22 merged via PR #37). No file-footprint, external-state-write, or reserved-counter overlap. Branch off `qariah-main`.

## Stories

### S23.1 — Upstream sync absorption
`git merge upstream/develop` absorbing the five merged Qariah-authored RFC PRs: #260 (`branding.homeRowConfig`), #245 (tsx-over-ts-node), #264 (RFC-011 continue-reading history size), #262 (RFC-009 content-provider seams, doc), #261 (RFC-008 listen-tab-top slot, doc). Hand-resolve conflicts. **Acceptance:** `tsc --noEmit` clean; branding-conformance green; closes TECH_DEBT #40.

### S23.2 — postsRestore cold-start red-toast fix
Diagnose the `[postsRestore] sync-error QF /posts/my-posts` red toast that fires on every iOS cold launch (observed in S22 boot-gate). Confirm the `postsControllerGetMyPostsByVerse` endpoint shape (the S21.U2 community-vs-own-posts runtime probe). Either fix the call or gate `postsRestore` so a sync failure does not surface a user-facing toast. **Acceptance:** cold launch shows no red toast; restore still works when authenticated.

### S23.3 — RFC-011 flag retirement
Retire the `qariahRecentPagesCarousel` feature flag; lift the carousel history size into `branding.continueReadingHistorySize` now that RFC-011 (#264) merged upstream. **Acceptance:** carousel behaviour unchanged; flag removed; ledger row updated.

### S23.4 — TECH_DEBT #72: XJ silhouette bbox-crop
Crop `assets/country-shapes/XJ.ts` to a Xinjiang-tight viewBox using `svg-path-bbox` instead of inheriting the source's full-China viewBox. **Acceptance:** East Turkistan country card renders a centred, appropriately-sized silhouette.

### S23.5 — Bayaan #263 (RFC-010) rebase
Rebase the upstream RFC-010 PR onto current `develop`, resolve the `config/branding.d.ts` conflict. Osman-approved; leave ready to merge. **Acceptance:** PR #263 mergeable, CI green.

### S23.6 — Bayaan #265 (RFC-012) doc accuracy fixes
Fix the two RFC-doc inaccuracies Osman flagged: the RFC leaned on `Reciter.country`/`.translation` (Qariah-fork-only fields) and on URL params that don't exist upstream. **Acceptance:** RFC reads correctly against upstream Bayaan's actual surface.

### S23.7 — RFC-008 code-PR
Land the pre-staged `branding.listenTabTopComponent` component-slot code PR upstream (doc #261 merged). Qariah-side adoption of the slot for `ListenTabTopGrid`. **Acceptance:** upstream PR open + CI green; Qariah consumes the slot.

### S23.8 — RFC-009 code-PR
Land the content-provider seams code PR upstream (doc #262 merged). **Acceptance:** upstream PR open + CI green.

### S23.9 — RFC-012 code-PR
After S23.6 clears the doc shape, land the composable Search-tab filter code PR upstream + Qariah-side adoption. **Acceptance:** upstream PR open.

### S23.10 — Straightforward debt sweep
Pick up bounded carryover debt as capacity allows (e.g. TECH_DEBT #67 upstream papercut PR; S21.U2 comment-composer UI if time permits).

## Divergences planned

- RFC-011 flag retirement evolves the existing `qariahRecentPagesCarousel` ledger row.
- #260 `branding.homeRowConfig` divergence → mark Resolved (merged upstream).
- New rows for any Qariah-side RFC-008/009/012 adoptions.

## Upstream PRs planned

- #263 rebase (RFC-010) — ready-to-merge.
- #265 doc fixes (RFC-012).
- RFC-008 code PR (NEW).
- RFC-009 code PR (NEW).
- RFC-012 code PR (NEW, after #265 clears).

## Reserved counters

- TECH_DEBT: #73+ for any new rows.
- DIVERGENCE_LEDGER: new "2026-05-22 — Sprint 23" section.
- DATA_VERSION: no bump planned.

## Boot-gate verification plan

`tsc --noEmit` + prettier + branding-conformance on every commit. iOS sim + Android emulator launch past splash at close (hard-rule #5, both platforms). Beta publish on TestFlight + Play internal per post-sprint Step 14.
