import AsyncStorage from '@react-native-async-storage/async-storage';
import {create} from 'zustand';
import {
  getInstalledV1ModelInfo,
  getQuarantinedV1Versions,
  v1DownloadMb,
} from '@/services/recitation/v1/assets';
import type {RecitationModelUpdateInfo} from '@/services/recitation/v1/compatibility';
import {
  isTakeActive,
  useRecitationTrackingStore,
} from '@/store/recitationTrackingStore';

export const RECITATION_DISMISSED_UPDATE_KEY =
  'recitation_model_dismissed_update_v1';

export type RecitationModelUpdateStatus =
  | 'idle'
  | 'checking'
  | 'downloading'
  | 'verifying'
  | 'applying'
  | 'error';

export interface RecitationModelUpdateState {
  installedVersion: string | null;
  installedSizeMb: number | null;
  /** Resolved initial download size (MB) from manifest plan, fallback to bundled v5. */
  planSizeMb: number;
  availableUpdate: RecitationModelUpdateInfo | null;
  updateStatus: RecitationModelUpdateStatus;
  updateProgress: number;
  updateError: string | null;
  dismissedUpdateVersion: string | null;
  checkForUpdate: (opts?: {
    force?: boolean;
    bypassCooldown?: boolean;
  }) => Promise<void>;
  refreshInstalledState: () => Promise<void>;
  dismissUpdate: () => Promise<void>;
  applyUpdate: () => Promise<boolean>;
}

let inFlightCheck: Promise<void> | null = null;
let inFlightApply: Promise<boolean> | null = null;

async function readDismissedVersion(): Promise<string | null> {
  try {
    return await AsyncStorage.getItem(RECITATION_DISMISSED_UPDATE_KEY);
  } catch {
    return null;
  }
}

export const useRecitationModelUpdateStore = create<RecitationModelUpdateState>(
  (set, get) => ({
    installedVersion: null,
    installedSizeMb: null,
    planSizeMb: v1DownloadMb(),
    availableUpdate: null,
    updateStatus: 'idle',
    updateProgress: 0,
    updateError: null,
    dismissedUpdateVersion: null,

    async checkForUpdate(opts = {}) {
      const current = get().updateStatus;
      if (
        current === 'downloading' ||
        current === 'verifying' ||
        current === 'applying'
      ) {
        return;
      }
      if (inFlightCheck) return inFlightCheck;

      const run = (async () => {
        try {
          const {fetchRecitationModelManifest} =
            require('@/services/recitation/v1/manifest') as typeof import('@/services/recitation/v1/manifest');
          const {detectModelUpdate, resolveDeviceModelPlan} =
            require('@/services/recitation/v1/compatibility') as typeof import('@/services/recitation/v1/compatibility');

          const [manifest, installedInfo, quarantined, dismissed] =
            await Promise.all([
              fetchRecitationModelManifest({
                force: opts.force,
                bypassCooldown: opts.bypassCooldown,
              }),
              getInstalledV1ModelInfo(),
              getQuarantinedV1Versions(),
              readDismissedVersion(),
            ]);

          const plan = resolveDeviceModelPlan(manifest, {quarantined});
          const availableUpdate = detectModelUpdate(
            installedInfo.snapshot,
            plan,
            quarantined,
          );

          set({
            installedVersion: installedInfo.version,
            installedSizeMb: installedInfo.installed
              ? installedInfo.sizeMb
              : null,
            planSizeMb: Math.max(1, Math.round(plan.totalSizeBytes / 1e6)),
            availableUpdate,
            dismissedUpdateVersion: dismissed,
            ...(get().updateStatus === 'checking'
              ? {updateStatus: 'idle'}
              : {}),
          });
        } catch {
          if (get().updateStatus === 'checking') {
            set({updateStatus: 'idle'});
          }
        }
      })();

      inFlightCheck = run;
      try {
        await run;
      } finally {
        if (inFlightCheck === run) inFlightCheck = null;
      }
    },

    async refreshInstalledState() {
      try {
        const {getCachedRecitationManifest} =
          require('@/services/recitation/v1/manifest') as typeof import('@/services/recitation/v1/manifest');
        const {detectModelUpdate, resolveDeviceModelPlan} =
          require('@/services/recitation/v1/compatibility') as typeof import('@/services/recitation/v1/compatibility');

        const [manifest, installedInfo, quarantined, dismissed] =
          await Promise.all([
            getCachedRecitationManifest(),
            getInstalledV1ModelInfo(),
            getQuarantinedV1Versions(),
            readDismissedVersion(),
          ]);
        const plan = resolveDeviceModelPlan(manifest, {quarantined});
        const availableUpdate = detectModelUpdate(
          installedInfo.snapshot,
          plan,
          quarantined,
        );
        set({
          installedVersion: installedInfo.version,
          installedSizeMb: installedInfo.installed
            ? installedInfo.sizeMb
            : null,
          planSizeMb: Math.max(1, Math.round(plan.totalSizeBytes / 1e6)),
          availableUpdate,
          dismissedUpdateVersion: dismissed,
        });
      } catch {
        // Non-fatal UI sync.
      }
    },

    async dismissUpdate() {
      const target = get().availableUpdate?.targetVersion;
      if (!target) return;
      set({dismissedUpdateVersion: target});
      try {
        await AsyncStorage.setItem(RECITATION_DISMISSED_UPDATE_KEY, target);
      } catch {
        // Non-fatal.
      }
    },

    async applyUpdate() {
      if (inFlightApply) return inFlightApply;
      const update = get().availableUpdate;
      if (!update) return false;
      if (isTakeActive(useRecitationTrackingStore.getState().status)) {
        return false;
      }

      const run = (async (): Promise<boolean> => {
        const {confirmDownloadIfCellular} =
          require('@/services/recitation/v1/networkPrompt') as typeof import('@/services/recitation/v1/networkPrompt');
        const {updateRecitationModel} =
          require('@/services/recitation/engineHost') as typeof import('@/services/recitation/engineHost');

        const proceed = await confirmDownloadIfCellular(update.downloadBytes);
        if (!proceed) return false;

        set({
          updateStatus: 'downloading',
          updateProgress: 0,
          updateError: null,
        });

        try {
          await updateRecitationModel(update.plan, {
            onDownload: progress =>
              set({
                updateStatus: 'downloading',
                updateProgress: progress,
              }),
            onVerify: () =>
              set({
                updateStatus: 'verifying',
                updateProgress: 1,
              }),
            onApply: () =>
              set({
                updateStatus: 'applying',
                updateProgress: 1,
              }),
          });

          set({
            updateStatus: 'idle',
            updateProgress: 0,
            updateError: null,
          });
          await get().refreshInstalledState();
          return true;
        } catch (error) {
          const message =
            error instanceof Error ? error.message : String(error);
          set({
            updateStatus: 'error',
            updateProgress: 0,
            updateError: message,
          });
          // Re-sync installed & quarantined versions (if rolled back, the
          // broken release disappears cleanly from `availableUpdate`).
          await get().refreshInstalledState();
          return false;
        }
      })();

      inFlightApply = run;
      try {
        return await run;
      } finally {
        if (inFlightApply === run) inFlightApply = null;
      }
    },
  }),
);
