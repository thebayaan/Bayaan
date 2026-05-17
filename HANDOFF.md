# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

**Sprint 16 close (2026-05-15):** [`planning/handoffs/handoff-sprint-16.md`](./planning/handoffs/handoff-sprint-16.md)

**📌 Read this BEFORE the Sprint 16 handoff:** [`planning/handoffs/sprint-17-pickup.md`](./planning/handoffs/sprint-17-pickup.md) — off-sprint research brief from 2026-05-16 covering the cross-tenant QF content audit, Bayaan PR #262 (translation + tafsir provider seams), ADR-0005 (content-API auth, **Proposed — needs ratification**), `@quranjs/api/public` SDK POC verdict (RN-viable for User APIs only), and the RFC-009 → RFC-010 renumbering. Contains the suggested kickoff prompt for Sprint 17.

Previous handoffs (per-sprint archive):
- [Sprint 15 close (2026-05-15)](./planning/handoffs/handoff-sprint-15.md)
- [Sprint 14 close (2026-05-15)](./planning/handoffs/handoff-sprint-14.md)
- [Sprint 13 close (2026-05-14)](./planning/handoffs/handoff-sprint-13.md)
- [Sprint 12 close (2026-05-13)](./planning/handoffs/handoff-sprint-12.md)
- [Sprint 11 close (2026-05-13)](./planning/handoffs/handoff-sprint-11.md)
- [Sprint 10 close (2026-05-10)](./planning/handoffs/handoff-sprint-10.md)
- [Sprint 9 close (2026-05-09)](./planning/handoffs/handoff-sprint-9.md)
- [Sprint 8 close (2026-05-07)](./planning/handoffs/handoff-sprint-8.md)
- [Sprint 7 close (2026-05-07)](./planning/handoffs/handoff-sprint-7.md)
- [Sprint 6 close (2026-05-06)](./planning/handoffs/handoff-sprint-6.md)
- [Sprint 5 close (2026-05-06)](./planning/handoffs/handoff-sprint-5.md)

---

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
