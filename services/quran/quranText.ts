// @ai-generated
import type {QuranData} from '@/types/quran';

// Allow isolated corrections (<0.2% of verses). A wider revision needs a
// reviewed bundle update, not a silent change to an installed edition.
const MAX_CHANGED_VERSES = 10;
// Bump when validation changes independently of the verse limit.
const VALIDATOR_VERSION = 1;
export const HAFS_VALIDATION = `${MAX_CHANGED_VERSES}:${VALIDATOR_VERSION}`;
const CACHE_KEY = 'verses-v1';
const bundled = require('@/data/quran.json') as QuranData;

let storage: import('react-native-mmkv').MMKV | undefined;
function device() {
  // The native module itself can be unavailable. Load it inside the fallback.
  const {createMMKV} =
    require('react-native-mmkv') as typeof import('react-native-mmkv');
  return (storage ??= createMMKV({id: 'hafs-text'}));
}

// Validate the installed copy too. Only text comes from the network: the
// bundle owns the canonical keys, ids, order and all other verse metadata.
function decode(rows: unknown): QuranData | 'rejected' | null {
  if (!Array.isArray(rows) || rows.length !== 6236) return null;
  const texts = new Map<string, string>();
  for (const row of rows) {
    if (
      typeof row?.verse_key !== 'string' ||
      typeof row.text_qpc_hafs !== 'string'
    )
      return null;
    texts.set(row.verse_key, row.text_qpc_hafs);
  }
  if (texts.size !== rows.length) return null;
  let changed = 0;
  const data: QuranData = {};
  for (const [id, verse] of Object.entries(bundled)) {
    const text = texts.get(verse.verse_key);
    if (text === undefined) return null;
    if (text === verse.text) {
      data[id] = verse;
      continue;
    }
    if (++changed > MAX_CHANGED_VERSES) return 'rejected';
    const digits = String(verse.ayah_number).replace(
      /\d/g,
      d => '٠١٢٣٤٥٦٧٨٩'[Number(d)],
    );
    // Keep the source separator (including the plain space at 2:72) and marks.
    if (
      !/^(?:[\u0621-\u065f]|[\u0670-\u0671]|[\u06d6-\u06ed]|[\u00a0 ])+[ \u00a0][٠-٩]+$/.test(
        text,
      ) ||
      !/[ء-غف-يٱ]/.test(text) ||
      text.split(/[ \u00a0]/).pop() !== digits
    )
      return null;
    data[id] = {...verse, text};
  }
  return data;
}

function readInstalled(): QuranData | 'rejected' | null {
  if (process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED !== 'true') return null;
  try {
    const raw = device().getString(CACHE_KEY);
    return raw ? decode(JSON.parse(raw)) : null;
  } catch {
    return null;
  }
}

// The sheets and enhanced verse indexes are built once at module load. All
// readers use one edition for this launch, even if a download finishes later.
let selected: QuranData | undefined;
let cache: 'installed' | 'missing' | 'rejected' = 'missing';
export function quranData(): QuranData {
  if (!selected) {
    const copy = readInstalled();
    if (copy && copy !== 'rejected') {
      selected = copy;
      cache = 'installed';
    } else {
      selected = bundled;
      cache = copy ?? 'missing';
    }
  }
  return selected;
}
export function hafsCacheStatus() {
  quranData();
  return cache;
}

let byKey: Map<string, string> | undefined;
export function hafsText(key: string): string | undefined {
  if (!byKey) {
    byKey = new Map();
    for (const verse of Object.values(quranData()))
      byKey.set(verse.verse_key, verse.text);
  }
  return byKey.get(key);
}

export function storeHafs(records: unknown): 'installed' | 'rejected' {
  const data = decode(records);
  if (data === 'rejected') return 'rejected';
  if (!data) throw new Error('invalid_hafs_snapshot');
  // Pin this launch's edition before changing the next launch's copy.
  quranData();
  device().set(CACHE_KEY, JSON.stringify(records));
  cache = 'installed';
  return cache;
}

export function removeHafs() {
  quranData();
  device().remove(CACHE_KEY);
  cache = 'missing';
}
