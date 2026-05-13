# Sprint 11 — Sign-In & V1 Restore: End-to-End Flow Design

**File:** `planning/sprint-11-flow-design.md`
**Author:** Architecture session, 2026-05-12
**Sprint:** S11 (branch `sprint-11-qariah-user-data-migration`)
**Scope:** Design only — no code. Input for S11.3, S11.4, S11.5 implementation.

> ⚠ **Partially superseded by Sprint 11 implementation pivot (2026-05-13).** This document was written assuming api-v2 used email/password authentication. The implementation phase uncovered that api-v2 has no passwords at all — identity is `(social_media_type, social_media_open_id)` per social provider. The active Sprint 11 sign-in path is QF OAuth (PKCE) via the pre-existing `services/auth/qfOAuth.ts` module; no `SignInForm` component or `qariahApiAuth.ts` module was authored. Sections describing "email/password form" / "forgot-password link" / "SignInForm shared component" are stale. **The merge architecture (Restore modal, union merge into local stores, sidecar AsyncStorage for surah favorites, sign-out semantics) is implemented as designed.** See `planning/retro-sprint-11.md` § "S11.2 — api-v2 + provider audit (the big pivot)" for full context.

---

## Prerequisite: Auth Layer Change

The existing `services/auth/AuthContext.tsx` and `services/auth/qfOAuth.ts` implement QF PKCE OAuth (WebBrowser flow). Sprint 11 replaces the sign-in mechanism with email/password POST to `api-v2 /auth/local/quran` returning a Qariah JWT. The QF OAuth code stays in place (fork discipline — no deletions), but the active auth path for Sprint 11 is api-v2 JWT, not QF.

- `services/auth/qfOAuth.ts` stays but is no longer called from the UI.
- `services/auth/AuthContext.tsx` is rewritten to call api-v2 instead of `qfOAuth.signIn()`.
- The feature flag `qfAuth` (currently `true` in `config/featureFlags.ts`) remains true — it now governs the api-v2 JWT sign-in, not the QF PKCE flow.
- A new `services/auth/qariahApiAuth.ts` module holds the `POST /auth/local/quran` call and JWT persistence.

This upstream-divergence is expected and logged in `DIVERGENCE_LEDGER.md`.

---

## 1. Entry Points

### 1.1 Onboarding welcome screen (primary, first-install path)

| Field | Value |
|---|---|
| File | `app/onboarding/index.tsx` |
| Current state | "Get started" button routes directly to `/onboarding/done` — bypasses sign-in entirely (Sprint 5 Option-A pivot) |
| Post-Sprint-11 state | "Get started" routes to `/onboarding/sign-in` |
| Trigger | First-launch: `app/_layout.tsx` reads `isOnboarded()`, if false pushes `/onboarding` |

### 1.2 Settings → Account section (post-onboarding, signed-out user)

| Field | Value |
|---|---|
| File | `app/(tabs)/(d.settings)/index.tsx` (modified) |
| Current state | No Account section exists |
| Post-Sprint-11 state | New "Account" section at top. Signed-out: "Sign in to restore your favorites" row pushes `/settings/sign-in`. Signed-in: email + "Sign out" + "Your data" rows. |

### 1.3 Settings → Your Data → "Try restore again" (signed-in user, migration fetch failed)

| Field | Value |
|---|---|
| File | `app/(tabs)/(d.settings)/data.tsx` (new) |
| Post-Sprint-11 state | "Restore from Qariah v1 account" button visible only when `@qariah:v1RestoreDone` is NOT set (i.e., migration fetch failed). Re-runs the R2 fetch + restore flow. |

### 1.4 Collection tab empty state (deferred, not Sprint 11)

Noted in section 7.

### 1.5 Deep link (not in Sprint 11 scope)

Deferred.

---

## 2. Happy Path (First Install → Signed-In → Restored)

### Step 1 — App launch

`app/_layout.tsx` initializes audio, loads reciter catalog, runs `appInitializer.initialize()`. Splash holds. `isOnboarded()` returns false → `router.replace('/onboarding')`.

### Step 2 — Onboarding welcome screen

User sees welcome copy with "Get started" button. Tap → `router.push('/onboarding/sign-in')`.

### Step 3 — Sign-in screen (`/onboarding/sign-in.tsx`, rewritten)

**UI:**
- Title: "Sign in to Qariah"
- Body: "Sign in with your Qariah account to restore your favorites from the original app. You can skip for now — sign in anytime from Settings."
- Email field (`keyboardType="email-address"`, `autoCapitalize="none"`)
- Password field (`secureTextEntry`)
- "Sign in" primary button
- "Forgot password?" text link (conditional — see OQ-2)
- "Skip for now" ghost link

**Loading state:** Inline `ActivityIndicator` in the button; fields disabled.

**On success:** brief in-place "Checking your account…" state while R2 fetch runs, then either V1RestoreModal appears (200) or navigation proceeds (404/error).

**On skip:** `router.replace('/onboarding/done')`. No sign-in, no restore.

### Step 4 — Post-sign-in: automatic R2 fetch (no new screen)

`AuthContext` calls `runV1MigrationIfNeeded(jwt)` after saving JWT. Sign-in screen shows "Checking your account…" inline (max 5s before timeout-skip).

`runV1MigrationIfNeeded` logic:
1. Check `@qariah:v1RestoreDone` — if set, skip entirely.
2. Compute `sha256(normalize(jwt.email))`.
3. Fetch `<R2_PUBLIC_HOST>/migrations/v1/{hash}.json`.
4. Branch (see section 3).

### Step 5 — V1RestoreModal (happy path: R2 returns 200)

Bottom-sheet modal (`@gorhom/bottom-sheet`).

**Content:**
- Header: "Found your Qariah history"
- Body: "We found N reciter favorites, M surah favorites, and K recitations from your original Qariah account. Restore them now?"
  - If local favorites > 0: append "(You already have P favorites on this device — both sets will be merged.)"
  - If all counts are 0 (legitimately empty v1): "We found your account but no saved favorites. You're starting fresh!" with single "Continue" button.
- Primary button: "Restore favorites"
- Secondary link: "Skip for now"

**On "Restore favorites":** inline `ActivityIndicator`. Merge runs:
1. Reciters: union by slug (local wins on conflict; v1 adds new).
2. Surahs: union by surahNumber.
3. Recitations: union by legacyId.
4. POST merged reciters to api-v2 `/favourites`.
5. Set `@qariah:v1RestoreDone = '1'`.

**On success:** modal closes, toast: "Favorites restored — N reciter favorites added". Navigate to `/onboarding/done`.

**On "Skip":** set flag, navigate to `/onboarding/done`.

### Step 6 — Onboarding done (unchanged)

Writes `@qariah:onboarded = '1'`, navigates to `/(tabs)/(a.home)`.

---

## 3. Branches and Edge Cases

### 3.1 User skips at onboarding, signs in later via Settings

Settings → Account → "Sign in" → `/settings/sign-in` (push route) → same form (via shared `<SignInForm>` component) → success → restore modal → returns to Settings index.

### 3.2 Sign-in succeeds, R2 fetch fails (network)

`runV1MigrationIfNeeded` catches error. Sentry captures with `scope: 'v1-migration-fetch'`. Flag NOT set. No error shown — sign-in succeeded, don't alarm user. Navigate to `/onboarding/done`.

**Recovery:** Settings → Your Data → "Restore from Qariah v1" button (visible only when flag unset). 5-second timeout on the inline check before silently skipping.

### 3.3 Sign-in succeeds, R2 returns 404

Three causes, indistinguishable client-side:
- (a) New v1 user / no favorites
- (b) Apple-relay tail — relay email ≠ post-fork sign-in email
- (c) Extractor skipped them (e.g., all favorites were MushafEntity with null surah numbers)

**What user sees:** No modal, no toast, navigate to `/onboarding/done` silently. Flag set.

**Apple-relay exception:** Settings → Your Data shows "Can't find your old Qariah history?" link → `AppleRelayHelpScreen` with manual export/import instructions.

### 3.4 Schema validation failure (defensive)

Should never happen (extractor validates). If it does: no restore modal; toast "Couldn't read your account history — contact support"; Sentry capture; flag NOT set (allow retry after fix).

### 3.5 Empty v1 state (extractor edge case)

Extractor skips users with 0 favorites. If somehow present: empty-state modal variant with single "Continue" button. No merge.

### 3.6 Local + v1 favorites — merge strategy

**Union, never delete.**

- Reciters: union by `slug` (or `legacyId` if slug null). Keep local on conflict.
- Surahs: union by `surahNumber`. Keep earlier `addedAt`.
- Recitations: union by `legacyId`.

No conflict prompt — unions are always safe. Modal body copy mentions the merge.

### 3.7 Sign-in with email not in api-v2

api-v2 returns 400/404. Inline error: "We couldn't find an account with that email. Did you use Apple or Google to sign in to the original Qariah app?"

### 3.8 Wrong password

api-v2 returns 401. Inline error: "Incorrect password. Try again, or tap 'Forgot password?' below." Password field border turns red.

**Forgot password path:** conditional on api-v2 capability (OQ-2). If exists → `Linking.openURL` to reset page. If not → link hidden; error copy says "Contact support to reset your password."

### 3.9 Sign-out — local state handling

**Soft sign-out** (see section 4): clear token, preserve local state. Flush pending sync queue with 3s timeout before clearing token.

### 3.10 Sign-in on a second device

`@qariah:v1RestoreDone` is device-local. Second device runs restore again — merge is idempotent (api-v2 dedupes). Worst case: a few redundant POSTs.

**D1 debt:** post-restore favorites added on device A are not visible to device B's restore (R2 only has v1 state, not v2 ongoing). **Mitigation in Sprint 11:** after the restore merge, pull api-v2 `/favourites` once and merge again. One new function in `services/userState/favorites.ts`. D2 Worker resolves this properly.

### 3.11 Apple-relay user clicks "Can't find my old data?"

→ `AppleRelayHelpScreen`. Static instructions in Sprint 11:
- Heading: "Original Qariah with Apple Sign-In"
- Steps: export from old device → transfer to this device → import via Settings → Your Data
- "Need help? Contact support" → `branding.supportUrl`

D2's Option α (email-OTP Worker lookup) replaces this with a self-serve flow.

---

## 4. Sign-Out Semantics

### Options

**Hard:** clear token + ALL local state. Clean but destroys downloads + locally-built favorites.

**Soft:** clear token only. Local state preserved, works unauthed.

**Hybrid:** clear token + preserve local + clear restore flag → re-run restore next sign-in. Causes double-merge if same account; messy if different account.

### Recommendation: Soft sign-out

Clear via `clearTokens()`. Preserve local state. Do NOT clear `@qariah:v1RestoreDone`. Do NOT re-run restore on next sign-in.

**Reasoning:** Restore is one-time onramp. Re-offering after re-sign-in is patronizing. Destroying local state would destroy downloads — cost too high. Qariah is a personal app; shared-device case is rare.

**Pending favorites:** before clearing token, attempt `flushSyncQueue('sign-out')` with 3s timeout. On timeout, drop queued writes (will be re-pulled next sign-in via api-v2 GET).

**Confirmation dialog:** "Sign out of Qariah? Your favorites and listening history will stay on this device." Two buttons: "Sign out" (destructive) / "Cancel."

---

## 5. Screen Inventory

| Screen / Component | New or Modified? | Path | Trigger / Context | Purpose |
|---|---|---|---|---|
| Onboarding welcome | Modified | `app/onboarding/index.tsx` | First launch, not onboarded | "Get started" → `/onboarding/sign-in` |
| Sign-in screen (onboarding) | Modified (full rewrite) | `app/onboarding/sign-in.tsx` | "Get started" from welcome | Email/password form targeting api-v2; loading + error inline; skip link |
| `SignInForm` (shared component) | New | `components/auth/SignInForm.tsx` | Rendered by onboarding + settings sign-in | Reusable form: fields, submit, error box, forgot-password link |
| Settings sign-in screen | New | `app/(tabs)/(d.settings)/sign-in.tsx` | Settings → Account → "Sign in" (signed-out) | Same `SignInForm` in Settings push context |
| `V1RestoreModal` | New | `components/auth/V1RestoreModal.tsx` | After successful sign-in when R2 returns 200 | Bottom-sheet w/ counts. Restore / Skip. Progress inline. Empty-state variant. |
| Restore progress indicator | Part of V1RestoreModal | (same file) | After "Restore favorites" tapped | Inline `ActivityIndicator` + "Restoring favorites…" |
| Restore success toast | N/A — uses `showToast` | `utils/toastUtils.ts` | After merge success | `showToast('Favorites restored', '...', 'done')` |
| Restore failure toast | N/A — uses `showToast` | `utils/toastUtils.ts` | After schema validation failure | `showToast(..., 'error')` |
| Sign-in loading state | Part of sign-in screen | `app/onboarding/sign-in.tsx` | Post-tap, during R2 fetch | Inline spinner; no separate screen |
| Settings → Account section | Modified | `app/(tabs)/(d.settings)/index.tsx` | Settings tab, always visible | Top section. Signed-out: Sign-in row. Signed-in: email + Your data + Sign out. |
| Settings → Your Data screen | New | `app/(tabs)/(d.settings)/data.tsx` | Settings → Account → "Your data" (signed-in) | Export + Import + optional "Restore from Qariah v1" button |
| Export flow | Part of Your Data screen | (same file) | "Export my data" button | Build `QariahUserStateV1` JSON, write to DocumentDirectory, `expo-sharing` share sheet |
| Import flow — picker | Part of Your Data screen | (same file) | "Import from file" button | `expo-document-picker.getDocumentAsync`. Validate via `QariahUserStateV1Schema`. |
| `ImportConfirmModal` | New | `components/auth/ImportConfirmModal.tsx` | After valid file picked | "Import N favorites from [date]?" Confirm / Cancel |
| Import schema-mismatch | Inline + toast | (in Your Data screen) | Invalid JSON / wrong schema | Toast + inline detail |
| `SignOutConfirmModal` | New | `components/auth/SignOutConfirmModal.tsx` | "Sign out" row in Settings → Account | Bottom-sheet confirm |
| `AppleRelayHelpScreen` | New | `app/(tabs)/(d.settings)/apple-relay-help.tsx` | Settings → Your Data → "Can't find my data?" | Static instructions for Apple Hide-My-Email users |

**Total: 13 new or substantially modified screens/components across 10 distinct files (8 new + 2 modified).**

---

## 6. State Machines

### 6.1 Auth State

States: `loading | unauthenticated | authenticated | signingIn | signingOut`

```
                  App boot
                     │
                     ▼
              ┌─────────────┐
              │   loading   │── SecureStore read ──► authenticated
              └─────────────┘                     │
                     │                            │
                     └── no token ───────────────► unauthenticated
                                                  │
                              user taps Sign in ──┘
                                                  │
                                                  ▼
                                          ┌──────────────┐
                                          │  signingIn   │
                                          └──────────────┘
                                                  │
              POST /auth/local/quran OK ──────────┤
                                                  ├── 400/401 ──► unauthenticated
                              runV1MigrationIfNeeded                  (+ inline error)
                                                  │
                                                  ▼
                                            authenticated
                                                  │
                              user taps Sign out ─┤
                                                  ▼
                                            signingOut
                                                  │
                                  flushSyncQueue (3s)
                                                  │
                                            clearTokens()
                                                  │
                                            unauthenticated
```

**Persistence:**
- `loading`: initial on boot.
- `authenticated`: token in SecureStore (existing keys in `services/auth/tokenStore.ts`).
- `unauthenticated`: no token.
- `signingIn` / `signingOut`: ephemeral.

**AuthContext changes:**
- Replace `Auth.signIn()` (QF PKCE) with `qariahApiAuth.signInWithEmailPassword(email, password)`.
- Await `runV1MigrationIfNeeded()` before setting status `authenticated`.
- Expose `userEmail: string | null` (parsed from JWT).

### 6.2 Restore State

Lives in `services/userState/migrationShim.ts` (rewritten). One-shot async function called from `AuthContext` post sign-in.

States: `idle | fetching | merging | done | error | not-found | empty`

```
   idle
    │
    ▼
 fetching ──── fetch R2 ──── 200 + valid JSON ──► merging ──► done
    │                                                          (flag set)
    ├── 200 + schema fail ──► error  (flag NOT set; Sentry)
    ├── 200 + all-empty   ──► empty  (flag set; no merge; modal shows "starting fresh")
    ├── 404               ──► not-found (flag set; silent)
    └── network/timeout   ──► error  (flag NOT set; retry via Settings)
```

**UI surfacing:**
- `fetching`: "Checking your account…" inline spinner on sign-in screen.
- `merging`: "Restoring favorites…" inline in V1RestoreModal.
- `done`: success toast.
- `error` (schema): error toast.
- `error` (network): silent, retry available in Settings.
- `not-found`: silent.
- `empty`: empty-state modal variant.

---

## 7. Out of Scope (Defer to D2 or Later)

| Item | Why deferred |
|---|---|
| D2 Cloudflare Worker for prefs + last-played | Separate infra; Sprint 12 |
| Apple-relay email-OTP lookup endpoint | Requires Worker + email delivery; D2 |
| Collection tab empty-state sign-in CTA | Not essential |
| Deep link triggering sign-in | No product need |
| Forgot-password UI if api-v2 has no reset endpoint | Conditional on OQ-2 |
| Social sign-in (Apple/Google/Facebook/TikTok) | api-v2 endpoints exist but no path back to social-auth v1 state via new v2 social login. Defer until D2 Worker can look up by apple-relay ID |
| Multi-device conflict resolution | D2 Worker with ETag OCC resolves |
| Account deletion / GDPR purge UI | Separate story |
| Post-restore api-v2 `/favourites` pull | Optional (see 3.10); ship if timeline allows |
| Sign-up flow (new account creation in v2) | Not needed for restore story |
| Biometric / Face ID before sign-out | Not needed |
| Token refresh prompt UI | Handled silently by soft sign-out |

---

## 8. Open Questions (Owner Sign-Off Required)

### OQ-1 (HARD BLOCKER): R2 bucket access model for client-side fetch

`sprint-11-plan.md` describes the `qariah-user-migration` R2 bucket as "private; no public-read; no CDN", but the client-side restore code is designed to `fetch()` from `https://qariah-user-migration.{CF_ACCT_ID}.r2.cloudflarestorage.com/migrations/v1/{hash}.json`. A private R2 bucket returns 403 to unauthenticated client fetches.

**Decision needed:**
- (a) Enable R2 public-read on the bucket (all migration JSONs world-readable by anyone who knows or guesses the email-hash URL).
- (b) Create a custom domain pointing to the bucket with public-read.
- (c) Use pre-signed R2 URLs (requires a Worker to generate — pulls D2 work into Sprint 11).
- (d) Sprint plan intended public-read; "private" language refers to unlisted, not unauthenticated.

**Recommended:** Option (a). Sha256(normalize(email)) is an effectively-unguessable key. Favorites data is low-sensitivity. Document in `planning/qariah-user-state-schema.md`. **Blocks S11.3 implementation.**

### OQ-2: Does api-v2 have a password-reset endpoint?

If yes → show "Forgot password?" link → opens a web page via `Linking.openURL`. If no → omit link; error copy says "Contact support."

**Action:** Check api-v2's NestJS controllers for `/auth/forgot-password` or `/auth/reset-password`.

### OQ-3: Settings-context sign-in nav pattern

- (a) Push route within Settings stack (`app/(tabs)/(d.settings)/sign-in.tsx`).
- (b) Modal from root navigator.

**Recommended:** (a). Simpler; no root-nav stack changes. Sign-in is reached deliberately, not globally.

### OQ-4: "Skip for now" semantics

- (a) Permanent skip — must go to Settings → Account to sign in later.
- (b) Persistent reminder banner until signed in or dismissed.

**Recommended:** (a). Settings → Account always shows the sign-in CTA when signed out — re-entry is one tap away. No persistent reminder needed.

### OQ-5: Sign-out pending-favorites copy

- (a) Silently drop the sync queue.
- (b) Block sign-out until flush succeeds (3s timeout) with user-visible "Saving your data…" indicator.

**Recommended:** (b) with 3s timeout. Best-effort flush; proceed after.

---

## Implementation Notes for S11.3 / S11.4 / S11.5

### New files to create

| File | Purpose |
|---|---|
| `services/auth/qariahApiAuth.ts` | api-v2 email/password sign-in + JWT parsing + token persistence (reuses `tokenStore.ts`) |
| `components/auth/SignInForm.tsx` | Shared email/password form |
| `components/auth/V1RestoreModal.tsx` | Bottom-sheet restore confirmation + progress + empty-state |
| `components/auth/ImportConfirmModal.tsx` | Inline modal for import confirmation |
| `components/auth/SignOutConfirmModal.tsx` | Bottom-sheet sign-out confirmation |
| `app/(tabs)/(d.settings)/sign-in.tsx` | Settings-context sign-in screen |
| `app/(tabs)/(d.settings)/data.tsx` | Settings → Your Data |
| `app/(tabs)/(d.settings)/apple-relay-help.tsx` | Static help for Apple Hide-My-Email users |
| `services/userState/exportImport.ts` | Build/parse `QariahUserStateV1` JSON for export/import |

### Files to modify

| File | Change |
|---|---|
| `app/onboarding/index.tsx` | Route "Get started" → `/onboarding/sign-in` |
| `app/onboarding/sign-in.tsx` | Full rewrite — wraps `SignInForm`, runs restore inline |
| `services/auth/AuthContext.tsx` | Rewrite — calls `qariahApiAuth.signInWithEmailPassword()`; awaits `runV1MigrationIfNeeded()`; exposes `userEmail` |
| `services/auth/index.ts` | Add `qariahApiAuth` exports; keep QF exports |
| `services/userState/migrationShim.ts` | Full rewrite — R2 fetch + schema validate + return result for modal |
| `app/(tabs)/(d.settings)/index.tsx` | New top "Account" section conditional on `useAuth().status` |
| `app/(tabs)/(d.settings)/_layout.tsx` | Add Stack.Screen entries for `sign-in`, `data`, `apple-relay-help` |
| `config/featureFlags.ts` | Optional rename comment `qfAuth` → governs api-v2 sign-in (flag value stays `true`) |

### Files that stay unchanged

- `services/auth/qfOAuth.ts`, `pkce.ts`, `config.ts` — kept per fork-discipline. Unused in Sprint 11.
- `services/auth/tokenStore.ts` — reused (same SecureStore key structure for the new JWT).
- `app/onboarding/_layout.tsx`, `app/onboarding/done.tsx` — unchanged.

---

## Data Flow: Sign-In + Restore

```
User types email + password
        │
        ▼
SignInForm.onSubmit()
        │
        ▼
AuthContext.signInWithEmail(email, password)
        │
        ▼
qariahApiAuth.signInWithEmailPassword(email, password)
        │
        ├── POST https://api.qariah.app/auth/local/quran {email, password}
        │      │
        │      api-v2 response: {token, user}
        │      │
        │      tokenStore.saveTokens({accessToken: token, ...})
        │      parse JWT → extract email, userId
        │
        ▼
runV1MigrationIfNeeded(jwtEmail)
        │
        ├── check @qariah:v1RestoreDone → if set, skip
        │
        ├── sha256(normalize(email)) → hash
        │
        ├── fetch(R2_PUBLIC_URL/migrations/v1/{hash}.json)
        │       │
        │       ├── 200 → JSON.parse → QariahUserStateV1Schema.safeParse()
        │       │       │
        │       │       ├── valid + non-empty → V1RestoreModal
        │       │       │       │
        │       │       │       ├── Restore → mergeV1IntoLocalAndServer()
        │       │       │       │       ├── union into useFavoriteRecitersStore
        │       │       │       │       ├── union into surah favorites store
        │       │       │       │       ├── POST merged favorites to api-v2 /favourites
        │       │       │       │       └── set @qariah:v1RestoreDone = '1'
        │       │       │       │
        │       │       │       └── Skip → set flag
        │       │       │
        │       │       ├── valid + empty → empty-state modal → flag set
        │       │       │
        │       │       └── invalid schema → Sentry → flag NOT set
        │       │
        │       ├── 404 → flag set → silent skip
        │       │
        │       └── network error → Sentry → flag NOT set → silent skip (retry via Settings)
        │
        ▼
AuthContext.status = 'authenticated'
        │
        ▼
Navigation:
  - onboarding context → /onboarding/done → /(tabs)/(a.home)
  - settings context → pop back to Settings index
```

---

## Build Sequence (Phased Checklist)

### Phase 1 — Auth service layer (S11.2)

- [ ] Create `services/auth/qariahApiAuth.ts`
- [ ] Rewrite `services/auth/AuthContext.tsx`
- [ ] Update `services/auth/index.ts` exports

### Phase 2 — Sign-in form component

- [ ] Create `components/auth/SignInForm.tsx`

### Phase 3 — Onboarding sign-in screen rewrite (S11.4)

- [ ] Rewrite `app/onboarding/sign-in.tsx`
- [ ] Modify `app/onboarding/index.tsx`

### Phase 4 — Restore modal (S11.3)

- [ ] Rewrite `services/userState/migrationShim.ts`
- [ ] Create `components/auth/V1RestoreModal.tsx`
- [ ] Wire trigger into AuthContext

### Phase 5 — Settings Account section + Settings sign-in (S11.4)

- [ ] Modify `app/(tabs)/(d.settings)/index.tsx`
- [ ] Create `app/(tabs)/(d.settings)/sign-in.tsx`
- [ ] Add Stack.Screen entries
- [ ] Create `components/auth/SignOutConfirmModal.tsx`

### Phase 6 — Settings Your Data (S11.5)

- [ ] Create `app/(tabs)/(d.settings)/data.tsx`
- [ ] Create `services/userState/exportImport.ts`
- [ ] Create `components/auth/ImportConfirmModal.tsx`
- [ ] Create `app/(tabs)/(d.settings)/apple-relay-help.tsx`

### Phase 7 — QA and boot-gate

- [ ] Run test matrix from `sprint-11-plan.md` S11.7 (10 cases)
- [ ] `tsc --noEmit` clean
- [ ] Boot-gate iOS + Android
- [ ] Branding-conformance lint

---

*End of design document.*
