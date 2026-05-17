# Sprint 16 — Ops Console v1

**Kickoff:** 2026-05-15
**Goal:** Ship `qariah-ops-console` v1 — Cloudflare-Pages SPA + Functions + R2 backing the reciter/recitation lifecycle for the ops team. Decouple catalog publishing from app builds.
**Outcome:** Ops team self-service for reciter add/edit, photo upload, single + bulk recitation upload, recitation/reciter hard-delete, audit log, and one-shot QF api-v3 re-import. App-side polling staged for follow-up sprint.

Scope source: [ADR-Qariah-0004](./adr-qariah-0004-ops-console.md). Architecture decision pre-locked from prior conversation.

---

## Why not a normal Qariah-v2 sprint

The work lives in a **brand-new repo** outside `qariah-v2`. The qariah-v2 sprint workflow (`qariah-sprint-kickoff` / `qariah-post-sprint`) is partially relevant:

| Step | Apply? | Reason |
|---|---|---|
| Upstream Bayaan churn check | Partial | Only relevant for the RFC-009 piece — checked at sprint start |
| Divergence ledger | ❌ | Separate repo, no divergence to track |
| Worktree under qariah-v2 | ❌ | Standalone repo `~/claude/qariah-ops-console` |
| iOS / Android boot-gate | ❌ | Web only |
| Branding-conformance lint | ❌ | Ops tool literally names "Qariah Ops" everywhere |
| Plan doc | ✅ | This file |
| Build sequence | ✅ | Below |
| Retro | ✅ | `planning/retro-sprint-16.md` at close |
| CLAUDE.md update | ✅ | New repo to mention; memory tracker update |
| Memory index update | ✅ | `project_sprint_state.md` |

---

## Stories

| # | Story | Effort | Notes |
|---|---|---|---|
| S16.1 | Sprint plan + repo scaffold (Vite + React + TS + Tailwind + Wrangler) | ½ hr | This file + initial `qariah-ops-console` commit |
| S16.2 | SPA shell — routes, layout, design system from the mock | 1 hr | React Router; Tailwind palette from `/tmp/qariah-ops-console-mock.html` |
| S16.3 | CF Pages Functions shell + Access JWT verification + dev fallback | 1 hr | Reads `Cf-Access-Authenticated-User-Email` in prod; `OPS_DEV_USER` env in `wrangler dev` |
| S16.4 | R2 catalog helpers: ETag-OCC fetch+mutate+put, version bump, audit append | 1 hr | Three helper modules; reused by every write endpoint |
| S16.5 | Reciter CRUD: GET list / GET detail / POST create / PATCH update + UI | 2 hr | All ETag-gated; UI lifted from mock |
| S16.6 | Canonical rewayat picker (**new this sprint**) | ½ hr | `data/rewayat.ts` with 20 standard narrations + 8 translation languages; dropdown in edit UI; locks down free-text deviations |
| S16.7 | Photo upload — single presigned PUT, magic-byte client-side validation | ½ hr | PNG/JPEG/WebP only |
| S16.8 | Audio upload — single + **bulk (new this sprint)** with multipart presigned URLs | 3 hr | 4-way parallel parts per file, 3 files concurrent; auto-detect surah# from filename; drag-drop folder; per-file resume on retry |
| S16.9 | Delete: recitation (DELETE R2 object + rewaya URL refresh); reciter hard-delete (typed-confirm modal) | 1 hr | Both bump catalog version + audit |
| S16.10 | Audit log GET endpoint + UI | ½ hr | Tail-last-200; download-full button |
| S16.11 | One-shot QF api-v3 re-import button + diff preview | 1 hr | Lifted from `scripts/generate-catalog.mjs` |
| S16.12 | README + deploy guide + `.dev.vars.example` + `wrangler.toml` | ½ hr | CF Pages connect-to-GitHub flow; Access policy setup |
| S16.13 | Mock refresh — bulk upload UI + rewaya picker | ½ hr | Update `/tmp/qariah-ops-console-mock.html` to match real build |
| S16.14 | RFC-009 upstream PR (combined doc+code) + app-side polling staged for qariah-v2 | 1 hr | Doc in qariah-v2/planning/ already drafted; create Bayaan branch with code; stage qariah-v2 branch with poll wiring |
| S16.15 | Retro + CLAUDE.md + memory update + create + push GitHub repo | ½ hr | `omar-zarka/qariah-ops-console` (private) |
| **Total** | | **~14 hr** | Compressed into one session |

---

## Build sequence (technical)

```
1. Scaffold              → S16.1
2. Pipes (Functions + R2 + auth)
   ├─ S16.3 Functions shell + Access
   └─ S16.4 catalog helpers
3. UI shell              → S16.2
4. Read-only flow        → S16.5 (list + detail GET)
5. Write flow            → S16.5 (POST + PATCH) + S16.6 (rewaya picker)
6. File uploads          → S16.7 (photo) + S16.8 (audio + bulk)
7. Destructive ops       → S16.9
8. Observability         → S16.10 (audit UI)
9. Migration in          → S16.11 (api-v3 import)
10. Polish + ship        → S16.12 (README) + S16.13 (mock refresh)
11. App integration      → S16.14 (RFC + qariah-v2 PR-ready)
12. Close                → S16.15
```

## Endpoint inventory

```
GET    /api/me                                — { email } from Access JWT (debug)
GET    /api/reciters                          — { reciters: [], etag }
GET    /api/reciters/:slug                    — { reciter, etag }
POST   /api/reciters                          — body: Reciter; returns 201 + new etag
PATCH  /api/reciters/:slug                    — body: Partial<Reciter>; If-Match required
DELETE /api/reciters/:slug                    — typed-confirm header X-Confirm-Slug; If-Match required
POST   /api/reciters/:slug/photo/upload-url   — returns presigned PUT URL + final URL
POST   /api/reciters/:slug/photo/commit       — rewrites catalog image_url
POST   /api/reciters/:slug/audio/upload-init  — body: { rewaya_id, surah, size }; returns presigned multipart parts
POST   /api/reciters/:slug/audio/upload-complete — body: { rewaya_id, surah, parts: [{n, etag}] }
DELETE /api/reciters/:slug/audio/:rewayaId/:surah — single recitation; If-Match required
GET    /api/audit?limit=200                   — recent audit entries
POST   /api/import-v3                         — body: { v3_ids: [] }; returns diff preview
POST   /api/import-v3/apply                   — body: { diff }; applies; If-Match required
GET    /catalog-version.json                  — public, no auth — for app cold-start poll
```

## Out of scope for v1

- Role-based access control (any authenticated user = admin)
- Server-side audio transcode (MP3 only, magic-byte rejection at upload)
- Catalog rollback UI (audit log + manual R2 PUT covers it for now)
- App-side polling deployment (code staged, not merged this sprint)
- Multi-tenant ops UI (single-tenant Qariah only)

## Risks

1. **R2 multipart presigned URL signing.** No precedent in Cloudflare's own docs for our exact case (browser-side R2 multipart). Mitigation: use `aws4fetch` lib (tiny, Workers-native) + R2's S3-compat endpoint.
2. **Bulk upload memory pressure.** 114 surahs × 5MB-ish each = ~570 MB if loaded all at once. Mitigation: hard cap 3 concurrent files × 4 concurrent parts; rest of files queue stays as `File` refs, no preload.
3. **ETag-OCC under bulk upload churn.** Bulk upload triggers many small catalog edits (one per file completion). Mitigation: bulk-upload-complete bundles all rewrites into a single Function call with one ETag check.
4. **`wrangler pages dev` ergonomics.** First-time wrangler R2 binding setup has sharp edges. Mitigation: README walks through it; `.dev.vars.example` ships with sane defaults.

## Definition of done

- `npm run dev` (wrangler pages dev) runs locally with R2 bindings.
- `npm run build` produces a deployable `dist/` + `functions/`.
- All endpoints implemented with real code (no stubs).
- Bulk upload of 10+ MP3s works end-to-end against a local R2 bucket.
- README covers: repo clone → Cloudflare account setup → Access policy → first deploy.
- RFC-009 doc finalized; Bayaan-side code branch exists (PR can be opened by user).
- Qariah-v2 app-side polling code staged on a branch.
- `omar-zarka/qariah-ops-console` repo created + pushed.
- Sprint 16 retro + CLAUDE.md update + memory landed.
