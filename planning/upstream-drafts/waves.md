# Upstream PR waves from the 2026-10-24 divergence audit

The plan is `planning/divergence-audit-2026-10-24/adversarial.md` §B. The owner decided on 2026-10-24:
post wave 1 now, and post wave 2 when wave 1 closes.

## Wave 1 (posted 2026-10-24)

| Bundle | PR | Branch on `omar-zarka/Bayaan` | Body |
|---|---|---|---|
| B1 | [thebayaan/Bayaan#390](https://github.com/thebayaan/Bayaan/pull/390) | `fix/player-remove-from-queue-loading` | `wave-1/fix-player-remove-from-queue-loading.md` |
| B2 | [thebayaan/Bayaan#391](https://github.com/thebayaan/Bayaan/pull/391) | `fix/skia-deferred-dispose` | `wave-1/fix-skia-deferred-dispose.md` |
| B3 | [thebayaan/Bayaan#392](https://github.com/thebayaan/Bayaan/pull/392) | `perf/surah-item-scalar-selectors` | `wave-1/perf-surah-item-scalar-selectors.md` |

## Wave 2 (posted 2026-11-01 and 2026-11-04)

The first branches were based on `upstream/develop` `5a813e23`. On 2026-11-01 the trigger task posted the
three that still merged cleanly. On 2026-11-04 the owner asked for the other six: five got a rebase onto
`upstream/develop` `c63dc1e8` under a new branch name (suffix `-r2`, no force-push), and one was already in
upstream. Each body file is in `wave-2/`; its first line holds the PR title. The posted PRs carry a body
adjusted for the rebase (the test counts, the dropped commits).

| Order | Bundle | Branch on `omar-zarka/Bayaan` | PR | Body |
|---|---|---|---|---|
| 1 | B4 | `fix/player-clear-cache-keeps-player-r2` | [#496](https://github.com/thebayaan/Bayaan/pull/496) | `wave-2/fix-player-clear-cache-keeps-player.md` |
| 2 | B6 | `fix/error-boundary-report-and-retry` | [#483](https://github.com/thebayaan/Bayaan/pull/483) (merged) | `wave-2/fix-error-boundary-report-and-retry.md` |
| 3 | B7 | `fix/mushaf-phone-landscape-r2` | [#497](https://github.com/thebayaan/Bayaan/pull/497) | `wave-2/fix-mushaf-phone-landscape.md` |
| 4 | B14 | `fix/whats-new-ipad-and-dead-routes-r2` | [#498](https://github.com/thebayaan/Bayaan/pull/498) | `wave-2/fix-whats-new-ipad-and-dead-routes.md` |
| 5 | B8a | `chore/dev-tooling-fixes` | [#484](https://github.com/thebayaan/Bayaan/pull/484) (merged) | `wave-2/chore-dev-tooling-fixes.md` |
| 6 | B8b | `chore/jest-sqlite-mock-cleanup` | [#485](https://github.com/thebayaan/Bayaan/pull/485) (merged) | `wave-2/chore-jest-sqlite-mock-cleanup.md` |
| 7 | B9 | `chore/finish-accepted-seams-r2` | [#499](https://github.com/thebayaan/Bayaan/pull/499) | `wave-2/chore-finish-accepted-seams.md` |
| 8 | B10 | `chore/config-drop-microphone-r2` | [#500](https://github.com/thebayaan/Bayaan/pull/500) | `wave-2/chore-config-drop-microphone.md` |
| 9 | B5 | `chore/deps-react-native-screens-4-30` | not posted: upstream is at react-native-screens 4.30.1 | `wave-2/chore-deps-react-native-screens-4-30.md` |

What the rebase changed (2026-11-04):

- B4: `pauseForEmptyQueue()` came in with #390, so the branch reuses it; a last commit makes the helper
  call `invalidatePlayOps()` (ESLint flagged it as unused).
- B7: two import merges only.
- B14: the dead-routes commit is dropped (upstream #417 removed the entries); `ListViewToken` from RN 0.88.
- B9: the GitHub link moved to `components/settings/settingsItems.ts`; a last commit resolves the
  `openURL` mock with `undefined` (RN 0.88 types it `Promise<void>`).
- B10: the second commit is dropped: upstream sets `UIRequiresFullScreen: false` on purpose, and the SDK 58
  manifest carries `locale|layoutDirection`.

The old branches (no `-r2`) stay on `omar-zarka/Bayaan` with no PR. The scheduled task
`qariah-upstream-wave2-trigger` is disabled (2026-11-04).

## Notes

- Upstream `CONTRIBUTING.md` says "Do not include AI tool names or attributions in commit messages".
  These commits carry a `Co-Authored-By: Claude` trailer. Osman's own commits carry the same trailer
  (381 since 2026-09-01), so the rule is not enforced. Wave 1 is posted, and a change would need a
  force-push (hard rule #6).
- No branch had a device build of Bayaan. Each body says what downstream device evidence exists.
