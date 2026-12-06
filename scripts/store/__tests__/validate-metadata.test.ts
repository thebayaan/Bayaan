import * as crypto from 'crypto';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import {compileStoreMetadata} from '../compile-metadata';
import {
  getAppStoreDir,
  loadKeywordsFile,
  loadLocaleMetadata,
  loadLocaleNativePlist,
  loadLocaleScreenshots,
  loadLocalesMap,
  utf8ByteLength,
} from '../lib';
import {
  buildPlaySyncPlan,
  createServiceAccountJwt,
} from '../push-play-metadata';
import {
  validateAppStoreDirectory,
  validateIosKeywordsEntry,
  validateLocaleMetadata,
  validateLocaleNativePlist,
  validateLocaleScreenshots,
  validateLocalesMap,
} from '../validate-metadata';

describe('app-store repository validation', () => {
  const appStoreDir = getAppStoreDir();

  it('validates all Wave 0 & Wave 1 store metadata, keywords, screenshots & all 20 shipped native plists cleanly', () => {
    const report = validateAppStoreDirectory(appStoreDir);
    expect(report.errors).toEqual([]);
    expect(report.warnings).toEqual([]);
    expect(report.ok).toBe(true);
    expect(report.checkedLocales).toEqual([
      'ar',
      'bn',
      'bs',
      'de',
      'en',
      'es',
      'fa',
      'fr',
      'ha',
      'hi',
      'id',
      'ml',
      'ms',
      'nl',
      'ru',
      'sw',
      'ta',
      'tr',
      'ur',
      'uz',
    ]);
    expect(report.checkedIosKeywordLocales).toEqual(
      expect.arrayContaining([
        'en-US',
        'en-GB',
        'en-AU',
        'ar-SA',
        'id',
        'ur-PK',
        'tr',
        'fr-FR',
        'fr-CA',
        'bn-BD',
        'ms',
      ]),
    );
  });

  it('maps cross-platform locale codes accurately including March 2026 ASC expansion & Wave 2', () => {
    const map = loadLocalesMap(appStoreDir);
    const byCode = new Map(map.locales.map(entry => [entry.appCode, entry]));

    expect(byCode.get('en')?.asc).toBe('en-US');
    expect(byCode.get('en')?.ascExtraLocales).toEqual(['en-GB', 'en-AU']);
    expect(byCode.get('ar')?.asc).toBe('ar-SA');
    expect(byCode.get('ar')?.play).toBe('ar');
    expect(byCode.get('ur')?.asc).toBe('ur-PK');
    expect(byCode.get('ur')?.play).toBe('ur');
    expect(byCode.get('tr')?.asc).toBe('tr');
    expect(byCode.get('tr')?.play).toBe('tr-TR');
    expect(byCode.get('fr')?.asc).toBe('fr-FR');
    expect(byCode.get('fr')?.ascExtraLocales).toEqual(['fr-CA']);
    expect(byCode.get('bn')?.asc).toBe('bn-BD');
    expect(byCode.get('bn')?.play).toBe('bn-BD');
    expect(byCode.get('ms')?.asc).toBe('ms');
    expect(byCode.get('ms')?.play).toBe('ms');

    // Wave 2 entries present
    for (const wave2Code of [
      'de',
      'ru',
      'es',
      'ml',
      'ta',
      'hi',
      'fa',
      'bs',
      'sq',
      'uz',
      'nl',
      'ha',
      'sw',
      'so',
    ]) {
      expect(byCode.has(wave2Code)).toBe(true);
    }
    expect(byCode.get('ml')?.asc).toBe('ml-IN');
    expect(byCode.get('ta')?.asc).toBe('ta-IN');
    expect(byCode.get('fa')?.asc).toBeNull();
    expect(byCode.get('fa')?.play).toBe('fa');
  });

  it('keeps every iOS keyword slot strictly at or under 100 UTF-8 bytes', () => {
    const keywords = loadKeywordsFile(appStoreDir);
    for (const entry of Object.values(keywords.ios)) {
      expect(utf8ByteLength(entry.keywords)).toBeLessThanOrEqual(100);
    }
    // Verify bn-BD Bengali tight 3-byte/char optimization
    expect(utf8ByteLength(keywords.ios['bn-BD'].keywords)).toBeLessThanOrEqual(
      100,
    );
    expect(utf8ByteLength(keywords.ios['ur-PK'].keywords)).toBeLessThanOrEqual(
      100,
    );
  });

  it('includes Roman Urdu / Banglish discovery sections in ur & bn Play descriptions', () => {
    const urMeta = loadLocaleMetadata('ur', appStoreDir);
    const bnMeta = loadLocaleMetadata('bn', appStoreDir);
    expect(urMeta.full_desc.toLowerCase()).toContain('tarjuma');
    expect(urMeta.full_desc.toLowerCase()).toContain('tafseer');
    expect(bnMeta.full_desc.toLowerCase()).toContain('bangla quran');
  });

  it('features localized reciters & Warsh differentiators in Wave 1 screenshots', () => {
    const idScreens = loadLocaleScreenshots('id', appStoreDir);
    const trScreens = loadLocaleScreenshots('tr', appStoreDir);
    const frScreens = loadLocaleScreenshots('fr', appStoreDir);
    const urScreens = loadLocaleScreenshots('ur', appStoreDir);

    expect(idScreens.slides[1].headline).toContain('Muammar ZA');
    expect(trScreens.slides[1].headline).toContain('Mehmet Emin Ay');
    expect(trScreens.slides[1].subheadline).toContain('Davut Kaya');
    expect(frScreens.slides[1].headline).toContain('Warsh');
    expect(frScreens.slides[1].mockup.screen).toBe('rewayat');
    expect(urScreens.slides[0].badge).toContain('30 پارہ');
  });
});

describe('validateIosKeywordsEntry rules', () => {
  const enMeta = loadLocaleMetadata('en');

  it('enforces exact 100 UTF-8 byte ceiling across Latin, Urdu (2B), and Bengali (3B)', () => {
    const okLatin = 'a'.repeat(100);
    const badLatin = 'a'.repeat(101);
    expect(
      validateIosKeywordsEntry(
        'en-US',
        {appCode: 'en', keywords: okLatin},
        enMeta,
      ),
    ).toEqual([]);
    expect(
      validateIosKeywordsEntry(
        'en-US',
        {appCode: 'en', keywords: badLatin},
        enMeta,
      ),
    ).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          field: 'keywords',
          message: expect.stringContaining('100 UTF-8 byte ceiling'),
        }),
      ]),
    );

    // 33 Bengali chars = 99 bytes (ok), 34 Bengali chars = 102 bytes (fail)
    const bnMeta = loadLocaleMetadata('bn');
    const okBengali = 'ক'.repeat(33);
    const badBengali = 'ক'.repeat(34);
    expect(utf8ByteLength(okBengali)).toBe(99);
    expect(utf8ByteLength(badBengali)).toBe(102);
    expect(
      validateIosKeywordsEntry(
        'bn-BD',
        {appCode: 'bn', keywords: okBengali},
        bnMeta,
      ),
    ).toEqual([]);
    expect(
      validateIosKeywordsEntry(
        'bn-BD',
        {appCode: 'bn', keywords: badBengali},
        bnMeta,
      ),
    ).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          message: expect.stringContaining('102 bytes'),
        }),
      ]),
    );
  });

  it('rejects spaces after commas and empty tokens', () => {
    const issues = validateIosKeywordsEntry(
      'en-US',
      {appCode: 'en', keywords: 'surah, offline,,duas,'},
      enMeta,
    );
    expect(issues.some(i => i.message.includes('Spaces around commas'))).toBe(
      true,
    );
    expect(issues.some(i => i.message.includes('empty token'))).toBe(true);
  });

  it('rejects keyword words duplicating title or subtitle', () => {
    const issues = validateIosKeywordsEntry(
      'en-US',
      {appCode: 'en', keywords: 'quran,mushaf,surah'},
      enMeta,
    );
    expect(issues.some(i => i.message.includes('"quran"'))).toBe(true);
    expect(issues.some(i => i.message.includes('"mushaf"'))).toBe(true);
  });

  it('rejects banned Apple terms in keywords', () => {
    const issues = validateIosKeywordsEntry(
      'en-US',
      {appCode: 'en', keywords: 'surah,iphone,offline'},
      enMeta,
    );
    expect(issues.some(i => i.message.includes('iPhone'))).toBe(true);
  });
});

describe('validateLocaleMetadata, screenshots & glossary rules', () => {
  it('enforces all length caps and banned store terms', () => {
    const bad = {
      title: 'Bayaan: This Title Is Definitely Too Long',
      subtitle: 'This Subtitle Is Also Definitely Too Long',
      short_desc: 'x'.repeat(81),
      promo_text: 'x'.repeat(171),
      full_desc: '#1 Quran app for iPhone users ' + 'x'.repeat(3980),
      whats_new_ios: 'x'.repeat(4001),
      whats_new_play: 'x'.repeat(501),
    };
    const issues = validateLocaleMetadata('en', bad);
    expect(issues.some(i => i.field === 'title')).toBe(true);
    expect(issues.some(i => i.field === 'subtitle')).toBe(true);
    expect(issues.some(i => i.field === 'short_desc')).toBe(true);
    expect(issues.some(i => i.field === 'promo_text')).toBe(true);
    expect(
      issues.some(i => i.field === 'full_desc' && i.message.includes('#1')),
    ).toBe(true);
    expect(
      issues.some(i => i.field === 'full_desc' && i.message.includes('iPhone')),
    ).toBe(true);
    expect(issues.some(i => i.field === 'whats_new_ios')).toBe(true);
    expect(issues.some(i => i.field === 'whats_new_play')).toBe(true);
  });

  it('blocks "Ayah" in Indonesian (id) and Malay (ms) and Indonesian leaks in ms', () => {
    const idMeta = {
      ...loadLocaleMetadata('id'),
      short_desc: 'Baca setiap Ayah dengan tenang',
    };
    const idIssues = validateLocaleMetadata('id', idMeta);
    expect(idIssues.some(i => i.message.includes('"Ayah"'))).toBe(true);

    const msMeta = {
      ...loadLocaleMetadata('ms'),
      short_desc: 'Al-Quran gratis untuk unduh dzikir dan Ayah',
    };
    const msIssues = validateLocaleMetadata('ms', msMeta);
    expect(msIssues.some(i => i.message.includes('"Ayah"'))).toBe(true);
    expect(msIssues.some(i => i.message.includes('"gratis"'))).toBe(true);
    expect(msIssues.some(i => i.message.includes('"unduh"'))).toBe(true);
    expect(msIssues.some(i => i.message.includes('"dzikir"'))).toBe(true);
  });

  it('enforces per-script screenshot line-length caps', () => {
    const map = loadLocalesMap();
    const bnEntry = map.locales.find(l => l.appCode === 'bn');
    if (!bnEntry) {
      throw new Error('Expected bn entry in locales.map.json');
    }
    const bnScreens = loadLocaleScreenshots('bn');
    const mutated = {
      ...bnScreens,
      slides: bnScreens.slides.map((s, idx) =>
        idx === 0 ? {...s, headline: 'ক'.repeat(35)} : s,
      ),
    };
    const issues = validateLocaleScreenshots('bn', mutated, bnEntry);
    expect(
      issues.some(
        i => i.field === 'slides[0].headline' && i.message.includes('Exceeds'),
      ),
    ).toBe(true);
  });

  it('rejects missing required InfoPlist keys', () => {
    const enPlist = loadLocaleNativePlist('en');
    const broken = {
      ...enPlist,
      ios: {...enPlist.ios, NSMicrophoneUsageDescription: ''},
    };
    const issues = validateLocaleNativePlist('en', broken);
    expect(
      issues.some(i => i.field === 'ios.NSMicrophoneUsageDescription'),
    ).toBe(true);
  });

  it('rejects Wave 0/1 locales missing metadata.json and incomplete Wave 2 store directories', () => {
    const appStoreDir = getAppStoreDir();
    const tmpStore = fs.mkdtempSync(
      path.join(os.tmpdir(), 'bayaan-store-wave-test-'),
    );
    try {
      fs.cpSync(appStoreDir, tmpStore, {recursive: true});
      // Removing Wave 1 metadata.json must still fail validation
      fs.unlinkSync(path.join(tmpStore, 'strings', 'id', 'metadata.json'));
      // Adding metadata.json without screenshots.json on Wave 2 must fail
      fs.copyFileSync(
        path.join(appStoreDir, 'strings', 'en', 'metadata.json'),
        path.join(tmpStore, 'strings', 'fa', 'metadata.json'),
      );
      const report = validateAppStoreDirectory(tmpStore);
      expect(report.ok).toBe(false);
      expect(
        report.errors.some(
          e => e.locale === 'id' && e.message.includes('Missing metadata.json'),
        ),
      ).toBe(true);
      expect(
        report.errors.some(
          e =>
            e.locale === 'fa' && e.message.includes('Missing screenshots.json'),
        ),
      ).toBe(true);
    } finally {
      fs.rmSync(tmpStore, {recursive: true, force: true});
    }
  });

  it('detects wrong ASC mapping for Urdu (passing bare ur instead of ur-PK)', () => {
    const map = loadLocalesMap();
    const broken = {
      ...map,
      locales: map.locales.map(l =>
        l.appCode === 'ur' ? {...l, asc: 'ur'} : l,
      ),
    };
    const issues = validateLocalesMap(broken);
    expect(
      issues.some(i => i.locale === 'ur' && i.message.includes('ur-PK')),
    ).toBe(true);
  });
});

describe('compileStoreMetadata and push-play-metadata helpers', () => {
  let tmpDir: string;

  beforeEach(() => {
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bayaan-store-test-'));
  });

  afterEach(() => {
    fs.rmSync(tmpDir, {recursive: true, force: true});
  });

  it('compiles ASC, Play, and Native artifacts and builds a valid Play sync plan', () => {
    const result = compileStoreMetadata({
      outDir: tmpDir,
      version: '2.3.0',
    });

    expect(result.ascLocales).toContain('ur-PK');
    expect(result.ascLocales).toContain('bn-BD');
    expect(result.ascLocales).toContain('en-AU');
    expect(result.playLocales).toContain('ur');
    expect(result.playLocales).toContain('tr-TR');
    expect(result.playLocales).toContain('bn-BD');

    // Verify canonical asc files exist
    const urAppInfo = JSON.parse(
      fs.readFileSync(
        path.join(tmpDir, 'asc', 'app-info', 'ur-PK.json'),
        'utf8',
      ),
    );
    expect(urAppInfo.name).toContain('قرآن');

    const bnVersion = JSON.parse(
      fs.readFileSync(
        path.join(tmpDir, 'asc', 'version', '2.3.0', 'bn-BD.json'),
        'utf8',
      ),
    );
    expect(utf8ByteLength(bnVersion.keywords)).toBeLessThanOrEqual(100);

    // Verify native compilation covers all 20 shipped locales (Wave 0/1 + 12 Wave 2 native-plist locales)
    expect(result.nativeLocales).toHaveLength(20);
    expect(result.nativeLocales).toEqual(
      expect.arrayContaining([
        'en',
        'ar',
        'id',
        'ur',
        'tr',
        'fr',
        'bn',
        'ms',
        'fa',
        'es',
        'de',
        'ru',
        'hi',
        'sw',
        'ha',
        'uz',
        'bs',
        'nl',
        'ml',
        'ta',
      ]),
    );

    // Verify Android XML native output
    const arXml = fs.readFileSync(
      path.join(tmpDir, 'native', 'android', 'values-ar', 'strings.xml'),
      'utf8',
    );
    expect(arXml).toContain('<string name="app_name">بيان</string>');

    const faIosPlist = JSON.parse(
      fs.readFileSync(path.join(tmpDir, 'native', 'ios', 'fa.json'), 'utf8'),
    );
    expect(faIosPlist.CFBundleDisplayName).toBe('Bayaan');
    expect(faIosPlist.NSMicrophoneUsageDescription).toContain('میکروفون');

    const faAndroidXml = fs.readFileSync(
      path.join(tmpDir, 'native', 'android', 'values-fa', 'strings.xml'),
      'utf8',
    );
    expect(faAndroidXml).toContain('<string name="app_name">Bayaan</string>');

    // Verify Play dry-run sync plan
    const plan = buildPlaySyncPlan({
      playDir: path.join(tmpDir, 'play'),
      onlyText: true,
      locales: ['ur', 'tr-TR', 'bn-BD'],
    });
    expect(plan.packageName).toBe('com.bayaan.app');
    expect(plan.onlyText).toBe(true);
    expect(plan.locales.map(l => l.language)).toEqual(['bn-BD', 'tr-TR', 'ur']);
  });

  it('signs a valid RS256 Google service account JWT', () => {
    const {privateKey, publicKey} = crypto.generateKeyPairSync('rsa', {
      modulusLength: 2048,
      publicKeyEncoding: {type: 'spki', format: 'pem'},
      privateKeyEncoding: {type: 'pkcs8', format: 'pem'},
    });

    const jwt = createServiceAccountJwt(
      {
        client_email: 'ci-bot@bayaan-test.iam.gserviceaccount.com',
        private_key: privateKey,
      },
      'https://www.googleapis.com/auth/androidpublisher',
      1700000000,
    );

    const parts = jwt.split('.');
    expect(parts).toHaveLength(3);

    const header = JSON.parse(
      Buffer.from(parts[0], 'base64url').toString('utf8'),
    );
    const payload = JSON.parse(
      Buffer.from(parts[1], 'base64url').toString('utf8'),
    );
    expect(header).toEqual({alg: 'RS256', typ: 'JWT'});
    expect(payload.iss).toBe('ci-bot@bayaan-test.iam.gserviceaccount.com');
    expect(payload.exp).toBe(1700003600);

    const verifier = crypto.createVerify('RSA-SHA256');
    verifier.update(`${parts[0]}.${parts[1]}`);
    verifier.end();
    expect(verifier.verify(publicKey, Buffer.from(parts[2], 'base64url'))).toBe(
      true,
    );
  });
});
