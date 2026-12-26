import {markLibraryEdited} from '@/services/library/libraryEdits';
import {create} from 'zustand';
import {
  playlistService,
  UserPlaylist,
  PlaylistItem,
} from '@/services/playlist/PlaylistService';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai

interface PlaylistsState {
  // State
  playlists: UserPlaylist[];
  loading: boolean;
  error: string | null;
  isLoading: boolean; // Internal flag to prevent concurrent loads

  // Actions
  loadPlaylists: () => Promise<void>;
  createPlaylist: (
    name: string,
    color: string,
    description?: string,
  ) => Promise<UserPlaylist>;
  updatePlaylist: (
    id: string,
    updates: Partial<UserPlaylist>,
  ) => Promise<UserPlaylist | null>;
  deletePlaylist: (playlistId: string) => Promise<void>;
  getPlaylist: (id: string) => Promise<UserPlaylist | null>;
  getPlaylistItems: (playlistId: string) => Promise<PlaylistItem[]>;
  addToPlaylist: (
    playlistId: string,
    surahId: string,
    reciterId: string,
    rewayatId?: string,
    userRecitationId?: string,
  ) => Promise<void>;
  removeFromPlaylist: (
    itemId: string,
    /** The item, for analytics. @ai */
    item?: {
      playlistId: string;
      surahId: string;
      reciterId: string;
      userRecitationId?: string;
    },
  ) => Promise<void>;
  /** Removes deleted uploads from every playlist. @ai */
  removeUploads: (userRecitationIds: readonly string[]) => Promise<void>; // @ai
  reorderPlaylistItems: (
    playlistId: string,
    itemIds: string[],
  ) => Promise<void>;
  refreshPlaylists: () => Promise<void>;
}

// @ai-start
/** The surah and reciter of a playlist item; none for an own upload. */
function qfPlaylistItem(
  surahId: string,
  reciterId: string,
  userRecitationId?: string,
): {surah_number?: number; recitation_id?: string} {
  if (userRecitationId) return {};
  const surah = Number(surahId);
  return {
    ...(Number.isInteger(surah) && surah >= 1 && surah <= 114
      ? {surah_number: surah}
      : {}),
    ...(reciterId ? {recitation_id: reciterId} : {}),
  };
}
// @ai-end

export const usePlaylistsStore = create<PlaylistsState>((set, get) => ({
  // Initial state
  playlists: [],
  loading: true, // Start as loading to indicate we haven't loaded yet
  error: null,
  isLoading: false, // Internal flag to prevent concurrent loads

  // Load playlists from database
  loadPlaylists: async () => {
    // Prevent concurrent loads
    if (get().isLoading) {
      return;
    }

    try {
      set({loading: true, error: null, isLoading: true});
      const allPlaylists = await playlistService.getAllPlaylists();
      // Force new array and object references to ensure Zustand notifies subscribers
      const newPlaylists = allPlaylists.map(p => ({...p}));
      set({playlists: newPlaylists, loading: false, isLoading: false});
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to load playlists';
      set({error: errorMessage, loading: false, isLoading: false});
    }
  },

  // Create a new playlist
  createPlaylist: async (name: string, color: string, description?: string) => {
    try {
      set({error: null});
      const newPlaylist = await playlistService.createPlaylist(
        name,
        color,
        description,
      );
      markLibraryEdited();
      // Small delay to ensure transaction is fully committed
      await new Promise(resolve => setTimeout(resolve, 50));
      // Refresh the list to get updated item counts
      await get().loadPlaylists();
      analyticsService.trackPlaylistModified({
        action: 'create',
        track_count: 0,
      });
      qfAction('playlist_created', {playlist_id: newPlaylist.id}); // @ai
      return newPlaylist;
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to create playlist';
      set({error: errorMessage});
      throw err;
    }
  },

  // Update an existing playlist
  updatePlaylist: async (id: string, updates: Partial<UserPlaylist>) => {
    try {
      set({error: null});
      const updatedPlaylist = await playlistService.updatePlaylist(id, updates);
      markLibraryEdited();
      if (updatedPlaylist) {
        // Immediately update the playlist in the store for instant UI feedback
        set(state => ({
          playlists: state.playlists.map(p =>
            p.id === id ? {...p, ...updates, updatedAt: Date.now()} : {...p},
          ),
        }));

        // Small delay to ensure transaction is fully committed
        await new Promise(resolve => setTimeout(resolve, 50));
        // Then refresh to get accurate data from database
        await get().loadPlaylists();
        return updatedPlaylist;
      }
      throw new Error('Playlist not found');
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to update playlist';
      set({error: errorMessage});
      // Reload to sync with database on error
      await get().loadPlaylists();
      throw err;
    }
  },

  // Delete a playlist
  deletePlaylist: async (playlistId: string) => {
    try {
      set({error: null});
      await playlistService.deletePlaylist(playlistId);
      markLibraryEdited();
      // Small delay to ensure transaction is fully committed
      await new Promise(resolve => setTimeout(resolve, 50));
      // Refresh the list to remove deleted playlist
      await get().loadPlaylists();
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to delete playlist';
      set({error: errorMessage});
      throw err;
    }
  },

  // Get a single playlist (doesn't update state, just fetches)
  getPlaylist: async (id: string) => {
    try {
      set({error: null});
      return await playlistService.getPlaylist(id);
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to get playlist';
      set({error: errorMessage});
      throw err;
    }
  },

  // Get playlist items (doesn't update state, just fetches)
  getPlaylistItems: async (playlistId: string) => {
    try {
      set({error: null});
      return await playlistService.getPlaylistItems(playlistId);
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to get playlist items';
      set({error: errorMessage});
      throw err;
    }
  },

  // Add item to playlist
  addToPlaylist: async (
    playlistId: string,
    surahId: string,
    reciterId: string,
    rewayatId?: string,
    userRecitationId?: string,
  ) => {
    try {
      set({error: null});
      await playlistService.addToPlaylist(
        playlistId,
        surahId,
        reciterId,
        rewayatId,
        userRecitationId,
      );
      markLibraryEdited();
      // Refresh to update item counts
      await get().loadPlaylists();
      const playlist = get().playlists.find(p => p.id === playlistId);
      analyticsService.trackPlaylistModified({
        action: 'add_track',
        track_count: playlist?.itemCount ?? 0,
      });
      // @ai-start
      qfAction('playlist_item_added', {
        playlist_id: playlistId,
        ...qfPlaylistItem(surahId, reciterId, userRecitationId),
      });
      // @ai-end
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to add item to playlist';
      set({error: errorMessage});
      throw err;
    }
  },

  // Remove item from playlist
  removeFromPlaylist: async (itemId: string, item) => {
    try {
      set({error: null});
      await playlistService.removeFromPlaylist(itemId);
      markLibraryEdited();
      // Refresh to update item counts
      await get().loadPlaylists();
      analyticsService.trackPlaylistModified({
        action: 'remove_track',
        track_count: 0,
      });
      // @ai-start
      if (item)
        qfAction('playlist_item_removed', {
          playlist_id: item.playlistId,
          ...qfPlaylistItem(
            item.surahId,
            item.reciterId,
            item.userRecitationId,
          ),
        });
      // @ai-end
    } catch (err) {
      const errorMessage =
        err instanceof Error
          ? err.message
          : 'Failed to remove item from playlist';
      set({error: errorMessage});
      throw err;
    }
  },

  // @ai-start
  // A deleted upload used to stay in its playlists as a row that could not
  // be played. Refreshing the list updates the item counts, which also
  // reloads a playlist screen that is open.
  removeUploads: async (userRecitationIds: readonly string[]) => {
    const removed = await playlistService.removeUploads(userRecitationIds);
    if (removed > 0) await get().loadPlaylists();
  },
  // @ai-end

  // Reorder playlist items
  reorderPlaylistItems: async (playlistId: string, itemIds: string[]) => {
    try {
      set({error: null});
      await playlistService.reorderPlaylistItems(playlistId, itemIds);
      markLibraryEdited();
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to reorder playlist items';
      set({error: errorMessage});
      throw err;
    }
  },

  // Alias for loadPlaylists for consistency
  refreshPlaylists: async () => {
    await get().loadPlaylists();
  },
}));
