# Qariah v2 — Divergence Ledger

**Single source of truth for every place Qariah v2 diverges from upstream `thebayaan/Bayaan`.**

Updated in every post-sprint retro and during every weekly upstream-sync PR review. Each row's "Upstream-able?" status determines whether the divergence becomes a multi-tenant refactor PR'd back to Bayaan or stays Qariah-only.

## Conventions

- **Upstream-able? = ✅ Yes** — divergence should become a multi-tenant config or feature seam in Bayaan; Qariah's value is just different. PR to upstream queued.
- **Upstream-able? = ⚠️ Partial** — some refactor is upstream-able (e.g., extracting an interface), but the Qariah-specific implementation isn't.
- **Upstream-able? = ❌ No** — fundamental product or branding divergence; lives Qariah-only forever.

## Ledger

| Area | Divergence | Reason | Upstream-able? | Status | Sprint |
|---|---|---|---|---|---|
| `.gitignore` | Un-ignore `.claude/skills/` and `.claude/scheduled-tasks/`; keep machine-local `.claude/settings.local.json`, `scheduled_tasks.lock`, `worktrees/` ignored | Qariah ships project-versioned Claude Code skills + scheduled tasks (sprint-kickoff, post-sprint, upstream-sync, etc.) so they survive across machines and collaborators. Bayaan's blanket `.claude/` ignore was right for them but blocks our use case. | ✅ Yes — multi-tenant `.gitignore` template that distinguishes machine-local Claude state from project-versioned tooling | Local-only | 0 |
| `CLAUDE.md` | Versioned (Bayaan ignores it) | Single source of truth for Claude Code sessions in this repo. Future-Claude on a fresh clone needs this. | ✅ Yes — same multi-tenant gitignore PR | Local-only | 0 |
| `config/branding.{js,d.ts}` | Qariah brand strings (app name, URLs, icons, OAuth scopes, asset paths). CommonJS at runtime + sibling `.d.ts` for literal-narrow TS types — Expo CLI's `@expo/require-utils` does not recursively transpile TS imports from `app.config.ts`, so this module must resolve as plain JS. | App identity divergence | ✅ Yes — refactor Bayaan to read its own branding from a `config/branding`; Qariah's values just differ | In progress — identity layer done (Sprint 0); source-level UI string refactor in Sprint 1 (CI lint exit criterion) | 0 |
| `app.config.js` → `app.config.ts` | Converted to TypeScript and now reads name/slug/scheme/bundleId/icon/splash/privacyUrl from `config/branding` | Multi-tenant identity layer | ✅ Yes — first multi-tenant refactor for upstream PR. Bayaan's app config should read from a config module instead of hardcoding `'Bayaan'`, `'com.bayaan.app'`, etc. | Local-only | 0 |
| `assets/branding/` | New directory holding Qariah app icon + splash artwork. Currently placeholder copies of Bayaan's PNGs; design team swaps them in-place. | Brand artwork divergence | ✅ Yes — same multi-tenant PR as `app.config.ts` (Bayaan's PNGs would move to `assets/branding/` and get read from `config/branding`) | Local-only — placeholder artwork pending design | 0 |
| `ios/Qariah*`, `android/com/qariah/app/` | Native Xcode project + Android Java package paths regenerated for `com.qariah.app` bundle id by `expo prebuild --clean` | Downstream consequence of bundleId divergence | ❌ No — auto-generated; no value upstreaming | Local-only | 0 |
| Drop `android/app/src/main/play/` + `**/sentry.properties` | Bayaan's Google Play listing metadata + Sentry source-map upload config dropped during `expo prebuild --clean` | Listing metadata is fork-specific; Sentry config will be re-added when Qariah provisions its own Sentry project | ❌ No — Qariah will author its own Play listing in Sprint 5 (production readiness) and configure its own Sentry then | Local-only — to be re-introduced for Qariah in Sprint 5 | 0 |
| `package.json` `name` | `bayaan` → `qariah` | Project identity | ❌ No — fork-only by definition | Local-only | 0 |
| `assets/data/catalog.json` | Qariah's female-reciter catalog (4 launch reciters: Zaynab Talha, Muna Abdifatar, Hajar Boussaq, Safa Ghoulem). Schema-aligned with `data/reciters-fallback.json`. `source_type: "wasabi"`. Server URLs point to planned v2 S3 path (`reciters/{slug}/{narration}/`). | Fork-specific data — different CDN, different reciter set, female-only | ❌ No — Qariah content data; not upstream-able | In progress — file authored (Sprint 1 S1.1); HEAD-200 ACs pending S3 migration (see `catalog-s3-migration` row below) | 1 |
| `catalog-s3-migration` *(prerequisite, not a code divergence)* | Existing prod audio (UUID-keyed: `prod/{uuid}-{NNN}.mp3`) must be copied to the v2 path structure (`reciters/{slug}/{narration}/{NNN}.mp3`) before `scripts/verify-catalog-urls.ts` can pass. Zaynab Talha has 114 surahs (Hafs), Muna 62, Hajar 44, Safa 25. | Bayaan's audio URL construction (`{server}/{001}.mp3`) requires a consistent per-reciter folder with numbered files | ❌ No | Pending — S3 copy required; see `scripts/verify-catalog-urls.ts` NOTE for path mapping | 1 |
| `config/featureFlags.ts` | Qariah feature gates (adhkar off, ambient off, push off, etc.) | Qariah's feature surface is smaller than Bayaan's at v2 launch | ✅ Yes — Bayaan adds a multi-tenant feature-flag layer; defaults preserve Bayaan behavior | Local-only (Sprint 1 complete: all gate sites wired) | 1 |
| `services/dataService.ts` catalog loader | New `fetchCatalogFromLiveUrl()` path; `getAllReciters()` and `refreshRecitersInBackground()` prefer `branding.catalog.liveUrl` (static JSON) over Bayaan's paginated API when set | Qariah uses a static catalog JSON instead of Bayaan's API | ✅ Yes — upstream refactor to support pluggable catalog sources | Local-only | 1 |
| Branding string refactor — all UI/settings/share strings | Settings screen, about, credits, share messages, watermark, storageKeyPrefix, Play Store ID, email product name — all read from `config/branding.*` or use Qariah values | 133+ inherited "Bayaan"/"thebayaan.com" UI strings replaced | ✅ Yes — same multi-tenant branding PR (Bayaan reads its own values from `config/branding`) | Local-only (Sprint 1 complete: CI lint green) | 1 |
| `.github/workflows/branding-conformance.yml` allowlist | Extended to cover `packages/bayaan-types/`, `data/reciterCollections.ts`, `config/featureFlags.ts`, `services/dataService.ts`, utility scripts | Legitimate upstream type names and developer comments that contain "Bayaan" as a code identifier | ⚠️ Partial | Local-only | 1 |
| `planning/` | Qariah-specific planning docs and ADRs | Project artifacts | ❌ No — Qariah-only | Local-only | 0 |
| `DIVERGENCE_LEDGER.md` | This file | Fork governance | ❌ No — Qariah-only | Local-only | 0 |
| `CONTRIBUTING-QARIAH.md` | Fork-specific contribution rules layered on Bayaan's `CONTRIBUTING.md` | Project artifact | ❌ No — Qariah-only | Local-only | 0 |
| `.github/workflows/branding-conformance.yml` | CI lint against hardcoded brand strings | Enforces branding-config discipline | ⚠️ Partial — Bayaan could ship a multi-tenant version that no-ops if `config/branding.ts` is absent; Qariah customizes the allowlist | Local-only | 0 |
| `.claude/skills/qariah-sprint-kickoff/`, `qariah-post-sprint/`, `upstream-first-refactor-check/`, `divergence-audit/` | Qariah-specific Claude Code skills | Sprint discipline + fork hygiene tooling | ❌ No — these are Qariah-fork-specific tooling | Local-only | 0 |
| `.claude/scheduled-tasks/qariah-upstream-sync/` | Weekly upstream-sync cron | Fork hygiene | ❌ No — Qariah-only by definition | Local-only | 0 |
| `services/auth/` (new directory: `config.ts`, `tokenStore.ts`, `pkce.ts`, `qfOAuth.ts`, `AuthContext.tsx`, `index.ts`) | QF OAuth2 PKCE flow direct to Quran Foundation Hydra IdP. Tokens persisted in expo-secure-store (Keychain / EncryptedSharedPreferences). Public dev client id is committed; secret never used (PKCE replaces). | Auth is a Qariah-only product divergence — upstream has no auth. | ❌ No — fundamentally Qariah-only | Local-only (Sprint 2 S2.2) | 2 |
| `services/onboarding/onboardingState.ts` | AsyncStorage-backed `@qariah:onboarded` flag. | Bookkeeping for first-launch onboarding redirect. | ❌ No — first-launch flow is Qariah-only | Local-only (Sprint 2 S2.3) | 2 |
| `app/onboarding/` stack (`_layout.tsx`, `index.tsx`, `sign-in.tsx`, `done.tsx`) | First-launch flow: welcome (mission pitch) → QF sign-in (with skip) → done (mark onboarded + replace into tabs). | Qariah's "sign in to sync your reading" entry point; upstream has none. | ❌ No — first-launch flow is Qariah-only | Local-only (Sprint 2 S2.3) | 2 |
| `app/_layout.tsx` AuthProvider injection + onboarding redirect | Wraps the existing provider stack with `<AuthProvider>`. Adds `<Stack.Screen name="onboarding" />`. Onboarding redirect runs alongside mushaf-restore — onboarding wins for fresh installs. | Two minimum-viable hooks for the auth + onboarding stories. | ⚠️ Partial — provider injection upstream-able as opt-in seam (e.g. RFC follow-on); onboarding redirect logic is Qariah-only | Local-only (Sprint 2 S2.2 + S2.3) | 2 |
| `app.config.ts` — secondary `com.qariah.app` URL scheme | Adds `com.qariah.app` alongside `qariah` to the iOS CFBundleURLSchemes and the top-level Expo `scheme` array. | The QF dev OAuth client is registered with redirect URI `com.qariah.app:/quranoauth2redirect`. The app must answer to that scheme to receive the callback. Removed when fresh prod creds (sprint 5) register a `qariah://` redirect. | ❌ No — coupled to a specific upstream OAuth client registration | Local-only (Sprint 2 S2.2) | 2 |
| `data/onboardingPages.ts` — filtered + Qariah copy | Removed pages for hidden features (adhkar, uploads, wbw, verse-interactions). Rewrote `welcome` page to lead with the female-reciter mission. Added `reciters` page introducing the curated 4. | Match what Qariah v2 actually ships at launch; upstream's full page list overpromises features Qariah hides. | ⚠️ Partial — the filtering pattern (multi-tenant onboarding pages) is upstream-able; specific Qariah copy is not | Local-only (Sprint 2 S2.3) | 2 |
| `package.json` deps: `expo-auth-session`, `expo-secure-store` | Added for QF OAuth + token storage. | Auth-only deps; upstream doesn't need them. | ❌ No — Qariah-only deps for the auth flow | Local-only (Sprint 2 S2.2) | 2 |
| `scripts/migrate-v3-to-r2.ts` + `.env.example` R2/QF blocks | Migration script: copies audio from `api.v3.qariah.app` recitation `.file` URLs into Cloudflare R2 at `reciters/{slug}/{narration}/{NNN}.mp3`. Documented R2 + QF env conventions. | Source storage migration (Wasabi UUID-keyed → R2 numbered) needed before HEAD-200 catalog verification passes. | ❌ No — Qariah-only infrastructure | Pending — script ready; awaiting R2 creds rotation (initial creds didn't sign correctly against Cloudflare's S3 endpoint) | 2 |

## Status legend

- **Planned** — divergence is in a Sprint plan but not yet implemented.
- **In progress** — being implemented this sprint.
- **Local-only** — implemented in Qariah; no upstream PR yet.
- **Upstream PR drafted** — multi-tenant refactor PR'd to Bayaan; awaiting review.
- **Upstream PR merged** — refactor landed in Bayaan; Qariah no longer carries the diff (just a different config value).
- **Permanent fork** — accepted as long-lived Qariah-only divergence.

## Quarterly audit checklist

Run the `divergence-audit` skill quarterly. For each row in the ledger:

1. Is the rationale still valid?
2. Has Bayaan upstreamed similar functionality independently? If yes, can we drop our diff?
3. For "Local-only" rows: should it become an upstream PR this quarter?
4. For "Upstream PR drafted": chase the review.
5. For "Permanent fork": confirm with maintainer that this is still acceptable.
