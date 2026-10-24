<!-- PR title: fix(skia): dispose paragraphs after queued UI draws -->
<!-- Branch: fix/skia-deferred-dispose, base: develop -->

## Summary

A fatal iOS abort, `Attempted to access a disposed object`, when the Mushaf remounts its lines on an orientation change. The Skia paragraph disposes that #300 added run in an effect cleanup, while a draw that Skia already queued on the UI thread can still read those paragraphs. This PR defers the dispose until the UI thread has run every draw that is already queued.

## The bug

- `SkiaLine.tsx:324-325`, `SkiaVerseText.tsx:275-276` and `WBWVerseView.tsx:600-601` call `dispose()` in an effect cleanup.
- react-native-skia's `redraw()` copies the live paragraph pointers into a recorder and queues the draw with `runOnUI` (`sksg/Container.native.ts`). There is no way to cancel that job.
- React can run the cleanup before the UI thread drains that queue. The queued draw then plays a freed paragraph, and the app aborts.
- The orientation key from #312 (`components/mushaf/main.tsx:613`, used at `:1186` and the other list keys) remounts every line in one commit, so a rotation makes the window large.

The most reliable repro we found: read the Mushaf in landscape, switch to an app that is portrait-only, then return through the app switcher while you hold the phone in portrait. The resize commit and the foreground restore land together.

## The fix

New `utils/skiaDeferredDispose.ts`, `disposeAfterPendingDraws(objects)`:

- It queues an empty worklet with `runOnUIAsync` and disposes the objects when that promise settles. `runOnUIAsync` and Skia's `runOnUI` push onto the same worklets UI queue (`react-native-worklets/src/threads.native.ts`), so the barrier runs after every draw that can still hold the objects.
- The barrier captures nothing (`__closure` is `{}`), so no Skia object crosses a runtime boundary.
- A draw queued after the cleanup is safe: Skia commits the newest rendered tree, which already holds the replacement (or nothing).
- `react-native-worklets` is required inside the `try`. Jest suites that render Skia text without a worklets mock then fall back to a direct dispose (the current behaviour) and do not fail at import.

The three cleanups call it. The measurement-only paragraphs (`SkiaLine.tsx:270`, `WBWVerseView.tsx:251`) are never drawn, so they still dispose directly.

Limits, also stated in the helper's comment:

- It holds for canvases without animated (shared-value) props. An animated canvas's mapper can replay the old recorder until the next redraw stops it. I found no shared values in these components or the canvases that render them.
- On iOS, `IOSUIScheduler::scheduleOnUI` runs a batch at once when the caller is already on the main thread, and skips the FIFO queue. A barrier on that path could overtake an earlier batch. This case is unproven either way.
- If an earlier UI job throws and the rest of its batch is dropped, the barrier never settles: the paragraphs leak instead of crashing the app.

## Tests

New `utils/__tests__/skiaDeferredDispose.test.ts`, 8 tests: no synchronous dispose; dispose after the barrier settles (resolve and reject); one barrier with an empty closure (this fails if the Reanimated Babel plugin stops workletizing the barrier); null entries skipped; no barrier for an empty list; direct dispose when worklets is unavailable; one throwing `dispose()` does not skip the others. Jest cannot observe the UI thread, so these tests lock the JS-side order only.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors
- Jest: the new suite plus every suite that renders these components or their parents (`QuranView/__tests__`, `mushaf/skia/__tests__`, `mushaf/reading/__tests__`, `sheets/verse-actions/__tests__`, `AdhkarQuranPassage`, and others): 38 suites, 433 tests pass (3 `*.alldbs` suites skip, as on `develop`). I did not run the full suite.
- `prettier --check` (3.8.1) and ESLint: clean on all five files.
- No Bayaan build and no device run. Device evidence comes from a downstream fork whose copies of these files had the same synchronous disposes: on an iPhone 15 Pro (iOS 27.0), the repro above crashed on a build without the fix and did not crash on a build with it, same device and OS. When we last checked (2026-09-25), the crash reporter had recorded no event of this crash on a build with the fix. One negative run narrows the window; it does not prove the race is gone.

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
