# RFC-010 (XF-NNN draft): `branding.catalogVersionEndpoint` — runtime catalog refresh

**Status:** Draft (Qariah-side; doc-only PR planned for upstream first per fork standing-rule #4)
**Authors:** Omar Zarka (Qariah)
**Targets:** `thebayaan/Bayaan` `develop`
**Related:** RFC-007 (multi-tenant config seam, merged), ADR-Qariah-0004 (ops console)

> **Numbering note (2026-05-16):** Was drafted as RFC-009. Bumped to RFC-010 because an off-sprint session opened [thebayaan/Bayaan#262](https://github.com/thebayaan/Bayaan/pull/262) — *External content provider seams (translations + tafsir)* — which took the RFC-009 slot at upstream first. Local file renamed via `git mv`; content unchanged.

---

## Summary

Add an optional `branding.catalogVersionEndpoint?: string` config field. When set, the app polls this URL on cold-start to discover whether the published catalog is newer than the bundled one, and refetches `CatalogProvider`'s source if so — without requiring an app rebuild.

Default behavior for Bayaan is unchanged: undefined → no polling → static catalog versioning by app build only.

---

## Motivation

Bayaan today versions its reciter catalog by app build: `services/dataService.ts` carries a `DATA_VERSION` constant that the app uses as the cache-bust key. A catalog update requires shipping a new app build. For Bayaan's relatively static reciter list this is fine.

Qariah is building an ops console (ADR-Qariah-0004) that publishes catalog updates frequently — new reciters, metadata edits, recitation uploads. Tying every catalog change to an app rebuild + TestFlight cycle is incompatible with that workflow. Qariah needs runtime catalog refresh.

The cleanest way to add this is at the multi-tenant config seam established by RFC-007: a single optional URL the app polls. Tenants who don't want runtime refresh (Bayaan, others) simply don't set the field.

---

## Design

### Config field

```typescript
// config/branding.d.ts
export interface Branding {
  // ... existing fields ...

  /**
   * Optional URL the app polls on cold-start to discover catalog updates.
   * When set, the response is expected to be JSON of shape:
   *
   *   { version: number, updated_at: string, url?: string }
   *
   * If `version` exceeds the bundled `DATA_VERSION`, the app refetches the
   * catalog and updates its local cache. When `url` is present, the app
   * SHOULD use it instead of the configured live catalog URL — the URL
   * points at an immutable per-version snapshot, so the CDN can cache it
   * aggressively while propagation stays instant (the URL itself is the
   * cache key).
   *
   * If undefined (default), no polling — catalog is versioned only by the
   * bundled `DATA_VERSION` constant.
   *
   * Fail-open: poll failures (offline, 5xx, parse error) are swallowed.
   * The bundled catalog always wins on cold-start.
   */
  catalogVersionEndpoint?: string;
}
```

### Fetch behavior

In `services/dataService.ts` (or wherever cold-start catalog hydration lives):

```typescript
async function checkRemoteCatalogVersion(): Promise<void> {
  const endpoint = branding.catalogVersionEndpoint;
  if (!endpoint) return;

  try {
    const res = await fetch(endpoint, {
      signal: AbortSignal.timeout(1500),
      cache: 'no-store',
    });
    if (!res.ok) return;
    const {version} = await res.json();
    if (typeof version !== 'number') return;
    if (version > DATA_VERSION_LOCAL) {
      // Defer refetch to next app foreground to avoid blocking cold-start UI.
      scheduleCatalogRefetch(version);
    }
  } catch {
    // Fail-open: bundled catalog is always usable.
  }
}
```

Call sites:
- On app cold-start, after `CatalogProvider` has hydrated bundled data — non-blocking.
- Optionally on `AppState` `active` transitions (debounced, ≥5 min between calls).

### Fail-open semantics

The bundled catalog is always the source of truth on cold-start. The poll is purely additive: if it succeeds and the remote is newer, the app upgrades; if it fails for any reason, the user sees the bundled catalog. This means a misconfigured endpoint, a CDN outage, or even a malicious response cannot brick the app — at worst, runtime refresh is degraded.

### Catalog provider integration

`CatalogProvider` already has a refetch path (used today for manual reload). RFC-009 wires the poll-triggered refetch through the same path. No new public API on `CatalogProvider`; the polling layer just calls the existing refetch with the new version as the cache-bust key.

---

## What Bayaan ships

- A 1-line addition to `config/branding.{js,d.ts}`: the optional field.
- A small `services/catalogVersionPoll.ts` (or inline in `dataService.ts`) implementing the fetch + fail-open logic.
- A call site at cold-start.
- A test for the fail-open path.

**Total upstream diff: ~80 LOC** including tests.

**Bayaan default behavior: unchanged.** `catalogVersionEndpoint` undefined → no poll → identical to today.

---

## Alternatives considered

### A. Server-Sent Events / WebSocket push

Push from server on catalog change. Real-time. More complex: requires a long-lived connection, retry/backoff, server-side fan-out. Overkill for a catalog that updates ≤ daily.

### B. Webhook → CDN cache purge → ETag refetch

App always refetches catalog on cold-start; CDN handles freshness via ETag. Simpler in some ways but adds a per-cold-start network round-trip to load the catalog (or a 304 if cached). RFC-009's poll is smaller (a tiny version JSON, ~80 bytes) and the catalog refetch only happens when something changed.

### C. App polls the full catalog.json directly on cold-start

No new endpoint needed. But `catalog.json` is ~500 KB for Qariah; polling it on every cold-start is wasteful when 99% of the time nothing changed. The version endpoint costs ~80 bytes per poll.

### D. Embed version in catalog filename (`catalog-v8.json`)

Requires the app to "guess" the next version, or to be told via a separate config — which is just this RFC by another name.

### E. Status quo (build-time-only versioning)

Forces every tenant with dynamic catalog ops into a custom forked solution. Defeats the multi-tenant config seam.

---

## Backward compatibility & migration

- **Existing tenants (Bayaan):** zero impact. The field is optional; absent → existing code path.
- **Existing call-sites:** none. The poll is additive.
- **CatalogProvider implementers:** no API change. The poll layer uses the existing refetch path.

---

## Security considerations

- The endpoint is read-only and unauthenticated (it just publishes a version number + timestamp). No PII.
- A malicious endpoint could lie and claim a high version → app refetches catalog every cold-start. Bounded harm (extra network traffic). Mitigation: rate-limit the poll (max once per cold-start + once per 5 min in foreground); cap retries.
- The `CatalogProvider` source URL is itself the substantive trust boundary. RFC-009 doesn't change that.

---

## Open questions

1. **Should the poll also trigger on `AppState` `active`?** Pro: faster propagation of changes when the app is left open. Con: extra network. Lean: yes, debounced ≥5 min.
2. **Should `catalog-version.json` carry a `min_app_version`?** Would let publishers block stale clients from refetching a catalog that uses newer fields. Defer to a follow-up RFC; not needed for v1.
3. **Should we expose a hook for ops dashboards to display "last refreshed at" to users?** Nice-to-have; defer.

---

## Maintainer ask

We're following the doc-only-first pattern from Qariah's prior unusual-shape RFCs (RFC-008 `branding.listenTabTopComponent` is currently open as doc-only at [thebayaan/Bayaan#261](https://github.com/thebayaan/Bayaan/pull/261)). This RFC is less unusual — it's a config field + a small service module, very similar in shape to RFC-007 — so a combined doc + code PR is probably appropriate. Happy to follow whichever pattern @OKKHALIL3 prefers.

The Qariah ops console (ADR-Qariah-0004) is the first concrete consumer. If accepted, Qariah opens a follow-up PR migrating its already-shipped poll behavior to read from `branding.catalogVersionEndpoint` for shape conformance.
