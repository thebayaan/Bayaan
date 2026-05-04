# Sprint 3 Retro — Qariah v2

**Sprint:** Sprint 3 — Audio integrity fix (pivoted from user-state sync)
**Opened:** 2026-05-04
**Closed:** 2026-05-04 (single session)
**Branch:** `sprint-3-qariah-user-state-sync` (name kept; scope pivoted mid-flight)

## What we shipped

| Story | Status | Notes |
|---|---|---|
| Sprint 2 cleanup — restore missing `services/auth/config.ts` | ✅ Done (commit `950cb57`) | File was caught by upstream's blanket `.gitignore` rule `config.ts`. Added negation exception. |
| S3.1 — R2 audio fast-verify (carry-over from S2.1) | ✅ Done — uncovered audio-format bug | iOS streaming worked for Zaynab/Muna/Hajar; failed for Safa Ghoulem on 4 surahs (55, 56, 57 Qaloon + 29 Susi). |
| **PIVOT — Safa audio integrity fix** | ✅ Done | Diagnosed: 4 of Safa's files were M4A served as `.mp3`, 3 more were WAV. iOS rejected M4A silently. Transcoded all 7 to real MP3 with ffmpeg + re-uploaded to R2. |
| Plan B — harden `migrate-v3-to-r2.ts` | ✅ Done | Added `sniffAudioFormat()` magic-byte detection + on-the-fly `ffmpeg` transcode. Strict-by-default; `--allow-non-mp3` flag preserves Sprint 2 behavior for diagnostics only. |
| S3.2–S3.5 — `services/userState/` user-state sync | ⏸️ **Deferred to Sprint 4** | Scope pivoted when audio bug surfaced. Sprint 4 picks up this scope unchanged. |
| S3.6 — Sprint 0 carry-overs | ⏸️ Deferred to Sprint 4 | npm env-prefix, local.properties postinstall, boot-gate auto-detect script. |
| S3.7 — Boot-gate close | ✅ Done | iOS confirmed live by user mid-session; post-fix verification 2026-05-04 — user re-tested Safa Qaloon 55/56/57 + Safa Susi 29 on iOS and all four stream cleanly. Android boot-gate skipped this sprint (audio fix verified content-side, not requiring full iOS+Android matrix). |

---

## What went well

1. **Fast-verify caught a real bug.** Sprint 2 closed with `verify-catalog-urls.ts` reporting 245/245 HEAD-200, which is technically true but only verified that R2 served *something* at each URL. The user's first-listen test caught what URL verification couldn't: the bytes were the wrong codec. **Lesson: HEAD-200 is necessary but not sufficient — content-type sniffing should be part of catalog verification.**

2. **Diagnosis was tight.** 4 commands isolated the cause: HEAD with curl confirmed 200 + `audio/mpeg` content-type; `curl -H "Range: bytes=0-15"` + `file` revealed actual codecs (M4A, WAV); the user-reported failure surahs (55, 56, 57, 29) lined up perfectly with the 4 M4A files. No false leads.

3. **Plan B landed in the same sprint.** Hardening the migration script while the bug context was fresh is much cheaper than coming back to it. The upstream-first check was easy here — `migrate-v3-to-r2.ts` is a Qariah-only diagnostic script, not Bayaan source. Pure additive change inside Qariah's divergence territory.

4. **Sprint pivot was honest.** Calling the audio fix "Sprint 3" instead of bolting it onto Sprint 2 keeps the retro honest about what time was spent on what. User-state sync moves to Sprint 4 with scope intact.

5. **ffmpeg transcoding pipeline.** `spawnSync('ffmpeg', [...])` with `pipe:0` / `pipe:1` and a 200MB `maxBuffer` is dead-simple and avoids temp files. Works locally; will work in any CI that has ffmpeg installed (homebrew, apt, GitHub Actions all have it free).

## What was hard

1. **Pivot decision.** It would have been easier to file Safa's bug as a follow-up task and run Sprint 3 on the planned user-state-sync scope. Calling the pivot was deliberate: shipping a known-broken Safa to Sprint 5 TestFlight would be a worse experience than delaying user-state sync by one sprint. **Lesson: "found a launch-blocker mid-sprint" is one of the few legitimate reasons to pivot scope.**

2. **R2 upload retries.** First upload of the 999180-byte qaloon-055.mp3 hit `read ETIMEDOUT`. Default AWS SDK timeouts are aggressive for ~16MB uploads on residential cellular. Retried once with longer timeouts (`requestTimeout: 60000, connectionTimeout: 30000`) and it succeeded. **Action item: bump default timeouts in `migrate-v3-to-r2.ts` for the next full migration run.**

3. **`expo-share-intent` doesn't tolerate format-mismatch in the catalog either** (orthogonal note). Future content gates should check magic bytes before accepting a file into the catalog — relying on file extension is unsafe.

## Surprises

- **iOS is lenient with WAV-as-MP3.** Surahs 58, 59, 60 served as `audio/mpeg` but actually WAV PCM — the user reported these worked. iOS's audio decoder must have a fallback path that probes magic bytes when the declared codec fails. **The M4A failures must be a different decode path that doesn't fall back.** (Not investigated further; behavior is empirical.)

- **WAV → MP3 transcode saved 140 MB on 3 surahs.** Surah 058 was 63MB as 16-bit 48kHz mono PCM; dropped to 16MB as 192k MP3. This represents a real bandwidth win for cellular users — the kind of fix that's invisible until someone's data plan rejects a 60MB stream.

- **`ts-node` not `tsx`.** HANDOFF.md and the script docstring both said `npx tsx scripts/migrate-v3-to-r2.ts` but the actual repo dep is `ts-node`. `npx tsx` works (downloads on demand) but the docstring should match what's in package.json. Filed as a small follow-up.

## Lessons that became standing rules

1. **HEAD-200 is not catalog verification.** Augment `scripts/verify-catalog-urls.ts` to fetch the first ~64 bytes of each URL and assert it matches the declared content-type via magic-byte sniff. Add as a Sprint 4 carry-over.

2. **`.gitignore` blanket `config.ts` rule.** Bayaan's upstream `.gitignore` has a bare `config.ts` rule that ignores ALL files named `config.ts` in any directory. Add a negation exception for any Qariah-only `config.ts` that should be tracked. (Already documented in DIVERGENCE_LEDGER from Sprint 2 cleanup.)

3. **Mid-sprint pivots need a retro.** When sprint scope changes mid-flight (audio bug bumped user-state sync), the retro must explicitly call out the original scope, what bumped it, and where the deferred work picks up. Don't silently re-scope.

## Blockers carried to Sprint 4

1. **User-state sync (the original Sprint 3 scope).** Plan: `planning/sprint-3-plan.md` is preserved as the authoritative scope. Sprint 4 inherits S3.2-S3.5 + S3.6 + S3.7 with no changes.

2. **Boot-gate Android.** Sprint 3 didn't run an Android verification because the audio fix was content-side only (R2 bytes, not platform code). Sprint 4's user-state sync touches code, so Android boot-gate is back on the critical path.

3. **End-to-end OAuth round trip** — Sprint 2 carry-over still open. Sprint 4 implementation requires a real signed-in user to test against QF user-data API, so this gets tested by necessity in Sprint 4.

4. **`verify-catalog-urls.ts` enhancement.** Add a magic-byte sniff to the existing HEAD-200 check. ~30 LOC. Fold into Sprint 4 if capacity allows, otherwise file as a v2.x backlog task.

## Ledger additions this sprint

| Area | Upstream-able? |
|---|---|
| `services/auth/config.ts` (cleanup of Sprint 2 gap) | ❌ No — Qariah-only |
| `.gitignore` `!services/auth/config.ts` negation | ❌ No — Qariah-only |
| `scripts/migrate-v3-to-r2.ts` magic-byte sniff + ffmpeg transcode | ❌ No — Qariah-only diagnostic tool |
| `scripts/fix-safa-formats.mjs` (one-shot fix script) | ❌ No — disposable; can be deleted after the sprint or kept as historical reference |

## Sprint 4 preview

Picks up the original Sprint 3 plan unchanged:

- **S4.1** — `services/userState/` typed wrappers over QF user-data API (`/collections`, `/bookmarks`, `/reading-sessions`, `/preferences`)
- **S4.2** — Local SQLite write-through cache + offline write queue (`userState.db`)
- **S4.3** — Concept mapping: favorites → QF preferences, last-played → reading_session, theme/reciter → preferences. Wire into `services/player/store/favoriteRecitersStore.ts` and `services/player/utils/storage.ts` with auth-gated side-effects.
- **S4.4** — api-v2 → QF migration shim (one-shot import on first sign-in)
- **S4.5** — Sprint 0 carry-overs (if capacity): npm env-prefix, local.properties postinstall, boot-gate auto-detect
- **S4.6** — Boot-gate iOS + Android + retro

Reference the existing `planning/sprint-3-plan.md` for the detailed story breakdowns — it remains authoritative for the deferred scope.

## Action items

1. **Bump AWS SDK timeouts in `migrate-v3-to-r2.ts`** for the next full migration. Add `requestHandler: {requestTimeout: 60000, connectionTimeout: 30000}` to `r2Client()`.
2. **Augment `verify-catalog-urls.ts`** to check first 64 bytes match declared content-type. Stretch goal for Sprint 4.
3. **Update HANDOFF.md / docstring** to use `ts-node` instead of `tsx` (or add `tsx` as an explicit dev dep).
4. **Sprint 0 carry-overs** still open: npm env-prefix, local.properties bootstrap, boot-gate auto-detect script.
