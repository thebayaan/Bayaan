# Analysis — is "simplify the app" worthwhile for Qariah v2?

**Date:** 2026-07-18 · **Requested by:** owner · **Scope:** evaluate whether a simplification effort (code-level, product-level, or a tree-wide `/simplify` pass) is helpful, meaningful, or worthwhile.

## Verdict

**Not as a standalone initiative.** Simplification is worthwhile in exactly three channels — all already identified, filed, and routed through existing mechanisms. A broad simplification pass over the app would invert the fork's economics: it maximizes the one cost the entire operating model exists to minimize (divergence from upstream Bayaan) while targeting costs that measurement has repeatedly shown to be phantom.

## 1. The structural fact: ~97% of the app is rented, not owned

- App code is **178,171 LOC** (ts/tsx, excl. tests). Qariah-owned core (`config/`, `services/auth/`, `services/userState/`) is **5,634 LOC ≈ 3.2%**. Everything else is inherited Bayaan code absorbed via weekly syncs.
- Current divergence vs `upstream/develop` (fetched 2026-07-13): 714 files, but only **221 app-code files** — **110 new Qariah files (additive, cheap)** and **111 modified inherited files (the merge-tax surface)**. Total deletions across the whole fork: −3,307 lines — "flags, not deletions" is holding.
- The merge tax on those 111 files is real and recurring: Sprint 24's wholesale upstream-take silently dropped the single-tab `ReciterProfile` fix and **shipped a whole-catalog hang to release builds** (fixed in PR #48); standing rule #4 exists because this class recurred. The 505-row DIVERGENCE_LEDGER and the `upstream-first-refactor-check` skill exist to police exactly this cost.

Any "simplification" of inherited code — renames, dedup, restructuring, dead-branch removal — converts zero-cost rented lines into perpetual weekly merge liabilities and enlarges the surface where the #48 failure class lives. The sanctioned route for structural cleanup is upstream PRs, which *shrink* the fork instead of growing it (S15.1 retired a ~620-line divergence to ~10 lines via `branding.homeRowConfig`; RFC-013 collapsed 60 lines to 5).

## 2. The empirical record: unmeasured simplification is 0-for-3 here

| Speculative simplification | Outcome |
|---|---|
| `@bayaan/audio` + `@bayaan/mushaf` package extraction | Paused 2026-05-10 — audit found the "weekly merge conflict" problem it solved **did not exist** (Qariah never modifies those trees) |
| S34 defer-DB-imports cold-start lever | Killed pre-build — field data showed it saved **0 ms** for the cohort that actually slow-boots |
| #223 `{allowStale}` catalog fix | Traced to a **no-op** against the shipping config before implementation |

Meanwhile every *measured, targeted* simplification paid:

| Targeted simplification | Measured win |
|---|---|
| Adhkar-skip (stop paying boot cost for an OFF feature) | ~2.5 s cold start |
| `deferMushafPreload` | ~0.6 s cold start (device A/B) |
| `lazyOpenFeatureDbs` | ~230 ms splash |
| ABI-split sideload APK | 294 → 221.7 MB |
| #258 rotation fix (key-remount replacing mask + re-anchor machinery) | **+18/−125**; owner explicitly demanded the simpler root fix over the mask |
| Listen tab 11 → 7 rows, Settings/About/onboarding pruning, hidden filters | Product surface reduced at **~zero divergence** via `homeRowConfig` + feature flags (12 features currently carried OFF / 19 ON) |

The discriminator is not ambition — it's **measurement plus seam choice**. Simplification is already institutionalized: config-seam product pruning, flag-guarded measured perf work, per-sprint two-stage review + `/code-review`, and the upstream XF track. It does not need a program; it needs the existing gates.

## 3. The one genuine complexity — already correctly routed

The app's real architectural complexity is the **dual audio player** (`playerStore`/`PlayerSheet` vs `mushafPlayerStore` + `MushafPlayerBar` 337 + `MushafPlayerOptionsSheet` 863 + `MushafAudioService` 352 LOC, bridged only by an 83-LOC pause-on-conflict `AudioCoordinator`). It has produced real user-facing bugs (#56 wrong-reciter mismatch, #234 settings confusion, #120 Repeat-discoverability, the S42 ghost-playback class) and ≈1,400 LOC is retireable at end state.

Every one of those files is **inherited verbatim**. This is why the fix is already routed as `planning/fr-mushaf-listen-consistency.md` (TECH_DEBT #166) + the "One Mushaf, One Player, Two Intents" proposal — staged as upstream Bayaan PRs (S1 consistency → S2 PlaybackCoordinator → S3 one surface as doc-only RFC), with Osman already engaged through two review rounds. Executing this Qariah-side instead would be the **largest possible divergence** in the two hottest files in the repo (`PlayerSheet` has a gorhom-freeze history; audio is core). The upstream routing is the correct — and only viable — simplification path, and it is in flight.

## 4. On the literal `/simplify` command

- Run now: the working tree is clean → **no-op** (the skill operates on changed code).
- Pointed tree-wide at inherited code: manufactures style-divergence in rented files — the highest-cost, lowest-value change class in this repo. Also collides with the known prettier-3.8 reflow trap (TECH_DEBT #167, S30 rule #3).
- Scoped to Qariah-owned dirs (~5.6k LOC): safe but low-yield — that code is small, churns rarely, and already passes two-stage review + `/code-review` per sprint. Fine opportunistically inside a sprint; not worth a dedicated effort.

## Recommendation

1. **Do not** run a standalone "simplify the app" initiative or a tree-wide `/simplify` pass.
2. **Do** keep pushing the one simplification with product-level payoff — the one-player / Mushaf↔Listen FR — **upstream** (S1/S2 as small PRs, S3 as doc-only RFC), and absorb on merge.
3. **Do** land the already-filed disabled-feature-cost items when their gates open: #118 (54 MB bundled audio for OFF features → upstream A8 seam, −54 MB), #80 (R8, 20–40% size, needs its own QA-budgeted sprint).
4. **Decision rule for any future simplification proposal:** it must (a) name the *measured* cost it removes, and (b) land in Qariah-owned code or an upstream seam — never as an edit to inherited files. Anything failing either test is fork debt wearing a cleanup costume.
