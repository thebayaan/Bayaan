<!-- PR title: fix(mushaf): keep the Android landscape page clear of the navigation bar -->
<!-- Branch: not made yet. Base: develop after B7 (fix/mushaf-phone-landscape) merges. -->
<!-- Qariah notes (delete before you post):
     - Qariah TECH_DEBT #377, fork commit baf40cfe on qariah/3718-android-reader-fixes.
     - B7 (wave 2) gates the side insets to iOS (`insetsAreCutout = Platform.OS === 'ios'`). The
       wave-2 trigger task posts B7 as it is, so this is a follow-up PR, not an edit of B7.
     - If B7 is not merged when you post this, fold the change into B7 instead and say so in B7. -->

## Summary

In phone landscape on Android, the Mushaf page goes under the navigation bar. The reader draws edge to edge, and with 2-button or 3-button navigation the bar is on one side of the screen in landscape (48 dp on a Pixel 3: on the right at rotation 90, on the left at rotation 270). The bar is translucent, so the first word of a line in the paged Mushaf view is hidden under it.

Since the phone-landscape cutout fix (the previous PR in this series), `getMushafLayout` uses the left/right safe-area insets on iOS only. On Android `react-native-safe-area-context` reports the same bar, and a display cutout, in those insets. This PR uses them on both platforms.

## Change

- `components/mushaf/constants.ts`: the phone-landscape branch reads `insets.left` and `insets.right` on both platforms. The `Platform` import goes. `screenWidth` stays the full window width, so pager snapping does not change.
- `components/mushaf/__tests__/mushafLayout.test.ts`: the "Android guard" test changes to tests for the bar on the right and on the left, gesture navigation (no side inset, nothing moves), iOS parity and portrait.

Cost: the glyphs follow `contentWidth`, so with a side bar they are about 6% smaller in landscape on a Pixel 3 (contentWidth 769 → 721 dp). Gesture navigation has no side inset in landscape, so nothing changes there. Portrait and iPad do not change.

## Verification

- Jest: `components/mushaf/__tests__/mushafLayout.test.ts` passes (21 tests).
- A downstream fork shipped this change. Its release build on a Pixel 3 (Android 12, 2-button navigation), Mushaf + Horizontal, page 50: at rotation 90 the first word of 3:1 ends at x 1998 px, left of the bar at 2028 px; at rotation 270 the text starts right of the bar (0–132 px); one swipe each way lands on page 51 and back on 50 with no strip of the next page. No Bayaan build.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written lines are marked with `// @ai`
