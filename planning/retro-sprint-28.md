# Retro — Sprint 28 (Asset access gating, Tier 1)

**Closed:** 2026-05-31. Single-session, foreground (user-steered). Branch `sprint-28-qariah-asset-access-gating`.

## Headline

First half of the asset-gating program shipped: a Cloudflare Worker (`qariah-media-proxy`) fronting the private R2 `qariah-audio` bucket is **deployed + verified live**, and the app-side `branding.audioStreamProxy` seam (default-off, env-driven) is landed + boot-gated on both platforms. The destructive cutover (catalog rewrite, bucket-private flip) is deliberately deferred to a user-gated go-live phase.

## What landed

- **S28.1 — `qariah-media-proxy` Worker** (new repo `~/claude/qariah-media-proxy`). R2-binding stream (no S3 keys, no presigned URLs), `Range`→206 for audio seeking, prefix allowlist (`reciters/|catalog/|timestamps/|stats/`), per-class cache headers + explicit `content-length`. **Deployed** to `qariah-media-proxy.qariahapp.workers.dev`; verified: photo 200, GET-Range 206 (`content-range: bytes 0-1023/201583`), catalog 200, disallowed-prefix 403, HEAD content-length correct.
- **S28.2 — `branding.audioStreamProxy` seam.** `config/branding.{js,d.ts}` env-driven `{enabled, host?, legacyHost?}` (default-off). `services/dataService.ts` `rewriteAssetHost` + `applyAssetProxy` at the single `populateReciters` load chokepoint (covers photos via `image_url` + audio via `rewayat.server`) + the audio URL builder. AsyncStorage stays canonical → the flag is a clean in-memory toggle.
- **S28.5 — Cloudflare runbook** at `planning/asset-gating-cloudflare-runbook.md` (Phase-A provision + Phase-B reversible cutover).
- **Boot-gate PASS** both platforms (debug): iOS sim (iPhone 17 Pro) + physical Android device `8BNX1CU9Z`, Listen tab fully past splash, catalog + photos + silhouettes render, no crashes. Default-off → no regression confirmed.

## What didn't land (deferred to go-live — TECH_DEBT #107)

- **S28.3 — ops-console writer** (emit proxy host on catalog writes). Not written; go-live + manual deploy (TECH_DEBT #97).
- **S28.4 — `scripts/rewrite-catalog-to-proxy.mjs`** (repoint catalog `server`/`image_url` → media host, `DATA_VERSION` 8→9). Not written; runs at go-live, hard-rule #14 HEAD-check.
- DNS custom-domain attach + rate-limit rule + bucket-private flip — user dashboard actions.

## Key events / decisions

1. **Mid-sprint qariah-main URL spike (a4dfea7) forced a reconciliation.** The user env-moved all storage URLs to `EXPO_PUBLIC_*` + added `scripts/check-url-leaks.sh` (now run by `/qariah-post-sprint` Step 12b). Rebased onto it; re-did S28.2 from hardcoded hosts → env-driven, and **moved the runbook out of `docs/operations/` to `planning/`** (it carries account IDs → would trip the leak guard / leak into the OSS publish). Lesson: when a parallel spike lands a *philosophy* change (no URLs in source), a textual rebase isn't enough — the new work has to adopt the philosophy.
2. **The wrangler-account discovery.** The machine's wrangler OAuth initially failed `auth error 10000` against the bucket's account (`b862a6da` = `CF_ACCT_ID`) — it was a different/expired login. The ops-console works anyway because it reaches R2 via **S3 keys** (cross-account data-plane), which can't deploy a Worker. Fixed by the user re-running `wrangler login` (→ `tech@qariah.org`). Lesson: R2 S3 keys ≠ Worker-deploy creds; verify the wrangler account owns the target bucket before assuming a binding will deploy.
3. **Binding-stream over presigned-302.** Chosen because R2 egress is free (streaming through the Worker is cost-neutral) + the binding keeps the credential fully server-side + no S3 token to provision. The native binding deploys + resolves at runtime even though the deploy token has no R2 *control-plane* scope (the binding is an account capability, not a token call).
4. **Rate Limiting Rules, not Turnstile** — a native MP3 fetch can't solve an interactive CAPTCHA. Corrected from the Sprint-26 options doc.
5. **Upstream absorption (119 commits / 61 conflict files) NOT bundled.** Recommended as the next dedicated sync sprint — bundling it would have wrecked this boot-gate's isolation.

## New standing rules (Sprint 28)

1. **R2 S3 keys are data-plane only — they cannot deploy a Worker.** Before assuming a native R2 binding will deploy, confirm the authenticated `wrangler` account *owns* the bucket (`wrangler whoami` + bucket's `CF_ACCT_ID`). A cross-account setup forces either the S3-fetch fallback or a re-login to the bucket's account.
2. **A fresh sprint worktree needs `pod install` (iOS) + its own Metro + Sentry-upload disabled for Debug boot-gate.** The iOS Debug build fails on the Sentry source-map upload step when `sentry.properties`/org aren't in the worktree env — `SENTRY_DISABLE_AUTO_UPLOAD=true` clears it (Debug doesn't need source maps). And the running Metro may serve a *different* worktree — restart it from the sprint worktree or the device loads the wrong bundle.
3. **When a parallel spike env-moves values out of source + adds a leak guard, adopt the pattern, don't just rebase around it.** Hardcoded values that merge cleanly textually still fail the guard. Move them to `EXPO_PUBLIC_*` + placeholders, and relocate any workspace doc carrying real origins/account-IDs into a leak-excluded + publish-stripped path (`planning/`).
4. **The catalog `server`/`image_url` fields are the installed-base migration lever** — repointing them routes already-installed builds through a new host with no app update. The app-side seam is additive control + rollback, not the load-bearing mechanism.

## Boot-gate

`tsc --noEmit` ✓ · URL-leak guard ✓ · branding-conformance ✓ (no new brand strings). iOS sim PASS (`/tmp/qariah-bootgate-ios.png`), Android device PASS (`/tmp/qariah-bootgate-android.png`). Overall PASS @ `85a83d5`.

## Publish

Beta publish **deferred** — the change is default-off (no user-visible behavior until go-live), and the boot-gate already validated both build pipelines. The meaningful publish is at proxy go-live (flip `enabled` + ship). Recorded in handoff.

---

## Post-close addendum — media-proxy go-live BETA validation (2026-05-31 overnight, autonomous)

User briefed scope + went to bed: switch the proxy to **default-on**, ship representative betas through the *real* media endpoints, validate on the attached Pixel 3, hold public beta until they confirm. Then a tee'd-up follow-up: make both betas *fully representative of the final endpoints* ("why can't we just copy the catalogue to the new URL"). This advances the **beta-validation half** of TECH_DEBT #107 (the prod cutover half — shared-catalog rewrite, legacy-host move, bucket-private — stays deferred + user-gated).

### What landed (addendum)
- **`media.qariah-storage.xyz` custom domain** attached to the Worker (auto DNS+TLS) + **rate-limit rule** (free-plan URI-Path wildcard `/reciters/*`, 200 req/10s Block per-IP — zone is asset-only so path-scoped is fine). Verified: photo 200, catalog 200, GET-Range 206, disallowed-prefix 403.
- **Default-on media-beta config.** `.env.local` flips `EXPO_PUBLIC_ASSET_PROXY_ENABLED=true` + points **all** app-facing R2 endpoints (catalog, version-poll, timestamps, top-reciters) at `media.qariah-storage.xyz`. Documented as a reusable overlay in `planning/beta-media-config.md`. **Prod stays isolated** — it reads the shared legacy-host catalog; only the beta *build env* redirects.
- **4 Wasabi→R2 photo migration.** `scripts/migrate-wasabi-photos-to-r2.mjs` consolidated the last 4 reciter photos (`maryam-elgo-academy`, `ameera-al-mutawakil`, `hayrunnisa-yengilmes`, `elizaveta-skulskaia`) off `*.wasabisys.com` into the R2 `qariah-audio` bucket so the proxy can gate them too (closes the Wasabi gating gap). Catalog **v12→v13**, `DATA_VERSION` **8→9**, bundled `assets/data/catalog.json` updated, 4-key chokepoint write + audit entry. Idempotent. 0 wasabi URLs remain.
- **Media-native catalog mirror** (answer to "copy the catalogue to the new URL"). `scripts/publish-media-catalog.mjs` derives a media-native catalog from the live shared catalog — **all** `image_url` + `rewayat.server` rewritten `new.→media.`, version `url` → media history — and publishes it to a **beta-only namespace** `catalog/media/{catalog-v1.json, history/v{N}.json, catalog-version.json}`. The beta reads this mirror, so every asset path it touches is natively on `media` with **zero legacy host in the path** = exact cutover data shape. Version tracks (never leads) the shared catalog → can't serve a phantom version. `scripts/refresh-media-catalog.sh` + `scripts/install-media-catalog-cron.sh` for the daily no-drift refresh.
- **iOS internal beta** `3.1.8 (1133)` on `com.qariah.app.beta` → TestFlight, Delivery UUID `0bb6f477-f089-4a79-87c7-6fdb3d2bbe13`. (At the shared-catalog-via-media+seam config; the one-line flip to media-native is documented + proven on Android — kept iOS at the already-uploaded build overnight so the user's TestFlight test isn't disrupted.)
- **Android media-native release** built + validated on the Pixel 3 (`8BNX1CU9Z`). `wrangler tail` confirms cold-start fan-out — `catalog/media/catalog-v1.json`, `catalog/media/catalog-version.json`, `reciters/*/photo.jpg`, `reciters/*/hafs/<NNN>.mp3` — **all through the media Worker**. App rendered full catalog (Browse-by tiles, Rewaya rows, Country silhouettes), mini-player playing.

### What did NOT land (still deferred — TECH_DEBT #107 prod-cutover half)
- Shared-catalog rewrite to media (`scripts/rewrite-catalog-to-proxy.mjs` — still not written; prod cutover), legacy-host→Worker move, bucket-private flip, ops-console writer (S28.3). All user-gated.
- **Public beta** — HELD per user instruction until they confirm the internal beta works.
- iOS media-native rebuild — deferred (iOS beta serves the same 100%-through-proxy traffic via media+seam; flipping to the media-native catalog is a one-line env change, proven on Android, owed on the next iOS beta).

### Addendum learnings (new standing rules)
5. **A media-native catalog *mirror* in a beta-only namespace (`catalog/media/*`) makes a beta fully cutover-representative without touching the shared catalog prod reads.** Derived-not-authoritative; version tracks the source; daily refresh prevents drift. This is the clean way to "copy the catalogue to the new URL" while keeping prod off an unproven proxy.
6. **Storage-origin URLs leak through *comments*, not just code.** The `check-url-leaks.sh` guard caught a real R2 host embedded in a `DATA_VERSION` explanatory comment that would have shipped to the OSS mirror. Always run it at close — and write comments with generic host descriptions, not literal origins.
7. **macOS blocks programmatic `crontab` writes without a GUI Full-Disk-Access grant** — an autonomous agent can't install a user cron. Ship a one-command installer (`install-media-catalog-cron.sh`) + document the FDA caveat instead.
8. **A warm-cache JS-only Android *release* rebuild is ~47s, not slow.** The "Android build is so slow" signal is about *cold* builds or the debug/`npm run android` path, not incremental release rebuilds — captured as the baseline for the perf investigation worktree.

### Boot-gate (addendum)
`tsc --noEmit` ✓ (exit 0) · URL-leak guard ✓ (after fixing the comment leak) · branding-conformance ✓ (no new brand strings). Android **release** boot-gate PASS on physical Pixel 3 (media-native config, validated via Worker tail + on-screen render). iOS internal beta archived + uploaded (1133). Per hard-rule #15, the Android validation is a **release** build → valid responsiveness + functional signal.
