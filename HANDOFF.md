# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

> **Updated 2026-11-08.** The newest handoff is Sprint 52 (Qariah on iPad): [`planning/handoffs/handoff-sprint-52.md`](./planning/handoffs/handoff-sprint-52.md). Its PR [#800](https://github.com/omar-zarka/qariah-v2/pull/800) merged 2026-11-08 (`890b5e89f`); the internal betas are 3.2.5 (4406) from `qariah-main` `971c500d1`. For the production state, read "Last updated" in `CLAUDE.md` first. The low-end Android close-out (Lite mode step 1, the background frame fix, the A10s device plan) has its own handoff: [`planning/handoffs/handoff-lowend-android-2026-11.md`](./planning/handoffs/handoff-lowend-android-2026-11.md) (PR [#790](https://github.com/omar-zarka/qariah-v2/pull/790)).

### Deferred to the next sprint (carryover — primary scope input)

> **Updated 2026-10-26 (Sprint 51 close).** The full list is "Deferred to Sprint 52" in [`planning/handoffs/handoff-sprint-51.md`](./planning/handoffs/handoff-sprint-51.md). Remove an item here when a sprint closes it.

- **Follow-along (owner, 2026-11-10):** [#845](https://github.com/omar-zarka/qariah-v2/issues/845) (a notification when a surah gets follow-along), [#846](https://github.com/omar-zarka/qariah-v2/issues/846) (a timing revision, so a phone fetches a corrected timing file; check it as a Bayaan seam first), [#847](https://github.com/omar-zarka/qariah-v2/issues/847) (the Listen row and a mark for each surah; a UX mock first). All three are owner-approved. The ops console starts to publish Hafs timings in late November with no app change; the plan is the Claude doc "Follow-along publishing plan" (https://claude.ai/artifact/8AZzs5ZiUgJ9LcrgkRSa3N).
- **Low-end Android (2026-11-07):** TECH_DEBT #395 (the RFC-023 upstream code after a public beta with Lite mode), #396, #398; Lite step 1b and step 2; widen Lite mode with `ram_gb` data. Full list: "Deferred" in the low-end handoff.
- **Owner first (GATE 2 of Sprint 51):** PR #700 merged 2026-10-28; the SEM-S3 prelive sign-in, then PR #699; merge Qariah/qariah-landingpage#8; approve the three upstream texts in `planning/upstream-drafts/`; ~~the #308 review pack~~ (no review: the owner released the Arabic as it is on 2026-11-25); the owner cases of 3.2.2 (3718).
- **Sprint 52 (Bucket B):** #192, #215, #216, #221, #196, #222, #154, #164, #247, #290, #347, #264, #266, #214, #279, #288, #352, #291, #80, #305, #325, #260; #341 (after 3718).
- **From Sprint 51:** #371 (iOS Control Center, native), #372, #373, #363–#370.
- **Carried:** #324, #300, #294, the upstream wave 3, server push only with retention data, #233 after a `qariah-main` production release.

## Cold-start bootstrap

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the previous sprint's worktree (if it merged)
PREV=N            # set to the previous sprint number
git worktree remove ../qariah-v2-sprint-$PREV 2>/dev/null || true
git branch -d sprint-$PREV-qariah-{descriptor} 2>/dev/null || true

# 3. Create a fresh worktree for the new sprint
NEXT=$((PREV+1))
git worktree add ../qariah-v2-sprint-$NEXT -b sprint-$NEXT-qariah-{descriptor} qariah-main

# 4. Cold-start dependencies
cd ../qariah-v2-sprint-$NEXT
cp ~/claude/qariah-v2/.env.local . 2>/dev/null || echo "Manual: write .env.local with CF_*, QF_*, etc."
npm install
# (postinstall auto-writes android/local.properties — Sprint 4 carry-over)
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then the latest `planning/handoffs/handoff-sprint-N.md` linked above, then the latest `planning/retro-sprint-N.md`.
>
> Run the `qariah-sprint-kickoff` skill once you and the user have agreed on Sprint N+1 scope.
