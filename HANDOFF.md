# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

> **Updated 2026-10-18.** The newest handoff is Sprint 46 (Pass B): [`planning/handoffs/handoff-sprint-46.md`](./planning/handoffs/handoff-sprint-46.md). It reaches `qariah-main` with the Sprint 46 PR (see `planning/ACTIVE_SPRINTS.md`). Sprint 43's handoff (`planning/handoffs/handoff-sprint-43.md`) is only on the PR [#284](https://github.com/omar-zarka/qariah-v2/pull/284) branch, which is OPEN and CONFLICTING. The daily auto-sprints record their closes in `planning/ACTIVE_SPRINTS.md` and `planning/auto-sprints/`. For the production state, read "Last updated" in `CLAUDE.md` first.

### Deferred to the next sprint (carryover — primary scope input)

> **Updated 2026-10-18 (Sprint 46 close).** The full pickup list, with the owner items, is "Deferred to Sprint 47" in [`planning/handoffs/handoff-sprint-46.md`](./planning/handoffs/handoff-sprint-46.md). Remove an item here when a sprint closes it.

- **O3 (owner) → the iOS Pass B beta** — create the App IDs `com.qariah.app.widget` and `com.qariah.app.beta.widget` with the App Group `group.com.qariah.app`, then run the iOS beta archive from `sprint-46-qariah-pass-b`.
- **TECH_DEBT #242 = Pass C** — Expo SDK 57 + Arabic UI, after the Pass B PR merges and its beta is healthy; O8 (Arabic reciter names, a native-speaker review) before the Pass C beta. At Pass C, replace `data/rewayatArabic.ts` with upstream i18n and move Qariah copy edits to an English locale overlay (`planning/simplify-divergence-review-2026-10-12.md` §3b). Pass C retires the temporary `CarTemplateBuilder.swift` fix.
- **The link and reader set (Bucket A):** TECH_DEBT #281, #282, #283 (the widgets make them frequent); then #285, #284, #295.
- **Toolchain debt:** #291, #292, #293 (check Sentry for Android source maps), #294.
- **TECH_DEBT #233** — retire `release/3.2.0-pre-sdk56` only after a `qariah-main` build is in production on both stores.
- **Upstream drafts (owner first)** — `planning/upstream-drafts/sprint-45/`, plus the Sprint 46 candidates listed in the handoff.
- **#516 share links**, **#245**, **#247, #248, #249** — unchanged from Sprint 45 (see `planning/handoffs/handoff-sprint-45.md`).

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
