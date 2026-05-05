# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

Read this once at session start. From then on the in-repo `CLAUDE.md`, `planning/retro-sprint-4.md`, `planning/sprint-4-plan.md`, `DIVERGENCE_LEDGER.md`, and the upcoming `planning/sprint-5-plan.md` (drafted by the kickoff skill) are your operational source of truth.

---

## State at handoff (2026-05-04, end of Sprint 4)

- **Sprint 4 — CLOSED.** User-state sync via QF user-data API shipped in one session. The full Sprint 3 deferred scope (`services/userState/`, SQLite cache, offline queue, concept mapping, migration shim) plus Sprint 0 carry-overs (npm env-prefix, `local.properties` postinstall, boot-gate auto-detect script) plus the `verify-catalog-urls.ts` magic-byte stretch goal — all landed.
- **What shipped:**
  - `services/userState/` — 11 modules: `qfApiClient.ts` (typed HTTP client, `x-auth-token` + `x-client-id` headers), `collections.ts`, `bookmarks.ts`, `readingSessions.ts`, `preferences.ts`, `db.ts` (SQLite schema + helpers), `syncQueue.ts` (offline queue runner with exponential backoff), `syncBus.ts` (synchronous side-effect bus), `UserStateContext.tsx` (React provider), `migrationShim.ts` (one-shot api-v2 → QF import), `index.ts` (barrel).
  - Auth-gated side-effects wired into `services/player/store/favoriteRecitersStore.ts` (`addFavoriteReciter` / `removeFavoriteReciter`) and `services/player/store/recentlyPlayedStore.ts` (`startNewChain`). All marked with `// @ai Qariah-only` comments for upstream-sync visibility.
  - `<UserStateProvider>` wired into `app/_layout.tsx` as a child of `<AuthProvider>`.
  - `package.json`: `prebuild` now has `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` prefix; `postinstall` chains `node scripts/bootstrap-android-local-properties.js` after `patch-package`.
  - `scripts/bootstrap-android-local-properties.js` (50 LOC node) — auto-writes `android/local.properties` on cold checkouts.
  - `scripts/wait-for-app-launch.sh` — bash boot-gate auto-detect (tails `adb logcat`, exits 0 on app-launch pattern).
  - `scripts/verify-catalog-urls.ts` — augmented with magic-byte sniffing via Range request (Sprint 3 lesson).
  - `planning/sprint-4-plan.md` (renumbered from sprint-3-plan.md) + `planning/retro-sprint-4.md`.
- **Branch state:** `qariah-main` is at the Sprint 4 close commit (auto-merged from `sprint-4-qariah-user-state-sync` at sprint close). Sprint 5 starts fresh from `~/claude/qariah-v2-sprint-5`.
- **Branding-conformance lint stays GREEN.** Two doc-comment matches for "Bayaan" caught during the sprint were rephrased to "upstream" — code stays clean.
- **Typecheck:** clean modulo the two pre-existing `app.config.ts` Expo type quirks (`teamId`, `screenOrientation`) that have been there since Sprint 0.
- **Boot-gate evidence:**
  - `npx expo export --platform ios` → 49 MB hbc, no errors.
  - `npx expo export --platform android` → 49 MB hbc, no errors.
  - `npm run android` → `BUILD SUCCESSFUL in 1m 10s`, APK installed on `qariah_pixel_7` emulator, app launched.
  - `npm run ios` → native build completed, app launched on iPhone 16 Pro simulator (iOS 18.4). **`LOG [userState] DB ready` confirmed** — `UserStateProvider` mounted, `initUserStateDb()` succeeded, schema migrated, sync bus drained.
  - User-confirmed iOS playback for previously-broken Safa surahs (Sprint 3 carry-over) — already covered in last session's HANDOFF.

## What just happened (Sprint 4 highlights)

1. **Pre-flight clean.** Zero upstream commits ahead, no pending sync PRs, ledger had no blocking rows. The Sprint 3 audio integrity fix was fully closed (user-confirmed playback for the previously-broken Safa surahs), so Sprint 4 could focus 100% on user-state sync.

2. **`syncBus` design choice.** The player stores mutate synchronously (sometimes from non-React callbacks like expo-audio events). The user-state DB is async. `syncBus` decouples them: it holds an in-memory auth snapshot (pushed by `AuthContext` on status changes), buffers writes when the DB isn't ready, and is a no-op for unauthenticated users. Player stores call `enqueueFavoritesSync(ids)` / `enqueueReadingSessionSync(payload)` fire-and-forget — clean, sync, no auth check on the hot path.

3. **Day-one schema versioning.** `userState.db` ships with a `meta` table and `schema_version=1`. Sprint 3 retro flagged retrofit migration as a risk; Sprint 4 addressed it with two extra lines of code.

4. **Bundle-test before native-build.** `npx expo export` is dramatically cheaper than a full Xcode/Gradle build for catching JS-layer regressions. Adopted as a sprint-close pre-check.

5. **Branding-conformance comment trip.** Five doc-comment matches for "Bayaan" tripped the lint (it can't tell comments from code). Rephrased to "upstream" — same meaning, clean lint. Backlog item: decide whether to teach the lint to skip comments or accept the current "no Bayaan in comments either" rule.

## What's next (Sprint 5 — start here)

**Sprint 5 has not been kicked off yet.** Run the `qariah-sprint-kickoff` skill at the start of the new session — it will create the worktree, draft `planning/sprint-5-plan.md`, and review pending upstream syncs.

Sprint 5 is the **production-readiness** sprint:

1. **Production QF credentials** — email `developers@quran.com` ASAP. Mention Qariah's existing relationship + that v2 is the rebuild of the active prod app. Once received: replace `EXPO_PUBLIC_QF_CLIENT_ID` in `.env.local`, register `qariah://` redirect URI with QF, drop the `com.qariah.app` secondary URL scheme from `app.config.ts`.

2. **R2 custom domain** swap. Currently using `pub-7672860e....r2.dev`. To switch to `qariah-storage.xyz`: domain on Cloudflare nameservers → R2 bucket → Settings → Custom Domains → Connect Domain. After that, sed-replace catalog server URLs in `assets/data/catalog.json` and re-run `verify-catalog-urls.ts` (now with magic-byte sniffing).

3. **PostHog production config + Sentry source-maps.** Move `EXPO_PUBLIC_POSTHOG_API_KEY` to the prod env. Re-add `sentry.properties` for source-map upload (was dropped during `expo prebuild --clean` per Sprint 0 ledger row).

4. **Play Store + App Store listing metadata.** Rewrite `android/app/src/main/play/` for Qariah branding (was dropped from the inherited Bayaan listing per Sprint 0). Author equivalent App Store metadata.

5. **First-launch onboarding QA against prod.** Full sign-in → migration shim seeds local state → favorites/reading-session round-trips through QF. End-to-end OAuth + user-data API verification with a real signed-in user.

6. **First TestFlight build.** iOS native archive + upload via `npm run ios:archive:upload`. Validate on at least one external device.

7. **Boot-gate iOS + Android.**

**Capacity:** ~1 week. If the QF prod creds email gets a slow response (>3 days), Sprint 5 spills into Sprint 6 with the remaining production-listing tasks.

## Standing rules (don't break)

1. **Multi-tenant first.** Run `upstream-first-refactor-check` skill before any divergent change. Default to upstreaming.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`; never delete code that exists in upstream.
3. **DIVERGENCE_LEDGER.md is single source of truth.** Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate** (currently GREEN). The lint can't tell comments from code — write around "Bayaan" in comments too (use "upstream" or "inherited upstream layout").
5. **Boot-gate on iOS + Android is non-negotiable** for closing a sprint with code changes. Pre-build with `npx expo export --platform ios|android` for fast JS-layer regression catch.
6. **No force-push, no `--no-verify`, no commit amends.**
7. **Never `cat` an env file with secrets.** Use `wc -l` + `sed -E 's/(=.{4}).+/=\1<...>/'` for shape verification.
8. **Worktree path discipline.** `~/claude/qariah-v2-sprint-N` per sprint. Canonical persistent dir is `~/claude/qariah-v2`. The `~/gemini/qariah*` directories are unrelated legacy Flutter — never edit those for v2 work.
9. **(Sprint 3) HEAD-200 is not catalog verification.** Always sniff magic bytes when validating content. The hardened `migrate-v3-to-r2.ts` does this by default; the augmented `verify-catalog-urls.ts` does too (default ON; `--no-sniff` opts out).
10. **(Sprint 3) `.gitignore config.ts` rule.** Upstream `.gitignore` ignores ALL files named `config.ts`. Add a negation exception for any Qariah-only `config.ts` that should be tracked.
11. **(Sprint 4) `npx expo export` before `npm run ios|android`.** Cheapest pre-build JS-layer regression check.
12. **(Sprint 4) Verify "where state X is persisted" claims against the codebase.** Don't lean on a sprint plan's claim about a storage key without `grep -rn "setItem.*<key>"` to confirm the actual write site.
13. **(Sprint 4) `@ai`-tagged comments on minimal-touch upstream seams.** When wiring an auth-gated side-effect into an inherited file, prefix the new lines with `// @ai Qariah-only` and the gating reason.
14. **(Sprint 4) Day-one schema versioning** for any new SQLite DB. A `meta` table + `schema_version` write at first init costs two extra lines and saves a migration retrofit later.

## Build environment notes (apply on every cold start)

- **ffmpeg required for `migrate-v3-to-r2.ts`** when `--apply` and not `--allow-non-mp3`. Install with `brew install ffmpeg`. Already on the dev machine.
- **Android:** export `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home` and `ANDROID_HOME=$HOME/Library/Android/sdk` before `npm run android`. **Java 25 breaks CMake** — pin to 21. `android/local.properties` is now auto-written by `postinstall` (Sprint 4) — no manual step.
- **iOS:** `npm run ios` already wraps with `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. On a worktree switch, run `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install --project-directory=ios` to fix "sandbox not in sync."
- **Imports from `app.config.ts`** must resolve as `.js` at runtime (Expo CLI doesn't recursively transpile TS imports). Pattern: `.js` runtime + `.d.ts` types — `config/branding.{js,d.ts}` is canonical.
- **URL schemes:** when adding additional schemes, set them via the top-level `scheme: [...]` array in `app.config.ts`. Do NOT also set `infoPlist.CFBundleURLTypes.CFBundleURLSchemes` — they collide and break expo-share-intent.
- **Metro orphan port 8081:** if a previous worktree's `npm run ios` leaves Metro running, the next `npm run ios` from a different worktree goes non-interactive and fails. Fix: `lsof -ti:8081 | xargs kill -9`.
- **AWS SDK timeouts** (Sprint 3 carry-over, still open): for the next full migration, bump `requestTimeout: 60000, connectionTimeout: 30000` in `r2Client()` — Sprint 3's first ~16MB upload hit `read ETIMEDOUT` once with default timeouts.

## Open follow-ups (not blocking Sprint 5 directly, but feed into it)

- **Email `developers@quran.com`** for prod QF creds. **Critical-path for Sprint 5** — start the email exchange before the kickoff if possible.
- **RFC-007** ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235)) — monitor for Osman's review. If accepted, the call-site goodwill PRs (3 one-line changes) follow.
- **Custom domain on R2.** See Sprint 5 item #2 above.
- **Spawned task: report v3 API leak.** `GET /reciters` returns each reciter's `qf_access_token` in the response. Likely an api-v3 oversight.
- **Branding-conformance lint policy decision.** Comment-aware allowlist or accept current "no Bayaan in comments either" rule.
- **`tsx` vs `ts-node`** mismatch in HANDOFF / docstrings vs `package.json` (Sprint 3 carry-over). Cosmetic — defer to v2.x grooming.
- **Add `npx expo export` to `qariah-post-sprint` skill** as a pre-build smoke step. Sprint 4 lesson.

## How to start the next session

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the Sprint 4 worktree (already merged)
git worktree remove ../qariah-v2-sprint-4 2>/dev/null || true
git branch -d sprint-4-qariah-user-state-sync 2>/dev/null || true

# 3. Create a fresh Sprint 5 worktree off qariah-main
git worktree add ../qariah-v2-sprint-5 -b sprint-5-qariah-prod-readiness qariah-main

# 4. Cold-start dependencies in the new worktree
cd ../qariah-v2-sprint-5
cp ~/claude/qariah-v2/.env.local . 2>/dev/null || echo "Manual: write CF_* + QF_* keys into .env.local (or proceed without — auth defaults to public dev client)"
npm install
# (postinstall now auto-writes android/local.properties — no manual step)
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/retro-sprint-4.md`.
>
> Sprint 4 closed: `services/userState/` shipped (typed QF user-data API wrappers + SQLite cache + offline queue + concept mapping + migration shim + UserStateProvider wired into app/_layout.tsx). Sprint 0 carry-overs landed (npm env-prefix, postinstall local.properties bootstrap, wait-for-app-launch.sh). Stretch: verify-catalog-urls.ts now sniffs magic bytes. Boot-gate verified iOS + Android via expo export + native builds (`LOG [userState] DB ready` observed in iOS Metro output, Android `BUILD SUCCESSFUL in 1m 10s`).
>
> Run the `qariah-sprint-kickoff` skill to draft `planning/sprint-5-plan.md`. Sprint 5 = production readiness: (1) email developers@quran.com for prod QF client credentials and migrate from the public dev client `184475da-...` once received; (2) R2 custom domain swap (`qariah-storage.xyz`); (3) PostHog production API key + Sentry source-map upload (re-add `sentry.properties` per Sprint 0 ledger); (4) Play Store + App Store listing metadata (rewrite `android/app/src/main/play/` for Qariah branding, equivalent App Store metadata); (5) end-to-end first-launch onboarding QA with a real signed-in user against the new prod creds — exercises QF user-data API plumbing built in Sprint 4; (6) first TestFlight build via `npm run ios:archive:upload`; (7) boot-gate iOS + Android + retro.
>
> Standing rules carrying into Sprint 5 (additions in Sprint 4): run `upstream-first-refactor-check` before any divergent change; never `cat` an env file with secrets (use `wc -l` + shape-redacting sed); worktree discipline (`~/claude/qariah-v2` canonical, `~/claude/qariah-v2-sprint-5` this sprint, `~/gemini/qariah*` are unrelated legacy Flutter); HEAD-200 is not catalog verification (always sniff magic bytes — `verify-catalog-urls.ts` does this by default now); `.gitignore` blanket `config.ts` rule means any new Qariah `config.ts` needs a negation exception; **NEW(S4):** run `npx expo export --platform ios|android` before any native build for fast JS-layer regression catch; **NEW(S4):** verify "where state X is persisted" claims against the codebase before integration; **NEW(S4):** `@ai`-tag any minimal-touch upstream seams; **NEW(S4):** day-one schema versioning for new SQLite DBs.
>
> Reference for Sprint 5 prod-creds work: `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` (endpoints, scopes, auth header convention). The prod auth/api endpoints are documented but not yet exercised; treat the first end-to-end OAuth round-trip as exploratory and budget ~1h for friction.

---

**Last updated:** 2026-05-04, end of Sprint 4 close session.
**Next session starting point:** create fresh worktree `~/claude/qariah-v2-sprint-5` from `qariah-main` per the commands above; run `qariah-sprint-kickoff` skill first.
