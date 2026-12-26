import type {ContentInstaller} from '@/types/content';
import {
  HAFS_VALIDATION,
  hafsCacheStatus,
  removeHafs,
  storeHafs,
} from '@/services/quran/quranText';
import {keyFor} from './contentKeys';
import {RejectedEditionError} from './rejectedEdition';

export const HAFS_KEY = keyFor('hafs_text', '1');
export const hafsInstaller: ContentInstaller = {
  kind: 'hafs_text',
  // SHA-256 of the bundled [verse_key, text] pairs, checked in hafsText.test.ts.
  bundleFingerprint: `cd44a3665ae297577ea78c7b25b7b2313da5f45900b6bbac2b81c3d65cb9a386:${HAFS_VALIDATION}`,
  supportsSchemaVersion: version => version === 1,
  cacheStatus: key => (key === HAFS_KEY ? hafsCacheStatus() : 'missing'),
  async install(key, envelope) {
    const {snapshot} = envelope;
    if (
      key !== HAFS_KEY ||
      envelope.key !== key ||
      envelope.source !== 'qf' ||
      snapshot.resource_group !== 'quran_core' ||
      snapshot.resource_id !== 1 ||
      snapshot.schema_version !== 1
    )
      throw new Error('invalid_hafs_snapshot');
    if (storeHafs(snapshot.records) === 'rejected')
      throw new RejectedEditionError('invalid_hafs_snapshot: change_limit');
    return undefined;
  },
  async remove(key) {
    if (key === HAFS_KEY) removeHafs();
  },
  async onWithdrawn() {
    // Removal selects the bundle on the next launch. No user selection to reset.
  },
};
