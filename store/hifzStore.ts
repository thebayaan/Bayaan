// @ai-generated
import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {persistStorage} from '@/utils/storage';
import {recordDrill, type PairResult} from '@/services/hifz/mutashabihat';
import {
  DEFAULT_HIFZ_PROFILE,
  type AyahRef,
  type HifzProfile,
} from '@/services/hifz/types';
import type {MushafViewMode} from './mushafSettingsStore';

// The hifz coach's own facts, on this phone only: what the reader has
// memorised, their daily amounts, and how each look-alike drill went. Page
// strength and the plan are worked out from the recitation log, not stored.

export interface HifzState {
  profile: HifzProfile;
  /** The reader has saved the setup at least once. */
  setUp: boolean;
  drills: Record<string, PairResult>;
  /** The Mushaf's settings before "Recite from memory" changed them. */
  memoryVisit: {
    recitationHideText: boolean;
    viewMode: MushafViewMode;
  } | null;
  updateProfile: (patch: Partial<HifzProfile>) => void;
  toggleSurah: (surah: number) => void;
  /** The day's sabaq is learnt: move on, and finish the surah at its end. */
  completeSabaq: (ayahEnd: number, ayahCount: number) => void;
  recordDrill: (pairId: string, held: boolean, at: number) => void;
}

export function nextSabaq(
  profile: HifzProfile,
  ayahEnd: number,
  ayahCount: number,
): Pick<HifzProfile, 'sabaq' | 'memorizedSurahs'> {
  const point: AyahRef | null = profile.sabaq;
  if (!point) return profile;
  if (ayahEnd < ayahCount) {
    return {
      sabaq: {surah: point.surah, ayah: ayahEnd + 1},
      memorizedSurahs: profile.memorizedSurahs,
    };
  }
  const memorizedSurahs = profile.memorizedSurahs.includes(point.surah)
    ? profile.memorizedSurahs
    : [...profile.memorizedSurahs, point.surah].sort((a, b) => a - b);
  return {sabaq: null, memorizedSurahs};
}

export const useHifzStore = create<HifzState>()(
  persist(
    set => ({
      profile: DEFAULT_HIFZ_PROFILE,
      setUp: false,
      drills: {},
      memoryVisit: null,
      updateProfile: patch =>
        set(state => ({profile: {...state.profile, ...patch}, setUp: true})),
      toggleSurah: surah =>
        set(state => {
          const held = state.profile.memorizedSurahs;
          const memorizedSurahs = held.includes(surah)
            ? held.filter(s => s !== surah)
            : [...held, surah].sort((a, b) => a - b);
          return {profile: {...state.profile, memorizedSurahs}, setUp: true};
        }),
      completeSabaq: (ayahEnd, ayahCount) =>
        set(state => ({
          profile: {
            ...state.profile,
            ...nextSabaq(state.profile, ayahEnd, ayahCount),
          },
        })),
      recordDrill: (pairId, held, at) =>
        set(state => ({drills: recordDrill(state.drills, pairId, held, at)})),
    }),
    {
      name: 'hifz-store',
      storage: persistStorage(),
      version: 1,
      partialize: state => ({
        profile: state.profile,
        setUp: state.setUp,
        drills: state.drills,
        memoryVisit: state.memoryVisit,
      }),
    },
  ),
);
