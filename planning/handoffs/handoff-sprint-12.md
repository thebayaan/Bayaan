# Sprint 12 Handoff — 2026-05-13

## Cold-start bootstrap

```bash
cd ~/claude/qariah-v2
git checkout qariah-main && git pull
```

## What shipped

PR [#9](https://github.com/omar-zarka/qariah-v2/pull/9) — 7 user-feedback fixes (B1+B2+C1+C2+D1+D2+F4). Build 3.1.0 (926) on TestFlight.

See [retro-sprint-12.md](../retro-sprint-12.md) for full detail.

## Immediate next steps (Sprint 13)

1. **B3 RFC** — Write XF-NNN RFC for unified player with source-context label. File with Osman before implementing. This is a multi-player state issue: Mushaf player + reciter player can both be active, and the user has no way to navigate back to the Mushaf player after leaving the screen.
2. **F1 — Reciter labels system** — Add `disability?: string | null` to `Reciter` type (upstream PR); populate via CSV; add "Browse by Disability" home row. Note: `BrowseReciters.tsx` filter is not yet wired to filter by `country` — that gap needs closing before any new label dimension works end-to-end.
3. **Pending clarification from user:** F2 (user-editable playlists), F3 (browse by surah), F5 (alternate Mushaf font).
4. **Upstream PRs to chase:** #244 (ReciterImage imageUrl — 13d stale), #245 (tsx standardization — 6d).
5. **TECH_DEBT #43** real fix — SurahNameV4 typeface race. Replace `useFonts` fallback with sync `useSyncExternalStore` read of `mushafPreloadService.fontMgr`. Drop the `beforeSend` substring filter once fixed.
6. **TECH_DEBT #35 finish** — remaining 39 ESLint findings (26 RN renderItem false positives + 13 real-bug candidates).

## Open upstream PRs (4 total)

| PR | Description | Age |
|----|-------------|-----|
| [#244](https://github.com/thebayaan/Bayaan/pull/244) | ReciterImage: destructure + use `imageUrl` prop | 13d, no review |
| [#245](https://github.com/thebayaan/Bayaan/pull/245) | tsx over ts-node standardization | 6d |
| [#251](https://github.com/thebayaan/Bayaan/pull/251) | verify-version-sync --fix | Awaiting re-review |
| [#255](https://github.com/thebayaan/Bayaan/pull/255) | analytics: include reciter_name on playback events | Just opened |

## Feature flags added this sprint

| Flag | Value | Purpose |
|------|-------|---------|
| `qariahRecitationStyleFilter` | `false` | Hides Mojawwad/Molim/Murattal filter — Qariah doesn't use this taxonomy |
