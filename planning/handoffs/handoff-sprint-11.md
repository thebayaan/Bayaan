# Handoff — End of Sprint 11

Branch: `sprint-11-qariah-user-data-migration`. Worktree: `~/claude/qariah-v2-sprint-11`. Ready to merge to `qariah-main`.

## Bootstrap (next session)

```bash
cd ~/claude/qariah-v2
git fetch && git status
# If sprint-11 branch is not yet merged:
git checkout qariah-main && git merge sprint-11-qariah-user-data-migration --ff-only
```

## What changed

Sprint 11 shipped the **D1 user-data migration**: 1,573 v1 Qariah users have pre-extracted favorites JSONs on R2, fetched on first QF sign-in to v2, merged into local stores via a Restore modal. Settings → Your Data adds Export + Import + retry for the recovery / concierge path.

See `planning/retro-sprint-11.md` for the full story. Key facts:

- **Migration data**: `pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev/migrations/v1/{sha256(email)}.json` (1,573 keys) + `/by-legacy-id/{User._id}.json` (1,573 mirror keys for the future D2 Worker).
- **Sign-in re-enabled** — onboarding pushes to `/onboarding/sign-in` again (Sprint 5 had hidden it).
- **api-v2 has no passwords** — identity is `(social_media_type, social_media_open_id)` via QF (99.6%) / Apple / Google / FB. Sprint 11 supports QF only; 7 non-QF users go through Settings → Your Data → Import as concierge restore (6 are internal test accounts; 1 real user Marylin Prince — outreach deferred).
- **Canonical schema** — `services/userState/schema.ts` (`QariahUserStateV1`). Shared by extractor, restore, export, import, and future D2 Worker.

## Files of note

| File | Role |
|---|---|
| `services/userState/schema.ts` | Canonical `QariahUserStateV1Schema` (Zod) |
| `services/userState/qfUserInfo.ts` | QF `/userinfo` fetch (returns email) |
| `services/userState/v1Restore.ts` | R2 fetch + validate + merge + flag mgmt |
| `services/userState/exportImport.ts` | Build / pick / validate / commit export JSONs |
| `services/userState/UserStateContext.tsx` | Triggers restore check; renders V1RestoreModal |
| `components/auth/V1RestoreModal.tsx` | Bottom-sheet w/ Restore + Skip |
| `components/auth/ImportConfirmModal.tsx` | Import confirm bottom-sheet |
| `components/auth/SignOutConfirmModal.tsx` | Sign-out confirm bottom-sheet |
| `app/(tabs)/(d.settings)/sign-in.tsx` | Settings-context sign-in screen |
| `app/(tabs)/(d.settings)/data.tsx` | Settings → Your Data screen |
| `app/onboarding/index.tsx` | Welcome — flipped to route to sign-in again |
| `scripts/extract-v1-migration.ts` | Offline migration extractor (run-once) |
| `scripts/verify-v1-migration.ts` | Random-sample verifier |
| `scripts/sprint11-concierge-query.ts` | Re-runnable concierge user query |
| `planning/sprint-11-investigation.md` | Sprint 11 design study |
| `planning/sprint-11-plan.md` | Sprint 11 plan + verified preconditions |
| `planning/sprint-11-flow-design.md` | E2E flow design (some sections superseded by the QF-only pivot — see retro) |
| `planning/sprint-11-concierge-list.md` | 7 non-QF users with R2 URLs + outreach template |
| `planning/retro-sprint-11.md` | Sprint 11 retro |

## Boot-gate status

| Gate | Status |
|---|---|
| `tsc --noEmit` on full project | ✅ clean |
| `expo export --platform ios` | ✅ green |
| `expo export --platform android` | ✅ green |
| Branding-conformance lint | ✅ no findings |
| iOS device launch past splash | Deferred to post-close walkthrough |
| Android emulator launch past splash | Deferred to post-close walkthrough |
| TestFlight build | **Not uploaded** — see "Pre-flight before TestFlight" below |

## Pre-flight before TestFlight

The next TestFlight build (3.2.0 / N) will contain the user-data flow. Before uploading:

1. **Real-device sign-in walkthrough** — sign in to a known v1 QF account, verify the V1RestoreModal appears with correct counts, accept, verify favorites appear on home/collection screens.
2. **Empty-account walkthrough** — sign in to a new QF account, verify silent skip (no modal).
3. **Skip walkthrough** — sign in, tap Skip on the modal, verify `@qariah:v1RestoreDone` is set (no re-prompt on next launch).
4. **Sign-out** — verify local state survives; verify "Sign in to Qariah" reappears in Settings Account.
5. **Settings → Your Data Export** — verify share-sheet opens with `qariah-export-YYYY-MM-DD.json`.
6. **Settings → Your Data Import** — re-import the just-exported file; verify ImportConfirmModal shows correct counts; verify merge is idempotent (no duplicates).
7. **`scripts/verify-v1-migration.ts --samples 30`** — already passed during Sprint 11; re-run to confirm R2 data unchanged.

## D2 (Sprint 12) starts here

Planned scope:
- Cloudflare Worker fronting R2 for ongoing user-state persistence (preferences + last-played).
- Validates Qariah JWT via `JWT_SECRET` from api-v2 (in `.env.db`).
- ETag-based optimistic concurrency.
- Implements **Option α**: email-OTP-verified lookup endpoint so the 7 social-auth-non-QF users (or any future user who can't sign in with their original provider) can self-serve restore. The `migrations/v1/by-legacy-id/{userId}.json` mirror keys already exist for this purpose.

D2 was originally bundled with Sprint 11 ("Sprint 11 = D1 + D2") but split out at owner request — verify D1 in production first.

## Open items (carried into Sprint 12)

- **Marylin Prince outreach** when team is ready (template + R2 URL in `planning/sprint-11-concierge-list.md`).
- **TECH_DEBT #43** (SurahNameV4 typeface race; deferred from Sprint 10).
- **TECH_DEBT #35** (39 remaining ESLint findings → flip rule to `'error'`).
- **Bio CSV ingestion** (deferred from Sprint 6).
- **Phone screenshots** for App Store + Play Store listings.
- Older deferred items — see `planning/handoffs/handoff-sprint-10.md`.

## Standing rules to remember

From Sprint 11:
- **Read the actual API surface before writing client code.** (See retro.)
- **`expo-crypto.digestStringAsync` is async.** Watch out when porting Node-era sync hash patterns.
- **Sidecar AsyncStorage keys (`@qariah:v1*`) for data with no UI** — preserves the data round-trip without premature UI investment.

From earlier sprints — see `CLAUDE.md` hard rules section + each `handoff-sprint-{N}.md`.
