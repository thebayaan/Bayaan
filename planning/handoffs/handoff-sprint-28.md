# Handoff — Sprint 28 (Asset access gating, Tier 1)

**Closed 2026-05-31.** Read this first at the next kickoff.

## Headline

Asset-gating Tier 1, first half: the `qariah-media-proxy` Worker is **deployed + verified live** fronting the private R2 `qariah-audio` bucket; the app-side `branding.audioStreamProxy` seam (default-off) landed + boot-gated on both platforms. The destructive cutover (catalog rewrite + bucket-private) is a user-gated go-live, NOT done this sprint.

## What landed

- **S28.1** Worker at `~/claude/qariah-media-proxy` (commit `ab08669`+), deployed to `qariah-media-proxy.qariahapp.workers.dev`. Local git only — **not pushed to a GitHub remote yet** (repo-location decision pending; candidate `Qariah/media-proxy` or under the ops org).
- **S28.2** `branding.audioStreamProxy` seam + `dataService` rewrite. Commits on `sprint-28-qariah-asset-access-gating`: `85a83d5` (reconciliation) on top of the rebased kickoff + seam commits.
- Boot-gate **PASS** both platforms (debug) @ `85a83d5`.

## What did NOT land — go-live carryovers (TECH_DEBT #107)

1. **S28.4 — `scripts/rewrite-catalog-to-proxy.mjs`** (NOT written). Repoint catalog `rewayat[].server` + `image_url` → `media.qariah-storage.xyz`; bump `DATA_VERSION` 8→9; honor the ops-console 4-key R2 chokepoint. Run at go-live (hard-rule #14 HEAD-check).
2. **S28.3 — ops-console writer** emits proxy host on writes (NOT written; separate repo `~/claude/qariah-ops-console`, manual deploy per TECH_DEBT #97).
3. **DNS + rate-limit + bucket-private** — user dashboard actions per `planning/asset-gating-cloudflare-runbook.md`.

## Deferred to Sprint 29+ (the explicit pickup list)

- **Upstream absorption — HIGH PRIORITY, dedicated sprint.** `upstream/develop` is **119 commits ahead, 61 conflict files** (incl. `app.config.js` modify/delete, `RecitersView`, `branding.{js,d.ts}`, `reciterData`, `QuranView`, `TimestampFetchService`, Expo SDK 56 roadmap). Overdue. Was explicitly NOT bundled into Sprint 28 to keep the boot-gate isolated. **This should likely be the next sprint.**
- **Asset-gating GO-LIVE (Phase B)** — TECH_DEBT #107. When the user attaches `media.qariah-storage.xyz` + soaks: write S28.4 + S28.3, flip `EXPO_PUBLIC_ASSET_PROXY_ENABLED=true`, move legacy host onto the Worker, make bucket private. Sequence + rollback in `planning/asset-access-gating-tier1-plan.md`.
- **Push `qariah-media-proxy` to a GitHub remote** (repo-location decision).
- **TECH_DEBT #104** (Tier 2 HMAC), **#105** (`audioStreamProxy` upstream RFC), **#106** (Tier 3 attestation) — all trigger-gated.
- **Beta publish** — deferred (default-off change). Publish at go-live, OR fold into the next sprint's beta.
- Standing carryovers from Sprint 27: RFC for `branding.communityReflectionsProvider` (TECH_DEBT #98), #99 (QR deeplink), Tier-2 Osman re-ping, #91/#92/#71/#94, and the standing #30/#34/#36/#53/#56/#70/#80/#87/#89/#90.

## New standing rules

See retro. Headline: (1) R2 S3 keys ≠ Worker-deploy creds — verify the wrangler account owns the bucket; (2) fresh sprint worktree needs `pod install` + own Metro + `SENTRY_DISABLE_AUTO_UPLOAD=true` for the Debug boot-gate; (3) adopt a parallel spike's env-move *philosophy*, don't rebase around it; (4) catalog `server`/`image_url` is the installed-base migration lever.

## Boot-gate result

`85a83d5`, variant debug, both PASS. iOS `/tmp/qariah-bootgate-ios.png`, Android `/tmp/qariah-bootgate-android.png`. `tsc` ✓, URL-leak guard ✓, branding-conformance ✓.

## TestFlight / Play

**None this sprint** — beta deferred (default-off, no user-visible change; boot-gate covered the build pipelines). Prod remains iOS `3.1.8 (1121)` / Android `3.1.8 (1251)` from Sprint 27.

## Worker quick reference

- Live: `https://qariah-media-proxy.qariahapp.workers.dev` (account `tech@qariah.org` / `b862a6da…`, binding `ASSETS → qariah-audio`).
- Redeploy: `cd ~/claude/qariah-media-proxy && npx wrangler deploy`.
- To validate the proxy path on-device before go-live: set `.env.local` `EXPO_PUBLIC_ASSET_PROXY_ENABLED=true` + `EXPO_PUBLIC_ASSET_PROXY_HOST=qariah-media-proxy.qariahapp.workers.dev` + `EXPO_PUBLIC_ASSET_LEGACY_HOST=new.qariah-storage.xyz`, rebuild, confirm assets load through the Worker (Worker logs), then revert.

---

## Post-close addendum — media-proxy go-live BETA validation (2026-05-31 overnight)

**Headline:** Proxy switched to **default-on** and validated end-to-end through the real `media.qariah-storage.xyz` endpoint on a physical Pixel 3. Both betas now route 100% of asset traffic through the Worker. Beta-validation half of TECH_DEBT #107 done; prod cutover still deferred + user-gated. **Public beta HELD** pending user confirmation.

**What landed:**
- `media.qariah-storage.xyz` custom domain + rate-limit (200/10s, URI-Path wildcard `/reciters/*`).
- Default-on media-beta `.env.local` (all app endpoints → media) — overlay doc `planning/beta-media-config.md`.
- 4 Wasabi photos → R2 (`scripts/migrate-wasabi-photos-to-r2.mjs`); catalog **v12→v13**, `DATA_VERSION` **8→9**, bundled catalog updated, 0 wasabi URLs left.
- **Media-native catalog mirror** `catalog/media/*` (`scripts/publish-media-catalog.mjs`) — beta-only namespace, all asset URLs natively media, version `url` → media history. `.env.local` `EXPO_PUBLIC_CATALOG_URL`/`_VERSION_URL` repointed there. Daily refresh: `scripts/refresh-media-catalog.sh` + `scripts/install-media-catalog-cron.sh`.
- iOS internal beta **`3.1.8 (1133)`** `com.qariah.app.beta`, Delivery UUID `0bb6f477-f089-4a79-87c7-6fdb3d2bbe13`.
- Android media-native release validated on Pixel 3 (`8BNX1CU9Z`) via `wrangler tail` (catalog/version/photos/audio all through Worker).

**What did NOT land / deferred:**
- **Public beta — HELD** until user confirms the internal beta. To ship after confirmation: `VERIFY_FIX=1 ./scripts/ios-archive.sh --public-beta --upload -y` from the sprint worktree.
- **iOS media-native rebuild** — owed on the next iOS beta (one-line: the `.env.local` catalog URLs already point at `catalog/media/*`; just rebuild iOS). Kept iOS at 1133 overnight to not disrupt the in-flight TestFlight test.
- **Prod cutover (TECH_DEBT #107 second half):** `scripts/rewrite-catalog-to-proxy.mjs` (shared-catalog rewrite — NOT written), legacy-host→Worker move, bucket-private, ops-console writer (S28.3). All user-gated, hard-rule #14.
- **Daily-refresh cron** — user must run `./scripts/install-media-catalog-cron.sh` once (macOS Full-Disk-Access blocks autonomous crontab install). Manual re-run after any ops-console write is the reliable path.

**Branch posture:** committed + pushed to `origin/sprint-28-qariah-asset-access-gating`. **NOT merged to main** (per user instruction). `qariah-main` prod unchanged: iOS `3.1.8 (1121)` / Android `3.1.8 (1251)`.

**To resume the media-native iOS beta or public beta:** the sprint-28 worktree (`~/claude/qariah-v2-sprint-28`) is intact with the media-beta `.env.local` + the seeded `catalog/media/*` mirror live. `ExportOptions.{plist,beta.plist}` are present (copied from main — they're gitignored, a fresh-worktree gap to remember).

**Boot-gate (addendum):** `tsc` ✓, URL-leak ✓, branding ✓. Android **release** PASS on Pixel 3. iOS 1133 archived+uploaded.

### Android perf investigation (overnight 2026-05-31, separate `perf/android-runtime-investigation` branch)

Ran per user instruction ("debug why the Android build is so slow") in an isolated worktree with a RN+Android perf expert agent. **VERDICT: no runtime regression.** The release build is smooth on the Pixel 3 (0.0% scroll jank, 570 MB PSS); the "unusable" feel was the debug-over-Metro build + a freshly-installed not-yet-AOT-compiled release APK, plus upstream Bayaan init-growth — not a Qariah code change. **TECH_DEBT #100 → RESOLVED.** New **#110** (optional ~2s cold-start optimization — defer Mushaf/Adhkar preload off the splash; has a font-flash trade-off → user sign-off + dual-surface boot-gate). Full report on the `perf/android-runtime-investigation` branch: `planning/perf-investigation-pixel3-2026-05-31.md` (pushed to origin). Worktree `~/claude/qariah-v2-perf` left in place; user's beta APK on the Pixel 3 intact.
