// @ai-generated
// The cover beside Bayaan Now on Home: a tile in one of the widgets' tints
// with the surah's name, or a symbol for adhkar and playlists. No pictures:
// the backend can pick a tint per moment later; until then the moment's
// reason picks one, and a surah with no reason of its own takes the tint
// the widgets give that surah.
import type {NowMoment, NowReason} from '@/services/bayaanNow/moments';
import {NOW_ADHKAR} from '@/services/bayaanNow/moments';
import {surahGlyphMap} from '@/utils/surahGlyphMap';
import type {HomeSymbolName} from './homeKit';

export type TintName =
  | 'teal'
  | 'violet'
  | 'navy'
  | 'clay'
  | 'green'
  | 'plum'
  | 'slate'
  | 'olive';

/** SurahTint in targets/widgets/Support/WidgetChrome.swift: base, deep. */
export const TINTS: Record<TintName, {base: string; deep: string}> = {
  teal: {base: '#1D6461', deep: '#0F2C2C'},
  violet: {base: '#5645A1', deep: '#1E1838'},
  navy: {base: '#273A6B', deep: '#101A30'},
  clay: {base: '#9A4A2B', deep: '#2E1710'},
  green: {base: '#1F6B47', deep: '#0D2A1D'},
  plum: {base: '#6B2F5A', deep: '#2A1224'},
  slate: {base: '#3B5566', deep: '#14212A'},
  olive: {base: '#5F6332', deep: '#24260F'},
};

/** The widgets' order: surah 1 is teal, surah 2 violet, and so on. */
const SURAH_ORDER: readonly TintName[] = [
  'teal',
  'violet',
  'navy',
  'clay',
  'green',
  'plum',
  'slate',
  'olive',
];

export function surahTint(surahId: number): TintName {
  return SURAH_ORDER[(Math.max(1, surahId) - 1) % SURAH_ORDER.length];
}

const REASON_TINT: Partial<Record<NowReason, TintName>> = {
  friday: 'teal',
  lastHour: 'green',
  night: 'navy',
  bedtime: 'navy',
  morning: 'clay',
  midday: 'olive',
  evening: 'plum',
  qadr: 'violet',
  arafah: 'green',
  ashura: 'slate',
};

export function momentTint(moment: NowMoment): TintName {
  const byReason = REASON_TINT[moment.reason];
  if (byReason) return byReason;
  if (moment.kind === 'surah' || moment.kind === 'bedtime') {
    return surahTint(moment.surahId);
  }
  return 'teal';
}

export type MomentArt =
  | {kind: 'glyph'; glyph: string}
  | {kind: 'symbol'; name: HomeSymbolName};

const ADHKAR_SYMBOL: Record<string, HomeSymbolName> = {
  [NOW_ADHKAR.morning]: 'sun',
  [NOW_ADHKAR.evening]: 'crescent',
  [NOW_ADHKAR.sleep]: 'sleep',
};

/** What the tile shows: the surah's name, else a symbol. */
export function momentArt(moment: NowMoment): MomentArt {
  switch (moment.kind) {
    case 'surah':
    case 'bedtime': {
      const glyph = surahGlyphMap[moment.surahId];
      return glyph ? {kind: 'glyph', glyph} : {kind: 'symbol', name: 'book'};
    }
    case 'adhkar': {
      const symbol = ADHKAR_SYMBOL[moment.superId];
      if (symbol) return {kind: 'symbol', name: symbol};
      // Duas: the last hour of Friday is late afternoon; Arafah is by day.
      return {
        kind: 'symbol',
        name: moment.reason === 'lastHour' ? 'sunset' : 'sun',
      };
    }
    case 'playlist':
      return {kind: 'symbol', name: 'playlist'};
  }
}
