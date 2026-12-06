/**
 * Integration tests verifying Expo's built-in `locales` config in app.config.js
 * emits localized iOS InfoPlist.strings (permission prompts + display name)
 * and Android values-b+<lang>/strings.xml across all 20 shipped languages.
 */

const fs = require('fs');
const os = require('os');
const path = require('path');
const {IOSConfig, AndroidConfig} = require('expo/config-plugins');
const xcode = require('xcode');
const appConfig = require('../../app.config.js').expo;

const REPO_ROOT = path.resolve(__dirname, '..', '..');

const REQUIRED_IOS_KEYS = [
  'CFBundleDisplayName',
  'NSMicrophoneUsageDescription',
  'NSAppleMusicUsageDescription',
  'NSCameraUsageDescription',
];

describe('app.config.js OS permission & display-name localization', () => {
  let tmpDir;

  beforeEach(() => {
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bayaan-locales-test-'));
    fs.cpSync(
      path.join(REPO_ROOT, 'app-store', 'strings'),
      path.join(tmpDir, 'app-store', 'strings'),
      {recursive: true},
    );
    fs.mkdirSync(path.join(tmpDir, 'ios', 'Bayaan.xcodeproj'), {
      recursive: true,
    });
    fs.mkdirSync(path.join(tmpDir, 'ios', 'Bayaan', 'Supporting'), {
      recursive: true,
    });
    fs.copyFileSync(
      path.join(REPO_ROOT, 'ios', 'Bayaan.xcodeproj', 'project.pbxproj'),
      path.join(tmpDir, 'ios', 'Bayaan.xcodeproj', 'project.pbxproj'),
    );
    fs.copyFileSync(
      path.join(REPO_ROOT, 'ios', 'Bayaan', 'AppDelegate.swift'),
      path.join(tmpDir, 'ios', 'Bayaan', 'AppDelegate.swift'),
    );
    fs.mkdirSync(
      path.join(tmpDir, 'android', 'app', 'src', 'main', 'res', 'values'),
      {recursive: true},
    );
    fs.copyFileSync(
      path.join(
        REPO_ROOT,
        'android',
        'app',
        'src',
        'main',
        'res',
        'values',
        'strings.xml',
      ),
      path.join(
        tmpDir,
        'android',
        'app',
        'src',
        'main',
        'res',
        'values',
        'strings.xml',
      ),
    );
  });

  afterEach(() => {
    fs.rmSync(tmpDir, {recursive: true, force: true});
  });

  it('generates all 20 iOS InfoPlist.strings files and registers them idempotently', async () => {
    const langs = Object.keys(appConfig.locales);
    expect(langs).toHaveLength(20);

    const pbxPath = path.join(
      tmpDir,
      'ios',
      'Bayaan.xcodeproj',
      'project.pbxproj',
    );
    const project = xcode.project(pbxPath);
    project.parseSync();

    await IOSConfig.Locales.setLocalesAsync(appConfig, {
      projectRoot: tmpDir,
      project,
    });
    const afterFirstRun = project.writeSync();

    await IOSConfig.Locales.setLocalesAsync(appConfig, {
      projectRoot: tmpDir,
      project,
    });
    const afterSecondRun = project.writeSync();
    expect(afterSecondRun).toBe(afterFirstRun);

    for (const lang of langs) {
      const stringsPath = path.join(
        tmpDir,
        'ios',
        'Bayaan',
        'Supporting',
        `${lang}.lproj`,
        'InfoPlist.strings',
      );
      expect(fs.existsSync(stringsPath)).toBe(true);
      const contents = fs.readFileSync(stringsPath, 'utf8');
      const expected = JSON.parse(
        fs.readFileSync(
          path.join(
            REPO_ROOT,
            'app-store',
            'strings',
            lang,
            'native-plist.json',
          ),
          'utf8',
        ),
      );
      for (const key of REQUIRED_IOS_KEYS) {
        expect(contents).toContain(`"${key}" = "${expected.ios[key]}";`);
      }
    }
  });

  it('generates all 20 Android values-b+<lang>/strings.xml files (mapping id -> in)', async () => {
    await AndroidConfig.Locales.setLocalesAsync(appConfig, {
      projectRoot: tmpDir,
    });

    const resDir = path.join(tmpDir, 'android', 'app', 'src', 'main', 'res');
    const langs = Object.keys(appConfig.locales);
    for (const lang of langs) {
      const androidTag = lang === 'id' ? 'in' : lang;
      const xmlPath = path.join(
        resDir,
        `values-b+${androidTag}`,
        'strings.xml',
      );
      expect(fs.existsSync(xmlPath)).toBe(true);
      const xml = fs.readFileSync(xmlPath, 'utf8');
      const expected = JSON.parse(
        fs.readFileSync(
          path.join(
            REPO_ROOT,
            'app-store',
            'strings',
            lang,
            'native-plist.json',
          ),
          'utf8',
        ),
      );
      expect(xml).toContain(
        `<string name="app_name">"${expected.android.app_name}"</string>`,
      );
    }
  });
});
