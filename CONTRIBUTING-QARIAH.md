# Contributing to Qariah v2

Qariah v2 is a fork of `thebayaan/Bayaan` rebranded for the female-reciter Quran app market. Most of the contribution model inherits from Bayaan's `CONTRIBUTING.md` — read that first.

This file documents the **Qariah-specific** rules layered on top.

## Operating principles

1. **Multi-tenant first.** Before adding any divergent change, ask: *"can this be a multi-tenant config in Bayaan?"* If yes, refactor in Bayaan and PR upstream; Qariah's config differs.
2. **Feature flags, not deletions.** Hide features Qariah doesn't want via `config/featureFlags.ts`; never delete the upstream code. Deletions are merge-conflict nightmares.
3. **DIVERGENCE_LEDGER.md is the single source of truth** for fork debt. Every divergence gets a row.
4. **Branding-conformance lint is a hard CI gate** — hardcoded "Bayaan" or "thebayaan.com" outside `config/branding.js` (and its `config/branding.d.ts` types) fails the build.

## Branch model

- `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges from `upstream/develop` (Bayaan's main feature branch).
- `chore/upstream-sync-{date}` — created weekly by the upstream-sync cron; reviewed manually before merging into `qariah-main`.
- `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.
- `release/{version}` and `hotfix/{name}` — cut only when a release must ship off a base that is not current `qariah-main`. A fix that lands on one of these branches also lands on `qariah-main` in the same sprint. See CLAUDE.md hard-rule #16.
- Sprint worktrees — see "Sprint discipline" below and `.claude/skills/qariah-sprint-kickoff/SKILL.md`.

## Pull request discipline

- **PR target is `qariah-main`**, not `main`.
- Before opening a Qariah PR: run `npx prettier --write` and `npm run typecheck` (`tsc --noEmit` with an 8 GB heap; TECH_DEBT #321).
- **Branding check:** if your PR adds any hardcoded brand string, the Branding step of the `qariah-checks.yml` CI workflow will fail. Move the string to `config/branding.js` or, if it's genuinely allowed (a docs file, a comment, etc.), add the file path to the allowlist in `scripts/check-branding.sh` (the step runs that script; run it locally with `bash scripts/check-branding.sh`).
- **Divergence-ledger update:** if your PR introduces or removes a divergence from upstream Bayaan, update `DIVERGENCE_LEDGER.md` in the same PR.
- **Boot-gate verification:** PR description must include confirmation that you ran `npm run ios` and `npm run android`, the app launched past splash, and the changed surface works end-to-end. Typecheck-passing alone is not sufficient.
- **Multi-tenant discipline:** if your PR is the *implementation* side of a multi-tenant refactor that should be upstreamed, link the upstream Bayaan PR in your description.

## Upstreaming workflow

When a divergence is identified as upstream-able:

1. Run the `upstream-first-refactor-check` skill to design the multi-tenant refactor.
2. Create the upstream branch in a separate worktree, off `upstream/develop` (not off `qariah-main`):
   - If you do not have the `upstream` remote, add it: `git remote add upstream https://github.com/thebayaan/Bayaan.git`.
   - Run `git fetch upstream`.
   - Run `git worktree add --no-track -b <branch> <worktree> upstream/develop`. Do not switch your own checkout to the upstream branch.
   - Use upstream's branch prefixes: `feature/`, `fix/`, `chore/`, `docs/`, or `rfc/NNN-short-title` (see upstream `CONTRIBUTING.md`).
   - Write the PR title on the first line of a file outside the worktree (for example `<worktree>.pr.md`), and the body below it. Past upstream PR bodies leaked sprint labels and ledger row numbers.
   - Run `bash scripts/rfc-leak-check.sh <worktree> upstream/develop <worktree>.pr.md`. It must exit 0.
   - Get the owner's sign-off on the code and the PR text. The fork is public, and a push sends every commit.
   - Push the branch to your fork of Bayaan (the owner's fork is the `fork` remote, `omar-zarka/Bayaan`). Gate the push on a fresh check: `bash scripts/rfc-leak-check.sh <worktree> upstream/develop <worktree>.pr.md && git -C <worktree> push -u fork <branch>`.
   - Open the PR with an explicit target, because `gh` in a qariah-v2 worktree uses the qariah-v2 repo: `gh pr create --repo thebayaan/Bayaan --base develop --head <your-github-handle>:<branch> --title "$(head -1 <worktree>.pr.md)" --body "$(tail -n +2 <worktree>.pr.md)"`.
3. Once that PR merges, the next weekly upstream-sync into Qariah picks it up automatically. Qariah's `config/branding.js` (or equivalent) just sets a different value.
4. Update `DIVERGENCE_LEDGER.md` row from "Local-only" to "Upstream PR merged."

### Write upstream RFCs

When the upstream-able change is a *design* (a new config seam or a behavior contract), send it upstream as an **RFC PR** in `docs/rfcs/`. Send it before the code PR. The `qariah-rfc-author` skill gives the steps: number, worktree, template, commit, leak check, owner sign-off, RFC PR.

Write the RFC **for the Bayaan maintainer, not for us**. The RFC must obey these five rules. This section is the only full copy of them. The skill points here.

1. **Self-contained.** Do not link anything that the maintainer cannot open:
   - fork `planning/` docs and prototypes
   - sprint labels (`S21.U1`, "Sprint 23") and TECH_DEBT ids
   - internal scripts, and the private `omar-zarka/qariah-v2` repo

   Refer only to the shared `docs/rfcs/` tree and to real shared code paths (`file.ts:line`).
2. **One recommendation.** Choose the shape and give the reasons. Put the rejected designs under "Alternatives considered". Do not ask the maintainer to choose between options.
3. **No fork-internal context.** Qariah data prerequisites, rollout gates, fork-only component work, and the history of how we reached the decision stay in the fork's planning docs. The RFC states the decision. *(These rules are fork discipline, so they live here, not in the shared `docs/rfcs/` tree that goes upstream.)*
4. **Build on merged RFCs.** If upstream merged a prior RFC, write a new numbered RFC that builds on it (`Builds on: RFC-NNN`). Change a merged RFC in place only for errata or for its Status table.
5. **A visual for each UX change.** Commit a self-contained, tenant-neutral wireframe (no Qariah branding) at `docs/rfcs/assets/NNN-*.svg`, with the RFC's number. Embed it in the RFC with a relative path.

## Sprint discipline

Sprints run in worktrees. Each sprint:

1. Kickoff: `qariah-sprint-kickoff` skill (reviews divergence ledger, checks for pending upstream merges).
2. Work in worktree branch: `qariah-sprint-execute` skill. `qariah-sprint-run` chains all three steps.
3. Post-sprint: `qariah-post-sprint` skill (boot-gate verification on iOS + Android, retro, update divergence ledger and TECH_DEBT.md).

### New-worktree bootstrap

Fresh worktrees (via `git worktree add`) don't carry `android/local.properties` or `.env.local` — both are gitignored. Sequence:

```bash
git worktree add ../qariah-v2-sprint-N -b sprint-N-qariah-{descriptor} qariah-main
cd ../qariah-v2-sprint-N
npm install                       # postinstall normally writes android/local.properties
npm run bootstrap                 # explicit re-run (idempotent; safe to repeat)
cp ../qariah-v2/.env.local .      # if a parent worktree has current secrets
```

`npm run bootstrap` is the explicit recovery if `postinstall` didn't fire (some `git worktree` flows skip it). It writes `android/local.properties` from `$ANDROID_HOME` (or `~/Library/Android/sdk` on macOS / `~/Android/Sdk` on Linux) and surfaces the path to a sibling worktree's `.env.local` if one exists.

## Release checklist (TestFlight / App Store)

Run through these whenever a release goes to TestFlight or out the door, in addition to the boot-gate above:

> **First, read [`docs/operations/version-numbering.md`](docs/operations/version-numbering.md).** One marketing version per sprint, build number auto-derived, never override. The items below assume you've already followed that rule.

1. **Version sync.** `node scripts/verify-version-sync.js` returns clean (it auto-runs as the first step of `scripts/ios-archive.sh`).
2. **Branding-conformance CI** is green on the release commit.
3. **Auth scope-widening guard (TECH_DEBT #5).** If this release widens any QF OAuth scope, adds a new SecureStore key, or changes the token shape: bump the `qariah.auth.v2.*` SecureStore key prefix to `qariah.auth.v3.*` (and increment per-release thereafter). iOS Keychain entries persist across app uninstall — if you don't bump the prefix, returning users from prior installs will read stale tokens with the old scope set and silently fail auth checks. Bumping the prefix forces a re-auth, which is the safe behavior.
   - Files to update: `services/auth/tokenStore.ts` (key constants), `services/userState/storage.ts` if it mirrors any auth keys, and any AsyncStorage sidecars (`@qariah:v1*`) that depend on the auth scope.
   - Document the bump in `DIVERGENCE_LEDGER.md` (auth row) and the release retro.
4. **TestFlight build number is monotonically increasing.** The `verify-version-sync.js` step asserts this; if you squash-merge a stack of PRs the rev-list count drops — bump the marketing version (e.g. 3.1.1 → 3.1.2) so the next build number is again above the last shipped one.
5. **iOS platform support installed.** After a major Xcode auto-update: `xcodebuild -downloadPlatform iOS` (NOT `-downloadAllPlatforms` — we don't ship watchOS/tvOS, save the ~8 GB).
6. **DerivedData reclamation.** If `~/Library/Developer/Xcode/DerivedData` is over 20 GB, `rm -rf ~/Library/Developer/Xcode/DerivedData/*` before the archive. Frees up Mac disk space without affecting build correctness.

## TestFlight publish (`scripts/ios-archive.sh --upload`)

The variant — beta (`com.qariah.app.beta`) vs prod (`com.qariah.app`) — is picked from the current git branch:

- **On `qariah-main`** → prod. Bundle id `com.qariah.app`, QF prod env (sourced from `.env.local` `QF_PROD_*`). Ships to App Store reviewers + prod TestFlight tester groups.
- **Anywhere else** (sprint branches, detached HEAD, worktrees) → beta. Bundle id `com.qariah.app.beta`, QF prelive env. Side-by-side install with the App Store app via the beta tester group.

`--beta` and `--prod` flags override the auto-detection. `-y` skips the confirmation prompt. Both variants print the resolved bundle id + branch + reason before doing anything, and the prod prompt is intentionally extra-noisy because a stray `--prod` from a sprint branch (or a forgotten branch switch) could ship untested code to App Store reviewers.

```bash
# Sprint branch / worktree → beta (most common case)
./scripts/ios-archive.sh --upload

# qariah-main → prod (when last beta has been tester-validated)
git checkout qariah-main
./scripts/ios-archive.sh --upload
```

iOS uses the bundle id as the unique app identity, so the two variants don't collide on tester devices. `scripts/ios-archive.sh` hands each call to the Qariah wrapper `scripts/qariah-ios-archive.sh`, which runs the inherited script as a child for the archive. The wrapper patches `ios/Qariah.xcodeproj/project.pbxproj` (bundle ids + `CFBundleDisplayName` → "Qariah Beta" + the BETA-banded AppIcon + the beta App Group in the entitlements, the Info.plist files and the share extension) in place before xcodebuild and restores it via an `EXIT` trap on beta runs — working tree stays clean regardless of success or failure.

Each `--upload` writes `build/last-beta-build.json` or `build/last-prod-build.json` (gitignored) and appends to `build/testflight-uploads.ndjson` — audit trail for which SHA shipped which variant when.

### One-time portal setup (do once per Apple developer account)

1. **Apple Developer → Identifiers**: register `com.qariah.app.beta`, `com.qariah.app.beta.share-extension` and `com.qariah.app.beta.widget` as App IDs. Match the capabilities of the production identifiers (Push Notifications, Sign in with Apple if used, App Groups, Background Modes if relevant). Since Sprint 50 (TECH_DEBT #289) the beta has its own App Group: register `group.com.qariah.app.beta` (Identifiers → App Groups) and tick it on all three beta App IDs. For one release the beta app also needs `group.com.qariah.app` (it moves its old data from that group at the first launch), so keep that group ticked on `com.qariah.app.beta`. `./scripts/ios-archive.sh --dry-run --beta` reads the portal (read only) and prints the exact owner step when a group is missing.
2. **Apple Developer → Profiles**: with automatic signing in `ExportOptions.beta.plist`, xcodebuild's `-allowProvisioningUpdates` + the App Store Connect API key flags will mint the profiles on first archive. Manual signing? Generate a TestFlight distribution profile for each of the two new App IDs.
3. **App Store Connect → My Apps → +**: create a new app record for `com.qariah.app.beta`. Reuse the production icon and description for TestFlight-only delivery; no App Store review needed. Enable TestFlight.
4. **Local config**: copy `ios/ExportOptions.beta.example.plist` to `ios/ExportOptions.beta.plist` (gitignored — contains your team id) and fill in `teamID`. Same for `ios/ExportOptions.plist` for the prod variant. The script refuses to archive if the relevant export plist is missing.

### Build-from-current-main semantics (worth knowing)

The prod-from-`qariah-main` flow ships **whatever main HEAD is** at archive time, not necessarily the exact SHA of the most recently shipped beta. For Qariah's typical cadence (1-day sprints, beta shipped at sprint close, prod promoted at the next sprint's close) these are usually the same commit. But if main has advanced since the validated beta — e.g. an off-sprint hot-fix landed between sprints, or sprint N+1 already merged — prod will include those additional commits, **and they will not have gone through a beta cycle**. The pre-upload confirmation prompt is the moment to consider that.

If you specifically need to ship the exact byte-for-byte build that testers validated, check out the beta's SHA directly (visible in `build/last-beta-build.json`) before running the archive.

### Open caveats

- **OAuth callback scheme (resolved 2026-06-17).** The OAuth callback scheme `com.qariah.app` is an Android URL scheme only. The iOS `CFBundleURLTypes` must not contain it, because it breaks `ASWebAuthenticationSession`. After a change to iOS auth or to the `scheme` array, check that the shipped IPA has only the `qariah` and `exp+qariah` URL schemes.
- **App Group (changed in Sprint 50, TECH_DEBT #289).** Each archive uses `group.<app bundle id>` (`config/iosAppGroup.js`). Production and `--public-beta` keep `group.com.qariah.app`; `--beta` uses `group.com.qariah.app.beta` for the app, the share extension and the widget (`scripts/ios-app-group.mjs`, restored by the `EXIT` trap). Before, the beta shared the production container: a beta widget command could run in the production app, and the two apps shared their MMKV data. For one release the beta app also lists `group.com.qariah.app` and copies its MMKV and widget files from it at the first launch (`modules/qariah-app-group`, which only reads the old group). The next release sets `MOVE_DATA_FROM_PRODUCTION_GROUP` in `config/iosAppGroup.js` to `false`.

## Where things live

- `config/branding.js` + `config/branding.d.ts` — every brand string, link, color, asset path. The file is CommonJS so that `app.config.js` can `require()` it; the `.d.ts` gives the types.
- `config/featureFlags.ts` — every feature gate.
- `services/auth/` — Qariah-only (Bayaan has no auth).
- `services/userState/` — Qariah-only (QF user-store sync layer).
- `assets/data/catalog.json` — Qariah's bundled reciter catalog fallback.
- `data/reciters-fallback.json` — replaced with Qariah's catalog (Bayaan schema preserved).
- `planning/` — Qariah-specific planning docs and ADRs.
- `DIVERGENCE_LEDGER.md` — the single source of truth on fork debt.
