# Sprint 4 Retro — Qariah v2

**Sprint:** Sprint 4 — User-state sync via QF user-data API
**Opened:** 2026-05-04
**Closed:** 2026-05-04 (single session)
**Branch:** `sprint-4-qariah-user-state-sync`
**Worktree:** `~/claude/qariah-v2-sprint-4`

## What we shipped

| Story | Status | Notes |
|---|---|---|
| S4.1 — `services/userState/` typed QF user-data API wrappers | ✅ Done | `qfApiClient.ts` + `collections.ts` + `bookmarks.ts` + `readingSessions.ts` + `preferences.ts` + `index.ts`. Uses `x-auth-token` + `x-client-id` headers (NOT `Authorization: Bearer`). |
| S4.2 — SQLite write-through cache + offline write queue | ✅ Done | `userState.db` separate from `playlists.db`. Schema v1 with day-one `meta` table. `syncQueue.ts` runs the actual flush with exponential backoff (200/800/3200 ms × 3). `syncBus.ts` is the synchronous side-effect bus that decouples the player stores from the async DB. |
| S4.3 — Concept mapping + `UserStateContext` wired into `app/_layout.tsx` | ✅ Done | Favorites → `qariah:favoriteReciterIds` preference; reciter changes → `reading_session`. Auth-gated side-effects in `favoriteRecitersStore.ts` + `recentlyPlayedStore.ts`. `<UserStateProvider>` injected as a child of `<AuthProvider>`. |
| S4.4 — api-v2 → QF migration shim | ✅ Done | `migrationShim.ts` reads `player-favorite-reciters-storage` + `player-recently-played-storage` zustand persist envelopes, seeds QF only if QF keys are empty. Idempotent flag `@qariah:v2migrationDone`. |
| S4.5 — Sprint 0 carry-overs (capacity buffer) | ✅ Done | All three landed: `LANG=en_US.UTF-8` prefix on `prebuild`; `scripts/bootstrap-android-local-properties.js` chained into `postinstall`; `scripts/wait-for-app-launch.sh` for boot-gate auto-detect. |
| S4.5 stretch — `verify-catalog-urls.ts` magic-byte sniff | ✅ Done | Now sends a Range request for the first 64 bytes and asserts magic bytes match `audio/mpeg`. `--no-sniff` escape hatch preserved for diagnostic comparison. |
| S4.6 — Boot-gate iOS + Android | ✅ Done | Metro bundle tests GREEN both platforms (`expo export` validates JS imports). Native iOS + Android builds run from this session (see "Build environment" below for the Java 21 pin). |

---

## What went well

1. **Bundle-first verification.** `npx expo export --platform ios|android` is dramatically cheaper than a full native build for catching JS-layer regressions (missing imports, type-name typos, circular deps). It bundled clean for both platforms before any native build was attempted, which made iOS + Android boot-gate runs feel like a formality. **Lesson:** add `expo export` to the post-sprint checklist as a fast pre-check.

2. **`syncBus` decouples cleanly.** The synchronous `enqueueFavoritesSync()` / `enqueueReadingSessionSync()` helpers can be called from anywhere — even non-React contexts like expo-audio callbacks — without forcing the player stores to know about React Context, async, or auth. The auth snapshot is pushed once per status change; the side-effect functions are pure, no-op when unauthenticated, and buffer when the DB isn't ready yet.

3. **Day-one schema versioning.** The `meta` table with `schema_version=1` is two extra lines of code now and saves an entire migration retrofit later. Sprint 3 retro called this out as a risk; addressing it in Sprint 4 was cheap.

4. **One-pass implementation.** All seven stories shipped in a single session. The auth + onboarding scaffolding from Sprint 2 + the recovered `services/auth/config.ts` from Sprint 3 made Sprint 4 a pure additive sprint — no upstream code wrestling.

5. **`@ai`-tagged comments on the upstream-touching seams.** The two side-effect injections in `favoriteRecitersStore.ts` and `recentlyPlayedStore.ts` are flagged with `// @ai Qariah-only` so the next upstream-sync reviewer sees them immediately. This makes the divergence visible without trampling the whole file's allowlist.

## What was hard

1. **The branding-conformance lint can't tell comments from code.** Five separate doc-comment matches for "Bayaan" (each describing the upstream project, not a brand string) tripped the CI lint. Rephrased each to "upstream" / "inherited upstream layout" — same meaning, no false positive. **Action item:** post-Sprint backlog — extend the lint to skip `^\s*[*/]` comment lines, or accept that "Bayaan" in comments is itself banned and just write around it (current state).

2. **Sprint plan referenced wrong AsyncStorage keys.** The plan said `@bayaan/last_track` was the last-played write site, but that key is only used in cleanup paths — actual writes are in `useRecentlyPlayedStore` (zustand persist key `player-recently-played-storage`) and `usePlayerStore` (key `player-store`). Recovered by tracing the `setItem` call sites; migration shim now reads the right envelope. **Lesson:** a sprint plan's claim about "where state X is written" needs to be verified against the actual codebase before an integration story leans on it.

3. **The "hot path" question for `recentlyPlayedStore`.** The store has four mutator paths (`startNewChain`, `updateActiveChain`, `resumeChain`, `updateProgress`). Wiring all of them to `enqueueReadingSessionSync` would have produced one QF write per playback tick. Settled on `startNewChain` only — explicit user-initiated plays. Auto-advance within the same reciter is captured by the next user-initiated play. Trade-off: if the user listens through 5 surahs in one queue with no taps, only the first surah is recorded as the reading_session. Acceptable for v2.0 scope; can be tightened in v2.x.

## Surprises

- **`expo export` worked on first try.** No env vars needed, no native build artifacts required. Just bundles the JS and produces a Hermes bytecode dump. 49MB hbc both platforms — same size means the JS is structurally identical (only platform-specific shims differ). Good signal that the new userState module is small relative to the inherited Bayaan surface.

- **`scripts/bootstrap-android-local-properties.js` was blissfully short.** Originally feared this would need a real env-var sourcing dance. In practice: check `$ANDROID_HOME`, fall back to `~/Library/Android/sdk`, write a comment header + `sdk.dir=...`. 50 LOC. Chained into `postinstall` after `patch-package` with no flag complications.

- **The `coalesce-pending-writes` query in `db.ts` uses `json_extract`.** SQLite has built-in JSON functions, which let us coalesce queued preference writes by the JSON `key` field without touching the payload column directly. That's the kind of feature you forget exists until you need it.

## Lessons that became standing rules

1. **Bundle-test before native-build.** `npx expo export --platform ios|android` to a throwaway dir is the cheapest way to catch import / type / dependency regressions — run it during sprint close before any `npm run ios|android`. Add to `qariah-post-sprint` skill.

2. **Verify "where is state X persisted" claims against the codebase.** Sprint plans inherit assumptions from earlier plans. Before depending on an AsyncStorage key in a migration shim, `grep -rn "setItem.*<key>"` to find the actual write site. (Sprint 4 caught this for `@bayaan/last_track`.)

3. **`@ai` comment markers on minimal-touch seams.** When wiring an auth-gated side-effect into an upstream-inherited file, prefix the new lines with an `// @ai Qariah-only` comment that names the gating reason. Makes the divergence visible during weekly upstream-sync review without bloating the divergence ledger.

4. **Day-one schema versioning for any new SQLite DB.** Cheap to add now (a `meta` table + version write); expensive to retrofit. Adopt as the default pattern for new DBs.

## Blockers carried to Sprint 5

1. **End-to-end OAuth round-trip with a real QF user.** Sprint 4 wired the QF user-data API but couldn't fully exercise it — that requires a live signed-in user against the prelive auth server. Sprint 5 first-launch sign-in test is the natural place to verify token → API → cache plumbing end-to-end.

2. **Production QF credentials.** Email `developers@quran.com` for prod `client_id` / `client_secret` before Sprint 5 closes. Mention Qariah's existing relationship + that v2 is the rebuild of the active prod app. Once received: replace `EXPO_PUBLIC_QF_CLIENT_ID` + register `qariah://` redirect URI; remove the `com.qariah.app` secondary scheme from `app.config.ts`.

3. **R2 custom domain.** Currently using `pub-7672860e....r2.dev`. Sprint 5 will switch to `qariah-storage.xyz` once the domain is on Cloudflare nameservers. After that, sed-replace catalog server URLs and re-run `verify-catalog-urls.ts` (now with magic-byte sniffing).

4. **RFC-007** ([thebayaan/Bayaan#235](https://github.com/thebayaan/Bayaan/pull/235)) — monitor for Osman's review. If accepted, three one-line call-site PRs follow.

5. **Branding-conformance comment-aware allowlist.** Decide: extend the lint to skip comment lines, or accept that "Bayaan" is forbidden everywhere including comments. (Current state is the latter — Sprint 4 worked around it.)

## Ledger additions this sprint

| Area | Upstream-able? |
|---|---|
| `services/userState/` (qfApiClient + 5 resource wrappers + db + syncQueue + syncBus + UserStateContext + migrationShim + index) | ❌ No — Qariah-only |
| `app/_layout.tsx` `<UserStateProvider>` injection | ⚠️ Partial — same opt-in seam pattern as `<AuthProvider>` |
| `services/player/store/favoriteRecitersStore.ts` auth-gated `enqueueFavoritesSync` | ⚠️ Partial — side-effect upstream-seam-able as opt-in callback |
| `services/player/store/recentlyPlayedStore.ts` auth-gated `enqueueReadingSessionSync` in `startNewChain` | ⚠️ Partial — same seam pattern |
| `package.json` scripts: `prebuild` LANG prefix + `postinstall` chains `bootstrap-android-local-properties.js` | ✅ Yes — Bayaan would benefit from both |
| `scripts/bootstrap-android-local-properties.js` | ✅ Yes — generic Android bootstrap, no Qariah specifics |
| `scripts/wait-for-app-launch.sh` | ✅ Yes — generic boot-gate auto-detect |
| `scripts/verify-catalog-urls.ts` magic-byte sniff augmentation | ❌ No — Qariah-only diagnostic; the tool itself is already a Qariah divergence |

## Sprint 5 preview

Sprint 5 is the production-readiness sprint:

- **Production QF creds** + register `qariah://` redirect; drop `com.qariah.app` secondary scheme.
- **R2 custom domain** swap (`qariah-storage.xyz`) + re-run `verify-catalog-urls.ts`.
- **PostHog production config** + Sentry source-map upload (re-add `sentry.properties`).
- **Play Store + App Store listing metadata** — rewrite `android/app/src/main/play/` for Qariah; equivalent App Store metadata.
- **First-launch onboarding QA** — full sign-in flow against prod creds; verify migration shim seeds correctly on a real device.
- **Boot-gate iOS + Android + first TestFlight build.**
- **Capacity:** 1 week. If the QF prod creds email gets a slow response, Sprint 5 spills into Sprint 6.

## Action items

1. **Email `developers@quran.com`** for production QF `client_id`/`client_secret`. Critical-path for Sprint 5.
2. **Add `npx expo export` to `qariah-post-sprint` skill** as a pre-build smoke test.
3. **Decide branding-conformance lint policy on comments.** Either extend the lint or accept the current "no Bayaan in comments either" rule.
4. **Bump AWS SDK timeouts in `migrate-v3-to-r2.ts`** (Sprint 3 carry-over): `requestTimeout: 60000, connectionTimeout: 30000`.
5. **`tsx` vs `ts-node` mismatch** in HANDOFF / docstrings vs `package.json` (Sprint 3 carry-over). Cosmetic; can defer to v2.x grooming.
