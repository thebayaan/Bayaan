import {create} from 'zustand';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {persist} from 'zustand/middleware';
import {Reciter} from '@/data/reciterData';
import {persistStorage} from '@/utils/storage'; // @ai

interface FavoriteReciterWithTimestamp extends Reciter {
  favoritedAt: number;
}

interface FavoriteRecitersState {
  favoriteReciterIds: string[];
  favoriteReciters: Record<string, FavoriteReciterWithTimestamp>;
  addFavoriteReciter: (reciter: Reciter) => void;
  removeFavoriteReciter: (reciterId: string) => void;
  toggleFavoriteReciter: (reciter: Reciter) => void;
  isFavoriteReciter: (reciterId: string) => boolean;
  getFavoriteReciter: (
    reciterId: string,
  ) => FavoriteReciterWithTimestamp | undefined;
  getFavoriteReciters: () => FavoriteReciterWithTimestamp[];
  reset: () => void;
}

export const useFavoriteRecitersStore = create<FavoriteRecitersState>()(
  persist(
    (set, get) => ({
      favoriteReciterIds: [],
      favoriteReciters: {},

      addFavoriteReciter: (reciter: Reciter) => {
        // @ai: sync writes with setState, so only a person's tap sends
        if (!get().favoriteReciterIds.includes(reciter.id))
          qfAction('reciter_favorited', {recitation_id: reciter.id});
        set(state => {
          if (state.favoriteReciterIds.includes(reciter.id)) {
            return state;
          }

          const reciterWithTimestamp: FavoriteReciterWithTimestamp = {
            ...reciter,
            favoritedAt: Date.now(),
          };

          return {
            favoriteReciterIds: [...state.favoriteReciterIds, reciter.id],
            favoriteReciters: {
              ...state.favoriteReciters,
              [reciter.id]: reciterWithTimestamp,
            },
          };
        });
      },

      removeFavoriteReciter: (reciterId: string) => {
        // @ai
        if (get().favoriteReciterIds.includes(reciterId))
          qfAction('reciter_unfavorited', {recitation_id: reciterId});
        set(state => ({
          favoriteReciterIds: state.favoriteReciterIds.filter(
            id => id !== reciterId,
          ),
          favoriteReciters: Object.fromEntries(
            Object.entries(state.favoriteReciters).filter(
              ([id]) => id !== reciterId,
            ),
          ),
        }));
      },

      toggleFavoriteReciter: (reciter: Reciter) => {
        const state = get();
        if (state.isFavoriteReciter(reciter.id)) {
          state.removeFavoriteReciter(reciter.id);
        } else {
          state.addFavoriteReciter(reciter);
        }
      },

      isFavoriteReciter: (reciterId: string) => {
        return get().favoriteReciterIds.includes(reciterId);
      },

      getFavoriteReciter: (reciterId: string) => {
        return get().favoriteReciters[reciterId];
      },

      getFavoriteReciters: () => {
        const state = get();
        return Object.values(state.favoriteReciters);
      },

      reset: () => {
        set({
          favoriteReciterIds: [],
          favoriteReciters: {},
        });
      },
    }),
    {
      name: 'player-favorite-reciters-storage',
      storage: persistStorage(), // @ai
    },
  ),
);
