# Qariah audio stream protection — options analysis

**Status:** Draft for product decision (Sprint 26 — 2026-05-24).
**Supersedes the QF-OAuth-gated approach** from `planning/qariah-v2-backend-plan.md:31` based on the Sprint 26 product decision that requiring sign-in defeats the anonymous-browse-and-listen guarantee.

## Constraint set

1. **Anonymous listening must work.** Sprint 5's product call: users can listen without signing in. QF OAuth is optional, not required.
2. **Offline cache must continue to work.** App caches MP3 bytes locally; subsequent plays don't re-fetch. Any auth scheme must accommodate cached bytes that outlive the auth token.
3. **CDN performance must stay flat.** No round-trip auth check per audio request — kills offline UX and burns latency on every cold-fetch.
4. **Cost-sensitive.** Cloudflare Workers free tier is fine for a Worker-fronted approach (~$5/mo at scale). No expensive token vendor lock-in.
5. **Adversary realism.** Goal is to deter casual scrapers and content theft, not nation-state actors. We're trying to make it more expensive than re-recording, not impossible. Realistic adversary model: a script kiddie with `curl` + `wget -r`, OR a competitor app that wants to seed their library cheaply.

## Why QF-OAuth-gated signed URLs DON'T work for us

| Constraint | Failure mode |
|---|---|
| Anonymous listening | Forces all listeners through OAuth — breaks Sprint 5 product call. |
| Offline cache | A signed URL has a TTL (~15 min). After the user goes offline, downloaded MP3 still plays (it's local bytes), but if the URL has TTL embedded for re-fetch, the cache invalidates incorrectly. Solvable but adds complexity. |
| CDN performance | Every cold-fetch needs an auth round-trip to mint the signed URL. Adds 200-800ms to first-play. |
| Adversary realism | Massive over-engineering for "deter casual scrapers." The auth tax is paid by 100% of listeners to stop <1% of bad actors. |

Verdict: **rejected.**

---

## Alternatives ranked by effort × deterrence

### Option 1 — Status quo (do nothing)

**Cost:** $0. **Deterrence:** Low (but real).

What you have today: public R2 URLs, anyone with the URL can `curl`. The URL pattern (`reciters/{slug}/{rewaya}/{NNN}.mp3`) is enumerable if someone has the catalog. Catalog is also public.

**Adversary cost to scrape:** ~5 min of `bash` to enumerate 67 reciters × 20 rewayat × 114 surahs ≈ 150K HEAD checks, then ~20 GB download.

**When this is fine:** if you haven't documented scraping evidence and reciter requests for "is this protected?" haven't surfaced.

**Trigger to graduate from Option 1:** Cloudflare R2 bandwidth bill spikes, OR a reciter asks, OR a competitor app surfaces with your catalog.

### Option 2 — Referrer + User-Agent header gate at edge

**Cost:** ~30 min Cloudflare Worker config. **Deterrence:** Very low (5 min to bypass), high false-positive risk.

A Cloudflare edge rule that returns 403 unless the request carries:
- `User-Agent: Qariah/<version> (iOS|Android)` (set by the app's HTTP client)
- `Referer: https://qariah.app/*` OR no Referer (mobile apps don't always send one)

**Why low deterrence:** trivial to spoof both headers. `curl -H "User-Agent: Qariah/3.1.6 (iOS)"` defeats it instantly.

**Why high false-positive risk:** legitimate users behind corporate proxies or VPN with header rewriting get 403'd. Hard to debug without server-side logging.

**Verdict:** not worth shipping. Provides illusion of protection without real value.

### Option 3 — Time-limited signed URLs WITHOUT auth (Worker proxy)

**Cost:** ~1 day Worker + ~5 hours app integration. **Deterrence:** Medium-high. **Anonymous-friendly: YES.**

Pattern:
1. App requests audio via a public Worker endpoint: `GET https://audio-proxy.qariah.app/{reciter}/{rewaya}/{surah}.mp3`
2. Worker validates the request shape (path matches catalog), generates a 5-minute presigned R2 URL via S3 sig v4, returns a 302 redirect to it.
3. App follows the redirect, downloads bytes, caches locally.
4. **Per-IP rate limit at Worker layer.** Cloudflare WAF rule: max 30 requests / minute per IP. Triggers Turnstile (Cloudflare's CAPTCHA-replacement) on overage. Real users never see Turnstile; scrapers do.
5. **The presigned URL goes directly to R2.** Worker never touches the audio bytes — just mints URLs. Latency adds ~50-100ms to first-play (negligible vs 5-10 MB MP3 download).

**Adversary cost to scrape:** Now you need to either (a) burn through IPs (cheap with proxy services, ~$5/M requests) plus solve Turnstile (expensive — ~$0.50/1000 solves via 2captcha), OR (b) extract the API contract from the app bundle and forge requests (still rate-limited per IP).

Approximate scraping cost moves from ~$0 to ~$300-500 (Turnstile solves for the 150K-request enumeration).

**Why this is the sweet spot for Qariah:**
- Anonymous: ✅ no auth required.
- Offline cache: ✅ cached bytes work indefinitely; only re-fetch needs a fresh signed URL.
- Latency: ~100ms tax on cold-fetch only. Warm cache: 0ms.
- Adversary deterrence: meaningful for the realistic adversary class.
- Cost: ~$5/mo Worker + WAF rules included.

### Option 4 — App-bundle shared secret + Worker validation

**Cost:** ~1 day Worker + ~3 hours app integration. **Deterrence:** Low (extractable from binary). **Anonymous-friendly: YES.**

App ships a secret in the bundle (`EXPO_PUBLIC_AUDIO_SECRET=...`). Every audio request goes through a Worker that validates a HMAC of `{path}{timestamp}` signed with the secret + a short timestamp window (~5 min). Worker returns 302 to presigned R2 URL on success.

**Why low deterrence:** anyone running `strings <ipa>` or `apktool d <apk>` extracts the secret in 30 seconds. Same problem as `EXPO_PUBLIC_QF_CLIENT_SECRET` (TECH_DEBT #53).

**When this is acceptable:** combined with Option 3's rate-limiting — the secret blocks naive scrapers who don't bother to extract; rate-limiting catches the ones who do. Defense-in-depth.

### Option 5 — App-attestation signed tokens (DeviceCheck + Play Integrity)

**Cost:** ~1 week Worker + iOS DeviceCheck + Android Play Integrity integration. **Deterrence:** High. **Anonymous-friendly: YES.**

App calls Apple's DeviceCheck (iOS) or Google's Play Integrity API (Android) to get a short-lived attestation token proving "I'm a real Qariah app on a real device, not an emulator running a forged binary." App passes this token to the Worker; Worker validates against Apple/Google's verification endpoints, mints presigned R2 URL on success.

**Why high deterrence:** attestation tokens cannot be forged. Scrapers must either (a) run real iOS/Android devices at scale (expensive), or (b) extract the attestation API from the app, defeat Apple/Google's checks (hard), and roll their own clients.

**Why deferred:** complex, lots of moving parts, partial coverage (DeviceCheck doesn't work in sim/emu, breaks development workflow). Combine with #3 + #4 for layered defense, OR ship after the catalog grows past 100+ reciters and bandwidth bills justify the investment.

---

## Recommended sequence

**Phase 0 (today):** Option 1 (status quo). Continue until either of these triggers:
- Cloudflare R2 bandwidth analytics show > 50% of egress goes to non-app User-Agents
- A reciter formally asks about protection
- A competitor app surfaces with Qariah's catalog

**Phase 1 (when a trigger fires):** Ship Option 3 + Option 4 combined. ~1.5 sprints:
- Sprint A — Worker scaffold + presigned R2 + Turnstile rate limit + ~5min app integration via existing `services/dataService.ts` audio URL builder. Roll out gradually behind a feature flag (`branding.audioStreamProxy?: boolean`).
- Sprint B — App-bundle secret + HMAC validation layered on top. Pure Worker-side change + tiny app config bump.

**Phase 2 (when bandwidth + cost grows past ~$100/mo):** Layer Option 5 attestation. ~2 sprints. By this point bandwidth justifies the engineering.

**Don't do** Option 2 (referrer/UA gate) at any phase — pure security theater.

---

## Implementation notes for Phase 1 (when triggered)

- Worker lives in a new repo: `qariah-audio-proxy` (or extend the existing `qariah-ops-console` Pages project). Cloudflare Workers, NOT Cloudflare Pages Functions (different deploy model, separate $5/mo bucket).
- R2 lifecycle rule: keep the bucket private. Worker is the ONLY entity with S3 sig v4 keys.
- Versioned config: `branding.audioStreamProxy?: { baseUrl: string; secret?: string }` — null = direct R2 (current); object = use proxy. Lets us A/B test + roll back instantly.
- Backward compat: cached bytes (already-downloaded MP3s) keep playing forever — proxy only affects cold fetches.
- Observability: Worker logs every signed-URL mint to a Cloudflare Logpush sink. Spike detection alarms on per-IP-per-minute outliers.

## TECH_DEBT row to add when Phase 1 starts

| # | Item | Source | Cost-of-delay | Status |
|---|---|---|---|---|
| TBD | Audio stream protection — Worker proxy + signed URLs | This planning doc | Low until trigger fires. Once triggered: HIGH (bandwidth bill grows, content theft risk grows). | PLANNED for trigger event. |

## Open questions for product decision

1. **What's the trigger threshold for Phase 1?** Specific number for R2 bandwidth alarm? % of egress from non-app UAs?
2. **Acceptance criteria for "scraper deterrence" success?** Drop in % egress to non-app UAs? Reduction in catalog appearing in competitor apps?
3. **Are there reciters with stricter expectations?** Some reciters might require Phase 2 attestation before they'll allow their audio on Qariah at all. If so, build the proxy infrastructure for them first.
