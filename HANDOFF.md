# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

> **Updated 2026-10-22.** The newest handoff is Sprint 50 (an agent drives the physical test iPhone): [`planning/handoffs/handoff-sprint-50.md`](./planning/handoffs/handoff-sprint-50.md). Its PR [#668](https://github.com/omar-zarka/qariah-v2/pull/668) MERGED 2026-10-23 (`6af73748`). Sprint 49 (the follow-along beta) never merges; its records PR #662 is a draft on hold. The Sprint 48 handoff (`planning/handoffs/handoff-sprint-48.md`) is on `qariah-main`. For the production state, read "Last updated" in `CLAUDE.md` first.

### Deferred to the next sprint (carryover — primary scope input)

> **Updated 2026-10-22 (Sprint 50 close).** The full pickup list, with the owner items, is "Deferred to Sprint 51" in [`planning/handoffs/handoff-sprint-50.md`](./planning/handoffs/handoff-sprint-50.md). Remove an item here when a sprint closes it.

- **Owner first (GATE 2 of Sprint 50):** #289 is on branch `qariah/289-beta-app-group` (the portal step is done, the data move passed on the iPhone); merge and deploy qariah-ops-console PR #21; test the 3490 betas (owner cases in the handoff).
- **Bucket A:** #340, #344, #351; #341 after the first beta release that moves the #289 data.
- **Still owed from Sprints 47–48:** #308 (the native-speaker review), #324 (the iOS background run), #300, #305, #291, #294, the upstream candidates.
- **Later:** #352 (driver speed), #339, #342, #343, #345–#350, #325, #327–#329, #309; server push (Phase 2) only if Phase 1 moves retention; #516 share links; the tester requests #531, #532, #535, #555, #557; #233 after a `qariah-main` production release.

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
