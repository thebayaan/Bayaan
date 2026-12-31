import AsyncStorage from '@react-native-async-storage/async-storage';
import NetInfo from '@react-native-community/netinfo';
import {
  BUNDLED_RECITATION_MANIFEST,
  fetchRecitationModelManifest,
  getCachedRecitationManifest,
  isAllowedModelUrl,
  MANIFEST_MIN_COOLDOWN_MS,
  MANIFEST_SOFT_TTL_MS,
  RECITATION_MANIFEST_STORAGE_KEY,
  resetManifestCacheForTests,
  validateRecitationManifest,
  type RecitationModelsManifestEnvelope,
} from '../manifest';

jest.mock('@react-native-community/netinfo', () => ({
  __esModule: true,
  default: {
    fetch: jest.fn(async () => ({isConnected: true})),
  },
}));

const mockNetFetch = (NetInfo as unknown as {fetch: jest.Mock}).fetch;
const originalApiUrl = process.env.EXPO_PUBLIC_BAYAAN_API_URL;
const originalApiKey = process.env.EXPO_PUBLIC_BAYAAN_API_KEY;
const originalFetch = global.fetch;

function makeServerManifest(
  overrides: Partial<RecitationModelsManifestEnvelope> = {},
): RecitationModelsManifestEnvelope {
  return {
    ...BUNDLED_RECITATION_MANIFEST,
    revision: 3,
    source: 'database',
    updatedAt: '2026-12-27T12:00:00Z',
    ...overrides,
  };
}

function mockFetchResponse(
  status: number,
  body?: unknown,
  headers: Record<string, string> = {},
): Response {
  const lower = new Map(
    Object.entries(headers).map(([k, v]) => [k.toLowerCase(), v]),
  );
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: {
      get: (name: string) => lower.get(name.toLowerCase()) ?? null,
    },
    json: async () => body,
  } as unknown as Response;
}

beforeEach(async () => {
  jest.clearAllMocks();
  resetManifestCacheForTests();
  await AsyncStorage.clear();
  process.env.EXPO_PUBLIC_BAYAAN_API_URL = 'https://api.thebayaan.com';
  process.env.EXPO_PUBLIC_BAYAAN_API_KEY = 'test-api-key';
  mockNetFetch.mockResolvedValue({isConnected: true});
});

afterAll(() => {
  process.env.EXPO_PUBLIC_BAYAAN_API_URL = originalApiUrl;
  process.env.EXPO_PUBLIC_BAYAAN_API_KEY = originalApiKey;
  global.fetch = originalFetch;
});

describe('validateRecitationManifest & URL allowlist', () => {
  it('accepts allowlisted HTTPS hosts and rejects HTTP, credentials, or untrusted hosts', () => {
    expect(
      isAllowedModelUrl(
        'https://github.com/yazinsai/tilawa/releases/download/models-v3/m.onnx',
      ),
    ).toBe(true);
    expect(
      isAllowedModelUrl('https://cdn.thebayaan.com/models/v6.onnx'),
    ).toBe(true);
    expect(
      isAllowedModelUrl('https://pub-1234.r2.dev/models/v6.onnx'),
    ).toBe(true);
    expect(
      isAllowedModelUrl('http://github.com/yazinsai/tilawa/m.onnx'),
    ).toBe(false);
    expect(
      isAllowedModelUrl('https://evil.example.com/models/v6.onnx'),
    ).toBe(false);
    expect(
      isAllowedModelUrl('https://user:pass@github.com/models/v6.onnx'),
    ).toBe(false);
  });

  it('rejects malformed payloads, bad SHA-256, path traversal names, and byte sum mismatches', () => {
    const valid = makeServerManifest();
    expect(validateRecitationManifest(valid)?.revision).toBe(3);

    expect(
      validateRecitationManifest({...valid, schemaVersion: 2}),
    ).toBeNull();

    const badHash = makeServerManifest({
      models: [
        {
          ...valid.models[0],
          files: [
            {...valid.models[0].files[0], sha256: 'not-a-sha256'},
            valid.models[0].files[1],
          ],
        },
      ],
    });
    expect(validateRecitationManifest(badHash)).toBeNull();

    const badSize = makeServerManifest({
      models: [{...valid.models[0], totalSizeBytes: 123}],
    });
    expect(validateRecitationManifest(badSize)).toBeNull();

    const badFilename = makeServerManifest({
      models: [
        {
          ...valid.models[0],
          files: [
            {...valid.models[0].files[0], name: '../escape.onnx'},
            valid.models[0].files[1],
          ],
        },
      ],
    });
    expect(validateRecitationManifest(badFilename)).toBeNull();
  });
});

describe('fetchRecitationModelManifest', () => {
  it('fetches 200 OK, caches ETag, and respects 6h soft TTL + 304 Not Modified', async () => {
    const serverManifest = makeServerManifest({revision: 5});
    const fetchMock = jest
      .fn()
      .mockResolvedValueOnce(
        mockFetchResponse(200, {data: serverManifest}, {ETag: '"rev-5"'}),
      )
      .mockResolvedValueOnce(mockFetchResponse(304, undefined, {ETag: '"rev-5"'}));
    global.fetch = fetchMock as unknown as typeof fetch;

    const t0 = 1_700_000_000_000;
    const first = await fetchRecitationModelManifest({now: t0});
    expect(first.revision).toBe(5);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock).toHaveBeenCalledWith(
      'https://api.thebayaan.com/v1/recitation/models',
      expect.objectContaining({
        method: 'GET',
        headers: expect.objectContaining({
          Authorization: 'Bearer test-api-key',
        }),
      }),
    );

    // Within 6h TTL: no network call.
    const withinTtl = await fetchRecitationModelManifest({
      now: t0 + MANIFEST_SOFT_TTL_MS - 1000,
    });
    expect(withinTtl.revision).toBe(5);
    expect(fetchMock).toHaveBeenCalledTimes(1);

    // Forced within 5m cooldown: still throttled.
    await fetchRecitationModelManifest({
      force: true,
      now: t0 + MANIFEST_MIN_COOLDOWN_MS - 1000,
    });
    expect(fetchMock).toHaveBeenCalledTimes(1);

    // After cooldown with force: sends If-None-Match and refreshes fetchedAt on 304.
    const afterCooldown = await fetchRecitationModelManifest({
      force: true,
      now: t0 + MANIFEST_MIN_COOLDOWN_MS + 1000,
    });
    expect(afterCooldown.revision).toBe(5);
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock.mock.calls[1][1].headers['If-None-Match']).toBe('"rev-5"');

    // Persisted in AsyncStorage across cold restarts.
    resetManifestCacheForTests();
    const cached = await getCachedRecitationManifest();
    expect(cached.revision).toBe(5);
    expect(
      await AsyncStorage.getItem(RECITATION_MANIFEST_STORAGE_KEY),
    ).toBeTruthy();
  });

  it('skips network offline and falls back to bundled Tilawa v5 manifest', async () => {
    mockNetFetch.mockResolvedValueOnce({isConnected: false});
    const fetchMock = jest.fn();
    global.fetch = fetchMock as unknown as typeof fetch;

    const result = await fetchRecitationModelManifest();
    expect(fetchMock).not.toHaveBeenCalled();
    expect(result.source).toBe('bundled');
    expect(result.models.length).toBeGreaterThanOrEqual(3);
  });

  it('skips network cleanly when EXPO_PUBLIC_BAYAAN_API_URL is unset (fork-safe)', async () => {
    delete process.env.EXPO_PUBLIC_BAYAAN_API_URL;
    const fetchMock = jest.fn();
    global.fetch = fetchMock as unknown as typeof fetch;

    const result = await fetchRecitationModelManifest({
      force: true,
      bypassCooldown: true,
    });
    expect(fetchMock).not.toHaveBeenCalled();
    expect(result.source).toBe('bundled');
  });

  it('ignores malformed 200 JSON responses and keeps bundled/cached fallback', async () => {
    const fetchMock = jest.fn().mockResolvedValueOnce(
      mockFetchResponse(200, {data: {schemaVersion: 99, models: []}}),
    );
    global.fetch = fetchMock as unknown as typeof fetch;

    const warn = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
    const result = await fetchRecitationModelManifest({
      force: true,
      bypassCooldown: true,
    });
    warn.mockRestore();

    expect(result.source).toBe('bundled');
  });
});
