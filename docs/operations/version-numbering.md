# Version numbering — the simple rule

**One marketing version per sprint. Build number auto-derived. Never override.**

That's it. The rest of this doc is just unpacking that rule.

---

## The rule, restated

| Knob | Who sets it | When | How |
|---|---|---|---|
| **Marketing version** (`3.1.6`) | You | Sprint kickoff | `git tag v3.1.N` on the kickoff commit |
| **Build number** (`1115`) | `scripts/generate-version.js` | Every archive | `git rev-list --count HEAD`, auto-patched into Info.plist + build.gradle by `scripts/verify-version-sync.js --fix` |

- Marketing version comes from the latest `v*.*.*` git tag (falls back to `package.json` if no tag).
- Build number comes from `git rev-list --count HEAD + VERSION_CODE_OFFSET` (the offset lives as a constant in `scripts/generate-version.js`; it exists so iOS and Android can share the same auto-derived number — see "Why this rule" below).
- **You never type a build number.** Both platforms auto-derive symmetrically. The only sanctioned exception is bumping the `VERSION_CODE_OFFSET` constant when a one-off Android upload moves Play's global floor above the current auto-derive (rare; see "The fix — `VERSION_CODE_OFFSET`" below).

---

## Picking the marketing version (`x.y.z`)

The version string is `x.y.z` (e.g. `3.1.7`). Each segment is an integer, can be any number of digits (`3.1.10` is fine — semver compares each segment as an integer, not lexically, so `3.1.10 > 3.1.9`). When to bump which:

| Bump | When | What happens to the others |
|---|---|---|
| **z** (patch) | **Default. Every sprint.** Whether the sprint shipped a feature, a fix, or a chore — doesn't matter. | x, y stay. |
| **y** (minor) | A user-visible milestone you'd put in a release-note headline. Also fine to bump if `z` would cross 9 → 10 and you'd rather keep numbers tidy (purely cosmetic — `3.1.10` works fine). | x stays, z resets to 0. |
| **x** (major) | Rebrand, total UX redesign, breaking app-state migration that wipes user data, or a brand-new platform target. Rare — current `3.x.x` was the fork-and-rebrand from Bayaan. | y and z reset to 0. |

**Defaulting to z keeps the rule mechanical** — no per-sprint debate about "is this a feature or a fix." y is for moments you'd want a marketing post about. x is rare.

Concretely, in flight:

| Sprint | Version | Trigger |
|---|---|---|
| 26 | `3.1.6` | (patch, default) |
| 27 | `3.1.7` | (patch, default) |
| 28 | `3.1.8` | (patch, default) |
| 29 | `3.1.9` | (patch, default) |
| 30 | `3.1.10` *or* `3.2.0` | `3.1.10` if nothing headline-worthy; `3.2.0` if e.g. social features ship |

If you bump y to `3.2.0`, the next default sprint is `3.2.1` (z resumes from 1, not 0 — that's a kickoff convention, not a semver rule; just pick one and stick with it).

---

## Why this rule

### iOS — independent per bundle ID

iOS App Store Connect tracks build numbers **per (bundle ID, marketing version) pair**. We have two bundle IDs:

- `com.qariah.app` (prod)
- `com.qariah.app.beta` (beta — distinct app on TestFlight)

Within the same `(bundle_id, marketing_version)` pair, the build number must strictly increase. Across different bundle IDs *or* different marketing versions there is no constraint — beta `3.1.7 (995)` is fine even if a previous `3.1.6 (1106)` exists, because the train is fresh.

**Squash-merge drops the commit count.** A 50-commit sprint branch collapses to 1 commit on `qariah-main`, so `git rev-list --count HEAD` can be hundreds lower after the merge than it was on the branch. If you tried to ship a new beta on the *same marketing version* after a squash-merge, the auto-derived build number would be below the last beta's → upload rejected.

**Sprint-fresh marketing version sidesteps the problem entirely.** Each sprint starts a new `(bundle_id, marketing_version)` train. No history to compete with.

### Android — versionCode is global per package, regardless of marketing version

Google Play tracks `versionCode` strictly-increasing **globally per package name**, ignoring marketing version (`versionName`) entirely. We use the same package name for beta and prod (`com.qariah.app`), so beta and prod compete on the same counter.

Without a fix, this means: if you uploaded `3.1.6 (1115)` to the Play beta track (Sprint 26 did this with a manual leapfrog override after sprint betas hit 1106/1108/1113), then a fresh `3.1.7 (995)` upload built from post-squash-merge `qariah-main` would be rejected even though it's a new marketing version — because `995 < 1115`.

### The fix — `VERSION_CODE_OFFSET`

`scripts/generate-version.js` defines a `VERSION_CODE_OFFSET` constant. The auto-derived build number is `git rev-list --count HEAD + VERSION_CODE_OFFSET`. The offset is sized so the result always lands above Play's per-package floor.

On 2026-05-27 (the first value; later bumps are in "Offset history" below): offset = `120`, count = `997`, output = `1117`. That clears Play's 1116 floor (Sprint 26 leapfrog) and is above the last iOS beta (`3.1.7 (995)`) on its (bundle_id, marketing_version) train. **Both platforms now auto-derive to the same number.** No `BUILD_NUMBER` override needed at archive time.

**When to bump the offset (rare):** only if a manual one-off Android upload moves Play's floor above the current auto-derive again. New value = `(highest Play versionCode ever uploaded) - (current git rev-list --count HEAD) + 1`. Record the bump in `planning/ACTIVE_SPRINTS.md`. Don't bump it for normal sprint cuts — the count keeps growing past the floor on its own.

**Why iOS gets the offset too:** symmetric is simpler than asymmetric. iOS isn't strictly bound by Play's floor (different bundle IDs, per-(bundle, marketing) counters), but using the offset on iOS too means iOS and Android always ship with the same `(version, build)` pair, which makes bug reporting unambiguous. The cost on iOS is zero — `count + offset` still strictly increases on every commit, still resets per marketing-version bump from App Store Connect's POV.

**Long-term cure (deferred):** giving Android its own beta package name (e.g. `com.qariah.app.beta`) would let Android's beta + prod counters separate, mirroring iOS, after which the offset could go to 0. One-time migration cost: new Play Console app for the beta package, existing testers reinstall. See `TECH_DEBT #96` (filed alongside this change).

### Offset history

Each bump of `VERSION_CODE_OFFSET`, newest last. The constant in `scripts/generate-version.js` holds the current value (moved here from the script comment in divergence batch C7, TL-S2).

- 2026-05-27 — set to 120 after Sprint 27 republish. At that time `git rev-list --count HEAD` = 997, Play floor on `com.qariah.app` = 1116 (Sprint 26's manual leapfrog beta upload). 997 + 120 = 1117, one above the floor. iOS beta most recently shipped as `3.1.7 (995)` on `com.qariah.app.beta`; the next iOS beta build at 1117 satisfies the (com.qariah.app.beta, 3.1.7) monotonic constraint because 1117 > 995.
- 2026-06-04 — bumped 120 → 242 for the Sprint 29 public-beta cut. The Sprint 29 internal verification beta uploaded `3.1.8 (1257)` to the Play beta track (a one-off that moved the `com.qariah.app` global floor to 1257), while the post-squash-merge `qariah-main` count had fallen to 1016 → auto-derive 1136 < 1257 would be rejected by Play. New value = 1257 (highest Play versionCode) − 1016 (count) + 1 = 242. 1016 + 242 = 1258 (floor+1); after the offset-bump commit, count 1017 + 242 = 1259, clearing Play's 1257 floor and the iOS (com.qariah.app, 3.1.8) floor of 1135 (Sprint 28 public beta), both platforms symmetric. See planning/ACTIVE_SPRINTS.md.
- 2026-06-06 — bumped 242 → 246 for the off-sprint Ambient-overlay-off beta (PR #51). Sprint 30 shipped `3.1.8 (1270)` to BOTH beta tracks (iOS `com.qariah.app.beta` + Play beta), setting the floor at 1270. The squash-merge of PR #50 (CI fix) + #51 (ambient) collapsed the Sprint-30 branch commits → post-merge `qariah-main` count fell to 1024 → auto-derive 1266 < 1270 would be rejected by both Play and TestFlight. New value = 1270 (highest shipped versionCode) − 1025 (count after this offset-bump commit) + 1 = 246. 1025 + 246 = 1271, clearing the 1270 floor on both platforms, symmetric.
- 2026-06-20 (Redmi play-freeze hotfix): the squash-merge of PR #214 dropped `qariah-main` count to 1094 → auto-derive 1340, below Play's floor of 1348 (Sprint-36 internal beta vc1348). Bumped 246 → 255 so the count after the offset-bump commit (1095) derives 1350, clearing 1348 on both platforms, symmetric. Recorded in planning/ACTIVE_SPRINTS.md.
- 2026-09-07 (first daily auto-sprint): the 3.2.x line shipped from release/3.2.0-pre-sdk56, whose commit count ran ahead of qariah-main; the last uploads were Play internal vc1767 + TestFlight 3.2.1 (1767) on 2026-09-05, while qariah-main derived 1663. New value = 1767 (highest shipped versionCode) − 1409 (count after this offset-bump commit) + 1 = 359. 1409 + 359 = 1768, clearing 1767 on both platforms, symmetric. Recorded in planning/ACTIVE_SPRINTS.md (auto/2026-09-07 row).
- 2026-10-21 (Sprint 50, TECH_DEBT #336): the beta-only Sprint 49 branch uploaded TestFlight `com.qariah.app.beta` 3.2.2 (3402); its count ran about 32 commits ahead of qariah-main, which derived 3375. App Store Connect refuses a later 3.2.2 build with a lower number on that app. New value = 3402 (highest shipped build) − 3018 (count after this offset-bump commit) + 1 = 385. 3018 + 385 = 3403, above the TestFlight floor 3402 and the Play floor 3369. Recorded in planning/ACTIVE_SPRINTS.md (Sprint 50 row).

### Crash lineage — v1 (Flutter) or v2

The old Flutter app (v1) and this app (v2) use the same package `com.qariah.app`. A crash report of v1 can reach Play vitals and Sentry, but v2 code cannot fix it.

- **Use the frame lineage first.** A frame of `libflutter.so`, `io.flutter`, `dart:`, `FlutterRenderer`, `com.ryanheise` or `just_audio` is v1: a React Native build cannot contain one. A frame of `com.facebook.react`, `libhermes.so`, `libjsi.so`, `com.swmansion.` or `expo.modules` is v2.
- **Do not use a versionCode to tell v1 from v2.** The late v1 builds reached vc1255, and v2 started at about vc812, so the two ranges overlap. A versionCode is only a weak tiebreaker when no frame of either list is present, and then the lineage stays `unknown`.
- The rule is code in `scripts/lib/app-lineage.mjs` (`classifyAppLineage()`). `scripts/play-vitals-triage.mjs` and `scripts/sentry-triage.mjs` both use it. The Sentry triage files no GitHub issue for a `v1` issue, and its summary prints the count (`v1 skipped N`).

---

## The flow per sprint

```
Kickoff (Sprint N)
├── Bump tag: git tag v3.1.N -m "Sprint N" (on the kickoff commit)
├── Branch off qariah-main: sprint-N-...
└── Work...

End-of-sprint beta
├── Boot-gate (both platforms — hard-rule #5)
├── ./scripts/ios-archive.sh --beta --upload          → 3.1.N (M)  to com.qariah.app.beta
└── ./scripts/android-archive.sh --bundle && \
    ./scripts/android-upload-play.sh --track=beta → 3.1.N (M)

PR + squash-merge to qariah-main
├── Commit count drops on qariah-main (doesn't matter — new marketing version next sprint)
└── Re-create the v3.1.N tag on the merge commit + push

Prod cut from qariah-main (when sprint validated)
├── ./scripts/ios-archive.sh --prod --upload          → 3.1.N (P)  to com.qariah.app
└── ./scripts/android-archive.sh --bundle --prod && ./scripts/android-upload-play.sh --track=production --status=draft → 3.1.N (P)
```

After the squash-merge, the prod build number `P` will be **lower** than the beta build number `M`. That's fine — different bundle IDs, independent counters in App Store Connect / Play Console.

---

## "Beta is one (or a few) steps ahead of prod"

Within marketing version `3.1.N`:
- **Latest beta** = built from the sprint branch (or the merge commit) with all sprint commits visible to `git rev-list --count`.
- **Latest prod** = built from `qariah-main` AFTER the squash-merge, so the count dropped.
- Beta's build number > prod's build number, naturally.
- They never collide because their bundle IDs differ.

Don't try to make them match. The relationship "beta ahead of prod within the same marketing version" is the intended pattern.

---

## What if I need a hotfix beta on the same marketing version?

You're already on, say, `3.1.7 (1140)` beta. You add a fix commit. New commit lands → count goes to 1141 → cut new beta → `3.1.7 (1141)`. Auto. Done.

**If the count is below the prior beta** (because you forgot to merge a branch, or cut from a stale base), bump the marketing version: `git tag v3.1.8`. Then cut. This is the escape hatch — it's also the trigger to ask "why is my base behind?"

---

## What `--beta` actually changes

`./scripts/ios-archive.sh --beta` only swaps four things:

1. AppIcon → BETA-banded variant (orange band)
2. `CFBundleDisplayName` → "Qariah Beta"
3. Bundle ID → `com.qariah.app.beta`
4. QF env → prelive (`apis.preprod.quran.foundation`)

It does **not** touch `branding.js`, `featureFlags.ts`, `homeRowConfig`, or any other product surface. If beta and prod render differently inside the app, the bug is in source, not in the archive variant.

---

## Common screw-ups (and the fix)

| Symptom | Root cause | Fix |
|---|---|---|
| iOS upload rejected ("must be greater than X") | Same marketing version + lower commit count after squash-merge | Bump `v3.1.N` tag |
| Android upload rejected ("Version code X has already been used" / "must be higher than Y") | Someone uploaded an Android build with `BUILD_NUMBER` override that exceeded the current offset-adjusted auto-derive, raising Play's floor again | Bump `VERSION_CODE_OFFSET` in `scripts/generate-version.js` to `floor - count + 1`. Record in `ACTIVE_SPRINTS.md`. Should be very rare now that the offset is in place. |
| Beta shows a bug that's fixed on `qariah-main` | Last beta was built from a branch that predated the fix | Cut a fresh beta from `qariah-main` |
| Prod and beta render differently | Some divergence in source — `--beta` doesn't gate features | Check `branding.js`, `featureFlags.ts`, anything reading `__DEV__` or `ENV` |
| Confused about which marketing version is in flight | Tag wasn't re-created on the merge commit | `git tag -d v3.1.N && git tag v3.1.N <merge-sha> && git push origin v3.1.N --force-with-lease` |
| iOS and Android shipped with different build numbers on same marketing version | Someone passed `BUILD_NUMBER=N` on one platform but not the other | Don't pass `BUILD_NUMBER` — let auto-derive run on both. If you genuinely need a higher floor on Android, bump `VERSION_CODE_OFFSET` instead so both platforms get it. |

---

## TL;DR cheatsheet

```bash
# At sprint kickoff:
git tag v3.1.N -m "Sprint N kickoff" && git push origin v3.1.N

# At sprint close (after merge to qariah-main):
git tag -d v3.1.N
git tag v3.1.N <merge-sha>
git push origin v3.1.N --force-with-lease

# To cut a beta:
./scripts/ios-archive.sh --beta --upload
./scripts/android-archive.sh --bundle && ./scripts/android-upload-play.sh --track=beta

# To cut a prod (from qariah-main only):
./scripts/ios-archive.sh --prod --upload
./scripts/android-archive.sh --bundle --prod && ./scripts/android-upload-play.sh --track=production --status=draft
# A production upload needs an explicit --status. `draft` waits for you to start the
# rollout in the Play Console. `--status=inProgress --user-fraction=0.01`
# starts a 1% staged rollout. `--status=completed` sends the build to 100% of
# users at once. Ramp, halt or complete a live rollout in the Play Console.
# The uploader refuses a production upload while a staged rollout is live
# (an upload can stop it): complete or halt that rollout first.
```

That's the whole guide. If a situation isn't covered here, default to "bump the marketing version tag and let the build number auto-derive."
