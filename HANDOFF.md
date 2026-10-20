# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

> **Updated 2026-10-19.** The newest handoff is Sprint 47 (Pass C): [`planning/handoffs/handoff-sprint-47.md`](./planning/handoffs/handoff-sprint-47.md). Its PR [#628](https://github.com/omar-zarka/qariah-v2/pull/628) merged 2026-10-19 (`79511c29`), and the Arabic follow-up PR [#638](https://github.com/omar-zarka/qariah-v2/pull/638) merged the same day (`c8821263`). The Sprint 46 handoff (`planning/handoffs/handoff-sprint-46.md`) is on `qariah-main` (PR [#617](https://github.com/omar-zarka/qariah-v2/pull/617), merged 2026-10-18). Sprint 43's handoff (`planning/handoffs/handoff-sprint-43.md`) is only on the PR [#284](https://github.com/omar-zarka/qariah-v2/pull/284) branch, which is OPEN and CONFLICTING. The daily auto-sprints record their closes in `planning/ACTIVE_SPRINTS.md` and `planning/auto-sprints/`. For the production state, read "Last updated" in `CLAUDE.md` first.

### Deferred to the next sprint (carryover — primary scope input)

> **Updated 2026-10-19 (Sprint 47 close).** The full pickup list, with the owner items, is "Deferred to Sprint 48" in [`planning/handoffs/handoff-sprint-47.md`](./planning/handoffs/handoff-sprint-47.md). Remove an item here when a sprint closes it.

- **Owner first (GATE 2 of Sprint 47):** test the Pass C betas; decide #306 (the reciter header counts) and the "USA" fix in the live catalog; get the native-speaker review of #308 (Samia Mubarak's Arabic, `ui-strings.csv` rows 300–306, the native strings).
- **New debt, Bucket A:** #302 (the audit-log append race in `scripts/catalog-r2-mutate.mjs`), #303 (`data/countryCollections.ts` opens MMKV at import), #307 (a render test for the `PlayerContent` #295 wiring), #314 (on the first launch on an Arabic iPhone, the Listen tab rows start one card off and the country row is empty).
- **Arabic follow-ups:** #301 (ops-console fields for `name_arabic` / `bio_ar`, repository `qariah-ops-console`), #305 (native strings that stay English).
- **#300** — a 3 s wait on each widget tap on a stopped Android app (upstream code).
- **Toolchain remainder:** #291 (PARTIAL), #294 (the apple-targets patch).
- **Upstream candidates (owner first):** the Sprint 47 list in the handoff (adhkar gates, reader links, the i18n overlay seam, the `ar` widget strings, the analytics seam, the #285 and #295 fixes, the dead `useVerseActions.ts`), plus `planning/upstream-drafts/sprint-45/` and the Sprint 46 candidates. Nothing was posted.
- **Owner request 2026-10-18 — Listen tab and notifications** (proposal and owner decisions: `planning/listen-tab-notifications-proposal-2026-10-18.md`): (1) remove "Trending This Week" (`homeRowConfig` `enabled: false`; stop `publish-trending.yml`); (2) "Newly Added" shows one item for each new recitation (needs `added_at` on each `surah_metadata` entry: ops-console stamp, R2 history backfill, `DATA_VERSION` bump; owner picks a 30-day window or the newest N); (3) Phase 1 local notifications: "a new recitation from a reciter you follow" and "a new recitation" as separate toggles on a new Notifications settings page; upstream RFC first; measure D1/D7/D28, opt-in and open rates, with a PostHog holdout.
- **Possible English catalog typos (Pass C finding 5, owner content decision):** 'Rogayah Sulang' (Sulong?), "A'tii Qah" (A'tiiqah?), slug 'abeeer', bios 'Haftiha', 'Ijazaaat'; Faridah Mat Saman titles 8 vs 9; the 1920s bios cite 'Egyptian Quran Radio' (founded 1964).
- **TECH_DEBT #233** — retire `release/3.2.0-pre-sdk56` only after a `qariah-main` build is in production on both stores.
- **#287, #288, #290, #298, #299**; **#516 share links**; **#245, #247, #248, #249** — unchanged (see `planning/handoffs/handoff-sprint-47.md`).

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
