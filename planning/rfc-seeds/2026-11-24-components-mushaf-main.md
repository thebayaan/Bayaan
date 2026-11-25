# RFC-NNN: A seam for `components/mushaf/main.tsx` (seed)

| Field    | Value                                                          |
| -------- | -------------------------------------------------------------- |
| Status   | Seed — a draft in the fork, not posted                         |
| Date     | 2026-11-24                                                       |
| Author   | the Upstream Steward (draft); a person signs it                 |

> This seed is fork-internal. Before it becomes an RFC, remove every fork reference below (ledger rows, dates of syncs, this note), give it the next free number, and follow the `qariah-rfc-author` skill.

## Summary

`components/mushaf/main.tsx` conflicted in 3 of the upstream syncs of the last 90 days (2026-11-02, 2026-11-16, 2026-11-24). The fork keeps its own lines in this file, and each sync resolves the same hunks again. This RFC proposes a configuration seam in Bayaan, so that a fork sets its values without a change to the shared file.

## Motivation

The divergence ledger records these rows for the file:

- `services/audio/ExpoAudioProvider.tsx` (+34/−16), `services/player/store/playerStore.ts` (+15/−4), `app/_layout.tsx` (+4 — upstream-able: ✅ Yes — lines 2–5 are upstream bugs; lin; status: **Upstream issues filed 2026-11-13** (owner approval): [thebayaan/Bayaan#510](ht
- `components/mushaf/main.tsx` — `useKeepAwake(undefined, {suppressDeactivateWarnings: true})`; `app/_layout.tsx` — both b — upstream-able: ✅ Yes — **upstream-PR candidate.** Bayaa; status: Shipped `3.1.8 (1282)`. #54 stays OPEN for the audio-survival half (POST_NOTIFIC
- `components/mushaf/constants.ts` `getMushafLayout()` phone-landscape branch + `components/mushaf/main.tsx` (`DKSpreadVie — upstream-able: ✅ Yes — inherited upstream code, upstrea; status: **Merged upstream 2026-11-16 as part 1 of [thebayaan/Bayaan#497](https://github.
- `components/mushaf/main.tsx` — pass `metrics.*` to `<QCFPage />` — upstream-able: ✅ Yes — the call site is byte-identical ; status: Superseded by upstream `699dccb5` (Pass C, Sprint 47); no upstream PR owed. TECH
- `components/mushaf/reading/ReadingPageView.tsx` + `components/mushaf/main.tsx` — upstream-able: ✅ Yes — the same code is upstream; status: Local-only
- `components/mushaf/qcf/QCFPage.tsx`, `components/mushaf/main.tsx`, `services/mushaf/QCFLayoutCacheService.ts` + its upst — upstream-able: ⚠️ Partial — `centerShortPages` and #272; status: Local-only. **Batch C2 (2026-10-24, MSH-S1):** the seven props, the optional `me
- `components/SurahsView.tsx`, `components/mushaf/main.tsx`, `components/player/v2/PlayerContent/QueueList.tsx`, `ControlB — upstream-able: ❌ No; status: Local-only
- `components/mushaf/main.tsx` (upstream; already a Qariah divergence) — upstream-able: ✅ Yes — Bayaan has the same pagers and t; status: Local-only
- `services/mushaf/readerRestoreGate.ts`, `hooks/useListenWaitsForReader.tsx` (NEW, Qariah); `app/(tabs)/(a.home)/index.ts — upstream-able: ✅ Yes — upstream restores the reader the; status: Merged upstream 2026-11-16 as RFC-023 step 5 ([thebayaan/Bayaan#491](https://git
- `components/mushaf/main.tsx` (Bayaan's file) — upstream-able: ✅ Yes; status: Local-only
- `components/mushaf/main.tsx` (Bayaan's file) — upstream-able: Later; status: Local-only
- `components/mushaf/reading/listStartIndex.ts` (NEW), `components/mushaf/reading/ContinuousListView.tsx` (prop `initialVe — upstream-able: Yes; status: Active
- `components/mushaf/constants.ts` (`@ai`: `READER_HEADER_FALLBACK_HEIGHT`, `readerHeaderBodyHeight()`, the phone-landscap — upstream-able: ✅ Yes — a generic bug fix; Bayaan has th; status: Local-only
- `components/mushaf/readerSideInsets.ts` (NEW, Qariah), `components/mushaf/main.tsx` (`@ai`: `direction: 'ltr'` on the ph — upstream-able: ⚠️ Partial — the helper is generic; the ; status: Local-only

Resolutions so far: three-way ×3.

Each conflict costs a three-way resolution and a verification beta. A seam removes the conflict for every fork.

## Decision

(Write the seam: the config key or the provider interface, with the TypeScript. Keep the upstream default equal to Bayaan's current behaviour.)

## Alternatives considered

- Keep the fork lines in the shared file (the current state): a conflict at each sync.
- Take upstream's file and drop the fork lines: the fork loses the behaviour the ledger rows describe.

## Consequences

- **Positive:** the file stays byte-identical to upstream in the fork.
- **Neutral:** Bayaan's behaviour does not change.
- **Negative / risks:** one more config key to document.

## How we'll know it worked

`git diff upstream/develop -- components/mushaf/main.tsx` is empty in the fork after the seam lands, and the file does not appear in the next seam report.
