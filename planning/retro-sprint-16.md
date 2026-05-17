# Sprint 16 retro — Ops Console v1

**Closed:** 2026-05-15 (same-day as kickoff — compressed sprint)
**Goal:** Ship `qariah-ops-console` v1 — self-service reciter/recitation lifecycle for ops team. Decouple catalog publishing from app builds.
**Outcome:** All 11 sprint stories landed. Repo at `omar-zarka/qariah-ops-console`, build green, deploy-ready.

---

## What shipped

> **Late additions (post-mock):** user added durability work mid-sprint — the model shifted from hard-delete → archive, the catalog gained per-version immutable snapshot URLs (instant CDN propagation), and a separate rotating-backup Worker was added. These ship in the same Sprint 16 close.

| Story | Headline |
|---|---|
| S16.1 | New repo `qariah-ops-console` scaffolded (Vite + React + TS + Tailwind + Wrangler) with full plan doc. |
| S16.2 | SPA shell with header, side nav, sage/teal design tokens lifted from the mock. |
| S16.3 | CF Pages Functions middleware verifies Cloudflare Access JWT in prod, falls back to `OPS_DEV_USER` env in local. |
| S16.4 | `mutateCatalog()` helper centralizes ETag-OCC PUT + version bump + audit append. Every write goes through it. |
| S16.5 | Full reciter CRUD (list / detail / create / update / delete) with rich edit UI matching the mock. |
| S16.6 | **Canonical rewayat picker.** 20 standard narrations + 10 translation languages in `shared/rewayat.ts`. Picker modal with Arabic display + search. Free-text rewaya entry intentionally disabled. |
| S16.7 | Photo upload via single presigned PUT, magic-byte client-side validation, commits to catalog with version bump. |
| S16.8 | **Bulk upload.** Drag-drop folder, auto-detect surah # from filename (`001.mp3`, `1.mp3`, `surah-001.mp3`, …), magic-byte rejection of non-MP3, 3-files-parallel × 4-parts-parallel, single batched catalog commit. Per-rewaya count recomputed from R2 on commit. |
| S16.9 | Hard-delete with typed-confirm modal; recursive R2 prefix purge in the Function. Single-recitation delete via surah-grid click. |
| S16.10 | Audit log UI with action-typed pills, downloadable raw NDJSON link. |
| S16.11 | QF api-v3 re-import: paste v3 ids → preview diff → apply, all with version bump. |
| S16.12 | README + `.dev.vars.example` + `wrangler.toml` covering local dev, prod deploy, R2 CORS, troubleshooting. |
| S16.13 | Mock HTML at `/tmp/qariah-ops-console-mock.html` updated with bulk-upload modal + rewaya picker + Arabic glyphs. |
| S16.14 | RFC-009 doc finalized in `planning/rfc-009-catalog-version-endpoint.md` (combined doc+code PR plan). App-side polling code sketched at `planning/staged/catalogVersionPoll.ts` (staged in qariah-v2, not merged). |
| S16.15 | This retro + CLAUDE.md update + memory + GitHub repo created + pushed. |
| **S16.16** | **Archive instead of hard-delete.** Added `archived_at: string \| null` to Reciter, `POST :slug/archive` + `POST :slug/unarchive` endpoints, `ArchiveReciterModal` (yellow not red, no typed-confirm), Active/Archived tabs on the list page. `DELETE :slug` retained for DMCA/GDPR escape hatches but pulled from the UI. Audio files stay in R2 on archive — restoration is one click. |
| **S16.17** | **Versioned catalog filenames for instant CDN propagation.** Every catalog write now ALSO writes `catalog/history/v{N}.json` (immutable, `cache-control: max-age=31536000, immutable`). `catalog-version.json` carries a `url` field pointing at the per-version snapshot. Live `catalog-v1.json` stays as the no-cache pointer for backward compat with the existing app. Closes the "CDN serves stale catalog for 5 min after publish" window I'd flagged in Q1. |
| **S16.18** | **Scheduled snapshot Worker** at `snapshot-worker/`. Separate CF Worker with its own `wrangler.toml`, cron `0 3 * * *`, R2 bindings to both `qariah-audio` (read) and `qariah-backups` (write). Copies catalog + version-file + audit-log nightly into `daily/YYYY-MM-DD/`, plus `weekly/` on Sundays + `monthly/` on the 1st. Manual-trigger via `GET /` for first-time verification. Appends a `snapshot` audit entry to the live log so backup runs are visible in the console UI. |
| **S16.19** | **R2 setup script** at `scripts/setup-r2.sh`. One-time idempotent run: creates `qariah-backups` bucket; enables object versioning on `qariah-audio` (90-day non-current retention); sets lifecycle rules on `qariah-backups` (daily 8d / weekly 35d / monthly 366d); sets CORS on `qariah-audio` for browser-direct PUTs from `ops.qariah.app` + localhost. **Note: pivoted mid-sprint to `setup-r2.mjs` (Node + aws4fetch hitting R2 S3-compat API directly)** after wrangler v3/v4 CLI mismatch surfaced live on first run. The Node script needs no CF API token — uses the existing `CF_ACCESS_ID`/`CF_SECRET_KEY` from qariah-v2's `.env.local`. |
| **S16.20** | **Plan B: tombstone-on-delete.** Recitation deletes via the UI go through `functions/_lib/tombstone.ts`: GET object → PUT to `qariah-backups/tombstones/YYYY-MM-DD/<key>` → DELETE original. Tagged with custom metadata `{tombstoned_from, tombstoned_at}`. Lifecycle expires after 30 days. Added `BACKUPS_R2` R2 binding to Pages Functions. Hard-delete escape hatch (curl-only DMCA path) stays immediate-purge by design. |
| **S16.21** | **Plan C: monthly audio mirror.** Second cron `*/5 * 1 * *` in snapshot-worker. Fires every 5 min on day 1 of each month only. Each tick lists ~35 next audio files from a cursor in `state/monthly-audio/YYYY-MM.json` and server-side-copies them to `qariah-backups/monthly-audio/YYYY-MM/<key>` via aws4fetch + R2 S3-compat `CopyObject` (1 subrequest per copy, no data transit through worker — keeps under Workers Free plan's 50-subrequest limit). State persists across ticks for resumability. Lifecycle expires after 100 days (~3 months with grace). For ~20GB / 2000 files at 35/tick, full mirror completes in ~5 hours on day 1. Smoke-tested end-to-end against prod buckets via the manual `?audio=1` HTTP endpoint. |
| **S16.22** | **Schema alignment with Bayaan upstream.** Live data audit (against `new.qariah-storage.xyz/catalog/catalog-v1.json`) uncovered that my original ops-console types invented a Rewayat shape incompatible with what the qariah-v2 mobile app actually expects (which is Bayaan's upstream interface verbatim). Realigned: `shared/types.ts` now mirrors Bayaan's `Reciter` + `Rewayat` exactly + Qariah's optional extensions + three ops-console-only optional fields (`archived_at`, `honored`, `paradise`). Zod `.passthrough()` on both schemas preserves unknown fields on round-trip. Switched route param `:slug` → `:id` (UUID, always present). File renames: `functions/api/reciters/[slug]*` → `[id]*`. RewayaPicker now uses canonical list only to populate name + name_ar; rewaya gets fresh UUID, full Bayaan shape (style, source_type, surah_list, etc.). Verified end-to-end against prod: PATCH bio_en → catalog v1→v2→v3, all Bayaan rewayat fields preserved, restored to clean baseline, re-secured dev auth. |

---

## Deliverables map

| Artifact | Path |
|---|---|
| Console repo (private) | `~/claude/qariah-ops-console` + `omar-zarka/qariah-ops-console` |
| ADR | `qariah-v2/planning/adr-qariah-0004-ops-console.md` |
| RFC-009 (upstream-ready) | `qariah-v2/planning/rfc-009-catalog-version-endpoint.md` |
| Mock HTML | `/tmp/qariah-ops-console-mock.html` |
| Sprint plan | `qariah-v2/planning/sprint-16-plan.md` |
| App-side polling stub | `qariah-v2/services/catalogVersionPoll.ts` (branch staged) |

---

## What worked

- **Mock-first development.** Building the HTML mock before any framework code paid off — the React build was a 1-to-1 port of layouts already approved by the user. Lifting the Tailwind config directly from the mock kept the design system consistent.
- **`mutateCatalog()` as a chokepoint.** Single function handles read + ETag check + mutate + conditional PUT + version bump + audit append. Every write endpoint is 10 lines. Easy to audit; impossible to skip any step accidentally.
- **Canonical rewayat list as a server resource.** Bundling the 30 rewayat in the SPA would have been fine. Serving them via `/api/rewayat` instead means adding/correcting a rewaya is a one-line Function deploy, not an app rebuild. Worth the trivial extra round-trip.
- **`bulk: true` flag deferring per-file catalog writes.** Naïve implementation would write the catalog 114 times for a full Quran upload. The flag + `bulk-commit` endpoint reduces it to one write per batch. Catalog version increments once per batch too (huge for the polling story).
- **Magic-byte sniff client-side AND server-side.** Sprint 13 lesson: trust nothing. Client sniff is the UX (instant feedback); server sniff is the truth. Both shipped.

## What surprised

- **TypeScript strict + React state narrowing across closures was finicky.** `if (!reciter) return <Loading/>` narrows `reciter` in the JSX below but NOT in callbacks defined later in the same function body. Fix: capture into a `const current: Reciter = reciter` after the guard and use `current` in callbacks. Worth a standing rule.
- **R2 multipart upload from a Worker** doesn't have an official "browser-direct" path in Cloudflare's own docs. The pattern (Worker uses `aws4fetch` to sign part PUT URLs against the S3-compat endpoint, browser PUTs bytes) works cleanly but took half an hour to verify against the R2 docs gap.
- **`webkitdirectory` is needed to drag a whole folder.** Plain `<input type="file" multiple>` only accepts a multi-file selection, not a folder. Added with `// @ts-expect-error` (no DOM types for it).
- **`mutateCatalog` audit shape with `actor`.** Original type was `Omit<AuditEntry, 'ts' | 'version_before' | 'version_after'>` which left `actor` required — but `actor` comes from `user.email` inside the helper, not from callers. Fixed by `Omit`-ing `actor` too. The compiler caught every call site immediately (9 errors).

---

## New standing rules

1. **`if (!state) return …` narrows in JSX but not in closures.** When the closure needs the narrowed value, capture it: `const x: T = state;` right after the guard, use `x` inside callbacks. (Mirror of the React state-narrowing issue.)
2. **Every catalog write touches FOUR R2 keys in this order:** `catalog-v1.json` (live mutable, `no-cache`) → `catalog/history/v{N}.json` (immutable snapshot, `max-age=31536000, immutable`) → `catalog-version.json` (cache key with `url` pointer, `no-cache`) → `audit-log.ndjson` (loss-tolerant). Network blip between (1) and (3) means stale clients — never the inverse, never lost truth. Updated from original 3-key rule to add the per-version snapshot.
3. **Canonical lists live server-side, not bundled.** Rewayat, country codes, anything ops might want to extend without a deploy of the SPA bundle. `/api/<list>` returns it; clients fetch on demand. Trivial round-trip, big velocity win.
4. **Bulk operations defer their catalog writes.** Add a `bulk: true` flag at the per-item endpoint, a `bulk-commit` endpoint to batch the catalog mutation. Without this, batch-of-N becomes N catalog versions + N audit entries instead of 1 + 1.
5. **Prefer archive over hard-delete in admin UIs.** `archived_at: string | null` is unambiguous (`is_active: false` is not — banned? on vacation? broken?). Restoration is one click vs restore-from-backup-+-re-upload. Hard-delete stays as a curl-only escape hatch for DMCA/GDPR.
6. **Immutable per-version URLs are the only honest cache story.** A mutable URL with `no-cache` works but reloads the full catalog every cold-start. A versioned URL (`v{N}.json`) lets the CDN cache forever, makes propagation instant (the URL is the cache key), and the version-file (~80 bytes, no-cache) is the cheap poll. Use this anywhere you have "infrequently-changing large blob behind a polling client."
7. **Tombstone-on-delete for user-facing deletes; immediate-purge for compliance deletes.** Two different semantics; one shared verb (DELETE) is confusing. The UI's delete-button → tombstone (recoverable for N days). The curl-only DMCA/GDPR escape hatch → immediate purge (where leaving a recoverable copy defeats the purpose). Different code paths, both correct.
8. **R2 S3-compatible API has gaps; wrangler's CLI has v3/v4 fragmentation.** Concrete: R2's `PutBucketVersioning` returns 501; lifecycle `NoncurrentVersionExpiration` rejects with "MalformedXML" when the bucket isn't versioned (misleading error); wrangler 3 `r2 bucket cors` has no `put` subcommand; wrangler 3 `r2 bucket lifecycle add` doesn't accept v4's `--noncurrent-days` flag. **For control-plane R2 setup, default to direct S3 API calls via aws4fetch** — it sidesteps the CLI churn AND the CF-native-API gaps where they overlap.
9. **`*/5 * 1 * *` is "every 5 min only on day 1" — perfect for batched work that has a known monthly window but doesn't fit a single invocation's resource budget.** Pattern reusable for any "do a heavy operation monthly with cursor-based state."
10. **Always audit live data shape before locking in a schema.** Spent 80% of sprint building against a fabricated Reciter/Rewayat shape, ~20% realigning to the actual Bayaan shape we should have started from. A `curl https://new.qariah-storage.xyz/catalog/catalog-v1.json | jq '.[0]'` at S16.4 would have saved the rework. Standing rule: **read prod data + grep the upstream type before writing the first Zod schema.**
11. **Use `.passthrough()` on Zod schemas when the data crosses systems you don't fully own.** Default `.strip()` silently corrupts unknown fields on round-trip. Passthrough is the only safe default for fork-and-rebrand or multi-tenant data.
12. **R2's `httpEtag` returns the HTTP-standard quoted form (`"hex"`) but the binding's `onlyIf: { etagMatches }` wants bare hex.** Always unwrap both at ingress and egress. CF wart, will trip you up.
13. **`tsc -b` emits `.js` files everywhere unless you set `noEmit: true` per-project.** Use `tsc --noEmit && vite build` if Vite is the actual bundler. Otherwise the type-checker pollutes the source tree.

---

## What's now open externally

| PR/branch | Where | Purpose |
|---|---|---|
| `omar-zarka/qariah-ops-console:main` | GitHub | The console itself. Ready to connect to CF Pages. |
| RFC-009 doc | `qariah-v2/planning/rfc-009-catalog-version-endpoint.md` | Draft for upstream Bayaan. Combined doc+code PR pattern — not yet pushed to a Bayaan branch (next sprint). |
| App-side polling | `qariah-v2/services/catalogVersionPoll.ts` (staged) | Cold-start poll wiring. Lands once RFC-009 ships, or as a Qariah-only divergence first. |

Five Qariah-authored PRs still open at upstream Bayaan from Sprint 15: #245, #251, #255, #260, #261. No movement to chase this sprint — Osman ping recommended whenever Sprint 17 kicks off.

---

## Sprint 17 starting position

**Immediate (deploy):**
- `wrangler login` on your machine.
- `bash scripts/setup-r2.sh ops.qariah.app` — creates backups bucket + lifecycle + CORS + (with `CF_API_TOKEN`) object versioning.
- Connect `omar-zarka/qariah-ops-console` to CF Pages via dashboard; add env secrets per README.
- Set up Cloudflare Access policy in front.
- `cd snapshot-worker && npx wrangler deploy` — daily cron starts the next 03:00 UTC.

**Soon:**
- Open RFC-009 PR upstream (combined doc+code).
- Merge the app-side polling code into qariah-v2 (Qariah-only first, refactor to `branding.catalogVersionEndpoint` once Bayaan accepts).
- First real end-to-end test: add a test reciter via the console → watch it appear in the next app cold-start. Then archive it → verify it disappears.

**Open from Sprint 15 (no movement this sprint):**
- Clean up 10 dead `qariah*Row` flags (TECH_DEBT #65).
- Osman ping on 5 open upstream PRs.
- TECH_DEBT #64 Elizaveta surah 114 transcode.
- TECH_DEBT #60 proper SVG country silhouettes.
- TECH_DEBT #53 QF public OAuth client coordination.

**Worktree handling:** None — `qariah-ops-console` is its own repo. `qariah-v2` main tree is clean.

---

## Cross-ref

- Plan: `planning/sprint-16-plan.md`
- ADR: `planning/adr-qariah-0004-ops-console.md`
- RFC: `planning/rfc-009-catalog-version-endpoint.md`
- Mock: `/tmp/qariah-ops-console-mock.html`
- Console repo: `~/claude/qariah-ops-console` / `omar-zarka/qariah-ops-console`
- Sprint 15 handoff (for context): `planning/handoffs/handoff-sprint-15.md`
