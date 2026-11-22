// @ai-generated
// failureTelemetry: play_requested, playback_failed, download_failed and
// download_stalled. No full URL, no token, and a cap for each event.

jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackPlayRequested: jest.fn(),
    trackPlaybackFailed: jest.fn(),
    trackDownloadFailed: jest.fn(),
    trackDownloadStalled: jest.fn(),
  },
}));

import {analyticsService} from '@/services/analytics/AnalyticsService';
import {useNetworkStore} from '@/store/networkStore';
import {
  FAILURE_TELEMETRY_CAPS,
  __resetFailureTelemetryForTests,
  errorParts,
  httpStatusFromText,
  reportDownloadFailed,
  reportDownloadStalled,
  reportPlaybackFailure,
  reportPlayRequested,
  scrubErrorText,
  setFailureTrackLookup,
  sourceKind,
  urlHost,
} from '../failureTelemetry';

const mockAnalytics = analyticsService as unknown as Record<
  | 'trackPlayRequested'
  | 'trackPlaybackFailed'
  | 'trackDownloadFailed'
  | 'trackDownloadStalled',
  jest.Mock
>;

const STREAM =
  'https://audio.cdn.example.com/reciters/r/hafs/001.mp3?token=SECRET123';
const LOCAL = 'file:///var/mobile/Containers/Data/Documents/001_r.mp3';

const realFetch = global.fetch;

function mockFetchStatus(status: number, cf: string | null = null): jest.Mock {
  const fn = jest.fn(async () => ({
    status,
    headers: {get: (k: string) => (k === 'cf-mitigated' ? cf : null)},
  }));
  global.fetch = fn as unknown as typeof fetch;
  return fn;
}

beforeEach(() => {
  jest.clearAllMocks();
  __resetFailureTelemetryForTests();
  useNetworkStore.setState({isOnline: true});
  global.fetch = realFetch;
});
afterAll(() => {
  global.fetch = realFetch;
});

function sent(mock: jest.Mock): Record<string, unknown> {
  expect(mock).toHaveBeenCalledTimes(1);
  return mock.mock.calls[0][0] as Record<string, unknown>;
}

function noSecretIn(value: unknown): void {
  const text = JSON.stringify(value);
  expect(text).not.toContain('SECRET123');
  expect(text).not.toContain('/reciters/');
  expect(text).not.toContain('Containers');
}

describe('helpers', () => {
  it('urlHost keeps only the host', () => {
    expect(urlHost(STREAM)).toBe('audio.cdn.example.com');
    expect(urlHost('https://user:pw@Example.COM:8443/a?b=c')).toBe(
      'example.com',
    );
    expect(urlHost(LOCAL)).toBe('local');
    expect(urlHost('/abs/path.mp3')).toBe('local');
    expect(urlHost(null)).toBe('unknown');
    expect(urlHost('not a url')).toBe('unknown');
  });

  it('sourceKind tells a stream from a local file', () => {
    expect(sourceKind(STREAM)).toBe('stream');
    expect(sourceKind(LOCAL)).toBe('local_file');
  });

  it('scrubErrorText cuts URLs to their host and paths to their file name', () => {
    const text = scrubErrorText(
      `The operation failed for ${STREAM} (saved to ${LOCAL}) at /private/var/x/y.mp3`,
    );
    expect(text).toContain('https://audio.cdn.example.com');
    expect(text).toContain('file://001_r.mp3');
    expect(text).toContain('y.mp3');
    noSecretIn(text);
    expect(scrubErrorText('x'.repeat(500))).toHaveLength(200);
    expect(scrubErrorText('')).toBeNull();
    expect(scrubErrorText(undefined)).toBeNull();
  });

  it('httpStatusFromText finds a status in common error texts', () => {
    expect(httpStatusFromText('Download failed: HTTP 403')).toBe(403);
    expect(httpStatusFromText('Response code: 429')).toBe(429);
    expect(httpStatusFromText('Invalid status code 404')).toBe(404);
    expect(httpStatusFromText('The network connection was lost.')).toBeNull();
    expect(httpStatusFromText(null)).toBeNull();
  });

  it('errorParts reads message, code and domain', () => {
    const e = Object.assign(new Error(`bad ${STREAM}`), {
      code: 'ERR_X',
      domain: 'NSURLErrorDomain',
    });
    const parts = errorParts(e);
    expect(parts.code).toBe('ERR_X');
    expect(parts.domain).toBe('NSURLErrorDomain');
    noSecretIn(parts);
    expect(errorParts('Source error').message).toBe('Source error');
    expect(errorParts(null)).toEqual({message: null, code: null, domain: null});
  });
});

describe('play_requested', () => {
  it('names the track and the host, never the URL', () => {
    setFailureTrackLookup(() => ({
      reciterId: 'rec-1',
      rewayahId: 'rw-1',
      surahId: 2,
      isUserUpload: false,
    }));
    useNetworkStore.setState({isOnline: false});
    reportPlayRequested(STREAM, 'play', false);
    const props = sent(mockAnalytics.trackPlayRequested);
    expect(props).toEqual({
      reciter_id: 'rec-1',
      rewayah_id: 'rw-1',
      surah_id: 2,
      trigger: 'play',
      source: 'stream',
      url_host: 'audio.cdn.example.com',
      held_source: false,
      network_online: false,
      play_seq: 1,
    });
    noSecretIn(props);
  });

  it('sends nothing without a URL, and stops at the cap', () => {
    reportPlayRequested(undefined, 'play', false);
    expect(mockAnalytics.trackPlayRequested).not.toHaveBeenCalled();
    for (let i = 0; i < FAILURE_TELEMETRY_CAPS.playRequested + 5; i++) {
      reportPlayRequested(LOCAL, 'load_and_play', false);
    }
    expect(mockAnalytics.trackPlayRequested).toHaveBeenCalledTimes(
      FAILURE_TELEMETRY_CAPS.playRequested,
    );
  });

  it('the cap is 500, and play_seq counts each request with a URL past the cap', () => {
    expect(FAILURE_TELEMETRY_CAPS.playRequested).toBe(500);
    reportPlayRequested(STREAM, 'play', true);
    reportPlayRequested(null, 'play', false);
    reportPlayRequested(STREAM, 'load_and_play', false);
    expect(
      mockAnalytics.trackPlayRequested.mock.calls.map(c => c[0].play_seq),
    ).toEqual([1, 2]);
    for (let i = 0; i < FAILURE_TELEMETRY_CAPS.playRequested + 10; i++) {
      reportPlayRequested(LOCAL, 'load_and_play', false);
    }
    const calls = mockAnalytics.trackPlayRequested.mock.calls;
    expect(calls).toHaveLength(FAILURE_TELEMETRY_CAPS.playRequested);
    expect(calls[calls.length - 1][0].play_seq).toBe(
      FAILURE_TELEMETRY_CAPS.playRequested,
    );
  });

  it('a lookup that throws does not stop the event', () => {
    setFailureTrackLookup(() => {
      throw new Error('lookup bug');
    });
    reportPlayRequested(LOCAL, 'play', true);
    expect(sent(mockAnalytics.trackPlayRequested).reciter_id).toBeNull();
  });
});

describe('playback_failed', () => {
  it('a stream failure sends one HEAD probe and its status', async () => {
    const fetchMock = mockFetchStatus(403, 'challenge');
    await reportPlaybackFailure({
      url: STREAM,
      stage: 'load_error',
      error: 'The operation could not be completed',
      elapsedMs: 1234.4,
    });
    expect(fetchMock).toHaveBeenCalledWith(
      STREAM,
      expect.objectContaining({method: 'HEAD'}),
    );
    const props = sent(mockAnalytics.trackPlaybackFailed);
    expect(props).toMatchObject({
      stage: 'load_error',
      source: 'stream',
      url_host: 'audio.cdn.example.com',
      error_message: 'The operation could not be completed',
      http_status: null,
      probe_status: 403,
      probe_cf_mitigated: 'challenge',
      elapsed_ms: 1234,
      network_online: true,
    });
    noSecretIn(props);
  });

  it('playback_failed carries the play_seq of the process, also past the cap', async () => {
    await reportPlaybackFailure({
      url: LOCAL,
      stage: 'load_error',
      error: null,
      elapsedMs: 1,
    });
    expect(mockAnalytics.trackPlaybackFailed.mock.calls[0][0].play_seq).toBe(0);
    const plays = FAILURE_TELEMETRY_CAPS.playRequested + 7;
    for (let i = 0; i < plays; i++) {
      reportPlayRequested(LOCAL, 'play', true);
    }
    await reportPlaybackFailure({
      url: LOCAL,
      stage: 'load_error',
      error: null,
      elapsedMs: 1,
    });
    expect(mockAnalytics.trackPlaybackFailed.mock.calls[1][0].play_seq).toBe(
      plays,
    );
  });

  it.each(['no_player', 'late_error', 'load_threw', 'play_threw'] as const)(
    'a stream %s failure sends no probe',
    async stage => {
      const fetchMock = mockFetchStatus(403);
      await reportPlaybackFailure({
        url: STREAM,
        stage,
        error: 'Source error',
        elapsedMs: 10,
      });
      expect(fetchMock).not.toHaveBeenCalled();
      expect(sent(mockAnalytics.trackPlaybackFailed)).toMatchObject({
        stage,
        source: 'stream',
        probe_status: null,
        probe_cf_mitigated: null,
      });
    },
  );

  it('a failure with no HTTP cause does not spend the probe cap', async () => {
    const fetchMock = mockFetchStatus(503);
    for (const stage of ['no_player', 'play_threw', 'late_error'] as const) {
      for (let i = 0; i < FAILURE_TELEMETRY_CAPS.probe; i++) {
        await reportPlaybackFailure({
          url: STREAM,
          stage,
          error: null,
          elapsedMs: 1,
        });
      }
    }
    expect(fetchMock).not.toHaveBeenCalled();
    for (const stage of ['load_error', 'load_timeout'] as const) {
      await reportPlaybackFailure({
        url: STREAM,
        stage,
        error: null,
        elapsedMs: 1,
      });
    }
    expect(fetchMock).toHaveBeenCalledTimes(2);
    const calls = mockAnalytics.trackPlaybackFailed.mock.calls;
    expect(calls[calls.length - 2][0]).toMatchObject({
      stage: 'load_error',
      probe_status: 503,
    });
    expect(calls[calls.length - 1][0]).toMatchObject({
      stage: 'load_timeout',
      probe_status: 503,
    });
  });

  it('a local file failure sends no probe', async () => {
    const fetchMock = mockFetchStatus(200);
    await reportPlaybackFailure({
      url: LOCAL,
      stage: 'load_error',
      error: null,
      elapsedMs: 10,
    });
    expect(fetchMock).not.toHaveBeenCalled();
    expect(sent(mockAnalytics.trackPlaybackFailed)).toMatchObject({
      source: 'local_file',
      url_host: 'local',
      probe_status: null,
    });
  });

  it('a probe that rejects still sends the event', async () => {
    global.fetch = jest.fn(async () => {
      throw new Error('offline');
    }) as unknown as typeof fetch;
    await reportPlaybackFailure({
      url: STREAM,
      stage: 'load_timeout',
      error: null,
      elapsedMs: 5000,
    });
    expect(sent(mockAnalytics.trackPlaybackFailed)).toMatchObject({
      stage: 'load_timeout',
      probe_status: null,
    });
  });

  it('the probe and the event stop at their caps', async () => {
    const fetchMock = mockFetchStatus(429);
    for (let i = 0; i < FAILURE_TELEMETRY_CAPS.playbackFailed + 3; i++) {
      await reportPlaybackFailure({
        url: STREAM,
        stage: 'load_error',
        error: null,
        elapsedMs: 1,
      });
    }
    expect(fetchMock).toHaveBeenCalledTimes(FAILURE_TELEMETRY_CAPS.probe);
    expect(mockAnalytics.trackPlaybackFailed).toHaveBeenCalledTimes(
      FAILURE_TELEMETRY_CAPS.playbackFailed,
    );
  });
});

describe('download_failed and download_stalled', () => {
  it('download_failed carries the status, the bytes and the host only', () => {
    reportDownloadFailed({
      reciterId: 'rec-1',
      rewayahId: '',
      surahId: 18,
      stage: 'http_status',
      url: STREAM,
      httpStatus: 403,
      error: new Error(`Download failed: HTTP 403 for ${STREAM}`),
      bytesReceived: 512,
      bytesExpected: 0,
      elapsedMs: 800,
    });
    const props = sent(mockAnalytics.trackDownloadFailed);
    expect(props).toMatchObject({
      reciter_id: 'rec-1',
      rewayah_id: null,
      surah_id: 18,
      stage: 'http_status',
      url_host: 'audio.cdn.example.com',
      http_status: 403,
      bytes_received: 512,
      bytes_expected: null,
      elapsed_ms: 800,
    });
    noSecretIn(props);
  });

  it('download_failed reads a status from the error text when none is given', () => {
    reportDownloadFailed({
      reciterId: 'rec-1',
      surahId: 1,
      stage: 'transfer',
      url: null,
      httpStatus: null,
      error: new Error('Response code: 503'),
      bytesReceived: 0,
      bytesExpected: null,
      elapsedMs: 1,
    });
    expect(sent(mockAnalytics.trackDownloadFailed)).toMatchObject({
      http_status: 503,
      url_host: null,
    });
  });

  it('download_stalled stops at its cap', () => {
    for (let i = 0; i < FAILURE_TELEMETRY_CAPS.downloadStalled + 2; i++) {
      reportDownloadStalled({
        reciterId: 'rec-1',
        surahId: 1,
        url: STREAM,
        waitedMs: 30000,
      });
    }
    expect(mockAnalytics.trackDownloadStalled).toHaveBeenCalledTimes(
      FAILURE_TELEMETRY_CAPS.downloadStalled,
    );
    expect(mockAnalytics.trackDownloadStalled.mock.calls[0][0]).toMatchObject({
      url_host: 'audio.cdn.example.com',
      waited_ms: 30000,
    });
  });
});
