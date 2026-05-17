# Contributing to Qariah v2

Qariah v2 is a fork of `thebayaan/Bayaan` rebranded for the female-reciter Quran app market. Most of the contribution model inherits from Bayaan's `CONTRIBUTING.md` — read that first.

This file documents the **Qariah-specific** rules layered on top.

## Operating principles

1. **Multi-tenant first.** Before adding any divergent change, ask: *"can this be a multi-tenant config in Bayaan?"* If yes, refactor in Bayaan and PR upstream; Qariah's config differs.
2. **Feature flags, not deletions.** Hide features Qariah doesn't want via `config/featureFlags.ts`; never delete the upstream code. Deletions are merge-conflict nightmares.
3. **DIVERGENCE_LEDGER.md is the single source of truth** for fork debt. Every divergence gets a row.
4. **Branding-conformance lint is a hard CI gate** — hardcoded "Bayaan" or "thebayaan.com" outside `config/branding.ts` fails the build.

## Branch model

- `qariah-main` — primary working branch. Tracks `origin/qariah-main`. Periodically merges from `upstream/develop` (Bayaan's main feature branch).
- `chore/upstream-sync-{date}` — created weekly by the upstream-sync cron; reviewed manually before merging into `qariah-main`.
- `qariah/{feature}` — feature branches off `qariah-main`. PR'd into `qariah-main`.
- Sprint worktrees per the inherited Sprint discipline from `~/claude/quran-core` (see `~/.claude/skills/qariah-sprint-kickoff/SKILL.md`).

## Pull request discipline

- **PR target is `qariah-main`**, not `main`.
- Before opening a Qariah PR: run `npx prettier --write` and `npx tsc --noEmit` (same as Bayaan).
- **Branding check:** if your PR adds any hardcoded brand string, the `branding-conformance.yml` CI workflow will fail. Move the string to `config/branding.ts` or, if it's genuinely allowed (a docs file, a comment, etc.), add the file path to the allowlist in `.github/workflows/branding-conformance.yml`.
- **Divergence-ledger update:** if your PR introduces or removes a divergence from upstream Bayaan, update `DIVERGENCE_LEDGER.md` in the same PR.
- **Boot-gate verification:** PR description must include confirmation that you ran `npm run ios` and `npm run android`, the app launched past splash, and the changed surface works end-to-end. Typecheck-passing alone is not sufficient.
- **Multi-tenant discipline:** if your PR is the *implementation* side of a multi-tenant refactor that should be upstreamed, link the upstream Bayaan PR in your description.

## Upstreaming workflow

When a divergence is identified as upstream-able:

1. Run the `upstream-first-refactor-check` skill to design the multi-tenant refactor.
2. Create a feature branch in `~/claude/Bayaan` (the Bayaan working tree, not qariah-v2). Push to `omar-zarka/Bayaan`. Open PR to `thebayaan/Bayaan develop`.
3. Once that PR merges, the next weekly upstream-sync into Qariah picks it up automatically. Qariah's `config/branding.ts` (or equivalent) just sets a different value.
4. Update `DIVERGENCE_LEDGER.md` row from "Local-only" to "Upstream PR merged."

## Sprint discipline

Sprints run in worktrees. Each sprint:

1. Kickoff: `qariah-sprint-kickoff` skill (reviews divergence ledger, checks for pending upstream merges).
2. Work in worktree branch.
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

1. **Version sync.** `node scripts/verify-version-sync.js` returns clean (it auto-runs as the first step of `scripts/ios-archive.sh`).
2. **Branding-conformance CI** is green on the release commit.
3. **Auth scope-widening guard (TECH_DEBT #5).** If this release widens any QF OAuth scope, adds a new SecureStore key, or changes the token shape: bump the `qariah.auth.v2.*` SecureStore key prefix to `qariah.auth.v3.*` (and increment per-release thereafter). iOS Keychain entries persist across app uninstall — if you don't bump the prefix, returning users from prior installs will read stale tokens with the old scope set and silently fail auth checks. Bumping the prefix forces a re-auth, which is the safe behavior.
   - Files to update: `services/auth/tokenStore.ts` (key constants), `services/userState/storage.ts` if it mirrors any auth keys, and any AsyncStorage sidecars (`@qariah:v1*`) that depend on the auth scope.
   - Document the bump in `DIVERGENCE_LEDGER.md` (auth row) and the release retro.
4. **TestFlight build number is monotonically increasing.** The `verify-version-sync.js` step asserts this; if you squash-merge a stack of PRs the rev-list count drops — bump the marketing version (e.g. 3.1.1 → 3.1.2) so the next build number is again above the last shipped one.
5. **iOS platform support installed.** After a major Xcode auto-update: `xcodebuild -downloadPlatform iOS` (NOT `-downloadAllPlatforms` — we don't ship watchOS/tvOS, save the ~8 GB).
6. **DerivedData reclamation.** If `~/Library/Developer/Xcode/DerivedData` is over 20 GB, `rm -rf ~/Library/Developer/Xcode/DerivedData/*` before the archive. Frees up Mac disk space without affecting build correctness.

## Where things live

- `config/branding.ts` — every brand string, link, color, asset path.
- `config/featureFlags.ts` — every feature gate.
- `services/auth/` — Qariah-only (Bayaan has no auth).
- `services/userState/` — Qariah-only (QF user-store sync layer).
- `assets/data/catalog.json` — Qariah's bundled reciter catalog fallback.
- `data/reciters-fallback.json` — replaced with Qariah's catalog (Bayaan schema preserved).
- `planning/` — Qariah-specific planning docs and ADRs.
- `DIVERGENCE_LEDGER.md` — the single source of truth on fork debt.
