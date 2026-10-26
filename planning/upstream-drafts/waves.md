# Upstream PR waves from the 2026-10-24 divergence audit

The plan is `planning/divergence-audit-2026-10-24/adversarial.md` §B. The owner decided on 2026-10-24:
post wave 1 now, and post wave 2 when wave 1 closes.

## Wave 1 (posted 2026-10-24)

| Bundle | PR | Branch on `omar-zarka/Bayaan` | Body |
|---|---|---|---|
| B1 | [thebayaan/Bayaan#390](https://github.com/thebayaan/Bayaan/pull/390) | `fix/player-remove-from-queue-loading` | `wave-1/fix-player-remove-from-queue-loading.md` |
| B2 | [thebayaan/Bayaan#391](https://github.com/thebayaan/Bayaan/pull/391) | `fix/skia-deferred-dispose` | `wave-1/fix-skia-deferred-dispose.md` |
| B3 | [thebayaan/Bayaan#392](https://github.com/thebayaan/Bayaan/pull/392) | `perf/surah-item-scalar-selectors` | `wave-1/perf-surah-item-scalar-selectors.md` |

## Wave 2 (prepared 2026-10-24, not posted)

All branches are on `omar-zarka/Bayaan`, based on `upstream/develop` `5a813e23`. Post them in this order.
Each body file is in `wave-2/`; its first line holds the PR title.

| Order | Bundle | Branch | Body |
|---|---|---|---|
| 1 | B4 | `fix/player-clear-cache-keeps-player` (merge after #390) | `wave-2/fix-player-clear-cache-keeps-player.md` |
| 2 | B6 | `fix/error-boundary-report-and-retry` | `wave-2/fix-error-boundary-report-and-retry.md` |
| 3 | B7 | `fix/mushaf-phone-landscape` | `wave-2/fix-mushaf-phone-landscape.md` |
| 4 | B14 | `fix/whats-new-ipad-and-dead-routes` | `wave-2/fix-whats-new-ipad-and-dead-routes.md` |
| 5 | B8a | `chore/dev-tooling-fixes` | `wave-2/chore-dev-tooling-fixes.md` |
| 6 | B8b | `chore/jest-sqlite-mock-cleanup` | `wave-2/chore-jest-sqlite-mock-cleanup.md` |
| 7 | B9 | `chore/finish-accepted-seams` | `wave-2/chore-finish-accepted-seams.md` |
| 8 | B10 | `chore/config-drop-microphone` | `wave-2/chore-config-drop-microphone.md` |
| 9 | B5 | `chore/deps-react-native-screens-4-30` | `wave-2/chore-deps-react-native-screens-4-30.md` |

The scheduled task `qariah-upstream-wave2-trigger` checks wave 1 each day. When all three wave-1 PRs
are merged, it posts each wave-2 branch that still merges cleanly into `upstream/develop`, and it
reports the others. If a wave-1 PR closes without a merge, it posts nothing and asks the owner.

## Notes

- Upstream `CONTRIBUTING.md` says "Do not include AI tool names or attributions in commit messages".
  These commits carry a `Co-Authored-By: Claude` trailer. Osman's own commits carry the same trailer
  (381 since 2026-09-01), so the rule is not enforced. Wave 1 is posted, and a change would need a
  force-push (hard rule #6).
- No branch had a device build of Bayaan. Each body says what downstream device evidence exists.
