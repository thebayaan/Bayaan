# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

Read this once at session start. From then on the in-repo `CLAUDE.md`, `planning/retro-sprint-5.md`, `planning/sprint-5-user-state-options.md`, `planning/adr-qariah-0003-user-state-backend.md`, and `DIVERGENCE_LEDGER.md` are your operational source of truth.

---

## State at handoff (2026-05-06, end of Sprint 5)

- **Sprint 5 — CLOSED.** Production readiness landed: R2 custom domain (`new.qariah-storage.xyz`), PostHog + Sentry env-wiring, Play + App Store listing copy, fork-agnostic iOS archive helper, version bump 2.2.0 → 3.1.0, **first TestFlight upload of v3.1.0 build 788** to App Store Connect (4 internal testers added). Catalog backfilled 4 → 63 reciters (245 → 1,301 recitations).
- **Two pivots mid-sprint:**
  1. **S5.1 → ADR-0003.** End-to-end QA against QF prelive surfaced that the QF user-data API does not fit Qariah's schema (favorites / default reciter / default rewayah have no QF resource that accepts them). Sprint 4's `services/userState/` plumbing was correct in shape but pointed at the wrong backend.
  2. **Mid-sprint → Option A.** Deeper review of v1's actual prod architecture revealed it is api-v2 (MongoDB) + QF-as-IdP-proxied, not QF user-data API at all. Rather than rush a refactor against api-v2 in Sprint 5, we landed Option A: **local-only state for v2.0; hide QF sign-in UI; defer Option C (api-v2 sync + QF auth bridge) to a future sprint.** See `planning/sprint-5-user-state-options.md` for the rationale + the ~5–7 day plan sketch for the deferred sprint.
- **What shipped (12 commits + retro, e97e93d → 200a9aa):**
  - `services/auth/qfOAuth.ts` — confidential-client OAuth (`client_secret_basic` + bare-name scopes `preference` not `preference.read`); fixed Sprint 4's pure-PKCE 401s.
  - `assets/data/catalog.json` swapped to `https://new.qariah-storage.xyz/...` (apex `qariah-storage.xyz` reserved for legacy v1 Flutter app — still serving it).
  - 10 codec-mismatched audio keys repaired via `scripts/fix-codec-mismatches.mjs` (Sprint 2's heterogeneous-format leak that Sprint 3 only partially fixed).
  - PostHog + Sentry plugin verified-wired post-prebuild on both platforms (`sentry-xcode.sh` in Pods + `sentry.gradle` apply in `android/app/build.gradle`).
  - `android/app/src/main/play/listings/en-US/` (full Qariah copy) + `planning/app-store-listing.md` — listing copy revised to no-sign-in reality after Option A pivot.
  - `scripts/ios-archive.sh` (fork-agnostic, reads team-id from env) + `ios/ExportOptions.example.plist` (template; the real `ExportOptions.plist` is git-ignored).
  - `app/onboarding/index.tsx` welcome screen routes directly to `/onboarding/done` (sign-in screen unreachable but `app/onboarding/sign-in.tsx` preserved for future re-enable; `services/auth/` + `services/userState/` providers stay mounted but idle).
  - **Catalog backfill (bonus):** `scripts/generate-catalog.mjs` regenerated catalog.json from api-v3, surfaced 5 new narration types (`shuba`, `duri`, `khalaf`, `kisai`, `bazzi`) — added to `migrate-v3-to-r2.ts:matchesNarration()`. Migration ran clean on first attempt (1,056 new files; 0 failures, 0 codec mismatches). R2 bucket grew 5.17 GB → 14.33 GB.
  - **`scripts/migrate-v3-to-r2.ts:transcodeToMp3()` bug fix:** Sprint 3's pipe-mode transcode had a latent `spawnSync({input})` deadlock above the OS pipe buffer (~64 KB on macOS); Sprint 5's larger files exposed it. Switched to temp-file I/O.
  - `planning/adr-qariah-0003-user-state-backend.md` (decided Option A) + `planning/sprint-5-user-state-options.md` + `planning/retro-sprint-5.md`.
- **Branch state:** `sprint-5-qariah-prod-readiness` at `200a9aa` (retro + lint fix). Fast-forward merged to `qariah-main` at sprint close.
- **Branding-conformance lint:** GREEN. Caught one comment-trip during close (`scripts/migrate-v3-to-r2.ts:234` "upstream Bayaan convention" → "upstream convention").
- **Boot-gate evidence:**
  - iOS: `npx expo export --platform ios` GREEN (49 MB hbc) + TestFlight upload of v3.1.0 build 788 succeeded (App Store Connect processing complete; 4 internal admin testers).
  - Android: `npx expo export --platform android` GREEN (49 MB hbc) + `npm run android` → `BUILD SUCCESSFUL in 27s`. (App-launch-past-splash had been verified end-to-end during S5.1 itself; current-sprint changes after that are config / native-prebuild only — same pattern as Sprint 4 close.)

## What just happened (Sprint 5 highlights)

1. **S5.1 caught the architectural mismatch BEFORE TestFlight.** The Sprint 4 retro item #1 ("end-to-end QA on prelive") fired exactly as designed. Better to discover ADR-0002's user-data sync was wrong on day 1 than after 1,000 v2 users had built up local state expecting cloud sync.

2. **Don't trust archived planning docs about "where prod state lives."** quran-core's archive said QF was the user-data backend. The actual v1 prod deploy uses api-v2 (MongoDB) with QF as IdP only. A 30-min source code audit of the live api-v2 service in Sprint 5 corrected three days of incorrect assumptions. **Standing rule:** for any "where state X lives in prod" question, audit the actual running service before designing.

3. **Reversibility-first defer.** Option A is one line of routing code in `app/onboarding/index.tsx`. The Sprint 4-5 plumbing stays in tree, idle. The future sprint flips the switch + does the api-v2 wire-format adaption (`services/userState/qfApiClient.ts` → `qariahApiClient.ts`).

4. **Catalog backfill via api-v3 → R2.** What looked like a "stretch goal" became the most user-visible change of the sprint: the curated reciter set went from 4 to 63 (the full active catalogue). 1,056 new files transcoded + uploaded with 0 failures, validating Sprint 3's magic-byte sniff + the Sprint 5 pipe → temp-file fix.

5. **Version-bump trap.** First TestFlight upload as v2.2.0 was rejected because v1 Flutter shipped 3.0.1 on the same `com.qariah.app` record years ago. Bumped to 3.1.0. **Standing rule:** when forking on top of an existing app record, audit the prior store version line BEFORE the first upload.

6. **`spawnSync({input})` deadlock.** Sprint 3 hardening had a latent bug: pipe stdin/stdout deadlocks above the OS pipe buffer (~64 KB on macOS). Sprint 3's actual fix used a one-shot temp-file script that bypassed the pipe path entirely; the original pipe path was never exercised on a >64 KB file until Sprint 5. Result: ffmpeg saw ~0 bytes, emitted a 150-byte empty MP3, the calling code uploaded it to R2 (replacing real audio). Caught quickly via the magic-byte verify, fixed by porting the temp-file pattern in.

## What's next (Sprint 6 — start here)

**Sprint 6 has not been kicked off yet.** Run the `qariah-sprint-kickoff` skill at the start of the new session.

The default Sprint 6 candidates, in rough priority order:

1. **External TestFlight + first user feedback.** v3.1.0 build 788 is currently with internal admin testers only. Add external testers; collect feedback on the local-only experience. **This is the gate for prioritizing Option C** (the deferred user-state sync). If user feedback says "I lost all my favorites!", Option C jumps to the top of the backlog. If users don't notice, Option C stays deferred.

2. **Sprint 0 carry-overs still pending:** there are still a few that didn't make Sprint 5 — review `DIVERGENCE_LEDGER.md` Sprint 0 rows for status, especially the App Store Connect graphics (still placeholder).

3. **Play Store internal track upload.** Listing copy is authored (`android/app/src/main/play/listings/en-US/`). Need to actually run the Play Console upload + create the internal track + invite testers. Equivalent to the iOS TestFlight step but for Android.

4. **(Maybe) Option C — user-state sync against api-v2.** ~5–7 work-days. See `planning/sprint-5-user-state-options.md` "Future-sprint plan sketch" for the breakdown. Pre-requisites: locate api-v2 source code, audit its endpoint surface, document in `~/.claude/projects/.../memory/reference_qariah_api_v2.md`. Defer until user feedback signals it's needed.

5. **Branding-conformance comment-aware allowlist.** Tripped twice now (Sprint 4 + Sprint 5). Either teach the lint to skip comment lines or accept the standing-rule rephrase. ~30 min decision either way.

6. **External-tester crash surfacing.** Sentry is wired but not battle-tested. First real crash from an external tester is the verification.

**Capacity estimate:** highly dependent on which subset above gets prioritized. (1) + (2) + (3) is ~2 days; adding (4) makes it a full sprint.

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
15. **(Sprint 5) Audit the actual running prod service before designing.** Don't trust archived planning docs about "where state X lives in prod." Sprint 5's user-state pivot was caused by trusting quran-core's stale README claim about QF as the user-data backend.
16. **(Sprint 5) `spawnSync({input})` deadlocks above ~64 KB.** For ffmpeg / sharp / any binary subprocess, use the temp-file pattern: write to `os.tmpdir()`, pass the path, clean up in `finally`.
17. **(Sprint 5) Version-bump audit before first store upload on a fork-on-existing-record.** Bump `CFBundleShortVersionString` ABOVE the highest-shipped store version BEFORE the first TestFlight / Play upload.
18. **(Sprint 5) `ios/ExportOptions.plist` is a build artifact.** Git-ignore it. Ship `ExportOptions.example.plist` as the template.

## Build environment notes (apply on every cold start)

- **ffmpeg required for `migrate-v3-to-r2.ts`** when `--apply` and not `--allow-non-mp3`. Install with `brew install ffmpeg`. Already on the dev machine.
- **Android:** export `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home` and `ANDROID_HOME=$HOME/Library/Android/sdk` before `npm run android`. **Java 25 breaks CMake** — pin to 21. `android/local.properties` is now auto-written by `postinstall` (Sprint 4) — no manual step.
- **Android emu can't reach host LAN IP for Metro:** if the dev build errors on `Unable to download asset from url: http://192.168.x.y:8081/...`, run `adb -s <emulator-id> reverse tcp:8081 tcp:8081` to map the emulator's localhost to the host's Metro server.
- **iOS:** `npm run ios` already wraps with `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. On a worktree switch, run `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install --project-directory=ios` to fix "sandbox not in sync."
- **Imports from `app.config.ts`** must resolve as `.js` at runtime (Expo CLI doesn't recursively transpile TS imports). Pattern: `.js` runtime + `.d.ts` types — `config/branding.{js,d.ts}` is canonical.
- **URL schemes:** when adding additional schemes, set them via the top-level `scheme: [...]` array in `app.config.ts`. Do NOT also set `infoPlist.CFBundleURLTypes.CFBundleURLSchemes` — they collide and break expo-share-intent.
- **Metro orphan port 8081:** if a previous worktree's `npm run ios` leaves Metro running, the next `npm run ios` from a different worktree goes non-interactive and fails. Fix: `lsof -ti:8081 | xargs kill -9`.
- **AWS SDK timeouts** (Sprint 3 carry-over, validated clean in Sprint 5's 1,056-file backfill): for the next full migration, bump `requestTimeout: 60000, connectionTimeout: 30000` in `r2Client()` if needed. Sprint 5's run completed without timeouts at default settings, but Sprint 3's 16 MB upload tripped once.

## Open follow-ups (not blocking Sprint 6 directly, but feed into it)

- **Locate api-v2 source code.** Pre-requisite for Option C (deferred user-state sync). User has been asked once in-session; awaiting answer.
- **External TestFlight testers.** v3.1.0 build 788 is internal-only today.
- **Play Store internal track upload.** Listing copy ready; need the actual upload + tester invite.
- **App Store Connect graphics.** Currently placeholders. Need real icon + screenshots from design.
- **RFC-007** ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235)) — monitor for Osman's review.
- **Spawned task: report v3 API leak.** `GET /reciters` returns each reciter's `qf_access_token` in the response. Likely an api-v3 oversight. Even more relevant now that v3 is the catalog source for v2.
- **Branding-conformance lint policy decision.** Comment-aware allowlist or accept current "no Bayaan in comments" rule.

## How to start the next session

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the Sprint 5 worktree (already merged)
git worktree remove ../qariah-v2-sprint-5 2>/dev/null || true
git branch -d sprint-5-qariah-prod-readiness 2>/dev/null || true

# 3. Create a fresh Sprint 6 worktree off qariah-main
git worktree add ../qariah-v2-sprint-6 -b sprint-6-qariah-{descriptor} qariah-main

# 4. Cold-start dependencies in the new worktree
cd ../qariah-v2-sprint-6
cp ~/claude/qariah-v2/.env.local . 2>/dev/null || echo "Manual: write CF_* + QF_* keys into .env.local"
npm install
# (postinstall auto-writes android/local.properties — no manual step)
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/retro-sprint-5.md`, then `planning/sprint-5-user-state-options.md`.
>
> Sprint 5 closed: production-readiness landed (R2 custom domain `new.qariah-storage.xyz`, PostHog + Sentry env-wiring, Play + App Store listing copy, fork-agnostic iOS archive helper, version bump 2.2.0 → 3.1.0, **first TestFlight upload of v3.1.0 build 788** to internal admin testers). Two pivots: S5.1 surfaced QF user-data API doesn't fit Qariah's schema → ADR-0003; mid-sprint review of v1 prod arch corrected ADR-0003's recommendation → Option A (local-only for v2.0; hide QF sign-in UI; Option C deferred). Catalog backfilled 4 → 63 reciters / 245 → 1,301 recitations as a bonus. Boot-gate verified iOS + Android.
>
> Sprint 6 priorities are open — defer to user. Default candidates in order: (1) external TestFlight + first user feedback (gates Option C prioritization); (2) Play Store internal track upload; (3) App Store Connect graphics; (4) maybe Option C user-state sync against api-v2 (~5–7 days, prereq is locating api-v2 source); (5) branding-conformance comment-aware allowlist; (6) Sprint 5 carry-overs.
>
> Run the `qariah-sprint-kickoff` skill once the user picks scope.
>
> Standing rules carrying into Sprint 6 (Sprint 5 additions): **NEW(S5):** audit the actual running prod service before designing — don't trust archived planning docs about where state X lives; **NEW(S5):** `spawnSync({input})` deadlocks above ~64 KB — use the temp-file pattern for ffmpeg / sharp / etc.; **NEW(S5):** version-bump audit before first store upload on a fork-on-existing-record; **NEW(S5):** `ios/ExportOptions.plist` is a build artifact — git-ignore it. (All Sprint 0–4 standing rules continue to apply — see `CLAUDE.md` and the rules section above.)

---

**Last updated:** 2026-05-06, end of Sprint 5 close session.
**Next session starting point:** create fresh worktree `~/claude/qariah-v2-sprint-6` from `qariah-main` per the commands above; ask user for Sprint 6 scope; run `qariah-sprint-kickoff` skill.
