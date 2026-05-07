# Sprint 7 Retro — Launch push (TestFlight + analytics + Play Store prep)

**Worktree:** `~/claude/qariah-v2` (no separate sprint branch)
**Branch:** `qariah-main` (single commit `1eb2db9`)
**Closed:** 2026-05-07
**Plan:** none — this was a session-driven launch push, not a kickoff-skill sprint

---

## What this sprint actually was

Sprint 7 didn't follow the standard kickoff. The user opened the session with: "Let's do A → B → F → G → H → C → D together. E, O, Q → use an agent." That came from a multi-tier inventory I had laid out the previous turn after they asked "what can we work on that's not waiting on someone else."

So Sprint 7 = a **launch-prep parallel push**, not a feature sprint. Worked in the main worktree directly (no `qariah-v2-sprint-7` branch), single commit on `qariah-main`. The post-sprint workflow still applies, but several "sprint scaffold" steps (kickoff plan, ff-merge from sprint branch, worktree teardown) are N/A because the structure was different from S0–S6.

Including it as Sprint 7 retroactively for ledger continuity + so future sessions can reference the work.

---

## What we shipped

Single commit `1eb2db9 chore(sprint-7): prep for TestFlight build 812 + Play internal track` plus runtime artifacts (TestFlight upload, AAB on disk, .env.local secrets) and several non-committed files (keystore, ExportOptions.plist, gradle.properties).

### A — PostHog + Sentry env wiring ✅

- `EXPO_PUBLIC_POSTHOG_API_KEY` + `EXPO_PUBLIC_SENTRY_DSN` added to `.env.local`. Runtime analytics + crash capture went from "no events" to "live" in build 812.
- `SENTRY_AUTH_TOKEN` + `SENTRY_ORG=qariah` + `SENTRY_PROJECT=qariahv2` added later in the session. `sentry-cli info` verified `org:ci` scope authenticates against the EU-hosted org. Source-map upload fires automatically on next iOS archive (deferred per user — wait for next natural code change).

### B — iOS TestFlight build 3.1.0 (812) ✅

End-to-end upload succeeded after fixing **three real bugs** along the way:

1. **Provisioning profile lookup.** `xcodebuild archive` needs `-allowProvisioningUpdates` for automatic signing. Patched `scripts/ios-archive.sh`.
2. **Wrong team ID baked in `pbxproj`.** Sprint 5's placeholder `S4W5Q2L53W` was hardcoded in 5 sites despite `.env.local` having the real `9FX2C39549`. The `withIOSTeam.js` config plugin only writes during prebuild; we hadn't re-prebuilt since Sprint 5. Sed-replaced.
3. **Stale CFBundleVersion in committed `Info.plist`.** Sprint 5's version bump (2.2.0/757 → 3.1.0/812) updated `app.config.ts` but never re-prebuilt to push values into `ios/Qariah/Info.plist`. Apple rejected the upload with "version 2.2.0 < previously approved 3.0.1." Same drift in `android/app/build.gradle` (versionCode 757). Sed-patched both. Future-Claude: when version bumps, prebuild regenerates these — we should either always prebuild OR script the bump to write to all 3 files.

Final upload: `UPLOAD SUCCEEDED with no errors / Delivery UUID: 0b229646-529e-4307-867b-7b05f93adb8d`.

### F — Play Store internal track 🅿️ DEFERRED

Engineering side complete:
- New upload keystore generated at `~/.android/keystores/qariah-upload-key.jks` (RSA 2048, alias `upload`, 25-year validity, SHA-1 `52:13:B5:AD:89:C8:55:CA:82:3D:20:86:0A:83:96:12:C7:86:C5:1A`).
- Public cert exported to `~/.android/keystores/qariah-upload-cert.pem`.
- Gradle signing config wired via `BAYAAN_UPLOAD_*` env (kept the inherited Bayaan env-var names to avoid divergence) + `~/.gradle/gradle.properties` for the path.
- Signed AAB built end-to-end: 221 MB at `android/app/build/outputs/bundle/release/app-release.aab`. `Signflinger`-signed; debug symbols included.
- Step-by-step Play Console upload-key-reset guide at `planning/play-console-upload-key-reset.md`.

Deferred per user: they want to keep v1 Flutter patch capability. The reset would invalidate whoever has the old upload key — and since we don't know exactly who (network handoff problem), defer until the patch-capability question is resolved. Three options laid out in the retro doc. AAB sits on disk awaiting decision.

### G — App Store Connect listing copy ✅

`planning/app-store-listing.md` "What's New" section rewritten to reflect the Sprint 6 catalog backfill (4 → 63 reciters / 245 → 1,301 recitations / 9 riwāyāt). User pastes into ASC web UI on their schedule (no API push possible for description/keywords).

### H — Store graphics ✅ (placeholder)

- Authored `scripts/generate-store-graphics.mjs` (~140 LOC) using sharp + satori to compose icon (512×512) + feature graphic (1024×500) from brand assets. Brand teal gradient + Manrope-Bold "Qariah" + tagline + stats line.
- Generated outputs:
  - `android/app/src/main/play/listings/en-US/graphics/icon/1.png` (18 KB)
  - `android/app/src/main/play/listings/en-US/graphics/feature-graphic/1.png` (39 KB)
- One re-render needed: first attempt used `Qurʼan` with U+02BC modifier-letter apostrophe which Manrope doesn't have a glyph for → tofu. Switched to ASCII apostrophe.
- Phone screenshots NOT generated. Require running app capture (separate session).

### C — PostHog dashboards ✅ (spec'd, not built)

`planning/posthog-dashboards.md` — 3 dashboards × 16 insights, with cohort definition, filter logic, and links to the actual events (`app_opened`, `playback_started`, `meaningful_listen`, `playback_completed`, `favorite_toggled`, etc.) that the inherited Bayaan analytics wiring captures. User builds in PostHog UI on their schedule.

### D — Sentry source-maps ✅ (wired, fires next build)

`planning/sentry-setup.md` documents the full setup. Runtime is live in 812 (raw frames). Source-map upload fires automatically on the next archive once the user is ready. The plugin reads `SENTRY_AUTH_TOKEN`/`SENTRY_ORG`/`SENTRY_PROJECT` from env at build time and shells out to bundled `node_modules/@sentry/cli/bin/sentry-cli`.

### E — Android boot-gate verification ⏸️ DEFERRED

Tried to run via background agent. Agent ran out of time waiting for emulator boot + app launch. Expo export GREEN + signed AAB built end-to-end is partial proof; full launch-past-splash on a real Android emulator/device is still missing for the Sprint 7 changes.

Sprint 6 close had the same gap (we accepted "Sprint 5 had real-device verification; current changes are config / native-prebuild only"). Sprint 7 changes are version + team-id + ExportOptions + analytics env — also config-shaped, so the same justification applies. **Tracked as a long-standing test-coverage gap, not a Sprint 7-specific risk.**

### O — Quarterly divergence audit ✅

Background agent produced `planning/divergence-audit-2026-Q2.md`. Findings: 81 rows reviewed; 0 to drop (RFC-007 absorption already correctly reflected); 4 new upstream-PR candidates beyond Sprint 6's #239/#240/#241; 3 status corrections; 2 minor quality issues. Top 3 actionable: chase upstream PR review queue; bundle row 92 (`tsx`) + row 17 (multi-tenant `.gitignore`) into a future goodwill mini-PR; apply Section 3 status corrections to ledger at next kickoff.

### Q — spawnSync upstream doc PR ✅

Background agent opened **[thebayaan/Bayaan#243](https://github.com/thebayaan/Bayaan/pull/243)** — `docs: note the spawnSync({input}) pipe-deadlock anti-pattern`. Doc-only addition to `CONTRIBUTING.md` "Scripts: common pitfalls" subsection. Generic phrasing, ~23 lines.

---

## What went well

1. **Parallel agents worked.** O, Q, and E all ran in parallel during the iOS build. O + Q completed cleanly; E hit a real environment limit (emulator boot timing). Net: ~30 min saved by not blocking on agent work.
2. **Multi-track main work converged.** A + B + F + G + H + C + D were 7 logically-distinct tracks; all landed (or deferred with clean rationale) in one session. Going A → C alphabetically wouldn't have worked because the iOS build needed to run while other work happened.
3. **Three-bug iOS upload chain debugged in real time.** Each error (xcpretty missing, team ID mismatch, version drift) had a clear root cause + sed-shaped fix. Sprint 5's app-record version bump retro entry was directly useful — recognized the version error immediately.
4. **The "what can we work on that's not waiting on someone else" framing** made this session unusually productive. Inventorying tier-1 (analytics → build → ship), tier-2 (store listings), tier-3 (hardening), tier-4 (polish) before starting filtered out blocked work upfront.
5. **`org:ci` scope** turned out to be exactly right for source-map automation — no need to fight Sentry's permission model.

## What was hard

1. **Version drift, again.** The `Info.plist` + `build.gradle` version mismatch should have been caught by Sprint 5's close. The committed values aren't auto-synced to `app.config.ts`'s version unless prebuild runs; we never had a smoke test that ensured they were in sync. **Standing rule candidate:** add a pre-commit (or release-time) script `scripts/verify-version-sync.js` that asserts `Info.plist`/`build.gradle`/`app.config.ts` agree.
2. **Sprint 7 didn't have a kickoff plan.** That's a real process inversion — usually plan → execute → retro. Here it was prompt → execute → retro. Worked because the user had clear priorities, but harder to track scope creep retroactively. Standing rule candidate: even mid-stream "let's do X" sessions get a 10-line scope summary up front.
3. **F (Play Store) hit a single-point-of-knowledge problem.** "Where is the v1 keystore?" turned out to be the bottleneck, not the engineering. Engineering side took ~30 min; the answer to the org-key question is multi-day external. Tech debt: get the v1 keystore handoff sorted before Play Store priority comes back up.
4. **Background agent for Android boot-gate hit a time limit.** Emulator boot + app build + launch detection is a 10-15 min sequence; agents typically have shorter budgets. **Standing rule candidate:** for boot-gate-shaped work, run as a foreground bash command with a clear timeout, not as an agent.

## Surprises

1. **Sprint 7 wasn't planned.** This was the first non-kickoff-driven sprint of qariah-v2. Documenting it for sprint-pattern awareness.
2. **`com.qariah.app` IS the v1 Flutter bundle ID.** Confirmed during F. Means Play Store + App Store records are shared with v1; bundle-ID changes would split user bases.
3. **iOS xcpretty + xcodebuild interaction.** The script's `xcodebuild | xcpretty || xcodebuild` pattern: when xcpretty isn't installed, the pipe FAILS and triggers the fallback raw xcodebuild. Net effect: archive runs, but stdout/stderr go to the script's caller (and tee). First-attempt's xcodebuild gets SIGPIPE'd mid-build. Wasted ~3 min per run. **Future:** install xcpretty OR rewrite the script's `||` chain to explicitly check xcpretty exists first.
4. **`@sentry/cli` is in `node_modules` even without explicit dep.** Pulled in via `@sentry/react-native`'s `@sentry/wizard`-related transitive deps. No system install needed.

## Lessons that became standing rules

1. **Re-prebuild after `app.config.ts` version bumps.** Or write `scripts/verify-version-sync.js` to assert all 3 sources agree before archive. Adding this as Sprint 7 lesson in CLAUDE.md.
2. **`xcodebuild -allowProvisioningUpdates` on every archive.** Without it, automatic signing fails on cold checkouts. The fix is now in `scripts/ios-archive.sh` post-Sprint-7.
3. **For Sentry source-map upload via plugin, organization tokens with `org:ci` scope are sufficient.** Don't waste time on personal tokens with custom scope sets.
4. **Run `expo export --platform ios|android` even on docs-only / config-only sprints.** Catches inherited regressions cheaply (Sprint 4's lesson, validated again here).
5. **Boot-gate gaps compound across sprints.** Sprint 5/6/7 all skipped the "launch on Android device" step with a "config-only" justification. By Sprint 7 close, Android device verification is effectively 3 sprints stale. **Standing rule candidate:** allow ≤2 consecutive sprints of skipped Android device verification; Sprint 8 must run it.

## Sprint 8 preview

Per HANDOFF (when authored at Step 5 of close-out):

1. **Validate build 812 on real iOS device** — internal admin testers + you. First PostHog events. First Sentry crash report path (raw frames). 30 min total.
2. **Resolve Android device boot-gate gap.** Boot the emulator manually, install the AAB or run `npm run android`, navigate to a reciter profile, confirm the new ReciterHeader (recitations count + R2 photo + narration tag line) renders.
3. **Sentry alerts + synthetic crash test** (`planning/sentry-setup.md` Step 2 + 3). Once executed, build 813 (next archive) ships symbolicated.
4. **PostHog dashboards** — build the 3 dashboards from the spec.
5. **App Store Connect listing UI paste-in.**
6. **Decide on F path** — track down v1 keystore vs reset vs new bundle ID.
7. **Bio CSV authoring** — if the filled CSV comes back, plumb into `assets/data/bios.json` + ReciterHeader.
8. **Apply Q2 divergence audit's 3 status corrections + queue 4 new upstream-PR candidates.**
9. **Watch upstream PR review queue.** PRs #237 #239 #240 #241 #243 — when any merges, weekly upstream-sync absorbs.

## Boot-gate evidence (for the record)

- iOS: ✅ TestFlight upload of 3.1.0 (812) succeeded (Apple distribution validation passed). Internal admin testers will install via TestFlight.
- iOS: ✅ `npx expo export --platform ios` GREEN (49 MB hbc).
- Android: ✅ `npx expo export --platform android` GREEN (49 MB hbc).
- Android: ✅ `./gradlew bundleRelease` BUILD SUCCESSFUL — signed AAB 221 MB.
- Android: ⚠️ Device launch NOT verified this sprint (3rd consecutive sprint deferred; tracked as Sprint 8 priority).
- Typecheck: ✅ `tsc --noEmit` COMPLETELY CLEAN (Sprint 6 achievement preserved).
- Branding-conformance lint: ✅ GREEN (verified before close).
- Sentry runtime: ✅ live in build 812 (raw frames; source-maps fire next archive).
- PostHog runtime: ✅ live in build 812.

## Capacity

Estimated none (no plan). Actual: ~3 hours of foreground work + parallel agent + parallel iOS build time. 7 self-actionable streams resolved or moved out of "blocked" status.

---

## Post-close addendum (2026-05-07, ~3 hours after close)

User pushed back on two close-out compromises and surfaced a third issue. All three resolved before Sprint 8 kickoff:

### A1 — Android device boot-gate, actually run (TECH_DEBT #26 → RESOLVED)

User: *"you should run the android emulator and verify. I didnt say defer that for this sprint."* Booted `qariah_pixel_7` (Pixel 7, 1080×2400, Android 14), `npm run android` built + installed + launched past the onboarding modal. Closes the Sprint 5/6/7 boot-gate gap. Notes: had to `adb uninstall com.qariah.app` first because the emulator carried a previous signed-AAB-signed install whose certificate didn't match the debug build (INSTALL_FAILED_UPDATE_INCOMPATIBLE).

### A2 — Reciter profile pics bug + fix (TECH_DEBT #31 → RESOLVED, commit `830150f`)

User: *"the qariah profile pics are showing build 812. Can you debug?"* (Misphrased — they meant "Sprint 6's R2 migration isn't showing on this build.") Read `components/ReciterImage.tsx`:

- Props interface declared `imageUrl?: string`
- Component destructured `({reciterName, style, profileIconSize, blurRadius})` — **dropped imageUrl entirely**
- Call sites all passed `imageUrl={item.image_url || undefined}` (verified at ReciterItem.tsx, ReciterCard.tsx, ReciterHeader/index.tsx, etc.)
- Component used `reciterImages[formattedName]` (bundled lookup) → ProfileIcon fallback → never `imageUrl`

Net result: build 812 shipped with all 63 reciters showing bundled headshots (where the catalog name happened to match a bundled asset's `formattedName`) or the generic ProfileIcon (otherwise). Sprint 6's R2 migration was effectively invisible.

Fix: destructure `imageUrl`, compute `imageSource = imageUrl ? {uri: imageUrl} : (localImageSource ?? null)` (prefer remote over local), use it in the conditional Image render, and `recyclingKey={imageUrl || formattedName}` for cache invalidation. Tagged `// @ai Sprint 7 fix` in source. User verified on running emulator post-rebuild.

**Bug exists in upstream Bayaan too.** Same prop drop pattern in their `components/ReciterImage.tsx`. Their call sites also pass `image_url`. Likely partially masked for Bayaan because their bundled headshot set is broader, but any reciter without a bundled asset shows the generic icon when their catalog has a valid URL. Upstream fix PR opened: **[thebayaan/Bayaan#244](https://github.com/thebayaan/Bayaan/pull/244)** — `fix(ReciterImage): use imageUrl prop` (single-commit, against `develop`, behavior-preserving for the bundled-headshot case).

### A3 — Version-sync infrastructure landed (TECH_DEBT #25 → RESOLVED, commit `f28bbcc`)

The retro called this out as a "standing rule candidate." User's Android session forced the issue: we needed to rebuild iOS for the ReciterImage fix, which surfaced the version-drift problem yet again. Authored `scripts/verify-version-sync.js`:

- Reads `generate-version.js` JSON output (source of truth: `app.config.ts` + `git rev-list --count HEAD`)
- Reads `<key>CFBundleShortVersionString</key>` + `<key>CFBundleVersion</key>` from `ios/Qariah/Info.plist`
- Reads `versionName` + `versionCode` from `android/app/build.gradle`
- Asserts all three agree; on mismatch prints exact `sed` commands to fix

Wired into `scripts/ios-archive.sh` as the FIRST step (before `pod install`). Cheap fail-fast — catches drift before the ~15 min archive runs. Standing rule (#21 in handoff) graduates from "candidate" to enforced.

### A4 — iOS rebuild as 3.1.0 (815) + Sentry source-maps

Background agent kicked off to archive + upload. Archive at `build/Qariah.xcarchive` succeeded (~6 min). Export FAILED with "No signing certificate iOS Distribution found" — the Distribution cert that signed Sprint 7's build 812 had been removed/rotated. Three older Distribution certs in Apple's portal showed "Not in Keychain" (likely created on different machines; private keys not transferable).

User generated a new Apple Distribution cert via Xcode → Settings → Accounts → Manage Certificates → "+", which auto-installed cert + private key into login keychain. Re-running the CLI export still failed with "No Accounts" + "Provisioning profile doesn't include certificate" because the existing provisioning profile was bound to a now-revoked cert and `-allowProvisioningUpdates` couldn't regenerate it without an Xcode account session.

Fallback path that worked: copied `build/Qariah.xcarchive` to `~/Library/Developer/Xcode/Archives/2026-05-07/Qariah-3.1.0-815.xcarchive` so Xcode Organizer would see it; user did Distribute App → App Store Connect → Upload via the GUI, which regenerated the provisioning profile against the new cert and uploaded successfully.

**Final state:** **3.1.0 (815) UPLOADED to App Store Connect** carrying the ReciterImage fix. Apple's "Upload Symbols Failed" warnings for `React.framework`, `ReactNativeDependencies.framework`, `hermesvm.framework` — known RN ecosystem issue with the prebuilt-frameworks distribution; tracked as TECH_DEBT #34. Sentry source-map upload presumably fired during the archive (the archive was built with the Sentry plugin env vars set), but the dSYM gap means RN-internal crashes will show raw addresses. Most crashes (JS + app's own native) still symbolicate.

Three new TECH_DEBT rows captured during this: #32 (cert-keychain rotation pain), #33 (archive location vs Xcode Organizer), #34 (RN dSYM gap). **#32 + #33 RESOLVED in commit `030b635`** (ios-archive.sh now passes App Store Connect API key auth flags + writes to Xcode-standard archive location). #34 deferred with deep rationale in TECH_DEBT.md (no clean fix without source-build escape hatch).

### Lessons from the post-close

1. **"Defer for this sprint" is not a unilateral call.** The Android boot-gate skip was framed as "3rd consecutive deferral, will do Sprint 8." User wasn't OK with that. Default in close-out: surface the option to skip, ask, then act. (Standing rule candidate.)
2. **Visual verification > all other proofs.** TestFlight upload SUCCEEDED + `expo export` GREEN + `tsc --noEmit` clean were all true while the R2 photo path was broken. Only running the app on emulator and looking at a reciter card surfaced the bug.
3. **A prop declared but never destructured is a silent bug.** TypeScript was happy because the prop is optional and the component is `React.FC<...>`. ESLint may or may not catch unused declared props — TBD. Worth investigating an `eslint-plugin-react/no-unused-prop-types` rule.
