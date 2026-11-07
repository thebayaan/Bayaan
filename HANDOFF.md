# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

> **Updated 2026-11-07.** The newest handoff is the low-end Android work (Lite mode step 1, the background frame fix, the A10s device plan): [`planning/handoffs/handoff-lowend-android-2026-11.md`](./planning/handoffs/handoff-lowend-android-2026-11.md). The newest sprint handoff is still Sprint 51 (the release set): [`planning/handoffs/handoff-sprint-51.md`](./planning/handoffs/handoff-sprint-51.md); its PR [#700](https://github.com/omar-zarka/qariah-v2/pull/700) merged 2026-10-28. Sprint 52 is Bucket B of `planning/sprint-51-backlog-inventory.md` (§4.4), plus the pickup list of the low-end handoff. For the production state, read "Last updated" in `CLAUDE.md` first.

### Deferred to the next sprint (carryover — primary scope input)

> **Updated 2026-10-26 (Sprint 51 close).** The full list is "Deferred to Sprint 52" in [`planning/handoffs/handoff-sprint-51.md`](./planning/handoffs/handoff-sprint-51.md). Remove an item here when a sprint closes it.

- **Low-end Android (2026-11-07):** TECH_DEBT #395 (the RFC-023 upstream code after a public beta with Lite mode), #396, #398; Lite step 1b and step 2; widen Lite mode with `ram_gb` data. Full list: "Deferred" in the low-end handoff.
- **Owner first (GATE 2 of Sprint 51):** PR #700 merged 2026-10-28; the SEM-S3 prelive sign-in, then PR #699; merge Qariah/qariah-landingpage#8; approve the three upstream texts in `planning/upstream-drafts/`; the #308 review pack; the owner cases of 3.2.2 (3718).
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
