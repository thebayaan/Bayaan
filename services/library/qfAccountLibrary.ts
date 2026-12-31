// @ai-generated
import type {BayaanSettingsApiClient} from '@/services/settings/bayaanSettingsApiClient';
import {purgeSyncedBlocks, syncBlockedAuthors} from './qfBlockedAuthorsSync'; // @ai
import {
  offeredContentStorage,
  syncInstalledContent,
} from './qfInstalledContentSync';
import {
  purgeSyncedLibrary,
  syncQfLibrary,
  type QfLibraryLocalAdapter,
  type QfLibraryRoundInput,
  type QfLibrarySyncResult,
} from './qfLibrarySync';
import {qfLibrarySyncStorage} from './qfLibrarySyncStorage';
import {readLocalListeningDays, todayDayNumber} from './qfListeningAdapters'; // @ai
import {
  claimListeningShare,
  listeningSignIn,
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
 * Syncs the library collections, then the blocked authors, the installed
 * content list and play counts.
 */
export async function syncAccountLibrary(
  api: BayaanSettingsApiClient,
  input: QfLibraryRoundInput,
): Promise<QfLibrarySyncResult> {
  // @ai-start
  // Claim the device's listening history first, so the claim is recorded
  // on the first sync round even before QF enables `progress`.
  const since = await claimListeningShare(
    listeningDeps.storage,
    {
      accountId: input.accountId,
      signIn: await listeningSignIn(input.sessionToken),
    },
    listeningDeps.today(),
  );
  if (!input.isCurrent()) return {rerun: false, unavailable: []};
  // @ai-end
  const library = await syncQfLibrary(
    {api, storage: qfLibrarySyncStorage, adapters: libraryAdapters()},
    input,
  );
  if (!input.isCurrent()) return library;
  // Before the content list, which can wait for the reader's answer.
  const blocks = await syncBlockedAuthors(api, input); // @ai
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
    rerun: library.rerun || blocks.rerun || installed.rerun || listening.rerun,
    unavailable: listening.unavailable
      ? [...library.unavailable, 'progress']
      : library.unavailable,
  };
  // @ai-end
}

/**
 * On explicit sign-out: see purgeSyncedLibrary, purgeListeningDays and
 * purgeSyncedBlocks.
 */
export async function purgeAccountLibrary(accountId: string): Promise<void> {
  // @ai-start
  purgeSyncedBlocks(accountId);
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
