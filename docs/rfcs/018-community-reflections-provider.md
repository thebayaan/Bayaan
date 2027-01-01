# RFC-018: Community-reflections provider + render-slot seams

| Field  | Value                    |
| ------ | ------------------------ |
| Status | Proposed                 |
| Date   | 2026-06-01               |
| Author | Omar Zarka (Qariah fork) |

## Bayaan's own provider (December 2026)

Bayaan now wires both slots itself (`config/branding.js`), with the QuranReflect data behind its backend rather than in the app, which keeps Alt 4's concern (QF credentials in Bayaan source) out of the binary:

- `services/reflections/quranReflectProvider.ts` calls the Bayaan backend (the QF BFF: `branding.qfBffBase`, else `EXPO_PUBLIC_BAYAAN_API_URL`) at `GET /v1/qf/reflections?verse_key=S:A&lang=…&sort=popular&limit=10` (API-key guarded). The backend reads the Quran Foundation gateway feed (`/quran-reflect/v1/posts/feed`) with its own `client_credentials` token (scope `post.read`) and the filters Quran.com uses for its ayah reflections tab: `tab=qdc`, `filter[verifiedOnly]=true`, and both post types, reflections and lessons (`filter[postTypeIds]=1,2`). Each post comes back with its `type` (`reflection` or `lesson`); the backend drops any other type, and so does the provider. The app sends its own language; the backend asks QuranReflect for that language only (`filter[strictLanguages]=true`) and returns the English reflections when an ayah has none in it. The provider reads it with `boundedJsonRequest` (`services/network/boundedHttp.ts`: a 10-second deadline and a 2 MiB cap, the backend's own feed cap), caches successful answers per ayah, language, type and page for five minutes, shares in-flight requests for the same one, and runs at most three requests at once (the popup's first). When the popup asks for an ayah whose inline request is still queued, that request becomes the popup's: it moves to the front of the queue and skips the pause. The inline card passes an `AbortSignal` (`signal` in `CommunityReflectionsRequestOptions`); once every caller of a queued request has aborted (its card unmounted or left the screen), the request leaves the queue unsent. The backend already caches, serves stale pages and sends `Retry-After`, so the provider keeps two failure states only: `pausedUntil` and `stopped`. **Any single failure pauses every inline card**, on every ayah, for the backend's `Retry-After`, or for 30 seconds when there is none (a 503 without the header, a timeout, a malformed body), 15 minutes at most; a request already queued when the pause starts is dropped too. A refused API key (401, 403) or reflections turned off on the backend (`QF_REFLECTIONS_DISABLED`) stop requests for the session. Failed answers are not cached per ayah. Rejections are `ReflectionsError`s with a typed `code` (`unconfigured`, `refused`, `disabled`, `paused`, `unavailable` with its HTTP `status`, `network`, `malformed`, `aborted`). A failure during a pause carries `resumed`, a promise that resolves when the pause ends (one timer in the provider). The popup passes the provider's new optional `{refresh: true}` (`CommunityReflectionsRequestOptions`), so opening it, or its Retry button, asks again past the pause.
- The popup shows reflections and lessons in two tabs, because the provider also has `listByType(surahNumber, ayahNumber, type, page, locale?, options?)`, which resolves to `{reflections, more}`: one page of one type, asked for with `type=reflection` or `type=lesson` (and `page`) on the same route, so each tab pages through its own posts. It shares the provider's cache, request slots and pause. The Lessons tab asks only when it is first opened. `listByType` is optional: with a fork's provider that lacks it, the popup shows the one list the provider returns, as before.
- `components/mushaf/QuranReflectAyahReflection.tsx` is the inline slot. A row asks only after it has been on screen (`isVisible`) for 400 ms without a break, so rows drawn ahead of the reader, neighbouring pages and a fast scroll send no requests. It shows the most popular reflection, four lines, its author, and a separate "Read on QuranReflect" link to the post, so screen readers read the excerpt as text. The card sits inside the verse row's Pressable, which VoiceOver reads as one element, so the card also hands its link to the row (`components/mushaf/reflectionLinkAction.ts`) and the row offers it as a custom accessibility action ("Open … on QuranReflect") beside its tap and long-press. A lesson carries a "Lesson" label (درس in Arabic) in place of the "Reflection" heading, and in the popup next to its author where the list is not lessons only; the link's accessibility label says lesson too. It renders nothing while loading, when an ayah has none, or on failure; after a failure the row asks again the next time it is on screen for 400 ms, or, if it stays on screen (the paged reader), when the failure's `resumed` resolves; the provider's pause keeps that cheap. It keeps its answer per ayah and app language, so a language change asks again. The verse row's side of the link lives in `components/mushaf/useReflectionLinkActions.ts`, and the card and the popup share the link check (`https:` only), the link's spoken label and the Lesson chip (`components/mushaf/reflectionCardParts.tsx`).
- A provider MAY set `final` on the error it rejects with (`CommunityReflectionsFailure`) when asking again this session cannot help (Bayaan's provider sets it after a refused API key, reflections turned off on the backend, or no backend configured). The popup then says reflections are unavailable, without Try again. It is optional, so a fork provider that does not set it behaves as before.
- With no backend configured (`EXPO_PUBLIC_BAYAAN_API_URL` and `branding.qfBffBase` unset) both branding getters return `undefined`, so the toggle, the inline card and the action-sheet row stay hidden.
- `config/branding.js` resolves both getters on first read and leaves plain values behind, so verse rows read them without a `require()` or a URL check. With the toggle off, `<AyahCommunityReflections />` costs a verse row one store subscription; the visibility subscription lives in a child that mounts only while the toggle is on. The lists get their visibility from `useListRowVisibility()` (`components/mushaf/reflectionsVisibility.ts`).
- The toggle still defaults to off. It syncs across devices in `settings/mushaf` (`showCommunityReflections`), which needs the bayaan-backend allowlist change deployed before this app change (see `docs/architecture/sync-registry.md`).

## Summary

Add two optional, paired `Branding` slots so a fork can surface community-authored reflections on an ayah without forking the verse-render path:

1. `communityReflectionsProvider?: (surahNumber, ayahNumber, locale?) => Promise<CommunityReflection[]>` — a data fetcher returning verified, popular reflections for one ayah.
2. `ayahCommunityReflectionsComponent?: ComponentType<{surahNumber, ayahNumber}>` — an optional render slot (RFC-008 pattern) mounted under the Arabic line in the player Mushaf list, gated behind a new `MushafSettingsStore.showCommunityReflections` toggle.

When both are unset (Bayaan's default), nothing renders, no toggle row appears, and there is zero behavior change. This is the fifth entry in the XF-NNN multi-tenancy series (RFC-007 `Branding`/`CatalogProvider`, RFC-008 `listenTabTopComponent`, RFC-009 translation/tafsir providers, RFC-013 `initialPlayerVerseKey`).

## Motivation

The Qariah fork ships an inline "Community Reflections" surface: under each ayah's Arabic line in the player Mushaf, an opt-in toggle shows the single top verified, popular reflection sourced from QuranReflect (with a "View N more" deep link), plus a fullscreen popup from the verse long-press action sheet. It is live in production and validated.

To do this Qariah currently diverges on three hot, high-churn files:

- `components/player/v2/PlayerContent/QuranView/VerseItem.tsx` — mounts the inline subcomponent under the Arabic line.
- `components/sheets/VerseActionsSheet.tsx` — adds a "Community Reflections" EXPLORE row + popup screen.
- `store/mushafSettingsStore.ts` + `components/MushafSettingsContent.tsx` — the opt-in toggle.

Plus two Qariah-only files (the inline subcomponent + the QuranReflect service wrapper). The *data source* (QuranReflect) and the *content* are fork-specific, but the **integration points** — "fetch reflections for this ayah" and "render something under the Arabic line" — are generic. Any Bayaan-derived fork wiring its own community-content backend (QuranReflect, Tafsirly, a self-hosted comment service, …) hits the same three integration points and would re-introduce the same divergence on every upstream merge of `VerseItem.tsx` / `VerseActionsSheet.tsx` — both of which change frequently upstream.

This is the same divergence shape RFC-009 resolved for translation/tafsir sources and RFC-008 for the Listen-tab top region: the concrete source/content is fork-specific; the consumer-side hook is small and stable; a provider + render-slot seam makes it pluggable without forks maintaining parallel copies of hot files.

## Decision

### 1. `CommunityReflection` type + provider interface

```ts
// types/CommunityReflection.ts
export interface CommunityReflection {
  id: string;
  author: {name: string; handle: string; verified: boolean};
  body: string;
  likesCount: number;
  commentsCount: number;
  publishedAt: string; // ISO-8601
  url: string; // canonical permalink on the source platform
  language: string; // BCP-47-ish, e.g. 'en', 'ar'
  type?: 'reflection' | 'lesson'; // added December 2026; absent = reflection
}

export type CommunityReflectionsProvider = (
  surahNumber: number,
  ayahNumber: number,
  locale?: string, // user's translation preference; provider may combine `${locale},en`
) => Promise<CommunityReflection[]>;
```

The provider resolves to an array (possibly empty) of reflections for one ayah. It is the provider's job to filter/sort (Qariah's impl returns verified-only, popular-sorted, top-N, language-filtered). Throws/rejects on network or auth/scope errors; the consuming component renders an empty/error state silently. The caller may invoke it freely — caching is the provider's responsibility.

**Provider ↔ component wiring (review reconciliation — the double-fetch question).** The render slot's props are `{surahNumber, ayahNumber}` only — the fetched data is **not** passed down as a prop. The resolution chosen here: `ayahCommunityReflectionsComponent` **calls `branding.communityReflectionsProvider` internally**, keyed on `(surahNumber, ayahNumber)`. So `communityReflectionsProvider` is *both* the gate-predicate (its presence enables the toggle row + the slot) *and* the data source the slot invokes. Because the action-sheet popup (§4) also calls the same provider for the same ayah, the two surfaces would issue two requests — **provider-internal caching is therefore load-bearing, not optional**: a fork's provider MUST de-dupe/cache by `(surahNumber, ayahNumber[, locale])` so the inline slot and the popup share one fetch rather than racing two. This is why the interface above states caching is the provider's responsibility.

The rejected alternative was passing the fetched `CommunityReflection[]` (or the provider itself) down to the component as a prop, which would let `VerseItem` own the fetch + the loading state and hand results to a pure render slot. That keeps the component pure but pushes per-ayah I/O into the hot list item (`VerseItem`) on **every** fork that sets the slot, and couples the slot's prop shape to the data type. We keep the slot self-contained (it fetches via the provider) + lean on provider caching; revisit if a fork needs the host to own the fetch lifecycle.

### 2. Branding slots (additive)

```ts
// config/branding.d.ts
import type {ComponentType} from 'react';
import type {CommunityReflectionsProvider} from '@/types/CommunityReflection';

export interface Branding {
  // …existing fields…

  /**
   * Optional fetcher for community-authored reflections on an ayah.
   * `undefined` (Bayaan default) → the entire community-reflections
   * surface is off (no toggle row, no inline render).
   */
  communityReflectionsProvider?: CommunityReflectionsProvider;

  /**
   * Optional render slot (RFC-008 pattern) mounted under the Arabic
   * line in the player Mushaf list when the user's
   * `showCommunityReflections` toggle is on. `undefined` → nothing
   * renders even if `communityReflectionsProvider` is set (a fork can
   * supply data without UI, e.g. to power only the action-sheet popup).
   */
  ayahCommunityReflectionsComponent?: ComponentType<{
    surahNumber: number;
    ayahNumber: number;
    /** Whether the row is on screen; absent means visible. See §3. */
    isVisible?: boolean;
  }>;
}
```

### 3. Default no-op render + the gated toggle

Upstream ships a default-noop `<AyahCommunityReflections />` that returns `null` when `branding.ayahCommunityReflectionsComponent` is unset. `VerseItem.tsx` mounts it under the Arabic line; the noop makes that free for Bayaan.

**Blast radius (review reconciliation).** `VerseItem` is **not** rendered only by the player's FlashList — it is the shared verse row for **three** callers: the player Mushaf list (`QuranView`), `ContinuousListView`, and `ReadingPageView`. A slot mounted unconditionally in `VerseItem` therefore appears in **all three** surfaces. That is acknowledged and acceptable for Qariah (community reflections under the Arabic line in every verse-list surface is the intended behavior), but the code PR has a knob: `VerseItem` already receives a `source` prop, so a fork that wants the slot in only some surfaces can scope the mount with `source === 'player'` (or whichever subset). **Decision for v1:** mount in all three (gated only on provider + toggle), and document the `source`-prop scoping as the available narrowing rather than baking a subset choice into upstream. A reviewer who wants the slot scoped to the player surface only should say so and the gate becomes `… && source === 'player'`.

`MushafSettingsStore` gains `showCommunityReflections: boolean` (default `false`); `MushafSettingsContent` renders the toggle row **only when `branding.communityReflectionsProvider != null`** — so Bayaan shows no orphan toggle. `VerseItem` gates the render on `branding.communityReflectionsProvider && showCommunityReflections`.

**Hot-path contract (review reconciliation).** Unlike RFC-009's providers (consumed by cold Settings flows), this provider runs **per-ayah on a recycling FlashList**. The slot contract is therefore stricter and MUST be honored by any fork's component + provider:

- **Non-blocking.** The render slot MUST NOT block the list item's render. It fetches asynchronously and renders an empty/placeholder state until data resolves; it never does synchronous I/O in render.
- **Recycling-tolerant.** FlashList recycles `VerseItem` instances — the slot MUST tolerate rapid mount/unmount and `(surahNumber, ayahNumber)` prop churn as a row is reused for a different ayah. In-flight requests for a now-stale ayah MUST be ignored/aborted (key the fetch on the current ayah; drop late responses for a key that no longer matches the mounted props), so a recycled row never shows the previous ayah's reflections.
- **Fetch only what is on screen.** The lists mount rows the reader cannot see: the player list and `ContinuousListView` draw ahead of the viewport, and the paged reader keeps neighbouring pages mounted, each with all its verses. Mount time is therefore not a signal of interest. The slot receives `isVisible`: the FlashLists publish their viewable rows (`onViewableItemsChanged`, `VERTICAL_READER_VIEWABILITY`) and the paged reader marks only the current page visible (`components/mushaf/reflectionsVisibility.ts`). The player list stays mounted while the player is closed and still reports viewable rows, so it publishes none unless the player is open (`sheetMode === 'full'`). A slot that fetches SHOULD start only while `isVisible` is true and cancel when it turns false. The prop is optional and absent means visible, so a fork's slot that ignores it behaves as before.
- **ErrorBoundary at the mount site (recommended).** Because this slot does I/O — unlike RFC-008's slot, which deferred the ErrorBoundary — a throw in a fork's component would otherwise unmount the verse row. Wrapping the slot in an ErrorBoundary at the mount site in `VerseItem` is recommended so a provider/component failure degrades to "no reflections on this ayah" rather than a blank verse. This closes the gap RFC-008 left open, which is more acute here.

### 4. Action-sheet entry (optional, same gate)

`VerseActionsSheet` adds a "Community Reflections" EXPLORE row gated on `branding.communityReflectionsProvider && !isRange`, opening a fullscreen list that reuses the same provider. This is the same gating predicate; no new seam.

## Backwards compatibility

None broken. With both fields unset (Bayaan default): the toggle row never renders, `<AyahCommunityReflections />` returns `null`, the action-sheet row is hidden, and `MushafSettingsStore.showCommunityReflections` is inert. `VerseItem` mounts one extra component that immediately returns `null` — negligible. No store migration (the new boolean defaults `false`). The optional `type` field (December 2026) is additive: a fork provider that never sets it gets reflections rendered exactly as before.

## Alternatives considered

### Alt 1 — Keep it fork-only (status quo)

Forks fork `VerseItem.tsx` + `VerseActionsSheet.tsx` + the settings store/screen.

**Rejected.** `VerseItem.tsx` and `VerseActionsSheet.tsx` are two of the highest-churn files in the player. A fork carrying a render insertion in each lands on the merge-conflict list every sprint — exactly the cost RFC-008/009 exist to remove.

### Alt 2 — Data provider only, no render slot

Ship `communityReflectionsProvider` but let forks fork `VerseItem.tsx` to render it.

**Rejected.** The render insertion point *is* the expensive divergence (it's in the hot file). A data-only seam leaves the worst conflict in place. Pairing the two — provider + render slot — is what collapses the divergence to config-only, the same way RFC-008 paired the Listen-tab slot with its props type.

### Alt 3 — Generic "ayah annotation slot" array

A general `branding.ayahSlots?: ComponentType<{surahNumber, ayahNumber}>[]` that forks fill with arbitrary per-ayah widgets.

**Rejected as premature.** Tempting, but there's exactly one concrete consumer today. A generic slot array needs ordering/keying/layout-arbitration semantics that no current need exercises. If a second per-ayah widget surfaces, generalize then. (Same reasoning RFC-009 used to reject the generic `ContentEditionProvider<T>`.)

### Alt 4 — Bake QuranReflect into Bayaan

Bayaan ships a QuranReflect client and a `branding.communityReflectionsSourceId: 'quranreflect' | …` enum.

**Rejected** for the same reason RFC-008/009 rejected their string-enum alternatives: it puts fork-specific client + auth code permanently in Bayaan source. Qariah's impl needs QF `client_credentials` token plumbing that Bayaan has no reason to carry.

## Consequences

**Positive**
- A fork wires community content via two `config/branding.js` fields + its own provider/component; no fork of `VerseItem.tsx`, `VerseActionsSheet.tsx`, or the settings files.
- Matches RFC-008's component-slot pattern + RFC-009's provider pattern — no new concept.
- Zero behavior change + zero new UI for Bayaan.

**Neutral**
- One new type file, one default-noop component, one boolean on `MushafSettingsStore`, one gated toggle row.

**Negative / risks**
- `ayahCommunityReflectionsComponent` is a "live component in config" field — same precedent as RFC-008's `listenTabTopComponent` (now an established convention).
- The provider interface commits to a per-ayah request shape. If a fork needs batch/prefetch, it extends additively. v1 stays minimal (one ayah per call) — caching is provider-internal.

## How we'll know it worked

- `npx tsc --noEmit` clean after the implementation PR with both fields unset.
- Bayaan's Mushaf renders byte-identically to `develop` (no toggle row, no inline element).
- A fork sets both branding fields + ships its provider/component and the inline reflection renders under the Arabic line + the action-sheet row appears, without modifying any file present in `develop`.
- Qariah's divergence-ledger rows for `VerseItem.tsx` / `VerseActionsSheet.tsx` / `mushafSettingsStore.ts` / `MushafSettingsContent.tsx` flip to "Upstreamed (RFC-018)" and the fork's diff against `upstream/develop` for those paths drops to zero.

## Open questions

1. **Toggle home.** `showCommunityReflections` lives on `MushafSettingsStore` alongside translation/transliteration toggles. Reasonable, but reviewers may prefer a dedicated store or a `branding`-driven default for the initial value. Defaulting `false` matches the translation/transliteration opt-in pattern.
2. **Render-slot props.** v1 passes `{surahNumber, ayahNumber}` only. A future need (theme context, an `onOpenPopup` callback) would be an additive optional prop. Flagging so the prop shape can be bikeshed now rather than later.
3. **Naming.** `communityReflectionsProvider` / `ayahCommunityReflectionsComponent` vs. a shorter `reflectionsProvider`. Matched the descriptive style of `listenTabTopComponent`. Open to bikeshedding.

## Implementation plan

This is a doc-only RFC. If accepted:

1. **Code PR — Bayaan side (~120 LOC):** add `types/CommunityReflection.ts`; add the two `Branding` fields; add the default-noop `<AyahCommunityReflections />`; mount it in `VerseItem.tsx` under the Arabic line gated on the provider + toggle, **wrapped in an ErrorBoundary at the mount site** (hot-path contract), and recognising the mount lands in all three `VerseItem` callers (`QuranView` / `ContinuousListView` / `ReadingPageView`) — scope via the existing `source` prop if a narrower surface is preferred; add `showCommunityReflections` to `MushafSettingsStore` + the gated toggle row in `MushafSettingsContent`; add the gated EXPLORE row + popup shell in `VerseActionsSheet.tsx`. Bayaan branding leaves both fields unset; behavior unchanged.
2. **Code PR — Qariah side (qariah-v2 repo):** ship the QuranReflect-backed provider + the inline component, set both branding fields. Qariah's ledger rows for the four hot files flip to "Upstreamed (RFC-018)".

If the maintainer prefers Alt 2 (data-only), Alt 3 (generic slot array), or Alt 4 (baked-in source), this RFC is withdrawn and a new one opens with the preferred shape.
