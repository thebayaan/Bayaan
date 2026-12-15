// @ai-generated
import type {BayaanSettingsApiClient} from '@/services/settings/bayaanSettingsApiClient';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore'; // @ai
import {
  offeredContentStorage,
  syncInstalledContent,
} from './qfInstalledContentSync';
import {
  purgeSyncedLibrary,
  syncQfLibrary,
  type QfLibraryLocalAdapter,
  type QfLibrarySyncInput,
  type QfLibrarySyncResult,
} from './qfLibrarySync';
import {qfLibrarySyncStorage} from './qfLibrarySyncStorage';
import {readLocalListeningDays, todayDayNumber} from './qfListeningAdapters'; // @ai
import {
  claimListeningShare,
  publishAccountListening,
  purgeListeningDays,
  qfListeningSyncStorage,
  syncListeningDays,
} from './qfListeningSync';

/**
 * Library sync wired to this device's stores: what the annotation lifecycle
 * runs each round, and what sign-out purges.
 *
 * The adapters reach into the player, catalog and i18n modules, so they load
 * on first use rather than with the lifecycle.
 */
let adapters: QfLibraryLocalAdapter[] | undefined;

function libraryAdapters(): QfLibraryLocalAdapter[] {
  if (!adapters) {
    const module =
      require('./qfLibraryAdapters') as typeof import('./qfLibraryAdapters');
    adapters = [
      module.createLibraryAdapter(),
      module.createPlaylistsAdapter(),
      module.createAdhkarAdapter(),
    ];
  }
  return adapters;
}

// @ai-start
/** Play counts read this device's history; see qfListeningAdapters.ts. */
const listeningDeps = {
  storage: qfListeningSyncStorage,
  today: () => todayDayNumber(),
  readLocal: readLocalListeningDays,
  publish: publishAccountListening,
};
// @ai-end

/**
 * Syncs the library collections, then the installed content list, then play
 * counts.
 */
export async function syncAccountLibrary(
  api: BayaanSettingsApiClient,
  input: QfLibrarySyncInput,
): Promise<QfLibrarySyncResult> {
  // @ai-start
  // Claim the device's listening history first, so the claim is recorded
  // on the first sync round even before QF enables `progress`.
  const since = await claimListeningShare(
    listeningDeps.storage,
    input.accountId,
    listeningDeps.today(),
    () => {
      const auth = useBayaanAuthStore.getState();
      return (
        auth.status === 'authenticated' &&
        auth.profile?.accountId === input.accountId
      );
    },
  );
  if (!input.isCurrent()) return {rerun: false, unavailable: []};
  // @ai-end
  const library = await syncQfLibrary(
    {api, storage: qfLibrarySyncStorage, adapters: libraryAdapters()},
    input,
  );
  if (!input.isCurrent()) return library;
  const content =
    require('./qfInstalledContentAdapters') as typeof import('./qfInstalledContentAdapters');
  const installed = await syncInstalledContent(
    {
      api,
      readInstalled: content.readInstalledContent,
      offerDownloads: content.offerContentDownloads,
      offered: offeredContentStorage,
    },
    input,
  );
  // @ai-start
  if (!input.isCurrent()) return library;
  const listening = await syncListeningDays(
    {...listeningDeps, api},
    {...input, since},
  );
  return {
    rerun: library.rerun || installed.rerun || listening.rerun,
    unavailable: listening.unavailable
      ? [...library.unavailable, 'progress']
      : library.unavailable,
  };
  // @ai-end
}

/** On explicit sign-out: see purgeSyncedLibrary and purgeListeningDays. */
export async function purgeAccountLibrary(accountId: string): Promise<void> {
  // @ai-start
  // Each purge runs even if the other fails; the first failure is reported.
  const results = await Promise.allSettled([
    purgeListeningDays(listeningDeps, accountId),
    purgeSyncedLibrary(
      {storage: qfLibrarySyncStorage, adapters: libraryAdapters()},
      accountId,
    ),
  ]);
  for (const result of results) {
    if (result.status === 'rejected') throw result.reason;
  }
  // @ai-end
}
