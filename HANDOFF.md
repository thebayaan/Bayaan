# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

Read this once at session start. From then on the in-repo `CLAUDE.md`, `planning/retro-sprint-1.md`, `DIVERGENCE_LEDGER.md`, and the upcoming `planning/sprint-2-plan.md` (drafted by the kickoff skill) are your operational source of truth.

---

## State at handoff (2026-05-03, end of session)

- **Sprint 1 — CLOSED** (boot-gate ✓ both platforms). All 5 stories shipped:
  - S1.1 catalog.json, S1.2 catalog loader, S1.3 feature-flag gates, S1.4 branding-string refactor (CI lint GREEN), S1.5 boot-gate + close.
  - Retro: [`planning/retro-sprint-1.md`](planning/retro-sprint-1.md).
- **Post-merge bug fixes landed** on `qariah-main` (commits `13c3b56`, `a253e0d`):
  - Home screen reciter rows were empty — `getCuratedReciters()` aliased to `getBayaanOriginalsReciters()` which filters by hardcoded Bayaan reciter names. Fixed to return all `RECITERS`.
  - Rewayah filter pills broken — `catalog.json` used non-canonical transliterations (`"Hafs 'an 'Asim"`) that didn't match Bayaan's exact-string `resolveRewayatName()` registry. **Conformed catalog.json to Bayaan's transliteration standard** (`"Hafs A'n Assem"`, `"Warsh A'n Nafi'"`, `"Qalon A'n Nafi'"`, `"Assosi A'n Abi Amr"`); `data/rewayat.ts` is now identical to upstream Bayaan.
  - Ambient sounds re-enabled (`featureFlags.ambientAudioOverlay: true`) — was dropped during S1.3 but the Bayaan UI for it is good and we want it.
- **RFC-007 sent upstream** — [`thebayaan/Bayaan#235`](https://github.com/thebayaan/Bayaan/pull/235): app-layer multi-tenancy seams (`config/branding`, `config/featureFlags`, `CatalogProvider`). Zero behavior change for Bayaan; designed so Qariah's overrides become a clean drop-in once Osman adopts. Mirrored into Qariah at [`docs/rfcs/007-app-layer-multi-tenancy.md`](docs/rfcs/007-app-layer-multi-tenancy.md). **Not blocking Sprint 2.** When Osman accepts (or asks for revisions), the call-site migrations (`utils/shareUtils.ts`, settings screen, `services/emailService.ts`) become small goodwill PRs.
- **Branch state:** `origin/qariah-main` is at commit `f040107`.
  ```
  f040107 docs(rfc-007): mirror app-layer multi-tenancy RFC from Bayaan upstream
  a253e0d fix: conform catalog.json rewayah names to Bayaan transliteration standard
  13c3b56 fix: home-screen reciters + rewayah filter pills + ambient sounds
  a8d8fea docs(sprint-1): retro, ledger update, boot-gate verified iOS + Android
  5eebcd5 feat(S1.4): branding multi-tenant string refactor — CI lint green
  d2c0f1f feat(S1.3): activate feature flags at all gate sites
  b1d6b93 feat(S1.2): wire catalog loader to branding.catalog.{liveUrl,bundledFallback}
  60b9f7d feat(sprint-1/s1.1): author Qariah female-reciter catalog.json
  ```
- **Worktree:** Sprint 2 starts with a fresh sprint-coded worktree per the `qariah-sprint-kickoff` skill — see "How to start the next session" below. The Sprint 1 worktree (`~/claude/qariah-v2-sprint-1` on branch `sprint-1-qariah-catalog-multi-tenant`) was fast-forwarded into `qariah-main` and can be removed.
- **Branding-conformance lint is GREEN.** Keep it that way — any new hardcoded "Bayaan" / "thebayaan.com" string outside `config/branding.{js,d.ts}` (or the workflow allowlist) will fail CI.

## What just happened (Sprint 1 finish + RFC-007)

This session closed Sprint 1, fixed three post-merge bugs surfaced by user testing, and sent the multi-tenancy RFC upstream:

1. **Sprint 1 boot-gate verification + close** (commit `a8d8fea`):
   - Android required Java 21 explicitly (`JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home`) — Java 25 broke CMake for worklets, nitro, skia, expo-updates.
   - Android `adb install` dropped with "Broken pipe (32)" mid-install; manually re-ran `adb -s emulator-5554 install -r -d --user 0 app-debug.apk` then `am start`.
   - iOS clean on iPhone 16 Pro Sim. Both platforms launch past splash with Qariah identity + 4-reciter catalog visible.
   - Retro authored, ledger updated with all Sprint 1 divergences.

2. **User-tested bug fixes** (commits `13c3b56`, `a253e0d`):
   - Home screen empty → fix `getCuratedReciters` to return all `RECITERS` (the Bayaan-Originals name filter doesn't match any of Qariah's 4 reciters).
   - Rewayah filter pills broken → user explicitly chose "conform to Bayaan's transliteration" over "add Qariah aliases to upstream code." Reverted `data/rewayat.ts` to upstream-clean (zero diff) and renamed in `catalog.json` instead.
   - Ambient audio re-enabled.

3. **RFC-007 design + scaffolding** (Bayaan branch `rfc/app-layer-multi-tenancy`, commit `32bcf5f`; PR [#235](https://github.com/thebayaan/Bayaan/pull/235)):
   - `docs/rfcs/007-app-layer-multi-tenancy.md` — full RFC with motivation citing real Bayaan code (line numbers), 4 alternatives evaluated, migration table for follow-on call-site PRs.
   - Scaffolding: `config/branding.js` + `.d.ts`, `config/featureFlags.ts`, `types/CatalogProvider.ts`, `data/defaultCatalogProvider.ts`. All Bayaan defaults, zero behavior change. `tsc --noEmit` clean.
   - Mirrored into Qariah at `docs/rfcs/007-app-layer-multi-tenancy.md` (commit `f040107`) so the design lives in both repos.

## What's next (Sprint 2 — start here)

**Sprint 2 has not been kicked off yet.** Run the `qariah-sprint-kickoff` skill at the start of the new session — it will create the worktree, draft `planning/sprint-2-plan.md`, and review pending upstream syncs.

The retro previews these stories (subject to refinement during kickoff):

1. **S2.1 — Cloudflare R2 migration script** + `verify-catalog-urls.ts` HEAD-200 passing.
   - **Blocked on Omar:** R2 bucket name, CDN domain (`audio.qariah.app` planned), CORS policy, Wasabi access creds.
   - Source: `s3.us-east-1.wasabisys.com/qariah-storage.xyz/prod/{uuid}-{NNN}.mp3`. Target: `audio.qariah.app/reciters/{slug}/{narration}/{NNN}.mp3` (catalog.json `server` URLs already use this path shape; only DNS + storage are missing).

2. **S2.2 — QF OAuth flow** (`services/auth/`).
   - **Blocked on QF OAuth app credentials.** Email `developers@quran.com` for production `client_id`/`client_secret`. For dev, archived creds at `~/claude/quran-core-archived-sprint-10/api-v2/apps/app/src/config/qf.config.ts`.
   - PKCE flow per [`reference_qf_api.md`](../../.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md) (memory).

3. **S2.3 — Onboarding rewrite.** Replace the inherited Bayaan onboarding screens with Qariah's flow (sign-in via QF, choose default reciter from the curated 4, set notification + ambient prefs).

4. **S2.4 — Boot-gate post-merge + upstream multi-tenant follow-ons.**
   - If RFC-007 lands during Sprint 2: open the three call-site goodwill PRs to Bayaan (`utils/shareUtils.ts`, `app/(tabs)/(d.settings)/index.tsx`, `services/emailService.ts`).
   - If RFC-007 still in review: leave it; do not block Sprint 2.

If R2 creds aren't available at kickoff, **start with S2.3 (onboarding)** — it's pure UI work and unblocks user testing of the OAuth flow once S2.2 lands.

## Standing rules (don't break)

1. **Multi-tenant first.** Run `upstream-first-refactor-check` skill before any divergent change. Default to upstreaming. The "conform to Bayaan, not deviate" lesson from Sprint 1 catalog.json applies broadly.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`; never delete code that exists in Bayaan.
3. **DIVERGENCE_LEDGER.md is the single source of truth.** Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate** (currently GREEN). No hardcoded "Bayaan" / "thebayaan.com" outside `config/branding.{js,d.ts}` or the workflow allowlist.
5. **Boot-gate on iOS + Android is non-negotiable** for closing a sprint or shipping a PR. Typecheck-passing is not enough.
6. **No force-push, no `--no-verify`, no commit amends.** Always new commits.
7. **AGPL-3.0-or-later.** Source must remain open.

## Build environment notes (apply on every cold start)

- **Android:** export `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home` and `ANDROID_HOME=$HOME/Library/Android/sdk` before `npm run android`. **Java 25 breaks CMake** for native modules — pin to 21 explicitly. Confirm `android/local.properties` exists with `sdk.dir=$HOME/Library/Android/sdk` (gitignored, write fresh per checkout). If `adb install` shows "Broken pipe (32)", manually run `adb -s emulator-5554 install -r -d --user 0 android/app/build/outputs/apk/debug/app-debug.apk` then `adb shell am start -n com.qariah.app/.MainActivity`.
- **iOS:** `npm run ios` already wraps with `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. Don't strip it. On a worktree switch, run `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install --project-directory=ios` to fix "sandbox not in sync."
- **Imports from `app.config.ts`** must resolve as `.js` at runtime (Expo CLI doesn't recursively transpile TS imports). Pattern: `.js` runtime + `.d.ts` types — `config/branding.{js,d.ts}` is the canonical example.

## Open follow-ups (not blocking Sprint 2)

- Email `developers@quran.com` for production QF `client_id`/`client_secret` before Sprint 5.
- RFC-007 ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235)) — monitor for review; if Osman asks for changes, iterate. If accepted, the call-site goodwill PRs (3 one-line changes) follow.
- Sprint 0 retro action items still open: add `LANG=en_US.UTF-8` prefix to the `prebuild` npm script; add `android/local.properties` bootstrap to `npm install`; build a `scripts/wait-for-app-launch.sh` for boot-gate auto-detect.

## How to start the next session

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the Sprint 1 worktree (already merged)
git worktree remove ../qariah-v2-sprint-1 2>/dev/null || true
git branch -d sprint-1-qariah-catalog-multi-tenant 2>/dev/null || true

# 3. Create a fresh Sprint 2 worktree off qariah-main (per qariah-sprint-kickoff skill)
git worktree add ../qariah-v2-sprint-2 -b sprint-2-qariah-r2-oauth-onboarding qariah-main

# 4. Cold-start dependencies in the new worktree
cd ../qariah-v2-sprint-2
echo "sdk.dir=$HOME/Library/Android/sdk" > android/local.properties
npm install
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read CLAUDE.md, then HANDOFF.md, then planning/retro-sprint-1.md.
>
> We're at commit `f040107` on `qariah-main`. Sprint 1 is closed (boot-gate ✓ both platforms; catalog + feature gates + branding-string refactor all shipped; lint GREEN). Three post-merge bug fixes landed. RFC-007 (app-layer multi-tenancy seams) is open at thebayaan/Bayaan#235 — not blocking.
>
> Run the `qariah-sprint-kickoff` skill to draft `planning/sprint-2-plan.md`. Sprint 2 scope per the retro preview: S2.1 R2 migration (blocked on Omar's bucket/creds), S2.2 QF OAuth, S2.3 onboarding rewrite, S2.4 boot-gate + upstream call-site PRs (only if RFC-007 lands).
>
> If R2 creds aren't available, start with S2.3 (onboarding rewrite) — pure UI work that unblocks user testing of OAuth once S2.2 lands. Otherwise execute in numerical order.
>
> Run `upstream-first-refactor-check` before any divergence. Sprint 1 lesson: when our data shape doesn't match Bayaan's exact-string conventions, conform our data — do NOT add aliases to upstream code. Build environment: Java 21 pin (NOT 25) for Android, `LANG=en_US.UTF-8` for iOS (already wrapped in `npm run ios`).

To start Sprint 2 with **S2.2 (OAuth)** instead, replace the "If R2 creds..." paragraph with: "Start Sprint 2 with story S2.2 — QF OAuth via PKCE in `services/auth/`. Dev creds at `~/claude/quran-core-archived-sprint-10/api-v2/apps/app/src/config/qf.config.ts`. Reference `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` for endpoints and scope inventory."

---

**Last updated:** 2026-05-03, end of Sprint 1 close + bug-fix + RFC-007 session.
**Next session starting point:** create fresh worktree `~/claude/qariah-v2-sprint-2` from `qariah-main` per the commands above; run `qariah-sprint-kickoff` skill first.
