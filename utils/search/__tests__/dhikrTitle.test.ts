// @ai-generated
import {dhikrTitle} from '../dhikrTitle';

const dhikr = {
  arabic: 'أَعُوذُ بِكَلِمَاتِ اللَّهِ التَّامَّاتِ مِنْ شَرِّ مَا خَلَقَ',
  translation: 'I seek refuge in the perfect words of Allah',
};

describe('dhikrTitle', () => {
  it('names a dhikr by its meaning in English, never the transliteration', () => {
    expect(dhikrTitle(dhikr, 'en')).toBe(
      'I seek refuge in the perfect words of Allah',
    );
  });

  it('uses the Arabic in Arabic', () => {
    expect(dhikrTitle(dhikr, 'ar')).toContain('أَعُوذُ');
  });

  it('falls back to the Arabic without a translation', () => {
    expect(dhikrTitle({...dhikr, translation: null}, 'en')).toContain(
      'أَعُوذُ',
    );
  });

  it('drops an English lead-in that ends with a colon', () => {
    expect(
      dhikrTitle(
        {
          ...dhikr,
          translation:
            'It is also from the Sunnah to recite Aayat ul-Kursee after each prayer: Allah! There is no god but He',
        },
        'en',
      ),
    ).toBe('Allah! There is no god but He');
  });
});
