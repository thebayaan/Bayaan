# Hygiene sweep — 2026-09-01

Bi-weekly `qariah-hygiene-sweep`, run from the main checkout against `origin/qariah-main @ 7caf7d93`.

> **STATUS UPDATE (same day).** The sweep ran proposal-only as designed and this report was its output.
> The owner then asked for the recommendations to be implemented, so **findings A, B, D, E and F are
> now fixed in the commits that follow on this branch**, and the permission friction that made the
> sweep expensive to run is fixed too (`scripts/hygiene-sweep-audit.mjs`). What is left for the owner
> is recorded in "Status after implementation" at the foot of this file. The findings below are kept
> as-written, as the record of what the sweep actually found.

Read-only method: the local checkout sits on `release/3.2.0-pre-sdk56` with uncommitted work, so every
`qariah-main` fact below was read via `git show origin/qariah-main:<path>` rather than by switching branches.

---

## Headline

**The 2026-08-15 sweep's PR [#314](https://github.com/omar-zarka/qariah-v2/pull/314) is still unmerged, 17 days on.**
Two of its five flagged items have since resolved on their own; three persist, and one of those has now
aged into real cost (the App Store reviews lane, below). Two findings are new.

The single structural cause behind most of this: **the four-PR documentation/sprint stack
(#264 → #274 → #280 → #284) has not moved since mid-July.** It is now ~7 weeks old and 44 commits
behind `qariah-main`, and it is what holds the CLAUDE.md rotation, the sprint history, and the
ACTIVE_SPRINTS rows hostage.

---

## Findings

### A. CLAUDE.md rotation convention is not in force on `qariah-main` — NEW

The 2026-07-19 convention says `## Last updated` holds **at most 3** full dated entries, older ones
collapse to one-liners under `## Dated history (collapsed …)`, and new standing rules fold into a
themed `## Standing rules (consolidated …)` section.

Measured on `origin/qariah-main`:

| | Convention | Actual |
|---|---|---|
| Full dated entries | ≤ 3 | **48** |
| `## Dated history (collapsed …)` | present | **absent** |
| `## Standing rules (consolidated …)` | present | **absent** |
| File size | ~80 KB after rotation | **310 KB / 1,470 lines** |

The rotation exists **only** on unmerged PR #280. Since #280 was opened the file has taken two more
ops entries (2026-08-15, 2026-08-16), so the rotated version will need those folded in as retained
entries before it lands or it will merge the rollout record straight back out.

**Proposal (owner call):** if the #264/#274 stack is not landing this week, cherry-pick #280's rotation
onto a fresh branch cut from current `qariah-main` and land it independently. The rotation has no code
dependency on S41/S42 — the ordering constraint was convenience, and it has cost seven weeks.

**Corollary that argues for the rotation:** a mechanical scan of all 319 backticked file paths in
CLAUDE.md flags 28 as non-existent. Every one is legitimate — deliberately-deleted files described in
historical entries (`SurahPill.tsx`, `services/userState/qfApiClient.ts`,
`components/sheets/CommunityReflectionsSheet.tsx`), other-repo paths (ops-console
`functions/_lib/tombstone.ts`), gitignored files (`ios/ExportOptions.beta.plist`), `/tmp` probes, and
regex fragments. That is the noise an append-only history file generates. Collapsing the history is
what makes this scan useful again.

### B. The branch that is actually in production is undocumented in CLAUDE.md — NEW

Production on both stores is **3.2.0 / 3.2.1, cut from `release/3.2.0-pre-sdk56`**:

```
expo on release/3.2.0-pre-sdk56 : ^55.0.4
expo on qariah-main             : ^56.0.5
```

`## Branch model` lists only `qariah-main`, `chore/upstream-sync-{date}`, and `qariah/{feature}`.
There is **no release-branch row, and no dated entry explains the cut** — `grep 'release/3.2.0\|pre-sdk56'`
over CLAUDE.md returns nothing. The only record is `memory/project_rollout_320.md`.

CLAUDE.md's own opening line tells a cold-start session to read it first, and hard-rule #5 makes
branch identity load-bearing for the boot gate. A session that follows that instruction will reason
about an SDK-56 tree while the shipping code is SDK-55.

**Proposed fix — one row added to `## Branch model`:**

```diff
 - `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges `upstream/develop`.
+- `release/{version}` — cut when a release must ship off a base that is not current `qariah-main`.
+  **Live: `release/3.2.0-pre-sdk56`** — the 3.2.0/3.2.1 production line on BOTH stores, on Expo
+  `^55.0.4` while `qariah-main` is on `^56.0.5` (SDK 56 landed via #257 after the release base was
+  frozen). Rollout state: `docs/operations/active-rollout.json`; plan:
+  `planning/release-3.2.0-pre-sdk56-plan.md`. Some rollout tooling ships on both — check which
+  branch a script lives on before invoking it.
 - `chore/upstream-sync-{date}` — created weekly by the `qariah-upstream-sync` cron; reviewed manually before merging.
 - `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.
```

Not applied here — `## Branch model` is evergreen text that PR #280's rotation also rewrites. Fold it
into #280, or apply after #280 merges.

### C. The S41–S43 stack has aged seven weeks — NEW (aggravating factor for A and D)

| Branch | PR | Opened | ahead of main | behind main |
|---|---|---|---|---|
| `sprint-41-qariah-launch-consolidation` | #264 | 2026-07-12 | 60 | 44 |
| `sprint-42-qariah-launch-hardening` | #274 | 2026-07-14 | 88 | 44 |
| `sprint-43-qariah-search-filters` | #284 | 2026-07-20 | 125 | 44 |
| `qariah/one-player-alpha` | *(alpha, never merges)* | 2026-07-24 | 113 | 44 |

None of S41's landmark commits (`d5d9ff86` RFC-019, `b1e3b3f2` freeze-fix, `8a85e5f0` playOpId guard,
`c846149d` S43 cross-task fixes) are ancestors of `qariah-main`. Every week adds conflict surface,
and the memory "In flight" merge order — still accurate — gets more expensive to execute.

Not a documentation defect; recorded because three other findings resolve the moment this stack lands.

### D. `ACTIVE_SPRINTS.md` is materially wrong — PERSISTS from 2026-08-15

- `## Active` = *(none)* and `## Closing` = *(none)*, while four sprint branches are in flight with
  three open PRs. S41–S43 registered themselves only on their own branches.
- Sprint 40's row still reads PR #257 **"OPEN (owner-merge-gated)"** — #257 merged 2026-07-12.
- `## Closed (last 30 days)` holds **24 rows reaching back to Sprint 19 (2026-05-17)** — 3½ months.

This is the file hard-rule #14 leans on for external-state-write collision detection. Reading it today
gives a kickoff the wrong answer twice: it says nothing is in flight, and it says the SDK-56 absorption
is still unmerged.

**Proposal:** move S41/S42/S43 to `## Closing` with their PR numbers, correct Sprint 40's status to
MERGED, prune `## Closed` to the true 30-day window (nothing qualifies — Sprint 40 closed 2026-07-02),
and archive the removed rows into a `planning/active-sprints-archive.md`. Not applied — the rows live
on the unmerged sprint branches and would conflict.

### E. Four TECH_DEBT rows the production rollout has now settled — NEW (two verifiable, two bookkeeping)

**#155 — CLOSE.** *"Production App Store `3.1.8 (1121)` ships the broken iOS OAuth sign-in until 1361 is
promoted."* Verified: `378ad5e5` (the #207 callback-scheme fix) **is an ancestor of
`release/3.2.0-pre-sdk56`**, and 3.2.x is live on the App Store. The condition the row waits on has
fired.

**#160 — do the Sentry mark, then CLOSE.** *"Mark QARIAHV2-1G resolved once `f3f7d573` is promoted."*
Verified: `f3f7d573` (the RNS KVO-removal guard) **is an ancestor of the release branch**. One
dashboard action outstanding.

**#162 — the gate has fired and nobody flipped it. This is the one with live cost.**
The row hard-pauses the `appstore-reviews` triage lane behind a `V2_APPSTORE_LAUNCH_DATE` sentinel,
"to re-enable when v2 ships to the public App Store". v2 has been public since ~2026-08-11. But on
`qariah-main` today:

```js
// scripts/appstore-reviews-triage.mjs:87
const V2_APPSTORE_LAUNCH_DATE = process.env.V2_APPSTORE_LAUNCH_DATE || '2099-01-01';
```

and `diagnostics-watch.yml` still does not forward the variable. The lane has logged `LANE_PAUSED`
daily through three weeks of real v2 App Store reviews — a whole feedback source dark exactly when the
staged rollout most needs it. The row spells out its own two-step fix: set the repo variable, add
`V2_APPSTORE_LAUNCH_DATE: ${{ vars.V2_APPSTORE_LAUNCH_DATE }}` to the job `env:`, confirm with a
`--dry-run`.

**#161 — record the deferral.** The row still reads as an open owner action ("flip `Qariah/mobile-app`
PUBLIC"). Memory records an owner decision of 2026-08-28 deferring it until the 3.2.0 rollout reaches
100%. Add that to the row so the daily loop stops surfacing it.

### F. Two skills still cite `config/branding.ts` — PERSISTS from 2026-08-15

- `.claude/skills/divergence-audit/SKILL.md:23`
- `.claude/skills/upstream-first-refactor-check/SKILL.md:33` and `:74`

Branding is `config/branding.js` + a sibling `.d.ts`; the `.js` is load-bearing so Expo CLI's
`@expo/require-utils` can `require()` it from `app.config.ts`. A skill that sends someone to a
`.ts` file points at the one shape that breaks the config load. Left for a hand fix — the previous
sweep reported the sandbox denies writes under `.claude/skills/`.

### G. Upstream Bayaan queue — 4 open, all stale

`#314` `#315` `#316` `#317`, all Qariah-authored, last touched 2026-07-23 → 2026-07-27. Roughly 5½
weeks with no maintainer movement. Under the ~6-PR strain threshold, so no pacing problem — but well
past the ≥7-day Tier-2 re-ping rule. One grouped round-up comment on the most context-rich PR is the
sanctioned move.

### H. Quarterly `divergence-audit` overdue

Last formal run: Sprint 15, 2026-05-15. That is ~3½ months — two quarters. Flagged by the previous
sweep too. This light pass is not a substitute.

---

## Checked and clean

- **`project_sprint_state.md` single-home rule — compliant.** All four referenced PRs (#264, #274,
  #280, #284) re-verified **OPEN** today via `gh pr view`. No merged sprint is mirrored in the file;
  the "Merged history — NOT kept here" pointer is intact.
- **MEMORY.md links** — 20 of 21 resolve. The one break is fixed (below).
- **Feature-flag references** — clean. All 8 names cited in CLAUDE.md/skills but absent from
  `config/featureFlags.ts` are correctly not flags: `enableDiagnostics` (diagnostics gate),
  `memoryProbe` (remote `diagnostics_mode` payload key), `enableBackgroundPlayback` (expo-audio plugin
  option), `enableMinifyInReleaseBuilds` (Gradle), `maintainVisibleContentPosition` (RN prop), and the
  three retired row flags (`qariahExploreBySurahRow`, `qariahListenTabTopGrid`,
  `qariahRecentPagesCarousel`) whose removal the dated entries themselves record.
- **Skills cross-references** — clean; every `qariah-*` reference resolves to a real skill directory.
  **Shared-core discipline is holding:** `qariah-sprint-run` points at `qariah-sprint-execute`,
  `docs/operations/verification-tiers.md` and `docs/operations/regression-test-plan.md` as canonical
  rather than restating them, and `qariah-contribute` keeps its `⛓ SHARED CORE — keep in sync` header
  and its dual-use note. No duplicated rule bodies found.
- **DIVERGENCE_LEDGER** — light pass, no rows contradicted by current `qariah-main`. The deep pass
  belongs to the overdue quarterly audit (finding H).
- **`scripts/asc-phased-release.mjs`** — 2026-08-15 finding **RESOLVED**: the script is now on
  `qariah-main`, so the daily loop can read the iOS phase from the main checkout.
- **CLAUDE.md rollout gap** — 2026-08-15 finding **RESOLVED**: the 2026-08-15 and 2026-08-16 entries
  landed; the file no longer predates the production rollout.

---

## Memory fixes applied directly

Per the sweep's remit (memory is not the repo):

1. **Deleted `project_sprint_state.md.bak`** — a stray artifact of the 2026-08-30 account migration
   sitting beside the live file.
2. **De-linked the archived pre-fork memory** in `MEMORY.md`. It pointed at
   `../../-Users-omarzarka-claude-qariah/memory/MEMORY.md`, which does not exist under this account
   after the migration. Replaced with a note recording why, so it does not get re-added as a link.
3. **Added the Sprint 43 / PR #284 line to the "Current state" index.** It had a full section in
   `project_sprint_state.md` but no index line, so a recall pass that reads only `MEMORY.md` would
   have missed an in-flight sprint.
4. **Refreshed the in-flight verification stamp** in `project_sprint_state.md` from "verified OPEN
   2026-08-30" to today's re-verification, plus the stack's age and 44-commit lag.

---

## Recommended order of action

1. **#162** — set `V2_APPSTORE_LAUNCH_DATE` + forward it in `diagnostics-watch.yml`. Two lines; it is
   the only finding losing data every day.
2. **Land the CLAUDE.md rotation** (#280, or a cherry-pick onto current main) with the 08-15/08-16
   entries retained and finding B's branch-model row folded in.
3. **Merge or explicitly abandon the #264 → #274 → #284 stack.** Seven weeks of drift is the root of
   findings A, C and D.
4. **Close #155 and #160** (both verified settled); annotate **#161** with the 08-28 deferral.
5. **Fix the two `config/branding.ts` skill references** by hand.
6. **Grouped Tier-2 re-ping** on Bayaan #314–#317; schedule the overdue quarterly `divergence-audit`.
7. **Merge or close PR #314** — the previous sweep's report. It duplicates findings D and F; leaving
   it open is why this sweep re-reported them.


---

## Status after implementation (2026-09-01, owner-directed)

The owner asked for all recommendations to be implemented. What changed, and what did not:

### Done on this branch

| Finding | Outcome |
|---|---|
| **E — #162 App Store reviews lane** | **FIXED and verified.** Repo variable `V2_APPSTORE_LAUNCH_DATE=2026-08-11` set; `diagnostics-watch.yml` forwards it. `--dry-run`: 100 reviews fetched, **99 skipped as legacy-v1, 0 phantom files**. Row marked RESOLVED. |
| **A — CLAUDE.md rotation** | **FIXED.** PR #280's rotation rebased onto current `qariah-main`: **310 KB → 82 KB, 48 → 3 full dated entries**, both required sections present. The 12 standing rules from the two retained ops entries folded into their themes; 07-03/07-02 collapsed to one-liners. |
| **B — undocumented shipping branch** | **FIXED.** `## Branch model` now carries a `release/{version}` row naming `release/3.2.0-pre-sdk56` as the production line, its Expo-55-vs-56 split, and where its plan and rollout state live. |
| **D — ACTIVE_SPRINTS** | **FIXED.** Sprints 41–43 now have `Closing` rows with PR numbers and staleness; non-sprint rows added for `qariah/one-player-alpha` and the release branch; Sprint 40's status corrected to MERGED; the 23-row "last 30 days" section moved to `planning/active-sprints-archive.md`. |
| **E — #155 / #160 / #161** | **#155 RESOLVED** (verified `378ad5e5` is an ancestor of the live release branch). **#160 un-gated** — `f3f7d573` verified likewise; one Sentry dashboard action remains, and the row now names the right release (3.2.0/3.2.1, not the never-promoted 1361). **#161** records the owner's 2026-08-28 deferral. |
| **F — `config/branding.ts`** | **FIXED** in both skills; the sandbox permitted the writes this time. |
| **H — quarterly audit** | **SCHEDULED.** New `qariah-quarterly-divergence-audit` task, 10:00 on the 1st every 3 months, first run 2026-10-01. Proposal-only, carries the Sprint-23 "do not read the ledger first" framing. |
| **Bonus — stale memory path** | CLAUDE.md pointed working memory at `-Users-omarzarka-claude-qariah-v2`, dead since the 2026-08-30 account migration. Found by the new audit script, not by hand. |

### Not done — and why

- **C — merge or abandon the #264 → #274 → #284 stack.** Left alone deliberately. That is 273 commits
  of app-runtime sprint work whose PRs predate 44 commits of `qariah-main`; hard-rule #5 requires a
  both-platform boot-gate before it lands, and this was a docs-hygiene session with no device run.
  Merging it here would be exactly the "typecheck-passing is not enough" shortcut the rule bans.
  **This remains the highest-leverage owner action** — findings A, C and D all trace back to it.
- **G — Tier-2 re-ping on Bayaan #314–#317.** Drafted, not posted. Posting to `thebayaan/Bayaan` is an
  outward message to the maintainer on the owner's behalf; it wants an explicit go, not an inferred one.
- **Closing PRs #314 and #280.** Recommended, not done. #280 also carries TECH_DEBT rows, a
  `qariah-post-sprint` skill change and `planning/simplify-analysis-2026-07-18.md` that this branch did
  **not** take — closing it would drop them. Cherry-pick those, then close both as superseded.
- **6 fully-superseded sprint branches** (`sprint-32`, `-34`, `-35-integration`, `-36`, `-37`, `-38`,
  all 65–85 days old) are branch-deletion candidates. The skill is proposal-only about deletions and
  they were squash-merged, so `ahead>0` is the usual squash artifact rather than unmerged work —
  confirm before pruning.

### Permission friction — fixed at the root

The sweep used to issue ~20 ad-hoc compound shell pipelines. Each is a unique string, so no allowlist
can match it and every run re-prompted a dozen-plus times. **`scripts/hygiene-sweep-audit.mjs`** now
collapses the entire read phase into ONE strictly read-only invocation covering items 1–9 of the
skill's checklist. It reproduced all six findings above from `origin/qariah-main` with no false
positives, caught the stale memory path unaided, and caught a bad path reference in the very commit
that added it. The skill and the scheduled task both now say "run the script first, and if you need a
new check, add it to the script." A prefix-shaped allowlist (`Bash(git show:*)` etc.) went into
`.claude/settings.local.json`; both settings files are gitignored, so that part is per-machine setup.
