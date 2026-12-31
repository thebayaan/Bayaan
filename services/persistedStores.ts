// @ai-generated
/**
 * Every persisted zustand store that a module exports, for the foreground
 * retry of a failed hydration (services/rehydrateOnForeground).
 *
 * The list lives here and not in utils/storage, because every store imports
 * utils/storage. Add each new persisted store; a test fails when a module that
 * calls `persist(` is not imported here.
 *
 * One persisted store is not in the list: the player store. It holds the live
 * queue and playback, so a late retry would merge the saved queue over the one
 * that plays. After a failed read it keeps the session in memory and saves
 * nothing until the next launch.
 */
import {useSettings} from '@/hooks/useSettings';
import {useDownloadStore} from '@/services/player/store/downloadStore';
import {useFavoriteRecitersStore} from '@/services/player/store/favoriteRecitersStore';
import {useLovedStore} from '@/services/player/store/lovedStore';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import type {PersistedStore} from '@/services/rehydrateOnForeground';
import {useAdhkarSettingsStore} from '@/store/adhkarSettingsStore';
import {useAmbientStore} from '@/store/ambientStore';
import {useAnalyticsConsentStore} from '@/store/analyticsConsentStore';
import {useDevSettingsStore} from '@/store/devSettingsStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore'; // @ai
import {useReflectionDraftsStore} from '@/store/reflectionDraftsStore'; // @ai
import {usePlayCountStore} from '@/store/playCountStore';
import {useDefaultReciterPick} from '@/store/reciterStore';
import {useRemindersStore} from '@/store/remindersStore';
import {useTafseerStore} from '@/store/tafseerStore';
import {useThemeStore} from '@/store/themeStore';
import {useFollowAlongChoice} from '@/store/timestampStore';

export const PERSISTED_STORES: readonly PersistedStore[] = [
  useSettings,
  useDownloadStore,
  useFavoriteRecitersStore,
  useLovedStore,
  useRecentlyPlayedStore,
  useAdhkarSettingsStore,
  useAmbientStore,
  useAnalyticsConsentStore,
  useDevSettingsStore,
  useMushafPlayerStore,
  useMushafSettingsStore,
  useReflectionBlocksStore, // @ai
  useReflectionDraftsStore, // @ai
  usePlayCountStore,
  useDefaultReciterPick,
  useRemindersStore,
  useTafseerStore,
  useThemeStore,
  useFollowAlongChoice,
];
