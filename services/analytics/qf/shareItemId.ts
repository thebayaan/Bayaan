/** Verse key or the shared item's path without the content type or query. */
export function shareItemId(url: string): string | undefined {
  let path: string;
  try {
    path = new URL(url).pathname;
  } catch {
    return undefined;
  }
  const verse = /^\/quran\/(\d+)\/(\d+)\/?$/.exec(path);
  if (verse) return `${verse[1]}:${verse[2]}`;
  const rest = path.split('/').filter(Boolean).slice(1).join('/');
  return rest || undefined;
}
