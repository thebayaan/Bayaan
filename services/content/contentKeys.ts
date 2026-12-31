import type {ContentKind} from '@/types/content';

// The one place that knows how a content key encodes its kind and id:
// `qf:<group>:<id>`, for example qf:translations:20 or qf:tafsirs:169.
export const KEY_PREFIX: Readonly<Record<ContentKind, string>> = {
  hafs_text: 'qf:quran_core:', // @ai
  tafsir: 'qf:tafsirs:',
  chapter_info: 'qf:chapter_infos:',
  related_verses: 'qf:related_verses:', // @ai
  mutashabihat: 'qf:mutashabihat:', // @ai
  similar_wording: 'qf:similar_wording:', // @ai
  translation: 'qf:translations:',
  wbw_translation: 'qf:word_by_word_translations:', // @ai
  wbw_transliteration: 'qf:word_by_word_transliterations:', // @ai
};

const KINDS = Object.keys(KEY_PREFIX) as ContentKind[];

// A kind this build knows, as the manifest and the registry spell it. @ai
export function isContentKind(value: unknown): value is ContentKind {
  return KINDS.some(kind => kind === value); // @ai
}

export function kindForKey(key: string): ContentKind | null {
  return KINDS.find(kind => key.startsWith(KEY_PREFIX[kind])) ?? null;
}

// The edition id the local databases store (the bare QF id).
export function idFromKey(key: string): string {
  const kind = kindForKey(key);
  return kind
    ? key.slice(KEY_PREFIX[kind].length)
    : key.slice(key.lastIndexOf(':') + 1);
}

export function keyFor(kind: ContentKind, id: string): string {
  return KEY_PREFIX[kind] + id;
}
