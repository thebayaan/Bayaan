// @ai-generated
import type {ContentInstaller} from '@/types/content';
import type {QuranData} from '@/types/quran';
import {keyFor} from './contentKeys';

export const HAFS_KEY = keyFor('hafs_text', '1');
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
function decode(rows: unknown): QuranData | null {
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
  const data: QuranData = {};
  for (const [id, verse] of Object.entries(bundled)) {
    const text = texts.get(verse.verse_key);
    if (text === undefined) return null;
    if (text === verse.text) {
      data[id] = verse;
      continue;
    }
    const digits = String(verse.ayah_number).replace(
      /\d/g,
      d => '٠١٢٣٤٥٦٧٨٩'[Number(d)],
    );
    // Keep the source separator (including the plain space at 2:72) and marks.
    if (
      !/^[\u0621-\u065f\u0670\u0671\u06d6-\u06ed\u00a0 ]+[ \u00a0][٠-٩]+$/.test(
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

function readInstalled(): QuranData | null {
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
export const quranData = readInstalled() ?? bundled;
let installed = quranData !== bundled;
export function hasInstalledHafs(): boolean {
  return installed;
}

let byKey: Map<string, string> | undefined;
export function hafsText(key: string): string | undefined {
  if (!byKey) {
    byKey = new Map();
    for (const verse of Object.values(quranData))
      byKey.set(verse.verse_key, verse.text);
  }
  return byKey.get(key);
}

export const hafsInstaller: ContentInstaller = {
  kind: 'hafs_text',
  supportsSchemaVersion: version => version === 1,
  async install(key, envelope) {
    const {snapshot} = envelope;
    if (
      key !== HAFS_KEY ||
      envelope.key !== key ||
      envelope.source !== 'qf' ||
      snapshot.resource_group !== 'quran_core' ||
      snapshot.resource_id !== 1 ||
      snapshot.schema_version !== 1 ||
      !decode(snapshot.records)
    )
      throw new Error('invalid_hafs_snapshot');
    // The engine has verified the ticket hash. Replace only a complete edition.
    device().set(CACHE_KEY, JSON.stringify(snapshot.records));
    installed = true;
    return undefined;
  },
  async remove(key) {
    if (key !== HAFS_KEY) return;
    device().remove(CACHE_KEY);
    installed = false;
  },
  async onWithdrawn() {},
};
