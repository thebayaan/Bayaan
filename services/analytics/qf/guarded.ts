function report(error: unknown): void {
  if (__DEV__) console.warn('[QfAnalytics]', error);
}

// Run synchronously so events stay ordered, but also contain rejected flushes.
export function guarded(run: () => void | Promise<void>): void | Promise<void> {
  try {
    const result = run();
    if (result) return Promise.resolve(result).catch(report);
  } catch (error) {
    report(error);
  }
}
