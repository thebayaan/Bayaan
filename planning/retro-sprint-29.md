# Sprint 29 Retro — Upstream maintenance + divergence retirement + Bucket-A sweep

**Closed:** 2026-06-01 (same-day kickoff + close). Branch `sprint-29-qariah-upstream-maintenance`, worktree `~/claude/qariah-v2-sprint-29`, off `qariah-main @ 1377db7`.

## Headline

The overdue 119-commit upstream sync is absorbed, three orphaned tech-debt rows are swept, and five upstream PRs (3 chores + 1 RFC this sprint, on top of the queue) advance the upstreaming track — all in one autonomous session. Boot-gate PASS both platforms on the post-merge tree.

## What landed

- **S29.0 — `git merge upstream/develop` (≈119 commits).** 17 conflict files, all hand-resolved. Most "take ours" (Qariah content-curated / hot files). Genuinely-new upstream content absorbed: #284 (pbxproj marketing-version sync), #285 (RFC-014 code), #286 (RFC-015 code), #288 (Expo SDK 56 roadmap doc), #290 (PR-287 follow-ups), rewayat-db hotfix. Retired/confirmed: TECH_DEBT #84 (#281 merged), RFC-014/015 deltas (already adopted S26), S25 mirror rows. Preserved #93 `'local'` timestamps (Sprint-24 rule #4 re-apply check). Merge commit `3c49f1d`.
- **S29.1 — Bucket-A sweep** (commit `d57e67c`): #91 explicit `no-dupe-keys` (verified firing on `branding.js`); #89 removed orphaned `branding.shareWatermark`; #90 fixed `generate-icons.js` `ios/Bayaan`→`ios/Qariah`.
- **S29.2 — upstream chore PRs:** [#296](https://github.com/thebayaan/Bayaan/pull/296) (no-dupe-keys), [#297](https://github.com/thebayaan/Bayaan/pull/297) (credits brand strings), [#298](https://github.com/thebayaan/Bayaan/pull/298) (keyboardShouldPersistTaps wire-through).
- **S29.3 — doc-only RFC** [#299](https://github.com/thebayaan/Bayaan/pull/299) (RFC-018 communityReflectionsProvider + render-slot seams).

## What didn't land (deferred, with reasoning)

- **#93 timestampLocalProvider RFC** → Sprint 30. Queue pacing: Sprint 29 already opened 4 upstream PRs (#296–#299) on top of #291/#292. Stable ~30 LOC divergence, low urgency.
- **#105 audioStreamProxy RFC** → Sprint 30. Premature: the Sprint-28 seam is default-off + not yet prod-soaked (beta-only). Opening an RFC for an unproven seam invites churn — revisit after prod soak.

## Boot-gate

`tsc --noEmit` ✅ clean (post-merge + post-sweep). branding-conformance ✅ GREEN (exact CI filter run locally). URL-leak guard ✅ GREEN. iOS sim (iPhone 17 Pro) ✅ Listen tab rendered past splash, no crash. Android physical Pixel 3 (`8BNX1CU9Z`) ✅ onboarding rendered past splash, MainActivity resumed, no FATAL. Re-verified on the **post-merge** tree (not just the kickoff baseline) — the merge changed app code.

## What went well

- **The merge was far smaller than feared.** S28 plan said "119 commits / 61 conflict files"; the actual conflict surface was 17 files because most of the 119 are squash-merge artifacts (content already in `qariah-main` via S27.0's squashed merge). The "take ours" pattern resolved the bulk cleanly.
- **The URL-leak guard earned its keep.** `--theirs` on `docs/rfcs/015` would have re-introduced the real `new.qariah-storage.xyz` URL (upstream's RFC doc bakes Qariah's real adoption value into its example; Qariah's local copy carries the OSS-clean placeholder). `check-url-leaks.sh` caught it at close-out — exactly the silent-redaction-net failure it was built to surface. Took ours instead.
- **`no-dupe-keys` verification.** Rather than trust the rule add, injected a synthetic duplicate `appName` into `branding.js` and confirmed eslint flags it — proving the Sprint-26 gap is now closed at the file that had the bug.

## What to improve / lessons

1. **Diff direction discipline.** I read a `git diff A:f B:f` backwards once (thought HEAD had the real URL; it was upstream). The leak guard caught the consequence, but the lesson: when a conflict resolution hinges on which side has what, `git show <ref>:<file>` both sides explicitly rather than inferring from a two-arg diff's +/− polarity.
2. **Squash-merge makes the upstream-divergence COUNT permanently cosmetic.** `qariah-main..upstream/develop` showed 119 before the sprint and **still shows 119 after** — because the sprint PR (#47) is squash-merged, collapsing the in-branch merge commit (`3c49f1d`, which had `upstream/develop` as a parent) into one ancestry-less commit on `qariah-main`. Ancestry is re-severed every sprint. The *content* is verifiably absorbed (spot-checked #288 RFC-016 doc + #278 scripts present in `qariah-main` HEAD); only the commit-identity count is wrong. **Rely on content presence + the actual conflict surface at merge time, never the `rev-list --count`.** (My mid-sprint claim that "this merge re-establishes ancestry so the next count is honest" was wrong — the squash undoes it. Corrected here.)
3. **Trust-budget pacing on upstream RFCs.** Opened 4 new upstream PRs this sprint. Held 2 RFCs back deliberately (#93/#105) to avoid flooding Osman's queue (now 6 open from our side). The "communicate before non-trivial upstream refactor" rule + doc-only-RFC-first convention together mean RFCs are the *communication*, but volume still matters — pacing is the right call.

## New standing rules (Sprint 29)

1. **Resolve conflicts that hinge on "which side has what" via `git show <ref>:<file>` on BOTH sides, not by inferring from a two-arg `git diff A:f B:f` polarity.** Misreading the +/− direction sent the wrong version of `docs/rfcs/015` into the tree; only the URL-leak guard caught it.
2. **`check-url-leaks.sh` is a mandatory close-out gate after any upstream merge** (not just OSS-publish prep). Upstream RFC docs legitimately contain forks' real URLs as examples; a wholesale `--theirs` on a `docs/` file can pull a storage-origin token into the OSS-bound tree. Run the guard post-merge, before commit.
3. **Pace upstream RFC PRs against the open queue.** Doc-only RFCs are the sanctioned "communicate-first" mechanism, but >~6 open PRs from one fork strains the maintainer's review budget. Bundle/defer RFCs when the queue is already deep; chores (one-liners) are fine to open freely.

## Carryover → Sprint 30

See `planning/handoffs/handoff-sprint-29.md`. Headline: #93 + #105 RFCs; absorb #296–#299 when Osman merges; standing carryovers (#71 logo, #80 R8, #94 Play SA JSON, #95 shareBaseUrl DNS, #97 ops-console recreate, #107/#108/#109 S28 asset-gating go-live).
