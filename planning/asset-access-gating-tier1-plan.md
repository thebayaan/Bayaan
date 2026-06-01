# Asset access gating — Tier 1 architecture + sequence

**Status:** Planned (Sprint 28, 2026-05-31). Decision: **Tier 1** — Worker proxy + private R2 bucket + per-IP rate limiting, covering **audio + photos + live catalog**.

Supersedes the Phase-0 "do nothing" posture in [`qariah-audio-stream-protection-options.md`](./qariah-audio-stream-protection-options.md) (Option 3, broadened from audio-only to all asset classes). The OSS-publication readiness work + the explicit decision to stop shipping public asset links is the trigger that graduates us out of Phase 0.

Two refinements over the Sprint-26 options doc, made during Sprint-28 design:
1. **R2-binding stream, not presigned-URL 302.** Native binding = no S3 API token to provision/rotate, the bucket credential never leaves Cloudflare, and R2 has zero egress fees so streaming through the Worker is cost-neutral. (The options doc assumed presign-302 for "Worker never touches bytes"; with free R2 egress that optimization isn't worth the key-management cost.)
2. **Cloudflare Rate Limiting Rules, not Turnstile.** A native app fetching an MP3 can't render/solve an interactive CAPTCHA mid-request. Rate Limiting Rules throttle abusive IPs with no challenge flow.

---

## The honest ceiling

Tier 1 makes *bulk scraping* expensive and removes every durable public link. It does **not** prove a request came from the genuine app (Tier 3 / attestation) and can't stop someone pulling their own device's MP3 cache. Target adversary: the `wget -r` script-kiddie and the competitor seeding a library cheaply — not a determined individual grabbing one file.

## Architecture

```
            ┌──────────────────────── PUBLIC ────────────────────────┐
   App ──►  GET https://media.qariah-storage.xyz/reciters/{slug}/{rewaya}/{NNN}.mp3
            (also /reciters/{slug}/photo.jpg, /catalog/catalog-v1.json,
             /catalog/catalog-version.json, /timestamps/...)
                              │
                              ▼
                   ┌──────────────────────┐
                   │  qariah-media Worker  │  • prefix allowlist (reciters/|catalog/|timestamps/|stats/)
                   │  Cloudflare, anon OK  │  • Range-request passthrough → 206 (audio seeking)
                   │  R2 binding env.ASSETS│  • stream env.ASSETS.get(key).body
                   │  + Rate Limiting Rule │  • cache headers per class (immutable audio, no-cache catalog-version)
                   └──────────────────────┘
                              │ native binding (no public URL, no keys in transit)
                              ▼
            ┌──────────────────────── PRIVATE ───────────────────────┐
                   R2 bucket `qariah-audio`  (no public custom domain;
                   only the Worker binding can read it)
```

- **Range requests:** the Worker reads `Range`, calls `env.ASSETS.get(key, { range })`, returns 206 + `Content-Range`. Required for audio scrubbing — the one non-trivial bit of Worker code.
- **Prefix allowlist:** the Worker maps `host/<key>` → bucket key `<key>` but only for an allowlisted set of prefixes, so it can't be abused as a free open CDN for arbitrary keys.
- **Caching:** audio/photos `Cache-Control: public, max-age=31536000, immutable`; `catalog-version.json` `no-cache`; `catalog-v1.json` short TTL. Cloudflare edge-caches in front of the Worker → most fetches never even hit the binding.

### The indirection lever (why the installed base survives)

The app builds every URL from catalog fields, never hardcoded:
- audio: `services/dataService.ts:455` → `` `${rewayat.server}/${surahStr}.mp3` ``
- photo: `image_url`, used as-is.
- catalog: `branding.catalog.liveUrl` + `branding.catalogVersionEndpoint`.

So **repointing those fields to `media.qariah-storage.xyz` routes already-installed builds through the Worker with no app update** (they refetch the catalog on the next `DATA_VERSION` bump). Plus, at go-live we also move the *existing* host `new.qariah-storage.xyz` onto the Worker — so installs that never refetch the live catalog (offline, cached) are covered too. Both hostnames → Worker → private bucket. The app-side `branding.audioStreamProxy` seam (S28.2) is additive control (instant client-side rollback + the Tier-2 HMAC injection point), not the load-bearing mechanism.

---

## Component inventory

| # | Story | Where | Needs your Cloudflare account? |
|---|---|---|---|
| C1 | `qariah-media-proxy` Worker (binding stream + Range + prefix allowlist + cache headers) | NEW repo `~/claude/qariah-media-proxy` | Deploy: **yes**. Code: no. |
| C2 | App seam `branding.audioStreamProxy?` + audio/photo URL rewrite, default-off | `config/branding.{js,d.ts}` + `services/dataService.ts` | No (autonomous + boot-gate) |
| C3 | Ops-console writer emits `media.qariah-storage.xyz` host on writes (behind dormant flag) | `~/claude/qariah-ops-console` | Deploy: yes (manual — TECH_DEBT #97). Code: no. |
| C4 | One-shot live-catalog rewrite + `DATA_VERSION` 8→9 | script in qariah-v2; R2 write | **yes** (R2 write; hard-rule #14) |
| C5 | Cloudflare runbook + go-live checklist + rollback | `asset-gating-cloudflare-runbook.md` | n/a (doc) |

---

## THE SEQUENCE (prod-safe; never reorder — bucket-private is LAST)

**Phase A (provision; zero user impact, bucket stays public):**
1. **C1** — build + deploy the Worker at `media.qariah-storage.xyz`. Smoke-test parity + Range vs the still-public bucket. Nothing points at it yet.
2. **C2** — land the app seam default-off + boot-gate. Ship dormant.
3. **C3** — update ops-console writer so *new* uploads already emit `media.qariah-storage.xyz`.

**Phase B (go-live; reversible, gated on user, soak between each):**
4. **C4** — rewrite live catalog → `media.qariah-storage.xyz`, bump `DATA_VERSION`. All clients now route through the Worker, **bucket still public** (a Worker bug can't outage). Soak + watch logs.
5. Confirm adoption: Worker analytics show the bulk of egress now flows through `media.qariah-storage.xyz`.
6. **Move `new.qariah-storage.xyz` onto the Worker** (covers installs with the legacy host baked in).
7. **Flip the bucket private** — remove its public custom-domain binding. Direct R2 `curl` → 403. The destructive step; keep a one-action rollback (re-enable public access) for a week.

Every step before #7 is reversible; #7 itself reverses by re-enabling bucket public access.

---

## What you must do (Cloudflare; can't be automated from here)

Full detail in [`asset-gating-cloudflare-runbook.md`](./asset-gating-cloudflare-runbook.md). Summary: confirm bucket/zone/plan → deploy the Worker → bind R2 → add `media.qariah-storage.xyz` route → add a Rate Limiting Rule → smoke-test. Then (Phase B, after soak) approve the catalog rewrite → move the legacy host onto the Worker → flip the bucket private.

## OSS / licensing convergence

Once the bucket is private, [`DATA-LICENSE.md`](../DATA-LICENSE.md)'s "don't hot-link Qariah's R2" is **technically enforced**, not just legally requested — a forker who clones the OSS repo literally can't reach the bytes. The legal text becomes a backstop, which is exactly why the licensing doc can be slimmed (separate thread).

## What stays public by design

The bundled fallback `catalog.json` / `reciters-fallback.json` in the OSS repo (build dependency; trivial metadata; already decompilable). Gating those protects nothing. Public Qur'an text + Bayaan-inherited mushaf/timestamp data stay governed upstream.

## Deferred (TECH_DEBT rows reserved this sprint)

- **#104** — Tier 2: app-bundle secret + HMAC validation layered on the Worker (defense-in-depth; stops naive scrapers who don't extract the secret). Ship after Tier 1 soaks or when a bypass is observed.
- **#105** — `branding.audioStreamProxy` upstream XF-NNN RFC (multi-tenant seam; any fork wanting asset gating). Doc-only RFC first per Sprint 15 rule.
- **#106** — Tier 3: App Attest (iOS) + Play Integrity (Android) attestation. The real "only the app" guarantee. ~2 sprints; breaks sim/emulator dev flow (needs a bypass). Trigger: a reciter demands it, or bandwidth/theft justifies it.

## Open questions

1. Worker hostname `media.qariah-storage.xyz` (default) vs something else?
2. Rate-limit threshold — start 120 req/min/IP, tune against real cold-start fan-out.
3. Tier 2 (HMAC) now or after soak? (Recommend after.)
