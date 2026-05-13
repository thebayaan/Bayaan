# Sprint 11 — Investigation: user data migration (v1 → v2) + backup story

**Date:** 2026-05-11
**Status:** Investigation / design — not yet committed. Sprint 11 plan (`planning/sprint-11-plan.md`) is currently a draft; this doc evaluates whether to proceed, with what scope, and via which architecture.
**Audience:** decision review before kickoff.

---

## TL;DR

After auditing **api-v2** (NestJS+MongoDB backend at `~/claude/quran-core-archived-sprint-10/api-v2/`) and **v1 Flutter app** (`~/claude/quran-core-archived-sprint-10/Qariah-mobile-app/`):

1. **api-v2 user-state surface is leaner than we assumed.** It has favorites (polymorphic, server-side) and proxies QF user-data. It has **no preferences endpoint, no reading-sessions endpoint, no last-played model.** Wiring v2 against api-v2 means **server-side work to fill those gaps**, not just client refactoring.
2. **v1 → v2 identity migration is harder than expected.** v1 users signed in via Apple/Google/Facebook/TikTok (`/auth/local/social`); v2 uses QF exclusively (`/auth/local/quran`). The same human's v1 and v2 sign-ins produce **different MongoDB User documents**. Linking them requires email reconciliation OR an in-v1 "upgrade" path OR accepting that v1 favorites are lost.
3. **Recommended architecture:** add a single `client_state` blob endpoint to api-v2 (`GET/PUT /user/client-state`) for the gap features (preferences + last-played + per-reciter favorites). Keep the existing `Favourite` collection for the entity-style favorites. Layer a thin **R2 mirror** (`POST /backup/snapshot`, `GET /backup/latest`) that writes/reads `users/{userId}/latest.json` on the existing R2 bucket using Qariah-JWT auth. Use the **same JSON schema** for in-app export/import. One contract everywhere.
4. **Sprint 11 scope is feasible but tight (~7–8 days).** Two viable shapes — full migration (Recommended) or backup-only (off-ramp if api-v2 changes are blocked).

---

## What we now know (verified findings)

### api-v2 (NestJS 10 + Mongoose 8 + MongoDB)

**Entry:** `api-v2/apps/app/src/main.ts`. Tech stack: NestJS, MongoDB via Mongoose, passport-http-bearer JWT, axios for QF proxy, deployed via k8s on DigitalOcean.

**Auth (`/auth/local/*`):**

```
POST /auth/local/quran                  body: { token? } OR { code, codeVerifier, nonce? }
                                        returns: { token: <Qariah JWT>, user: UserResponseDto }
POST /auth/local/quran/refresh          Authorization: Bearer <expired Qariah JWT>
                                        returns: { token: <new JWT>, user: UserResponseDto }
POST /auth/local/quran/logout           Authorization: Bearer <Qariah JWT>
                                        returns: { logoutUrl }
POST /auth/local/social                 body: SocialLoginDto (Apple/Google/FB/TikTok — v1 legacy)
                                        returns: { token, user }
```

**Qariah JWT payload** (`api-v2/libs/base-api/src/constants/jwt-token.ts`):
```typescript
{ id: string, email: string, locale: string, roles: string[], iat, exp, uid: string }
```

**Auth header on requests:** `Authorization: Bearer <jwt>`. Default expiry: 24h.

**Favorites (`/favourites`):** polymorphic. `Favourite` schema:

```typescript
{ user: ObjectId, type: FavouriteType, data: any, createdAt, updatedAt }
// FavouriteType: 'UsersEntity' | 'SurahEntity' | 'RecitationsEntity' | 'MushafEntity'
// data is DENORMALIZED — full embedded copy of the favorited entity
```

Endpoints: `POST /favourites`, `GET /favourites?userId&limit&page`, `DELETE /favourites/:id`. Uniqueness enforced on `(user, type, data._id)` — duplicate add returns `400`.

**Gaps in api-v2 (verified by grep — no model exists for any of these):**

| Concept | Status | Notes |
|---|---|---|
| Preferences (theme, default reciter, default rewayah) | ❌ Missing | No model, no endpoint |
| Reading sessions / last-played track | ❌ Missing | Only public `recitation.play_count` (not user-specific) |
| Per-reciter favorite surahs | ⚠️ Workaround | Can use `type=RecitationsEntity` (which IS reciter×surah×narration) but UX may want reciter+surah without binding to a specific narration |
| User profile fields | ✅ Present | name, email, image, country, social_media_type, qf_* tokens |
| QF proxy (reflections, etc.) | ✅ Present | `/qf/user/:path(*)` attaches stored `qf_access_token` server-side |

**No existing backup/snapshot mechanism in api-v2.** No cron jobs, no S3 export, no scheduled tasks. (MongoDB backup is presumably handled at infra layer by managed-MongoDB snapshots — out of api-v2's code.)

### v1 Flutter app (`Qariah-mobile-app/`)

**Tech:** Flutter 2.16, BLoC, Dio, **SharedPreferences only** (no Hive, no SQLite, no schema versioning).

**SharedPreferences keys with user data:**

| Key | Shape | Notes |
|---|---|---|
| `favorites` | `[{type, data}, ...]` — JSON array of polymorphic favorites | UsersEntity / SurahEntity / RecitationsEntity. Denormalized: `data` is the full embedded object. |
| `player_settings` | `{bgVideo: bool, textMode: int, repeat: bool}` | Tiny v1-specific UI settings; **no theme, no default reciter, no default rewayah** |
| `social_media_login` | `SocialLoginEntity` JSON | Current OAuth session: `{userName, firstName, lastName, email, openId, avatarURL, authToken, socialMediaAccountType: 'Apple'|'Google'|'FB'|'Tiktok', qariahUserID}` |
| `jwt_token` | Qariah JWT (Bearer) | Same JWT format as api-v2 emits today |
| Onboarding flags | `pin_code`, `first_time_to_open_app`, etc. | Not migration-relevant |

**No playback resume / last-played state stored locally OR remotely.** v2's "resume where you left off" is new.

**Identity mismatch:** v1's `qariahUserID` is a MongoDB User document with `social_media_type ∈ {Apple, Google, FB, Tiktok}`. v2's QF sign-in produces a User document with `social_media_type='quran'`. Even when both share the same `email`, they're different documents unless we explicitly merge.

### v1 PRD (in `backup/Qariah-PRD-v0.4-backup.md`, dated 2026-03-28)

Confirmed v2 strategy from before this fork: "**Quran Foundation OAuth exclusively** — drop Apple/Google/FB/TikTok." The PRD acknowledges the auth-method change is breaking and lists v1 user migration as an open item.

### `backup/` directory

It's not a database dump or user data export — it's a **product-design snapshot folder** containing the PRD-v0.4 + three iPhone screenshots from 2026-03-28. **No actual user data to migrate from here.**

---

## Design decisions (with options + pros/cons)

### Decision 1 — How to reconcile v1 identity (Apple/Google/FB/TikTok) with v2 identity (QF)

#### Option A — Email reconciliation, server-side, on first QF sign-in

On `POST /auth/local/quran` success: after creating/finding the QF user, query for legacy User documents matching `email` with `social_media_type ∈ {Apple, Google, FB, Tiktok}`. If exactly one match, merge its `Favourite[]` into the QF user's account and mark the legacy User as `merged_into: <qfUserId>`. Idempotent — second sign-in is a no-op.

- **Pros:** transparent to user; works at scale; no v1 app updates needed.
- **Cons:** Apple's "hide my email" produces relay addresses (`xyz@privaterelay.appleid.com`) that won't match QF. Estimated coverage: 70–90% of v1 users depending on auth-method mix. Ambiguity if a legacy email has multiple social accounts.
- **Risk:** silent data corruption if email collisions exist (multiple legacy accounts share an email).

#### Option B — In-v1 "Upgrade to v2" flow

Ship one final v1 release that adds a button "Upgrade to v2 — sign into Quran Foundation." Tap → in-v1 QF OAuth → v1 sends `{ qariahUserID, qfUserId }` to api-v2's new `/auth/link-v1` endpoint → api-v2 merges favorites.

- **Pros:** explicit user consent; works regardless of email matching; bulletproof against ambiguity.
- **Cons:** **requires shipping a v1 Flutter release** (App Store + Play Store review on a deprecated codebase); users who never update v1 are lost; significant scope.
- **Risk:** depends on v1 Flutter codebase still being buildable + signable. Unverified whether v1 dev environment is still functional.

#### Option C — Accept loss; provide manual import path

When v1 user upgrades to v2 and signs in, they see **no favorites restored**. We provide a "Got data from Qariah v1? Import here" Settings entry that accepts a JSON file. v1 users with screenshots/memory of their favorites manually rebuild. We may offer concierge support for high-engagement users on request.

- **Pros:** zero server work; ship Sprint 11 fastest.
- **Cons:** real users lose real data; reputational risk; we burn the upgrade as a churn event.
- **Risk:** community backlash.

#### Recommendation: **Option A + Option C as fallback** (NOT Option B)

- Option A handles the common path (most v1 users have real email addresses, esp. those who chose Quran-Foundation-tier-engaged auth providers).
- Option C catches the Apple-hide-my-email tail.
- Option B is too expensive — shipping a v1 Flutter release we'd otherwise never touch is a 1–2 week diversion.

**Server-side change required:** ~50 LOC in `app-auth.service.ts.quranLogin()` to do the email lookup + merge. Idempotency flag on the legacy User document.

---

### Decision 2 — How to fill the api-v2 gaps (preferences, last-played, per-reciter favorites)

#### Option α — Add concrete endpoints + Mongoose models per concept

- `/preferences` (GET/PUT — Preference collection: `{user, key, value}`)
- `/reading-sessions` (POST — new collection: `{user, reciter, surah, rewayah, positionMs, playedAt}`)
- Per-reciter-surah favorites: extend Favourite enum with `ReciterSurahEntity` or shoehorn into `RecitationsEntity`.

- **Pros:** typed schemas; queryable per-field; matches Bayaan inheritance patterns.
- **Cons:** 3 new modules in api-v2 (controller + service + repository + schemas + DTOs each). ~600 LOC of server work. Each schema change is a future migration ceremony.
- **Effort:** 2–3 server-side days.

#### Option β — Single `client_state` blob endpoint

Add **one** endpoint `/user/client-state` (GET + PUT). Stores a single JSON blob keyed by user. The blob's internal shape is **client-defined** and **schema-versioned client-side**.

```typescript
// User schema extension:
{ ...existing fields,
  client_state: { v: number, data: any, updatedAt: Date } }

// Endpoints:
GET  /user/client-state    Authorization: Bearer
  → { v: number, data: {}, updatedAt: ISO8601 }
PUT  /user/client-state    Authorization: Bearer
                           body: { v: number, data: any }
  → { v: number, data: {}, updatedAt: ISO8601 }
```

- **Pros:** **15 LOC of server work.** Client owns the schema entirely; new fields ship with client release, no backend coordination. Mirrors how zustand-persist already works locally.
- **Cons:** unqueryable server-side (can't aggregate "users with theme=dark"); concurrent writes from two devices clobber; no server-side validation.
- **Mitigations:** use HTTP `If-Match` / `If-Unmodified-Since` (or a version number) for optimistic concurrency. Server validates only `{v, data}` shape, not contents. Analytics don't need user state server-side anyway (we have PostHog).
- **Effort:** half a server-side day (one controller, one Mongoose schema extension, optimistic-concurrency check).

#### Option γ — Hybrid (favorites stay as Favourite collection; gaps go in client_state blob)

Keep `/favourites` for the polymorphic reciter/surah/recitation favorites (no change). Use `client_state` blob for **only** preferences + last-played. v2 client treats `Favourite[]` and `client_state` as two stores with one local cache layer.

- **Pros:** preserves api-v2's existing favorite UX (which v1 was already using); minimizes change to a working endpoint; smaller blob (≤ 1 KB per user). Server-side queryability preserved for the high-value query ("who favorited this reciter").
- **Cons:** two stores to sync. Migration shim has to merge from two sources.

#### Recommendation: **Option γ (Hybrid)**

- Server work is still small (~half day).
- Preserves the favorite query patterns api-v2 already supports.
- Keeps the blob small (≤ 1 KB typical) — preferences are ~5 fields, last-played is ~5 fields.
- Per-reciter-surah favorite question: defer. v2 today doesn't have this UX. If v2 adds it later, ship a new Favourite type then.

---

### Decision 3 — Where the backup lives, and how it's triggered

#### Option R2-A — Client uploads directly to R2 via api-v2 signed URL

Client → `POST /backup/sign` (auth: Qariah JWT) → api-v2 returns `{ uploadUrl, downloadUrl }` (presigned). Client PUTs JSON to R2 directly. Restore: client → `GET /backup/sign?op=download` → presigned GET → client fetches.

- **Pros:** api-v2 doesn't touch the blob bytes (cheap). Standard S3 signed-URL pattern.
- **Cons:** client must handle network upload; presigned URLs have 1-hour-ish lifetimes; bucket policy needs care to prevent cross-user access; size limit enforcement is harder.

#### Option R2-B — api-v2 mirrors `client_state` to R2 on every PUT

Every successful `PUT /user/client-state` triggers an async R2 write to `users/{userId}/latest.json`. Restore: `GET /backup/latest` → api-v2 fetches from R2 and returns. Export: same endpoint.

- **Pros:** server is the source of truth; client never sees R2 directly. Single endpoint surface. Naturally idempotent. Easy to add scheduled snapshots later (cron writes `users/{userId}/{date}.json`).
- **Cons:** async R2 write can fail silently (need retry queue or just-accept-eventually-consistent); one R2 write per state mutation = potentially noisy.

#### Option R2-C — Scheduled nightly snapshots (cron)

api-v2 cron job runs nightly, dumps every user's `{ favorites, client_state }` to R2 keyed by `users/{userId}/{YYYY-MM-DD}.json`. Optional retention: keep last 30 days.

- **Pros:** zero per-mutation cost; simple ops; supports point-in-time recovery.
- **Cons:** not real-time (24h data loss window on disaster); doesn't help v1→v2 migration; cron infrastructure to add.

#### Option R2-D — User-triggered explicit export only (no server-side automation)

Settings → "Export my data" → client calls `GET /backup/export` → api-v2 returns a JSON-of-everything → client saves via `expo-sharing`. No R2 writes at all; the user is the sole holder of their backup.

- **Pros:** zero R2 cost; zero ops; ultimate user control.
- **Cons:** "doesn't become an issue in the future" claim is weaker — relies on users having actually exported.

#### Recommendation: **Option R2-B + Option R2-D, layered**

- **R2-B is the always-on safety net.** Every `PUT /user/client-state` writes `users/{userId}/latest.json` to R2 (best-effort async, log-and-move-on on failure). Every favorite mutation does the same. Cost: ~one R2 PUT per user-state change, ~1 KB blob; storage cost negligible at our scale (1000 users = 1 MB on R2).
- **R2-D is the user-facing affordance** — same JSON, presented as a file via `expo-sharing`. The user feels in control; we benefit from R2-B regardless.
- **R2-C deferred to Sprint 12** if we see real value (point-in-time recovery has UX cost we shouldn't pay until we have actual users wanting it).

### Decision 4 — JSON schema design (the canonical contract)

This schema is **The Contract** — same shape for: `/user/client-state` GET/PUT, R2 backup file, in-app export/import, and the eventual server-to-server migration of v1 favorites.

```typescript
// planning/qariah-user-state-schema.md (to be authored in S11.7)

/**
 * Qariah user-state envelope v1.
 *
 * Stored at: api-v2 /user/client-state, R2 users/{userId}/latest.json,
 * in-app export file qariah-data-{date}.json.
 *
 * Forward-compatible: clients ignore unknown fields. Schema version bumps
 * on every breaking field shape change.
 */
interface QariahUserStateV1 {
  schemaVersion: 1;
  exportedAt: string;          // ISO8601, set at export time
  appVersion: string;          // e.g. "3.1.0+872"

  // Favorites — mirrors Favourite[] from api-v2, denormalized for portability.
  favorites: {
    reciters: { id: string; slug: string; name: string; addedAt: string }[];
    surahs: { surahNumber: number; addedAt: string }[];
    recitations: { id: string; reciterId: string; surahNumber: number; rewayah: string; addedAt: string }[];
  };

  // Last-played / reading session.
  lastPlayed: {
    reciterId: string;
    reciterSlug: string;
    surahNumber: number;
    rewayah: string;
    positionMs: number;
    playedAt: string;          // ISO8601
  } | null;

  // App preferences.
  preferences: {
    theme?: 'auto' | 'light' | 'dark';
    defaultReciterSlug?: string;
    defaultRewayah?: string;
  };

  // Recently played history (last N, where N = 20).
  recentlyPlayed: {
    reciterSlug: string;
    surahNumber: number;
    rewayah: string;
    playedAt: string;
  }[];
}
```

**Why denormalized:** the schema serves portability (export file lives forever, may outlast servers). Including reciter `slug` + `name` alongside `id` means a future re-platform can rehydrate even if the original IDs are unknown.

**Versioning policy:** every breaking field change bumps `schemaVersion`. Importer code keeps every prior version's migration function; bring-forward-only.

---

### Decision 5 — Sign-in UX when v2 user has built local-only state

v2 has shipped to TestFlight 872 in Option-A mode (no sign-in UI). Some testers may have built local favorites + recently-played in Option-A mode. When Sprint 11 ships the sign-in UI:

#### Option UX-1 — Silent merge on sign-in

After QF sign-in success, app silently merges local favorites with server favorites (union), then writes back. User sees server data appear with their local data preserved.

- **Pros:** zero user friction.
- **Cons:** if server has surprises (e.g. forgotten v1 favorites the user no longer wants), they reappear silently.

#### Option UX-2 — Pre-sign-in preview

Before kicking off OAuth: modal "We'll merge your Qariah account data with what you have locally. Tap continue to sign in." Generic, no preview of specific items.

- **Pros:** sets expectation; one extra tap.
- **Cons:** vague — user doesn't see what they're getting until after.

#### Option UX-3 — Post-sign-in restore confirmation

After QF sign-in success, before merge: show "Found N items from your Qariah account: M favorites, last played [X] [Y] minutes ago. Restore?" with Yes / No.

- **Pros:** transparent; user controls; great for v1 migrants.
- **Cons:** confusing if user has zero server state (skip the modal in that case).

#### Recommendation: **UX-3 conditional + UX-1 fallback**

- If server returns non-empty state: show UX-3 confirmation.
- If server returns empty state (fresh QF user, never used Qariah before): silent merge (no UI; just write local → server).
- Implementation: ~2 hr of UI work.

---

## Server-side change inventory (what api-v2 needs)

Pulled from decisions above:

| Change | Effort | File(s) |
|---|---|---|
| `User.client_state` schema field | 5 min | `libs/user/src/schemas/user.schema.ts` |
| `GET /user/client-state` + `PUT /user/client-state` controller + service | 1.5 hr | new file `apps/app/src/modules/user/user-client-state.{controller,service}.ts` |
| Optimistic concurrency via version number on PUT | 30 min | inline above |
| Email reconciliation in `quranLogin()` — merge legacy social Users' favorites | 2 hr | `apps/app/src/modules/auth/app-auth.service.ts` |
| R2 mirror service: async write `users/{userId}/latest.json` on every favorite + client_state mutation | 2 hr | new file `libs/backup/src/r2-mirror.service.ts` + DI |
| `GET /backup/latest` (proxied read from R2) | 30 min | new controller |
| R2 SDK + env vars (`R2_BUCKET`, `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`) | 30 min | `apps/app/src/config/r2.config.ts` |
| Tests + integration tests | 2 hr | `*.spec.ts` per module |
| **Total** | **~1 server-side day** | |

**Crucially: this assumes we have api-v2 deploy access for Sprint 11.** If we don't, the entire migration path stalls. **Open question for the user.**

---

## Prototypes

### Prototype 1 — Server-side `user-client-state.controller.ts` (NestJS)

```typescript
// apps/app/src/modules/user/user-client-state.controller.ts
import { Body, Controller, Get, Put, ConflictException } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { ObjectId } from '@app/lib/base-api/constants/object-id.type';
import { UserId } from '@app/lib/base-api';
import { UserClientStateService } from './user-client-state.service';

@ApiTags('User')
@ApiBearerAuth()
@Controller('user/client-state')
export class UserClientStateController {
  constructor(private readonly svc: UserClientStateService) {}

  @Get()
  async get(@UserId() userId: ObjectId) {
    return this.svc.get(userId);
  }

  @Put()
  async put(@UserId() userId: ObjectId, @Body() body: { v: number; data: unknown; expectedVersion?: number }) {
    return this.svc.put(userId, body);
  }
}

// apps/app/src/modules/user/user-client-state.service.ts
@Injectable()
export class UserClientStateService {
  constructor(
    @InjectModel(User.name) private readonly userModel: Model<User>,
    private readonly r2Mirror: R2MirrorService,
  ) {}

  async get(userId: ObjectId) {
    const user = await this.userModel.findById(userId).select('client_state').lean();
    return user?.client_state ?? { v: 1, data: {}, updatedAt: null };
  }

  async put(userId: ObjectId, body: { v: number; data: unknown; expectedVersion?: number }) {
    const user = await this.userModel.findById(userId).select('client_state');
    if (!user) throw new NotFoundException('User not found');

    if (body.expectedVersion !== undefined && user.client_state?.v !== body.expectedVersion) {
      throw new ConflictException({ currentVersion: user.client_state?.v });
    }

    const next = { v: (user.client_state?.v ?? 0) + 1, data: body.data, updatedAt: new Date() };
    user.client_state = next;
    await user.save();

    // Fire-and-forget R2 mirror.
    this.r2Mirror.mirrorUser(userId).catch(err => this.logger.warn('R2 mirror failed', err));

    return next;
  }
}
```

### Prototype 2 — Client `qariahApiClient.ts` (replaces `qfApiClient.ts`)

```typescript
// services/userState/qariahApiClient.ts (NEW — replaces qfApiClient.ts)
import {getValidQariahJwt} from '@/services/auth';

const BASE = 'https://api.qariah.app';  // from config/branding

export class QariahApiError extends Error { /* status, path, body */ }
export class QariahAuthRequiredError extends QariahApiError {}

export async function qariahFetch<T>(method: 'GET' | 'POST' | 'PUT' | 'DELETE', path: string, body?: unknown): Promise<T> {
  const token = await getValidQariahJwt();
  if (!token) throw new QariahAuthRequiredError(path);

  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: { 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });

  if (res.status === 401) {
    // Try refresh once. Reuses existing 401-retry pattern from qfApiClient.
    await refreshQariahJwt();
    return qariahFetch(method, path, body);  // _isRetry guard omitted for brevity
  }

  if (!res.ok) throw new QariahApiError(`Qariah API ${res.status}`, res.status, path, await res.text());
  return res.json() as Promise<T>;
}

// services/userState/clientState.ts
import {qariahFetch} from './qariahApiClient';
import type {QariahUserStateV1} from '@/types/qariah-user-state';

export async function getClientState(): Promise<{v: number; data: QariahUserStateV1 | {}}> {
  return qariahFetch('GET', '/user/client-state');
}

export async function putClientState(data: QariahUserStateV1, expectedVersion?: number) {
  return qariahFetch('PUT', '/user/client-state', { v: 1, data, expectedVersion });
}
```

### Prototype 3 — Migration shim (v2-local + api-v2 server)

```typescript
// services/userState/migrationShim.ts (REWRITE)
const FLAG = '@qariah:s11migrationDone';

export async function runMigrationOnFirstSignIn() {
  if (await AsyncStorage.getItem(FLAG)) return;  // idempotent

  const [serverFavs, serverState, localFavs, localRecentlyPlayed, localPrefs] = await Promise.all([
    getFavourites(),
    getClientState(),
    readLocalFavorites(),
    readLocalRecentlyPlayed(),
    readLocalPreferences(),
  ]);

  // Merge policy: favorites = union by id; lastPlayed = max(playedAt);
  // preferences = local-wins-if-set-else-server.
  const merged: QariahUserStateV1 = {
    schemaVersion: 1,
    exportedAt: new Date().toISOString(),
    appVersion: getAppVersion(),
    favorites: unionFavorites(serverFavs, localFavs),
    lastPlayed: pickMaxByTimestamp(serverState.data.lastPlayed, localRecentlyPlayed[0]),
    preferences: { ...serverState.data.preferences, ...localPrefs },
    recentlyPlayed: dedupeAndTake(20, [...localRecentlyPlayed, ...(serverState.data.recentlyPlayed ?? [])]),
  };

  await putClientState(merged, serverState.v);  // OCC: prevent clobber
  await ensureServerFavoritesMatch(merged.favorites);  // additive only

  await AsyncStorage.setItem(FLAG, '1');
  return { added: merged.favorites.reciters.length - serverFavs.reciters.length };
}
```

### Prototype 4 — Export/Import UI (Settings → "Your data")

```typescript
// app/(tabs)/(d.settings)/data.tsx (NEW)
export default function YourDataScreen() {
  return (
    <ScrollView>
      <Button title="Export my data" onPress={onExport} />
      <Button title="Import data" onPress={onImport} />
      <Text>Your data is automatically backed up to your Qariah account when signed in. Export gives you a portable file you can keep anywhere.</Text>
    </ScrollView>
  );

  async function onExport() {
    const state = isSignedIn() ? (await getClientState()).data : await snapshotLocalState();
    const filename = `qariah-data-${new Date().toISOString().slice(0, 10)}.json`;
    const uri = FileSystem.documentDirectory + filename;
    await FileSystem.writeAsStringAsync(uri, JSON.stringify(state, null, 2));
    await Sharing.shareAsync(uri);
  }

  async function onImport() {
    const result = await DocumentPicker.getDocumentAsync({ type: 'application/json' });
    if (result.canceled) return;
    const raw = await FileSystem.readAsStringAsync(result.assets[0].uri);
    const parsed = JSON.parse(raw) as QariahUserStateV1;
    if (parsed.schemaVersion !== 1) throw new Error('Unsupported schema');
    await mergeImportedState(parsed);  // same merge policy as migration shim
    Alert.alert('Imported', `${parsed.favorites.reciters.length} favorites added`);
  }
}
```

---

## Pros / cons of the recommended architecture

**Architecture summary:** Hybrid api-v2 surface (`/favourites` unchanged + new `/user/client-state` blob); R2 mirror writes on mutation (`users/{userId}/latest.json`); same JSON schema for export/import; UX-3 conditional restore prompt; Option-A identity merge for v1 users.

**Pros:**
- **Minimal api-v2 surface:** ~1 day of server work for both the gap fill and the backup story.
- **One canonical schema** powers four use cases (state sync, R2 backup, in-app export, in-app import). Reduces drift risk.
- **Client owns its schema:** new v2 fields ship without backend coordination — fast iteration.
- **Eventually consistent + offline-friendly:** Sprint 4's `syncQueue` plumbing already handles the retry semantics.
- **Future re-platform answer is built in:** R2 always has a complete JSON. A future v3 (or alt-platform port) reads `users/{userId}/latest.json` directly.
- **Identity migration covers ~85% of v1 users** automatically (email match) with manual import as the safety valve.

**Cons:**
- **`client_state` blob is unqueryable server-side.** We can't aggregate "users with theme=dark." Mitigation: PostHog already covers analytics; no operational need.
- **Concurrent multi-device writes can clobber.** Mitigation: optimistic concurrency via version number; user-visible "Refresh" on conflict (rare for solo-device users).
- **Apple hide-my-email tail (10–30% of v1 Apple-auth users) won't auto-migrate.** Mitigation: manual JSON import via Settings.
- **R2 mirror is fire-and-forget.** Mitigation: log failures to Sentry; nightly reconciliation job can detect drift (defer to Sprint 12 if needed).
- **Server-side change requires deploy access to api-v2 prod + prelive.** Hard blocker if we don't have it.

---

## Sprint 11 scope shapes

### Shape A — Full migration (~7–8 days)

Per `planning/sprint-11-plan.md`. Includes server-side api-v2 changes (~1 server-day), client refactor of `services/userState/`, migration shim, sign-in re-enable, export/import UI, E2E QA, TestFlight.

**Pre-condition:** api-v2 deploy access confirmed.

### Shape B — Backup-only sprint (~3–4 days) — off-ramp

If api-v2 deploy access is blocked, ship only the user-facing JSON export/import using **local data only**. No identity reconciliation, no sign-in re-enable, no server work.

- **What ships:** Settings → "Your data" with Export/Import buttons. Schema doc.
- **What's still broken:** v1 users still lose data on upgrade; v2 still local-only.
- **Future-proofs:** users can manually backup before any future re-platform.

### Shape C — Backup + sign-in but no v1 migration (~5 days)

Re-enable QF sign-in. Wire client to api-v2 (server-side adds only `client_state` endpoint — minimal change). Skip Option-A email-merge. Ship export/import. **v1 users sign into v2, see empty state, manually import if they have v1 export.**

- **Trade:** lower server-side risk; v1 migration deferred to a Sprint 12 server-PR.
- **Cost:** every active v1 user has to do manual import for first ~weeks.

---

## Recommendation

**Pursue Shape A**, with **Shape C as the contingency plan if api-v2 deploy access is delayed past Day 2 of the sprint.**

**Why Shape A over the alternatives:**
- The api-v2 server work is small (~1 day) and self-contained (no schema migrations to existing collections; just adding a field + two endpoints).
- The R2 mirror gives us a permanent answer to "this shouldn't happen again" — every active user's state lives in R2 in a portable format.
- The email-reconciliation step rescues most of v1's user base without requiring a v1 release.
- Sprint 11 is one sprint of real, measurable value.

---

## Open questions / risk register

1. **🚨 Do we have api-v2 deploy access?** Without this, Shape A is blocked. Critical confirm-or-deny.
2. **Apple hide-my-email tail size?** What % of v1 users authed via Apple with relay email? Determines Option A coverage. Could query api-v2 prod DB for `User` documents where `social_media_type = 'Apple' AND email LIKE '%@privaterelay.appleid.com'`.
3. **R2 bucket choice:** reuse `new.qariah-storage.xyz` (audio bucket) with a `backups/` prefix, or a new bucket? Audio bucket is public; user-state needs auth. **Recommend a new private bucket `qariah-user-backups`** or a private prefix with a separate signed-access policy.
4. **JWT cookie vs. header on api-v2?** v1 used header. Verify v2 client can do the same (yes — already proven by Sprint 4's `qfApiClient` shape).
5. **Schema migration discipline:** how do we evolve `QariahUserStateV1` → `V2` without breaking exported files? Importer keeps every prior migration function; clients only ever write the latest version.
6. **Existing TestFlight 872 users with local state:** any in-app announcement when sign-in returns? Probably a TestFlight beta-note suffices; no in-app modal needed.
7. **Conflict resolution UX details:** UX-3 confirmation modal copy + visual mock needs design pass (deferred to Sprint 11 kickoff).
8. **Will Sprint 11 absorb the 32 upstream commits (PR #233 QCF v2 mushaf)?** Same answer as the draft plan: yes, as S11.0. Worst case it pushes to Sprint 12.

---

## Recommended next steps

1. **You confirm:** api-v2 deploy access (this is the linchpin).
2. **You confirm:** which Shape (A / B / C) to commit to.
3. **You confirm:** R2 bucket choice (new private bucket vs. shared with audio).
4. **You confirm:** identity-reconciliation policy (Option A as primary + Option C fallback OK?).
5. I update `planning/sprint-11-plan.md` to match the confirmed Shape + this doc's architecture, then run the kickoff Step 4 (worktree setup) + Step 6 (memory).

No worktree spun up yet — investigation phase. Awaiting decisions before kickoff.
