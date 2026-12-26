function report(error: unknown): void {
  if (__DEV__) console.warn('[QfAnalytics]', error);
}

// Run synchronously so events stay ordered, but also contain rejected flushes.
export function guarded<Args extends unknown[]>(
  run: (...args: Args) => void | Promise<void>,
  ...args: Args
): void | Promise<void> {
  try {
    const result = run(...args);
    if (result) return Promise.resolve(result).catch(report);
  } catch (error) {
    report(error);
  }
}
