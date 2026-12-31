// @ai-generated
import type {SharedWording} from '@/hooks/useSharedPhrases';
import type {QfEventProps} from '@/services/analytics/qf/qfEventCatalog';
import type {VersePhrase} from '@/services/content/mutashabihatInstaller';
import type {SimilarVerse} from '@/services/content/similarWordingInstaller';

/** A row of the Shared Phrases list. */
export type SharedPhraseRow =
  | {type: 'phrase'; key: string; phrase: VersePhrase; expanded: boolean}
  | {type: 'verse'; key: string; verse: VersePhrase['verses'][number]}
  | {type: 'similarHeading'; key: string}
  | {type: 'similar'; key: string; verse: SimilarVerse}
  | {type: 'source'; key: string; source: string};

/**
 * The list, flat: each phrase, then its verses while it is open. The first
 * phrase, the rarest, is open from the start. `toggled` are the phrases tapped
 * since: open ones closed, closed ones opened. Under the phrases, the verses
 * with almost the same wording.
 */
export function sharedPhraseRows(
  {phrases, pairs, sources}: SharedWording,
  toggled: ReadonlySet<string>,
): SharedPhraseRow[] {
  const rows: SharedPhraseRow[] = [];
  phrases.forEach((phrase, index) => {
    const expanded = (index === 0) !== toggled.has(phrase.key);
    rows.push({type: 'phrase', key: phrase.key, phrase, expanded});
    if (!expanded) return;
    for (const verse of phrase.verses)
      rows.push({
        type: 'verse',
        key: `${phrase.key}:${verse.verseKey}`,
        verse,
      });
  });
  if (pairs.length) rows.push({type: 'similarHeading', key: 'similar'});
  for (const verse of pairs)
    rows.push({type: 'similar', key: verse.key, verse});
  for (const source of sources)
    rows.push({type: 'source', key: `source:${source}`, source});
  return rows;
}

/**
 * Which of the two lists is being read, by the rows on the screen (`visible`,
 * their indexes). Before the list has said which those are, it is at its top.
 */
export function listOnScreen(
  rows: readonly SharedPhraseRow[],
  visible: readonly number[],
): QfEventProps['shared_phrases_reading_time']['list'] {
  const types = new Set(visible.map(index => rows[index]?.type));
  const phrases = types.has('phrase') || types.has('verse');
  const similar = types.has('similar');
  if (phrases && similar) return 'both';
  if (phrases || similar) return similar ? 'similar_wording' : 'shared_phrases';
  return rows[0]?.type === 'similarHeading'
    ? 'similar_wording'
    : 'shared_phrases';
}
