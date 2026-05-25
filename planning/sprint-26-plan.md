# Sprint 26 — Upstream absorption (timestamps R2 mirror) + governance cleanup

**Branch:** `sprint-26-qariah-upstream-absorption`
**Worktree:** `~/claude/qariah-v2-sprint-26/`
**Kickoff:** 2026-05-24
**Branch base:** `qariah-main` @ `df97949` (Sprint 25 close). No collision-detection branching needed — zero `Active` or `Closing` sprints in `ACTIVE_SPRINTS.md` at kickoff.

## Goal

Absorb Bayaan's substantial post-Sprint-25 upstream activity (6 PRs, headlined by [thebayaan/Bayaan#278](https://github.com/thebayaan/Bayaan/pull/278) — the timestamps R2 mirror architectural shift) cleanly into Qariah, retroactively close out a now-resolved TECH_DEBT row, and ship a validated beta confirming the absorption didn't regress Zaynab Talha's bundled `'local'` timing source.

## Lifecycle posture

Quiet-infra sprint, post-Sprint-25 same-day. No new features, no Qariah-side product work. Two cycles after Sprint 24's user-feedback round; Greta real-device validation of S24.1+S24.2 against TF-1068+AAB-986 still pending separately. Sprint 26's beta is purposefully small (no visible app changes) — it exists to validate the timestamps service rewrite doesn't break Zaynab's `'local'` source path before the next user-feedback cycle queues up.

## Stories

### S26.0 — Upstream merge absorption — `qariah-main..upstream/develop` is 24 commits ahead

Merge `upstream/develop` into the sprint branch. Specific PRs absorbed:

| Upstream PR | Title | Scope |
|---|---|---|
| [#278](https://github.com/thebayaan/Bayaan/pull/278) | `feat(timestamps): switch follow-along to R2 + mirror scripts + 2 new reciters` | +1154/-1551 across 15 files. `TimestampFetchService.ts` rewritten to fetch from `cdn.thebayaan.com/timestamps/{id}/{NNN}.json`; `TimestampSource` union shrunk to `'r2' \| 'local'`; new `has_timestamps`/`timestamps_surah_list` fields on `Rewayat`. |
| [#280](https://github.com/thebayaan/Bayaan/pull/280) | `chore(scripts): verify-version-sync — cover iOS extension targets` | Our own Sprint 25 mirror PR; merged. |
| [#281](https://github.com/thebayaan/Bayaan/pull/281) | `fix(recent-reciter-card): timeRemaining display for short / unknown-duration tracks` | Our Sprint 25 mirror PR; merged. |
| [#282](https://github.com/thebayaan/Bayaan/pull/282) | `chore: drop unused expo-media-library plugin + media perms` | Our Sprint 25 mirror PR; merged. Means TECH_DEBT #82 can be retroactively closed (S26.2). |
| [#283](https://github.com/thebayaan/Bayaan/pull/283) | `chore(branding): convert top-level const arrays to getX() factories` | Our Sprint 25 mirror PR; merged. |
| [#284](https://github.com/thebayaan/Bayaan/pull/284) | `chore(ios): sync main-app MARKETING_VERSION in pbxproj to match Info.plist` | Routine upstream chore. |

**Absorption strategy per file:**

- `services/timestamps/TimestampFetchService.ts` — **take upstream wholesale.** Qariah has no prior divergence here. The CDN base `cdn.thebayaan.com` is hardcoded; for Qariah this is safe today because **no Qariah reciter has `has_timestamps: true` in our catalog** — only Zaynab Talha's `'local'` source fires. The `'r2'` branch is dormant for Qariah, so the upstream URL never gets hit. (When/if we mirror Qariah timestamps in a future sprint, the CDN base will need a `branding.timestampCdnBase` seam — pre-staged in scope-discussion but deferred from S26 per user direction.)
- `types/timestamps.ts` — take wholesale; verify `'local'` still in union.
- `data/reciterData.ts` — new fields are optional `has_timestamps?: boolean` + `timestamps_surah_list?: number[]`; safe additive.
- `package.json` + `package-lock.json` — accept devDep shift (`@aws-sdk/client-s3` deps → devDeps; AWS SDK already in our devDeps for ops scripts, so this collapses cleanly).
- `store/{mushafPlayerStore,timestampStore}.ts` — take wholesale.
- Our own PRs (#280/#281/#282/#283/#284) — already on `qariah-main` via the original commits; the upstream merge mostly produces no-op fast-forwards or trivial conflict resolutions on governance files.

**Acceptance:**
- `git merge upstream/develop` clean or trivial-conflict resolution
- `tsc --noEmit` clean
- `services/timestamps/TimestampFetchService.ts` matches upstream byte-for-byte
- `assets/data/timings/index.ts` (Zaynab's bundled timings) unchanged
- Zaynab Talha still appears in Mushaf Player Settings dropdown post-merge (manual verify via boot-gate)
- Branding-conformance lint ✅

### S26.2 — Mark TECH_DEBT #82 RESOLVED retroactively

Upstream PR [#282](https://github.com/thebayaan/Bayaan/pull/282) (our Sprint 25 S25.6 mirror) merged 2026-05-24. The dead `expo-media-library` plugin is now stripped from Bayaan upstream too — TECH_DEBT #82's "OPEN — file as goodwill chore PR upstream" status is satisfied. Update the row to RESOLVED with the PR-#282 cross-reference.

One-line file edit in `TECH_DEBT.md`. No code change.

### S26.5 — Boot-gate (iOS sim + Android emulator)

Hard-rule #5 — non-negotiable. Both platforms must launch past splash before close.

- `tsc --noEmit` ✅
- Branding-conformance lint ✅
- `expo export --platform ios` + `--platform android` ✅ (Sprint-17 proxy rule; sufficient when no native deps changed)
- iOS sim Debug launch ✅ — boot iPhone 16 Pro sim, run `npm run ios`, verify launch past splash, navigate to Mushaf → Settings → confirm Zaynab Talha still in reciter dropdown (validates upstream timestamp service rewrite didn't regress `'local'` source)
- Android emulator launch ✅ — boot `qariah_pixel_7`, run `npm run android` with `adb reverse` per hard-rule #11, verify launch past splash

### S26.6 — TestFlight beta + Android AAB (warranted by S26.0 timestamp-service rewrite)

Even though no Qariah-visible behavior should change, the timestamp service was substantially rewritten upstream — beta exists to catch any latent regression on `'local'` source resolution. Per `qariah-post-sprint` Step 14:

- iOS beta archive + upload to `com.qariah.app.beta` via `scripts/ios-archive.sh --upload`
- Android signed AAB via `scripts/android-archive.sh --bundle` (sideload APK as byproduct)
- Pre-flight: external-state HEAD-check per hard-rule #14 (no parallel sprints, base is `qariah-main`, no R2 mutations)
- Pre-flight: `verify-version-sync.js --fix` to handle the close-out commit advancing `git rev-list --count HEAD`

### S26.7 (stretch) — Store-listing screenshots via dual emulator boot

TECH_DEBT #30 candidate. After S26.5 boot-gate proves both platforms launch, keep both emulators warm and capture 5-7 phone-size screenshots for App Store + Play Store listings:

- Welcome screen
- Listen tab top
- Reciter profile (Maryam Amir as a visually rich example with bio + country chips)
- Mushaf tab
- Follow-along on Zaynab Talha
- Settings → Account
- Notes & Reflections list

User-driven capture step; agent boots + holds.

## File footprint (claimed at kickoff)

- `services/timestamps/{TimestampFetchService,TimestampService}.ts` — upstream-wholesale
- `types/timestamps.ts` — upstream-wholesale
- `data/reciterData.ts` — additive Rewayat fields
- `store/{mushafPlayerStore,timestampStore}.ts` — upstream-wholesale
- `package.json` + `package-lock.json` — devDep shift absorption
- `TECH_DEBT.md` — S26.2 retroactive close + Sprint 26 H3 section
- `DIVERGENCE_LEDGER.md` — likely no new rows (absorption only)
- `CLAUDE.md` — Sprint 26 "Last updated" stanza
- `HANDOFF.md` — rotate pointer to handoff-sprint-26.md
- `planning/ACTIVE_SPRINTS.md` — register Active row → Closing → Closed
- `planning/sprint-26-plan.md` (this file)
- `planning/handoffs/handoff-sprint-26.md` (close-out)
- `planning/retro-sprint-26.md` (close-out)

## External-state-write claims

- iOS TestFlight beta upload to `com.qariah.app.beta` (S26.6) — 1 write
- Android signed AAB build (S26.6) — local artifact only; Play upload deferred to user
- No R2 catalog mutations
- No ops-console operations
- No upstream PR queue activity (RFC-015 deferred)

## Reserved counter ranges

- `TECH_DEBT` rows: next free is #88 if S26 surfaces new debt; otherwise zero new rows
- `DIVERGENCE_LEDGER` rows: likely none new (absorption-only sprint)
- `DATA_VERSION`: no bump expected (no catalog rewrite)

## Boot-gate verification plan

Per hard-rule #5 (BOTH platforms, no exceptions):

1. `tsc --noEmit` after merge
2. `npx eslint .` (warnings ok, no new errors)
3. Branding-conformance grep (same as `.github/workflows/branding-conformance.yml`)
4. `expo export --platform ios` + `--platform android`
5. **iOS sim Debug launch past splash** + navigate to Mushaf → Settings → confirm Zaynab in dropdown
6. **Android emulator launch past splash** (`qariah_pixel_7` with `adb reverse tcp:8081 tcp:8081`)
7. iOS Release archive + TestFlight beta upload (S26.6)
8. Android signed AAB (S26.6)

## Deferred from S26 (per user direction at kickoff)

- **S26.1 (originally proposed)** — TECH_DEBT #87 credits.tsx JSX literals upstream chore PR. Will bundle with the next upstream-touching sprint when credits.tsx is naturally in scope.
- **S26.3 (originally proposed)** — RFC-015 `branding.timestampCdnBase?: string` seam doc-only upstream PR. Defer until Qariah actually needs to mirror timestamps to R2 (gates on TECH_DEBT #36 partial work — Qariah-specific timing data sourcing).
- **S26.4 (originally proposed)** — Tier 2 re-ping on #279 (RFC-014 doc). 5-day threshold not met (today=5/24, threshold=5/29).

## Carryovers from Sprint 25

- **S25.5** — expo/expo POST_NOTIFICATIONS PR. Still deferred. No personal expo/expo fork; Qariah workaround ships.
- **Greta real-device validation** of S24.1 + S24.2 against TF-1068 + AAB-986 on Samsung A55 — pending external (user-driven).
- **Play Console internal-testing upload** of AAB-986 (or AAB from this sprint if higher) — user-driven.
- **Sprint 24 standing carryovers** — TECH_DEBT #30 (screenshots — may close partially via S26.7 stretch), #34, #36, #53, #56, #70, #71, #80. No status change planned.
