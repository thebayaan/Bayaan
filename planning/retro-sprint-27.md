# Sprint 27 retro — Inline community reflections (Feature 1) + upstream absorption

**Closed:** 2026-05-26
**Branch:** `sprint-27-qariah-community-reflections-inline`
**Base:** `qariah-main @ 48014e5`
**Commits:** 4 on top of base (`efcbe08` kickoff → `b239cc1` upstream absorb → `d8e5841` feature → `5752daf` boot-gate cleanups)

---

## Outcome

All 6 in-scope stories landed in one session. Branch stayed isolated (no PR merge, no TestFlight upload) per the plan's E2E gate.

| Story | Status | Notes |
|---|---|---|
| **S27.0** Absorb upstream/develop (119 commits) | ✅ | Added mid-sprint per user direction. 14 file conflicts hand-resolved; RFC-014 + RFC-015 retired to upstream-lifted form. |
| **S27.1** `branding.communityReflectionsProvider` seam | ✅ | Lives on `QariahBranding` (Bayaan has no QF integration to plug in). Lazy `require()` per Sprint 24 standing rule #2. |
| **S27.2** Mushaf settings toggle | ✅ | `showCommunityReflections` (default `false`) + Switch card after Translation, gated on provider existing. |
| **S27.3** `listCommunityReflectionsByAyah` service | ✅ | Bracket-array filter shape; live-probed 200 OK on An-Nisa 4:10 against prelive. Resolves Sprint 21 r3's open TODO. |
| **S27.4** `<AyahCommunityReflections />` subcomponent | ✅ | Own subscriptions (toggle + auth) so VerseItem's memo dep array doesn't grow. Module-local cache, custom subscribe/notify. |
| **S27.5** VerseItem wiring | ✅ | Mounted under the Translation block. chapter:verse parsed inline from verseKey. No new VerseItem props. |
| **S27.6** Boot-gate | ✅ | tsc clean, branding-conformance clean, iOS sim + Android emulator both launched past splash with the actual app rendering. |

---

## Sprint hits

1. **Flutter prod code as an oracle.** Sprint 21 r3 spent ~3 hours probing every flat verse-filter shape we could think of against `/posts/feed`. All failed. The actual contract — bracket-array `filter[references][0][chapterId]` — was sitting in the Flutter prod app's `endpoints.dart:260` the whole time. Live probe 2026-05-26 confirmed 200 OK in 30 seconds. The next time we hit a "the API doesn't seem to support what we need" wall on a QF endpoint, check `~/claude/Qariah-mobile-app-production/` first. **Codified as standing rule #1 below.**

2. **Mid-sprint scope expansion to absorb upstream worked cleanly.** The plan called for deferring upstream absorption to Sprint 28 because of merge-resolvable conflicts in branding.{js,d.ts} + MushafSettingsContent.tsx + VerseItem.tsx. User overrode at kickoff and asked for the rebase. The merge surfaced 14 file conflicts but they resolved in ~30 minutes — none of them touched the Sprint 27 feature files in ways that conflicted with the in-progress work, and the resolution paid off by retiring two QariahBranding-duplicated fields (`playerMushafScrollBehavior`, `timestampCdnBase`) to the upstream-lifted base `Branding` shape. Sprint 26 standing rule #4 (mid-sprint scope expansion is fine when user is foreground-steering) keeps paying off.

3. **`pkill -f` failure-mode rule paid off again.** Hard-rule #12 ban on broad `pkill -f` patterns. Stopped Metro + emulator + sim via targeted PID lookups (`lsof -t`, `pgrep`, `xcrun simctl shutdown`) instead. No collateral kills.

4. **RFC-014 + RFC-015 absorption was symmetric on both sides.** Both lifted from QariahBranding to base Branding identically. The QariahBranding duplicate-declaration pattern (Sprint 26's "lives on QariahBranding while the upstream code-PR is in review; lifts to upstream once merged") is the right shape for in-flight RFC seams — it makes the retirement at merge time a clean delete-only edit.

5. **Live probe before code.** S27.3's implementation was preceded by `/tmp/probe-qf-live.mjs` — a 30-line standalone Node script that hit `postsControllerFeed` with the bracket-array shape against prelive and verified 200 OK + non-empty body. The corresponding code commit went in with high confidence that the runtime contract holds. This pattern saves cycles on every QF-integration feature; should keep using it.

---

## Sprint misses

1. **Boot-gate first attempt hit a Sentry source-map upload failure.** First iOS xcodebuild run failed at the "Bundle React Native code and images" phase because sentry-cli tried to upload source maps to a Sentry project without an org configured (no `sentry.properties` or `.env.sentry-build-plugin` in the worktree). The fix is trivial — `SENTRY_DISABLE_AUTO_UPLOAD=true` env on the xcodebuild invocation. But the *cost* was a full ~3 minute xcodebuild cycle wasted before realizing the error was a Sentry config issue, not a source code issue. **Codified as standing rule #2.**

2. **My initial `xcodebuild ... | tail -25` masked the failure.** The pipe through `tail -25` swallowed the stderr context showing the actual sentry-cli error. The xcodebuild exit code was non-zero but the task notification reported "exit code 0" — the exit propagates through the pipe to `tail`'s exit (0). Trapped me into thinking the build succeeded. **Codified as standing rule #3.**

3. **Sprint 21 r3 should have tried the bracket-array shape.** The plan flagged this as "the bracket-array filter syntax (filter[references][0][chapterId]=X) was NOT tried" in Sprint 21 r3 — and that omission cost Sprint 21 the feature. The reason it wasn't tried: the standalone runtime probe at that time was driven by the SDK's auto-derived method introspection, which (a) didn't surface `postsControllerFeed`'s actual query schema, and (b) defaulted to flat-key encoding. The Flutter prod app's URL-building style would have flagged it. **Same lesson as miss #1 above — codified together.**

4. **Sub-agent dispatch not used this sprint despite the merge being parallelizable.** The 14-file merge resolution could have been split across two sub-agents in worktrees (e.g., one handles app/data/scripts files, one handles config + components). I did it sequentially because the cognitive cost of the dispatch + recombine felt higher than the wall-clock cost of doing them one-by-one. In retrospect, the merge resolution took ~30 min — sub-agent dispatch would have shaved 10-15 min. Worth doing next time the merge surface area is ≥10 files.

5. **Boot-gate verified app launch but did NOT verify the toggle/render path end-to-end.** The sprint plan's E2E section calls for `sign in → enable toggle → navigate to An-Nisa 4:10 → see community reflection inline → tap → opens QuranReflect.com → disable toggle → reflections removed → sign out → reflections panel shows CTA card`. I confirmed the apps launch + render, but did NOT drive the full toggle interaction. **Codified as carryover; user explicitly asked "what do you need" for autonomous E2E and the answer is (a) sign-in path automation and (b) an iOS UI driver like idb.** This is a real gap, not a hidden one.

---

## New standing rules (Sprint 27)

1. **`~/claude/Qariah-mobile-app-production/` is the QF API oracle.** When a QuranReflect API endpoint's behavior is unclear (filter shape, scope, auth), check the Flutter prod app's `lib/utils/endpoints.dart` + `lib/repositories/*_repository.dart` BEFORE writing a runtime probe. The Flutter app has been shipping against the same QF backend for years and encodes the working contract. Sprint 21 r3's wasted hours and Sprint 27's 30-second resolution came from the same root cause — not checking the Flutter app first.

2. **Sentry source-map upload must be opt-out for sim Debug builds in fresh worktrees.** A fresh worktree without `sentry.properties` or `.env.sentry-build-plugin` will fail at the "Bundle React Native code and images" xcodebuild phase because sentry-cli requires an org/project/auth to be resolvable. Sim Debug builds don't need uploaded source maps. Set `SENTRY_DISABLE_AUTO_UPLOAD=true` on the xcodebuild env, OR ensure the worktree's `.env.local` is copied from the parent (it has `SENTRY_AUTH_TOKEN` / `SENTRY_ORG` / `SENTRY_PROJECT`) BEFORE the first xcodebuild run.

3. **Never `| tail -N` an xcodebuild output if you care about success.** xcodebuild's failure context (the specific "error:" lines from a failing script phase) lives 50+ lines from the bottom. Piping to `tail -25` swallows them AND masks the exit code through the pipe. Either redirect xcodebuild stdout/stderr to a file (`xcodebuild ... > /tmp/build.log 2>&1; echo "EXIT $?"`) and inspect with `grep error:` + targeted `tail`, OR pipe to `tee` (`xcodebuild ... 2>&1 | tee /tmp/build.log | tail -25; echo "EXIT ${PIPESTATUS[0]}"`).

4. **Autonomous E2E for QF-authenticated features needs a token-injection harness.** The OAuth flow opens a web view that no autonomous loop can drive without explicit credentials + UI automation (`idb` for iOS, `adb` already works for Android). The minimum viable harness: a helper script that takes a pre-acquired (access_token, refresh_token, expires_at) tuple and writes them into the app's `expo-secure-store` keychain entries under the `qariah.auth.v2.*` prefix BEFORE app launch. Without this, autonomous boot-gate is limited to anon-state verification (app launch past splash, anon CTA card rendering under verses, toggle persistence). This blocks Sprint 27's full E2E gate; user is aware.

---

## Carryovers to Sprint 28

- **Full E2E walkthrough of S27 feature** — needs human-driven sign-in (or the token-injection harness from standing rule #4). The E2E target: An-Nisa 4:10. Validated server-side: returns a real verified reflection.
- **PR + TestFlight + Play promote** — branch isolation lifts once E2E passes.
- **DIVERGENCE_LEDGER row** for `branding.communityReflectionsProvider` (deferred until E2E confirms; row template ready in the plan).
- **Token-injection harness** (per standing rule #4) — small Node script that writes SecureStore entries via simctl + adb shell. Pairs with the autonomous E2E budget request.
- **`/posts/feed` runtime user-token verification** — the live probe used client_credentials. We expect `verifiedOnly=true` filtering to be server-side and symmetric across token types, but a user-token probe would close the loop.
- **All Sprint 26 standing carryovers** — TECH_DEBT #30, #34, #36, #53, #56, #70, #71 PARTIAL, #80, #87 follow-on, #89, #90, weekly upstream-sync cron repair, Play SA JSON provisioning, branch-protection rollout, Greta real-device validation.

---

## TestFlight / Play posture

- **No new TF builds this sprint** (branch isolation per plan).
- **No new Play AAB this sprint** (same).
- Live R2 catalog state unchanged (no schema edits this sprint).
- DATA_VERSION unchanged.
- No external-state writes were attempted (zero R2 / TestFlight / Play / upstream PR mutations from this sprint's worktree — RFC-017 upstream doc-PR was opened in the prior session).

---

## Lines changed summary

```
Sprint 27 totals (4 commits on top of qariah-main @ 48014e5):
  efcbe08  kickoff plan      +159 lines
  b239cc1  upstream absorb   +1271 / -78 across 13 files (incl. 3 new RFC docs)
  d8e5841  feature           +647 / -28 across 7 files
  5752daf  boot-gate cleanups  +6 / -6 across 3 files
                              ───────────
  Total:                     +2083 / -112 across ~25 files
```

---

## Post-close amendment — 1248 republish (2026-05-28)

The 1245 cut shipped with a silent 403 on the feed reads. Live diagnosis on Pixel via QF prelive sign-in showed `/quran-reflect/v1/posts/feed` returned 403 to a user-OAuth bearer even with `post.read` scope present. Server-side rule: QF enforces that `post.read` only authorizes when the bearer is `client_credentials`-issued, NOT `authorization_code`-issued. The same scope on two bearer types ≠ equal authorization.

User feedback also flagged on hot ayat (An-Nisa:6 = 9 reflection cards) the inline render was a wall of text. Same user direction: default the toggle off (matches translation/transliteration UX).

Three fixes bundled in commits `560f844` + `0817143`:
1. **`services/auth/qfClientCredentials.ts` NEW** — cc-token helper with module-local cache (expiry-aware). All `/posts/feed` reads now go through cc-token. Sign-in gate dropped from the read path (anonymous browsing works); user OAuth still required for publish/like/comment.
2. **Render only the single top popular verified reflection inline** — when count > 1, append "View N more on QuranReflect" link that openURL's `https://quranreflect.com/?reference={c}:{v}`.
3. **Flip `showCommunityReflections` default `true` → `false`** — explicit opt-in matches translation/transliteration pattern. Persisted-store users with the key already set keep their last choice.

Verified live on Pixel before upload: An-Nisa:6 rendered ONE altadabbur card + "View 9 more on QuranReflect" link; tap opened Chrome to quranreflect.com with `?reference=4:6` query param.

**TestFlight 1248 builds:** iOS `8ccc128b-4e47-4e2e-b551-6b42a6a2c764` on `com.qariah.app.beta`; Android Play beta `com.qariah.app` (AAB + APK at `/tmp/qariah-3.1.7-1248-s27.{aab,apk}`).

**New TECH_DEBT #99** opened (originally #97; renumbered after qariah-main's `62977e0` claimed #97 for the ops-console direct-upload constraint): QR's client-side hydration doesn't auto-apply the `?reference=` filter at page load — user lands on QR home feed with prefilled search bar instead of verse-filtered view. User accepted "openURL is fine for now" 2026-05-28 as v1 surface; row tracks follow-up (ask QR team to fix, or build an in-app detail view).

---

## Post-close amendment — 1250 republish (2026-05-29)

Three new asks from user 2026-05-29, all landing in one feature commit `7dde1fd`:

1. **Public-Beta icon variant (iOS)** — testers installing both internal beta + public beta side-by-side couldn't tell the apps apart on the home screen. Both had the same icon + same display name. Fix: `scripts/ios-archive.sh` gains `--public-beta` flag (mutex with `--beta` and `--prod-override`). When set:
   - Keeps prod bundle id `com.qariah.app` (so the existing Public Link group works)
   - Swaps `AppIcon` to a purple `#5645a1` banded variant
   - Patches `CFBundleDisplayName` → "Qariah PB"
   - Uses prelive QF env
   - EXIT-trap restores prod identity after archive
   
   3 new icon PNGs generated via ImageMagick (light/dark/tinted) at `assets/branding/ios-{light,dark,tinted}-public-beta.png`. Tinted variant uses gray50 band because system tint can't reach the band. Recipe documented in `assets/branding/README.md` steps 9-14 + color table updated.

2. **Community Reflections action-sheet popup** — user reversed earlier decision on the Mushaf-tab full view. Long-press any ayah → action sheet → new "Community Reflections" row in EXPLORE group (between Theme and WBW), gated on `branding.communityReflectionsProvider && !isRange`. Opens fullscreen popup `components/sheets/verse-actions/CommunityReflectionsContent.tsx` (~350 LOC) mirroring the Translation/Tafseer pattern:
   - Verse badge + Arabic preview via `SkiaVersePreview`
   - Section label "N REFLECTIONS"
   - Scrollable card list (author + verified check + body + likes/comments meta)
   - Footer "View all on QuranReflect" link
   
   Same `branding.communityReflectionsProvider` seam as the inline subcomponent — no new external call shape. Verified E2E via UIAutomator XML dump: action sheet item "Community Reflections" appeared, tap opened popup with "10 REFLECTIONS" header + first author "whamza" rendering.

3. **Single-concurrent-download guard** — Translations & Tafseer screen lets users initiate one download at a time, but tapping multiple rows fast queued multiple concurrent downloads. `components/screens/TranslationsContent.tsx` `handleDownload` + `handleDownloadTafseer` now check both `downloadingId` and `tafseerDownloadingId`; if either is set, Alert "Download in progress. Please wait until the current download completes before starting another." Bayaan upstream has the same bug — user explicitly flagged as upstream PR candidate.

**TestFlight 1250 builds:**
- iOS internal beta `36139116-1e7e-47f6-8717-d364a289c91b` on `com.qariah.app.beta`
- iOS public-beta `161c7c26-1eed-4115-9c24-daf95abcd7a8` on `com.qariah.app` (PB icon + "Qariah PB" display name) — Public Link channel
- Android Play beta Edit ID `04176416824880220206` on `com.qariah.app` — AAB + APK at `/tmp/qariah-3.1.7-1250-s27.{aab,apk}`. APK shareable directly for sideload testing.

**Pending E2E walkthrough on 1250:** install all three → verify icon disambiguation on home screen → long-press ayah → row visible → popup renders → tap-to-open QR + footer link → Translations & Tafseer simultaneous-download → Alert fires. If pass → PR merges → prod cut.

---

## Post-close standing rules (Sprint 27, additions to original 4)

5. **Scope-source enforcement is a real QF auth pattern.** Even with the correct scope on a user-OAuth token, QF can reject the request because the issuing flow was `authorization_code` instead of `client_credentials`. Read-side surfaces of community content go through cc-token; user-scoped writes go through user-OAuth. The `services/auth/qfClientCredentials.ts` helper is the canonical pattern; reuse for any future read-only QF endpoint that doesn't need per-user authorization.
6. **Render top-N + "View more" beats unbounded inline lists for community content.** Wall-of-text fatigue kills the v1 UX. Inline = ONE top + link to canonical view; popup/dedicated screen = full list. Apply to any user-generated content surface where per-item count is unbounded.
7. **Public-Beta tester disambiguation needs visual differentiation at the home-screen level.** Same prod bundle id (so Public Link group keeps working) + purple-band icon + `CFBundleDisplayName` patch. The `--public-beta` archive flag is the clean separation; ad-hoc `--beta` overrides drift over time and lose the disambiguation.
8. **AskUserQuestion is the right tool for visually-judgmental choices** (icon design, color, menu position). Saves a round of "I assumed X, then re-did when you saw Y" — particularly valuable for one-shot pipeline outputs (icon variant generation) that can't be cheaply tweaked after the fact.
