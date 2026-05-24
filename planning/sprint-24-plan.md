# Sprint 24 — Android backgrounding audio (FB-1) + upstream cleanup + Play unblock

**Branch:** `sprint-24-qariah-android-bg-audio-and-upstream-cleanup`
**Worktree:** `~/claude/qariah-v2-sprint-24/`
**Kickoff:** 2026-05-23
**Base:** `qariah-main` @ `6f64a6f` (Step 0.5 collision check: no Active/Closing sprints; safe.)

---

## Goal

Address Greta's TF-1036 Android feedback (audio stops on backgrounding + Continue Listening "0m" progress) and harvest Qariah-side cleanups from the Bayaan PRs that merged upstream since Sprint 23.

---

## Stories

| ID | Story | Type | Acceptance |
|---|---|---|---|
| **S24.0** | **AD_ID manifest hardening** | Bug | `com.google.android.gms.permission.AD_ID` is explicitly stripped from the merged AndroidManifest (`tools:node="remove"`). Backed by `./withRemoveAdIdPermission.js` config plugin so prebuild can't silently re-introduce it. Matches the "No, does not use AD_ID" Play declaration. |
| **S24.1** | **FB-1: Fix Android audio stops on backgrounding** (HIGH) | Bug | Audio survives home-button + app-switcher cycle on Pixel emulator (Android 14). If the issue is purely Samsung One UI battery optimization, document the user-facing escape (battery-opt opt-out instructions on first audio start or in Settings). |
| **S24.2** | **FB-4: Fix Continue Listening "0m" progress** (LOW) | Bug | Short tracks (< 1 minute) render as `0:NN` or "Just now" instead of `0m`. OR progress saves correctly on interrupted playback. |
| **S24.3** | **Upstream merge absorption** | Maintenance | `git merge upstream/develop` absorbs every Qariah-authored PR Osman has merged since Sprint 23 (#266/#267/#268/#269/#270/#271/#274/#276 etc.). Conflicts resolved. Branding-conformance still green. |
| **S24.4** | **Retire QuranView partial-ayah divergence → `branding.initialPlayerVerseKey`** (TECH_DEBT #77) | Cleanup | Qariah's inline `getSurahMetadataSync` branch in `components/player/v2/PlayerContent/QuranView/index.tsx` collapses to a 5-line `branding.initialPlayerVerseKey` config (lifted upstream via RFC-013 / #269). Net divergence: smaller. |
| **S24.5** | **Delete dead `SENTRY_IGNORED_ERROR_SUBSTRINGS`** (TECH_DEBT #74) | Cleanup | Empty filter array + iteration machinery removed from `app/_layout.tsx`. Independent of #273 merge. |
| **S24.6** | **TestFlight beta + Android AAB build** | Release | iOS beta uploaded to `com.qariah.app.beta`. Android AAB built and ready for user's manual Play upload after the AD_ID declaration form is submitted. |
| **S24.7** (stretch) | Goodwill upstream chore PRs: TECH_DEBT #82 (expo-media-library dead-plugin sweep upstream) + #79 (top-level const arrays in Bayaan) | Chore | 2 small Bayaan PRs opened if time permits. |

---

## Divergences planned

- **S24.0** — new Qariah-only config plugin `withRemoveAdIdPermission.js` + manifest annotation. Multi-tenant viable (could PR upstream as `branding.useAdvertisingId?: boolean` default `false`), but not all forks may agree on the default. Keep Qariah-only for now; revisit at next quarterly audit.
- **S24.1** — TBD pending root cause. If the fix is Samsung-specific (battery optimization opt-out flow), it's Qariah-only UX. If it's a real foreground-service config bug, candidate for an upstream Bayaan chore PR.
- **S24.4 retires** an existing divergence (collapses inline branch to a `branding.*` config).
- **S24.5 retires** dead infrastructure.

---

## Upstream PRs planned

- None in-scope.
- **S24.7 stretch:** 2 small chore PRs if time.

---

## Boot-gate verification plan

- `tsc --noEmit` — clean throughout.
- branding-conformance lint — green.
- **iOS sim** — `npm run ios` or `scripts/ios-archive.sh --upload` Release archive. App launches past splash.
- **Android emulator (Pixel 7)** — `npm run android`. App launches past splash. **MUST reproduce FB-1 before claiming fix.** Hard-rule #5 non-negotiable; previous sprints' Android deferrals must not recur.

---

## TECH_DEBT pickups

- **#29** (Play upload-key + AD_ID + media perms) — S24.0 closes the AD_ID piece. Upload-key already cleared 2026-05-23; media-perms fix shipped 2026-05-23 (commit `e76747b`). After S24.0, the Play upload should be one-shot mergeable.
- **#74** — closed by S24.5.
- **#77** — closed by S24.4 (assuming #269 is in upstream/develop).

---

## Out of scope / deferred to Sprint 25+

- **TECH_DEBT #70** — audio URL builder partial-path branch. Re-run `scripts/audit-partial-audio-paths.mjs` at kickoff; gate hasn't tripped (326/326 live partials still on legacy unsuffixed path; 0 on suffixed).
- **TECH_DEBT #80** — R8/Proguard enablement. Needs dedicated QA cycle.
- **TECH_DEBT #71** — source-logo anti-aliasing. Needs designer with master vector.
- **TECH_DEBT #30** — store screenshots. Separate session.
- **TECH_DEBT #53** — QF public OAuth client. Externally blocked.
- **TECH_DEBT #56** — speculative XF.
- **FB-2 / FB-3** — device-testing process notes. Already aligned with hard-rule #5; no code action.

---

## Reserved counters (Sprint 24)

- DIVERGENCE_LEDGER: new "2026-05-23 — Sprint 24" section (rows TBD at close).
- TECH_DEBT: new rows starting at #83 if any. #29/#74/#77 close.
- DATA_VERSION: no bump (no catalog write).

---

## External-state-write claims

- **iOS TestFlight beta** — `com.qariah.app.beta` slot (no Active/Closing parallel sprints; uncontested).
- **Android AAB** — built locally; user uploads to Play internal-testing track manually post-AD_ID-declaration.
- **No R2 catalog mutation. No ops-console write. No upstream PR queue write** (other than the stretch S24.7).

---

## Cold-start collision check (hard-rule #14)

Pre-flight 2026-05-23: `planning/ACTIVE_SPRINTS.md` shows zero Active/Closing sprints. Last R2 mutation: Sprint 19 off-sprint patch (catalog v12, 2026-05-18). TestFlight beta slot free (last upload `3.1.6 (1036)` from Sprint 23 addendum 2026-05-23). Upstream PR queue: 3 Qariah-authored PRs still open (#273, #275, #277). Nothing collides.
