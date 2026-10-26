<!-- PR title: fix(reader): keep FlashList's initialScrollIndex on its row while the rows are measured -->
<!-- Branch: not made yet. Base: develop. -->
<!-- Qariah notes (delete before you post):
     - Qariah TECH_DEBT #376, fork commit b6ee2fa3 on qariah/3718-android-reader-fixes.
     - Bayaan has no inline reflections, so its error is smaller. Ask Osman first whether he wants the
       patch or a FlashList bump to 2.3.x (item 1 below is not in any FlashList release yet).
     - Do not post before the owner says so (upstream waves, planning/upstream-drafts/waves.md). -->

## Summary

The continuous reading list (`components/mushaf/reading/ContinuousListView.tsx`) mounts with `initialScrollIndex` at the first verse of the page. Until the rows are measured, FlashList estimates them. In each progressive render it recomputes the rows above the target with the new estimate, so the target row moves. FlashList 2.0.2 reads the target offset before that recompute, so its internal scroll offset keeps the value of the previous render. Its `maintainVisibleContentPosition` then takes a reference row from that wrong offset and scrolls by the error when the row goes to its real place.

A downstream fork measured it on a Pixel 3 (Android 12), with tall rows (translation plus an inline card): the reader was on page 50 (3:1), and a restore opened it on page 25 (2:164). The internal offset was 162982 against a real 120506, and the correction was −50408. The rows after the target also kept their old positions, so the visible-row search could return rows far from the target.

## Change

`patches/@shopify+flash-list+2.0.2.patch` changes `RecyclerViewManager.applyInitialScrollAdjustment` in `dist/` (the file Metro bundles) and in `src/`:

1. Recompute all the rows, not only the rows up to the target, so the rows after the target move with it.
2. Read the target offset after the recompute. This is Shopify/flash-list#2133, released in FlashList 2.3.0.

`patches/__tests__/flash-list-initial-scroll-offset.test.ts` drives the installed `RecyclerViewManager` without React. On the unpatched package the offset test fails (60537 against 192097).

## Verification

- Jest: the new test passes with the patch and fails without it.
- Downstream release build on a Pixel 3, list view, vertical, page 50, three force-stop restores: page 50 each time (before: page 25 each time). The largest `maintainVisibleContentPosition` correction in those runs was 519 px (before: −50408).
- No Bayaan build.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes
