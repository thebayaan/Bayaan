# Sprint 9 — Upstream sync absorption + lint hardening + tooling polish

**Theme:** Pure debt paydown after 9 of 10 outstanding upstream PRs landed in `thebayaan/Bayaan` between Sprint 8 close (2026-05-07) and Sprint 9 kickoff (2026-05-09).

**Worktree:** `~/claude/qariah-v2-sprint-9` on branch `sprint-9-qariah-debt-paydown` from `qariah-main`.

---

## Goal (one sentence)

Absorb the 20 upstream commits sitting on `develop`, mark every resolved divergence ledger / TECH_DEBT row, dedupe the inherited 236 ESLint findings (TECH_DEBT #35), refresh the Android boot-gate, and ship the `verify-version-sync.js --fix` flag (TECH_DEBT #39) — both locally and as an upstream goodwill PR.

## Stories

| # | Story | Acceptance | Effort |
|---|---|---|---|
| **S9.1** | Upstream sync (`upstream/develop` → `qariah-main`); resolve conflicts; validate boot-gate iOS + Android; push | 11 conflict files resolved without behavior loss; tsc clean; expo export green both platforms; branding-lint green | 2–3 hr |
| **S9.2** | DIVERGENCE_LEDGER + TECH_DEBT cleanup post-sync; mark resolved rows; bonus consumer-call-site idiom normalization | 7 ledger rows status-flipped to Resolved 9; 7 TECH_DEBT rows flipped to Merged Sprint 9 (S9.1); 3 require()-style branding imports normalized | 30 min |
| **S9.3** | TECH_DEBT #35 ESLint `react/no-unused-prop-types` triage | 236 findings reduced to ≤ 50; ≥ 1 real-bug-class fix; rule still at `'warn'` | ½ – 1 day |
| **S9.4** | Android device boot-gate refresh on `qariah_pixel_7` emulator | Build green; install green; launch past splash; visual screenshot evidence | 30 min |
| **S9.5** | `verify-version-sync.js --fix` auto-sed flag | Drift detected → `--fix` applies to working tree → re-verify clean → exit 0; wired into `scripts/ios-archive.sh` | 30 min |
| **S9.6** | Upstream PR for `verify-version-sync.js` (and any bonus PRs) | PR opened against `thebayaan/Bayaan`; passes upstream CI | 1 hr |
| **S9.7** | Boot-gate iOS + Android + retro + handoff | All deliverables committed; branding lint green; merge to qariah-main; push | ½ day |

## Divergences planned

None new. Sprint 9 is **pure subtraction** — the centerpiece is removing rows from `DIVERGENCE_LEDGER.md` (status-flips to Resolved) and from `TECH_DEBT.md` (Merged status). Bonus row #42 added to TECH_DEBT for the `react/no-unused-prop-types` rule (its merger is itself an absorbed upstream PR).

## Upstream PRs planned

1. **PR #251** — `chore: add verify-version-sync.js pre-archive guard (with --fix flag)`. Filed.
2. **PR #252** *(bonus, discovered during S9.3)* — `fix: render FollowAlongBadge on Browse + Circular reciter cards`. Same drop-the-prop pattern as PR #244 (ReciterImage). Filed.

## Boot-gate verification plan

- `npx tsc --noEmit` — must be clean.
- `npx expo export --platform ios|android` — both must succeed.
- Branding-conformance lint — must be GREEN locally + on CI.
- Android: `qariah_pixel_7` emulator, `npm run android`, launch past splash, screenshot.
- iOS: `expo export` is sufficient as a smoke test for this debt-paydown sprint (no native code touched). Real-device install of TestFlight 827 carries-over to Sprint 10.

## Out of scope (explicitly)

- PostHog dashboard build-out (Sprint 10 candidate, user-paced).
- Sentry alerts UI (Sprint 10 candidate).
- App Store Connect listing UI paste-in (user task).
- TECH_DEBT #37 country values fill (user data entry).
- Bio CSV ingestion (depends on user CSV completion).
- F path / v1 keystore handoff (external network blocker).
- Phone screenshots for stores.
- Real-device install of TestFlight 827 (user has confirmed in-progress, not Claude work).
- New TestFlight upload (no app-code changes warrant it; debt-paydown only).

## Risks

- **S9.1 conflict surface:** estimated medium; the 6 consumer call-site files we pre-aligned in pre-S6 sync should fast-forward cleanly. Resolved 11 files in practice.
- **S9.3 false-positive rate:** ~26 of the 41 non-Icons.tsx findings are RN `renderItem` patterns where the `index` field is unused. Real-bug-rate hard to predict pre-triage. Resolved by spot-checking the strongest candidates.
