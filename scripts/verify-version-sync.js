#!/usr/bin/env node
/**
 * Pre-archive sanity check: assert that the version+build values in
 * `app.config.ts` (via generate-version.js), `ios/Qariah/Info.plist`, and
 * `android/app/build.gradle` all agree.
 *
 * Why: Sprint 7 hit version drift TWICE — Sprint 5 bumped via app.config.ts
 * but never re-prebuilt, so committed iOS/Android native files stayed at
 * stale `2.2.0/757`. Apple rejected the first build-812 upload because of it.
 * Same root cause again at start of build 813 (committed 812 in Info.plist).
 *
 * Run as the FIRST step in `scripts/ios-archive.sh` and as a postinstall hook
 * (eventually). Exits non-zero if any of the 3 sources disagree, with a clear
 * report of what to fix.
 *
 * Usage:
 *   node scripts/verify-version-sync.js
 *   # Returns:
 *   #   0 if all 3 in sync
 *   #   1 if mismatch (with diagnostic + suggested fix)
 *
 * Sprint 7 standing rule (TECH_DEBT.md row #25). Tracked in retro-sprint-7.md.
 */

const fs = require('fs');
const path = require('path');

const REPO = path.join(__dirname, '..');

function readVersionFromGenerator() {
  // generate-version.js prints a JSON blob; parse it.
  const {execFileSync} = require('child_process');
  const out = execFileSync(
    'node',
    [path.join(__dirname, 'generate-version.js')],
    {encoding: 'utf8'},
  );
  const m = out.match(/\{[\s\S]*?\}/);
  if (!m) throw new Error('Could not parse generate-version.js output');
  const json = JSON.parse(m[0]);
  return {
    semanticVersion: json.semanticVersion,
    buildNumber: String(json.buildNumber),
  };
}

function readVersionFromInfoPlist() {
  const p = path.join(REPO, 'ios/Qariah/Info.plist');
  const text = fs.readFileSync(p, 'utf8');
  const semantic =
    /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]+)<\/string>/.exec(
      text,
    );
  const build =
    /<key>CFBundleVersion<\/key>\s*<string>([^<]+)<\/string>/.exec(text);
  if (!semantic || !build) {
    throw new Error(`Could not parse version from ${p}`);
  }
  return {semanticVersion: semantic[1], buildNumber: build[1], path: p};
}

function readVersionFromAndroidGradle() {
  const p = path.join(REPO, 'android/app/build.gradle');
  const text = fs.readFileSync(p, 'utf8');
  const versionName = /versionName\s+"([^"]+)"/.exec(text);
  const versionCode = /versionCode\s+(\d+)/.exec(text);
  if (!versionName || !versionCode) {
    throw new Error(`Could not parse version from ${p}`);
  }
  return {
    semanticVersion: versionName[1],
    buildNumber: versionCode[1],
    path: p,
  };
}

function main() {
  let truth, ios, android;
  try {
    truth = readVersionFromGenerator();
  } catch (e) {
    console.error('FATAL: generate-version.js failed:', e.message);
    process.exit(2);
  }

  try {
    ios = readVersionFromInfoPlist();
  } catch (e) {
    console.error('FATAL:', e.message);
    process.exit(2);
  }

  try {
    android = readVersionFromAndroidGradle();
  } catch (e) {
    console.error('FATAL:', e.message);
    process.exit(2);
  }

  const truthPair = `${truth.semanticVersion}/${truth.buildNumber}`;
  const iosPair = `${ios.semanticVersion}/${ios.buildNumber}`;
  const androidPair = `${android.semanticVersion}/${android.buildNumber}`;

  const allMatch = truthPair === iosPair && truthPair === androidPair;

  console.log('Version sync check:');
  console.log(`  Source of truth (app.config.ts via generate-version.js): ${truthPair}`);
  console.log(`  iOS Info.plist:                                          ${iosPair}`);
  console.log(`  Android build.gradle:                                    ${androidPair}`);

  if (allMatch) {
    console.log('\n✓ All three sources agree.');
    process.exit(0);
  }

  console.error('\n✗ MISMATCH detected. The 3 version sources disagree.');
  console.error('\nFix:');
  if (iosPair !== truthPair) {
    console.error(
      `  ios/Qariah/Info.plist needs CFBundleShortVersionString=${truth.semanticVersion}, CFBundleVersion=${truth.buildNumber}`,
    );
    console.error(
      `    sed -i '' 's|<string>${ios.semanticVersion}</string>|<string>${truth.semanticVersion}</string>|' ios/Qariah/Info.plist`,
    );
    console.error(
      `    sed -i '' 's|<string>${ios.buildNumber}</string>|<string>${truth.buildNumber}</string>|' ios/Qariah/Info.plist`,
    );
  }
  if (androidPair !== truthPair) {
    console.error(
      `  android/app/build.gradle needs versionName "${truth.semanticVersion}", versionCode ${truth.buildNumber}`,
    );
    console.error(
      `    sed -i '' 's|versionName "${android.semanticVersion}"|versionName "${truth.semanticVersion}"|' android/app/build.gradle`,
    );
    console.error(
      `    sed -i '' 's|versionCode ${android.buildNumber}|versionCode ${truth.buildNumber}|' android/app/build.gradle`,
    );
  }
  console.error(
    '\nOr regenerate via `expo prebuild --clean` (clobbers ios/ + android/ native dirs — destructive).',
  );
  process.exit(1);
}

main();
