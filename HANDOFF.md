# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

> **Updated 2026-10-18.** The newest handoff is Sprint 46 (Pass B): [`planning/handoffs/handoff-sprint-46.md`](./planning/handoffs/handoff-sprint-46.md). It reached `qariah-main` with PR [#617](https://github.com/omar-zarka/qariah-v2/pull/617) (merged 2026-10-18). Sprint 43's handoff (`planning/handoffs/handoff-sprint-43.md`) is only on the PR [#284](https://github.com/omar-zarka/qariah-v2/pull/284) branch, which is OPEN and CONFLICTING. The daily auto-sprints record their closes in `planning/ACTIVE_SPRINTS.md` and `planning/auto-sprints/`. For the production state, read "Last updated" in `CLAUDE.md` first.

### Deferred to the next sprint (carryover — primary scope input)

> **Updated 2026-10-18 (Sprint 46 close).** The full pickup list, with the owner items, is "Deferred to Sprint 47" in [`planning/handoffs/handoff-sprint-46.md`](./planning/handoffs/handoff-sprint-46.md). Remove an item here when a sprint closes it.

- **TECH_DEBT #242 = Pass C** — Expo SDK 57 + Arabic UI, after the Pass B betas (Play internal vc2877, TestFlight 2881) are healthy. **Arabic copy: the owner accepted the draft in `planning/pass-c/arabic-review/` as the baseline (2026-10-18); O8 no longer blocks the Pass C beta.** Pass C findings from the review pack: (1) plan §6b names five verse-sheet files that do not exist, and `AuthContext.tsx` / `UserStateContext.tsx` have no alerts — re-inventory the Qariah strings at kickoff; (2) the sign-in, export and import errors show raw English technical text (`services/auth/qfOAuth.ts`) — section P of the pack proposes one Arabic message for each; (3) upstream's Arabic has only the 'one' and 'other' plural forms; Arabic needs six; (4) CLAUDE.md says `data/reciters-fallback.json` holds Qariah's catalog — it holds 224 Bayaan reciters; correct the doc; (5) possible English catalog typos: 'Rogayah Sulang' (Sulong?), "A'tii Qah" (A'tiiqah?), slug 'abeeer', bios 'Haftiha', 'Ijazaaat'; Faridah Mat Saman titles 8 vs 9; the 1920s bios cite 'Egyptian Quran Radio' (founded 1964). At Pass C, replace `data/rewayatArabic.ts` with upstream i18n and move Qariah copy edits to an English locale overlay (`planning/simplify-divergence-review-2026-10-12.md` §3b). Pass C retires the temporary `CarTemplateBuilder.swift` fix.
- **Owner request 2026-10-18 — Listen tab and notifications** (proposal and owner decisions: `planning/listen-tab-notifications-proposal-2026-10-18.md`): (1) remove "Trending This Week" (`homeRowConfig` `enabled: false`; stop `publish-trending.yml`); (2) "Newly Added" shows one item for each new recitation (needs `added_at` on each `surah_metadata` entry: ops-console stamp, R2 history backfill, `DATA_VERSION` bump; owner picks a 30-day window or the newest N); (3) Phase 1 local notifications: "a new recitation from a reciter you follow" and "a new recitation" as separate toggles on a new Notifications settings page (daily ayah out; Al-Kahf and the continue nudge to confirm); upstream RFC first; measure D1/D7/D28, opt-in and open rates, with a PostHog holdout. GATE 1 picks the order with Pass C.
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
