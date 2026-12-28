// @ai-generated
// @ai-start
/**
 * How far to move the reader's header title so it sits on the screen's
 * midline, from where it has just been measured. Null leaves it as it is.
 *
 * The title box sits between two equal side items, so the real correction is
 * small. One bigger than `limit` means the header wasn't placed yet when it
 * was measured, and applying it would put the title under the buttons.
 */
export function nextTitleShift({
  x,
  width,
  shift,
  windowWidth,
  limit,
}: {
  /** The title's measured left edge, the current shift included. */
  x: number;
  width: number;
  shift: number;
  windowWidth: number;
  limit: number;
}): number | null {
  if (width <= 0) return null;
  const landed = x - shift + width / 2;
  const next = Math.round((windowWidth / 2 - landed) * 2) / 2;
  if (Math.abs(next) > limit || Math.abs(next - shift) < 0.5) return null;
  return next;
}
// @ai-end
