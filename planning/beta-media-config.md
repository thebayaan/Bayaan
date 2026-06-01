# Beta config — "media path" (asset proxy validation)

**Purpose:** a beta build that routes **every app-facing R2 asset** through the Cloudflare media
proxy (`media.qariah-storage.xyz` → private-capable `qariah-audio` bucket), so we can validate the
full gated path on internal beta → public beta → before flipping prod. Sprint 28.

This is the env overlay applied on top of the normal (prod-credential) `.env.local`. The build reads
`.env.local`, so to produce a media-beta build, ensure these keys are set there. The non-asset
values (Apple / Play / QF / Sentry creds) come from the standard `.env.local`.

## The overlay (7 keys)

```dotenv
# Audio + photos: dataService seam rewrites legacy-host URLs → media at load time
EXPO_PUBLIC_ASSET_PROXY_ENABLED=true
EXPO_PUBLIC_ASSET_PROXY_HOST=media.qariah-storage.xyz
EXPO_PUBLIC_ASSET_LEGACY_HOST=new.qariah-storage.xyz

# Catalog / version-poll: the MEDIA-NATIVE mirror (catalog/media/*) whose asset
# URLs already point at media + whose version `url` → media history. This is the
# exact cutover data shape — no runtime seam rewrite, no legacy-host fetch left
# anywhere in the path. Seeded + kept fresh by scripts/publish-media-catalog.mjs.
EXPO_PUBLIC_CATALOG_URL=https://media.qariah-storage.xyz/catalog/media/catalog-v1.json
EXPO_PUBLIC_CATALOG_VERSION_URL=https://media.qariah-storage.xyz/catalog/media/catalog-version.json

# Timestamps / top-reciters: fetched directly from media
EXPO_PUBLIC_TIMESTAMP_CDN_BASE=https://media.qariah-storage.xyz/timestamps
EXPO_PUBLIC_TOP_RECITERS_URL=https://media.qariah-storage.xyz/stats/top-reciters.json
```

## Media-native catalog (`catalog/media/*`) — "copy the catalogue to the new URL"

Per the soak goal of making the betas *fully representative of the final endpoints*,
`scripts/publish-media-catalog.mjs` publishes a **media-native mirror** of the live
shared catalog into a beta-only namespace:

| Key | Cache | Contents |
|---|---|---|
| `catalog/media/catalog-v1.json` | no-cache | live catalog with **all** `image_url` + `rewayat.server` rewritten `new.→media.` |
| `catalog/media/history/v{N}.json` | immutable | versioned snapshot (N tracks the shared catalog's version) |
| `catalog/media/catalog-version.json` | no-cache | `{version: N, url: media/history/v{N}.json}` |

The beta reads this mirror, so **every** asset URL it touches is natively on `media`
— catalog blob, version doc, version-history refetch, photos, audio. The
`audioStreamProxy` seam stays ON as belt-and-suspenders (no-op against an already-media
catalog; still rewrites the bundled fallback's legacy URLs on cold-start before the
live fetch lands).

**No drift:** the mirror's version number *tracks* the shared catalog's version (read
from `catalog/catalog-version.json`), so it never leads the real catalog. Re-run the
publisher to resync after any ops-console catalog write:

```bash
set -a; source .env.local; set +a; node scripts/publish-media-catalog.mjs
```

A daily refresh keeps it current during the soak (see `## Daily refresh` below).

**At cutover** this same rewrite becomes the *shared* catalog
(`scripts/rewrite-catalog-to-proxy.mjs`, runbook B1) + the seam turns off; the beta has
already proven that exact data shape end-to-end.

## Deliberately NOT pointed at media

| Key | Why it stays |
|---|---|
| `CDN_DOMAIN=new.qariah-storage.xyz` | The host the **shared** catalog (`catalog/catalog-v1.json`) and the ops-console write with. Prod (default-off) reads the shared catalog → stays OFF the unproven proxy during the soak. The beta reads the **media-native mirror** (`catalog/media/*`) instead, so beta and prod never share a media-pointing blob. |
| `EXPO_PUBLIC_R2_MIGRATION_PUBLIC_HOST` / `R2_MIGRATION_PUBLIC_HOST` (`pub-…r2.dev`) | v1 user-state migration JSONs live in a **different bucket** (`CF_MIGRATION_BUCKET`), not fronted by this proxy. Out of scope. |
| Shared `catalog/catalog-v1.json` + `catalog/catalog-version.json` | Untouched by the media mirror — they stay legacy-host so prod's catalog + version-refetch never route through the proxy. The mirror is purely additive under `catalog/media/`. |

## Isolation principle

Beta routes to media **via its own build env** (`EXPO_PUBLIC_*`) reading the **media-native mirror**
(`catalog/media/*`). Prod routes via the **shared catalog** (`catalog/catalog-v1.json`, legacy host).
The two never share a media-pointing blob, so a media-beta build never drags prod onto the proxy —
that's the whole point of beta-first. The proxy only becomes prod-load-bearing at go-live (S28.4
catalog rewrite + legacy-host→Worker move + bucket-private; TECH_DEBT #107).

## Daily refresh (no drift)

The media-native mirror is derived from the shared catalog, so it only goes stale if the shared
catalog changes (an ops-console reciter add/edit). To keep the soak representative:

- **Manual (reliable):** `set -a; source .env.local; set +a; node scripts/publish-media-catalog.mjs`
  — idempotent; re-emits byte-identical blobs when nothing changed; bumps the mirror to the shared
  catalog's current version when it has.
- **Scheduled:** `./scripts/install-media-catalog-cron.sh` installs a 9am-daily crontab entry that
  runs `scripts/refresh-media-catalog.sh`. ⚠️ macOS blocks programmatic `crontab` writes unless your
  Terminal has **Full Disk Access** (System Settings → Privacy & Security) — Claude couldn't install
  it autonomously for this reason; run the installer yourself once (it's a no-op if already present).
  The mirror tracks — never leads — the shared catalog's version, so a missed day just means the beta
  keeps serving the last mirror; it can never serve a version the shared catalog hasn't published.

Run it after **every** ops-console catalog write during the soak (or rely on the daily job).

## Build commands

- **Android release (device sideload):** `./scripts/android-archive.sh` → `android/app/build/outputs/apk/release/app-release.apk`
- **iOS internal beta (TestFlight):** `VERIFY_FIX=1 ./scripts/ios-archive.sh --beta --upload -y` → `com.qariah.app.beta`
- **iOS public beta (held until internal confirms):** `VERIFY_FIX=1 ./scripts/ios-archive.sh --public-beta --upload -y`

## Rollback

Set `EXPO_PUBLIC_ASSET_PROXY_ENABLED=false`, restore `EXPO_PUBLIC_CATALOG_URL` /
`EXPO_PUBLIC_CATALOG_VERSION_URL` / `EXPO_PUBLIC_TIMESTAMP_CDN_BASE` /
`EXPO_PUBLIC_TOP_RECITERS_URL` to `new.qariah-storage.xyz` (and the catalog ones back to
`catalog/catalog-v1.json` / `catalog-version.json`, dropping the `media/` segment), then rebuild.
No server-side change required (proxy + bucket + the `catalog/media/*` mirror all stay as-is —
the mirror is inert once no build points at it).
