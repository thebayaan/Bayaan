// @ai-generated
import type {VerseSpan} from '@/services/content/relatedVersesSnapshot';
import type {RelatedVerses} from '@/services/content/relatedVersesInstaller';

/** Verses listed under each heading before "more". */
export const RELATED_PAGE_SIZE = 20;

/** A row of the Related Verses list. */
export type RelatedVerseRow =
  | {type: 'topic'; key: string; name: string}
  | {type: 'heading'; key: string; name: string}
  | {type: 'verse'; key: string; span: VerseSpan}
  | {
      type: 'more';
      key: string;
      section: string;
      hidden: number;
      expanded: boolean;
    }
  | {type: 'source'; key: string; source: string};

/** The list, flat: the verses of a big topic are hundreds of rows. */
export function relatedVerseRows(
  related: RelatedVerses,
  expanded: ReadonlySet<string>,
): RelatedVerseRow[] {
  const rows: RelatedVerseRow[] = [];
  for (const topic of related.topics) {
    rows.push({type: 'topic', key: topic.key, name: topic.name});
    for (const {key, heading, spans} of topic.sections) {
      if (heading) {
        rows.push({type: 'heading', key: `${key}:heading`, name: heading});
      }
      const isExpanded = expanded.has(key);
      const shown = isExpanded ? spans : spans.slice(0, RELATED_PAGE_SIZE);
      shown.forEach((span, index) =>
        rows.push({type: 'verse', key: `${key}:${index}`, span}),
      );
      if (spans.length > RELATED_PAGE_SIZE) {
        rows.push({
          type: 'more',
          key: `${key}:more`,
          section: key,
          hidden: spans.length - RELATED_PAGE_SIZE,
          expanded: isExpanded,
        });
      }
    }
  }
  for (const source of related.sources) {
    rows.push({type: 'source', key: `source:${source}`, source});
  }
  return rows;
}

/** "2:40", "2:40-41", or "Hafs 2:40-41" in another rewayah's sheet. */
export function relatedVerseRef(
  {surah, from, to}: VerseSpan,
  hafsReferences: boolean,
): string {
  const ref = from === to ? `${surah}:${from}` : `${surah}:${from}-${to}`;
  return hafsReferences ? `Hafs ${ref}` : ref;
}
