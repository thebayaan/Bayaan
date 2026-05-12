# Handoff — Sprint 10 close (2026-05-10)

**Branch:** `qariah-main` after squash-merge of PRs #3, #4, #5, #6, #7, #8 (HEAD `06a376e`).
**Worktree:** main `~/claude/qariah-v2`. Sprint 10 worked from the main worktree (no per-sprint worktree this sprint — it wasn't kickoff-skill-driven). Three transient agent worktrees (`qariah-v2-brand`, `qariah-v2-home-row`, `qariah-v2-tabs`) were created mid-session for agent isolation and cleaned up at close.

Read once at session start. Operational source-of-truth: `CLAUDE.md`, `planning/retro-sprint-10.md`, `TECH_DEBT.md`, `DIVERGENCE_LEDGER.md`.

---

## State at handoff

- **Sprint 10 — CLOSED** same-day 2026-05-10. **Not skill-driven** (opportunistic; sparked by Sentry dashboard triage). ~5 hr foreground.
- **6 PRs landed on `qariah-main`**: #3 (Sentry noise), #4 (brand artwork), #5 (home rows), #6 (women copy), #7 (tabs rename), #8 (HeadphonesIcon converge on Feather).
- **TestFlight 3.1.0 (872) UPLOADED.** Delivery UUID `65101aae-5835-48dd-965a-160d07e0d4f5`. First Qariah build with production brand artwork end-to-end (icons, splash, About page logo, Android notification icon).
- **Hard rules #10–#12 added to CLAUDE.md** — one-worktree-per-agent, `adb reverse` for Android, no broad `pkill` while altool uploads.
- **4 new TECH_DEBT rows:** #43 (SurahNameV4 typeface race, OPEN), #44 (dead routes, RESOLVED), #45 (Java 21 not enforced in `npm run android`, OPEN), #46 (worktree bootstrap gaps, OPEN).
- **8 new ledger rows** + 1 row status-flipped to Resolved 10 (placeholder artwork).
- **Branding-conformance lint:** ✓ GREEN on all 6 PRs.
- **Typecheck:** ✓ clean.

## Boot-gate evidence

| Platform | Stage | Status |
|---|---|---|
| iOS | `tsc --noEmit` | ✅ clean |
| iOS | `npm run ios` cold build from `qariah-main` | ✅ ARCHIVE SUCCEEDED |
| iOS | Real-sim install + launch (iPhone 16 Pro) | ✅ `com.qariah.app` launched past splash, all 4 PR changes visible via user screenshots |
| iOS | TestFlight 3.1.0 (872) upload | ✅ Delivery UUID `65101aae-5835-48dd-965a-160d07e0d4f5`; 140,826,956 bytes in 3.578s @ 39.4 MB/s |
| iOS | Real-device install of build 872 | ⏳ user-paced |
| Android | `tsc --noEmit` | ✅ clean |
| Android | `npm run android` cold build | ✅ BUILD SUCCESSFUL |
| Android | Real-emulator install (`qariah_pixel_7`) | ✅ after `adb uninstall` + `adb reverse` workarounds |
| Android | Real-emulator launch past splash | ✅ `MainActivity` topResumed; no Worklets crash after unified rebuild from `qariah-main` |

## Active artifacts (where things live)

| Artifact | Location | Notes |
|---|---|---|
| Sprint 10 retro | `planning/retro-sprint-10.md` | Full breakdown of all 6 PRs + lessons + standing rules |
| This handoff | `planning/handoffs/handoff-sprint-10.md` | Bootstrap for next session |
| TestFlight IPA | `build/export/Qariah.ipa` (140 MB) | Local; build 872 |
| iOS archive | `~/Library/Developer/Xcode/Archives/2026-05-11/Qariah-3.1.0-872.xcarchive` | Visible in Xcode Organizer |
| Brand-master logos | `assets/branding/_source/qariah-logo-short.png` + `qariah-logo-full.jpeg` | Single source of truth for the 8 derived PNG variants. Recipe in `assets/branding/README.md` regenerates all variants from this master. |
| Generated artwork | `assets/branding/{icon,ios-light,ios-dark,ios-tinted,adaptive-icon,splash-icon,splash-icon-dark,notification_icon}.png` | Sage `#a4bba9` + Teal `#2f5059` palette |
| About / Onboarding icon | `assets/images/icon.png` | SECOND copy of the brand icon. Imported by `app/(tabs)/(d.settings)/about.tsx`, `components/modals/WhatsNewOnboarding/OnboardingPage.tsx`, `components/modals/WhatsNewModal.tsx`, `components/changelog/ChangelogContent.tsx`. Sprint 10 fixed the Sprint-6 oversight that missed this. |
| Mockup HTML | `planning/branding-mockup/index.html` + `generated-preview.html` | Iteration artifacts; both single-file HTML with base64-inlined images. Reference for future redesign passes. **Currently untracked** — not committed. Decide in Sprint 11 whether to commit or `.gitignore`. |

## Open PRs at handoff

**None open in qariah-v2.** All 6 Sprint-10 PRs merged + branches deleted.

**Companion upstream PR not yet filed:**
- The dead `<Stack.Screen>` route cleanup (PR #3) exists verbatim in upstream Bayaan. Code-reviewer agent confirmed during PR #3 review. Should be the first upstream PR of Sprint 11.

## Bootstrap commands (for next-session Claude)

```bash
cd ~/claude/qariah-v2
git checkout qariah-main && git pull --ff-only
git status                                                       # should be clean
git log --oneline -8                                             # confirm Sprint 10 squashes
node scripts/generate-version.js | head -10                       # current version: 3.1.0 (872+)
gh pr list --repo omar-zarka/qariah-v2 --state open               # should be empty
gh pr list --repo thebayaan/Bayaan --state open --author '@me'    # 5 in flight pre-S10
```

## Sprint 11 candidate scope (carry-overs + new)

**Carry-overs from Sprint 10 deferred:**
- **First task:** companion upstream Bayaan PR for the dead `<Stack.Screen>` routes. Cross-fork goodwill PR.
- **TECH_DEBT #43 real fix** — replace `useFonts` fallback in `SurahDivider` + `SkiaPage` + `ContinuousMushafView` + `SkiaSurahHeader` with sync `useSyncExternalStore` read of `mushafPreloadService.fontMgr`. Once landed, drop the `beforeSend` substring filter. Same race exists upstream → PR-able.
- **TECH_DEBT #35 finish** — 39 remaining `react/no-unused-prop-types` findings → flip rule from `'warn'` → `'error'`.
- **TECH_DEBT #45** — wire `JAVA_HOME=$(/usr/libexec/java_home -v 21)` into `npm run android` script.
- **TECH_DEBT #46** — bootstrap-android-local-properties + .env.local for worktree creation.
- **TECH_DEBT #36/#37/#38** — Sprint 8 carry-overs.
- **CLAUDE.md cleanup** — move Sprint 8 + Sprint 7 detail sections into archives (collapse to one-liners under "Older sprints" — DONE in this sprint's close-out already, verify in next session).

**Carry-overs (user-paced):**
- PostHog dashboards UI build-out (spec at `planning/posthog-dashboards.md`).
- Sentry alerts UI (3 rules; spec at `planning/sentry-setup.md`).
- App Store Connect listing UI paste-in (copy at `planning/app-store-listing.md`).
- Real-device walkthrough of TestFlight 872 (the new Sprint 10 build).
- F path / v1 keystore handoff.
- Phone screenshots for stores.
- Bio CSV ingestion.

**Possible new scope:**
- Companion upstream PRs for the multi-tenant patterns Sprint 10 sketched in the ledger: home-row-order config, `errorFilters` config field for `Sentry.init.beforeSend`, `country` field on `Reciter`.
- Quarterly divergence audit (Q2 was 2026-05-07 per audit doc; next is due ~Aug).

## Standing rules added this sprint

Already in CLAUDE.md under hard rules #10–#12. Restated here for handoff completeness:

10. **One worktree per concurrent agent.** When launching ≥2 agents that touch shared paths, give each agent its own `git worktree` explicitly in the prompt.
11. **Android emulator + Metro requires `adb reverse`.** After install: `adb reverse tcp:8081 tcp:8081` + launch dev client with `exp+qariah://expo-development-client/?url=http%3A%2F%2Flocalhost%3A8081`. Symptom of skipping: stale JS bundle while native APK is correct.
12. **No broad `pkill -f` while altool uploads.** Caught altool as child of `expo run:ios` once. Use targeted PID kills or `xcrun simctl shutdown` / `adb emu kill`. Recovery: re-run `xcrun altool --upload-app` directly from existing IPA.

## Anti-patterns to avoid

- **Don't custom-SVG a glyph that already exists in `@expo/vector-icons`** (the dominant icon family across this app). Two HeadphonesIcon iterations lost to `Feather.headphones`.
- **Don't size a brand icon to "fill the canvas" on iOS** when matching an inherited placeholder. Match the placeholder's visual scale (~50% of canvas in our case) for visual continuity.
- **Don't trust JS-bundle freshness on Android** if the native APK looks fine. Check `pm dump <pkg> | grep versionName` against what Settings → About shows. Mismatch = Metro reachability issue, not a code bug.
- **Don't `pkill -f` with broad patterns during async sim teardown.** Symptom: TestFlight upload aborts mid-transfer. Recovery: re-upload from the IPA on disk.

## Stash list housekeeping

5 stashes from Sprint 10 agent concurrency races are still in the main worktree's stash list (`stash@{0..4}`). Left in place as evidence of the friction pattern (motivated standing rule #10). Safe to drop in Sprint 11 housekeeping if they're not informative anymore.

## Memory updated

- `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/project_sprint_state.md` — Sprint 10 now "Most recently closed sprint"; Sprint 9 demoted to "Previously closed sprint."
- `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/MEMORY.md` — no change (index unchanged; the sprint-state file is already linked).
