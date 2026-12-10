// @ai-generated
/**
 * `page_location` for app screens. The standard (§3.2) asks for the full
 * URL on the web and prescribes nothing for apps, so Bayaan sends
 * `<scheme>://<route>`, built from the expo-router route pattern rather than
 * the path: dynamic segments stay as `[id]`, so no ID or token is ever sent
 * in it. Content is identified by each event's own parameters.
 *
 * Group segments are dropped, except a tab group, which keeps its name
 * without the sort prefix: `(tabs)/(a.home)/reciter/[id]` → `home/reciter/[id]`.
 */
export function routeFromSegments(segments: readonly string[]): string {
  const parts: string[] = [];
  for (const segment of segments) {
    const group = /^\((.+)\)$/.exec(segment);
    if (!group) {
      parts.push(segment);
      continue;
    }
    const dot = group[1].indexOf('.');
    if (dot !== -1) parts.push(group[1].slice(dot + 1));
  }
  return parts.join('/') || 'index';
}
