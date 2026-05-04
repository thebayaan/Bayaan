# Sprint 2 Retro — Qariah v2

**Sprint:** Sprint 2 — QF OAuth + onboarding rewrite (R2 partial)
**Opened:** 2026-05-03
**Closed:** 2026-05-03 (single session)
**Branch:** `sprint-2-qariah-r2-oauth-onboarding`

---

## What we shipped

| Story | Commit | Status |
|---|---|---|
| S2.1 — R2 migration script (write) | `dd8d8e7` | ✅ Script done |
| S2.1 — R2 migration (run) | n/a | ⏸️ Blocked on rotated R2 creds |
| S2.2 — `services/auth/` QF OAuth via PKCE | `dd8d8e7` | ✅ Done |
| S2.2 — AuthProvider + secondary URL scheme | `dd8d8e7` | ✅ Done |
| S2.3 — Onboarding pages conformed | `dd8d8e7` | ✅ Done |
| S2.3 — `app/onboarding/` first-launch flow | `dd8d8e7` | ✅ Done |
| S2.4 — Boot-gate iOS + Android | (this commit) | 🔄 In progress |
| S2.4 — RFC-007 follow-on PRs | n/a | ⏸️ RFC still in review |

---

## What went well

1. **Clean services/auth seam.** `services/auth/` is a brand-new directory with no overlap with upstream Bayaan source. Zero merge-conflict surface for weekly upstream syncs. The directory boundary makes the divergence trivially obvious.
2. **PKCE without backend.** Direct OAuth2 PKCE flow against QF's Hydra IdP — no api-v2 intermediary needed. Sets up the "no backend" architecture in qariah-v2-backend-plan.md correctly from day one.
3. **Onboarding redirect colocated with mushaf-restore.** Both compete for "what does the user see after splash?" — putting them in one effect prevents race conditions and keeps the gating logic auditable in one place.
4. **Comments instead of allowlist for branding-conformance.** Sprint 1 lesson held: rather than expanding the path allowlist for legitimate developer comments mentioning "Bayaan", rewrote them to use "upstream". Lint stays GREEN with a tighter allowlist.
5. **Migration script is parameterized + dry-run-first.** `scripts/migrate-v3-to-r2.ts` defaults to dry-run, supports `--reciter` filter, handles v3's `limit > 100` rejection, dedups duplicate recitations, and auto-skips existing R2 objects. Re-runnable safely after any failure.

## What was hard

1. **R2 credentials don't sign.** The initial CF API token in `.env.local` returns `SignatureDoesNotMatch` against `b862...r2.cloudflarestorage.com` — confirmed via both AWS SDK and a manual AWS Sig V4 implementation. Same outcome both ways means the secret-access-key is wrong or the token was rotated. Awaiting Omar to rotate via Cloudflare dashboard. Migration script ready to re-run the moment new creds land.
2. **`.env.local` edit confusion.** Reported as updated multiple times; mtime + last-4-char check confirmed unchanged. Likely cause: edited path doesn't match the worktree path (qariah-v2 vs qariah-v2-sprint-2). Need clearer convention for which `.env.local` is the live one when multiple worktrees exist. Documented in retro action items.
3. **Secret leak in transcript.** During an early diagnostic, `cat .env.local` rendered the R2 secret key into the chat transcript. Had to recommend rotating. Caught and surfaced immediately, but a sharper instinct would have used `wc -l + sed` to verify shape without printing values. Standing rule: **never `cat` a file with secrets — always redact first.**
4. **OAuth redirect URI ties Qariah-v2 to a legacy registered URI.** The QF dev client registered `com.qariah.app:/quranoauth2redirect`. Until fresh prod creds (Sprint 5) register a clean `qariah://` URI, qariah-v2 carries `com.qariah.app` as a secondary URL scheme. Acceptable trade-off, ledger-tracked.

## Surprises

- **`expo-auth-session` not strictly needed.** I added it as a dep on autopilot, then implemented PKCE manually with `expo-web-browser` + `expo-crypto` (matching the archived quran-core Sprint 10 pattern). Could remove `expo-auth-session` from package.json. Decided: keep it; it's a small dep and useful for future flows (e.g., refresh-token rotation helpers, JWT discovery).
- **v3 API leaks `qf_access_token` in reciter responses.** Listing reciters via `GET /reciters` returns each reciter object with their personal QF JWT. Not relevant for Qariah's catalog migration, but worth flagging to the api-v3 maintainers — those tokens probably shouldn't be in public catalog responses. Not in this sprint's scope; spawned task entry recommended.
- **First app/_layout.tsx provider injection caused no test breakage.** The wrap was minimal (one `<AuthProvider>` line above `<ThemeProvider>`) but I anticipated provider-ordering issues. None surfaced — `ThemeProvider` doesn't depend on auth, and components consuming `useAuth()` don't depend on theme either.

## Blockers carried to Sprint 3

1. **R2 migration (S2.1)** — needs rotated CF API token. Script is ready; one command (`npx tsx scripts/migrate-v3-to-r2.ts --apply`) once creds work. No code work expected.
2. **End-to-end OAuth round trip** — couldn't test sign-in against a real QF login because boot-gate runs without an interactive QF identity. Needs a manual test on a device with a working QF account: enter creds, confirm token persistence + refresh.
3. **catalog.json server URL update** — once R2 migration completes, the `server` URLs in `assets/data/catalog.json` need updating from `s3.us-east-1.wasabisys.com/qariah-storage.xyz/...` to the R2 public URL (e.g., `https://pub-7672860e80264854b543f2298b587464.r2.dev/...`). Trivial sed; deferred to Sprint 3 along with the migration run.
4. **Onboarding visual polish.** Welcome / sign-in / done are functional but plain. No artwork, no animation. Design pass deferred to Sprint 5.

## Ledger additions this sprint

| Area | Upstream-able? |
|---|---|
| `services/auth/` (full directory, 6 files) | ❌ No |
| `services/onboarding/onboardingState.ts` | ❌ No |
| `app/onboarding/` (full directory, 4 files) | ❌ No |
| `app/_layout.tsx` AuthProvider + onboarding redirect | ⚠️ Partial |
| `app.config.ts` secondary URL scheme | ❌ No |
| `data/onboardingPages.ts` filtered + Qariah copy | ⚠️ Partial |
| `package.json` deps (`expo-auth-session`, `expo-secure-store`) | ❌ No |
| `scripts/migrate-v3-to-r2.ts` + `.env.example` blocks | ❌ No |

## Sprint 3 preview

- **S3.1** — Run R2 migration; update `catalog.json` server URLs; verify HEAD-200 (closes S2.1 carry-over)
- **S3.2** — `services/userState/` — typed wrappers over QF user-data API (`/collections`, `/bookmarks`, `/reading-sessions`, `/preferences`)
- **S3.3** — Local SQLite write-through cache + offline write queue
- **S3.4** — Map favorites → `collection.__default__`, last-played → `reading-session`, defaults (theme, default reciter) → `preferences`
- **S3.5** — Migration story: existing api-v2 user data → QF user-data (one-shot import)
- **S3.6** — Boot-gate + retro

## Action items

1. **Standardize "which `.env.local`?" convention.** Add a section to `CONTRIBUTING-QARIAH.md` that documents: secrets live in worktree-local `.env.local` files, never the parent checkout; running scripts always uses the worktree's copy. Maybe add `npm` script `npm run env:show` that prints the path being used.
2. **Never `cat` a file with secrets.** Add to memory's verify-before-complete: when inspecting env files, use `wc -l` + `sed -E 's/(=.{4}).+/=\1<...>/'` for shape verification.
3. **Spawn task: report v3 API `qf_access_token` leak** to the Qariah backend team. Listing reciters publicly returns their personal QF JWTs.
4. **Carry from Sprint 0 retro (still open):** add `LANG=en_US.UTF-8` prefix to `prebuild` script; bootstrap `android/local.properties` in `npm install`; build `scripts/wait-for-app-launch.sh` for boot-gate auto-detect. None blocked Sprint 2 but all would speed Sprint 3+.
