# Sprint 25 — Upstream maintenance + carryover cleanup

**Kickoff:** 2026-05-24
**Branch:** `sprint-25-qariah-upstream-chores-and-cleanup`
**Worktree:** `~/claude/qariah-v2-sprint-25/`
**Base:** `qariah-main` @ `73c93b2`
**Closing prior sprint:** Sprint 24 (PR #40 merged; prod TF `3.1.6 (986)` + AAB shipped 2026-05-24).

---

## Goal

Quiet-infra sprint: ship the queued goodwill upstream chore PRs from Sprint 24's S24.7 carryover, retire one more Qariah hot-file divergence to a multi-tenant seam, open RFC-014 doc PR, widen `verify-version-sync.js` to cover the iOS ShareExtension target. User-driven Greta validation of S24.1/S24.2 + Play upload of AAB-986 run in parallel.

This is a deliberately small-app-side / heavy-upstream-PR sprint chosen to match the post-TestFlight stabilization window — we're waiting on Greta's TF-1068 walkthrough before scoping the next feature push, and the upstream chore queue is exactly the work to clear during a quiet observation window. Pattern: Sprint 17 (quiet-infra) + Sprint 19 (Bucket-A sweep).

## Stories

### S25.1 — Open RFC-014 doc PR upstream (TECH_DEBT #86)
- **Acceptance:** `branding.useBottomSheetScrollableInQuranView?: boolean` doc-only PR opened against `thebayaan/Bayaan:develop`. Draft already at `planning/rfc-014-player-scroll-strategy-seam.md`.
- **Pattern:** Sprint 15 standing rule — unusual structural patterns deserve shape approval before code lands. Doc-only first, code-PR follows after Osman shape clarification.
- **Touches:** new `docs/rfcs/014-player-scroll-strategy-seam.md` in Bayaan worktree.

### S25.2 — Retire `qariahListenTabTopGrid` flag → `branding.listenTabTopComponent` (S24 carryover)
- **Acceptance:** Sprint 24 deferred this. RFC-008 seam already merged upstream (#266); Qariah-side adoption pending. Drops `components/RecitersView.tsx` divergence further.
- **Pattern:** lazy `require()` from S24.4's `branding.initialPlayerVerseKey`. Same shape — `branding.listenTabTopComponent` is a function returning a React element; consumed at the slot site upstream.
- **Touches:** `config/branding.{js,d.ts}`, `config/featureFlags.ts` (flag deletion telegraph for one observation sprint or removal), `components/RecitersView.tsx`.

### S25.3 — Widen `verify-version-sync.js` to include ShareExtension Info.plist (TECH_DEBT #85)
- **Acceptance:** `scripts/verify-version-sync.js` adds `ios/ShareExtension/Info.plist` to the in-scope file list. `--fix` correctly patches CFBundleShortVersionString + CFBundleVersion. Sprint 24's archive warning ("CFBundleVersion of an app extension ('757') must match that of its containing parent app ('1065')") goes away on next archive cycle.
- **Goodwill upstream PR:** same fix mirrored to `thebayaan/Bayaan` once Qariah-side verified.
- **Touches:** `scripts/verify-version-sync.js`, `ios/ShareExtension/Info.plist`.

### S25.4 — Bayaan chore PR: `RecentReciterCard#timeRemaining` short-track rounding (TECH_DEBT #84)
- **Acceptance:** PR opened against `thebayaan/Bayaan:develop`. Cherry-pick of Sprint 24 commit `e8df7d5`. Pattern: `'—'` for unknown duration, `Xs` for sub-minute remaining, `Ym` for ≥1 minute.
- **Touches:** `components/cards/RecentReciterCard.tsx` (Bayaan tree).

### S25.5 — Expo chore PR: `withAudio.ts` POST_NOTIFICATIONS for background playback (TECH_DEBT #83)
- **Acceptance:** PR opened against `expo/expo:main`. 3-line edit to `packages/expo-audio/plugin/src/withAudio.ts` — extend the `if (enableBackgroundRecording)` branch that pushes `POST_NOTIFICATIONS` to also fire on `enableBackgroundPlayback`. Pixel emulator (Android 14) verifies no regression for recording-only configurations.
- **Touches:** `packages/expo-audio/plugin/src/withAudio.ts` (expo/expo tree).

### S25.6 — Bayaan chore PR: `expo-media-library` dead-plugin cleanup (TECH_DEBT #82)
- **Acceptance:** Pre-flight grep on `thebayaan/Bayaan:develop` confirms zero imports from `expo-media-library` in `*.ts`/`*.tsx`. If confirmed dead, mirror Qariah commit `e76747b` — drop the plugin entry from `app.config.ts`, the package from `package.json`+`package-lock.json`, and the 3 `READ_MEDIA_*` perms from `AndroidManifest.xml`. (`READ_MEDIA_AUDIO` + `RECORD_AUDIO` + audio share-intent filters stay.)
- **Touches:** Bayaan `app.config.ts`, `package.json`, `package-lock.json`, `android/app/src/main/AndroidManifest.xml`.

### S25.7 — Bayaan chore PR: top-level const-array → `getX()` factory refactor (TECH_DEBT #79)
- **Acceptance:** PR opened against `thebayaan/Bayaan:develop`. Convert 3 module-load-time `const` arrays containing brand strings into `getX()` factory functions that resolve `branding.appName` at call time:
  - `data/onboardingPages.ts:17` ("Welcome to Bayaan")
  - `data/systemPlaylists.ts:287` ("Bayaan Essentials")
  - `app/(tabs)/(d.settings)/credits.tsx:95` ("Everyone who helped make Bayaan better")
  Call sites become `getX()` instead of `X`. Closes the last 3 hardcoded "Bayaan" strings the conformance lint can't catch (module-load order vs `branding` import).
- **Touches:** 3 Bayaan files + a handful of call sites per file.

### S25.8 — Sprint-end TF beta + AAB (conditional)
- **Acceptance:** If S25.2 lands non-trivial app-side code, ship a TF beta + AAB at sprint close. If S25.2 is the only Qariah-side story and it shipped clean from the worktree, the prod build from this session is the latest — no new TF needed.
- **Decision gate at close:** if `git log qariah-main..HEAD -- components/ config/ services/ data/` shows ≥ 1 non-trivial commit, ship. Else skip + record reason in handoff.

## Stretch

- **Tier 2 maintenance** — re-ping Osman on PRs #275 + #277 if no review by 2026-05-29 (5 days after the addresses-review push from this session). Standing rule: re-ping ≥ 5 days, grouped comment on most contextually-rich PR.

## Out of scope

- TECH_DEBT #30 (store screenshots) — user-driven external task.
- TECH_DEBT #53 (QF public OAuth client) — external coordination with QF.
- TECH_DEBT #70 (audio URL builder partial-path) — gated on ops-console partial-upload trigger.
- TECH_DEBT #71 (logo inner-circle AA) — needs designer with master vector file.
- TECH_DEBT #80 (R8/Proguard enablement) — needs dedicated QA-heavy sprint, not a quiet-infra one.
- TECH_DEBT #34 (RN dSYM) — decided to accept.
- TECH_DEBT #36 (62 remaining reciter Mushaf timings) — external/multi-week per reciter.
- TECH_DEBT #56 (speculative XF batch favorite) — defer until Bayaan signals.

## Divergences planned

None new. Sprint 25 is a divergence-reducing sprint: S25.2 retires one (`qariahListenTabTopGrid` → `branding.listenTabTopComponent`). Each Bayaan upstream chore PR collapses a small Qariah inheritance diff on merge (downstream effect, not authored here).

## Upstream PRs planned

| PR target | Story | Title shape |
|---|---|---|
| `thebayaan/Bayaan` | S25.1 | `docs(rfc-014): player scroll strategy seam — branding.useBottomSheetScrollableInQuranView` |
| `thebayaan/Bayaan` | S25.3 (mirror) | `chore(scripts): verify-version-sync — cover iOS ShareExtension target` |
| `thebayaan/Bayaan` | S25.4 | `fix(recent-reciter-card): timeRemaining display for short / unknown-duration tracks` |
| `expo/expo` | S25.5 | `fix(expo-audio): add POST_NOTIFICATIONS for enableBackgroundPlayback on Android 13+` |
| `thebayaan/Bayaan` | S25.6 | `chore: drop unused expo-media-library plugin + media perms` |
| `thebayaan/Bayaan` | S25.7 | `chore(branding): convert top-level const arrays to getX() factories` |

Plus carryover from this session: PRs #275 + #277 awaiting Osman review (no Qariah-side action until review lands).

## Boot-gate verification plan

- `tsc --noEmit` clean throughout each Qariah-side story (S25.2, S25.3, S25.8).
- Branding-conformance lint (grep) clean.
- If S25.2 lands non-trivial code: iOS sim Release archive + Android emulator launch past splash before sprint close. Hard-rule #5 — both platforms, no deferral.
- For upstream PR stories (S25.1, S25.4, S25.5, S25.6, S25.7): boot-gate happens in the Bayaan/expo worktree per their respective project conventions (`npm run lint && npx tsc --noEmit` baseline).

## Collision check (hard-rule #14)

`planning/ACTIVE_SPRINTS.md` shows zero Active/Closing sprints. Live R2 settled at v12 (no Sprint 25 catalog writes planned). TestFlight beta slot uncontested. Play production track uncontested. Upstream PR queue has 2 in-flight Qariah-authored PRs (#275, #277) — both already addressed in pre-kickoff session, awaiting Osman; no new PRs from this sprint touch the same upstream files.

## Reserved counters

- **TECH_DEBT:** stories close/REPORT rows #79, #82, #83, #84, #85, #86. Status at sprint close depends on whether upstream PRs are merged vs. REPORTED.
- **DIVERGENCE_LEDGER:** new "2026-05-24 — Sprint 25" section with 1–2 rows (S25.2 `qariahListenTabTopGrid` retirement + S25.1 RFC-014 publication).
- **DATA_VERSION:** no bump.
- **Marketing version:** stays at 3.1.6.
