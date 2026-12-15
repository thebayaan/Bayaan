// @ai-generated
import type {BayaanSettingsApiClient} from '@/services/settings/bayaanSettingsApiClient';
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
  const listeningDeps = listeningSyncDeps();
  await claimListeningShare(
    listeningDeps.storage,
    input.accountId,
    listeningDeps.today(),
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
  const listening = await syncListeningDays({...listeningDeps, api}, input);
  return {
    ...library,
    rerun: library.rerun || installed.rerun || listening.rerun,
  };
  // @ai-end
}

// @ai-start
/** Play counts read this device's history; see qfListeningAdapters.ts. */
function listeningSyncDeps() {
  const local =
    require('./qfListeningAdapters') as typeof import('./qfListeningAdapters');
  return {
    storage: qfListeningSyncStorage,
    today: local.todayDayNumber,
    readLocal: local.readLocalListeningDays,
    publish: publishAccountListening,
  };
}
// @ai-end

/** On explicit sign-out: see purgeSyncedLibrary and purgeListeningDays. */
export async function purgeAccountLibrary(accountId: string): Promise<void> {
  // @ai-start
  // Each purge runs even if the other fails; the first failure is reported.
  const results = await Promise.allSettled([
    purgeListeningDays(
      {storage: qfListeningSyncStorage, publish: publishAccountListening},
      accountId,
    ),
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
