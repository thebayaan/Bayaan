# ADR-Qariah-0004: Ops Console for Reciter & Recitation Management

**Status:** Proposed
**Date:** 2026-05-15
**Deciders:** Omar Zarka
**Supersedes:** N/A (greenfield; complements ADR-0001 fork posture)

---

## Context

Today, every reciter add / metadata edit / recitation upload / delete requires:

1. Omar's laptop with `.env.local` carrying CF R2 + api-v3 secrets.
2. A bespoke Node script per operation (`scripts/migrate-v3-to-r2.ts`, `scripts/migrate-translation-reciters-to-r2.ts`, `scripts/apply-reciter-metadata.ts`, ad-hoc edits in `catalog.json`).
3. A two-stage publish: rewrite `assets/data/catalog.json` locally → run `scripts/upload-catalog.mjs` → bump `DATA_VERSION` in `services/dataService.ts` → ship a new app build.

This blocks the ops team from doing routine work and ties every catalog change to an engineering release. Sprint 14 round-3 specifically surfaced this — 4 reciters were added by hand-running a fetcher, and Sprint 15 then discovered their audio was silently 403'ing for 2 weeks before anyone noticed.

The catalog regen story (`scripts/generate-catalog.mjs` pulling from QF api-v3) is also already half-broken: any manual catalog edits get clobbered on the next regen, so ops would need to re-source from api-v3 anyway. Existence of a dashboard forces an explicit decision on catalog ownership.

**Requirements (user-stated, this convo):**

- Operations team self-service for reciter add/edit + recitation upload/disable/delete.
- "Simple, scalable, minimal maintenance and overhead."
- Lives outside `qariah-v2` repo (fork-hygiene preserved).

**Non-requirements (explicitly out for v1):**

- `is_active` soft-delete flag. Hard-delete only — removing a reciter from the catalog is the "disable" semantic. User confirmed: don't add the field unless we're using it for something.
- Server-side audio transcode. Accept MP3 only, reject other formats client-side.
- Bulk operations (114-surah batch upload). Defer to v2.
- Internal user management UI. Cloudflare Access handles this externally.

---

## Decision

Build **`qariah-ops-console`** as a **new standalone repo**, deployed as a **Cloudflare Pages SPA + Pages Functions + R2 + Cloudflare Access**, with **`catalog.json` as the canonical source of truth** (retiring api-v3 regen as a recurring job — keep it as a one-shot importer behind a manual button).

Catalog version is **decoupled from app builds** via a new `catalog-version.json` published alongside `catalog-v1.json`. The app polls this on cold-start and refetches the catalog when the published version exceeds the bundled `DATA_VERSION`. This is the subject of upstream [RFC-010](./rfc-010-catalog-version-endpoint.md) (Qariah-side draft).

---

## Options Considered

### Option A — CF Pages + Functions + R2 (chosen)

| Dimension | Assessment |
|-----------|------------|
| Complexity | Low — static SPA, ~6 Function endpoints, no DB. |
| Cost | $0/mo at this scale. Free CF Access tier. |
| Scalability | Handles 100s of reciters, 10s of concurrent editors with ETag OCC. |
| Maintenance | Near-zero. No server, no DB, no auth code. |
| Team familiarity | Same R2 already powers catalog + audio. |

**Pros:** No infra to maintain. Same R2 bucket. Cloudflare Access = Google SSO with zero auth code. Audit log = append-only NDJSON in R2.

**Cons:** ETag/`If-Match` OCC handles small-team conflicts but isn't ACID. CF Pages Functions cap at 10s CPU — fine for our mutation sizes. Audio multipart upload UI is the most code (~half the build).

### Option B — Same as A, but with Cloudflare D1 backing the catalog

Real concurrency, real queries, schema validation. But adds D1 schema migrations as a maintenance surface — Sprint 15 just retired D2 Worker for similar reasons (user-state, different calculus but same instinct: avoid maintaining infra unless the value justifies it). Pick this in v2 only if ops volume grows past ~weekly edits or we need cross-reciter queries.

### Option C — Off-the-shelf admin (Retool / Directus / Forest)

Zero UI code; per-user pricing ($10–30/mo); custom workflows (multipart upload, audio validation) end up as webhooks anyway. Vendor lock-in.

### Option D — Git-as-database via Decap/Sveltia CMS

Audit trail via git history is elegant. But ops team in a git CMS is friction, and big binary uploads (Quran narrations are ~600 MB) don't belong in git — needs a sidecar R2 upload endpoint anyway. Doesn't pay for the friction.

---

## Trade-off Analysis

The single biggest trade-off is **A vs B (no DB vs D1)**. Picking A means:
- Concurrent edit conflicts are handled by retry-prompts ("someone else just edited this — refresh"), not by transactionality.
- Audit log queries get painful past ~10k entries (NDJSON parse).
- No "show me all reciters with no bio" type queries — would need to load and filter `catalog.json` client-side.

These are all bounded problems. The ops team is 1–3 people; concurrent conflicts are rare; 10k audit entries = ~5 years at current pace. **A is the right starting point; B is the planned escape valve.**

The catalog-ownership shift (api-v3 regen → manual) is the deeper change. It means we lose automatic sync of QF-managed reciter metadata. Mitigated by keeping `generate-catalog.mjs` available as a one-shot importer behind a dashboard button — when QF updates someone's bio in api-v3, ops can click "Re-import from api-v3" and review the diff before applying.

---

## Architecture

```
                    ┌──────────────────────────────────┐
                    │  Qariah app (iOS/Android)         │
                    │                                   │
                    │  cold-start:                      │
                    │    GET catalog-version.json       │
                    │    if remote > DATA_VERSION:      │
                    │      GET catalog-v1.json          │
                    └────────────────┬─────────────────┘
                                     │
                            (read-only public)
                                     ▼
            ┌──────────────────────────────────────────┐
            │  R2: new.qariah-storage.xyz              │
            │                                          │
            │  /catalog/catalog-v1.json   (truth)      │
            │  /catalog/catalog-version.json (poll)    │
            │  /reciters/{slug}/photo.{ext}            │
            │  /reciters/{slug}/{rewaya}/{NNN}.mp3     │
            └────────────▲─────────────────────────────┘
                         │
                  (writes via)
                         │
            ┌──────────────────────────────────────────┐
            │  CF Pages Functions (qariah-ops-console) │
            │                                          │
            │  GET  /api/reciters                      │
            │  POST /api/reciters                      │
            │  PATCH /api/reciters/:slug               │
            │  DELETE /api/reciters/:slug              │
            │  POST /api/reciters/:slug/photo          │
            │  POST /api/reciters/:slug/recitations/   │
            │       :rewaya/upload-init                │
            │  POST /api/reciters/:slug/recitations/   │
            │       :rewaya/upload-complete            │
            │  DELETE /api/reciters/:slug/recitations/ │
            │       :rewaya/:surah                     │
            │  GET  /api/audit  → R2 qariah-backups    │
            │       (private; not the public bucket)   │
            │  POST /api/import-from-v3 (one-shot)     │
            └────────────▲─────────────────────────────┘
                         │
              (Cf-Access-JWT verified)
                         │
            ┌──────────────────────────────────────────┐
            │  Cloudflare Access (Google SSO)          │
            │  Policy: *@qariah.org                    │
            └────────────▲─────────────────────────────┘
                         │
            ┌──────────────────────────────────────────┐
            │  React SPA on CF Pages                   │
            │  ops.qariah.app                          │
            └──────────────────────────────────────────┘
```

### Mutation flow (metadata edit)

1. SPA `GET /api/reciters/maryam-amir` → Function returns reciter + current catalog ETag.
2. User edits bio, hits Save.
3. SPA `PATCH /api/reciters/maryam-amir` with `If-Match: <etag>` + new fields.
4. Function:
   a. `GET catalog-v1.json` from R2 (with ETag).
   b. If ETag differs from `If-Match` → return 412, SPA prompts "refresh".
   c. Mutate the reciter row in the parsed catalog.
   d. `PUT catalog-v1.json` to R2 with `If-Match: <fetched-etag>`.
   e. Increment `catalog-version.json` (`{version: N+1, updated_at, url}`).
   f. Append to the audit log (private bucket `qariah-backups`, key `audit/audit-log.ndjson`).
5. App users see the change on next cold-start (poll fires → version mismatch → refetch).

### Upload flow (audio)

1. SPA drag-drops MP3 files. Client validates MIME + magic bytes (`ID3`/`FF FB` for MP3). Reject non-MP3 with inline error.
2. For each file: SPA `POST /api/reciters/:slug/recitations/:rewaya/upload-init` with `{surah: NNN, size}`.
3. Function returns presigned multipart URLs (5MB parts) for direct browser→R2 upload. CF Pages Functions stay out of the data path → no 100MB body limit.
4. Browser uploads parts in parallel (4 concurrent), shows per-file progress.
5. On complete, SPA `POST /api/reciters/:slug/recitations/:rewaya/upload-complete` with `{surah, parts: [{number, etag}]}`.
6. Function:
   a. Calls R2 `CompleteMultipartUpload`.
   b. Rewrites the rewaya's `server` URL in `catalog-v1.json` if it changed.
   c. Bumps `catalog-version.json`.
   d. Audit entry.

### Delete flow

- **Recitation:** DELETE the R2 object + (if rewaya had per-surah URL list) rewrite catalog. Audit.
- **Reciter (hard-delete):** DELETE catalog entry + all R2 objects under `/reciters/{slug}/`. Audit. **No undo** — surface a typed-confirmation modal ("type DELETE to confirm").

### Schemas (no new fields)

`Reciter` shape is unchanged from current `assets/data/catalog.json`. No `is_active` flag. Hard-delete only — absence from the catalog is the disable signal.

`catalog-version.json` is the only new published artifact:

```json
{
  "version": 7,
  "updated_at": "2026-05-15T18:32:11Z",
  "url": "https://new.qariah-storage.xyz/catalog/history/v7.json"
}
```

> **Amended 2026-09-26.** The first version of this doc had `actor_email`, and the audit log was at the public key `catalog/audit-log.ndjson`. Both leaked staff email addresses to anyone at `new.qariah-storage.xyz`. The app reads only `version` and `url`. Do not put a person's name or email in any public key.

The audit log (append-only, one line per write) is in the **private** `qariah-backups` bucket at `audit/audit-log.ndjson`. Each line names the actor's email, so the log must never be in `qariah-audio`:

```json
{"ts":"2026-05-15T18:32:11Z","actor":"ops@qariah.org","action":"reciter.update","target":"maryam-amir","fields":["bio_en","country"],"version_before":6,"version_after":7}
```

### Auth & authorization

- **Cloudflare Access** sits in front of both `/` and `/api/*`. Google SSO; allowlist via Access policy on `@qariah.org` email domain (the org's people-domain; `qariah.app` is the product bundle ID, not used for human identities). Add explicit emails as a second Include rule for outside collaborators.
- Functions read `Cf-Access-Authenticated-User-Email` header (signed JWT, set by Access edge). No app-level auth code, no tokens to manage.
- Authorization is binary in v1: any authenticated user can do anything. Add role gating in v2 if needed.

### Cache invalidation

The polling endpoint is the linchpin. Without it, every ops change still requires an app rebuild. Design:

- App fetches `catalog-version.json` **fire-and-forget on cold-start** (does not block UI; 1s timeout).
- If `remote.version > local DATA_VERSION` → refetch `catalog-v1.json` in background, swap on next app-foreground.
- If poll fails (offline, CF down) → silently use bundled catalog. No user-visible failure.
- Bundled `DATA_VERSION` in `services/dataService.ts` remains the cold-start floor.

This is **upstream RFC-010** territory — the `branding.catalogVersionEndpoint` config seam belongs in Bayaan, not just Qariah. See `rfc-010-catalog-version-endpoint.md`.

---

## Consequences

### What becomes easier

- Ops team self-service. No more "ping Omar".
- Catalog changes go live in ~5 minutes (R2 publish + app cold-start poll), not "next app release".
- Audit trail of every catalog edit, automatically.
- Engineering's catalog-edit cognitive load drops to zero.

### What becomes harder

- We commit to `catalog.json` as the source of truth — api-v3 regen is no longer the durable answer for "what's in the catalog".
- Adding a new field to `Reciter` now requires a coordinated change: dashboard UI + Reciter type + (optionally) Bayaan upstream RFC if the field is multi-tenant.
- The Qariah app gains a runtime dependency on a poll endpoint. Designed to fail open — but adds a small operational surface.

### What we'll need to revisit

- **Concurrency model.** If ops grows past 3 people or weekly edits, revisit D1 (Option B).
- **Bulk upload UX.** v1 is one-at-a-time + multi-select drag-drop; full-Quran batch upload (114 surahs) probably justifies a server-side worker.
- **api-v3 re-import button.** Useful only as long as QF actively maintains reciter metadata in api-v3. If QF drops api-v3, drop the button.
- **Role gating.** v1 is admin-only-for-everyone. Splitting "editor" vs "publisher" needs proper RBAC.

---

## Risk hotspots

1. **ETag OCC isn't transactional.** If R2 ever changes ETag semantics, or if a Function partially writes catalog + version (network blip between PUTs), state can desync. Mitigation: order writes (catalog PUT first, version PUT second, audit append last); add a "force overwrite" escape hatch behind a confirm modal; the bundled `DATA_VERSION` always wins on cold-start so a corrupted remote can't brick the app.
2. **Multipart upload UI.** Browser → R2 multipart with progress is the hardest piece. ~half the build effort. Mitigation: use the official `@aws-sdk/client-s3` `Upload` helper in the browser bundle; it handles part orchestration + retries. Keep concurrency capped (4 parts) to avoid memory pressure.
3. **CF Pages Functions 10s CPU limit.** Catalog mutations are small (<100 KB JSON parse + mutate + serialize). Way under. The risk is the eventual "rebuild catalog from scratch" temptation — never do that in a Function; defer to a manual `scripts/` invocation.
4. **Silent api-v3 retirement.** If QF turns down api-v3 (TECH_DEBT #18 flagged the security disclosure) before we move bio/photo curation fully into the dashboard, we lose the re-import escape hatch. Mitigation: prioritize building the metadata-edit UI before declaring api-v3 retired.

---

## Action items

- [ ] Create `qariah-ops-console` GitHub repo (private; under `omar-zarka` or a new `qariah` org).
- [ ] Open upstream RFC-010 (doc-only PR first per Sprint 15 standing rule #4) — `branding.catalogVersionEndpoint`.
- [ ] CF Pages project + custom domain `ops.qariah.app`.
- [ ] CF Access policy allowlisting ops team emails.
- [ ] R2 bucket scoping — reuse existing `new.qariah-storage.xyz` bucket; scope the Functions' R2 binding to write only under `/catalog/` and `/reciters/`.
- [ ] Build sequence:
  1. CF Pages + Function shell + Access verification (~½ day)
  2. Read-only reciter list + detail view (~½ day)
  3. Metadata edit (PATCH) with ETag OCC + version bump + audit (~1 day)
  4. Photo upload (~½ day)
  5. Audio multipart upload with progress (~2 days)
  6. Recitation delete + reciter hard-delete (~½ day)
  7. Audit log view (~½ day)
  8. api-v3 one-shot import button (~½ day, lifted from existing scripts)
- [ ] App-side: add `branding.catalogVersionEndpoint` poll on cold-start (depends on RFC-010 outcome; can ship as Qariah-only first, retrofit to config seam once upstream approves).
- [ ] Stop scheduling `scripts/generate-catalog.mjs` as recurring; retain as one-shot importer invoked by the dashboard.
- [ ] DIVERGENCE_LEDGER row for the catalog-version polling primitive (XF-NNN candidate).

---

## Related docs

- ADR-0001: Fork-and-rebrand posture (catalog-ownership question)
- ADR-0003: User-state backend (D1 retirement context)
- RFC-010 draft: Catalog version polling endpoint (`planning/rfc-010-catalog-version-endpoint.md`)
- `qariah-v2-rebuild-plan.md` §catalog provider
- `planning/d2-worker-retirement-decision.md` (precedent: "don't run infra you don't need")
