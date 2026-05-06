# Sprint 5 Retro — Qariah v2

**Sprint:** Sprint 5 — Production readiness
**Opened:** 2026-05-04
**Closed:** 2026-05-05
**Branch:** `sprint-5-qariah-prod-readiness`
**Worktree:** `~/claude/qariah-v2-sprint-5`
**Commits:** `e97e93d` → `0fd0bd4` (12 commits + this retro)

## What we shipped

| Story | Status | Notes |
|---|---|---|
| **S5.1 — End-to-end OAuth + user-data API QA on prelive** | ✅ Auth half done; ❌ user-state half deferred | Three real auth bugs found + fixed (confidential client `client_secret_basic`, missing `preference` scope, tokenStore key versioning). Then a deeper finding: QF's user-data API is schema-strict + Quran-content-typed; can't serve as a Qariah KV store. Subsequently after reading actual production architecture: api-v2 already has the right shape but extending it is a 1-week+ task. **User chose Option A — local-only for v2.0.** |
| **S5.2 — R2 custom-domain swap + repair codec mismatches** | ✅ Done | Catalog swapped to `new.qariah-storage.xyz`. 10 codec-mismatched audio keys repaired (8 M4A + 1 WAV transcoded; 2 already-MP3 re-uploaded). **Latent pipe-deadlock bug in `migrate-v3-to-r2.ts` `transcodeToMp3()` discovered + fixed** — `spawnSync({input})` deadlocks on inputs >64KB; replaced with temp-file pattern. Sprint 3's "245/245 fixed" was incomplete — verify-catalog-urls magic-byte sniff caught what HEAD-200 missed. |
| **S5.3 — PostHog + Sentry production setup** | ✅ Done | All four creds in `.env.local` (PostHog phc + Sentry DSN/org/project/auth-token). `sentry-cli info` validated. Sentry plugin verified-wired post-prebuild on iOS (sentry-xcode.sh in bundle phase) + Android (sentry.gradle apply in app/build.gradle). Source-map upload happens automatically on every release archive. |
| **S5.4 — QF prod creds email** | 🅿️ Deferred indefinitely | Email drafted in `planning/sprint-5-prep-creds.md`. With v2.0 shipping local-only (no sign-in), prod QF creds aren't on the critical path. Send the email if/when sync is re-enabled in a future sprint. |
| **S5.5 — Play Store + App Store listing metadata** | ✅ Done (copy); 🅿️ pending designs | All listing copy authored: title (27/30), short-description (61/80), full-description (1841/4000), release-notes (449/500), App Store equivalents. Privacy questionnaire updated post-pivot to reflect no-sign-in. Graphics (icon, feature graphic, screenshots) still pending design work. |
| **S5.6 — First TestFlight build** | ✅ Done | First archive failed on iOS Distribution cert + provisioning profiles missing → fixed via Xcode Organizer Distribute App GUI. Second upload failed on version `2.2.0` < existing App Store record `3.0.1` → bumped to **3.1.0** + tagged `v3.1.0`. Third upload **succeeded** for `com.qariah.app v3.1.0 build 788`. Created internal-only TestFlight group (4 admins) for closed beta. Sentry dSYM warnings for React/Hermes/RN-Dependencies prebuilt frameworks noted as non-fatal (Sprint 6 follow-up). |
| **S5.7 — Boot-gate + retro** | ✅ Done (this commit) | iOS `expo export` clean (49 MB hbc); Android `expo export` clean (49 MB hbc); Android `npm run android` BUILD SUCCESSFUL (qariah_pixel_7 emulator); branding-conformance lint GREEN; ADR-0003 status updated to "Decided". |
| **Bonus — catalog backfill** | ✅ Done | Sprint 1's catalog was built from quran-core's archived snapshot (4 reciters). Live api-v3 has 67 active female reciters / ~1,500 recitations. Backfill regenerated `catalog.json` (4 → 63 reciters, 245 → 1,301 recitations), ran migrate-v3-to-r2 (1,056 new uploads, 0 failures), verify (1,301/1,301 PASS first try), uploaded refreshed catalog to R2. R2 bucket: 5.17 GB → 14.33 GB. **The Sprint 5 S2 hardening of the migrate script proved itself perfectly here — zero codec issues across 1,056 new files.** |

---

## What went well

1. **Magic-byte sniff (Sprint 4 stretch goal) paid for itself in Sprint 5.** The `--fast` magic-byte sniff in `verify-catalog-urls.ts` caught 10 codec-mismatched files Sprint 3's HEAD-200 verification missed, including a previously-broken WAV at surah 61 that was never identified. Without this, a non-trivial chunk of v2's prelive QA would have been cargo-cult successes.

2. **The temp-file transcode fix had compounding value.** Discovered while fixing 10 known bad files in S5.2 — caught and fixed the latent `spawnSync({input})` pipe deadlock that would have silently corrupted any future migration of large source files. Then the Sprint 5 catalog backfill ran 1,056 new transcodes through it with zero failures. The bug was lurking for two sprints; this sprint forced it into the open.

3. **Two pivots in one sprint, both healthy.** S5.1 → ADR-0003 (don't blame QF for not being a KV store) → user-state options doc → user supplied prod architecture → flipped to Option C → user chose Option A for v2.0 launch. Each pivot was triggered by new factual information, not vibes. Each pivot left commit-by-commit reversibility (Sprint 4's `services/userState/` stays untouched in tree, ready for the future sprint).

4. **TestFlight pipeline is now production-grade.** `scripts/ios-archive.sh` rewritten to be fork-agnostic (auto-detects workspace + scheme from `ios/*.xcworkspace`). `ios/ExportOptions.example.plist` committed as canonical template. Sentry plugin verified-wired post-prebuild on both platforms. All credentials in `.env.local`. Future TestFlight uploads are now drop-in.

5. **The catalog backfill agent worked beautifully despite a noisy harness.** 109-min run, 1,056 new uploads, 1,301 verified, all clean. The agent had to work around fake "completion" notifications (something off in the parent harness's stream) by writing a sentinel file and polling it from a separate watcher — clever workaround, well-documented in the agent's final report.

## What was hard

1. **Three failed TestFlight uploads in a row.** First: `xcpretty` missing + signing certs absent (no iOS Distribution cert in the team yet). Second: bundle id `com.qariah.app.share-extension` not registered in Apple Developer Portal. Third: version `2.2.0` < existing App Store record `3.0.1`. None of these are bugs in our code — all are first-time-distribution friction Apple imposes. **Lesson:** the TestFlight pickup note (`planning/sprint-5-testflight-pickup.md`) now lists these as the canonical "common pitfalls" so future v2.x archives don't re-discover them.

2. **The user-state architectural investigation revealed I'd been looking at the wrong codebase.** Twice I synthesized a recommendation based on `~/gemini/qariah/Qariah-mobile-app` (which had no QF integration) when the actual production app does. Required two doc revisions and significant context churn. **Lesson:** when investigating prod architecture, ask "which version of the codebase is currently shipping?" up front, not after writing the analysis.

3. **CDN_DOMAIN apex vs subdomain confusion.** User initially couldn't bind apex `qariah-storage.xyz` to qariah-audio (it was serving v1). We agreed on `new.qariah-storage.xyz`. Mid-sprint user updated `.env.local` back to apex; I noticed the catalog.json still had the subdomain; user confirmed the apex change was inadvertent and reverted. Few minutes lost; not material but indicative of how easily env-var state can drift from in-repo state.

4. **Sentry dSYM warnings for prebuilt frameworks.** React.framework, ReactNativeDependencies.framework, and hermesvm.framework didn't ship dSYMs in the archive. Build still succeeded, but Sentry can't symbolicate native crashes inside those three frameworks. Documented as a non-fatal Sprint 6 follow-up. Apple lets you download dSYMs post-archive from App Store Connect; can fold into `sentry-cli upload-dif` step.

5. **Two version bumps in one day** — `2.2.0` → `3.1.0` because Apple required a higher CFBundleShortVersionString than the existing App Store record. Inherited Bayaan version (2.2.0) doesn't align with Qariah's v1 lineage (3.x). One-time fix for v2.0 launch; future versions follow Bayaan's tag-driven `scripts/generate-version.js` cleanly from here.

## Surprises

- **Catalog backfill found 0 codec mismatches across 1,056 files.** Going in I expected ~10-20% to need transcoding (similar to the Sprint 5 S5.2 finding of 10/245). The real api-v3 source must have already been mostly-MP3 — Sprint 2's failures were biased toward Safa Ghoulem's non-MP3 contributions. The Sprint 3 + Sprint 5 hardening of `migrate-v3-to-r2.ts` carried the full backfill cleanly with no incidents.

- **api-v2 turned out to be the right backend the whole time, not api-v3.** The Sprint 4 design pointed at QF's user-data API (wrong schema). Then a doc revision pointed at api-v3 (read-only catalog). Then the user clarified: api-v2 is the user-state backend, api-v3 is the catalog backend. **Two backends.** Most of Sprint 4's `services/userState/` machinery (cache, queue, bus, schema versioning, side-effect injection) is reusable for the eventual api-v2 wire-format. Not sunk cost.

- **The `qariah-storage.xyz` apex DNS being already on Cloudflare nameservers but not bound to any R2 bucket was the perfect setup.** It meant the user's previous setup (presumably for v1's audio CDN) was Cloudflare-managed but inactive. Made the v2 subdomain binding zero-friction. Good ambient infrastructure.

- **The catalog backfill agent was reliable despite the harness emitting fake notifications.** That's a real lesson about agent reliability — when the harness layer is unreliable, agents that write durable side-effect markers (sentinel files, summary docs) and poll them are robust. Agents that depend on stream notifications get confused.

## Lessons that became standing rules

1. **`expo prebuild --clean` wipes `ios/ExportOptions.plist` (gitignored).** Either back it up before running, or use `prebuild` (without `--clean`) when state is fine. Better: fold a self-recreating step into `scripts/ios-archive.sh` that copies from `ios/ExportOptions.example.plist` if `ios/ExportOptions.plist` is missing. **Future-sprint TODO.**

2. **iOS distribution cert + provisioning profiles are first-archive friction.** First time running `xcodebuild -exportArchive` with `signingStyle: automatic` will fail if the team has no distribution cert + no profile yet. Fix is to use Xcode Organizer's "Distribute App" GUI for the first archive — it auto-creates them. After that, CLI archives work. Document in pickup notes.

3. **Apple requires CFBundleShortVersionString higher than the latest accepted version.** Inherited Bayaan version may not match the fork's existing App Store lineage. Sprint 5 had to bump 2.2.0 → 3.1.0 because Qariah v1 was at 3.0.1. **Standing rule for any fork on an existing App Store record:** before first TestFlight upload, check the highest accepted version in App Store Connect → My Apps → [App] → and ensure your fork's version exceeds it.

4. **When an API lookup is "the existing backend has X" — verify with a live probe, not assumptions.** Sprint 4's design assumed QF preferences was a generic KV store; it isn't. Sprint 5's first user-state options doc assumed api-v3 had `/favourites` (per quran-core's archived RN code); api-v3 returns 404. The user later clarified: api-v2 has the user state, not api-v3. **Standing rule:** before adopting a backend, hit the live endpoints and confirm response shapes, not just doc/code references.

5. **`spawnSync({input})` deadlocks on macOS pipe-buffer-sized (>~64KB) inputs.** Use temp files for any `input` larger than a few KB. Sprint 3's pipe-mode transcode looked correct but was a latent bug for a year. **Standing rule:** for `spawnSync` with piped input larger than, say, a config blob, use temp files instead. Reserve `spawnSync({input})` for small (<1KB) inputs.

6. **Two pivots are healthy when each is triggered by new factual information.** S5.1 invalidated the QF user-data API design; ADR-0003 + the user-state options doc + user-supplied prod architecture each surfaced new facts; the final Option A pivot was a deliberate scope/risk call, not a flip-flop. **Standing rule:** mid-sprint pivots aren't a smell when they're triggered by data the sprint surfaced. They are a smell when triggered by sentiment changes mid-implementation.

## Blockers carried to Sprint 6

1. **Sentry dSYM upload for prebuilt frameworks.** React.framework, ReactNativeDependencies.framework, hermesvm.framework dSYMs not in the archive. Workaround: download dSYMs from App Store Connect post-build → feed to `sentry-cli upload-dif`. Or set `DEBUG_INFORMATION_FORMAT = dwarf-with-dsym` in those Pod targets to retain dSYMs. ~1 day of work in Sprint 6.

2. **Listing graphics (icon, feature graphic, screenshots).** Required for App Store submission (TestFlight tolerates inherited Bayaan graphics for now). Design task, not engineering.

3. **`scripts/ios-archive.sh` self-recreating ExportOptions.plist.** The script can be a few lines smarter — copy from `ios/ExportOptions.example.plist` and substitute `APPLE_TEAM_ID` from env, only if `ios/ExportOptions.plist` is missing. Eliminates `prebuild --clean` foot-gun for future iOS archives.

4. **Internal TestFlight group settings audit.** User created the v2 closed beta internal group, but didn't yet flip "Enable automatic distribution" off on any pre-existing v1-era internal groups. **Action item:** before the next v2 build upload, confirm only the "Qariah v2 Closed Beta" group has auto-distribute on.

5. **api-v2 source code audit (when the user-state hybrid becomes a sprint).** Required for any future sprint that re-enables sign-in + sync. ~1 day.

6. **Optional: Sprint 1/2 Wasabi `image_url`s in catalog.json.** Each reciter's `image_url` still points at `qariahaudio.s3.us-east-1.wasabisys.com/...`. Wasabi access still works for now (verified during Sprint 5), but for parity with the audio CDN swap, the 67 reciter avatars should also live on R2 + serve via `new.qariah-storage.xyz`. ~half a day.

## Ledger additions this sprint

| Area | Upstream-able? |
|---|---|
| `services/auth/config.ts` — `clientSecret` field + bare-resource-name scopes | ❌ No |
| `services/auth/qfOAuth.ts` — HTTP Basic auth header for confidential client | ❌ No |
| `services/auth/tokenStore.ts` — `qariah.auth.v2.*` SecureStore key prefix | ❌ No |
| `planning/adr-qariah-0003-user-state-backend.md` | ❌ No |
| `planning/sprint-5-plan.md` (with mid-sprint pivot) | ❌ No |
| `planning/sprint-5-prep-creds.md` (PostHog + Sentry + QF prod-creds checklist + email draft) | ❌ No |
| `planning/sprint-5-user-state-options.md` (decision doc) | ❌ No |
| `planning/sprint-5-testflight-pickup.md` (pickup note for future TestFlight uploads) | ❌ No |
| `planning/app-store-listing.md` (App Store Connect listing copy + reviewer notes) | ❌ No |
| `assets/data/catalog.json` — backfilled to 63 reciters / 1,301 recitations + new.qariah-storage.xyz URLs | ❌ No |
| `config/branding.js` — `liveUrl` to `new.qariah-storage.xyz` | ❌ No |
| `scripts/r2-inspect.mjs`, `scripts/r2-binding-test.mjs`, `scripts/upload-catalog.mjs`, `scripts/fix-codec-mismatches.mjs`, `scripts/r2-bucket-size.mjs`, `scripts/generate-catalog.mjs` (R2 ops + catalog gen helpers) | ❌ No (Qariah-specific) |
| `scripts/migrate-v3-to-r2.ts` — temp-file transcode fix + 5 new narration slugs | ✅ Yes (the temp-file fix benefits any consumer of the script) |
| `scripts/ios-archive.sh` — fork-agnostic auto-detect of workspace + scheme | ✅ Yes (drop-in for any fork) |
| `ios/ExportOptions.example.plist` (template) | ✅ Yes (generic) |
| `android/app/src/main/play/` (Qariah listing copy) | ❌ No |
| `app/onboarding/index.tsx` — route to /done (skip sign-in step for v2.0) | ❌ No |
| Listing copy + privacy + reviewer note in Play + App Store listings (no-sign-in framing) | ❌ No |

## Sprint 6 preview

Sprint 6 hasn't been scoped yet but the obvious carry-overs are:

1. **Listing graphics** — design task (icon, feature graphic, ≥2 phone screenshots per device size). Required for App Store submission.
2. **Sentry dSYM upload for prebuilt frameworks** — `sentry-cli upload-dif` post-build, or framework target config change. ~1 day.
3. **Image URL CDN migration** — 67 reciter avatars from Wasabi → R2 under `new.qariah-storage.xyz`. ~half day.
4. **TestFlight feedback iteration** — assuming testers find any bugs in v2.0, fix + re-archive cycle.
5. **First public App Store submission** — once tester feedback is positive, full store submission with the Beta App Review and the listing copy already authored.

**Optional / dependent:**
- **api-v2 audit + sync re-enable** — only if user prioritizes it. Currently deferred to "future sprint" without a fixed slot.
- **Bayaan upstream-sync** — `chore/upstream-sync-{date}` cron should have run during Sprint 5; check for pending PRs at kickoff.

## Action items

1. **Audit existing internal TestFlight groups** in App Store Connect → Qariah → TestFlight → Internal Testing. Turn off "Enable automatic distribution" on any v1-era groups so v2 builds don't auto-distribute to v1 testers.
2. **Confirm `~/.appstoreconnect/private_keys/AuthKey_V6QYR99WNX.p8` is in place** if you want CLI-driven uploads to work without Xcode Organizer for future TestFlight builds.
3. **Send the QF prod-creds email** at your leisure (no longer time-critical with Option A shipping).
4. **Sprint 6 kickoff** when ready — run the `qariah-sprint-kickoff` skill.
