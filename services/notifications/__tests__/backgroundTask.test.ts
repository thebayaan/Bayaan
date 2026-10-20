// @ai-generated
// Qariah (Sprint 48, S48.6): the task definition, the registration and the
// boot hook (`startQariahNotifications`), with mocked native modules.
import type {Reciter} from '@/data/reciterData';

jest.mock('expo-task-manager', () => ({
  defineTask: jest.fn(),
  isTaskDefined: jest.fn(() => false),
  isTaskRegisteredAsync: jest.fn(async () => false),
}));
jest.mock('expo-background-task', () => ({
  getStatusAsync: jest.fn(async () => 2),
  registerTaskAsync: jest.fn(async () => undefined),
  unregisterTaskAsync: jest.fn(async () => undefined),
  BackgroundTaskStatus: {Restricted: 1, Available: 2},
  BackgroundTaskResult: {Success: 1, Failed: 2},
}));
jest.mock('../catalogTask', () => ({
  runQariahCatalogTask: jest.fn(async (source: string) => ({
    source,
    status: 'first_check',
  })),
}));
jest.mock('../expoNotifier', () => ({
  installNotificationHandler: jest.fn(),
  ensureNotificationChannels: jest.fn(async () => true),
}));
jest.mock('../holdout', () => ({isNotificationsHoldout: jest.fn(() => false)}));
jest.mock('@/data/reciterData', () => {
  const listeners = new Set<() => void>();
  return {
    RECITERS: [] as unknown[],
    subscribeRecitersUpdated: (listener: () => void) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    __listeners: listeners,
  };
});

const TaskManager = jest.requireMock('expo-task-manager') as {
  defineTask: jest.Mock;
  isTaskDefined: jest.Mock;
  isTaskRegisteredAsync: jest.Mock;
};
const BackgroundTask = jest.requireMock('expo-background-task') as {
  getStatusAsync: jest.Mock;
  registerTaskAsync: jest.Mock;
  unregisterTaskAsync: jest.Mock;
};
const catalogTask = jest.requireMock('../catalogTask') as {
  runQariahCatalogTask: jest.Mock;
};
const expoNotifier = jest.requireMock('../expoNotifier') as {
  installNotificationHandler: jest.Mock;
  ensureNotificationChannels: jest.Mock;
};
const holdout = jest.requireMock('../holdout') as {
  isNotificationsHoldout: jest.Mock;
};
const reciterData = jest.requireMock('@/data/reciterData') as {
  RECITERS: Reciter[];
  __listeners: Set<() => void>;
};

import {
  CATALOG_TASK_MINIMUM_INTERVAL_MINUTES,
  FOREGROUND_CATALOG_WAIT_MS,
  NOTIFICATIONS_START_DELAY_MS,
  QARIAH_CATALOG_TASK,
  __resetQariahNotificationsStartForTests,
  defineQariahCatalogTask,
  registerQariahCatalogTask,
  startQariahNotifications,
  unregisterQariahCatalogTask,
} from '../backgroundTask';

function refreshCatalog(): void {
  reciterData.__listeners.forEach(listener => listener());
}

/** Let the promise chains of the fire-and-forget work settle. */
async function flush(): Promise<void> {
  for (let i = 0; i < 10; i++) await Promise.resolve();
}

beforeEach(() => {
  jest.clearAllMocks();
  holdout.isNotificationsHoldout.mockReturnValue(false);
  TaskManager.isTaskDefined.mockReturnValue(false);
  TaskManager.isTaskRegisteredAsync.mockResolvedValue(false);
  BackgroundTask.getStatusAsync.mockResolvedValue(2);
  reciterData.RECITERS.splice(0, reciterData.RECITERS.length);
  reciterData.__listeners.clear();
  __resetQariahNotificationsStartForTests();
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});

afterEach(() => {
  jest.useRealTimers();
  jest.restoreAllMocks();
});

describe('defineQariahCatalogTask', () => {
  it('defines the task once, and its body runs the background check and reports success', async () => {
    defineQariahCatalogTask();
    expect(TaskManager.defineTask).toHaveBeenCalledTimes(1);
    const [name, executor] = TaskManager.defineTask.mock.calls[0] as [
      string,
      () => Promise<number>,
    ];
    expect(name).toBe(QARIAH_CATALOG_TASK);
    await expect(executor()).resolves.toBe(1);
    expect(catalogTask.runQariahCatalogTask).toHaveBeenCalledWith(
      'background',
      {},
    );

    TaskManager.isTaskDefined.mockReturnValue(true);
    defineQariahCatalogTask();
    expect(TaskManager.defineTask).toHaveBeenCalledTimes(1);
  });

  it('reports success and does not throw when the body throws', async () => {
    defineQariahCatalogTask();
    const executor = TaskManager.defineTask.mock
      .calls[0][1] as () => Promise<number>;
    catalogTask.runQariahCatalogTask.mockRejectedValueOnce(new Error('boom'));
    await expect(executor()).resolves.toBe(1);
  });

  it('does not throw when defineTask throws', () => {
    TaskManager.defineTask.mockImplementationOnce(() => {
      throw new Error('no task manager');
    });
    expect(() => defineQariahCatalogTask()).not.toThrow();
  });
});

describe('registerQariahCatalogTask', () => {
  it('registers the task with a minimum interval of 12 hours', async () => {
    await expect(registerQariahCatalogTask()).resolves.toBe('registered');
    expect(CATALOG_TASK_MINIMUM_INTERVAL_MINUTES).toBe(720);
    expect(BackgroundTask.registerTaskAsync).toHaveBeenCalledWith(
      QARIAH_CATALOG_TASK,
      {minimumInterval: 720},
    );
  });

  it('does not register a task that is registered', async () => {
    TaskManager.isTaskRegisteredAsync.mockResolvedValue(true);
    await expect(registerQariahCatalogTask()).resolves.toBe(
      'already_registered',
    );
    expect(BackgroundTask.registerTaskAsync).not.toHaveBeenCalled();
  });

  it('does not register when the OS restricts background tasks', async () => {
    BackgroundTask.getStatusAsync.mockResolvedValue(1);
    await expect(registerQariahCatalogTask()).resolves.toBe('restricted');
    expect(BackgroundTask.registerTaskAsync).not.toHaveBeenCalled();
  });

  it('unregisters the task of a holdout user', async () => {
    holdout.isNotificationsHoldout.mockReturnValue(true);
    TaskManager.isTaskRegisteredAsync.mockResolvedValue(true);
    await expect(registerQariahCatalogTask()).resolves.toBe(
      'unregistered_holdout',
    );
    expect(BackgroundTask.unregisterTaskAsync).toHaveBeenCalledWith(
      QARIAH_CATALOG_TASK,
    );
    expect(BackgroundTask.registerTaskAsync).not.toHaveBeenCalled();
  });

  it('registers nothing for a holdout user with no task', async () => {
    holdout.isNotificationsHoldout.mockReturnValue(true);
    await expect(registerQariahCatalogTask()).resolves.toBe('holdout');
    expect(BackgroundTask.unregisterTaskAsync).not.toHaveBeenCalled();
    expect(BackgroundTask.registerTaskAsync).not.toHaveBeenCalled();
  });

  it('gives failed and does not throw when the native call fails', async () => {
    BackgroundTask.registerTaskAsync.mockRejectedValueOnce(new Error('no'));
    await expect(registerQariahCatalogTask()).resolves.toBe('failed');
  });

  it('unregisterQariahCatalogTask does not throw', async () => {
    TaskManager.isTaskRegisteredAsync.mockRejectedValueOnce(new Error('no'));
    await expect(unregisterQariahCatalogTask()).resolves.toBe(false);
  });
});

describe('startQariahNotifications', () => {
  it('returns at once, and registers and prepares the notifications after the delay', async () => {
    jest.useFakeTimers();
    startQariahNotifications();
    expect(BackgroundTask.registerTaskAsync).not.toHaveBeenCalled();
    expect(expoNotifier.installNotificationHandler).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(NOTIFICATIONS_START_DELAY_MS);
    await flush();
    expect(BackgroundTask.registerTaskAsync).toHaveBeenCalledTimes(1);
    expect(expoNotifier.installNotificationHandler).toHaveBeenCalledTimes(1);
    expect(expoNotifier.ensureNotificationChannels).toHaveBeenCalledTimes(1);
  });

  it('prepares no notification for a holdout user', async () => {
    jest.useFakeTimers();
    holdout.isNotificationsHoldout.mockReturnValue(true);
    startQariahNotifications();
    await jest.advanceTimersByTimeAsync(NOTIFICATIONS_START_DELAY_MS);
    await flush();
    expect(BackgroundTask.registerTaskAsync).not.toHaveBeenCalled();
    expect(expoNotifier.installNotificationHandler).not.toHaveBeenCalled();
    expect(expoNotifier.ensureNotificationChannels).not.toHaveBeenCalled();
  });

  it('runs ONE foreground check of a copy of the catalog in memory, after the refresh and the delay', async () => {
    jest.useFakeTimers();
    const catalog = [{id: 'r1'}] as unknown as Reciter[];
    reciterData.RECITERS.push(...catalog);
    startQariahNotifications();

    // The refresh comes first: the check still waits for the delay.
    refreshCatalog();
    await flush();
    expect(catalogTask.runQariahCatalogTask).not.toHaveBeenCalled();

    await jest.advanceTimersByTimeAsync(NOTIFICATIONS_START_DELAY_MS);
    await flush();
    expect(catalogTask.runQariahCatalogTask).toHaveBeenCalledTimes(1);
    const [source, deps] = catalogTask.runQariahCatalogTask.mock.calls[0] as [
      string,
      {catalog: Reciter[]},
    ];
    expect(source).toBe('foreground');
    expect(deps.catalog).toEqual(catalog);
    expect(deps.catalog).not.toBe(reciterData.RECITERS);

    // Later loads do not run it again.
    refreshCatalog();
    await jest.advanceTimersByTimeAsync(FOREGROUND_CATALOG_WAIT_MS);
    expect(catalogTask.runQariahCatalogTask).toHaveBeenCalledTimes(1);
    expect(reciterData.__listeners.size).toBe(0);
  });

  it('runs the foreground check when the refresh comes after the delay', async () => {
    jest.useFakeTimers();
    startQariahNotifications();
    await jest.advanceTimersByTimeAsync(NOTIFICATIONS_START_DELAY_MS + 10_000);
    expect(catalogTask.runQariahCatalogTask).not.toHaveBeenCalled();
    refreshCatalog();
    await flush();
    expect(catalogTask.runQariahCatalogTask).toHaveBeenCalledWith(
      'foreground',
      expect.objectContaining({catalog: []}),
    );
  });

  it('does not run the foreground check without a catalog refresh', async () => {
    jest.useFakeTimers();
    startQariahNotifications();
    await jest.advanceTimersByTimeAsync(FOREGROUND_CATALOG_WAIT_MS);
    expect(catalogTask.runQariahCatalogTask).not.toHaveBeenCalled();
    expect(reciterData.__listeners.size).toBe(0);
    refreshCatalog();
    await flush();
    expect(catalogTask.runQariahCatalogTask).not.toHaveBeenCalled();
  });

  it('starts once in a process', async () => {
    jest.useFakeTimers();
    startQariahNotifications();
    startQariahNotifications();
    expect(reciterData.__listeners.size).toBe(1);
    await jest.advanceTimersByTimeAsync(NOTIFICATIONS_START_DELAY_MS);
    await flush();
    expect(TaskManager.isTaskRegisteredAsync).toHaveBeenCalledTimes(1);
  });
});
