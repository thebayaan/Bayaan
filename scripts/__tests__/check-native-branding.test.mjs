#!/usr/bin/env node
// @ai
//
// scripts/__tests__/check-native-branding.test.mjs
// ------------------------------------------------
// Node built-in test runner (node:test + node:assert) for
// scripts/check-native-branding.mjs, the app's iOS project part (#981).
//
// The upstream sync of 2026-11-16 brought an Info.plist purpose string that
// said "Bayaan" (NSMicrophoneUsageDescription). The check read only modules/
// and targets/, so it passed. These tests prove that it now fails on the
// brand word in the app's Info.plist and in its InfoPlist.strings.
//
// Run:  node --test scripts/__tests__/check-native-branding.test.mjs
//       npm run test:scripts   (all the script tests)
//
// The tests run the script against a throw-away repository root (argv[2]),
// so they never read the real tree.

import {describe, it, beforeEach, afterEach} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdirSync, mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const SCRIPT = fileURLToPath(
  new URL('../check-native-branding.mjs', import.meta.url),
);
const NAME = ['Bay', 'aan'].join('');

let root;

function write(rel, text) {
  const file = join(root, rel);
  mkdirSync(dirname(file), {recursive: true});
  writeFileSync(file, text);
}

function check() {
  const run = spawnSync(process.execPath, [SCRIPT, root], {encoding: 'utf8'});
  return {status: run.status, out: `${run.stdout}${run.stderr}`};
}

function infoPlist(purpose) {
  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<plist version="1.0">',
    '<dict>',
    `\t<key>${NAME}AppGroup</key>`,
    '\t<string>group.org.example.app</string>',
    '\t<key>NSMicrophoneUsageDescription</key>',
    `\t<string>${purpose}</string>`,
    '</dict>',
    '</plist>',
    '',
  ].join('\n');
}

beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), 'check-native-branding-'));
});

afterEach(() => {
  rmSync(root, {recursive: true, force: true});
});

describe('check-native-branding.mjs: the iOS app project (#981)', () => {
  it('fails on the brand word in an Info.plist purpose string', () => {
    write(
      'ios/Qariah/Info.plist',
      infoPlist(
        `${NAME} uses the microphone to follow along as you recite. Audio stays on your device.`,
      ),
    );
    const r = check();
    assert.equal(r.status, 1, r.out);
    assert.match(r.out, /ios\/Qariah\/Info\.plist:7: /);
  });

  it('passes a Qariah purpose string and a brand word in a <key>', () => {
    write(
      'ios/Qariah/Info.plist',
      infoPlist('Qariah does not use the microphone.'),
    );
    const r = check();
    assert.equal(r.status, 0, r.out);
  });

  it('fails on the brand word in InfoPlist.strings, with the bare keys that Expo writes', () => {
    write(
      'ios/Qariah/Supporting/ar.lproj/InfoPlist.strings',
      [
        'CFBundleDisplayName = "قارئة";',
        `NSMicrophoneUsageDescription = "${NAME} uses the microphone.";`,
      ].join('\n'),
    );
    const r = check();
    assert.equal(r.status, 1, r.out);
    assert.match(
      r.out,
      /InfoPlist\.strings:2: .* value of "NSMicrophoneUsageDescription"/,
    );
  });

  it('does not read ios/Pods or ios/build', () => {
    write('ios/Pods/Some/Info.plist', infoPlist(`${NAME} pod text`));
    write('ios/build/Qariah.app/Info.plist', infoPlist(`${NAME} build text`));
    const r = check();
    assert.equal(r.status, 0, r.out);
  });
});
