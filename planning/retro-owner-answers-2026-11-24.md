# Retro — the owner-answers session, 2026-11-24 to 2026-11-27

One interactive session (no sprint, no work order: it started before Graph v2 merged on
2026-11-26). The owner answered two "Owner replies" pages and two rounds of questions. Agents
acted on each answer the same day.

## Outcome

**DONE.** Every owner answer is acted on or recorded. Two fixes wait for the train:
#1143 (TECH_DEBT #216 and #255) and #1148 (the beta QuranReflect 401).

| What | Where |
|---|---|
| Auto-sprint takes every scoped bundle | #1125, #1132 |
| TECH_DEBT records of the owner answers | #1133, #1142, #1149 |
| Surah artwork from Qariah R2 (side session) | #1134 |
| Records, retired release branches (side session) | #1136, #1152, #1182 |
| Arabic ships with no native review; TECH_DEBT #427 Arabic | #1141, #1150 |
| AUTH-07 on QF prelive (TECH_DEBT #256 closed) | #1144 |
| Android 3.2.5 ramp: `androidMirror.day1` | #1147 (closes #1146) |
| The Scoper, opened again from `qariah-main` | #1151 (refs #758) |
| Drafts for the train | #1143, #1148 |
| Scoped issues for the auto-sprint | #1137 (follow along, no dash), #1138 (TECH_DEBT #414) |
| Issues closed | #521, #763, #1121, #1146 |
| Upstream (side session, owner OK) | thebayaan/Bayaan#562, #563, #564 |
| Store | the 8 English Play phone screenshots are live; iOS waits for the next iOS version |
| Owner items | the QF public-client email is in the Gmail drafts of tech@qariah.org |

## Verification

- **Tier 1** ran for each code PR (`node scripts/ci-local.mjs --pr`, then the GitHub checks on
  the head commit before each merge). One Jest worker crashed with SIGSEGV on #1148: the
  known Node 24.4.0 defect #833. The suite passed alone.
- **Tier 2 did not run in this session.** #1143 and #1148 are drafts with the label
  `remediation-drafted`, so the train runs the boot gate on both platforms before the merge.
  On 2026-11-26 the train held #1143: the test iPhone was offline (#1196).
- #1141, #1149 and #1150 change locale text or docs only, so no boot gate ran for them.
- **AUTH-07** ran against QF prelive with the QA test account (a direct SDK probe, no device):
  PASS. The probe also found the beta QuranReflect 401 (fixed in #1148, with a Jest test).
- **Regression suite:** no change owed. The new test is
  `services/auth/__tests__/sdkClient.baseUrls.test.ts`.

## Escaped defect

- **A beta build got 401 on every QuranReflect call.** `getQfSdk()` set no
  `quranReflectBaseUrl`, so a prelive token went to the production host. Found by the AUTH-07
  probe, not by a user. Test: `sdkClient.baseUrls.test.ts` (2 cases). Fix: #1148.

## What went wrong

1. **A merge commit carried conflict markers** (`4141cf47b`, #1143). A resolve script stopped
   on an assertion, but the next commands ran after `;`, so the commit and the push ran too.
   The fix commit was `33adff2de`. CI did not catch it: the PR checks skip a Markdown-only
   change. This is the second time a `;` chain went past a failing check (the first was
   2026-08-15, in CLAUDE.md). The lessons ledger records it as L-022, and its guard is #1203.
2. **TECH_DEBT.md conflicts.** #1143 conflicted with `qariah-main` three times and #1142 two
   times, because four agents and three records PRs changed TECH_DEBT.md on the same day.
   Auto-fix and the agents resolved each one by a merge (no rebase).
3. **The disk stopped the pipeline again** (lesson L-002; also L-005 for the offline iPhone). Free space fell to 6.4 GB on
   2026-11-26. The owner approved the deletes: 19 worktrees (about 35 GB), 4 Disk Janitor items
   from #1158 (14 GB), OrbStack (the owner removed it), and unused tools.
4. **A read-only inventory started a service.** `docker ps` started OrbStack and its three
   `restart: always` containers. They were stopped at once with `orbctl stop`. Nothing was lost.
5. **A loop over a string variable did nothing in zsh** (zsh does not split `$var` into
   words). Nothing was removed; an array fixed it. The memory already had this rule.

## Owner interventions

1 — the owner asked "What is this again" about the Scoper card: the card named the feature
but did not say what it does.

## Lessons

- Gate every commit on the check with `&&`. The guard #1203 makes CI fail on conflict markers
  (L-022).
- A decision card says in one sentence what the item is, when the owner last saw it more
  than a week ago.
- Before you inventory a stopped service, read its status with its own CLI
  (`orbctl status`), because a client command can start it.
