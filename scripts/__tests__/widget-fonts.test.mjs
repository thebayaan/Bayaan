// @ai
//
// Tests for scripts/lib/widget-fonts.mjs, scripts/check-widget-fonts.mjs and
// the wiring of the font steps in the build scripts (Sprint 51): a release
// build must hold the widget fonts, and the scripts must copy and check them.
// The tests build small zip files and folders in a temp folder. They need no
// build, no `zip` tool and no device.
//
// Run:  node --test scripts/__tests__/widget-fonts.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import {Buffer} from 'node:buffer';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';
import {fileURLToPath} from 'node:url';

import {
  ANDROID_FONT_FILES,
  IOS_FONT_FILES,
  WIDGET_APPEX,
  artifactKind,
  checkWidgetFonts,
  describeResult,
  listZipEntries,
} from '../lib/widget-fonts.mjs';

const ROOT = fileURLToPath(new URL('../..', import.meta.url));
const CLI = path.join(ROOT, 'scripts', 'check-widget-fonts.mjs');
const FONT_BYTES = Buffer.from('font');

function tempDir() {
  return mkdtempSync(path.join(os.tmpdir(), 'qariah-widget-fonts-'));
}

/** Write an unsigned 64-bit little-endian number (the tests use small values). */
function write64(buffer, value, at) {
  buffer.writeUInt32LE(value, at);
  buffer.writeUInt32LE(0, at + 4);
}

/**
 * Write a zip file with stored (not compressed) entries. `entries` maps a name
 * to a Buffer. With `zip64` the file uses the zip64 end records and the zip64
 * extra field, as a large file does.
 */
function writeZip(file, entries, {zip64 = false} = {}) {
  const parts = [];
  const central = [];
  let offset = 0;
  for (const [name, data] of Object.entries(entries)) {
    const nameBytes = Buffer.from(name);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt32LE(data.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBytes.length, 26);
    parts.push(local, nameBytes, data);

    const extra = Buffer.alloc(zip64 ? 12 : 0);
    if (zip64) {
      extra.writeUInt16LE(0x0001, 0);
      extra.writeUInt16LE(8, 2);
      write64(extra, data.length, 4);
    }
    const header = Buffer.alloc(46);
    header.writeUInt32LE(0x02014b50, 0);
    header.writeUInt16LE(20, 4);
    header.writeUInt16LE(20, 6);
    header.writeUInt32LE(data.length, 20);
    header.writeUInt32LE(zip64 ? 0xffffffff : data.length, 24);
    header.writeUInt16LE(nameBytes.length, 28);
    header.writeUInt16LE(extra.length, 30);
    header.writeUInt32LE(offset, 42);
    central.push(header, nameBytes, extra);
    offset += 30 + nameBytes.length + data.length;
  }
  const directory = Buffer.concat(central);
  const count = Object.keys(entries).length;
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(zip64 ? 0xffff : count, 8);
  end.writeUInt16LE(zip64 ? 0xffff : count, 10);
  end.writeUInt32LE(zip64 ? 0xffffffff : directory.length, 12);
  end.writeUInt32LE(zip64 ? 0xffffffff : offset, 16);
  const tail = [directory];
  if (zip64) {
    const record = Buffer.alloc(56);
    record.writeUInt32LE(0x06064b50, 0);
    write64(record, 44, 4);
    record.writeUInt16LE(45, 12);
    record.writeUInt16LE(45, 14);
    write64(record, count, 24);
    write64(record, count, 32);
    write64(record, directory.length, 40);
    write64(record, offset, 48);
    const locator = Buffer.alloc(20);
    locator.writeUInt32LE(0x07064b50, 0);
    write64(locator, offset + directory.length, 8);
    locator.writeUInt32LE(1, 16);
    tail.push(record, locator);
  }
  tail.push(end);
  writeFileSync(file, Buffer.concat([...parts, ...tail]));
}

/** The zip entries of a build that has every font under `prefix`. */
function fontEntries(prefix, fonts = ANDROID_FONT_FILES) {
  return Object.fromEntries(fonts.map(font => [prefix + font, FONT_BYTES]));
}

/** An .xcarchive folder with the app, the widget and the share extension. */
function writeArchive(
  dir,
  {widgetFonts = IOS_FONT_FILES, shareFonts = [], widget = true} = {},
) {
  const plugins = path.join(
    dir,
    'Products',
    'Applications',
    'Qariah.app',
    'PlugIns',
  );
  const put = (appex, fonts, size = FONT_BYTES) => {
    mkdirSync(path.join(plugins, appex), {recursive: true});
    writeFileSync(path.join(plugins, appex, 'Info.plist'), '<plist/>');
    for (const font of fonts)
      writeFileSync(path.join(plugins, appex, font), size);
  };
  put('ShareExtension.appex', shareFonts);
  if (widget) put(WIDGET_APPEX, widgetFonts);
  return plugins;
}

describe('listZipEntries', () => {
  it('lists the names and the sizes of a zip file', () => {
    const dir = tempDir();
    try {
      const file = path.join(dir, 'a.zip');
      writeZip(file, {
        'a/b.txt': Buffer.from('hello'),
        'c.bin': Buffer.alloc(0),
      });
      assert.deepEqual(listZipEntries(file), [
        {name: 'a/b.txt', size: 5},
        {name: 'c.bin', size: 0},
      ]);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('reads a zip64 file', () => {
    const dir = tempDir();
    try {
      const file = path.join(dir, 'a64.zip');
      writeZip(
        file,
        {'x.txt': Buffer.from('abc'), 'y.txt': Buffer.from('abcdef')},
        {zip64: true},
      );
      assert.deepEqual(listZipEntries(file), [
        {name: 'x.txt', size: 3},
        {name: 'y.txt', size: 6},
      ]);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('throws on a file that is not a zip file', () => {
    const dir = tempDir();
    try {
      const file = path.join(dir, 'not.zip');
      writeFileSync(file, 'this is not a zip file at all, only text');
      assert.throws(() => listZipEntries(file), /not a zip file/);
      const tiny = path.join(dir, 'tiny.zip');
      writeFileSync(tiny, 'x');
      assert.throws(() => listZipEntries(tiny), /not a zip file/);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
});

describe('artifactKind', () => {
  it('names the three kinds of build', () => {
    assert.equal(artifactKind('/x/app-release.apk'), 'apk');
    assert.equal(artifactKind('/x/app-release.AAB'), 'aab');
    assert.equal(artifactKind('/x/Qariah-3.2.2-1.xcarchive'), 'xcarchive');
    assert.equal(artifactKind('/x/Qariah-3.2.2-1.xcarchive/'), 'xcarchive');
  });
  it('throws on any other name', () => {
    assert.throws(() => artifactKind('/x/Qariah.ipa'), /expected an .apk/);
  });
});

describe('an Android build', () => {
  const cases = [
    ['aab', 'base/assets/fonts/'],
    ['apk', 'assets/fonts/'],
  ];
  for (const [kind, prefix] of cases) {
    it(`passes a .${kind} that holds every font`, () => {
      const dir = tempDir();
      try {
        const file = path.join(dir, `app.${kind}`);
        writeZip(file, fontEntries(prefix));
        const result = checkWidgetFonts(file);
        assert.equal(result.ok, true);
        assert.equal(result.kind, kind);
        assert.deepEqual(result.missing, []);
        assert.match(describeResult(result)[0], /^ok /);
      } finally {
        rmSync(dir, {recursive: true, force: true});
      }
    });
    it(`fails a .${kind} with no font, as the builds 3490 and 3506 had`, () => {
      const dir = tempDir();
      try {
        const file = path.join(dir, `app.${kind}`);
        // What the shipped builds held: the widget JSON, and the app fonts as raw resources.
        writeZip(file, {
          [`${kind === 'aab' ? 'base/' : ''}assets/widgets/ayat.json`]:
            FONT_BYTES,
          [`${kind === 'aab' ? 'base/' : ''}res/raw/assets_fonts_manropebold.ttf`]:
            FONT_BYTES,
        });
        const result = checkWidgetFonts(file);
        assert.equal(result.ok, false);
        assert.deepEqual(result.missing, [...ANDROID_FONT_FILES]);
        const text = describeResult(result).join('\n');
        assert.match(text, /^FAIL /);
        assert.match(text, /DigitalKhattFont\.otf/);
        assert.match(text, new RegExp(prefix.replaceAll('/', '\\/')));
      } finally {
        rmSync(dir, {recursive: true, force: true});
      }
    });
    it(`names each missing font of a .${kind}`, () => {
      const dir = tempDir();
      try {
        const file = path.join(dir, `app.${kind}`);
        writeZip(
          file,
          fontEntries(prefix, [
            'DigitalKhattFont.otf',
            'ScheherazadeNew-Regular.ttf',
          ]),
        );
        const result = checkWidgetFonts(file);
        assert.equal(result.ok, false);
        assert.deepEqual(result.missing, ['surah_names.ttf']);
      } finally {
        rmSync(dir, {recursive: true, force: true});
      }
    });
    it(`fails a .${kind} with an empty font`, () => {
      const dir = tempDir();
      try {
        const file = path.join(dir, `app.${kind}`);
        writeZip(file, {
          ...fontEntries(prefix),
          [`${prefix}surah_names.ttf`]: Buffer.alloc(0),
        });
        const result = checkWidgetFonts(file);
        assert.equal(result.ok, false);
        assert.deepEqual(result.missing, []);
        assert.deepEqual(result.empty, ['surah_names.ttf']);
        assert.match(
          describeResult(result).join('\n'),
          /empty in .*surah_names\.ttf/,
        );
      } finally {
        rmSync(dir, {recursive: true, force: true});
      }
    });
  }
  it('does not accept the AAB folder in an APK, or the APK folder in an AAB', () => {
    const dir = tempDir();
    try {
      const apk = path.join(dir, 'app.apk');
      writeZip(apk, fontEntries('base/assets/fonts/'));
      assert.equal(checkWidgetFonts(apk).ok, false);
      const aab = path.join(dir, 'app.aab');
      writeZip(aab, fontEntries('assets/fonts/'));
      assert.equal(checkWidgetFonts(aab).ok, false);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('reads the fonts of a zip64 AAB', () => {
    const dir = tempDir();
    try {
      const aab = path.join(dir, 'app64.aab');
      writeZip(aab, fontEntries('base/assets/fonts/'), {zip64: true});
      assert.equal(checkWidgetFonts(aab).ok, true);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
});

describe('an iOS archive', () => {
  it('passes an archive whose widget holds every font', () => {
    const dir = tempDir();
    try {
      const archive = path.join(dir, 'Qariah.xcarchive');
      writeArchive(archive);
      const result = checkWidgetFonts(archive);
      assert.equal(result.ok, true);
      assert.equal(result.kind, 'xcarchive');
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('fails an archive whose widget holds no font, as the builds 3490 and 3506 had', () => {
    const dir = tempDir();
    try {
      const archive = path.join(dir, 'Qariah.xcarchive');
      writeArchive(archive, {widgetFonts: []});
      const result = checkWidgetFonts(archive);
      assert.equal(result.ok, false);
      assert.deepEqual(result.missing, [...IOS_FONT_FILES]);
      assert.match(
        describeResult(result).join('\n'),
        /BayaanWidgetsExtension\.appex/,
      );
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('reads the widget extension, not another extension', () => {
    const dir = tempDir();
    try {
      const archive = path.join(dir, 'Qariah.xcarchive');
      writeArchive(archive, {widgetFonts: [], shareFonts: IOS_FONT_FILES});
      assert.equal(checkWidgetFonts(archive).ok, false);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('names the fonts that are missing or empty', () => {
    const dir = tempDir();
    try {
      const archive = path.join(dir, 'Qariah.xcarchive');
      const plugins = writeArchive(archive, {
        widgetFonts: ['DigitalKhattFont.otf'],
      });
      writeFileSync(path.join(plugins, WIDGET_APPEX, 'surah_names.ttf'), '');
      const result = checkWidgetFonts(archive);
      assert.equal(result.ok, false);
      assert.deepEqual(result.missing, ['ScheherazadeNew-Regular.ttf']);
      assert.deepEqual(result.empty, ['surah_names.ttf']);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('fails an archive that has no widget extension', () => {
    const dir = tempDir();
    try {
      const archive = path.join(dir, 'Qariah.xcarchive');
      writeArchive(archive, {widget: false});
      const result = checkWidgetFonts(archive);
      assert.equal(result.ok, false);
      assert.match(
        describeResult(result).join('\n'),
        /has no BayaanWidgetsExtension\.appex/,
      );
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('throws on a folder that is not an archive', () => {
    const dir = tempDir();
    try {
      const archive = path.join(dir, 'Empty.xcarchive');
      mkdirSync(archive);
      assert.throws(
        () => checkWidgetFonts(archive),
        /no Products\/Applications/,
      );
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
});

describe('scripts/check-widget-fonts.mjs', () => {
  const run = (...args) =>
    spawnSync(process.execPath, [CLI, ...args], {encoding: 'utf8'});

  it('exits 0 for a build with the fonts', () => {
    const dir = tempDir();
    try {
      const aab = path.join(dir, 'app.aab');
      writeZip(aab, fontEntries('base/assets/fonts/'));
      const result = run(aab);
      assert.equal(result.status, 0, result.stderr);
      assert.match(result.stdout, /^ok /);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('exits 1 and says how to fix it for a build without the fonts', () => {
    const dir = tempDir();
    try {
      const good = path.join(dir, 'good.aab');
      writeZip(good, fontEntries('base/assets/fonts/'));
      const bad = path.join(dir, 'bad.apk');
      writeZip(bad, {'assets/widgets/ayat.json': FONT_BYTES});
      const result = run(good, bad);
      assert.equal(result.status, 1);
      assert.match(result.stderr, /FAIL {2}bad\.apk/);
      assert.match(result.stderr, /sync-widget-fonts\.js/);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
  it('exits 2 for a wrong call, a missing file or a file that is not a zip file', () => {
    assert.equal(run().status, 2);
    assert.equal(run('--help').status, 2);
    const dir = tempDir();
    try {
      assert.equal(run(path.join(dir, 'missing.aab')).status, 2);
      const text = path.join(dir, 'text.aab');
      writeFileSync(text, 'not a zip file, only some text');
      const result = run(text);
      assert.equal(result.status, 2);
      assert.match(result.stderr, /ERROR/);
      assert.equal(run(path.join(dir, 'a.ipa')).status, 2);
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  });
});

describe('the font list matches the rest of the repository', () => {
  const syncSource = readFileSync(
    path.join(ROOT, 'scripts', 'sync-widget-fonts.js'),
    'utf8',
  );
  const destinations = [...syncSource.matchAll(/'([^']+\.(?:otf|ttf))'/g)]
    .map(match => match[1])
    .filter(
      file =>
        file.startsWith('targets/widgets/') || file.includes('/assets/fonts/'),
    );

  it('lists the Android fonts that sync-widget-fonts.js copies', () => {
    const android = destinations
      .filter(file =>
        file.startsWith(
          'modules/bayaan-widgets/android/src/main/assets/fonts/',
        ),
      )
      .map(file => path.basename(file));
    assert.deepEqual([...android].sort(), [...ANDROID_FONT_FILES].sort());
  });
  it('lists the iOS fonts that sync-widget-fonts.js copies', () => {
    const ios = destinations
      .filter(file => file.startsWith('targets/widgets/'))
      .map(file => path.basename(file));
    assert.deepEqual([...ios].sort(), [...IOS_FONT_FILES].sort());
  });
  it('lists the fonts that the widget Info.plist loads (UIAppFonts)', () => {
    const plist = readFileSync(
      path.join(ROOT, 'targets', 'widgets', 'Info.plist'),
      'utf8',
    );
    const block = plist.match(
      /<key>UIAppFonts<\/key>\s*<array>([\s\S]*?)<\/array>/,
    );
    assert.ok(block, 'UIAppFonts is missing from targets/widgets/Info.plist');
    const fonts = [...block[1].matchAll(/<string>([^<]+)<\/string>/g)].map(
      match => match[1],
    );
    assert.deepEqual([...fonts].sort(), [...IOS_FONT_FILES].sort());
  });
  it('names the widget extension of targets/widgets/expo-target.config.js', () => {
    const config = readFileSync(
      path.join(ROOT, 'targets', 'widgets', 'expo-target.config.js'),
      'utf8',
    );
    assert.match(
      config,
      new RegExp(`name: '${WIDGET_APPEX.replace('.appex', '')}'`),
    );
  });
  it('keeps every copied font out of git', t => {
    const copies = destinations;
    assert.ok(copies.length > 0, 'no font copy found in sync-widget-fonts.js');
    try {
      execFileSync('git', ['-C', ROOT, 'rev-parse', '--git-dir'], {
        stdio: 'ignore',
      });
    } catch {
      t.skip('not a git checkout');
      return;
    }
    for (const file of copies) {
      const ignored = spawnSync('git', [
        '-C',
        ROOT,
        'check-ignore',
        '-q',
        file,
      ]);
      assert.equal(ignored.status, 0, `${file} must be in .gitignore`);
    }
  });
});

describe('the build scripts copy and check the widget fonts', () => {
  const read = name => readFileSync(path.join(ROOT, 'scripts', name), 'utf8');
  const at = (text, needle) => {
    const index = text.indexOf(needle);
    assert.notEqual(index, -1, `${needle} is missing`);
    return index;
  };

  it('android-archive.sh copies the fonts before Gradle, and checks the APK and the AAB', () => {
    const text = read('android-archive.sh');
    const sync = at(text, 'node "$SCRIPT_DIR/sync-widget-fonts.js"');
    const apk = at(text, '\n./gradlew assembleRelease -P');
    const aab = at(text, '\n    ./gradlew bundleRelease\n');
    const checkApk = at(text, 'check-widget-fonts.mjs" "$APK_PATH"');
    const checkAab = at(text, 'check-widget-fonts.mjs" "$AAB_PATH"');
    const archive = at(text, 'Durable archive');
    const upload = at(text, 'android-upload-play.sh" --track');
    assert.ok(sync < apk, 'the copy must run before the first Gradle build');
    assert.ok(
      apk < checkApk && checkApk < aab,
      'check the APK after it is built',
    );
    assert.ok(
      aab < checkAab && checkAab < upload,
      'check the AAB before the upload',
    );
    assert.ok(
      checkApk < archive,
      'check the APK before the durable archive copy',
    );
  });
  it('qariah-ios-archive.sh copies the fonts after the dry run and before the child archive', () => {
    const text = read('qariah-ios-archive.sh');
    const dryRun = at(text, 'Dry run: the identity this archive would build');
    const dryRunExit = text.indexOf('exit 0', dryRun);
    const sync = at(text, 'node "$SCRIPT_DIR/sync-widget-fonts.js"');
    const child = at(text, 'bash "$SCRIPT_DIR/ios-archive.sh"');
    assert.ok(dryRunExit > dryRun, 'the dry run block has no exit 0');
    assert.ok(dryRunExit < sync, 'a dry run must not copy the fonts');
    assert.ok(sync < child, 'copy the fonts before the child archives');
  });
  it('ios-archive.sh checks the archive before the export and the upload', () => {
    const text = read('ios-archive.sh');
    const created = at(text, 'Archive created at');
    const check = at(
      text,
      '/check-widget-fonts.mjs" "$ARCHIVE_PATH" || exit 1',
    );
    const exportStep = at(text, 'EXPORT_CMD=(xcodebuild -exportArchive');
    const upload = at(text, 'xcrun altool --upload-app');
    assert.ok(created < check && check < exportStep && exportStep < upload);
  });
  it('bootstrap-worktree.sh copies the fonts', () => {
    assert.match(
      read('bootstrap-worktree.sh'),
      /^\s+node "\$HERE\/scripts\/sync-widget-fonts\.js"$/m,
    );
  });
});
