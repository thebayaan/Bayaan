# Handoff — Hotfix 2026-06-04 (Android reciter-profile single-tab skeleton hang)

**Headline:** A whole-catalog Android bug — reciter profiles rendered the header but hung forever on the surah-list skeleton — was found via user report on a Pixel 3, root-caused, fixed (PR [#48](https://github.com/omar-zarka/qariah-v2/pull/48), squash-merged `cae7bb0`), and shipped to **public beta on both platforms as `3.1.8 (1261)`**. Not a numbered sprint.

## What landed

- **PR [#48](https://github.com/omar-zarka/qariah-v2/pull/48)** — `fix(reciter-profile): restore Android single-tab skeleton-gate fallback`. 1 file, +22 lines. Merged to `qariah-main` at `cae7bb0`. CI green (branding-conformance + claude-review + EAS bundle).
- Restored a Qariah `useEffect` in `components/reciter-profile/ReciterProfile.tsx` that dismisses the surah-pager skeleton gate synchronously when `tabs.length <= 1`. Carries a "DO NOT DROP on upstream-absorption" comment.
- `scripts/android-upload-play.sh` — adaptive `changesNotSentForReview` commit (Google flipped the requirement again; see standing rules).
- Docs: DIVERGENCE_LEDGER ("2026-06-04 — Hotfix" section), TECH_DEBT #114/#115, CLAUDE.md "Last updated" entry, ACTIVE_SPRINTS Closed row.

## Root cause (one paragraph)

The surah pager is hidden behind `neighborsReady`, set true only when the horizontal pager's `onContentSizeChange` fires. On Android a single-tab pager is `opacity:0` AND non-scrollable (content width == viewport width exactly), and the native `ScrollView` skips `onContentSizeChange` for that case → the gate never lifts → skeleton forever. The fallback `useEffect` (added Sprint 21) was silently dropped in **Sprint 24's wholesale upstream-take of `ReciterProfile.tsx`** (recurrence of Sprint 24 standing rule #4). Upstream Bayaan never hits it (`userUploads:true` → ≥2 tabs); iOS never hits it (UIScrollView always fires the callback). It shipped unnoticed because Android boot-gates only checked splash/Listen-tab, never a reciter profile.

## Distribution status

| Platform | Build | Channel | ID | Notes |
|---|---|---|---|---|
| iOS | `3.1.8 (1261)` | TestFlight public beta (`com.qariah.app`, PB icon, prelive) | Delivery UUID `2e5032e4-b78b-477d-8b35-20a54645575e` | archive `Qariah-public-beta-3.1.8-1261.xcarchive` |
| Android | `3.1.8 (1261)` | Play **beta** track (`com.qariah.app`, prelive) | Edit id `13342056276169551260` | committed + **auto-sent for review** (no manual Console step) |
| Android (sideload) | `3.1.8 (1261)` | direct APK for testers | `/tmp/qariah-3.1.8-1261-pubbeta.apk` | signed upload key; uninstall Play version first |

Boot-gate: reciter profile re-verified on the **1261 release APK** on Pixel 3 (`8BNX1CU9Z`) — Bara'a Mahfouz + A'tii Qah Suhaimi surah lists render. `tsc` clean.

## Audit result (Sprint 24 absorption sweep)

The single-tab `useEffect` was the **only** still-missing Qariah divergence from Sprint 24's `ReciterProfile.tsx` absorption. Confirmed present in HEAD: RFC-013 `initialPlayerVerseKey`, `userUploads` gate, catalog-version polling, in-app rating, `useMushafFontMgr`. "Qariah Curated" → `branding.appName` was a refactor (not a loss).

## Deferred / follow-ups

- **TECH_DEBT #114 (HIGH, Bucket B):** add "open a reciter profile, assert surah list renders" to the Android release path of `qariah-boot-gate-verify`. This class is invisible to splash/Listen-tab checks and to all iOS verification.
- **TECH_DEBT #115 (Bucket C):** `ReciterProfile.tsx` is a confirmed S24-rule-#4 recurrence site — re-verify the single-tab `useEffect` after any future absorption touching it.
- Everything deferred to Sprint 30 from S29 still stands (TECH_DEBT #93/#105 RFCs, #296–#299 absorption, Tier-2 re-ping, S28 asset-gating prod go-live, standing carryovers).

## New standing rules

1. **A debug build on a low-RAM device can mask a real bug as "slowness" — verify on release before concluding "env, not code."** (Inverse of hard-rule #15.) A *hang* (not jank) on a debug build warrants a release repro before dismissal. The release repro is what turned a "your debug build is slow" non-finding into a shipping-bug fix.
2. **Android boot-gate must open a reciter profile** (TECH_DEBT #114).
3. **`ReciterProfile.tsx` is an S24-rule-#4 recurrence site** (TECH_DEBT #115).
4. **Play `changesNotSentForReview` is app/track-state dependent — commit adaptively.** S29 required `=true`; 2026-06-04 (this app/beta) rejected it (auto-sends for review). `android-upload-play.sh` now tries without, falls back to with.
