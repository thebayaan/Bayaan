// @ai-generated
// Qariah (Sprint 48, S48.6): the background catalog check and its boot hooks.
//
// - `defineQariahCatalogTask()`: `entry.ts` calls it at module scope. The OS
//   can start the app only to run the task (an Android headless start, an iOS
//   background launch), so the definition must exist before the app registers
//   its root component.
// - `registerQariahCatalogTask()`: registers the task with
//   `expo-background-task` (iOS BGTaskScheduler, Android WorkManager), at
//   least 12 hours between two runs. A holdout user gets no task.
// - `startQariahNotifications()`: `qariahAfterCatalogReady()` calls it. It
//   returns at once; the work runs later (see the function).
//
// This module is on the cold-start path (`entry.ts`, `services/qariahBoot.ts`),
// so its only native import is `expo-task-manager` (`defineTask` needs it).
// The task body (`catalogTask.ts`), `expo-background-task` and
// `expo-notifications` are required on first use.
import * as TaskManager from 'expo-task-manager';
import type * as ExpoBackgroundTask from 'expo-background-task';
import {
  RECITERS,
  subscribeRecitersUpdated,
  type Reciter,
} from '@/data/reciterData';
import type {CatalogTaskResult, CatalogTaskSource} from './catalogTask';
import {isNotificationsHoldout} from './holdout';

/** The task name (`TaskManager`). The iOS BGTask identifier is the module's own. */
export const QARIAH_CATALOG_TASK = 'qariah-catalog-check';

/** At least 12 hours between two runs (minutes; the OS can wait longer). */
export const CATALOG_TASK_MINIMUM_INTERVAL_MINUTES = 12 * 60;

/** The registration and the notification handler wait this long after the boot step. */
export const NOTIFICATIONS_START_DELAY_MS = 5_000;

/**
 * The foreground check waits this long for the catalog refresh after the
 * boot. Without a refresh in this time (offline, or no newer catalog), it
 * does not run: the background task checks later.
 */
export const FOREGROUND_CATALOG_WAIT_MS = 2 * 60_000;

type BackgroundTaskModule = typeof ExpoBackgroundTask;

function backgroundTaskModule(): BackgroundTaskModule {
  return require('expo-background-task') as BackgroundTaskModule;
}

function catalogTaskModule(): typeof import('./catalogTask') {
  return require('./catalogTask') as typeof import('./catalogTask');
}

function devWarn(message: string, error: unknown): void {
  if (__DEV__) console.warn(`[notifications] ${message}`, error);
}

/** Runs the body for one source. Never throws. */
async function runCatalogTask(
  source: CatalogTaskSource,
  catalog?: readonly Reciter[],
): Promise<CatalogTaskResult | null> {
  try {
    const {runQariahCatalogTask} = catalogTaskModule();
    return await runQariahCatalogTask(source, catalog ? {catalog} : {});
  } catch (error) {
    devWarn(`the ${source} catalog check failed`, error);
    return null;
  }
}

/**
 * Defines the task. Call it at module scope in `entry.ts`, once. The body
 * never throws out of the task, and the task always reports success: a failed
 * check is a status of the body (logged in DEV, one breadcrumb), and the next
 * run checks again.
 */
export function defineQariahCatalogTask(): void {
  try {
    if (TaskManager.isTaskDefined(QARIAH_CATALOG_TASK)) return;
    TaskManager.defineTask(QARIAH_CATALOG_TASK, async () => {
      await runCatalogTask('background');
      try {
        return backgroundTaskModule().BackgroundTaskResult.Success;
      } catch {
        // `BackgroundTaskResult.Success` is 1.
        return 1;
      }
    });
  } catch (error) {
    devWarn('defineTask failed', error);
  }
}

export type CatalogTaskRegistration =
  | 'registered'
  | 'already_registered'
  | 'unregistered_holdout'
  | 'holdout'
  | 'restricted'
  | 'failed';

/** Unregisters the task. Resolves `true` when it was registered. Never throws. */
export async function unregisterQariahCatalogTask(): Promise<boolean> {
  try {
    if (!(await TaskManager.isTaskRegisteredAsync(QARIAH_CATALOG_TASK))) {
      return false;
    }
    await backgroundTaskModule().unregisterTaskAsync(QARIAH_CATALOG_TASK);
    return true;
  } catch (error) {
    devWarn('unregisterTaskAsync failed', error);
    return false;
  }
}

/**
 * Registers the task, unless the user is in the holdout (then it unregisters
 * a task that an earlier start registered) or the OS does not allow
 * background tasks (iOS "Background App Refresh" off: `restricted`). A
 * registered task stays registered: the call does not register it again,
 * because a new registration can move the next run later. Never throws.
 */
export async function registerQariahCatalogTask(): Promise<CatalogTaskRegistration> {
  try {
    if (isNotificationsHoldout()) {
      return (await unregisterQariahCatalogTask())
        ? 'unregistered_holdout'
        : 'holdout';
    }
    const BackgroundTask = backgroundTaskModule();
    const status = await BackgroundTask.getStatusAsync();
    if (status !== BackgroundTask.BackgroundTaskStatus.Available) {
      return 'restricted';
    }
    if (await TaskManager.isTaskRegisteredAsync(QARIAH_CATALOG_TASK)) {
      return 'already_registered';
    }
    await BackgroundTask.registerTaskAsync(QARIAH_CATALOG_TASK, {
      minimumInterval: CATALOG_TASK_MINIMUM_INTERVAL_MINUTES,
    });
    return 'registered';
  } catch (error) {
    devWarn('registerTaskAsync failed', error);
    return 'failed';
  }
}

/** The notification handler and the Android channels (not for a holdout user). Never throws. */
async function prepareNotifications(): Promise<void> {
  if (isNotificationsHoldout()) return;
  try {
    const notifier =
      require('./expoNotifier') as typeof import('./expoNotifier');
    notifier.installNotificationHandler();
    await notifier.ensureNotificationChannels();
  } catch (error) {
    devWarn('the notification setup failed', error);
  }
}

/**
 * The foreground check: ONE check of the catalog that the app has in memory,
 * no fetch. It waits for the next catalog load of this start (the background
 * refresh, or the RFC-010 version poll): at the boot step, the catalog in
 * memory can be the bundled one or an old cache, and a first check on it would
 * save too small a snapshot, so the next check would announce old
 * recitations. It also waits `NOTIFICATIONS_START_DELAY_MS`, to stay off the
 * boot. Resolves `null` when no load came within `FOREGROUND_CATALOG_WAIT_MS`.
 */
function runForegroundCheckAfterRefresh(): Promise<CatalogTaskResult | null> {
  return new Promise(resolve => {
    let refreshed = false;
    let delayDone = false;
    let finished = false;
    let unsubscribe: () => void = () => undefined;
    const timers: {
      delay?: ReturnType<typeof setTimeout>;
      giveUp?: ReturnType<typeof setTimeout>;
    } = {};

    const finish = (result: Promise<CatalogTaskResult | null> | null) => {
      if (finished) return;
      finished = true;
      unsubscribe();
      clearTimeout(timers.delay);
      clearTimeout(timers.giveUp);
      resolve(result);
    };
    const maybeRun = () => {
      if (!refreshed || !delayDone) return;
      // A copy: a later catalog load refills `RECITERS` in place.
      finish(runCatalogTask('foreground', [...RECITERS]));
    };

    timers.delay = setTimeout(() => {
      delayDone = true;
      maybeRun();
    }, NOTIFICATIONS_START_DELAY_MS);
    timers.giveUp = setTimeout(() => {
      if (__DEV__) {
        console.log(
          '[notifications] catalog check (foreground): no catalog refresh, not run',
        );
      }
      finish(null);
    }, FOREGROUND_CATALOG_WAIT_MS);
    unsubscribe = subscribeRecitersUpdated(() => {
      refreshed = true;
      maybeRun();
    });
  });
}

let started = false;

/**
 * The boot hook of the notifications (`qariahAfterCatalogReady()`). Returns
 * at once, and starts nothing twice in a process (the Android Auto root boots
 * through the same hook). After `NOTIFICATIONS_START_DELAY_MS`:
 * - registers (or, for a holdout user, unregisters) the background task;
 * - installs the foreground notification handler and the Android channels
 *   (not for a holdout user).
 * After the next catalog load: one foreground catalog check (see
 * `runForegroundCheckAfterRefresh`). The check itself applies the holdout.
 */
export function startQariahNotifications(): void {
  if (started) return;
  started = true;
  setTimeout(() => {
    void (async () => {
      const registration = await registerQariahCatalogTask();
      if (__DEV__) {
        console.log(`[notifications] background task: ${registration}`);
      }
      await prepareNotifications();
    })();
  }, NOTIFICATIONS_START_DELAY_MS);
  void runForegroundCheckAfterRefresh();
}

/** Tests only: forget that `startQariahNotifications()` ran. */
export function __resetQariahNotificationsStartForTests(): void {
  started = false;
}
