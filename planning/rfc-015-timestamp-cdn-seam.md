# RFC-015: Timestamp CDN base seam (`branding.timestampCdnBase`)

**Status:** Draft (combined doc + code PR per Sprint 15 pattern variants —
this RFC is sufficiently small that the shape risk is low; ships with code
adoption alongside).
**Authors:** Omar Zarka (Qariah)
**Targets:** `thebayaan/Bayaan` `develop`
**Related:** PR `thebayaan/Bayaan#278` (merged 2026-05-22) — timestamps R2 mirror
feature that introduced the hardcoded `cdn.thebayaan.com` URL base this RFC lifts.

---

## Summary

PR #278 (timestamps R2 mirror) shipped with a hardcoded production CDN base
URL in the timestamps fetch service:

```ts
// services/timestamps/TimestampFetchService.ts:5
const R2_BASE = 'https://cdn.thebayaan.com/timestamps';
```

Forks (Qariah included) that want to mirror ayah-timestamp JSONs to their own
R2 bucket are forced to fork the whole file today — there is no seam to swap
just the URL base. This RFC proposes adding an optional
`branding.timestampCdnBase?: string` field; when absent, the consumer applies
`?? 'https://cdn.thebayaan.com/timestamps'` and Bayaan's behavior is preserved
byte-equivalent. When set, the consumer reads the fork's URL.

Diff is two files (`config/branding.d.ts` + `services/timestamps/TimestampFetchService.ts`)
totaling ~10 lines. No new infrastructure, no API surface beyond a single
optional string field. The shape and size of the RFC are comparable to
RFC-010 (`branding.catalogVersionEndpoint`), so a combined doc + code PR is
appropriate.

---

## Why now

Qariah carries TECH_DEBT #88 as a dormant divergence: the hardcoded
`cdn.thebayaan.com` URL is inert today because no Qariah reciter has
`has_timestamps: true` in our catalog (only Zaynab Talha's timestamps are
loaded, via the `'local'` source). The moment Qariah starts mirroring
timestamps to its own R2 — which will happen as TECH_DEBT #36 (timing data
for non-Zaynab reciters) progresses — every Qariah reciter's timestamp fetch
would 404 against the upstream-hardcoded URL.

The fix is a single-line seam. Filing it preemptively so the seam is in place
before the first Qariah-side mirror upload happens, rather than racing the
fork against a stuck-on-the-wrong-CDN release.

A second fork that wants to mirror to their own CDN faces the same problem
identically.

---

## Proposed change

### `config/branding.d.ts` addition

```typescript
/**
 * Base URL for ayah-timestamp JSONs served from a fork's R2 bucket (or
 * any CDN with the same `{base}/{rewayatId}/{NNN}.json` layout that
 * `TimestampFetchService` constructs).
 *
 * Field absent → consumer applies `?? 'https://cdn.thebayaan.com/timestamps'`
 * at the call site → byte-equivalent to today's behavior.
 *
 * Forks set this to their own mirror's base when the `has_timestamps`
 * flag is true for any reciter in their catalog and the timestamp JSONs
 * live somewhere other than the Bayaan production CDN.
 *
 * No trailing slash — the consumer composes
 * `${timestampCdnBase}/${rewayatId}/${paddedSurah}.json`.
 *
 * See docs/rfcs/015-timestamp-cdn-seam.md.
 */
timestampCdnBase?: string;
```

### `config/branding.js` (Bayaan default)

Field omitted. The `?? 'https://cdn.thebayaan.com/timestamps'` fallback at
the call site preserves Bayaan's behavior verbatim. Zero diff to
`config/branding.js` in the Bayaan distribution.

### `services/timestamps/TimestampFetchService.ts` change

```diff
+import branding from '@/config/branding';
 import {RECITERS, type Rewayat} from '@/data/reciterData';
 import {timestampDatabaseService} from './TimestampDatabaseService';
 import type {AyahTimestamp} from '@/types/timestamps';

-const R2_BASE = 'https://cdn.thebayaan.com/timestamps';
+const R2_BASE =
+  branding.timestampCdnBase ?? 'https://cdn.thebayaan.com/timestamps';
```

The fallback is folded into the module-scope constant, evaluated once at
module load. Cheap; preserves the read-site shape (the rest of the file
references `R2_BASE` exactly as today).

---

## Migration / default behavior

**Bayaan:** no change. Field absent → fallback fires → URL is
`https://cdn.thebayaan.com/timestamps`. Zero action required, byte-equivalent
to today.

**Forks opting in:** declare the field once in `config/branding.js` with the
fork's mirror base. No code changes anywhere else. The fork's mirror is
responsible for serving the same `{base}/{rewayatId}/{NNN}.json` layout
TimestampFetchService constructs (already documented in PR #278's RFC text).

---

## Open questions

1. **Field name shape — single field vs nested `timestamps` sub-object.**
   `timestampCdnBase` is the smallest API surface today. If future timestamp
   configuration grows (e.g. CDN auth, fallback URLs, per-rewaya overrides),
   the natural evolution is a `timestamps: {cdnBase: '...', ...}` sub-object.
   This RFC ships the flat field; a future RFC can refactor under the
   nested-object convention if needed without breaking the type (the nested
   form would be additive, and the flat form would deprecate over one
   release).

2. **Default folded into the type vs inline at the call site.** Two valid
   patterns:
   - **Inline fallback** (this RFC's choice): `branding.timestampCdnBase ??
     'https://...'` at the consumption site. Default is co-located with the
     consumer; the type stays optional-without-default.
   - **Type-level default**: not directly expressible in TypeScript without
     a non-optional field and a default-providing wrapper. Would require
     either dropping the `?` or introducing a `resolveBranding()` helper.
   The inline pattern matches the other recent seams (RFC-010, RFC-014).

3. **Should the default live in `config/branding.js` instead of the consumer?**
   Possible alternative: Bayaan's `config/branding.js` explicitly sets
   `timestampCdnBase: 'https://cdn.thebayaan.com/timestamps'`, and the
   consumer reads `branding.timestampCdnBase` directly with no fallback.
   This makes Bayaan's default URL discoverable from one place (the branding
   file). Cost: every fork now must set the field or the consumer reads
   `undefined`. The inline-fallback pattern is more fork-friendly; preferring
   it for consistency with RFC-010 / RFC-014. Happy to flip if Osman prefers
   discoverability over fork-friendliness.

---

## Alternatives considered

### Environment variable (e.g. `EXPO_PUBLIC_TIMESTAMP_CDN_BASE`)

Rejected. Env vars get embedded into the app bundle at build time anyway, so
the operational ergonomics are identical to a branding field — but env vars
are typed `string | undefined` with no documentation surface and no
fork-discoverability, and they spread brand-specific configuration across the
env layer instead of consolidating it under `branding`. The Sprint 7 PostHog
key (which IS read from env) is a different category — it's a secret-class
runtime value, not branding.

### Fork-detection flag inside `TimestampFetchService`

Add a hardcoded `if (isQariah) R2_BASE = '...'` branch. Anti-pattern — every
new fork would balloon the conditional. The branding seam absorbs all forks
at one declaration site.

### Per-reciter URL override in catalog JSON

Add a `timestamps_cdn_base?: string` field on `Rewayat` so each row carries
its own URL. Over-flexible — there's no use case for per-reciter CDN bases;
forks own the mirror infrastructure at the bucket level, not the reciter
level. Adds noise to every catalog row.

### Don't lift; let forks shadow the file

What Qariah does today (or would do as soon as TECH_DEBT #36 progresses).
This is the status quo this RFC fixes; every upstream change to
`TimestampFetchService.ts` would otherwise need manual porting.

---

## Out of scope

- **Changes to the `{base}/{rewayatId}/{NNN}.json` URL layout.** This RFC
  only configures the base; the rest of the path is the consumer's
  responsibility (and matches PR #278's documented contract).
- **Timestamp authoring / mirror upload tooling.** Forks own their own
  pipeline; this RFC is about read-side configurability only.
- **`has_timestamps` / `timestamps_surah_list` catalog flags.** Already in
  the upstream schema from PR #278; forks set them per-rewaya in their own
  catalog.

---

## Reference implementation

Qariah's adoption ships in the same sprint as this RFC, against the same
shape. Specifically:

- `config/branding.js` declares
  `timestampCdnBase: 'https://new.qariah-storage.xyz/timestamps'`.
- `config/branding.d.ts` adds the typed field on `QariahBranding` (will lift
  to upstream `Branding` once this RFC's code PR merges).
- `services/timestamps/TimestampFetchService.ts` consumes the seam with the
  `?? 'https://cdn.thebayaan.com/timestamps'` fallback at module-load time.
- `.github/workflows/branding-conformance.yml` drops the
  `services/timestamps/TimestampFetchService.ts` allowlist entry that was
  added in Sprint 26 S26.0 (the file no longer hardcodes `thebayaan`).
- TECH_DEBT #88 status moves from OPEN to RESOLVED.

---

## Cross-references

- PR #278 — `feature/timestamps-r2-mirror` (merged 2026-05-22). Introduced
  the hardcoded URL this RFC lifts.
- RFC-010 — `branding.catalogVersionEndpoint` (similar shape: optional
  string field with inline fallback).
- RFC-013 / RFC-014 — recent seam pattern reference.
- Qariah TECH_DEBT #88 — preemptive divergence ledger entry.
- Qariah TECH_DEBT #36 — timing data backfill (the trigger for when
  Qariah-side mirroring becomes live).
