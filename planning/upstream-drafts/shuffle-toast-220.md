# Draft for Bayaan: tell iOS users what the random recitation started (TECH_DEBT #220)

**Status:** a draft only. Nothing is posted. The owner decides if and when it goes to `thebayaan/Bayaan`.

**Where the Qariah fix is:** branch `qariah/3718-ios-fixes`, file `components/hero/ListenTabTopGrid.tsx`
(`handleShuffle()`), test `components/hero/__tests__/ListenTabTopGrid.shuffleToast.test.tsx`.
`ListenTabTopGrid.tsx` is a Qariah-owned file (the RFC-008 `listenTabTopComponent` seam), so Qariah has no
divergence in an upstream file. When Bayaan takes this change, Qariah has no code to remove.

**Checked against upstream:** `upstream/develop` at `11a074c8` (2026-10-26). `components/hero/RandomRecitationHero.tsx`
still has the Android-only `showToast()` (lines 35-39), and `utils/toastUtils.ts` is the same file in both trees.

## PR title

`fix(hero): show the random-recitation message on iOS too`

## PR body (the text to post)

> **Problem.** On iOS, a tap on the random-recitation hero plays a recitation and shows nothing. The local
> `showToast()` in `components/hero/RandomRecitationHero.tsx` calls `ToastAndroid.show` only when
> `Platform.OS === 'android'`, so iOS users get no message that says what plays. A tester reported it in our
> fork ("I tapped shuffle and something started, but I do not know what").
>
> **Change.**
> - Use the cross-platform `showToast()` from `utils/toastUtils.ts` (burnt, already a dependency) in place of
>   the Android-only helper.
> - Show one message, "Playing {surah} by {reciter}". Remove the "Finding random recitations…" message:
>   `pickRandomRecitations()` is synchronous, so that message never covers a wait. On Android it only delays the
>   useful message by one toast length (Android queues toasts). On iOS, two burnt toasts within a few
>   milliseconds would overlap at the top of the screen.
> - Use the `'error'` preset for the two failure messages, so iOS shows the red indicator and not a checkmark.
> - Play stays instant. There is no confirm step.
>
> **The diff** (about 15 lines in one file):
>
> ```diff
> -import {
> -  View,
> -  Text,
> -  StyleSheet,
> -  Pressable,
> -  ToastAndroid,
> -  Platform,
> -} from 'react-native';
> +import {View, Text, StyleSheet, Pressable} from 'react-native';
> +import {showToast} from '@/utils/toastUtils';
>  ...
> -function showToast(message: string) {
> -  if (Platform.OS === 'android') {
> -    ToastAndroid.show(message, ToastAndroid.SHORT);
> -  }
> -}
>  ...
>        Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium);
> -      showToast(t('randomHero.finding'));
>
>        const picks = pickRandomRecitations(15);
>        if (picks.length === 0) {
> -        showToast(t('randomHero.findFailed'));
> +        showToast(t('randomHero.findFailed'), undefined, 'error');
>          return;
>        }
>  ...
>      } catch (error) {
>        console.error('Error playing random recitation:', error);
> -      showToast(t('randomHero.playFailed'));
> +      showToast(t('randomHero.playFailed'), undefined, 'error');
>      }
> ```
>
> The `randomHero.finding` string is then unused. I left it in the locale files so that this PR does not touch
> the translations; I can remove it in the same PR if you prefer.
>
> **Testing.** A Jest test renders the hero, presses it on `ios` and on `android`, and checks that one toast
> names the surah and the reciter, and that play starts. We checked the same change on a physical iPhone 15 Pro
> (iOS 27, Release build): the message shows at the top and the audio starts. Android shows the same text as
> before, without the "Finding…" toast first.
>
> **If you want to keep the "Finding…" message on Android,** an alternative is to keep it Android-only and add
> only the "Playing…" message on iOS. I did not choose it, because it keeps a platform branch for a message that
> covers no wait.

## Notes for the owner

- One small product change for upstream: Android no longer shows "Finding random recitations…" before
  "Playing …". Qariah's Shuffle tile on `qariah/3718-ios-fixes` already behaves like this.
- The Qariah key `qariah:listenTop.finding` (en and ar) is unused after the Qariah change. It stays in the
  locale files, because the Arabic review pack (`planning/pass-c/arabic-review/`) generates
  `i18n/locales/*/qariah.json`; remove it there and in the JSON together in a later clean-up.
