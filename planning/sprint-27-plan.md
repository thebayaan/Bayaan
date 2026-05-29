# Sprint 27 plan — Inline community reflections on Mushaf (Feature 1 only)

**Kicked off:** 2026-05-26
**Branch:** `sprint-27-qariah-community-reflections-inline`
**Worktree:** `~/claude/qariah-v2-sprint-27/`
**Base:** `qariah-main` @ `48014e5` (off-cycle from upstream — see Pre-flight)
**Goal:** Ship Mushaf inline "Community Reflections" toggle, signed-in only, behind a `branding.communityReflectionsProvider` seam.

---

## Context (validated 2026-05-26)

The original Sprint 21 r3 runtime probe (documented at the top of `services/userState/communityReflections.ts`) tried `verse_key`, `verseKey`, `chapter+verse`, `chapter_id+verse_number`, `chapter_id+from+to`, `filter[verse_key]` against `/posts/feed` — all failed. The bracket-array filter syntax (`filter[references][0][chapterId]=X&filter[references][0][from]=N&filter[references][0][to]=N`) was NOT tried.

Today's live probe at `/tmp/probe-qf-live.mjs` confirmed: **the bracket-array filter works** — returned 200 OK + a real reflection for An-Nisa 4:10 against prelive. The Flutter prod app at `~/claude/Qariah-mobile-app-production/lib/utils/endpoints.dart:260` has been shipping this exact filter syntax for months.

This sprint resolves the open TODO that's been documented in the file since Sprint 21.

### Research carryovers

- `/tmp/qariah-v1-reflections-research-2026-05-26.md` — v1 has zero precedent. Greenfield.
- `/tmp/qariah-v2-mushaf-toggle-research-2026-05-26.md` — Translation/Transliteration toggles are Reading-mode-only (Skia/QCF gap deferred indefinitely per user). `VerseItem.tsx:488` is the insertion point.
- `/tmp/qf-reflections-api-research-2026-05-26.md` — supplements the SDK research; superseded by the direct probe.

### Out of scope (explicit, per user — do NOT log as TECH_DEBT or carryover)

- Feature 2 ("My Published Reflections" tab + post edit) — partially shipping via `postsRestore.ts` + PR #43 limit fix.
- Feature 3a/b ("Liked" + "Commented On" tabs) — no local SQLite mirrors.
- Feature 3c (comment edit "Delete & Repost" workaround) — skipped.
- Skia/QCF inline rendering — skipped, no log entry.
- Bottom-sheet detail view on reflection card tap — v1 uses `Linking.openURL` to QuranReflect.com. Sheet can land later if user asks.
- Upstream RFC PR for `communityReflectionsProvider` seam — deferred to Sprint 28 (after Qariah-side E2E validation, RFC-015 pattern).

---

## Stories

### S27.1 — Branding seam: `communityReflectionsProvider`

Add to `config/branding.{js,d.ts}`:

```ts
// branding.d.ts
communityReflectionsProvider?: (
  chapterId: number,
  verseNumber: number,
  locale?: string,
) => Promise<AyahReflection[]>;
```

Default Qariah-side impl in `config/branding.js` uses function-field + lazy `require('../services/userState/communityReflections')` pattern (Sprint 24 standing rule — `app.config.ts` config-time eval safety). Mirrors RFC-009's `translationProvider` + `tafsirProvider` shape.

**Acceptance:** `tsc --noEmit` clean; calling `branding.communityReflectionsProvider(4, 10, 'en')` returns a Promise resolving to the parsed feed entries.

### S27.2 — Mushaf settings toggle

Add `showCommunityReflections: boolean` (default `false`) to `store/mushafSettingsStore.ts` alongside `showTranslation`/`showTransliteration` (line 50-51 pattern). Add the toggle + setter; persist via existing zustand-persist middleware.

Add a Switch row to `components/MushafSettingsContent.tsx` adjacent to the Translation/Transliteration toggles. Label: "Community Reflections". Help text: "Show reflections from QuranReflect under each verse."

**Acceptance:** Toggle persists across app cold-restart. Setting visible in Reading-mode settings panel.

### S27.3 — Service layer: `listCommunityReflectionsByAyah`

Add new function to existing `services/userState/communityReflections.ts`:

```ts
export interface AyahReflection {
  id: number;
  body: string;
  author: {id: number; name?: string; username?: string; avatarUrl?: string; verified?: boolean};
  likesCount: number;
  commentsCount: number;
  isLiked: boolean;
  publishedAt: string;
  estimatedReadingTime?: number;
  languageId?: number;
  languageName?: string;
}

export async function listCommunityReflectionsByAyah(
  chapterId: number,
  verseNumber: number,
  locale?: string,
): Promise<AyahReflection[]> { ... }
```

Internally calls `sdk.quranReflect.v1.raw.postsControllerFeed({query: {...}})` with the validated filter:
- `filter[references][0][chapterId]: chapterId`
- `filter[references][0][from]: verseNumber`
- `filter[references][0][to]: verseNumber`
- `filter[postTypeIds]: 1` (reflections, not lessons)
- `filter[verifiedOnly]: true` (curation gate)
- `tab: 'popular'`
- `languages: locale ? '${locale},en' : 'en'`
- `page: 1`

Wraps in `withQfCall` for the 401-refresh dance. Update the file header doc-comment to mark the open TODO resolved.

Leave existing broken `listPostsByVerse` alone — no callers since Sprint 21 r3 removed the sheet; safe.

**Acceptance:** Live call returns parsed `AyahReflection[]` for An-Nisa 4:10 against prelive with a signed-in user.

### S27.4 — `<AyahCommunityReflections />` subcomponent (NEW)

New file `components/mushaf/AyahCommunityReflections.tsx`:

- Props: `chapterId: number, verseNumber: number, verseKey: string`
- Subscribes to `useMushafSettingsStore(s => s.showCommunityReflections)` + `useUserState().isAuthenticated` (its own subscriptions; do NOT pass through VerseItem's already-bloated 22-dep memo).
- If `!showCommunityReflections` → render `null`.
- If `showCommunityReflections && !isAuthenticated` → render soft sign-in CTA card: "Sign in to see reflections from the community" → tap routes to `/(d.settings)/sign-in`.
- If `showCommunityReflections && isAuthenticated` → lazy-fetch via `branding.communityReflectionsProvider`, cache per-verseKey in a module-local `Map<string, {state: 'loading'|'loaded'|'error', data?: AyahReflection[]}>`. Render reflection cards.
- Tap on a card → `Linking.openURL(\`https://quranreflect.com/posts/${id}\`)`. No new sheet for v1.

Loading state, empty state ("No reflections yet"), error state (silent — log to Sentry).

**Acceptance:** Renders correctly across the three states (anon, loading, loaded) on iOS sim.

### S27.5 — VerseItem wiring

Mount `<AyahCommunityReflections chapterId={...} verseNumber={...} verseKey={...} />` in `components/player/v2/PlayerContent/QuranView/VerseItem.tsx` as a sibling View under the Arabic line, after the Translation/Transliteration blocks (lines 488-509 region). Subscription happens inside the subcomponent; no new VerseItem props.

**Acceptance:** Renders inline under each ayah when toggle is on. Removes cleanly when off.

### S27.6 — Boot-gate + E2E validation

- `tsc --noEmit` ✅
- branding-conformance lint ✅
- iOS sim launch past splash ✅
- Android emulator launch past splash ✅
- E2E manual: sign in (prelive) → open Mushaf → enable toggle → navigate to An-Nisa 4:10 → see community reflection inline → tap → opens QuranReflect.com → disable toggle → reflections removed → sign out → reflections panel shows CTA card.

**Branch stays in isolation (no PR merge) until E2E confirmed.**

---

## Pre-flight (Step 0.5 + Step 1)

- **Active sprints:** none. Branched off `qariah-main` per default.
- **Upstream Bayaan:** 6+ PRs ahead of `qariah-main` (RFC-014/015 merged upstream + #287 follow-ups + #288 SDK 56 roadmap + #290). Weekly sync cron never fired (S26 carryover). **Decision: defer absorption to Sprint 28.** This sprint touches `branding.{js,d.ts}` + `MushafSettingsContent.tsx` + `VerseItem.tsx` which see merge-resolvable conflicts during absorption — not destructive.
- **Open Qariah-authored upstream PRs:** PR #291 (RFC-017 envelope) awaiting Osman review.
- **PR #43:** Today's Sentry fixes (QARIAHV2-7 + QARIAHV2-5) sitting on `qariah/sentry-postsrestore-422`. Zero file overlap with S27. Will land independently.

---

## Branding-conformance

No new hardcoded brand strings. New CTA copy ("Sign in to see reflections from the community", "Community Reflections" label, etc.) uses `branding.appName` if needed but most copy is QF-neutral.

---

## Reserved counters

- DIVERGENCE_LEDGER: 1 new row under "2026-05-26 — Sprint 27" for `branding.communityReflectionsProvider` seam + 1 row for `services/userState/communityReflections.ts` `listCommunityReflectionsByAyah` addition. Both align Bayaan upstream RFC candidacy.
- TECH_DEBT: no new rows planned (Feature 1 is fully self-contained per user direction).
- DATA_VERSION: no bump.

---

## External-state-write claims

- **None.** No R2 catalog mutation. No ops-console writes. No upstream PR this sprint (RFC deferred). No TestFlight upload until E2E validated.
