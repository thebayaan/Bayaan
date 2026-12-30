// @ai-generated
import type {
  SharedPhrases,
  VersePhrase,
} from '@/services/content/mutashabihatInstaller';

/** A row of the Shared Phrases list. */
export type SharedPhraseRow =
  | {type: 'phrase'; key: string; phrase: VersePhrase; expanded: boolean}
  | {type: 'verse'; key: string; verse: VersePhrase['verses'][number]}
  | {type: 'source'; key: string; source: string};

/**
 * The list, flat: each phrase, then its verses while it is open. The first
 * phrase, the rarest, is open from the start. `toggled` are the phrases tapped
 * since: open ones closed, closed ones opened.
 */
export function sharedPhraseRows(
  {phrases, sources}: SharedPhrases,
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
  for (const source of sources)
    rows.push({type: 'source', key: `source:${source}`, source});
  return rows;
}
