// @ai-generated
import {parseVerseReference} from '@/utils/search/verseReference';

describe('parseVerseReference', () => {
  it('reads surah:ayah in Latin and Arabic-Indic digits', () => {
    expect(parseVerseReference('2:255')).toEqual({surah: 2, ayah: 255});
    expect(parseVerseReference(' 18 10 ')).toEqual({surah: 18, ayah: 10});
    expect(parseVerseReference('٢:٢٥٥')).toEqual({surah: 2, ayah: 255});
    expect(parseVerseReference('112.4')).toEqual({surah: 112, ayah: 4});
  });

  it('ignores what is not a real ayah', () => {
    expect(parseVerseReference('2:300')).toBeNull();
    expect(parseVerseReference('115:1')).toBeNull();
    expect(parseVerseReference('2:0')).toBeNull();
    expect(parseVerseReference('2:')).toBeNull();
    expect(parseVerseReference('rahman')).toBeNull();
  });
});
