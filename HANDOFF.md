# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

> **Updated 2026-10-20.** The newest handoff is Sprint 48 (Listen tab: new recitations, and Phase 1 local notifications): [`planning/handoffs/handoff-sprint-48.md`](./planning/handoffs/handoff-sprint-48.md). Its PR [#653](https://github.com/omar-zarka/qariah-v2/pull/653) MERGED 2026-10-20 (`6f3c620b`); the ops console change qariah-ops-console#20 is merged and deployed. The Sprint 47 handoff (`planning/handoffs/handoff-sprint-47.md`) is on `qariah-main`. Sprint 43's PR #284 was closed unmerged (owner, 2026-10-20). For the production state, read "Last updated" in `CLAUDE.md` first.

### Deferred to the next sprint (carryover — primary scope input)

> **Updated 2026-10-20 (Sprint 48 close).** The full pickup list, with the owner items, is "Deferred to Sprint 49" in [`planning/handoffs/handoff-sprint-48.md`](./planning/handoffs/handoff-sprint-48.md). Remove an item here when a sprint closes it.

- **Owner first (GATE 2 of Sprint 48):** PR #653 merged, qariah-ops-console#20 merged and deployed, NTF-06 accepted (2026-10-20). Still open: test the 3358 betas (owner cases in the handoff); decide the Arabic rows 313–360, the release version, the RFC-023 questions; onboard the test iPhone and allow notifications for the overnight background check (#324).
- **Bucket A:** #318, #320, #321, #322, #323, #326, #330 (`TECH_DEBT.md` → "Sprint 48 additions").
- **Still owed from Sprint 47:** #308 (the native-speaker review), #300, #305, #291, #294, the upstream candidates.
- **Later:** #325, #327, #328, #329, #315, #316, #309; server push (Phase 2) only if Phase 1 moves retention; #516 share links; the tester requests #531, #532, #535, #555, #557; #233 after a `qariah-main` production release.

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
