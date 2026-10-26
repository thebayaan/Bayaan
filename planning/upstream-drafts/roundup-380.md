# Draft: the final round-up comment on thebayaan/Bayaan#380

**Status:** a draft only. Nothing is posted. The owner approves the final text at GATE 2 of Sprint 51
(owner decision, 2026-10-25: "The round-up comment on thebayaan/Bayaan#380: final text at GATE 2").

This text comes from `planning/divergence-audit-2026-10-24/adversarial.md`, section B.0, with three changes:

- Item 3 (close #317) is gone. #317 stays open (owner decision, 2026-10-25).
- The "Next from us" paragraph follows the real state of wave 1 (#390 to #392 are posted).
- A new item asks about the local-notifications RFC.

## What Omar must do

- Read the text below. Reply "post it" (or give changes). An agent can post it on #380 from the owner account.
- Pick the variant of the last paragraph that is true on the day of the post (see "Check before you post").
- Note: the task `qariah-upstream-wave2-trigger` does **not** post this comment. Its instructions say "never post a
  comment", and it only runs `gh pr create`. The plan says "the wave-2 task posts it". That is not the case.
  Either the owner posts the comment, or the task instructions change first. This file does not change the task.

## Check before you post (read-only commands; each fact can change)

Every number below was checked on 2026-10-25 with `gh pr view <n> -R thebayaan/Bayaan` and `gh pr list`.

| Claim in the text | Checked state on 2026-10-25 | Command |
|---|---|---|
| #380 is open and has no review and no comment | OPEN, `MERGEABLE`, 0 reviews, 0 comments | `gh pr view 380 -R thebayaan/Bayaan --json state,reviews,comments` |
| #362 and #363 have approval | Both OPEN and `MERGEABLE`. Each has an `APPROVED` review from `osmansaeday` on 2026-10-16 (the `reviewDecision` field is empty on both) | `gh pr view 362 -R thebayaan/Bayaan --json reviews` |
| #381 has no answer | OPEN, 0 comments, last update 2026-10-17 | `gh issue view 381 -R thebayaan/Bayaan --json comments` |
| `feature/qf-integration` is not in `develop` | The branch exists and is 110 commits ahead of `develop` (`5a813e23`) | `git rev-list --count upstream/develop..upstream/feature/qf-integration` |
| `react-native-screens` 4.30.0 fixes the tab tap | 4.30.0 is on npm. `develop` pins `~4.29.0` (`package.json:134`). The upstream fix is software-mansion/react-native-screens#4862, merged 2026-10-12 | `npm view react-native-screens versions` |
| The microphone is declared and not used | `develop` has `NSMicrophoneUsageDescription` (`app.config.js:52`), and `['expo-audio', {enableBackgroundPlayback: true}]` (`app.config.js:181`) leaves the plugin default that adds `RECORD_AUDIO` | `git show upstream/develop:app.config.js` |
| The `removeFromQueue` follow-up was asked for on #315 | Review of 2026-10-05 on #315 (state APPROVED, with one follow-up on the race guard) | `gh pr view 315 -R thebayaan/Bayaan --json reviews` |
| Wave 1 is #390, #391, #392 | All three OPEN, no review, last update 2026-10-24 | `gh pr view 390 -R thebayaan/Bayaan --json state` |

Every PR number in the text exists in `gh pr list -R thebayaan/Bayaan --author omar-zarka --state all`
(#315, #362, #363, #380, #390, #391, #392; #381 is an issue by the same author).

**Open Qariah PRs upstream, now:** #317, #362, #363, #380, #390, #391, #392 = 7. The usual limit is about 6
(an open queue above that strains the maintainer's review time). The text says that new PRs wait. If #362 and
#363 merge before the post, the count drops to 5, and the sentence can stay.

## Draft text (post on #380)

> Hi Osman, one round-up so I don't ping several threads.
>
> 1. #380 (persisted stores keep their data after a failed storage read) is ready for a first look. It stops
>    data loss on full devices.
> 2. #362 and #363 have your approval. Can you merge them? For #362, tell me if you prefer to wait for
>    `feature/qf-integration`.
> 3. #381: a yes or no on each of the two questions is enough. If yes, I'll send the PRs one at a time, so
>    you never have more than one or two of them open.
> 4. `feature/qf-integration`: do you have a rough date for merging it into `develop`? We plan to adopt it.
> 5. Two small items you may prefer to do yourself: `react-native-screens` 4.30.0 fixes a dropped tab tap on
>    iOS 26.1+ (software-mansion/react-native-screens#4862), and `develop` still declares the microphone
>    (`NSMicrophoneUsageDescription` in `app.config.js`, and `RECORD_AUDIO` from the `expo-audio` plugin default)
>    though nothing records. I have a PR ready for each; tell me if you would rather make the change yourself.
> 6. A question, no PR yet: we run an opt-in notification engine in our fork that works only on the device (no
>    server, no push token). It posts at most one notice a day: new recitations from favorite reciters, a
>    Friday reminder, a "continue listening" reminder, and a note about a new release. The cost for Bayaan would
>    be two new Expo packages (`expo-background-task` and `expo-task-manager`) in every build. With one config
>    field undefined, Bayaan's behaviour would not change. Would you want a doc-only RFC for it first? If you
>    would rather not carry the two packages, say so and it stays in our fork.
>
> **Next from us** (variant A, while wave 1 is open): #390 (the `removeFromQueue` loading-state fix you asked
> for on #315), #391 (the Skia dispose crash fix) and #392 (the SurahItem selectors) are open. I'll hold the
> next ones until some of the open PRs merge.
>
> **Next from us** (variant B, after #390 to #392 merged): thank you for merging #390 to #392. Nine small PRs
> follow over the next days, in small groups. They are chores and fixes that I already run in the fork. I'll
> keep at most a few open at a time.

## Notes for the owner

- **Item 3 of the B.0 draft** (close #317) is removed. The text does not mention #317.
- **Item 3 of this text (#381).** B.0 said "I'll send two PRs, not six". The public issue #381 proposes one PR for
  each of six flags plus one catalog PR. This text matches the issue. It does not promise a number.
- **Item 6 (notifications) is a question only.** The RFC draft exists
  (`planning/upstream-drafts/sprint-48/rfc-023-local-notifications.md`) and is not posted. It uses the number 023,
  which the rotation-stage RFC draft also wants; whichever posts second takes 024. The RFC draft says the code
  PR follows after the shape is agreed. The two packages and the iOS `fetch` background mode of
  `expo-task-manager` are the real cost for Bayaan; the text names the packages and leaves the background mode
  to the RFC. If you prefer, add it here: "`expo-task-manager` also adds the iOS `fetch` background mode at
  prebuild".
- **The rotation-stage RFC** (`planning/upstream-drafts/rfc-rotation-stage.md`) is not in the round-up. Add one
  line if you want it announced: "A doc-only RFC for an iOS rotation stage in the Mushaf reader is ready; I'll
  post it if you want to look at it."
- **Wording rules checked:** the text has no fork file names, no sprint labels and no debt ids. The leak check
  passed on the quoted text alone (`bash scripts/rfc-leak-check.sh <scratch repo> HEAD <the quoted text>`:
  CLEAN, 2026-10-25).
