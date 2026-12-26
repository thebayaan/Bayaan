export async function waitUntil(
  deadline: number | undefined,
  ...tasks: Promise<unknown>[]
) {
  // Observe late failures even if the caller has already spent the budget.
  const settled = Promise.allSettled(tasks);
  if (deadline === undefined) {
    await settled;
    return;
  }
  const remaining = deadline - Date.now();
  if (remaining <= 0) return;
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    await Promise.race([
      settled,
      new Promise(resolve => {
        timer = setTimeout(resolve, remaining);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}
