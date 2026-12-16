import type {ContentInstaller} from '@/types/content';
import {
  hasInstalledHafs,
  removeHafs,
  storeHafs,
} from '@/services/quran/quranText';
import {keyFor} from './contentKeys';

export const HAFS_KEY = keyFor('hafs_text', '1');
export const hafsInstaller: ContentInstaller = {
  kind: 'hafs_text',
  supportsSchemaVersion: version => version === 1,
  has: key => key === HAFS_KEY && hasInstalledHafs(),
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
    storeHafs(snapshot.records);
    return undefined;
  },
  async remove(key) {
    if (key === HAFS_KEY) removeHafs();
  },
  async onWithdrawn() {
    // Removal selects the bundle on the next launch. No user selection to reset.
  },
};
