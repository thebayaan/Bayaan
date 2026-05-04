# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

Read this once at session start. From then on the in-repo `CLAUDE.md`, `planning/retro-sprint-3.md`, `planning/sprint-3-plan.md` (preserved scope for Sprint 4 — see note below), `DIVERGENCE_LEDGER.md`, and the upcoming `planning/sprint-4-plan.md` (drafted by the kickoff skill) are your operational source of truth.

---

## State at handoff (2026-05-04, end of session)

- **Sprint 3 — CLOSED, but pivoted.** Original scope was user-state sync via QF user-data API. The S3.1 fast-verify of Sprint 2's R2 migration uncovered a real bug — Safa Ghoulem's audio playback was broken for 4 surahs because the migration uploaded M4A files at `.mp3` keys. iOS silently rejected them. Sprint 3 pivoted to fix the audio integrity issue and harden the migration script so it can't recur. **The user-state sync scope is preserved and moves to Sprint 4 unchanged** — `planning/sprint-3-plan.md` is still the authoritative scope document, just renumbered as Sprint 4 stories at kickoff.
- **What shipped in Sprint 3:**
  - Sprint 2 cleanup — restored missing `services/auth/config.ts` (caught by upstream's blanket `.gitignore config.ts` rule). Commit `950cb57`.
  - All 7 of Safa's broken-format files transcoded to real MP3 with ffmpeg (192k CBR LAME) and re-uploaded to R2. **User-confirmed on iOS (2026-05-04):** previously-broken surahs 55, 56, 57 Qaloon + 29 Susi now stream cleanly (previously M4A → silent). Surahs 58, 59, 60 dropped 75% in size (previously WAV → working but bloated).
  - Hardened `scripts/migrate-v3-to-r2.ts` with `sniffAudioFormat()` magic-byte detection + `transcodeToMp3()` ffmpeg pipeline. Strict by default; `--allow-non-mp3` flag for diagnostic comparison.
  - Sprint 3 retro at `planning/retro-sprint-3.md`.
- **Branch state:** `origin/qariah-main` is at the Sprint 3 close commit. Sprint 4 starts fresh from `~/claude/qariah-v2-sprint-4`.
- **Branding-conformance lint stays GREEN.**
- **`services/auth/` is now complete** — `config.ts` recovered + typecheck clean + (existing) Sprint 2 sign-in/refresh/logout flow.

## What just happened (Sprint 3)

This session ran the kickoff + a single-pivoted-story sprint cycle in one pass:

1. **Sprint 3 kickoff** — created worktree, drafted `planning/sprint-3-plan.md` for user-state sync scope. Pre-flight typecheck revealed `services/auth/config.ts` was missing from the committed tree (caught by upstream's blanket `config.ts` ignore rule). Fixed: added `.gitignore` negation + recovered the file from sources (env-driven QF config; defaults to public dev client `184475da-...`; endpoints from archived `quran-core` Sprint 10).

2. **S3.1 R2 audio fast-verify (carry-over)** — `npm run ios` from sprint-3 worktree; iOS app launched and showed all 4 reciters. User-side playback test: Zaynab/Muna/Hajar audio streamed fine; Safa Ghoulem failed for 4 specific surahs. Diagnosis: `curl -H "Range: bytes=0-15"` + `file` revealed the v3 backend had stored Safa's recordings as a mix of MP3 / M4A / WAV, all uploaded by Sprint 2's migration to R2 at `.mp3` keys with `audio/mpeg` content-type. iOS audio decoder silently rejects M4A served as MP3.

3. **PIVOT decision** — calling it Sprint 3 instead of bolting onto Sprint 2's retro keeps the sprint cadence honest. User-state sync moves to Sprint 4.

4. **Audio integrity fix** — 7 broken-format files (4 M4A + 3 WAV) transcoded locally with ffmpeg, uploaded to R2 via `scripts/fix-safa-formats.mjs` (one-shot). All 7 files verified post-upload: HEAD 200 + magic bytes confirm real MP3. User confirmed on iOS device the same day — previously-failing surahs 55/56/57 Qaloon + 29 Susi all play cleanly.

5. **Migration script hardened** — `scripts/migrate-v3-to-r2.ts` now sniffs magic bytes after each download and transcodes via `spawnSync('ffmpeg', ...)` if the source isn't real MP3. New `--allow-non-mp3` flag preserves Sprint 2 behavior for diagnostic comparison only. ffmpeg availability check at startup (helpful error if missing). Tsc clean.

6. **Documentation** — retro, ledger, CLAUDE.md, this HANDOFF.md, memory updates.

## What's next (Sprint 4 — start here)

**Sprint 4 has not been kicked off yet.** Run the `qariah-sprint-kickoff` skill at the start of the new session — it will create the worktree, draft `planning/sprint-4-plan.md`, and review pending upstream syncs.

**Sprint 4 scope = the original Sprint 3 scope, unchanged.** Reference `planning/sprint-3-plan.md` directly — its S3.2 through S3.7 stories are renumbered to S4.1 through S4.6 in the new plan but the content carries over. In summary:

1. **S4.1 — `services/userState/` typed wrappers** over QF user-data API: `qfApiClient.ts` (uses `x-auth-token` header, NOT `Authorization: Bearer`), `collections.ts`, `bookmarks.ts`, `readingSessions.ts`, `preferences.ts`, `index.ts`.
2. **S4.2 — Local SQLite write-through cache + offline write queue** in `userState.db` (separate from `playlists.db`). New `sync_queue` table + cache mirrors. Exponential backoff on QF write retries.
3. **S4.3 — Concept mapping.** Favorites (reciters) → QF `preferences` key `qariah:favoriteReciterIds`. Last-played → `reading_session`. Default reciter / theme → `preferences`. Wire auth-gated side-effects into existing `services/player/store/favoriteRecitersStore.ts` and `services/player/utils/storage.ts`.
4. **S4.4 — Migration shim** — one-shot import on first sign-in. Reads `@bayaan/last_track` + `favorite-reciters-storage` from local AsyncStorage, seeds QF if QF is empty for this user. Idempotent flag `@qariah:v2migrationDone`.
5. **S4.5 — Sprint 0 carry-overs (still open)** — npm env-prefix, `android/local.properties` postinstall, `scripts/wait-for-app-launch.sh`. Optional capacity buffer.
6. **S4.6 — Boot-gate iOS + Android + retro.**

**Stretch goal for Sprint 4:** augment `scripts/verify-catalog-urls.ts` to fetch the first ~64 bytes and assert magic bytes match declared content-type. Sprint 3 lesson: HEAD-200 alone doesn't catch codec mismatches.

Reference: `planning/qariah-v2-backend-plan.md` (QF resource mapping table); `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` (created in Sprint 3 kickoff — endpoint URLs, header conventions, concept mappings).

## Standing rules (don't break)

1. **Multi-tenant first.** Run `upstream-first-refactor-check` skill before any divergent change. Default to upstreaming.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`; never delete code that exists in upstream.
3. **DIVERGENCE_LEDGER.md is single source of truth.** Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate** (currently GREEN).
5. **Boot-gate on iOS + Android is non-negotiable** for closing a sprint *with code changes*. Sprint 3 was unusual — content-only fix (R2 bytes) needed only one platform's playback verification.
6. **No force-push, no `--no-verify`, no commit amends.**
7. **Never `cat` an env file with secrets.** Use `wc -l` + `sed -E 's/(=.{4}).+/=\1<...>/'` for shape verification.
8. **Worktree path discipline.** `~/claude/qariah-v2-sprint-N` per sprint. Canonical persistent dir is `~/claude/qariah-v2`. The `~/gemini/qariah*` directories are unrelated legacy Flutter codebases — never edit those for v2 work.
9. **(NEW Sprint 3) HEAD-200 is not catalog verification.** Always sniff magic bytes when validating content. The hardened `migrate-v3-to-r2.ts` does this by default; the existing `verify-catalog-urls.ts` does not (yet).
10. **(NEW Sprint 3) `.gitignore config.ts` rule.** Upstream Bayaan's `.gitignore` has a blanket `config.ts` rule that ignores ALL files named `config.ts`. Add a negation exception for any Qariah-only `config.ts` that should be tracked.

## Build environment notes (apply on every cold start)

- **ffmpeg required for any future migration runs** (only with `--apply` and not `--allow-non-mp3`). Install with `brew install ffmpeg`. Already installed on the dev machine.
- **Android:** export `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home` and `ANDROID_HOME=$HOME/Library/Android/sdk` before `npm run android`. **Java 25 breaks CMake** — pin to 21. Confirm `android/local.properties` exists (gitignored, write fresh per checkout). adb broken-pipe fallback: `adb -s emulator-5554 install -r -d --user 0 android/app/build/outputs/apk/debug/app-debug.apk` then `adb shell am start -n com.qariah.app/.MainActivity`.
- **iOS:** `npm run ios` already wraps with `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. On a worktree switch, run `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install --project-directory=ios` to fix "sandbox not in sync."
- **Imports from `app.config.ts`** must resolve as `.js` at runtime (Expo CLI doesn't recursively transpile TS imports). Pattern: `.js` runtime + `.d.ts` types — `config/branding.{js,d.ts}` is canonical.
- **URL schemes:** when adding additional schemes, set them via the top-level `scheme: [...]` array in `app.config.ts`. Do NOT also set `infoPlist.CFBundleURLTypes.CFBundleURLSchemes` — they collide and break expo-share-intent.
- **Metro orphan port 8081:** if a previous worktree's `npm run ios` leaves Metro running, the next `npm run ios` from a different worktree goes non-interactive and fails. Fix: `lsof -ti:8081 | xargs kill -9`.
- **AWS SDK timeouts** (one-line action item from Sprint 3): for the next full migration, bump `requestTimeout: 60000, connectionTimeout: 30000` in `r2Client()` — Sprint 3's first ~16MB upload hit `read ETIMEDOUT` once with default timeouts.

## Open follow-ups (not blocking Sprint 4)

- **Email `developers@quran.com`** for production QF `client_id`/`client_secret` before Sprint 5. Mention Qariah's existing relationship + that v2 is the rebuild of the active prod app.
- **RFC-007** ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235)) — monitor for Osman's review. If accepted, the call-site goodwill PRs (3 one-line changes) follow.
- **Custom domain on R2.** Currently using `pub-7672860e....r2.dev`. To switch to `qariah-storage.xyz`, the domain needs to be on Cloudflare nameservers, then R2 → bucket → Settings → Custom Domains → Connect Domain. After that, sed-replace catalog server URLs.
- **Spawned task: report v3 API leak.** `GET /reciters` returns each reciter's `qf_access_token` in the response. Likely an api-v3 oversight.
- **`scripts/verify-catalog-urls.ts` enhancement.** Add magic-byte sniff to the HEAD-200 check. Sprint 3 lesson — would have caught the Safa bug at Sprint 2 close.
- **Sprint 0 retro carry-overs (still open):** add `LANG=en_US.UTF-8` prefix to `prebuild` script; bootstrap `android/local.properties` in `npm install`; build `scripts/wait-for-app-launch.sh` for boot-gate auto-detect. Folded into Sprint 4 S4.5.
- **`tsx` vs `ts-node`** mismatch in HANDOFF / docstrings vs package.json. Cosmetic — `npx tsx` works fine via on-demand download.

## How to start the next session

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the Sprint 3 worktree (already merged)
git worktree remove ../qariah-v2-sprint-3 2>/dev/null || true
git branch -d sprint-3-qariah-user-state-sync 2>/dev/null || true

# 3. Create a fresh Sprint 4 worktree off qariah-main
git worktree add ../qariah-v2-sprint-4 -b sprint-4-qariah-user-state-sync qariah-main

# 4. Cold-start dependencies in the new worktree
cd ../qariah-v2-sprint-4
echo "sdk.dir=$HOME/Library/Android/sdk" > android/local.properties
cp ../qariah-v2-sprint-3/.env.local . 2>/dev/null || cp ~/claude/qariah-v2/.env.local . 2>/dev/null || echo "Manual: write CF_* + QF_* keys into .env.local (or proceed without — auth defaults to public dev client)"
npm install
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/retro-sprint-3.md`.
>
> Sprint 3 closed with a pivot: the planned scope (user-state sync via QF user-data API) was deferred to Sprint 4 when the S3.1 fast-verify uncovered a content bug — 4 of Safa Ghoulem's audio files were uploaded as M4A and 3 as WAV at `.mp3` keys, causing silent iOS playback failures. Sprint 3 fixed the bug (transcoded all 7 files to real MP3, re-uploaded to R2, hardened the migration script with magic-byte sniffing + ffmpeg transcode). Boot-gate verified content-side via curl + `file` magic-byte check + user-confirmed iOS playback for previously-broken surahs. See `planning/retro-sprint-3.md`.
>
> Run the `qariah-sprint-kickoff` skill to draft `planning/sprint-4-plan.md`. Sprint 4 scope = the preserved Sprint 3 scope: `services/userState/` typed wrappers over QF user-data API (`/collections`, `/bookmarks`, `/reading-sessions`, `/preferences`); local SQLite write-through cache + offline write queue (`userState.db`, separate from `playlists.db`); concept mapping (favorites → QF preferences `qariah:favoriteReciterIds`, last-played → `reading_session`, theme/reciter → `preferences`); one-shot api-v2 → QF migration shim (read `@bayaan/last_track` + `favorite-reciters-storage` AsyncStorage, seed QF if empty); boot-gate iOS + Android + retro. The detailed story breakdowns are in the existing `planning/sprint-3-plan.md` — preserve as the authoritative scope reference; just renumber the stories from S3.x → S4.x in the new plan file. Stretch goal: augment `scripts/verify-catalog-urls.ts` with magic-byte sniffing (Sprint 3 lesson — HEAD-200 alone is insufficient).
>
> Standing rules carrying into Sprint 4: run `upstream-first-refactor-check` before any divergent change; never `cat` an env file with secrets (use `wc -l` + shape-redacting sed); worktree discipline (`~/claude/qariah-v2` canonical, `~/claude/qariah-v2-sprint-4` this sprint, `~/gemini/qariah*` are unrelated legacy Flutter); HEAD-200 is not catalog verification (always sniff magic bytes); `.gitignore` blanket `config.ts` rule means any new Qariah `config.ts` needs a negation exception. New Sprint 3 facts in `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` cover QF endpoint URLs, the `x-auth-token` header convention (NOT `Authorization: Bearer`), and the concept mappings — read it first before writing `qfApiClient.ts`.

---

**Last updated:** 2026-05-04, end of Sprint 3 close session.
**Next session starting point:** create fresh worktree `~/claude/qariah-v2-sprint-4` from `qariah-main` per the commands above; run `qariah-sprint-kickoff` skill first.
