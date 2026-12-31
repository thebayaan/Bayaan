// @ai-generated
import type {ContentKind} from '@/types/content';
import type {ContentRegistry} from './contentRegistry';

/**
 * The editions of one kind a reader may show: installed, not removed by the
 * user, and not withdrawn in the last manifest (its copy goes at the next
 * check). A payload whose install never reached the registry is left out.
 */
export async function installedKeys(
  registry: ContentRegistry,
  kind: ContentKind,
): Promise<string[]> {
  const [rows, {manifest}] = await Promise.all([
    registry.list(),
    registry.getState(),
  ]);
  return rows
    .filter(
      row =>
        row.kind === kind &&
        row.version > 0 &&
        row.installed_at !== null &&
        !row.user_removed &&
        !manifest?.resources.some(
          item => item.key === row.key && item.status === 'withdrawn',
        ),
    )
    .map(row => row.key);
}
