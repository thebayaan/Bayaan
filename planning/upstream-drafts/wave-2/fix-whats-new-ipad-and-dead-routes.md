<!-- PR title: fix: What's New card on iPad, dead route entries, three small fixes -->
<!-- Branch: fix/whats-new-ipad-and-dead-routes, base: develop -->

## Summary

Five small, independent fixes, one commit each:

1. The What's New card keeps its dots and Next button inside the card on iPad.
2. The home and settings stacks stop registering routes that do not exist.
3. Credits: the CC BY-SA licence name keeps its Latin digits in Arabic.
4. Notes: a range note opens with its range title.
5. Default reciter: one tap selects a search result.

## 1. What's New on iPad

`components/modals/WhatsNewOnboarding/index.tsx` sizes the card from module-scope `Dimensions.get('window')` (`:40`) and scales with `react-native-size-matters` (`:19`), which inflates sizes about 2x on an iPad. The card is capped at 72% of the window height, but the pager floor alone (`minHeight: moderateScale(280)`, `:275`) grows to about 550pt, so the dots and the Next button paint below the card's rounded edge. This is from the code; I did not run a Bayaan iPad build.

Fix:

- The three modal files scale with the tablet-capped `@/utils/scale`.
- The card height is budgeted from shared constants. The pager is the only row that can shrink, and its floor is capped at the space the card can spare.
- The card sizes from `useWindowDimensions`, so a rotation or split-view resize does not leave a stale size, and the paged list re-anchors on its current page when the page width changes (`scrollToIndex`, so RTL stays correct).
- The Next button gets `accessibilityRole="button"` and a label.

The order of the rows does not change, and on phones the sizes do not change (`@/utils/scale` only caps tablet widths).

## 2. Dead route entries

`app/(tabs)/(a.home)/_layout.tsx:47-54` registers eight `settings/*` screens, and `(d.settings)/_layout.tsx:60` registers `account`. None of these route files exist (settings live in the settings tab), so expo-router logs a "No route named ..." warning for each in development. The entries go. The `settings:layout.account` string stays in the locale files (`removeUnusedKeys` is off), in case an account screen comes back.

## 3. Credits licence digits

In Arabic the digit post-processor turns "CC BY-SA 4.0" in the Wikipedia credit (`credits.tsx:91`) into "CC BY-SA ٤.٠". That one string now passes `postProcess: []`. #371 also moves this credit; whichever PR merges second keeps the option.

## 4. Range note title

`VerseNoteSheet` builds the verse reference from the payload's `verseKeys`, but the Notes collection (`collection/notes.tsx:97`) does not pass them. A note on 2:255-257 opened from Notes shows "2:255". It now passes `verseKeys`.

## 5. Default reciter search

The result `FlatList` (`default-reciter.tsx:132`) has the default `keyboardShouldPersistTaps` ("never"), so the first tap on a result only closes the keyboard. It is now "handled". The completeness check in `renderItem` (`:73`) also goes: the results already come from `completeReciters`.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors
- No unit tests: no Jest suite covers these files, and the changes are layout and small wiring fixes. I checked fix 3 with a throwaway i18next instance in Arabic: without the option the string ends "٤.٠", with it "4.0".
- `i18next-cli lint`: clean. `prettier --check` (3.8.1): clean on all eight files. ESLint: 4 warnings, down from 7 on `develop` (the old `renderItem` signature).
- #371 also edits the two `_layout.tsx` files and `credits.tsx`. This PR's hunks there are line deletions and one changed line, away from #371's hunks except the credits line noted above.
- No Bayaan build and no device run, so the iPad layout is not checked on a Bayaan build. A downstream fork ships versions of all five fixes.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
