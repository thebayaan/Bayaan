# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

Read this once at session start. From then on the in-repo `CLAUDE.md`, `planning/retro-sprint-2.md`, `DIVERGENCE_LEDGER.md`, and the upcoming `planning/sprint-3-plan.md` (drafted by the kickoff skill) are your operational source of truth.

---

## State at handoff (2026-05-03, end of session)

- **Sprint 2 — CLOSED** (boot-gate ✓ both platforms). All 4 stories shipped:
  - S2.1 — R2 migration (script + actual run; catalog server URLs updated to R2 public URL; HEAD-200 verified)
  - S2.2 — `services/auth/` QF OAuth via PKCE direct to QF Hydra IdP (no backend)
  - S2.3 — Onboarding pages conformed + `app/onboarding/` first-launch sign-in flow
  - S2.4 — Boot-gate verified iOS + Android
  - Retro: [`planning/retro-sprint-2.md`](planning/retro-sprint-2.md).
- **Branch state:** `origin/qariah-main` is at the Sprint 2 close commit. Sprint 3 starts with a fresh worktree at `~/claude/qariah-v2-sprint-3`.
- **R2 audio CDN live.** `qariah-audio` bucket at `https://pub-7672860e80264854b543f2298b587464.r2.dev`. Catalog `server` URLs in `assets/data/catalog.json` updated to point there. The bucket is fronted by Cloudflare; long-term plan is to add `qariah-storage.xyz` as a Custom Domain (R2 → bucket → Settings → Custom Domains; requires DNS on Cloudflare nameservers).
- **QF OAuth functional in dev.** Public dev client id `184475da-...` is committed in `services/auth/config.ts`. The OAuth callback uses `com.qariah.app:/quranoauth2redirect` because that's what's registered with the dev client. `com.qariah.app` is now a secondary URL scheme alongside `qariah://`. Sprint 5 swaps to fresh prod creds with a `qariah://` redirect.
- **Branding-conformance lint is GREEN.** Sprint 1's discipline carried — comments referencing the upstream project use "upstream" rather than "Bayaan" so we don't need to grow the path allowlist.
- **Workspace cleanup done:** `~/claude/qariah-v2-sprint-1` orphan dir removed (4.6 GB freed). `~/claude/qariah` (pre-fork RN rewrite) still has a `.claude/` subdir — left in place for now, archive properly in Sprint 5 wind-down.

## What just happened (Sprint 2)

This session ran the full sprint cycle from kickoff to close in one pass:

1. **Sprint 2 plan + worktree** — created `~/claude/qariah-v2-sprint-2` from `qariah-main`; drafted `planning/sprint-2-plan.md` with R2 deferred (later un-deferred when creds arrived); pre-flight reviewed upstream + ledger.

2. **S2.2 QF OAuth scaffolding** (services/auth/ — 6 files, ~500 lines):
   - `config.ts` — env-driven QF endpoints; defaults to public dev client id (`184475da-e69c-460b-97f1-843c2fc86d26`).
   - `tokenStore.ts` — expo-secure-store wrapper (Keychain / EncryptedSharedPreferences); 1-row-per-field for cheap individual reads.
   - `pkce.ts` — code_verifier + S256 challenge using expo-crypto (no Node crypto dependency).
   - `qfOAuth.ts` — direct PKCE flow against QF Hydra; defensive redirect-URL parsing for non-hierarchical schemes (`com.qariah.app:/...`); refresh-token rotation; `getValidAccessToken()` auto-refreshes expired tokens.
   - `AuthContext.tsx` — React provider; hydrates on mount; `status: 'loading' | 'unauthenticated' | 'authenticated'`.
   - `index.ts` — barrel export so callers do `import {useAuth} from '@/services/auth'`.
   - Wired `<AuthProvider>` into `app/_layout.tsx`. Added `com.qariah.app` as secondary URL scheme via `app.config.ts` top-level `scheme: [branding.scheme, OAUTH_CALLBACK_SCHEME]` (Expo auto-generates iOS CFBundleURLSchemes + Android intent filters).

3. **S2.3 Onboarding rewrite**:
   - `data/onboardingPages.ts` filtered: dropped `adhkar`, `uploads`, `wbw`, `verse-interactions` pages (gated off in Qariah). Rewrote `welcome` page: "Hear the Qurʾan in her voice — the first Qurʾan app celebrating contemporary female reciters." Added `reciters` page introducing the curated 4.
   - `app/onboarding/` stack: `_layout.tsx` (Stack), `index.tsx` (welcome), `sign-in.tsx` (QF sign-in with skip), `done.tsx` (mark onboarded + replace into tabs).
   - `services/onboarding/onboardingState.ts` — AsyncStorage `@qariah:onboarded` flag.
   - `app/_layout.tsx` redirect: in the same effect that handles mushaf-restore, check `isOnboarded()` first; if not, `router.replace('/onboarding')`. Onboarding always wins over mushaf-restore.

4. **S2.1 R2 migration** (initially deferred, then completed when creds rotated mid-sprint):
   - `scripts/migrate-v3-to-r2.ts` — reads catalog.json, looks up reciter v3 ObjectIds by name, paginates `/recitations?limit=100&page=N`, narration-matches by recitation_style.name keyword, downloads from `recitation.file`, uploads to R2 at `reciters/{slug}/{narration}/{NNN}.mp3`. Handles dedup, dry-run mode, `--reciter` filter, `--skip-existing`.
   - First R2 cred attempt: signature mismatch (confirmed via manual AWS Sig V4 — not an SDK quirk). Omar rotated the CF API token; new creds verified via `ListBucketsCommand`.
   - Migration ran: 245 files (Zaynab Hafs 114 / Muna Hafs 62 / Hajar Warsh 44 / Safa Qaloon 24 / Safa Susi 1).
   - Updated `assets/data/catalog.json` `server` URLs from `https://s3.us-east-1.wasabisys.com/qariah-storage.xyz/...` to `https://pub-7672860e80264854b543f2298b587464.r2.dev/...`.
   - Ran `scripts/verify-catalog-urls.ts` — 245/245 HEAD-200 pass.

5. **S2.4 Boot-gate + close**:
   - First iOS build failed with `[expo-share-intent] Incompatibility found`: had double-registered URL schemes (top-level `scheme: [...]` array AND explicit `infoPlist.CFBundleURLTypes.CFBundleURLSchemes`). Fixed by removing the explicit infoPlist override and relying on Expo's auto-generation from the top-level `scheme` array.
   - iOS clean on iPhone 16 Pro Sim. Android clean on emulator.
   - Verified onboarding stack renders, sign-in opens QF in-browser, skip path lands on tabs. Audio playback verified against R2 URLs.

## What's next (Sprint 3 — start here)

**Sprint 3 has not been kicked off yet.** Run the `qariah-sprint-kickoff` skill at the start of the new session — it will create the worktree, draft `planning/sprint-3-plan.md`, and review pending upstream syncs.

Per Sprint 2 retro preview, Sprint 3 builds the user-state sync layer:

1. **S3.1 — `services/userState/` typed wrappers** over QF user-data API: `/collections`, `/bookmarks`, `/reading-sessions`, `/preferences`. Read endpoints first; writes in S3.2.
2. **S3.2 — Local SQLite write-through cache + offline write queue.** The app must work offline; writes queue and replay when connectivity returns. Last-write-wins conflict policy.
3. **S3.3 — Map Qariah concepts → QF resources.** Favorites → `collection.__default__` + bookmarks. Last-played → `reading-session`. Default reciter / theme / preferences → `preferences` (JSON-string for non-trivial shapes).
4. **S3.4 — Migration shim.** One-shot import on first sign-in: pull existing user state from api-v2 (where Flutter prod users live) and seed QF collections. Half-day implementation per backend plan.
5. **S3.5 — Boot-gate** + retro.

Reference: `planning/qariah-v2-backend-plan.md` (QF resource mapping table); `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` if/when re-authored (it's currently absent from memory; create from `qariah-v2-backend-plan.md` + the qariahClient.ts archived patterns).

## Standing rules (don't break)

1. **Multi-tenant first.** Run `upstream-first-refactor-check` skill before any divergent change. Default to upstreaming. Sprint 1 lesson held in Sprint 2 — comments using "upstream" instead of "Bayaan" kept lint GREEN without growing the allowlist.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`; never delete code that exists in upstream.
3. **DIVERGENCE_LEDGER.md is single source of truth.** Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate** (currently GREEN). No hardcoded "Bayaan" / "thebayaan.com" outside `config/branding.{js,d.ts}` or the workflow allowlist.
5. **Boot-gate on iOS + Android is non-negotiable** for closing a sprint. Typecheck-passing is not enough.
6. **No force-push, no `--no-verify`, no commit amends.** Always new commits.
7. **Never `cat` an env file with secrets.** Use `wc -l` + shape-redacting sed (`s/(=.{4}).+/=\1<...>/`). Sprint 2 lesson — caught a transcript leak that required rotating the R2 secret.
8. **Worktree path discipline.** `~/claude/qariah-v2-sprint-N` per sprint. The canonical persistent dir is `~/claude/qariah-v2`. The `~/gemini/qariah*` directories are unrelated legacy Flutter codebases — never edit those for v2 work.

## Build environment notes (apply on every cold start)

- **Android:** export `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home` and `ANDROID_HOME=$HOME/Library/Android/sdk` before `npm run android`. **Java 25 breaks CMake** — pin to 21. Confirm `android/local.properties` exists (gitignored, write fresh per checkout). adb broken-pipe fallback: `adb -s emulator-5554 install -r -d --user 0 android/app/build/outputs/apk/debug/app-debug.apk` then `adb shell am start -n com.qariah.app/.MainActivity`.
- **iOS:** `npm run ios` already wraps with `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. On a worktree switch, run `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install --project-directory=ios` to fix "sandbox not in sync."
- **Imports from `app.config.ts`** must resolve as `.js` at runtime (Expo CLI doesn't recursively transpile TS imports). Pattern: `.js` runtime + `.d.ts` types — `config/branding.{js,d.ts}` is canonical.
- **URL schemes:** when adding additional schemes, set them via the top-level `scheme: [...]` array in `app.config.ts`. Do NOT also set `infoPlist.CFBundleURLTypes.CFBundleURLSchemes` — they collide and break expo-share-intent.
- **Metro orphan port 8081:** if a previous worktree's `npm run ios` leaves Metro running, the next `npm run ios` from a different worktree goes non-interactive and fails. Fix: `lsof -ti:8081 | xargs kill -9`.

## Open follow-ups (not blocking Sprint 3)

- **Email `developers@quran.com`** for production QF `client_id`/`client_secret` before Sprint 5. Mention Qariah's existing relationship + that v2 is the rebuild of the active prod app.
- **RFC-007** ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235)) — monitor for Osman's review. If accepted, the call-site goodwill PRs (3 one-line changes) follow.
- **Custom domain on R2.** Currently using `pub-7672860e....r2.dev`. To switch to `qariah-storage.xyz`, the domain needs to be on Cloudflare nameservers, then R2 → bucket → Settings → Custom Domains → Connect Domain. After that, sed-replace catalog server URLs.
- **Spawned task: report v3 API leak.** `GET /reciters` returns each reciter's `qf_access_token` in the response. Likely an api-v3 oversight — flag to backend team.
- **Sprint 0 retro carry-overs (still open):** add `LANG=en_US.UTF-8` prefix to `prebuild` script; bootstrap `android/local.properties` in `npm install`; build `scripts/wait-for-app-launch.sh` for boot-gate auto-detect.

## How to start the next session

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the Sprint 2 worktree (already merged)
git worktree remove ../qariah-v2-sprint-2 2>/dev/null || true
git branch -d sprint-2-qariah-r2-oauth-onboarding 2>/dev/null || true

# 3. Create a fresh Sprint 3 worktree off qariah-main
git worktree add ../qariah-v2-sprint-3 -b sprint-3-qariah-user-state-sync qariah-main

# 4. Cold-start dependencies in the new worktree
cd ../qariah-v2-sprint-3
echo "sdk.dir=$HOME/Library/Android/sdk" > android/local.properties
cp ../qariah-v2-sprint-2/.env.local . 2>/dev/null || cp ~/claude/qariah-v2/.env.local . 2>/dev/null || echo "Manual: write CF_* + QF_* keys into .env.local"
npm install
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read CLAUDE.md, then HANDOFF.md, then planning/retro-sprint-2.md.
>
> Sprint 2 is closed (boot-gate ✓ both platforms; OAuth scaffolding + onboarding flow shipped; R2 migration done; lint GREEN). Two open carry-overs from earlier: RFC-007 thebayaan/Bayaan#235 still in upstream review (not blocking); Sprint 0 retro action items (npm script env-prefix, local.properties bootstrap, boot-gate auto-detect script) — fold into Sprint 3 capacity if time.
>
> Run the `qariah-sprint-kickoff` skill to draft `planning/sprint-3-plan.md`. Sprint 3 scope per the retro preview: services/userState/ wrappers over QF user-data API, local SQLite write-through cache + offline queue, favorites/last-played/preferences mapping, one-shot api-v2 → QF migration shim, boot-gate.
>
> Run `upstream-first-refactor-check` before any divergence. New rule from Sprint 2: never `cat` an env file with secrets — use shape-redacting sed instead. Worktree path discipline: only `~/claude/qariah-v2` (canonical) and `~/claude/qariah-v2-sprint-N` (per-sprint) exist for v2 work; `~/gemini/qariah*` are unrelated.

---

**Last updated:** 2026-05-03, end of Sprint 2 close session.
**Next session starting point:** create fresh worktree `~/claude/qariah-v2-sprint-3` from `qariah-main` per the commands above; run `qariah-sprint-kickoff` skill first.
