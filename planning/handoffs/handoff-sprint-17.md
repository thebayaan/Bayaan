# Sprint 17 — Handoff

**Closed:** 2026-05-16
**Sprint goal:** `@quranjs/api/public` SDK migration + s14r5 user-feedback land + RFC-010 upstream + fork-hygiene sweep + TestFlight prep.
**Repo:** `omar-zarka/qariah-v2`
**Worktree:** `~/claude/qariah-v2-sprint-17` (+ two sub-worktrees retired at sprint close: `-s17-9` and `-s17-2`)

---

## What shipped (one-line)

**11 stories landed; 5 TECH_DEBT rows closed; 1 upstream RFC PR opened.** All sprint-scope work merged on `sprint-17-qariah-sdk-and-rfc-010` (14 commits, +2163 / −548 across 67 files). JS-bundle boot-gate ✅ both platforms. Native sim launch + S17.12 TestFlight upload deferred to user-driven follow-up.

## Files of note

```
planning/
├── sprint-17-plan.md               — set-out scope + at-close status block
├── retro-sprint-17.md              — durable record (this sprint's retro)
└── handoffs/handoff-sprint-17.md   — this file

config/branding.{js,d.ts}            — new catalogVersionEndpoint field (lifts to upstream Branding when RFC-010 merges)
services/catalogVersionPoll.ts      — NEW (S17.6) — RFC-010 client; cold-start + AppState 'active' polling
services/auth/sdkClient.ts          — NEW (S17.2) — @quranjs/api/public singleton + TokenStorage adapter
services/userState/qfErrors.ts      — NEW (S17.2) — typed errors + 401-retry wrapper over the SDK
services/userState/qfApiClient.ts   — DELETED (S17.2) — superseded by SDK
hooks/useMushafFontMgr.ts            — NEW (S17.11) — useSyncExternalStore read of MushafPreloadService.fontMgr
components/country/CountryShape.tsx — NEW (S17.9) — SVG silhouette renderer
assets/country-shapes/               — NEW (S17.9) — 25 vendored mapsicon shapes + index
scripts/transcode-elizaveta-114.ts  — NEW (S17.8) — one-shot ffmpeg + R2 upload (job done; kept in tree as reference)
```

## Bootstrap for next session

```bash
# Open the sprint branch (or qariah-main if merged)
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# If still un-merged, the sprint branch is at:
git fetch
git checkout sprint-17-qariah-sdk-and-rfc-010

# Status of related upstream PRs
gh pr list --state open --author '@me' --repo thebayaan/Bayaan
# Expected: 7 open — #245, #251, #255, #260, #261, #262, #263
```

## Next-session decisions / actions waiting

### Already verified at close

- ✅ `tsc --noEmit` clean.
- ✅ `expo export --platform ios` + `--platform android` clean (JS-bundle level boot-gate).
- ✅ Branding-conformance lint clean (with allowlist + comment-filter).
- ✅ DIVERGENCE_LEDGER row 324 flipped → "Upstream PR opened" (RFC-010 PR #263 live).
- ✅ DIVERGENCE_LEDGER row 325 flipped → "Landed (Qariah-only; refactor pending RFC-010 acceptance)".
- ✅ TECH_DEBT rows #43, #46, #60, #64, #65 marked Resolved with disposition.
- ✅ Catalog R2 verified — Elizaveta surah 114 HEAD 200 + audio/mpeg.

### Pending (user-driven)

```bash
# 1) Merge sprint branch into qariah-main
cd ~/claude/qariah-v2
git fetch
git checkout qariah-main
git merge --ff-only origin/sprint-17-qariah-sdk-and-rfc-010
git push origin qariah-main

# 2) S17.12 — TestFlight + signed sideload APK
# Marketing version is already 3.1.3 (s14r5 set this; package.json).
# Build number = commit count via verify-version-sync.
cd ~/claude/qariah-v2
node scripts/verify-version-sync.js --fix
# Then: TestFlight upload
./scripts/ios-archive.sh --upload
# Android APK: Sprint 15 used `qariah-3.1.2-966-s15.apk` at /tmp/.
# Build the equivalent 3.1.3 APK via eas or local Gradle assembleRelease.

# 3) Native sim launch verification (real boot-gate)
#    Per CLAUDE.md hard-rule #5 — required before declaring sprint
#    truly complete. JS-bundle export is a strong proxy but native
#    boot is the last word.
npm run ios        # iPhone 16 Pro sim — verify launch past splash
npm run android    # qariah_pixel_7 emulator — verify launch past splash

# 4) Manual S17.2 acceptance gate
#    Per sub-agent's report — verify prelive sign-in + favorites
#    round-trip on the sim. Check Metro logs for
#    `[userState/syncQueue] flush done — attempted=1 succeeded=1
#    retryable=0 permanent=0 authPaused=false` — the pre-S17.2 path
#    silently 404'd; this proves the URL-prefix fix (S17.2 latent bug).
```

### Carry-overs to Sprint 18

1. **Tier 2 (held this sprint per user direction):**
   - Grouped Osman ping on 7 OPEN Bayaan PRs (#245, #251, #255, #260, #261, #262, **#263 NEW this sprint**).
   - Qariah-side impl of PR #262 provider seams when #262 merges.
2. **S17.2 follow-ups:**
   - File the upstream papercut (TECH_DEBT #67) — `@quranjs/api/public` doesn't re-export `UserSession` / `TokenStorage`.
   - When TECH_DEBT #53 (QF public-client carve-out) lands, finish the qfOAuth.ts shrink.
3. **ADR-0005 Option 3 ask** — pair with TECH_DEBT #53 as one QF coordination ask.
4. **Carry-overs still open from earlier sprints:**
   - TECH_DEBT #53 (QF public OAuth client) — gates both S17.2 auth-shrink and ADR-0005 Option 3.
   - TECH_DEBT #56 (speculative XF) — deferred.
   - TECH_DEBT #62 (apply-reciter-metadata.ts regex fragility) — deferred.
5. **Ops console deploy** (held per user) — still in handoff-sprint-16.md's pending list. Re-evaluate if user signals ops-team changes are needed.

## Standing rules added this sprint

See `planning/retro-sprint-17.md` for the full list. Highlights:
1. Sub-agent worktree isolation works — branch each sub-agent off the sprint head, let it commit independently, cherry-pick back. One `DIVERGENCE_LEDGER.md` merge-conflict is expected when two sub-agents both add a Sprint-N H3 section; resolve by combining.
2. JS-bundle `expo export` is the autonomous-loop boot-gate. Real sim launches still owed before TestFlight.
3. `@quranjs/api/public` cannot exchange OAuth tokens for confidential clients (hardcoded reject). RN apps with `client_secret_basic` must keep their own exchange/refresh until QF issues a public client.
4. Always probe one round-trip against prelive when porting a "looks-correct" custom HTTP client to a SDK — silent 404s can live for years (Sprint 4's `/collections` vs `/auth/v1/collections` did).
5. Plan files MUST be created inside the sprint worktree, not the parent. Otherwise the planning file isn't versioned alongside the sprint code.

## Sprint 17 ↔ retro cross-ref

Full retro at `planning/retro-sprint-17.md`. This handoff is the resumable snapshot; the retro is the durable record.
