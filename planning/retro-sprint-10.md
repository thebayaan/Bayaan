# Sprint 10 Retro — 2026-05-10

Same-day kickoff + close. Foreground session, ~5 hr from PR #3 open through TestFlight 3.1.0 (872) delivery. **Not skill-driven** — opportunistic batch of PRs sparked by Sentry dashboard triage, escalated into a brand-artwork rollout + three orthogonal copy/nav improvements driven by parallel agents.

## Headline

**Six PRs landed on `qariah-main` + TestFlight build 872 delivered to App Store Connect** (Delivery UUID `65101aae-5835-48dd-965a-160d07e0d4f5`).

Net effect for users:
- Production Qariah brand artwork (icons, splash, About-page logo, notification icon) replaces inherited Bayaan placeholders.
- Home tab top rows now: Continue Listening → Explore by Rewayah → Trending This Week. Follow Along + Exclusives hidden via new feature flags.
- Bottom tab renamed Home → **Listen** with a Feather `headphones` glyph; Surahs → **Mushaf**.
- "female reciters" → "women reciters" in About + Onboarding copy.
- Two Sentry-surfaced bugs silenced: dead `<Stack.Screen>` route warnings on every nav + a transient `Couldn't create typeface for SurahNameV4` Skia error from a useFonts/preload race.

## What shipped

### PR #3 — Sentry noise cleanup (merged `ebfa964`)

Three triaged from the Sentry breadcrumb log:
- Dead `<Stack.Screen name="account">` in `app/(tabs)/(d.settings)/_layout.tsx` (no `account.tsx`; no `router.push('/account')` anywhere in repo).
- Dead `<Stack.Screen name="settings/*">` ×8 in `app/(tabs)/(a.home)/_layout.tsx` (no nested `settings/` folder; no callers).
- `Couldn't create typeface for SurahNameV4` filtered at `Sentry.init.beforeSend` via a tiny substring allowlist. Root cause documented as TECH_DEBT #43 — the real fix is replacing the `useFonts` fallback in `SurahDivider` / Skia mushaf views with a sync `useSyncExternalStore` read of `mushafPreloadService.fontMgr`.

Code-reviewer agent green-lit it. Both dead-route classes exist verbatim in upstream Bayaan — companion upstream PR is the obvious follow-on.

### PR #4 — Brand artwork rollout (merged `a1ed6ec`)

Eight icon/splash variants generated from a single master logo (`assets/branding/_source/qariah-logo-short.png`, 1024² PNG with transparent bg, dark teal `#2f5059` + sage `#a4bba9`). Recipe baked into `assets/branding/README.md` for re-derivation. iOS asset catalog + Android resources at all densities refreshed via surgical replacements + `expo prebuild --platform android` (with the build.gradle / AndroidManifest noise reverted out of scope).

Color decisions:
- iOS Light icon — logo on Sage. iOS Dark — sage↔teal-inverted logo on Teal. iOS Tinted — white silhouette.
- Android adaptive bg → Sage. Splash light → Sage. Splash dark → Teal. (Splash bg matches icon bg so launch animation is seamless.)
- Android notification icon → Q-outline + mushaf, white-on-transparent (book detail retained per user feedback after first pass dropped it).

Mid-sprint corrections:
- iOS icon was initially too tight (870px in 1024 canvas); reshrunk to 560px to match the inherited Bayaan asterisk's airier visual weight.
- Sprint-10 rollout initially missed `assets/images/icon.png` — a second copy of the brand icon imported by About / WhatsNew modal / Onboarding / Changelog. Overwrote with the new Qariah icon so all four screens picked it up.

### PR #5 — Home row reorder + flag-gate Follow Along/Exclusives (merged `6a53227`)

Top three rows on Home tab now: Continue Listening, Explore by Rewayah, Trending This Week. Follow Along + Exclusives hidden behind new `qariahFollowAlongRow` + `qariahExclusivesRow` feature flags (both `false`). Rest of `RecitersView.tsx` order preserved relative to itself.

Done via agent. Agent reported concurrent-session friction with the female→women + tab-bar agents racing in the same working tree; isolated itself to `~/claude/qariah-v2-home-row` worktree and finished cleanly.

### PR #6 — `female` → `women` in user-facing copy (merged `df83ce4`)

5 occurrences across 4 files:
- `app/(tabs)/(d.settings)/about.tsx` "Our Mission" body
- `app/onboarding/index.tsx` welcome subtitle
- `data/onboardingPages.ts` (header comment + welcome page description)
- `config/featureFlags.ts` Adhkar flag comment

All `data/*.json` Quran translation / tafseer / adhkar files correctly skipped — those are scripture content, not Qariah brand voice.

### PR #7 — Tab bar: Home → Listen + Surahs → Mushaf (merged `4232e1b`)

Renamed labels in `app/(tabs)/_layout.tsx` (6 sites: iOS NativeTabs trigger + label, iOS Surahs label, Android `Tabs.Screen` titles ×2, tablet `Tabs.Screen` titles ×2). New `HeadphonesIcon` added to `components/Icons.tsx`; cases for `(a.home)` updated in `BottomTabBar` + `TabletSidebar`. **Did not rename the route directory** `(a.home)/` (would invalidate every `router.push()`).

First attempt deadlocked with the copy-female-to-women agent on shared files in the main working tree. Retry in isolated worktree (`~/claude/qariah-v2-tabs`) succeeded.

### PR #8 — Cleaner HeadphonesIcon (merged `06a376e`)

Three iterations on the headphones glyph:
1. Custom three-subpath SVG — earcup rectangles looked like detached blobs at 24px.
2. Single-path Lucide-style outline — featureless dome silhouette.
3. **Final: `<Feather name="headphones" />`** — drop the custom SVG entirely; use the icon family already dominant across the rest of the app (Settings, Storage, Credits, Collection, Loved, Notes, Bookmarks, Reciter Choice all import Feather). Consistent line weight, no design churn. `filled` prop dropped — Feather doesn't ship one and authoring a match produced uglier shapes.

### TestFlight delivery (post-merge)

`scripts/ios-archive.sh --upload` ran cold against `qariah-main` at `06a376e`. Archive created at `~/Library/Developer/Xcode/Archives/2026-05-11/Qariah-3.1.0-872.xcarchive`. IPA at `build/export/Qariah.ipa` (140 MB).

**First upload attempt got cut short** at altool's "asset description" phase — an aggressive `pkill -f 'expo run:'` from sim teardown caught altool as a child process. The IPA itself was intact; retried `xcrun altool --upload-app` directly: succeeded in 3.578s at 39.4 MB/s. Delivery UUID `65101aae-5835-48dd-965a-160d07e0d4f5`.

## Boot-gate

✓ iOS sim — iPhone 16 Pro, 18.2, `com.qariah.app/.MainActivity` launched past splash, all 4 PR changes visible (verified via user screenshots).
✓ Android emulator — `qariah_pixel_7`, `com.qariah.app/.MainActivity` topResumed past splash, no Worklets crash after the unified rebuild from `qariah-main`.

## What went well

1. **Parallel agents finally landed real work.** Three orthogonal feature changes (#5, #6, #7) shipped in parallel as independent PRs without me hand-holding. Total wall-clock from launch → all-merged: under an hour.
2. **Code-reviewer agent's PR #3 review was crisp** — pulled the PR locally, grepped for `/account` callers in upstream Bayaan, confirmed the dead routes there too. Decision: ship it + file companion upstream PR.
3. **The brand-artwork recipe is reproducible.** The 8 PNG variants regenerate from one master via `magick` invocations baked into `assets/branding/README.md`. If the master changes, one script run gets us back to a clean set.
4. **Worktree pattern saved us.** Once the tab-bar + home-row agents spawned isolated worktrees, the deadlock dissolved instantly. Vindicates the qariah-sprint-kickoff skill's worktree-per-sprint default.

## What hurt

1. **Concurrent agents in the SAME worktree = deadlock.** Two agents (#5, #7) and the female→women agent collectively burned ~45 min stash-juggling each other's edits before two of them gave up + retried in worktrees. The third (`copy-female-to-women`) had to manually `git branch -f` to move its commit. Codified as Sprint 10 standing rule #1.

2. **Android emulator JS bundle drift.** Android showed Version 2.2.0 + Bayaan asterisk on About page for ~30 min before I realized the emulator couldn't reach Metro at the LAN IP `192.168.4.65:8081` that Expo CLI advertises by default. Fix: `adb reverse tcp:8081 tcp:8081` + relaunch the dev client with `exp+qariah://expo-development-client/?url=http%3A%2F%2Flocalhost%3A8081`. The native APK was fine; only the JS-side bundle was stale. Codified as Sprint 10 standing rule #2.

3. **Feature flags > redesigning the wheel.** Wrote a custom `HeadphonesIcon` SVG twice (first 3-subpath, then Lucide-style single-path) and both looked worse than just using `Feather.headphones` from `@expo/vector-icons` (already used by 8+ other surfaces in the app). The instinct to "match the custom-Icons.tsx aesthetic" was wrong here — consistency with the dominant icon family was the right call. Codified informally: when adding a glyph that already exists in `@expo/vector-icons`, use it.

4. **Bayaan asterisk lived in TWO icon files.** `assets/branding/icon.png` (covered by Sprint-6 rollout) AND `assets/images/icon.png` (missed). The latter is what About / WhatsNew / Onboarding / Changelog all import. The brand-rollout PR description specifically called out the iOS asset catalog + Android resources, but didn't audit `require('@/assets/images/*')` callsites. Fix landed mid-sprint.

5. **Initial iOS icon padding was wrong.** 870px logo in 1024² canvas (~85%) looked cramped. Inherited Bayaan asterisk was ~50% — Qariah needed the same breathing room. Easy fix once the user flagged it, but the lesson is: when replacing a placeholder icon, **match the placeholder's visual scale**, not iOS's "fill the icon" guideline.

6. **First TestFlight upload silently aborted.** `pkill -f 'expo run:'` during sim teardown killed altool. Confirmed by altool log's timestamp (07:44, mid-upload) and absence of `UPLOAD SUCCEEDED` line. Retry from existing IPA via direct `xcrun altool --upload-app` succeeded cleanly. **Lesson:** don't run broad `pkill` patterns while an upload is in flight. Use targeted PID kills instead.

## Outstanding from Sprint 10

- Companion **upstream Bayaan PR for the dead `<Stack.Screen>` routes** — both layouts have the same dead declarations. Code-reviewer agent confirmed during PR #3 review. Not opened in Sprint 10; should be the first upstream PR of Sprint 11.
- **TECH_DEBT #43** (SurahNameV4 typeface race) — root cause is the `useFonts` fallback in 4 Skia/Mushaf surfaces racing with `mushafPreloadService.fontMgr`. Sentry noise filtered for now; real fix is swapping the fallback for a sync read of the preload store.
- **Bio CSV ingestion** — still deferred from Sprint 6.
- **Real-device walkthrough of TestFlight 827 (Sprint 8) and 872 (Sprint 10)** — user-paced, not blocking.
- **App Store Connect listing UI paste-in** — user pace.
- **Phone screenshots for stores** — separate session.

## Sprint 10 standing rules

Both surfaced from cross-agent friction this sprint. Will land in CLAUDE.md.

1. **One worktree per concurrent agent.** When launching ≥2 agents that touch shared paths, give each agent its own `git worktree` explicitly in the prompt. Agents racing in the same working tree stash-juggle each other's edits into git limbo. The kickoff skill already worktrees per-sprint; this rule extends that to per-agent within a sprint.

2. **Android emulator + Metro requires `adb reverse`.** `npm run android` defaults the dev-client URL to Expo CLI's host LAN IP, which the emulator's NAT'd network can't reliably reach. The dev client then falls back to a stale cached bundle. Fix: after install, run `adb reverse tcp:8081 tcp:8081` and launch the dev client with the localhost URL: `am start -a android.intent.action.VIEW -d 'exp+qariah://expo-development-client/?url=http%3A%2F%2Flocalhost%3A8081'`. Symptom of skipping this: native APK is correct (verifiable via `pm dump <pkg>`) but the app renders an old JS bundle (e.g. version mismatch between native and Settings → About).

3. **Don't run broad `pkill -f` patterns while an iOS upload is in flight.** `pkill -f 'expo run:'` killed altool as a child of the `expo run:ios` process tree during sim teardown. Use targeted PID kills (or `xcrun simctl shutdown` + `adb -s ... emu kill`) instead. Symptom: altool log stops mid-`UPLOAD_COMPLETE`-waiting phase, no `UPLOAD SUCCEEDED` line, IPA still intact on disk. Recovery: re-run `xcrun altool --upload-app` directly from the IPA.

## Memory / housekeeping

- Worktrees `qariah-v2-brand`, `qariah-v2-home-row`, `qariah-v2-tabs` removed.
- Branches `qariah/sentry-noise-cleanup`, `qariah/brand-artwork-rollout`, `qariah/home-row-reorder`, `qariah/copy-female-to-women`, `qariah/tab-bar-rename`, `qariah/tab-bar-rename-v2`, `qariah/fixup-icons` deleted (local + origin pruned).
- iOS sim + Android emulator torn down at sprint close.
- Metro stopped.
- Stash list still has 5 entries from the agent races (`stash@{0..4}`) — leaving them in place as evidence; can clear in Sprint 11 housekeeping if not useful.
