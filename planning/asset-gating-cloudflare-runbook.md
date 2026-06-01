# Asset gating — Cloudflare / R2 runbook (your unblock steps)

Step-by-step for the Cloudflare-account actions that gate Qariah's audio + photos + catalog behind a Worker. Everything Claude builds (Worker code, app seam, catalog-rewrite script) is ready to hand off; this file is the part **only you** can do because it touches the Cloudflare dashboard + the live R2 bucket.

**Design decisions baked into these steps** (see `planning/asset-access-gating-tier1-plan.md` for the why):
- **R2-binding stream**, not presigned-URL redirects. The Worker reads objects via a native R2 binding and streams them. No S3 API token to create or rotate; the bucket credential never leaves Cloudflare; R2 egress is free so streaming costs nothing extra.
- **Cloudflare Rate Limiting Rules**, not Turnstile. A native app fetching an MP3 can't render/solve a CAPTCHA mid-request, so interactive Turnstile is the wrong tool here. Rate Limiting Rules block/throttle abusive IPs with no challenge flow.
- **Two-phase cutover.** Phase A provisions everything with *zero* user impact (bucket stays public the whole time). Phase B is the reversible go-live. Never start Phase B until the Phase-A soak looks clean.

---

## Prerequisites — confirm these once

You almost certainly have all of this already (the ops-console uses the same bucket). Confirm and paste the values back to me so I can finalize the Worker config:

1. **Cloudflare account** with the `qariah-storage.xyz` zone (DNS) managed in it. ← needed for the `media.qariah-storage.xyz` hostname.
2. **R2 bucket name** holding the assets. From the ops-console secrets it's **`qariah-audio`** (`R2_BUCKET`). Confirm.
3. **The current public hostname** is `new.qariah-storage.xyz` — confirm whether that's an **R2 custom domain** bound to the `qariah-audio` bucket (Dashboard → R2 → `qariah-audio` → Settings → Public access → Custom Domains). This is the binding we move in Phase B.
4. **Workers Paid plan** ($5/mo) enabled on the account — recommended so request/CPU limits are a non-issue (free tier also works for a soak but caps at 100k req/day).

You do **not** need to create an R2 API token. The binding approach doesn't use one.

---

## Phase A — provision (safe; users see no change, bucket stays public)

### A1. Create the Worker

I'll give you a complete `wrangler.toml` + `src/index.ts` in the `qariah-media-proxy` repo (Claude builds this as S28.1). You deploy it with:

```bash
cd ~/claude/qariah-media-proxy     # Claude will create this
npm install
npx wrangler deploy
```

Or, if you'd rather not use the CLI, paste the single-file Worker into Dashboard → Workers & Pages → Create → Worker. I'll provide a dashboard-pasteable version too.

### A2. Bind the R2 bucket to the Worker

Dashboard → Workers & Pages → `qariah-media-proxy` → Settings → Bindings → **Add → R2 bucket**:
- **Variable name:** `ASSETS` (the code expects `env.ASSETS`)
- **Bucket:** `qariah-audio`

(Or it's already in the `wrangler.toml` I provide — `wrangler deploy` wires it automatically.)

### A3. Add the `media.qariah-storage.xyz` route

Dashboard → Workers & Pages → `qariah-media-proxy` → Settings → **Domains & Routes → Add → Custom Domain** → `media.qariah-storage.xyz`.
Cloudflare auto-creates the DNS record + TLS cert (because `qariah-storage.xyz` is in your account). Takes ~1 min to go live.

### A4. Add a Rate Limiting Rule

Dashboard → `qariah-storage.xyz` zone → Security → **Rate limiting rules → Create rule**:
- **If** hostname equals `media.qariah-storage.xyz`
- **Characteristics:** client IP
- **Rate:** start at **120 requests / 1 minute** per IP (a cold app start fanning out a surah list + several MP3s can burst; we tune down after watching real traffic)
- **Action:** Block (or **Managed Challenge** — fine here because it only triggers on *overage*, and a genuine app never hits it)
- **Duration:** 60s

### A5. Smoke-test (still safe — nothing points at the Worker yet)

```bash
# Identical bytes from the Worker vs the existing public host:
curl -sI https://media.qariah-storage.xyz/reciters/maryam-amir/photo.jpg        # expect 200, image/jpeg
curl -sI https://new.qariah-storage.xyz/reciters/maryam-amir/photo.jpg   # expect 200, image/jpeg
# Range request (audio seeking) must return 206:
curl -sI -H 'Range: bytes=0-1023' https://media.qariah-storage.xyz/reciters/<slug>/<rewaya>/001.mp3   # expect 206 Partial Content
# Catalog passthrough:
curl -sI https://media.qariah-storage.xyz/catalog/catalog-v1.json               # expect 200, application/json
```

**Tell me the results.** If all green, the Worker is proven against the live bucket while the bucket is still public — zero risk taken. Then we let it soak a couple of days and watch the Worker's request logs.

---

## Phase B — go-live (reversible; do NOT start until Phase-A soak is clean)

### B1. Catalog rewrite (Claude runs, gated on your OK)

I run `scripts/rewrite-catalog-to-proxy.mjs` (S28.4): repoints every `rewayat[].server` + `image_url` to `media.qariah-storage.xyz`, bumps `DATA_VERSION` 8→9, writes the 4 R2 keys per the ops-console chokepoint contract, uploads. After this, **new + already-installed builds refetch the catalog and start using the Worker host.** Bucket is *still public*, so a Worker hiccup can't cause an outage yet. Soak again here.

**Reverse:** rewrite catalog back to `new.qariah-storage.xyz`, bump DATA_VERSION 9→10.

### B2. Route the legacy host through the Worker too

So installs with the old baked-in `new.qariah-storage.xyz` URL (or a cached old catalog) keep working after the bucket goes private:

Dashboard → `qariah-media-proxy` → Settings → Domains & Routes → **Add → Custom Domain → `new.qariah-storage.xyz`**.
This **moves** `new.qariah-storage.xyz` from the bucket to the Worker. (Cloudflare will tell you it's reassigning the hostname.) Now both hostnames → Worker → bucket.

**Reverse:** remove the hostname from the Worker, re-add it as the bucket's custom domain.

### B3. Make the bucket private — the one destructive step

Dashboard → R2 → `qariah-audio` → Settings → **Public access** → remove the public custom-domain binding / disable the `r2.dev` URL.
After this, a direct `curl` of any R2 object URL returns 403. The **only** path to the bytes is through the Worker (which reads via its private binding).

**Verify the gate is closed:**
```bash
curl -sI https://media.qariah-storage.xyz/reciters/maryam-amir/photo.jpg   # still 200 (via Worker)
# any direct-bucket URL you previously had → now 403/blocked
```

**Reverse (rollback window):** re-enable public access on the bucket. Keep this option for a week post-cutover before considering it permanent.

---

## What this does and doesn't buy you (set expectations)

- ✅ No durable public asset link survives — direct bucket URLs 403.
- ✅ Bulk `wget -r` scraping is rate-limited per IP; enumerating the full catalog gets expensive.
- ✅ DATA-LICENSE's "don't hot-link our R2" becomes technically enforced.
- ❌ It does **not** cryptographically prove a request came from the real app (that's Tier 3 / App Attest + Play Integrity — deferred, TECH_DEBT #106).
- ❌ It can't stop someone pulling already-cached MP3 bytes off their own device.

---

## Quick reference — what I need back from you to finish S28.1

1. Confirm bucket name (`qariah-audio`?) + that `new.qariah-storage.xyz` is its custom domain.
2. Confirm `qariah-storage.xyz` zone is in the same Cloudflare account.
3. Workers Paid plan on or off?
4. Preferred Worker hostname: `media.qariah-storage.xyz` (my default) or something else.

With those four, I finalize the `wrangler.toml` and you can `wrangler deploy`.
