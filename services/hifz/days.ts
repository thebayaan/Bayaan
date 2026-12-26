// @ai-generated
export const DAY_MS = 24 * 60 * 60 * 1000;

/** The local calendar day of a time, as a sortable number (days since 1970). */
export function dayNumber(at: number): number {
  const d = new Date(at);
  return Math.floor(
    Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / DAY_MS,
  );
}

/** Local midnight at the start of the day of `at`. */
export function startOfDay(at: number): number {
  const d = new Date(at);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
}
