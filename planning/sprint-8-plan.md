# Sprint 8 — Post-launch validation + observability + lint hardening

**Goal:** Flip TestFlight 3.1.0 (815) from "shipped" to "monitored" — validate on real device, build out PostHog dashboards, wire Sentry alerts, prove crash-symbolication path end-to-end. Apply Q2 divergence audit follow-ups. Add a silent-bug-class lint rule.

**Worktree:** `~/claude/qariah-v2-sprint-8` off `qariah-main`.
**Branch:** `sprint-8-qariah-post-launch-validation`.
**Sprint type:** small + focused. 1–2 work-days. Mostly UI work in PostHog/Sentry consoles + governance follow-ups + one targeted code change. No major feature work.

**Pre-conditions verified at kickoff:**
- ✅ `git fetch upstream` clean — no new `upstream/develop` commits since Sprint 7 close.
- ✅ Divergence ledger: no blockers for scope; only S8.5 (ESLint rule) requires upstream-first treatment.
- ✅ Sprint 7 post-close infrastructure landed (`scripts/ios-archive.sh` API-key auth + Xcode-standard archive path; `verify-version-sync.js`; ReciterImage prop-drop fix).
- ✅ TestFlight build 815 carrying ReciterImage fix is processed and available to internal admin testers.
- 📋 Current commit count: 820 (will keep moving). Native `Info.plist` + `build.gradle` at 815 — `verify-version-sync.js` will fail-fast and require sed-patch on next archive cycle (intentional; that's the design).

---

## Stories

### S8.1 — Real-device validation of build 815

**Why:** TestFlight 815 carries the ReciterImage fix. Sprint 7 post-close validated on Android emulator only; iOS real-device path is unproven for both the photo fix AND the analytics/crash wiring. This is the moment that flips `EXPO_PUBLIC_POSTHOG_API_KEY` + `EXPO_PUBLIC_SENTRY_DSN` from "wired but no events" to "live with real events from a real install."

**Tasks:**
1. Install build 815 on a personal iPhone via TestFlight (internal admin invite already sent).
2. Cold-launch the app. Navigate to a reciter's profile. Verify R2 photo renders (proves the prop-drop fix shipped correctly).
3. Tap through 3-4 reciters with different narrations. Trigger a few `screen_viewed` events.
4. Start playback on one reciter. Let it play for 30+ seconds. Triggers `playback_started` + `meaningful_listen`.
5. Open PostHog UI → Live Events feed. Confirm events arriving with correct properties (user is anonymous; install is fresh — `$device_id`, app version `3.1.0 (815)`).
6. Open Sentry UI. Confirm "Waiting for this project's first error" indicator is still showing (we'll trigger the first error in S8.3).

**Acceptance:**
- R2 photos visible end-to-end on real iOS hardware.
- ≥10 PostHog events captured under build `3.1.0 (815)` filter, including `screen_viewed`, `playback_started`, `meaningful_listen`.

**Effort:** 30 min user-action.

---

### S8.2 — PostHog dashboards build-out

**Why:** `planning/posthog-dashboards.md` has 3 dashboards × 16 insights spec'd; nothing built yet. Without dashboards we can't actually monitor adoption / engagement / retention.

**Tasks:**
1. Open PostHog UI → Dashboards.
2. Per `planning/posthog-dashboards.md`, create 3 dashboards in order:
   - **Adoption** — daily/weekly active users, install-by-cohort, version distribution
   - **Engagement** — session length, recitation starts, meaningful listens, reciter discovery funnel
   - **Retention** — D1/D7/D30 retention curves, lifecycle (new/returning/dormant/resurrected), churn signals
3. For each insight: drag in the event from the spec, set the filter, choose viz type, add to the dashboard.
4. Save filters as PostHog "Cohorts" where the spec calls for them (e.g., "Internal admins" cohort using `$device_id` allowlist).
5. Pin all 3 dashboards to the workspace home.

**Acceptance:**
- 3 dashboards exist in PostHog with all 16 insights from the spec.
- Each loads without error against current event volume (low — only build 812 + 815 events for now).

**Effort:** 2–3 hours (mostly UI clicking).

---

### S8.3 — Sentry alerts + synthetic crash test

**Why:** Sentry is wired and source-maps uploaded with build 815, but no alerts configured + no proven end-to-end crash symbolication. `planning/sentry-setup.md` Steps 2 + 3 cover this.

**Tasks:**
1. **Alerts (planning/sentry-setup.md Step 2):**
   - Issue alert: any new error in production, immediate notify (email).
   - Issue alert: error frequency >5/min, escalation.
   - Performance alert (optional): JS bundle init >3s on cold-start, p95 across users.
2. **Synthetic crash test (Step 3):**
   - Add a developer-only "Crash test" button somewhere unobtrusive (e.g., 5-tap secret on the Settings → About row, or behind a `__DEV__` check + a feature flag, or just a one-shot button hidden behind `branding.flags.devMenu`).
   - On tap: `Sentry.captureException(new Error('Sprint 8 synthetic crash test'))`. Don't actually crash the app — just send an exception.
   - Trigger the button on the build 815 install.
   - Open Sentry UI → Issues. Confirm:
     - Event arrives within 60s.
     - Stack frames are SYMBOLICATED (function names visible, not raw addresses) → proves source-map upload worked end-to-end.
     - Apple "Upload Symbols Failed" warnings for React/RND/hermesvm don't affect the JS frames (TECH_DEBT #34's blast radius is RN-internal native code only).
     - Release tag = `qariah-3.1.0+815` or however the plugin tags it.
   - "Waiting for this project's first error" indicator clears.
3. **Decision: keep or remove the test button.** Recommendation: KEEP behind `__DEV__ || branding.flags.devMenu`, document as "synthetic crash trigger" in the setup doc. Future sprints can call it after major changes to re-validate the crash path without writing new code.

**Acceptance:**
- 3 alerts configured in Sentry UI.
- 1 synthetic exception lands in Sentry, fully symbolicated, tagged with release version.
- Sentry "first error" indicator cleared.

**Effort:** ~1.5 hours (1 hr alert config + crash button code; 30 min triggering + UI verification).

---

### S8.4 — Q2 divergence audit follow-ups

**Why:** Sprint 7's quarterly audit (`planning/divergence-audit-2026-Q2.md`) produced 3 status corrections + 4 new upstream-PR candidates. Sprint 7 deferred application to Sprint 8.

**Tasks:**
1. Read `planning/divergence-audit-2026-Q2.md`. Apply the 3 status corrections to `DIVERGENCE_LEDGER.md`.
2. For each of the 4 new upstream-PR candidates: draft + open as a goodwill PR against `thebayaan/Bayaan`. Use the same pattern as Sprint 6's #239/#240/#241 (small, focused, behavior-preserving).
3. Update `TECH_DEBT.md` "Multi-tenant refactors due upstream" section with the new PR numbers.

**Acceptance:**
- 3 status corrections in `DIVERGENCE_LEDGER.md`.
- 4 new PRs open against `thebayaan/Bayaan`, all CI-green.
- `TECH_DEBT.md` rows added for tracking.

**Effort:** 3–4 hours. Can dispatch as a foreground or background agent (single agent, sequential). Or do them one PR at a time foreground.

---

### S8.5 — ESLint `no-unused-prop-types` rule

**Why:** TECH_DEBT #31 (the ReciterImage prop-drop bug) was a silent bug — TypeScript happily allowed the prop to be declared and never destructured. ESLint's `eslint-plugin-react` has a rule (`react/no-unused-prop-types`) that catches this exact pattern. Closing the silent-bug class.

**Tasks:**
1. Inspect current `.eslintrc.cjs` (inherited from Bayaan). Note: this is a SHARED file — changes must be upstream-able.
2. Run `upstream-first-refactor-check`: enabling a recommended-but-disabled rule is multi-tenant-friendly (Bayaan benefits from the same hardening).
3. Enable `react/no-unused-prop-types: 'error'` (or `'warn'` if there are too many existing findings).
4. Run `npm run lint`. Note any findings.
5. Fix findings if small (<10 sites). If many findings, set rule to `'warn'` initially + file follow-up TECH_DEBT row to flip to `'error'` after triage.
6. Open upstream PR: `chore(eslint): enable react/no-unused-prop-types`. Reference TECH_DEBT #31 + Bayaan PR #244 in the PR description as motivation.
7. Add divergence-ledger row noting the lint config change pending upstream merge.

**Acceptance:**
- Rule enabled in `.eslintrc.cjs`.
- `npm run lint` passes (or has documented warnings with follow-up TECH_DEBT row).
- Upstream PR open against `thebayaan/Bayaan`.

**Effort:** 1.5–2 hours unless lint finds many bugs (then bigger).

---

### S8.6 (stretch) — Validate new ios-archive.sh CLI flow

**Why:** Sprint 7 post-close added API-key auth + Xcode-standard archive path (TECH_DEBT #32 + #33 RESOLVED in commit `030b635`). Smoke-tested in isolation but not full-cycle yet. Re-archiving validates the infrastructure works before we depend on it.

**Tasks:**
1. Re-sync `Info.plist` + `build.gradle` to current build number via `verify-version-sync.js` (it'll suggest sed commands).
2. Commit the version sync.
3. Run `bash scripts/ios-archive.sh --upload`. End-to-end CLI: archive → export → altool upload. No Organizer GUI fallback.
4. Verify TestFlight processes the new build. Verify it appears in Xcode Organizer (validates #33).
5. Mark TECH_DEBT #32 + #33 as "verified end-to-end" (they're already marked RESOLVED; this just adds the validation note).

**Acceptance:** A new build (whatever count is at run time, e.g., 821) lands in TestFlight via CLI without GUI intervention.

**Effort:** ~30 min if the path works. If it surfaces a new issue, that becomes follow-up TECH_DEBT and the story gets dropped from this sprint.

**Drop criteria:** Skip if Sprint 8's foreground time is consumed by S8.4 PR-review back-and-forth or unexpected lint findings.

---

## Sprint 8 boot-gate (close-out)

Standard for every sprint per `qariah-post-sprint`:
- `npx expo export --platform ios|android` GREEN both.
- `tsc --noEmit` clean (Sprint 6 achievement preserved through S7 + post-close; must continue).
- Branding-conformance lint GREEN.
- `npm run lint` GREEN (or with documented warnings if S8.5 surfaced many findings).
- iOS device launch: re-validated via S8.1 — TestFlight 815 install on real iPhone.
- Android device launch: NOT re-required (Sprint 7 post-close emulator verification still recent; only ~1 week stale by S8 close). If Sprint 8 makes any code change beyond S8.5's lint config, re-run on emulator.

---

## Divergences planned

| Story | Divergence | Upstream-able? | Path |
|---|---|---|---|
| S8.1 | none (validation) | n/a | n/a |
| S8.2 | none (PostHog UI only) | n/a | n/a |
| S8.3 | dev-only crash test button + Sentry alerts (UI) | ⚠️ Partial — crash test button is a useful seam, could PR upstream as a hidden dev-menu item | Local-first; consider upstream PR if pattern is generic |
| S8.4 | 4 new upstream PRs | ✅ Yes (whole point) | PR upstream first, no Qariah local change |
| S8.5 | `.eslintrc.cjs` rule enable | ✅ Yes | Local + concurrent upstream PR |
| S8.6 (stretch) | none (re-validates Sprint 7 post-close infra) | n/a | n/a |

---

## Sprint 8 capacity

**Estimated:** 1.5–2 work-days for S8.1–S8.5. +30 min for S8.6 stretch.

**Risk hotspots:**
- **S8.1** depends on iPhone availability + TestFlight processing latency. Apple processing usually <30 min from upload but can be hours. Build 815 should already be processed (>24 hr since upload).
- **S8.2** assumes `planning/posthog-dashboards.md` spec is buildable as-is in the current PostHog UI. If PostHog UI has changed shape since the spec was written (Q2 audit hasn't validated), some insights may need spec adjustments. Mitigation: build dashboards 1 + 2 first; reassess spec for #3 (retention) which has the most edge cases.
- **S8.3 synthetic crash test** assumes the Sentry React Native plugin's source-map upload fired correctly during the build 815 archive. If it didn't (which we wouldn't know until we trigger an exception and look at frames), we'd see raw addresses for JS too — which would mean re-archiving with a `SENTRY_LOG_LEVEL=debug` to diagnose. Time hit: +1 hour.
- **S8.5 lint findings** — could find anywhere from 0 to 20+ silent prop-type bugs. If >10, downgrade rule to `'warn'` and triage in a separate TECH_DEBT row.
- **S8.4 PRs** — 4 separate upstream PRs is more maintenance overhead than usual. Single agent dispatch handles it cleanly; foreground option also fine.

---

## Out of scope (explicitly)

- **External TestFlight invite list / actual external testers** — separate decision; tracked as Sprint 7 deferred follow-up.
- **Play Store internal track upload** — preserved for v1 patch capability per Sprint 7 user decision; AAB sits ready.
- **App Store Connect listing UI paste-in** — user pace; copy ready at `planning/app-store-listing.md`.
- **Bio CSV ingestion** — gated on filled CSV returning from offline drafting.
- **F path decision (v1 keystore)** — independent network handoff; not Sprint 8 scope.
- **TECH_DEBT #34 (RN dSYM gap)** — deferred with rationale; only revisit if we see an unreadable RN-internal crash.
- **Phone screenshots for store listings** — separate session.
- **iOS rebuild as a non-stretch goal** — Sprint 8 doesn't strictly require a new build. S8.1 validates the existing 815. S8.6 (stretch) re-archives only to validate the new CLI infrastructure.

---

## Critical files to modify (summary index)

**Code:**
- `app/...` or `components/Settings/...` (TBD location of dev-only crash test button) — S8.3
- `.eslintrc.cjs` — S8.5
- Possibly some component files with unused props — S8.5 fixes (TBD count)

**Docs / governance:**
- `DIVERGENCE_LEDGER.md` — S8.4 status corrections + S8.5 row
- `TECH_DEBT.md` — S8.4 multi-tenant section + S8.5 follow-up if warnings
- `planning/sentry-setup.md` — update with the synthetic crash test button location/pattern
- `planning/sprint-8-plan.md` — this file
- `planning/retro-sprint-8.md` (NEW, at sprint close)
- `planning/handoffs/handoff-sprint-8.md` (NEW, at sprint close)

**Memory:**
- `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/project_sprint_state.md` — Sprint 8 entry on kickoff + close

**Upstream PRs (against `thebayaan/Bayaan`):**
- 4 PRs from S8.4 (Q2 audit candidates)
- 1 PR from S8.5 (ESLint rule)
- Optionally: 1 PR from S8.3 if the dev-menu crash-test pattern is upstream-able
