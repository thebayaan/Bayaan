import {runOnUIAsync} from 'react-native-worklets';

/**
 * An object that owns Skia native memory and exposes the JSI `dispose()`.
 * `SkParagraph`, `SkImage`, `SkPaint` and `SkFont` all match this shape.
 */
export interface SkiaDisposable {
  dispose: () => void;
}

/**
 * An empty worklet. It captures no value, so nothing crosses the runtime
 * boundary. It occupies one slot in the worklets UI queue and does no work.
 */
const uiQueueBarrier = () => {
  'worklet';
};

/**
 * Disposes Skia objects after the UI thread runs every draw that is already in
 * the worklets UI queue.
 *
 * Use this for an object that a `<Canvas>` renders. Dispose a
 * measurement-only object directly, because no draw ever holds it.
 *
 * ## The defect this closes (GH #458, Sentry QARIAHV2-3X)
 *
 * - `@shopify/react-native-skia` renders through `SkiaSGRoot.render()`. That
 *   method is `async` (`sksg/Reconciler.ts`), so its `redraw()` call lands in
 *   a microtask after the React commit.
 * - `redraw()` copies the live `SkParagraph` pointers into a recorder. It then
 *   queues the draw on the UI thread with `Rea.runOnUI`
 *   (`sksg/Container.native.ts`). The library offers no way to cancel that
 *   job, and `Container.unmount()` only sets a flag.
 * - React destroys the effects of a changed or deleted subtree before the UI
 *   thread drains that queue. A direct `dispose()` in an effect cleanup
 *   therefore frees a paragraph that a queued draw still holds.
 * - The UI thread then calls `recorder.play(picture)` on freed memory. The app
 *   aborts with `Attempted to access a disposed object`. A rotation of the
 *   Mushaf is the reliable trigger, because the orientation key in
 *   `components/mushaf/main.tsx` rebuilds every line in one commit.
 *
 * ## Why the barrier is correct
 *
 * `runOnUIAsync` pushes onto the same `runOnUIQueue` array that Skia's
 * `runOnUI` uses (`react-native-worklets/src/threads.native.ts`). The UI
 * thread replays that queue in push order, and the native `UIScheduler` keeps
 * the batches in order too. A barrier that the cleanup queues therefore runs
 * after every draw that can still hold the object.
 *
 * A draw that the app queues AFTER the cleanup is safe. React updates the
 * Skia scene graph in the layout phase, before it runs the effect cleanups, so
 * a later draw reads the new objects.
 *
 * The promise resolves back on the JS thread. The object never crosses a
 * runtime boundary.
 */
export function disposeAfterPendingDraws(
  objects: ReadonlyArray<SkiaDisposable | null | undefined>,
): void {
  const live = objects.filter(
    (object): object is SkiaDisposable => object != null,
  );
  if (live.length === 0) {
    return;
  }

  const disposeAll = () => {
    for (const object of live) {
      try {
        object.dispose();
      } catch {
        // The object is already gone. There is nothing left to free.
      }
    }
  };

  try {
    runOnUIAsync(uiQueueBarrier).then(disposeAll, disposeAll);
  } catch {
    // The worklets runtime is unavailable, so no UI-thread draw is in flight.
    // Dispose now. This is the pre-fix behaviour.
    disposeAll();
  }
}
