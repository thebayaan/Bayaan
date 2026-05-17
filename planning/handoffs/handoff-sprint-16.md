# Sprint 16 — Handoff

**Closed:** 2026-05-15
**Sprint goal:** Ship `qariah-ops-console` v1 — ops team self-service for reciter + recitation lifecycle. Decouple catalog publishing from app builds.
**Repo:** `omar-zarka/qariah-ops-console` (private, new this sprint)
**Worktree:** N/A — standalone repo at `~/claude/qariah-ops-console`

---

## What shipped (one-line summary)

A fully-implemented Cloudflare-Pages-Functions + R2 ops console with: reciter CRUD, canonical rewayat picker, photo upload, single + **bulk** audio upload (drag-folder, auto-detect surah, 3×4 parallelism), **archive (not hard-delete)** for reciters with active/archived tabs, audit log, and QF api-v3 re-import. Plus a **separate snapshot Worker** for nightly catalog/audit rotating backups (daily 8d / weekly 35d / monthly 366d) and a **one-shot R2 setup script** (versioning, lifecycle, CORS). Production build clean (278 KB JS / 83 KB gzip). README is the deploy runbook.

---

## Files of note

```
~/claude/qariah-ops-console/
├── README.md                    — deploy guide, troubleshooting, data shape
├── wrangler.toml + .dev.vars.example
├── scripts/setup-r2.sh          — one-shot R2 setup (versioning + lifecycle + CORS)
├── snapshot-worker/             — separate CF Worker, daily 03:00 UTC cron
│   ├── wrangler.toml            — cron + R2 bindings to qariah-audio + qariah-backups
│   ├── src/index.ts             — copies catalog/version/audit nightly with tier rotation
│   └── package.json + tsconfig.json
├── shared/
│   ├── types.ts                 — Zod-validated Reciter (with archived_at), Rewaya, AuditEntry
│   ├── rewayat.ts               — 20 canonical narrations + 10 translation langs
│   └── surahs.ts                — surah index + detectSurahFromFilename()
├── functions/
│   ├── _middleware.ts           — Cloudflare Access JWT verify + dev fallback
│   ├── _lib/
│   │   ├── catalog.ts           — mutateCatalog() — writes live + history/v{N} + version + audit
│   │   ├── audit.ts             — append-only NDJSON
│   │   └── r2-presign.ts        — multipart presigned URLs via aws4fetch
│   └── api/
│       ├── me.ts, audit.ts, rewayat.ts
│       ├── import-v3.ts + import-v3/apply.ts
│       └── reciters/
│           ├── index.ts ([list, create])
│           ├── [slug].ts ([get, patch, hard-delete escape hatch])
│           └── [slug]/
│               ├── archive.ts + unarchive.ts     ← NEW (S16.16)
│               ├── photo/{upload-url, commit}.ts
│               └── audio/
│                   ├── upload-init.ts + upload-complete.ts
│                   ├── bulk-commit.ts
│                   └── [rewayaId]/[surah].ts (DELETE)
└── src/
    ├── App.tsx + main.tsx + index.css
    ├── lib/{api, upload, format}.ts
    ├── components/{Layout, Toast, RewayaPicker, BulkUploadModal, ArchiveReciterModal}.tsx
    └── pages/{RecitersList (with Active/Archived tabs), ReciterEdit, AuditLog, ImportV3}.tsx
```

Plus in qariah-v2:

```
planning/
├── sprint-16-plan.md            — what we set out to do
├── adr-qariah-0004-ops-console.md — architecture decision
├── rfc-009-catalog-version-endpoint.md — upstream Bayaan draft
├── retro-sprint-16.md           — durable record
└── handoffs/handoff-sprint-16.md — this file

planning/staged/catalogVersionPoll.ts — STAGED (drop into services/ when ready to ship)
```

---

## Bootstrap for next session

```bash
# Open the console repo
cd ~/claude/qariah-ops-console
npm run dev                                   # SPA-only, vite :5173
# OR
cp .dev.vars.example .dev.vars && $EDITOR .dev.vars
npm run dev:full                              # wrangler + Functions + R2 binding

# Check the build
npm run typecheck                             # tsc --noEmit
npm run build                                 # full prod bundle into dist/

# View the mock
open /tmp/qariah-ops-console-mock.html

# Check qariah-v2 upstream state
cd ~/claude/qariah-v2 && git fetch upstream && git log --oneline qariah-main..upstream/develop | head
```

---

## Next-session decisions / actions waiting

**Already deployed end-of-sprint:**

- ✅ R2 bucket `qariah-backups` created.
- ✅ Lifecycle on `qariah-backups`: 5 rules (daily 8d / weekly 35d / monthly 366d / **tombstones 30d** / **monthly-audio 100d**).
- ✅ Lifecycle on `qariah-audio`: `abort-orphaned-multipart-uploads` (7d).
- ✅ CORS on `qariah-audio` for browser-direct uploads from `ops.qariah.app` + `*.pages.dev` + localhost.
- ✅ Snapshot Worker `qariah-ops-snapshot` deployed at `https://qariah-ops-snapshot.qariahapp.workers.dev`.
- ✅ Two crons registered: `0 3 * * *` (daily catalog) + `*/5 * 1 * *` (monthly audio mirror, day 1 only).
- ✅ Worker secrets `R2_ACCESS_KEY_ID` + `R2_SECRET_ACCESS_KEY` set.
- ✅ First snapshot already in `qariah-backups/daily/2026-05-16/catalog-v1.json`.
- ✅ First monthly-audio batch tested end-to-end: 35 files copied via S3 CopyObject, ~177 MB, state persisted at `state/monthly-audio/2026-05.json`.

**Still pending (estimated 10 min total):**

```bash
# 1) Object versioning on qariah-audio — manual dashboard step
#    R2's S3 API doesn't expose PutBucketVersioning + CF native API has no
#    /versioning subroute. Dashboard-only on the current account, BUT:
#    the PDF audit (planning/qariah-audio-r2-settings-pdf-audit-2026-05-16) confirmed
#    "Object Versioning" section doesn't appear at all in the current dashboard
#    for this account. May not be enabled in this account's plan tier.
#    Pragmatic answer: rely on tombstones (S16.20) + monthly mirror (S16.21)
#    instead. No-action required.

# 2) Connect to CF Pages (one-time dashboard work)
#    Dashboard → Pages → Create project → Connect to Git → omar-zarka/qariah-ops-console
#    Build cmd: npm run build · Output: dist
#    Bindings: ASSETS_R2 → qariah-audio AND BACKUPS_R2 → qariah-backups (both!)
#    Add env vars + secrets per README (R2_ACCESS_KEY_ID, etc.)

# 3) Cloudflare Access policy in front of the Pages project
#    Dashboard → Zero Trust → Access → Applications → Add → Self-hosted
#    Hostname: ops.qariah.app (or *.pages.dev URL CF auto-issues)
#    Identity provider: Google · Policy: emails @qariah.app or @qariah.org

# 4) First real e2e
#    Open ops.qariah.app, sign in via Google, add a test reciter,
#    archive it, delete one recitation, verify the surah file lands in
#    qariah-backups/tombstones/2026-MM-DD/reciters/<slug>/<rewaya>/NNN.mp3,
#    then verify audit log shows it.
```

**Carry over to Sprint 17:**

1. **Open RFC-009 upstream.** Branch in `~/claude/Bayaan` not yet staged. Combined doc+code PR. Doc finalized at `qariah-v2/planning/rfc-009-catalog-version-endpoint.md` (now includes the `url` field for versioned snapshots).
2. **Land app-side polling.** `planning/staged/catalogVersionPoll.ts` is updated to prefer `body.url` (versioned snapshot) over the live catalog URL. Drop into `services/` when ready — Qariah-only first or after Bayaan accepts.
3. **Restore-from-snapshot UI** (v1.5) — currently restore is `wrangler r2 object cp daily/.../catalog-v1.json catalog/catalog-v1.json`. Worth a UI.

---

## Carry-overs from Sprint 15 (still open)

- 5 Qariah-authored upstream PRs awaiting Osman review (#245, #251, #255, #260, #261). Recommended grouped-comment ping on Sprint 17 kickoff.
- 10 dead `qariah*Row` flag cleanup (TECH_DEBT #65, ~30 min).
- TECH_DEBT #64 Elizaveta surah 114 ffmpeg transcode (~½ hr).
- TECH_DEBT #60 SVG country silhouettes (~1-2 hr).
- TECH_DEBT #53 QF public OAuth client (external coordination).

---

## Standing rules added this sprint

1. `if (!state) return …` narrows in JSX but **not** in closures — capture into a `const x: T = state;` after the guard.
2. Catalog writes follow strict order: `catalog-v1.json` → `catalog-version.json` → `audit-log.ndjson`. Never invert.
3. Canonical lists (rewayat, country codes, etc.) live server-side at `/api/<list>` — not bundled in the SPA.
4. Bulk operations defer per-item catalog writes via `bulk: true` flag; final `bulk-commit` endpoint does one mutation for the batch.

---

## Notable design decisions (full detail in ADR-0004)

- **Catalog ownership shifted.** `catalog.json` is now the source of truth; `scripts/generate-catalog.mjs` regen retired as a recurring job — repositioned as a one-shot importer behind the dashboard's "Import from QF" button.
- **No `is_active` field.** User explicitly dropped. Hard-delete only — absence from the catalog is the disable semantic.
- **Combined doc+code RFC-009.** User picked this over doc-only-first since the RFC is shaped like RFC-007 (small config field + small service module).
- **Canonical rewayat list** (`shared/rewayat.ts`): added at user request, closes Sprint 14's rewayat-drift risk by disabling free-text entry.

---

## Sprint 16 ↔ retro cross-ref

Full retro at `planning/retro-sprint-16.md`. This handoff is the resumable snapshot; the retro is the durable record.
