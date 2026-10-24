<!-- PR title: chore: finish two accepted seams (Follow-Along registry, appStoreId and githubUrl) -->
<!-- Branch: chore/finish-accepted-seams, base: develop -->
## Summary

Small follow-ups to two merged RFCs. Each closes a spot where the seam exists but a call site still bypasses it. **Bayaan's behaviour does not change:** every default is today's value.

1. **RFC-019:** `loadFollowAlongRegistry()` reads `rewayat.has_timestamps` directly, so bundled timings from `branding.timestampLocalSurahList` never reach the Follow-Along registry. It now calls `timestampFetchService.hasSource()`.
2. **RFC-007:** two optional branding keys for the two links that still point at Bayaan in a fork: `appStoreId` (the iOS "Write a Review" link) and `githubUrl` (Settings → "Contribute on GitHub").
3. The two `ShareContent` suites take the share host from `branding.shareBaseUrl`, which `shareUrl()` already reads.

Four commits: one per item, and a short RFC-007 addendum for item 2. About 15 lines of code and 20 lines of type docs; the rest is tests and the RFC note.

## 1. Follow-Along registry (`store/timestampStore.ts`)

`timestampFetchService.hasSource()` ORs the RFC-019 bundled coverage with the R2 `has_timestamps` flag, and `mushafPlayerStore.computeAvailableReciters` already uses it (`store/mushafPlayerStore.ts:1173`). `loadFollowAlongRegistry()` (`store/timestampStore.ts:173`) still tested `rewayat.has_timestamps`. So a rewayat with only bundled timings was missing from `supportedRewayatIds` / `supportedReciterIds`: no Follow-Along badge, no `FollowAlongSheet` suggestion, no verse-action gate, while the player itself could follow along.

The loader now calls `hasSource(rewayat.id)`. `hasSource()` already guards a throwing fork provider. With `timestampLocalSurahList` unset it returns `has_timestamps` of the same rewayat (rewayat ids are unique: 268 ids, 268 distinct, in `data/reciters-fallback.json`), so Bayaan's registry is the same set. `timestampStore.ts` already imports `timestampFetchService`; the change is one condition.

## 2. `appStoreId` and `githubUrl` (`config/branding.d.ts`)

- `utils/reviewUtils.ts:6`: `const APP_STORE_ID = '6648769980'`. #271 moved the Android id to `branding.bundleId.android`; the iOS id stayed a literal. It now reads `branding.appStoreId ?? '6648769980'`.
- Settings `index.tsx:312`: `Linking.openURL('https://github.com/thebayaan/Bayaan')`. It now opens `branding.githubUrl ?? 'https://github.com/thebayaan/Bayaan'`. An AGPL fork needs this row to link its own source.

Both keys are optional, and `config/branding.js` does not change. This is the "field absent + `??` at the call site" default of RFC-015. The commit adds a short addendum to RFC-007 that lists the two keys and their call sites.

## 3. ShareContent tests

`ShareContent.test.tsx` and `ShareContent.units.test.tsx` set `const BASE = 'https://app.thebayaan.com'`. They now use `branding.shareBaseUrl`. For Bayaan the expected strings are the same; a fork with another share host no longer edits the two suites.

## Tests

- New `store/__tests__/timestampStore.registry.test.ts` (3 cases): the unset seam gives the `has_timestamps` set; local coverage on an unflagged rewayat registers it; a throwing provider falls back to the `has_timestamps` set. The second case fails on `develop`.
- New `utils/__tests__/reviewUtils.test.ts` (2 cases): loads `reviewUtils` in an isolated registry without and with `appStoreId`. The override case fails on `develop`. The Settings link has no test: the screen has no test harness, and the change is one `??`.
- Jest, 9 suites, 101 of 101 pass: the three `timestampStore` suites, `reviewUtils`, both `ShareContent` suites, `TimingNumberingService`, `useAyahTracker` (it calls `loadFollowAlongRegistry()`), and `AppInitializer.characterization`. I did not run the full suite on this branch.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors.
- `prettier --check` (3.8.1, the lockfile version): clean on all changed `.ts`/`.tsx` files.
- ESLint on the changed files: the same 4 problems as on `develop` (2 `no-explicit-any` warnings in Settings `index.tsx`, 1 non-null assertion in `ShareContent.units.test.tsx`, the existing `no-empty-interface` error at `branding.d.ts:52`). The new files have none.
- Not run on a device, and no Bayaan build was made. With the keys unset, the two links and the registry compute the same values as before, and the tests above pin that.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
