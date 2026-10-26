<!-- PR title: chore(deps): bump react-native-screens to 4.30.0 (dropped tab taps on iOS 26.1+) -->
<!-- Branch: chore/deps-react-native-screens-4-30, base: develop -->
## Summary

A one-line dependency bump: `react-native-screens` `~4.29.0` → `~4.30.0`. 4.30.0 contains software-mansion/react-native-screens#4862, a fix for a dropped tab selection on iOS 26.1+. After the drop, the visible tab ignores every tap.

You may prefer to do this bump yourself, together with the `pod install` it needs (see "Not in this PR"). That is fine with me: close this PR if so.

## The bug in 4.29.0

On the `UITab` path (iOS 26.1+), `RNSTabBarController` marks a user selection with a flag (`_isHandlingUserTabSelection`) that it sets in `tabBarController:shouldSelectTab:` and reads in `didSelectTab:`. Every container update (`-performContainerUpdate`, after each Fabric mount transaction) clears that flag. When a mount transaction lands between the two callbacks, `didSelectTab:` treats the user selection as programmatic and sends no `onTabSelected`:

- UIKit shows the new tab as selected.
- JS still has the previous tab as focused.
- expo-router gives each tab that JS does not see as focused `pointerEvents: 'none'`, so the visible tab takes no touches until a later tab change.

The upstream report (software-mansion/react-native-screens#4855) is a tab with `role: 'search'` and `automaticallyActivatesSearch`. That is the setup in `app/(tabs)/_layout.tsx` since 43d87e55 (the detached search tab on iOS 27). A change of the `NativeTabs.BottomAccessory` content (the mini player appears or goes away) can also cause the mount transaction: a downstream fork that carries this tab layout saw the Home tab ignore every tap after "Clear cache" on iOS 27, until two more tab changes. The library authors saw the race on iOS 27.0 and not on iOS 26.5.

#4862 inverts the filter: the controller marks its own `setTabs:` / `selectedTab` writes and treats every other `didSelectTab:` as a user selection, so no flag stays set across the asynchronous window.

## Checks on 4.30.0

- npm: `react-native-screens@4.30.0` exists (published 2026-10-13). Its peer dependencies are `react: '*'` and `react-native: '*'`, the same as 4.29.0, and its dependencies are unchanged (`react-freeze`, `warn-once`). `expo-router` 57 asks for `react-native-screens: ^4.26.0`, so 4.30.0 is in range.
- Source: `ios/tabs/host/RNSTabBarController.mm` at tag `4.29.0` has `_isHandlingUserTabSelection` (6 hits). At tag `4.30.0` it has `_isApplyingProgrammaticTabSelection` (7 hits), which is the #4862 change. The 4.30.0 release notes list #4862, and also #4890, the follow-up for a #4862 regression when the More tab is active.
- The pin stays in `expo.install.exclude`, so `expo install --fix` keeps it.
- The lockfile diff is only the `react-native-screens` entries (range, version, `resolved`, `integrity`). I made it with `npm install react-native-screens@~4.30.0 --package-lock-only --ignore-scripts`. The `integrity` value matches `npm view react-native-screens@4.30.0 dist.integrity`.

## Other changes in 4.30.0 to look at on a device

4.30.0 is a larger release than its version number suggests. Two items touch what Bayaan uses:

- #4757: on iOS 26+, a screen under an opaque navigation bar is now laid out through the safe area, not through `edgesForExtendedLayout`. Bayaan's tab stacks use transparent headers when `USE_GLASS` is true (iOS 26+), so I expect no change there, but I did not check each screen.
- #4724 / #4889 / #4890: other `Tabs` fixes on the `UITab` path. Worth a look at the detached search tab from 43d87e55 on iOS 27.

## Not in this PR

- `ios/Podfile.lock`: the `RNScreens` entries and the spec checksum need a local `pod install`, as in 7823c13c. I did not run `pod install`. Until someone commits that result, each `pod install` leaves `ios/Podfile.lock` modified.
- No device build. I did not run this bump on a Bayaan build on iOS or Android. The downstream fork above ships the #4862 change as a patch on 4.29.0 (byte-identical `RNSTabBarController.mm`), and the tab tap works there on iOS 27, but that is not a run of 4.30.0.

## Verification

- `prettier --check package.json` (3.8.1, the lockfile version): clean.
- `git diff develop --stat`: `package.json` (1 line), `package-lock.json` (4 lines).
- No TypeScript or Jest change: no Bayaan source imports `react-native-screens` directly (expo-router does).

## Checklist

- [x] Ran prettier on all changed files
- [ ] Ran `npx tsc --noEmit`: not meaningful here (no source change; my local `node_modules` still has 4.29.0)
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes (no code blocks; dependency metadata only)

🤖 Generated with [Claude Code](https://claude.com/claude-code)
