# Sprint 12 Retrospective — 2026-05-13

**Type:** User-feedback sprint (non-kickoff-driven)
**Duration:** ~3 hr foreground (same-day open + close)
**Source:** WhatsApp audio notes + screenshots from a TestFlight 3.1.0 (872) walkthrough session (2026-05-12, 13 audio messages + 15 screenshots + 1 video)

## Headline

**7 user-reported issues fixed in a single PR ([#9](https://github.com/omar-zarka/qariah-v2/pull/9)) across 4 parallel worktree agents.** First sprint driven entirely by real-user feedback from an actual device walkthrough. Next build: 3.1.0 (926).

## Deliverables

| ID | Description | Type | Files |
|----|-------------|------|-------|
| B1 | Mini-player no longer blocks scroll in Browse All | Bug | `BrowseGrid.tsx`, `BrowseReciters.tsx` |
| B2 | Queue screen shows reciter name as subtitle | Bug | `QueueList.tsx`, `PlayerContent/index.tsx` |
| C1 | Recitation Styles filter hidden via `qariahRecitationStyleFilter` flag | Config | `featureFlags.ts`, `FilterModal.tsx`, `BrowseReciters.tsx`, `DIVERGENCE_LEDGER.md` |
| C2 | Reciter photos in queue track rows (was colored squares) | Bug | `TrackItem.tsx`, `QueueList.tsx` |
| D1 | All curated playlists now have 4–6 distinct reciters | Data | `data/systemPlaylists.ts` |
| D2 | Stories of the Prophets expanded 6 → 13 surahs | Data | `data/systemPlaylists.ts` |
| F4 | Mushaf page jump — tap page number → modal → navigate | Feature | `mushaf/main.tsx`, `mushaf/reading/ReadingPageView.tsx` |

## Deferred

| ID | Description | Reason |
|----|-------------|--------|
| B3 | Dual player RFC (Mushaf + reciter player unification) | Needs upstream Bayaan RFC; write in Sprint 13 |
| F1 | Reciter label system (country, disability, recitation type as browse rows) | Pattern is already extensible; needs `BrowseReciters.tsx` filter wiring + catalog data. Sprint 13 candidate. |
| F2 | User-editable playlists | Pending user clarification — may already be possible |
| F3 | Browse by Surah surface | Pending user clarification |
| F5 | Alternate Mushaf script/font | Pending user clarification |

## Process notes

- **Feedback format worked well.** WhatsApp audio + screenshots gave high-fidelity signal. Whisper transcription was fast and accurate enough.
- **4-agent parallel worktree pattern held up.** C1, D1+D2, B1+B2+C2, F4 ran concurrently in isolated worktrees. D1+D2/C1/B agents landed in the current worktree; F4 agent landed in its own worktree (`agent-af7734e0912638950`) and was cherry-picked in cleanly.
- **Sprint 11 merged while we were working.** `qariah-main` moved forward mid-session. A clean `git rebase qariah-main` absorbed the sprint-11 changes with zero conflicts before cherry-picking F4.
- **Upstream classification up front paid off.** Categorizing each issue as upstream/deviation/clean-split before implementing meant agents got clear guidance on whether to add feature flags vs. fix shared components vs. edit data files.
- **tsc ✅ clean on first run** — no regressions from any of the 4 parallel agents.
- **Branding conformance ✅ GREEN** — no new hardcoded brand strings in any changed file.

## Boot-gate

- iOS: `npm run ios` on iPhone 16 Pro sim — build green, launched past splash ✅
- Android: pending verification (adb reverse workaround applies per standing rule)
- `tsc --noEmit` ✅ zero real errors

## New TECH_DEBT rows

- **#49** — B3 dual player RFC (OPEN): Mushaf player and reciter player are separate UI contexts. After playing from Mushaf and navigating away, the user can't find or control the active track. Proposed fix: XF-NNN RFC for a unified player with source context label. Upstream Bayaan PR candidate.

## New standing rules

None this sprint. Existing rules (worktree isolation, adb reverse, no pkill during altool) all held.
