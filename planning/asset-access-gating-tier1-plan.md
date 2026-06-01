# Asset access gating — Tier 1 implementation plan

**Status:** Planned (2026-05-31). Product decision made: **Tier 1** (Worker proxy + private R2 bucket + per-IP rate-limit/Turnstile), covering **audio + photos + live catalog**.

**Supersedes the Phase-0 "do nothing" posture** in [`qariah-audio-stream-protection-options.md`](./qariah-audio-stream-protection-options.md). The trigger that graduates us from Phase 0 is the OSS-publication readiness work + an explicit decision to stop shipping public asset links. This plan is Option 3 (+ Option 4 deferred as Tier 2) from that doc, broadened from audio-only to all three asset classes.

**Candidate sprint:** Sprint 28. Own worktree (hard-rule #10). External-state writes (R2 bucket config + live catalog rewrite) ⇒ hard-rule #14 HEAD-check at write time.

---

## Goal

No Qariah asset (audio, reciter photo, catalog) is reachable by a direct, durable public URL. The only path to the bytes is through a Cloudflare Worker that we control, which mints short-TTL presigned URLs from a **private** R2 bucket and rate-limits abusers.

**Honest ceiling (set expectations):** Tier 1 makes *bulk scraping* expensive (~$0 → hundreds of $ + effort) but does **not** cryptographically prove "the request came from the real app" (that's Tier 3 / attestation) and cannot stop someone extracting their own device's MP3 cache. We are deterring the `wget -r` script-kiddie and the competitor seeding a library cheaply — not a determined individual grabbing one file.

---

## Architecture

```
            ┌─────────────────────────── PUBLIC ───────────────────────────┐
  App  ──►  GET https://media.qariah.org/reciters/{slug}/{rewaya}/{surah}.mp3
            (also /reciters/{slug}/photo.jpg, /catalog/catalog-v1.json)
                              │
                              ▼
                   ┌─────────────────────┐
                   │  qariah-media Worker │   • validate path shape (must match a catalog key family)
                   │  (Cloudflare, NO     │   • per-IP rate limit (WAF) → Turnstile on overage
                   │   Access policy —    │   • mint 5-min S3 sig-v4 presigned URL
                   │   anonymous OK)      │   • 302 redirect (Worker never touches the bytes)
                   └─────────────────────┘
                              │ 302
                              ▼
            ┌────────────────────────── PRIVATE ──────────────────────────┐
                   R2 bucket `qariah-audio`  (bucket policy: private;
                   Worker's S3 keys are the ONLY credential that can read)
```

- **302-to-presigned**, not byte-streaming: Worker mints a URL and redirects; the 5–10 MB MP3 transfers R2→client directly. ~50–100 ms tax on *cold* fetch only; warm cache = 0 ms.
- **Catalog** is small + read every cold-start → Worker can serve it directly (cache in the Worker / KV), not via redirect.
- **Rate limit** at the Worker/WAF layer: ~30 req/min/IP, Turnstile challenge on overage. Real users never see it; an enumerating scraper does.

### The indirection lever (why the installed base survives)

The app constructs URLs from catalog fields, never hardcoded:
- audio: `services/dataService.ts:455` → `` `${rewayat.server}/${surahStr}.mp3` ``
- photo: `image_url` field, used as-is.
- catalog: `branding.catalog.liveUrl` + `branding.catalogVersionEndpoint`.

So **rewriting those fields in the live catalog to the `media.qariah.org` host routes every already-installed build through the proxy with no app update.** Old installs refetch the catalog on the next `DATA_VERSION` bump and transparently switch. This is the load-bearing migration mechanism — the app-side config seam below is additive control, not the thing that covers the field.

---

## Component inventory

| # | Component | Repo / location | Needs user's Cloudflare account? |
|---|---|---|---|
| C1 | `qariah-media` Worker (presign + 302 + path-validate + rate-limit) | NEW repo `~/claude/qariah-media-proxy` (or `qariah-audio-proxy`) | Deploy: **yes**. Code: no. |
| C2 | App-side `branding.audioStreamProxy?` seam + URL rewriting (audio + photo) behind default-off flag | `config/branding.{js,d.ts}` + `services/dataService.ts` | No (autonomous, boot-gateable) |
| C3 | Ops-console writer: emit proxy-host `server`/`image_url`/catalog URLs on every write | `~/claude/qariah-ops-console` | Deploy: yes. Code: no. |
| C4 | One-shot live-catalog rewrite (repoint `server` + `image_url` + version endpoint to `media.qariah.org`) + `DATA_VERSION` bump | script in qariah-v2; R2 write | **yes** (R2 write; hard-rule #14) |
| C5 | DNS `media.qariah.org` → Worker; Turnstile site; R2 bucket → **private** | Cloudflare dashboard | **yes** (the destructive flip) |

---

## THE SEQUENCE (prod-safe; never reorder)

The bucket-flip is **last**. Until C5's final step, everything still works exactly as today.

1. **C1 — Build + deploy the Worker, bucket still PUBLIC.** Worker presigns against the (still public) bucket and 302s. Verify `media.qariah.org/...` returns identical bytes to the direct R2 URL. No user impact — nothing points at the Worker yet.
2. **C2 — Land the app seam (default-off) + boot-gate.** Ship it dormant. Optional; the catalog rewrite (C4) covers the installed base regardless, but the seam gives a client-side rollback lever + the Tier-2 HMAC injection point later.
3. **C3 — Update ops-console writer** so *new* catalog writes already emit `media.qariah.org` hosts. From here, new uploads are proxy-pointed by default.
4. **C4 — Rewrite the live catalog** (`server` + `image_url` + `liveUrl`/`catalogVersionEndpoint`) to `media.qariah.org`, bump `DATA_VERSION`. Now **all clients — old and new — fetch through the Worker**, but the bucket is *still public* so a misconfigured Worker can't cause an outage. Soak here. Watch Worker logs + error rates for a few days.
5. **C5a — Confirm adoption:** Worker analytics show the overwhelming majority of egress now flows through `media.qariah.org`, direct-bucket egress has fallen to noise.
6. **C5b — Flip the bucket to PRIVATE.** The destructive step. After this, the *only* way to the bytes is the Worker. Direct `curl` of an R2 URL → 403. Keep a documented one-command rollback (re-enable public-read) for the soak window.

**Rollback at any step:** C4 is revertible (rewrite catalog back to `new.qariah-storage.xyz`, bump version). C5b is revertible (re-public the bucket) until we're confident. C2's flag is instant-off.

---

## What the user must do (Cloudflare account; can't be automated from here)

1. Provision an R2 S3 access key for the Worker (or reuse the ops-console one) — the presign credential.
2. Create the Worker (`wrangler deploy`) + bind the R2 bucket + set the route `media.qariah.org/*`.
3. DNS: `media.qariah.org` → the Worker.
4. Turnstile: create a site, drop the keys into the Worker config.
5. **The bucket-private flip (C5b)** — the one genuinely destructive action, done only after C4 soak confirms adoption.

Everything else (Worker code, app seam, ops-console writer change, the catalog-rewrite script) I can build autonomously; the user runs the deploys + the flip.

---

## OSS / licensing convergence

This makes [`DATA-LICENSE.md`](../DATA-LICENSE.md)'s "don't hot-link Qariah's R2" **technically enforced**, not just legally requested: once the bucket is private, a forker who clones the OSS repo literally cannot reach the bytes. The licensing doc becomes a backstop, not the front line — which means it can be slimmed (see the open licensing thread). The OSS repo still ships the bundled fallback catalog; its `liveUrl`/`server` fields will point at `media.qariah.org`, which 403s anyone without a Qariah-issued path — fine, forks bring their own.

## What stays public by design

- The **bundled fallback** `catalog.json` / `reciters-fallback.json` in the repo (build dependency; trivial metadata; already decompilable). Gating these is pointless.
- Public Qur'an text, Bayaan-inherited mushaf/timestamp data (governed upstream).

## Open questions

1. **Host name:** `media.qariah.org` vs `audio.qariah.org` (+ separate `catalog.qariah.org`)? One host for all three asset classes is simpler.
2. **Worker repo:** new standalone `qariah-media-proxy`, or a second non-Access Worker inside the ops-console CF project? Standalone is cleaner (ops-console is gated behind CF Access; the media proxy must be anonymous).
3. **Rate-limit thresholds:** start at 30 req/min/IP? Tune against real cold-start fan-out (a fresh install loading a surah list can burst).
4. **Tier 2 (bundle secret/HMAC)** — layer on after Tier 1 soaks, or skip until a real bypass is observed?
