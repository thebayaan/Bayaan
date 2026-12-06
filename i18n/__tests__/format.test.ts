// @ai-generated
jest.mock('../language', () => ({currentLanguage: 'en'}));

import {
  convertDigits,
  decimalSeparator,
  localizeDigits,
  formatNumber,
  renderGroupSeparator,
  toLocaleUpper,
  getSurahDisplayName,
  getSurahMeaning,
  getReciterDisplayName,
  getTrackArtistDisplay,
  getTrackDisplayTitle,
} from '../format';

const fatiha = {
  name: 'Al-Fatihah',
  name_arabic: 'الفاتحة',
  translated_name_english: 'The Opener',
};

describe('convertDigits', () => {
  it('converts ASCII digits across all registered CLDR numbering systems', () => {
    expect(convertDigits('0123456789', 'latn')).toBe('0123456789');
    expect(convertDigits('0123456789', 'arab')).toBe('٠١٢٣٤٥٦٧٨٩');
    expect(convertDigits('0123456789', 'arabext')).toBe('۰۱۲۳۴۵۶۷۸۹');
    expect(convertDigits('0123456789', 'deva')).toBe('०१२३४५६७८९');
    expect(convertDigits('0123456789', 'beng')).toBe('০১২৩৪৫৬৭৮৯');
  });
});

describe('localizeDigits', () => {
  it('leaves Latin-digit languages untouched', () => {
    expect(localizeDigits('Surah 114, 2:255', 'en')).toBe('Surah 114, 2:255');
    expect(localizeDigits('2:255', 'fr')).toBe('2:255');
    expect(localizeDigits('2:255', 'tr')).toBe('2:255');
    expect(localizeDigits('2:255', 'id')).toBe('2:255');
    expect(localizeDigits('2:255', 'ms')).toBe('2:255');
    expect(localizeDigits('2:255', 'ur')).toBe('2:255');
  });

  it('converts ASCII digits to Arabic-Indic digits in Arabic', () => {
    expect(localizeDigits('2:255', 'ar')).toBe('٢:٢٥٥');
    expect(localizeDigits(1090, 'ar')).toBe('١٠٩٠');
  });

  it('converts ASCII digits to Bengali digits in Bengali', () => {
    expect(localizeDigits('2:255', 'bn')).toBe('২:২৫৫');
    expect(localizeDigits(6236, 'bn')).toBe('৬২৩৬');
  });

  it('converts ASCII digits to Persian (arabext) digits in Persian', () => {
    expect(localizeDigits('2:255', 'fa')).toBe('۲:۲۵۵');
    expect(localizeDigits(6236, 'fa')).toBe('۶۲۳۶');
  });
});

describe('formatNumber', () => {
  it('groups thousands in Western 3-digit groups', () => {
    expect(formatNumber(6236, 'en')).toBe('6,236');
    expect(formatNumber(6236, 'ar')).toBe('٦٬٢٣٦');
    expect(formatNumber(6236, 'fa')).toBe('۶٬۲۳۶');
    expect(formatNumber(999, 'ar')).toBe('٩٩٩');
    expect(formatNumber(6236, 'id')).toBe('6.236');
    expect(formatNumber(6236, 'tr')).toBe('6.236');
    expect(formatNumber(6236, 'es')).toBe('6.236');
    expect(formatNumber(6236, 'de')).toBe('6.236');
    expect(formatNumber(6236, 'bs')).toBe('6.236');
    expect(formatNumber(6236, 'nl')).toBe('6.236');
    expect(formatNumber(6236, 'ru')).toBe('6\u00a0236');
    expect(formatNumber(6236, 'uz')).toBe('6\u00a0236');
    expect(formatNumber(6236, 'ms')).toBe('6,236');
    expect(formatNumber(6236, 'ur')).toBe('6,236');
    expect(formatNumber(6236, 'sw')).toBe('6,236');
    expect(formatNumber(6236, 'ha')).toBe('6,236');
    expect(formatNumber(1234567, 'en')).toBe('1,234,567');
  });

  it('uses South Asian lakh/crore secondary grouping (2 digits) for bn, hi, ml, ta', () => {
    expect(formatNumber(999, 'bn')).toBe('৯৯৯');
    expect(formatNumber(6236, 'bn')).toBe('৬,২৩৬');
    expect(formatNumber(1234567, 'bn')).toBe('১২,৩৪,৫৬৭');
    expect(formatNumber(12345678, 'bn')).toBe('১,২৩,৪৫,৬৭৮');
    expect(formatNumber(-1234567, 'bn')).toBe('-১২,৩৪,৫৬৭');
    expect(formatNumber(1234567, 'hi')).toBe('12,34,567');
    expect(formatNumber(1234567, 'ml')).toBe('12,34,567');
    expect(formatNumber(1234567, 'ta')).toBe('12,34,567');
  });

  it('substitutes U+00A0 NBSP for U+202F in French under Manrope to prevent tofu', () => {
    expect(renderGroupSeparator('fr')).toBe('\u00a0');
    const formatted = formatNumber(6236, 'fr');
    expect(formatted).toBe('6\u00a0236');
    expect(formatted).not.toContain('\u202f');
    expect(formatNumber(1234567, 'fr')).toBe('1\u00a0234\u00a0567');
  });
});

describe('toLocaleUpper', () => {
  it('preserves Turkish dotted/dotless I case rules', () => {
    expect(toLocaleUpper('bilgi', 'tr')).toBe('BİLGİ');
    expect(toLocaleUpper('ıslah', 'tr')).toBe('ISLAH');
    expect(toLocaleUpper('i', 'tr')).toBe('İ');
    expect(toLocaleUpper('i', 'en')).toBe('I');
  });
});

describe('surah and reciter names', () => {
  it('picks the Arabic surah name for Arabic-script languages (ar, ur, fa) and Latin otherwise', () => {
    expect(getSurahDisplayName(fatiha, 'ar')).toBe('الفاتحة');
    expect(getSurahDisplayName(fatiha, 'ur')).toBe('الفاتحة');
    expect(getSurahDisplayName(fatiha, 'fa')).toBe('الفاتحة');
    expect(getSurahDisplayName(fatiha, 'en')).toBe('Al-Fatihah');
    expect(getSurahDisplayName(fatiha, 'bn')).toBe('Al-Fatihah');
    expect(getSurahDisplayName(fatiha, 'fr')).toBe('Al-Fatihah');
  });

  it('shows English surah meaning only in English', () => {
    expect(getSurahMeaning(fatiha, 'en')).toBe('The Opener');
    expect(getSurahMeaning(fatiha, 'ar')).toBeNull();
    expect(getSurahMeaning(fatiha, 'ur')).toBeNull();
    expect(getSurahMeaning(fatiha, 'fr')).toBeNull();
    expect(getSurahMeaning(fatiha, 'tr')).toBeNull();
    expect(getSurahMeaning(fatiha, 'id')).toBeNull();
    expect(getSurahMeaning(fatiha, 'bn')).toBeNull();
    expect(getSurahMeaning(fatiha, 'ms')).toBeNull();
  });

  it('resolves Arabic track titles from surahId for ar & ur but keeps upload titles', () => {
    const track = {title: 'Al-Fatihah', surahId: '1'};
    expect(getTrackDisplayTitle(track, 'ar')).toBe('الفاتحة');
    expect(getTrackDisplayTitle(track, 'ur')).toBe('الفاتحة');
    expect(getTrackDisplayTitle(track, 'en')).toBe('Al-Fatihah');
    expect(
      getTrackDisplayTitle(
        {...track, title: 'My Fatiha', isUserUpload: true},
        'ar',
      ),
    ).toBe('My Fatiha');
  });

  it('uses the bundled Arabic reciter name for ar & ur', () => {
    expect(
      getReciterDisplayName(
        {id: 'b3bca7d8-b004-4511-b46e-f3527f6b1f67', name: 'Mishary Alafasi'},
        'ar',
      ),
    ).toBe('مشاري العفاسي');
    expect(
      getReciterDisplayName(
        {id: 'b3bca7d8-b004-4511-b46e-f3527f6b1f67', name: 'Mishary Alafasi'},
        'ur',
      ),
    ).toBe('مشاري العفاسي');
    expect(getReciterDisplayName({name: 'Mishary Alafasi'}, 'en')).toBe(
      'Mishary Alafasi',
    );
  });

  it('falls back to the English reciter name without an Arabic one', () => {
    expect(getReciterDisplayName({name: 'Mishary'}, 'ar')).toBe('Mishary');
    expect(
      getReciterDisplayName({name: 'Mishary', name_arabic: 'مشاري'}, 'ar'),
    ).toBe('مشاري');
  });

  it('localizes the default My Recitations upload artist while keeping custom upload names', () => {
    expect(
      getTrackArtistDisplay(
        {artist: 'My Recitations', isUserUpload: true},
        'ar',
      ),
    ).toBe('تلاواتي');
    expect(
      getTrackArtistDisplay(
        {artist: 'My Recitations', isUserUpload: true},
        'fr',
      ),
    ).toBe('Mes récitations');
    expect(
      getTrackArtistDisplay(
        {artist: 'My Recitations', isUserUpload: true},
        'en',
      ),
    ).toBe('My Recitations');
    expect(
      getTrackArtistDisplay(
        {
          artist: 'Sheikh Bilal',
          reciterId: 'b3bca7d8-b004-4511-b46e-f3527f6b1f67',
          isUserUpload: true,
        },
        'ar',
      ),
    ).toBe('Sheikh Bilal');
  });
});

describe('decimalSeparator', () => {
  it("matches the language's digits", () => {
    expect(decimalSeparator('en')).toBe('.');
    expect(decimalSeparator('ar')).toBe('٫');
    expect(decimalSeparator('fa')).toBe('٫');
    expect(decimalSeparator('fr')).toBe(',');
    expect(decimalSeparator('tr')).toBe(',');
    expect(decimalSeparator('id')).toBe(',');
    expect(decimalSeparator('es')).toBe(',');
    expect(decimalSeparator('de')).toBe(',');
    expect(decimalSeparator('ru')).toBe(',');
    expect(decimalSeparator('uz')).toBe(',');
    expect(decimalSeparator('bs')).toBe(',');
    expect(decimalSeparator('nl')).toBe(',');
    expect(decimalSeparator('bn')).toBe('.');
    expect(decimalSeparator('hi')).toBe('.');
    expect(decimalSeparator('ml')).toBe('.');
    expect(decimalSeparator('ta')).toBe('.');
  });
});
