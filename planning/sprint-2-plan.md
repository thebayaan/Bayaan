# Sprint 2 — QF OAuth + onboarding rewrite (R2 deferred)

**Opens:** 2026-05-03 (immediately after Sprint 1 close)
**Estimated duration:** ~1 week
**Worktree:** `~/claude/qariah-v2-sprint-2`
**Branch:** `sprint-2-qariah-r2-oauth-onboarding` → fast-forwards to `qariah-main` at close

## Goal

Stand up Qariah's identity layer (QF OAuth via PKCE) and rewrite the inherited Bayaan onboarding to pitch Qariah's mission (female reciters, the curated 4) and gate first-launch through QF sign-in. By close, a fresh-install user is greeted with Qariah's mission, signs in with their QF account, and lands on the home screen with the catalog already loaded.

## Pre-flight (done at kickoff)

- ✅ Upstream check: `upstream/develop` is at `qariah-main`; no commits ahead, no pending sync PRs
- ✅ Divergence ledger reviewed; no rows blocking new sprint scope
- ✅ Sprint 1 close pushed to `origin/qariah-main` (`f040107`); baseline boot-gate ✓ both platforms
- ✅ RFC-007 (`thebayaan/Bayaan#235`) open upstream; not blocking
- ⚠️ R2 creds NOT available from Omar at kickoff → S2.1 deferred per HANDOFF.md branching logic

## Stories

### S2.1 — Cloudflare R2 migration script + verify-catalog-urls passing — **DEFERRED**

**Status: Blocked, deferred to Sprint 2.5 / Sprint 3.**

Not actionable this sprint — needs Omar's input:
- R2 bucket name
- CDN domain (`audio.qariah.app` planned)
- CORS policy
- Wasabi access creds

Source: `s3.us-east-1.wasabisys.com/qariah-storage.xyz/prod/{uuid}-{NNN}.mp3`. Target: `audio.qariah.app/reciters/{slug}/{narration}/{NNN}.mp3` (catalog.json already uses this path shape; only DNS + storage are missing).

**Action this sprint:** keep `scripts/verify-catalog-urls.ts` as-is. The bundled fallback catalog in `assets/data/catalog.json` keeps the app functional for development without live audio.

### S2.2 — QF OAuth via PKCE in `services/auth/`

Stand up the auth layer end-to-end, using QF's prelive (dev) OAuth creds from the archived `quran-core` repo.

**Subtasks:**
1. Add deps: `expo-auth-session`, `expo-secure-store`.
2. `services/auth/config.ts` — read `EXPO_PUBLIC_QF_*` env vars; default to archived dev creds; declare oauth scopes.
3. `services/auth/tokenStore.ts` — typed wrapper around `expo-secure-store` for `access_token`, `refresh_token`, `expires_at`, `id_token`.
4. `services/auth/authService.ts` — login (PKCE via `expo-auth-session/providers/jwt`), logout, refresh, getValidAccessToken().
5. `services/auth/AuthContext.tsx` — React provider exposing `{user, status, signIn, signOut}`.
6. Wire AuthProvider into `app/_layout.tsx`.
7. App config: register `qariah:` redirect URI in `app.config.ts` (already wired via `branding.scheme`); document `EXPO_PUBLIC_QF_CLIENT_ID` / `EXPO_PUBLIC_QF_CLIENT_SECRET` / `EXPO_PUBLIC_QF_ENV` in `.env.example`.

**Multi-tenant upstream PR:** None. Auth is a Qariah-only divergence (Bayaan has no auth). New files live under `services/auth/` — a new directory in Bayaan, so no merge conflicts.

**ACs:**
- `services/auth/` exists with the file structure above; `tsc --noEmit` clean.
- Branding-conformance lint stays GREEN.
- Sign-in flow opens an in-app browser, completes PKCE, returns to the app, and persists tokens to SecureStore.
- Refresh flow swaps an expired access token using the stored refresh token without user interaction.
- AuthContext exposes a `status` of `unauthenticated | authenticating | authenticated` consumable by the onboarding flow (S2.3).
- Manual smoke test on at least one platform (iOS sim) — full sign-in + sign-out round trip.

### S2.3 — Onboarding rewrite

Two parts: conform the existing What's-New onboarding pages to Qariah's actual feature surface (drop pages for gated-off features, rewrite copy to female-reciter mission), and add a first-launch sign-in flow that funnels users through QF auth.

**Subtasks:**
1. **Page conformance (`data/onboardingPages.ts`):**
   - Remove `adhkar`, `uploads`, `ambient`, `wbw`, `themes`, `verse-interactions` pages — feature-flagged off in Qariah v2 launch (per `config/featureFlags.ts`). Keep them in upstream Bayaan; we just filter our own catalog.
   - Rewrite `welcome` page copy: Qariah mission ("the first Quran app celebrating contemporary female reciters"), drop adhkar/ambient claims.
   - Rewrite `mushaf`, `highlighting`, `memorize` page copy to match Qariah's launch surface (no over-promising features that aren't wired).
   - Add a new `reciters` page introducing the curated 4 (Zaynab Talha, Muna Abdifatar, Hajar Boussaq, Safa Ghoulem).
2. **First-launch sign-in flow (`app/onboarding/`):**
   - New stack: `app/onboarding/_layout.tsx`, `app/onboarding/welcome.tsx` (mission), `app/onboarding/sign-in.tsx` (QF), `app/onboarding/done.tsx` (success).
   - `app/_layout.tsx` redirects to `/onboarding/welcome` if `AsyncStorage.getItem('@qariah:onboarded')` is falsy.
   - Sign-in page uses `useAuth().signIn()` from S2.2; success → navigate to `/onboarding/done` → mark onboarded → navigate to `/(tabs)/(a.home)`.
   - Skip-sign-in escape hatch (linked, not buttoned — auth required for user-state sync but not for browse). Sets onboarded but leaves `status` unauthenticated; user can sign in later via Settings.

**Multi-tenant upstream PR:** None. Onboarding pages are Qariah-specific copy (Bayaan's stay as they are). The sign-in flow is auth-gated, which Bayaan doesn't have. Possible future PR: extract Bayaan's WhatsNew modal into a wrapper that accepts a custom pages array — low priority.

**ACs:**
- `data/onboardingPages.ts` filtered to launch surface + Qariah copy.
- Fresh install on iOS sim shows: welcome → sign-in → done → tabs.
- `@qariah:onboarded` written on first complete pass; never shown again on subsequent launches.
- Skip-sign-in path works (lands on tabs; settings shows "Sign in" affordance).
- WhatsNewOnboarding modal still works for version-bump flows (don't break the existing modal — just substitute pages).

### S2.4 — Boot-gate + post-sprint close

Boot-gate verification on iOS + Android with the new onboarding flow. Then post-sprint workflow.

**Subtasks:**
1. iOS: `npm run ios`; verify welcome screen → sign-in → done → home.
2. Android: `npm run android`; same verification (Java 21 pin reminder).
3. Run `qariah-post-sprint` skill steps (retro, ledger update, branding-conformance verify, memory update, CLAUDE.md update).
4. If RFC-007 lands during the sprint: open the three call-site goodwill PRs (`utils/shareUtils.ts`, `app/(tabs)/(d.settings)/index.tsx`, `services/emailService.ts`). If still in review: skip.

**ACs:**
- Build + launch past splash on both platforms.
- Onboarding flow renders correctly on both.
- Branding-conformance CI lint GREEN.
- `tsc --noEmit` clean.

## Divergences planned (will land in DIVERGENCE_LEDGER.md at close)

| Area | Upstream-able? | Notes |
|---|---|---|
| `services/auth/` (entire directory) | ❌ No | Qariah-only — Bayaan has no auth. Designed to live alongside Bayaan source without conflict. |
| `app/onboarding/` (entire directory) | ❌ No | Qariah-only first-launch sign-in flow. Bayaan's onboarding is the WhatsNew modal only. |
| `data/onboardingPages.ts` (filtered + Qariah copy) | ⚠️ Partial | The filtering pattern is upstream-able (multi-tenant onboarding pages), but Qariah's specific copy isn't. |
| `package.json` deps: `expo-auth-session`, `expo-secure-store` | ❌ No | Pulled for QF OAuth — only Qariah needs them. Will appear in weekly upstream-sync diffs as additions. |
| `app/_layout.tsx` AuthProvider + onboarding redirect | ⚠️ Partial | Provider injection upstream-able as opt-in seam; Qariah's specific onboarding redirect isn't. |

## Upstream PRs queued

- **None new.** S2.4 may open the RFC-007 call-site goodwill PRs if RFC-007 lands during the sprint. Otherwise no upstream activity.

## Boot-gate verification plan

- **Cadence:** end of S2.2 (typecheck only — auth scaffolding alone), end of S2.3 (full boot-gate, both platforms), and S2.4 (final verification + screenshots).
- **Auto-detect signal:** still manual; Sprint 0 retro action item (`scripts/wait-for-app-launch.sh`) carried forward — not in scope this sprint unless we have time.
- **Acceptance:** both platforms launch past splash; onboarding flow renders; sign-in opens QF auth in-browser; tabs load with Qariah catalog visible.
- **Capture:** screenshots at `/tmp/qariah-boot-gate-screenshots/sprint-2-{platform}.png`.

## Risks / pre-mortem

- **QF dev creds may be revoked or rate-limited.** Archived from `quran-core` (Sprint 10). Mitigation: try them; if dead, fall back to scaffolding without live sign-in (UI works in mock mode), and log a follow-up for fresh creds via `developers@quran.com`.
- **`expo-auth-session` PKCE on iOS sim opens Safari, not in-app browser, in some configs.** Mitigation: explicitly use `WebBrowser.openAuthSessionAsync` with `preferEphemeralSession: true`. Tested pattern from quran-core sprint 10.
- **Onboarding redirect race with deep-link handler.** If a user opens a `qariah://` link before onboarding is done, the redirect could clobber it. Mitigation: only redirect on the root `/` route, not on any `qariah://` deep link path.
- **Boot-gate Android adb broken-pipe (recurring).** Fallback: manual `adb -s emulator-5554 install -r -d --user 0 ...app-debug.apk` then `adb shell am start`.
- **R2 deferral cascades.** S2.1 deferred means audio playback still uses bundled paths. If Omar gets back during the sprint, swap S2.1 in for S2.4's RFC follow-on PRs.

## Definition of done

- All non-deferred stories' ACs pass on device for both iOS and Android
- DIVERGENCE_LEDGER updated with new rows for `services/auth/`, `app/onboarding/`, deps, and `app/_layout.tsx` changes
- Branding-conformance CI lint GREEN
- `tsc --noEmit` clean
- Boot-gate evidence captured and linked from Sprint 2 retro
- `qariah-post-sprint` skill steps executed
- Sprint 2 retro at `planning/retro-sprint-2.md`
- Memory + CLAUDE.md updated for Sprint 3 readiness
- S2.1 carryover documented in retro + sprint state memory
