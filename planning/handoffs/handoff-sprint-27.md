# Sprint 27 → Sprint 28 handoff

**Closed:** 2026-05-26
**Branch:** `sprint-27-qariah-community-reflections-inline` (unmerged, isolation per plan)
**Base:** `qariah-main @ 48014e5`
**Worktree:** `~/claude/qariah-v2-sprint-27/`

---

## TL;DR

Sprint 27 shipped the inline community-reflections feature on the Mushaf (S27.1–S27.5) + absorbed 119 upstream commits (S27.0). Boot-gate verified on iOS sim + Android emulator (both launched past splash). Full E2E walkthrough (sign in → toggle → navigate → reflection rendering) NOT performed autonomously — the OAuth web view needs human-driven sign-in OR a token-injection harness (see Standing rule #4 in retro). **Branch stays isolated; no PR merge until E2E confirms.**

Two Bayaan upstream PRs are in flight from prior sessions:
- **#291** RFC-017 doc (server-driven config envelope) — yesterday, awaiting Osman review.
- The post-Sprint-26 follow-ups (RFC-014 / RFC-015 code, etc.) all MERGED — absorbed into qariah-main via S27.0.

---

## What landed (4 commits on top of qariah-main)

| Commit | Subject |
|---|---|
| `efcbe08` | `chore(s27): kickoff` — plan + ACTIVE_SPRINTS register |
| `b239cc1` | `chore(s27): absorb upstream/develop — 119 commits` |
| `d8e5841` | `feat(s27): inline community reflections on Mushaf (Feature 1)` |
| `5752daf` | `chore(s27): boot-gate cleanups — drop dead 'account' route ref + pod-install drift` |

Net change: +2083 / -112 across ~25 files.

---

## Where to pick up next sprint

### Immediate priority — close out S27 E2E

1. **Decide on token-injection harness** (per retro standing rule #4):
   - **Option A:** User does a manual TestFlight walkthrough — sign in (prelive), toggle Community Reflections on, navigate to An-Nisa 4:10, confirm a reflection card renders inline, tap → opens QuranReflect.com.
   - **Option B:** Build a `scripts/seed-qf-token.mjs` harness that takes a pre-acquired `(access_token, refresh_token, expires_at)` tuple and writes it into the sim's keychain via `xcrun simctl spawn ...` so subsequent autonomous boot-gates can drive the full E2E without human OAuth.
2. After E2E passes, **merge PR → push to qariah-main → cut TF beta** (build numbers reconcile per Sprint 22 standing rule).

### Open Bayaan upstream PRs

Run `gh pr list --repo thebayaan/Bayaan --author '@me' --state open` to check current state. As of close, only one open:
- **[thebayaan/Bayaan#291](https://github.com/thebayaan/Bayaan/pull/291)** RFC-017 (server-driven config envelope doc, responds to RFC-016 maintainer ask). Lint+Test ✅ green, no review yet. If Osman reviews + asks for changes, address in a fresh worktree off the same branch.

### Open Qariah-side PR queue

None this sprint. The `sprint-27-...` branch hasn't been pushed to a PR yet (E2E gate). When ready: `gh pr create` against `qariah-main`.

---

## File-level state to remember

- `services/userState/communityReflections.ts` — file header now documents the **Sprint 21 r3 → Sprint 27 by-verse hunt history** as an inline note. If a future sprint wants to add a different community surface (e.g., comments inline), the header explains why `getMyPostsByVerse` is broken + why bracket-array on `postsControllerFeed` is the contract.
- `config/branding.d.ts` — `playerMushafScrollBehavior` + `timestampCdnBase` retired from `QariahBranding` (lifted to base `Branding` upstream). Future RFC adoptions should follow the same retirement pattern.
- `config/branding.js` — `communityReflectionsProvider` is the third function-valued field using the lazy `require()` pattern (after `initialPlayerVerseKey` + `listenTabTopComponent`). Sprint 24 standing rule #2 is now battle-tested across three providers.
- `components/mushaf/AyahCommunityReflections.tsx` — module-local cache + custom subscribe/notify. If the sign-out path needs to clear cached reflections, add a cache-clear hook in `services/auth/AuthContext`'s sign-out branch.
- `components/MushafSettingsContent.tsx` — toggle row is gated on `branding.communityReflectionsProvider` existing. Bayaan won't see it; Qariah does.
- `app/(tabs)/(d.settings)/_layout.tsx` — dropped upstream's `Stack.Screen name="account"` (route file never existed in Qariah).

---

## Boot-gate state at close

- `tsc --noEmit` ✅ clean (multiple invocations across the sprint).
- branding-conformance lint ✅ clean (one multi-line JSX comment fixed per Sprint 13 standing rule).
- iOS sim Debug build ✅ (after `SENTRY_DISABLE_AUTO_UPLOAD=true` fix per new standing rule #2).
- Android emulator Debug APK ✅ (built + installed; POST_NOTIFICATIONS prompt fires per Sprint 24).
- iOS sim launch past splash ✅ (session restored to Hajjah Maria Ulfah / An-Nisa, audio resumed at offset 605s).
- Android emulator launch past splash ✅ (onboarding screen 1/9 rendering).
- Metro bundle ✅ served to both platforms.

**NOT verified autonomously:** Mushaf toggle → render → tap-to-QR.com flow. Carryover.

---

## Carryovers from earlier sprints (still owed)

- **TECH_DEBT #30** — store screenshots refresh.
- **TECH_DEBT #34** — old item, low priority.
- **TECH_DEBT #36** — Zaynab-only timestamp coverage; expand later.
- **TECH_DEBT #53** — QF public OAuth client registration (still external/blocked).
- **TECH_DEBT #56** — speculative XF, defer until Bayaan signals need.
- **TECH_DEBT #70** — re-evaluate ops-console partial-audio path migration at the next sprint that touches `surah_metadata`. Run `scripts/audit-partial-audio-paths.mjs` first.
- **TECH_DEBT #71 PARTIAL** — light/tinted logo variants pending designer source PNG update.
- **TECH_DEBT #80** — R8/Proguard QA sprint.
- **TECH_DEBT #87** — credits.tsx JSX literals upstream chore PR (deferred).
- **TECH_DEBT #89** — orphan `branding.shareWatermark`.
- **TECH_DEBT #90** — generate-icons.js path bug (deferred).
- **TECH_DEBT #91** — `'no-dupe-keys': 'error'` ESLint rule (Sprint 26 lesson).
- **TECH_DEBT #92** — post-close-commit boot-gate sub-step (Sprint 26 lesson).
- **TECH_DEBT #94** — Google Play SA JSON provisioning workarounds.
- **TECH_DEBT #95** — qfErrors response-body capture (filed Sprint 26).
- **Weekly upstream-sync cron repair** — NEVER fired since Sprint 26's audit. GitHub Actions path recommended.
- **Branch protection rollout** — user upgrades GitHub Pro OR flips repo public, then `bash scripts/configure-branch-protection.sh`.
- **Phase 1 audio stream proxy** — fires when a trigger from `planning/qariah-audio-stream-protection-options.md` lands.
- **Greta real-device validation** of S24.1 + S24.2 against TF-989 + AAB-988 — pending external.

---

## How to start Sprint 28

Cold-start the next sprint per `HANDOFF.md` bootstrap:

```bash
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# DO NOT remove the sprint-27 worktree until Sprint 27's PR merges (E2E gate)
# git worktree remove ../qariah-v2-sprint-27   # ← skip until S27 PR merged

git worktree add ../qariah-v2-sprint-28 -b sprint-28-qariah-{descriptor} qariah-main
cd ../qariah-v2-sprint-28
cp ~/claude/qariah-v2/.env.local .
npm install
```

Then prompt the agent:
> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/handoffs/handoff-sprint-27.md`, then `planning/retro-sprint-27.md`. Run the `qariah-sprint-kickoff` skill once we agree on Sprint 28 scope.

---

## Reserved counters (final, updated post 1248 + 1250 republishes)

- DIVERGENCE_LEDGER: ~15 new rows under "2026-05-29 — Sprint 27" section (community reflections seam + inline component + popup + popup wiring + cc-token helper + Public-Beta icon variant + DL guard + manifest hygiene). All landed 2026-05-29.
- TECH_DEBT: 1 new row added — #97 (QR `?reference=` filter doesn't auto-apply at hydration; user accepted as v1 surface).
- DATA_VERSION: no bump.
- New standing rules added: 8 (Sprint 27 retro #1-4 from original close + #5-8 from post-close 1248/1250 amendments).

---

## Post-close amendments (2026-05-28 + 2026-05-29)

The original close shipped only the inline Mushaf-list feature (commit `d8e5841`) with no TestFlight build (branch isolation per plan). Two republishes followed:

### 1248 republish (2026-05-28) — `560f844` + `0817143`

Live diagnosis on Pixel showed the user-OAuth feed-read path was silently 403'd at `/quran-reflect/v1/posts/feed`. Root cause: QF enforces scope-source — `post.read` only authorizes when bearer is `client_credentials`-issued. Three fixes bundled:
- `services/auth/qfClientCredentials.ts` NEW (cc-token helper with module-local expiry cache)
- Render only top reflection inline + "View N more on QuranReflect" link
- Flip `showCommunityReflections` default `true` → `false`

TestFlight 1248: iOS `8ccc128b-4e47-4e2e-b551-6b42a6a2c764` on `com.qariah.app.beta`; Android Play beta committed.

### 1250 republish (2026-05-29) — `7dde1fd`

Three new user asks:
1. **Public-Beta icon variant** — `scripts/ios-archive.sh --public-beta` flag (mutex with `--beta`/`--prod-override`); 3 NEW icon PNGs at `assets/branding/ios-{light,dark,tinted}-public-beta.png`; keeps prod bundle id, swaps to purple `#5645a1` banded icon + "Qariah PB" display name.
2. **Community Reflections action-sheet popup** — long-press ayah → action sheet → new EXPLORE-card row → fullscreen `CommunityReflectionsContent.tsx` popup mirroring TafseerContent shell.
3. **Single-concurrent-download guard** — `TranslationsContent.tsx` Alert when a download is already in flight. Flagged by user as upstream-PR-worthy for Bayaan.

TestFlight 1250: iOS internal `36139116-1e7e-47f6-8717-d364a289c91b` (com.qariah.app.beta); iOS public-beta `161c7c26-1eed-4115-9c24-daf95abcd7a8` (com.qariah.app + PB icon); Android Play beta Edit `04176416824880220206` (com.qariah.app); APK at `/tmp/qariah-3.1.7-1250-s27.apk` for sideload distribution.

### Pending — E2E walkthrough of 1250

Install all three builds → verify icon disambiguation on home screen → long-press ayah → "Community Reflections" row present → tap opens popup → tap card opens QR post URL → footer "View all on QuranReflect" link works → Settings → Translations & Tafseer → tap two downloads in rapid succession → Alert "Download in progress" fires. If pass → PR against `qariah-main` opens for merge → prod cut from `qariah-main` HEAD post-merge (per release cadence).

### Open Bayaan upstream PR queue (this sprint contributes 1)

- Goodwill chore PR for single-concurrent-download guard in `screens/TranslationsContent.tsx` (or wherever Bayaan houses the equivalent file). Same bug, same fix.
