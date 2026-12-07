// @ai-generated
import {adhkarRoot} from '../useAdhkarStack';

describe('adhkarRoot', () => {
  it('keeps adhkar opened from Search in the Search stack', () => {
    expect(adhkarRoot(['(tabs)', '(b.search)'])).toBe(
      '/(tabs)/(b.search)/adhkar',
    );
    expect(adhkarRoot(['(tabs)', '(b.search)', 'adhkar', '[superId]'])).toBe(
      '/(tabs)/(b.search)/adhkar',
    );
  });

  it('uses Home everywhere else', () => {
    expect(adhkarRoot(['(tabs)', '(a.home)'])).toBe('/(tabs)/(a.home)/adhkar');
    expect(adhkarRoot(['(tabs)', '(c.collection)'])).toBe(
      '/(tabs)/(a.home)/adhkar',
    );
    expect(adhkarRoot(['settings'])).toBe('/(tabs)/(a.home)/adhkar');
  });
});
