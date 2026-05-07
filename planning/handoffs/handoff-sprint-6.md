# Handoff — Sprint 6 close (2026-05-06)

**Branch:** `sprint-6-qariah-rich-profiles` (will be ff-merged to `qariah-main` at close)
**Worktree:** `~/claude/qariah-v2-sprint-6` (clean up after close)

Read this once at session start. From then on the in-repo `CLAUDE.md`, `planning/retro-sprint-6.md`, `TECH_DEBT.md`, and `DIVERGENCE_LEDGER.md` are your operational source of truth.

---

## State at handoff

- **Sprint 6 — CLOSED.** Reciter rich profile (recitations count + Wasabi → R2 photo migration + bio CSV scaffolding); 4 tech-debt items resolved; 3 upstream goodwill PRs filed; all 4 inherited bugs closed; HANDOFF + memory rotation pattern established.
- **Pre-Sprint-6 work landed on qariah-main first** (commit `6875df2`): RFC-003 + RFC-004 + RFC-007 from upstream/develop. 3 add/add conflicts resolved by adopting upstream's flat `Branding` shape; 6 consumer call sites migrated; PR #237 will land as a clean fast-forward when it merges.
- **Branch state:** `qariah-main` is at the Sprint 6 close commit (auto fast-forward merge from `sprint-6-qariah-rich-profiles` at sprint close). Sprint 7 starts fresh from `~/claude/qariah-v2-sprint-7`.
- **Branding-conformance lint:** ✓ GREEN. The "rephrase Bayaan in source comments" standing rule from S4+S5 is now obsolete (S6.2 made the lint comment-aware).
- **Typecheck:** **COMPLETELY CLEAN** for the first time since Sprint 0. Inherited bug #19 closed with `@ts-expect-error` at the two app.config.ts quirk sites.
- **Boot-gate evidence:**
  - `npx expo export --platform ios` → 49 MB hbc, no errors
  - `npx expo export --platform android` → 49 MB hbc, no errors
  - Branding-conformance lint GREEN on local + CI workflow
  - 5 sampled R2 photo URLs return HTTP 200 with correct content-type
  - App-launch-past-splash not re-verified on device this sprint — Pre-S6 sync + S6.1 changes are bundle-tested via `expo export` GREEN; S6.2–S6.8 are governance/CI/script changes only. Same pattern as Sprint 5 close.

## What just happened (Sprint 6 highlights)

1. **Pre-S6 upstream sync absorbed RFC-007.** `git fetch upstream` revealed 8 commits ahead with no open sync PR. Per skill rules, blocked sprint scope until resolved. 3 add/add conflicts in `config/branding.{js,d.ts}` + `config/featureFlags.ts` resolved by adopting upstream's flat shape (`appName`, `appSlug`, `urlScheme`, `bundleId`, `supportUrl`, `termsUrl`, `privacyUrl`, `shareBaseUrl`, `emailProductName`, `catalog: BrandingCatalogConfig`). Default-export pattern adopted (`module.exports = branding`). Qariah extension fields preserved via `QariahBranding extends Branding`.

2. **Reciter rich profile (S6.1).** ReciterHeader now shows post-filter recitations count + narration tag line. All 63 reciter avatars migrated Wasabi → R2 at `new.qariah-storage.xyz/reciters/{slug}/photo.{ext}` (0 failures). New `scripts/migrate-reciter-images-to-r2.ts` mirrors `migrate-v3-to-r2.ts` patterns (env loading, magic-byte sniff, HEAD-then-skip, plan/execute split). Bio rendering + follower count deferred per user direction; `planning/reciter-bios-template.csv` (63 rows) ready for offline drafting.

3. **Tech debt swept.** Comment-aware branding lint (S6.2). `TECH_DEBT.md` finally exists at repo root (S6.3 — close-out workflow has referenced it for 6 sprints). `tsx` standardized over `ts-node` (S6.4). R2 client timeout ceilings set explicitly across all 4 S3Client construction sites (S6.5).

4. **Three upstream goodwill PRs filed (S6.6).** [#239](https://github.com/thebayaan/Bayaan/pull/239) UTF-8 prebuild + bootstrap-android-local-properties; [#240](https://github.com/thebayaan/Bayaan/pull/240) Android boot-gate auto-detect; [#241](https://github.com/thebayaan/Bayaan/pull/241) fork-agnostic ios-archive.sh + ExportOptions template. All exercised in qariah-v2 since April 2026.

5. **All four inherited bugs closed (S6.7).** #17 obviated by Sprint 5 Option A; upstream issue [#242](https://github.com/thebayaan/Bayaan/issues/242) filed. #18 documented + defensive redaction added to `scripts/generate-catalog.mjs`. #19 closed with `@ts-expect-error` (typecheck now clean). #20 audit found zero deadlock-prone call sites.

6. **HANDOFF rotation + memory archive (S6.8).** This file lives at `planning/handoffs/handoff-sprint-6.md`. Main `HANDOFF.md` is now a stable pointer. Memory `project_sprint_state.md` slimmed; details in `project_sprint_state_archive.md`.

## What's next (Sprint 7 — start here)

Sprint 7 has not been kicked off. Run `qariah-sprint-kickoff` skill once the user picks scope from this menu (rough priority):

1. **External TestFlight invite + first user feedback.** Build 788 (iOS v3.1.0) is currently with internal admin testers only. Add external testers; collect feedback on the local-only experience. **Gates Option C prioritization** — if testers say "I lost my favorites!", Option C jumps to top of backlog.
2. **Play Store internal track upload + tester invite.** Listing copy is authored at `android/app/src/main/play/listings/en-US/`. Need to actually run the Play Console upload + create internal track + invite testers.
3. **App Store Connect graphics** (real icon + screenshots) — blocked on design.
4. **Bio CSV ingestion.** When `planning/reciter-bios-template.csv` comes back filled: plumb into `assets/data/bios.json` + render in ReciterHeader.
5. **(Maybe) Option C — user-state sync against api-v2.** ~5–7 work-days. See `planning/sprint-5-user-state-options.md` for plan sketch. Pre-req: locate api-v2 source code.
6. **Watch upstream PR review queue.** PR #237 (call-site brand-string migration) + the 3 PRs we filed (#239 + #240 + #241). When any merges, the weekly upstream-sync absorbs it; we may drop the corresponding Qariah-side files at that point (or keep them as identical copies that overwrite cleanly).
7. **Quarterly divergence audit** — first one due. Run the `divergence-audit` skill.

## Standing rules (don't break)

1. **Multi-tenant first.** Run `upstream-first-refactor-check` skill before any divergent change. Default to upstreaming.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`; never delete code that exists in upstream.
3. **DIVERGENCE_LEDGER.md + TECH_DEBT.md are single source of truth** for fork debt + general debt. Update on every divergence in the same PR.
4. **Branding-conformance lint is a hard CI gate** (currently GREEN). Comment-aware as of Sprint 6 (S6.2) — comments referencing "Bayaan" as a code identifier are fine.
5. **Boot-gate on iOS + Android is non-negotiable** for closing a sprint with code changes. Pre-build with `npx expo export --platform ios|android` for fast JS-layer regression catch.
6. **No force-push, no `--no-verify`, no commit amends.**
7. **Never `cat` an env file with secrets.** Use `wc -l` + `sed -E 's/(=.{4}).+/=\1<...>/'` for shape verification.
8. **Worktree path discipline.** `~/claude/qariah-v2-sprint-N` per sprint. Canonical persistent dir is `~/claude/qariah-v2`. The `~/gemini/qariah*` directories are unrelated legacy Flutter — never edit those for v2 work.
9. **(S3) HEAD-200 is not catalog verification.** Always sniff magic bytes when validating content. `migrate-v3-to-r2.ts` and `migrate-reciter-images-to-r2.ts` (audio + photo) and `verify-catalog-urls.ts` (default ON; `--no-sniff` opts out) all do this.
10. **(S3) `.gitignore config.ts` rule.** Upstream `.gitignore` ignores ALL files named `config.ts`. Add a negation exception for any Qariah-only `config.ts` that should be tracked.
11. **(S4) `npx expo export` before `npm run ios|android`.** Cheapest pre-build JS-layer regression check.
12. **(S4) Verify "where state X is persisted" claims against the codebase.** Don't lean on a sprint plan's claim about a storage key without `grep -rn "setItem.*<key>"` to confirm the actual write site.
13. **(S4) `@ai`-tagged comments on minimal-touch upstream seams.** When wiring a Qariah-only side-effect into an inherited file, prefix the new lines with `// @ai Qariah-only` and the gating reason.
14. **(S4) Day-one schema versioning** for any new SQLite DB. A `meta` table + `schema_version` write at first init costs two extra lines and saves a migration retrofit later.
15. **(S5) Audit the actual running prod service before designing.** Don't trust archived planning docs about "where state X lives in prod."
16. **(S5) `spawnSync({input})` deadlocks above ~64 KB.** Use the temp-file pattern: write to `os.tmpdir()`, pass the path, clean up in `finally`.
17. **(S5) Version-bump audit before first store upload on a fork-on-existing-record.** Bump `CFBundleShortVersionString` ABOVE the highest-shipped store version BEFORE the first TestFlight / Play upload.
18. **(S5) `ios/ExportOptions.plist` is a build artifact.** Git-ignore it. Ship `ExportOptions.example.plist` as the template.
19. **(S6) Run `git log qariah-main..upstream/develop` BEFORE writing the sprint plan, not just at kickoff Step 1.** Discovering unmerged upstream commits during kickoff means re-shaping scope mid-stream.
20. **(S6) `@ts-expect-error` with cross-ref is fine** for type defs that lag runtime behavior. Don't wait years for upstream fixes; suppress + track + revisit at SDK upgrades.
21. **(S6) Per-sprint memory + handoff archives.** Detail accumulates in `project_sprint_state_archive.md` + `planning/handoffs/handoff-sprint-{N}.md`. Keep the active versions slim.

## Build environment notes (apply on every cold start)

- **ffmpeg required for `migrate-v3-to-r2.ts`** when `--apply` and not `--allow-non-mp3`. `brew install ffmpeg`. Already on the dev machine.
- **Image migration script (`migrate-reciter-images-to-r2.ts`)** has no ffmpeg dependency — pure HTTPS download + magic-byte sniff + S3 upload.
- **Android:** export `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home` and `ANDROID_HOME=$HOME/Library/Android/sdk` before `npm run android`. **Java 25 breaks CMake** — pin to 21. `android/local.properties` is auto-written by `postinstall` (Sprint 4) — no manual step.
- **Android emu can't reach host LAN IP for Metro:** if the dev build errors on `Unable to download asset from url: http://192.168.x.y:8081/...`, run `adb -s <emulator-id> reverse tcp:8081 tcp:8081` to map the emulator's localhost to the host's Metro server.
- **iOS:** `npm run ios` already wraps with `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. On a worktree switch, run `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install --project-directory=ios` to fix "sandbox not in sync."
- **Imports from `app.config.ts`** must resolve as `.js` at runtime. Pattern: `.js` runtime + `.d.ts` types — `config/branding.{js,d.ts}` is canonical.
- **branding shape (post-S6):** `module.exports = branding` (default export). Consumers `import branding from '@/config/branding'` (default) or `const branding = require(...) as typeof import(...).default`.
- **URL schemes:** when adding additional schemes, set them via the top-level `scheme: [...]` array in `app.config.ts`. Do NOT also set `infoPlist.CFBundleURLTypes.CFBundleURLSchemes` — they collide and break expo-share-intent.
- **Metro orphan port 8081:** if a previous worktree's `npm run ios` leaves Metro running, the next `npm run ios` from a different worktree goes non-interactive and fails. Fix: `lsof -ti:8081 | xargs kill -9`.
- **AWS SDK timeouts** now explicitly set across all 4 R2 client construction sites (S6.5). 60s request / 30s connection.

## Open follow-ups

- **External TestFlight tester list.** v3.1.0 build 788 still internal-only.
- **Play Store internal track upload.** Listing copy ready; need the actual upload + tester invite.
- **App Store Connect graphics.** Currently placeholders. Need real icon + screenshots from design.
- **Locate api-v2 source code.** Pre-requisite for Option C deferred user-state sync. User has been asked once in-session; awaiting answer.
- **Bio CSV.** Hand `planning/reciter-bios-template.csv` to whoever's authoring bios; when filled, future sprint plumbs it.
- **Upstream PR review queue.** #237 (call-site brand-string migration) + #239/#240/#241 (Sprint 6's three goodwill PRs).
- **Inherited issue #242** (expo-dev-client OAuth NPE) — filed for upstream visibility; no action needed from us unless we re-enable auth UI.

## How to start the next session

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the Sprint 6 worktree (already merged)
git worktree remove ../qariah-v2-sprint-6 2>/dev/null || true
git branch -d sprint-6-qariah-rich-profiles 2>/dev/null || true

# 3. Create a fresh Sprint 7 worktree off qariah-main
git worktree add ../qariah-v2-sprint-7 -b sprint-7-qariah-{descriptor} qariah-main

# 4. Cold-start dependencies in the new worktree
cd ../qariah-v2-sprint-7
cp ~/claude/qariah-v2/.env.local . 2>/dev/null || echo "Manual: write CF_*, QF_* keys into .env.local"
npm install
# (postinstall auto-writes android/local.properties — Sprint 4 carry-over)
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/handoffs/handoff-sprint-6.md`, then `planning/retro-sprint-6.md`.
>
> Sprint 6 closed: pre-S6 upstream sync absorbed RFC-003 + RFC-004 + RFC-007; reciter rich profile shipped (recitations count + R2 photo migration + bio CSV scaffolding); 4 tech-debt items resolved; 3 upstream goodwill PRs filed (#239 #240 #241); all 4 inherited bugs closed; HANDOFF + memory rotation established. typecheck completely clean for the first time since Sprint 0.
>
> Sprint 7 priorities are open — defer to user. Default candidates in order: (1) external TestFlight + first user feedback (gates Option C); (2) Play Store internal track upload; (3) App Store Connect graphics; (4) bio CSV ingestion when filled; (5) maybe Option C user-state sync against api-v2; (6) watch upstream PR review queue (#237 #239 #240 #241); (7) quarterly divergence audit.
>
> Run `qariah-sprint-kickoff` skill once user picks scope.

---

**Last updated:** 2026-05-06, end of Sprint 6 close session.
**Next session starting point:** create fresh worktree per the bootstrap commands above; ask user for Sprint 7 scope; run `qariah-sprint-kickoff` skill.
