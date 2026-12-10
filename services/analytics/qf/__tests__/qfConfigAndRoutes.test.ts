// @ai-generated
import {readQfAnalyticsConfig} from '../qfAnalyticsConfig';
import {routeFromSegments} from '../qfRoutes';

const ON = {
  EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED: 'true',
  EXPO_PUBLIC_BAYAAN_API_KEY: 'byn_key',
};

describe('readQfAnalyticsConfig', () => {
  it('is on only with the flag, an API and its key', () => {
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
