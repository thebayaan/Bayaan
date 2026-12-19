// @ai-generated
import {analyticsBuildId, readQfAnalyticsConfig} from '../qfAnalyticsConfig';
import {routeFromSegments} from '../qfRoutes';

const ON = {
  EXPO_PUBLIC_BAYAAN_API_KEY: 'byn_key',
};

it('allows dev only in development builds', () => {
  expect(analyticsBuildId(undefined, true)).toBe('dev');
  expect(analyticsBuildId(undefined, false)).toBeNull();
  expect(
    analyticsBuildId({semanticVersion: '2.4.0', buildNumber: ' '}, false),
  ).toBeNull();
  expect(
    analyticsBuildId(
      {semanticVersion: '2.4.0', buildNumber: 1312, gitHash: 'abcdef1234'},
      false,
    ),
  ).toBe('2.4.0+1312.abcdef1');
});

describe('readQfAnalyticsConfig', () => {
  it('defaults to on with an API and key unless explicitly disabled', () => {
    expect(
      readQfAnalyticsConfig(
        {...ON, EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED: 'false'},
        'https://api.example.test',
      ).enabled,
    ).toBe(false);
    expect(readQfAnalyticsConfig(ON, 'https://api.example.test')).toEqual({
      enabled: true,
      apiUrl: 'https://api.example.test',
      apiKey: 'byn_key',
    });
    expect(readQfAnalyticsConfig({}, 'https://api.example.test').enabled).toBe(
      false,
    );
    expect(readQfAnalyticsConfig(ON, '  ').enabled).toBe(false);
    expect(
      readQfAnalyticsConfig(
        {...ON, EXPO_PUBLIC_BAYAAN_API_KEY: ''},
        'https://api.example.test',
      ).enabled,
    ).toBe(false);
  });

  it('obeys the global analytics kill switch', () => {
    expect(
      readQfAnalyticsConfig(
        {...ON, EXPO_PUBLIC_ANALYTICS_ENABLED: 'false'},
        'https://api.example.test',
      ),
    ).toEqual({enabled: false, apiUrl: '', apiKey: ''});
  });
});

describe('routeFromSegments', () => {
  it('keeps route patterns, tab names and no IDs', () => {
    expect(routeFromSegments(['(tabs)', '(a.home)', 'reciter', '[id]'])).toBe(
      'home/reciter/[id]',
    );
    expect(routeFromSegments(['(tabs)', '(b.search)'])).toBe('search');
    expect(routeFromSegments(['mushaf', '[page]'])).toBe('mushaf/[page]');
    expect(routeFromSegments(['oauth', 'callback'])).toBe('oauth/callback');
    expect(routeFromSegments([])).toBe('index');
  });
});
