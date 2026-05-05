import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {Reciter} from '@/data/reciterData';
import AsyncStorage from '@react-native-async-storage/async-storage';
// @ai Qariah-only: auth-gated QF sync side-effect. No-op for unauthenticated
// users (upstream-equivalent behavior). See services/userState/syncBus.ts.
import {enqueueFavoritesSync} from '@/services/userState';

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
        let nextIds: string[] | null = null;
        set(state => {
          if (state.favoriteReciterIds.includes(reciter.id)) {
            return state;
          }

          const reciterWithTimestamp: FavoriteReciterWithTimestamp = {
            ...reciter,
            favoritedAt: Date.now(),
          };

          nextIds = [...state.favoriteReciterIds, reciter.id];
          return {
            favoriteReciterIds: nextIds,
            favoriteReciters: {
              ...state.favoriteReciters,
              [reciter.id]: reciterWithTimestamp,
            },
          };
        });
        // @ai Qariah-only: mirror to QF preferences if signed in.
        if (nextIds) enqueueFavoritesSync(nextIds);
      },

      removeFavoriteReciter: (reciterId: string) => {
        let nextIds: string[] | null = null;
        set(state => {
          nextIds = state.favoriteReciterIds.filter(id => id !== reciterId);
          return {
            favoriteReciterIds: nextIds,
            favoriteReciters: Object.fromEntries(
              Object.entries(state.favoriteReciters).filter(
                ([id]) => id !== reciterId,
              ),
            ),
          };
        });
        // @ai Qariah-only: mirror to QF preferences if signed in.
        if (nextIds) enqueueFavoritesSync(nextIds);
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
      storage: {
        getItem: async name => {
          const value = await AsyncStorage.getItem(name);
          return value ? JSON.parse(value) : null;
        },
        setItem: async (name, value) => {
          await AsyncStorage.setItem(name, JSON.stringify(value));
        },
        removeItem: async name => {
          await AsyncStorage.removeItem(name);
        },
      },
    },
  ),
);
