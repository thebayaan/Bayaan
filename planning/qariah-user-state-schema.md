# Qariah User-State Schema — Canonical Reference

**Single source of truth for the shape of Qariah user state across the v1 → v2 migration and the in-app Export / Import flow.**

The Zod schema implementation lives at `services/userState/schema.ts` (`QariahUserStateV1Schema`). This document describes the design — read this for context; read the schema file for exact fields.

> **Sprint 15 update (S15.4): D2 Cloudflare Worker plan formally retired.** See `planning/d2-worker-retirement-decision.md` for the full decision record. The `'v2-server'` source enum value is preserved for schema forward-compat but is not produced by any current code path. The `migrations/v1/by-legacy-id/` mirror keys (Option α) remain in R2 as no-op artifacts — fine to leave; cost is negligible. Identity-model section below preserves the historical D2 design notes for future reference only.

---

## Versioning

- `schemaVersion: 1` — the current shape.
- Bump `schemaVersion` only on **breaking field-shape changes**. Adding optional fields does NOT bump.
- Importers maintain a bring-forward migration for every prior version. A `v2` schema would ship with a `migrateV1ToV2()` function that the importer calls on `schemaVersion === 1` payloads.

## Provenance — the `source` field

```
source: 'v1-extractor' | 'v2-export' | 'v2-server'
```

- `v1-extractor` — written by `scripts/extract-v1-migration.ts` from prod api-v2 MongoDB. Sprint 11.
- `v2-export` — written by Settings → Your Data → Export. Sprint 11.
- `v2-server` — **retired Sprint 15 (S15.4)**. Was reserved for the D2 Cloudflare Worker; the Worker plan is no longer on the roadmap. The enum value stays for schema forward-compat (importers continue to accept payloads tagged with it from any pre-Sprint-15 server stub) but no current writer produces it.

The merge logic in `v1Restore.ts → mergeV1IntoLocalStores()` treats all three identically — `source` is for telemetry + tooling, not for runtime branching.

## Identity model

Sprint 11 keys all R2 keys by `sha256(normalize(email))` where `normalize = trim + lowercase`. The email is:
- For QF users: returned by QF's `/userinfo` endpoint (Hydra OIDC userinfo).
- For api-v2 users: stored in the `users.email` field (whatever the original provider populated).

Sprint 11 also writes a secondary `migrations/v1/by-legacy-id/{User._id}.json` mirror that was originally reserved for the D2 email-OTP-verified lookup endpoint (Option α). With D2 retired (S15.4) these mirror keys are dead artifacts — they continue to exist in the R2 bucket but no code reads them. Safe to leave (negligible storage cost) or delete in a future cleanup pass.

**Historical D2 design notes (preserved for reference only):** D2 would have switched to keying by the Qariah JWT `sub` claim once it issued server state under that identity. With D2 retired, no JWT-keyed identity layer exists today — local state is the durable answer; Export/Import is the cross-device path.

## Field-by-field

```ts
{
  schemaVersion: 1,
  exportedAt: string,        // ISO8601 — when this payload was written
  appVersion: string,        // e.g. '3.2.0+873' (v1-extractor uses '')
  source: 'v1-extractor' | 'v2-export' | 'v2-server',

  favorites: {
    reciters: FavoriteReciter[],
    surahs: FavoriteSurah[],
    recitations: FavoriteRecitation[],
  },

  lastPlayed: LastPlayed | null,
  preferences: Preferences,
  recentlyPlayed: RecentlyPlayedItem[],  // max 20
}
```

### FavoriteReciter

```ts
{
  legacyId: string,           // api-v2 User._id (24-hex Mongo ObjectId). Empty for v2-native.
  slug: string | null,        // v2 catalog slug, e.g. 'maryam-amir'. Null if no v2 catalog match.
  name: string,                // Reciter display name at favorite time (denormalized).
  addedAt: string,             // ISO8601.
}
```

**Merge key:** `slug`. If `slug` is null, the entry is skipped at restore time (the reciter doesn't exist in the v2 catalog).

**Why `legacyId`?** Backwards compatibility — if a future migration imports api-v2 favorites by `_id`, this field anchors them. For Sprint 11 restore it's unused.

### FavoriteSurah

```ts
{
  surahNumber: number,    // 1..114
  addedAt: string,
}
```

**No v2 UI in Sprint 11.** Stored in the `@qariah:v1FavoriteSurahs` AsyncStorage sidecar key — preserves the data for a future surah-favorites UI.

### FavoriteRecitation

```ts
{
  legacyId: string,
  legacyReciterId: string,
  reciterSlug: string | null,
  reciterName: string,              // Denormalized.
  surahNumber: number | null,       // 1..114; some legacy data has null — caller filters.
  surahName: string,                // Denormalized, e.g. 'Al-Mulk'.
  rewayah: string,                  // e.g. "Hafs A'n Assem".
  addedAt: string,
}
```

**Merge key:** `(reciterSlug, surahNumber, rewayah-name-lookup-on-reciter)`. Maps to `useLovedStore.toggleLoved(reciterId, surahId, rewayatId)`. Skipped if any of the three lookups fail (no slug match, null surahNumber, no rewayah match in the v2 catalog).

### LastPlayed

```ts
{
  reciterSlug: string,
  reciterName: string,
  surahNumber: number,    // 1..114
  rewayah: string,
  positionMs: number,
  playedAt: string,
}
```

**Not populated by `v1-extractor`** (v1 data didn't have a clean last-played concept; the extractor leaves `lastPlayed: null`). Populated by `v2-export` from `useRecentlyPlayedStore.recentTracks[0]`. Future D2 Worker populates from server state.

### RecentlyPlayedItem

```ts
{
  reciterSlug: string,
  reciterName: string,
  surahNumber: number,    // 1..114
  rewayah: string,
  playedAt: string,
}
```

Capped at 20 entries (schema-enforced).

### Preferences

```ts
{
  theme?: 'auto' | 'light' | 'dark',
  defaultReciterSlug?: string,
  defaultRewayah?: string,
}
```

Open for additive growth — all fields optional. v1 had no comparable concept; the extractor writes `{}`.

---

## Sample payloads

### v1-extractor output (real user, 5 favorites)

```json
{
  "schemaVersion": 1,
  "exportedAt": "2026-05-12T13:32:34.290Z",
  "appVersion": "",
  "source": "v1-extractor",
  "favorites": {
    "reciters": [
      {"legacyId": "...", "slug": "maryam-amir", "name": "Maryam Amir", "addedAt": "2022-09-01T..."},
      {"legacyId": "...", "slug": "zaynab-talha", "name": "Zaynab Talha", "addedAt": "2022-10-15T..."}
    ],
    "surahs": [{"surahNumber": 36, "addedAt": "2023-01-01T..."}],
    "recitations": [
      {
        "legacyId": "...",
        "legacyReciterId": "...",
        "reciterSlug": "maryam-amir",
        "reciterName": "Maryam Amir",
        "surahNumber": 67,
        "surahName": "Al-Mulk",
        "rewayah": "Hafs A'n Assem",
        "addedAt": "2023-02-14T..."
      }
    ]
  },
  "lastPlayed": null,
  "preferences": {},
  "recentlyPlayed": []
}
```

### v2-export output

Same shape, `source: 'v2-export'`, `appVersion` set to the running version, `lastPlayed` populated from `useRecentlyPlayedStore` head if a valid (reciter, surah, rewayah) tuple is available, `recentlyPlayed` up to 20 items, `preferences` derived from the user's selected theme / default reciter.

---

## Read paths

| Caller | Role |
|---|---|
| `scripts/extract-v1-migration.ts` | Writes (1,573 R2 keys) |
| `scripts/verify-v1-migration.ts` | Reads (sample-validates 30 R2 keys per run) |
| `services/userState/v1Restore.ts` → `checkForV1Restore()` | Reads (one R2 key per sign-in) |
| `services/userState/v1Restore.ts` → `mergeV1IntoLocalStores()` | Reads + merges into zustand |
| `services/userState/exportImport.ts` → `buildExportState()` | Writes (one JSON to share sheet) |
| `services/userState/exportImport.ts` → `pickAndValidateImport()` | Reads (validates picked file) |
| ~~Sprint 12+ D2 Cloudflare Worker~~ | ~~Reads + writes (server-side state)~~ — **RETIRED Sprint 15 (S15.4)**, see `planning/d2-worker-retirement-decision.md` |

All read paths validate via `QariahUserStateV1Schema.safeParse()` — never trust an unvalidated payload, including ones we wrote ourselves.

---

## Versioning roadmap

- **v1 (Sprint 11):** current shape. Production.
- **v2 (TBD):** likely additions:
  - `bookmarks` — ayah-level bookmarks (when v2 ships the UI).
  - `playlists` — user-curated recitation playlists (when v2 ships the UI).
  - `searchHistory` — recent search queries (probably stays local-only — privacy).
  - `download_state` — explicit list of downloaded reciter+rewayat pairs (currently inferred from disk).

When a v2 ships, the migration function takes a v1 payload and returns a v2 payload, filling defaults for new fields. The migration is one-way — server state is canonical, and rolling back to v1 means accepting data loss for fields v1 doesn't carry.

---

## See also

- `services/userState/schema.ts` — implementation.
- `planning/sprint-11-investigation.md` — design study.
- `planning/sprint-11-plan.md` — Sprint 11 plan.
- `planning/retro-sprint-11.md` — what we learned.
- `planning/sprint-11-concierge-list.md` — manual restore path for non-QF users.
