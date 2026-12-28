import {AppState} from 'react-native';
import * as mockRecitation from '@/test-utils/recitationMocks';
import {
  mockEngine,
  resetRecitationControls,
} from '@/test-utils/recitationMocks';
import {
  RECITATION_DOWNLOAD_MB,
  RECITATION_FOLLOWER_MB,
} from '@/constants/recitation';

jest.mock(
  '@/services/recitation/recitationEngine',
  () => mockRecitation.recitationEngineModule,
);
jest.mock(
  '@/services/recitation/recitationAssets',
  () => mockRecitation.recitationAssetsModule,
);
jest.mock(
  '@/services/analytics/AnalyticsService',
  () => mockRecitation.analyticsModule,
);
const mockUnloadSecondLook = jest.fn(async () => undefined);
jest.mock('@/services/recitation/secondLook/checkWord', () => ({
  unloadSecondLook: mockUnloadSecondLook,
}));

type Host = typeof import('../engineHost');
let host: Host;
let memoryWarning: () => void;

const CALLBACKS = {onDownload: () => undefined, onLoad: () => undefined};

beforeEach(() => {
  jest.clearAllMocks();
  resetRecitationControls();
  jest
    .spyOn(AppState, 'addEventListener')
    .mockImplementation((type: string, listener: (next: never) => void) => {
      if (type === 'memoryWarning') memoryWarning = listener as () => void;
      return {remove: jest.fn()} as unknown as ReturnType<
        typeof AppState.addEventListener
      >;
    });
  jest.isolateModules(() => {
    host = require('../engineHost');
  });
});

afterEach(async () => {
  host.markEngineBusy(false);
  await host.unloadRecitationModel();
  jest.restoreAllMocks();
});

describe('what is on the phone', () => {
  const FOLLOWER = {
    modelPath: 'file:///model.onnx',
    corpusPath: 'file:///corpus.json',
  };

  it('with both models, the whole download', async () => {
    mockRecitation.recitationAssetsModule.getRecitationAssets.mockResolvedValueOnce(
      FOLLOWER,
    );
    mockRecitation.recitationAssetsModule.secondLookModelPath.mockResolvedValueOnce(
      'file:///second.onnx',
    );
    expect(await host.recitationModelOnPhone()).toEqual({
      downloaded: true,
      sizeMb: RECITATION_DOWNLOAD_MB,
    });
  });

  it("with the follower's files alone, those", async () => {
    mockRecitation.recitationAssetsModule.getRecitationAssets.mockResolvedValueOnce(
      FOLLOWER,
    );
    mockRecitation.recitationAssetsModule.secondLookModelPath.mockResolvedValueOnce(
      null,
    );
    expect(await host.recitationModelOnPhone()).toEqual({
      downloaded: true,
      sizeMb: RECITATION_FOLLOWER_MB,
    });
    expect(RECITATION_FOLLOWER_MB).toBe(75);
  });

  it('with nothing yet, the size of the whole download', async () => {
    mockRecitation.recitationAssetsModule.getRecitationAssets.mockResolvedValueOnce(
      null as never,
    );
    mockRecitation.recitationAssetsModule.secondLookModelPath.mockResolvedValueOnce(
      null,
    );
    expect(await host.recitationModelOnPhone()).toEqual({
      downloaded: false,
      sizeMb: RECITATION_DOWNLOAD_MB,
    });
  });
});

describe('engineHost and the second look', () => {
  it('unloading the model lets the second look go with it', async () => {
    await host.acquireEngine(CALLBACKS);
    await host.unloadRecitationModel();
    expect(mockEngine.dispose).toHaveBeenCalledTimes(1);
    expect(mockUnloadSecondLook).toHaveBeenCalledTimes(1);
  });

  it('while a session uses them, neither is unloaded', async () => {
    await host.acquireEngine(CALLBACKS);
    host.markEngineBusy(true);
    await host.unloadRecitationModel();
    expect(mockEngine.dispose).not.toHaveBeenCalled();
    expect(mockUnloadSecondLook).not.toHaveBeenCalled();
  });

  it('a memory warning mid-take takes the second look only: it is optional', async () => {
    await host.acquireEngine(CALLBACKS);
    host.markEngineBusy(true);
    memoryWarning();
    expect(mockUnloadSecondLook).toHaveBeenCalledTimes(1);
    expect(mockEngine.dispose).not.toHaveBeenCalled();
  });

  it('a memory warning between takes takes both', async () => {
    await host.acquireEngine(CALLBACKS);
    memoryWarning();
    await Promise.resolve();
    expect(mockUnloadSecondLook).toHaveBeenCalled();
    expect(mockEngine.dispose).toHaveBeenCalledTimes(1);
  });
});

describe('choosing the follower', () => {
  const V1_PATHS = {
    modelPath: 'file:///v1/model.onnx',
    referencePath: 'file:///v1/ref-v3.json',
  };
  let v1Engine: {dispose: jest.Mock; settle: jest.Mock};

  beforeEach(() => {
    v1Engine = {
      dispose: jest.fn(async () => undefined),
      settle: jest.fn(async () => undefined),
    };
    jest.doMock('@/services/recitation/v1/assets', () => ({
      getV1Assets: jest.fn(async () => V1_PATHS),
      ensureV1Assets: jest.fn(),
      v1DownloadMb: jest.fn(() => 79),
      V1_FULL_DOWNLOAD_MB: 79,
      V1_LITE_DOWNLOAD_MB: 36,
    }));
    jest.doMock('@/services/recitation/v1/engine', () => ({
      createTilawaV1Engine: jest.fn(async () => v1Engine),
    }));
    jest.isolateModules(() => {
      host = require('../engineHost');
    });
  });

  // @ai: the second model never holds Tilawa 2.1 back.
  it('with the follower files but no second model, nothing to download', async () => {
    mockRecitation.recitationAssetsModule.secondLookModelPath.mockResolvedValueOnce(
      null,
    );
    expect(await host.recitationModelNeedsDownload('v1')).toBe(false);
  });

  afterEach(() => {
    jest.dontMock('@/services/recitation/v1/assets');
    jest.dontMock('@/services/recitation/v1/engine');
  });

  it("'v1' loads Tilawa 1.0 from its own files", async () => {
    const {engine} = await host.acquireEngine(CALLBACKS, 'v1');
    expect(engine).toBe(v1Engine);
    const {createTilawaV1Engine} = jest.requireMock(
      '@/services/recitation/v1/engine',
    );
    expect(createTilawaV1Engine).toHaveBeenCalledWith(
      V1_PATHS,
      expect.any(Function),
    );
    expect(
      mockRecitation.recitationEngineModule.createRecitationEngine,
    ).not.toHaveBeenCalled();
  });

  it('asking for the same follower again reuses it', async () => {
    await host.acquireEngine(CALLBACKS, 'v1');
    const again = await host.acquireEngine(CALLBACKS, 'v1');
    expect(again).toEqual({engine: v1Engine, wasLoaded: true});
  });

  it('switching follower lets the loaded one go first, even during a take', async () => {
    host.markEngineBusy(true);
    await host.acquireEngine(CALLBACKS, 'v1');
    const {engine} = await host.acquireEngine(CALLBACKS, 'v0');
    expect(v1Engine.dispose).toHaveBeenCalledTimes(1);
    expect(engine).toBe(mockEngine);
  });

  it("'v0' is the default and never pulls in Tilawa 1.0", async () => {
    await host.acquireEngine(CALLBACKS);
    const {createTilawaV1Engine} = jest.requireMock(
      '@/services/recitation/v1/engine',
    );
    expect(createTilawaV1Engine).not.toHaveBeenCalled();
  });
});

// @ai-start
describe('updating the Tilawa v5 model', () => {
  const PATHS = {
    modelPath: 'file:///v1/model.onnx',
    referencePath: 'file:///v1/ref-v3.json',
    verifierPath: 'file:///v1/verifier.onnx',
  };
  const PLAN = {} as never;
  // Made per test: the file's restoreAllMocks clears their implementations.
  const mocks = () => ({
    create: jest.fn(async (..._args: unknown[]) => ({
      dispose: jest.fn(async () => undefined),
    })),
    assets: {
      getV1Assets: jest.fn(async () => PATHS),
      installOrUpdateV1Assets: jest.fn(async () => PATHS),
      pendingV1ReleaseReplacesVerifier: jest.fn(async () => true),
      hasPendingV1Release: jest.fn(async () => true),
      rollbackPendingV1Release: jest.fn(async () => PATHS),
      commitPendingV1Release: jest.fn(async () => undefined),
      ensureV1Assets: jest.fn(),
      v1DownloadMb: jest.fn(() => 79),
      V1_FULL_DOWNLOAD_MB: 79,
      V1_LITE_DOWNLOAD_MB: 36,
    },
  });
  let create: ReturnType<typeof mocks>['create'];
  let assets: ReturnType<typeof mocks>['assets'];

  beforeEach(() => {
    // The loader requires the engine when it runs, past isolateModules.
    jest.resetModules();
    ({create, assets} = mocks());
    jest.doMock('@/services/recitation/v1/assets', () => assets);
    jest.doMock('@/services/recitation/v1/engine', () => ({
      createTilawaV1Engine: create,
    }));
    jest.isolateModules(() => {
      host = require('../engineHost');
    });
  });

  afterEach(() => {
    host.cancelUnload();
    jest.dontMock('@/services/recitation/v1/assets');
    jest.dontMock('@/services/recitation/v1/engine');
  });

  it('loads the new release, its verifier required, and commits it', async () => {
    await host.updateRecitationModel(PLAN);
    expect(create).toHaveBeenCalledWith(
      {...PATHS, requireVerifier: true},
      expect.any(Function),
    );
    expect(assets.commitPendingV1Release).toHaveBeenCalled();
  });

  it('leaves a take that started during the download its model', async () => {
    assets.installOrUpdateV1Assets.mockImplementationOnce(async () => {
      host.markEngineBusy(true);
      return PATHS;
    });
    await host.updateRecitationModel(PLAN);
    expect(create).not.toHaveBeenCalled();
    expect(assets.commitPendingV1Release).not.toHaveBeenCalled();
  });

  it('fails when the new release will not load and the old one is restored', async () => {
    create.mockRejectedValueOnce(new Error('bad model'));
    await expect(host.updateRecitationModel(PLAN)).rejects.toThrow('bad model');
    expect(assets.rollbackPendingV1Release).toHaveBeenCalled();
    expect(assets.commitPendingV1Release).not.toHaveBeenCalled();
    // @ai-end
  });
});
