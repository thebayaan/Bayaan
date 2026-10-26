#!/usr/bin/env node
// @ai
//
// scripts/check-widget-fonts.mjs
// ------------------------------
// Qariah (Sprint 51): fail when a finished build lacks the widget fonts. The
// archive scripts call it after the build, before an export or an upload:
//   scripts/android-archive.sh   the APK and the AAB
//   scripts/ios-archive.sh       the .xcarchive
// The checks are in scripts/lib/widget-fonts.mjs. It reads the build and
// changes nothing.
//
// Usage:
//   node scripts/check-widget-fonts.mjs <build>...
//   <build> is an .apk, an .aab or an .xcarchive folder.
//
// Exit codes: 0 every build has the fonts, 1 a build lacks a font (or has an
// empty one), 2 the call is wrong or a file cannot be read.

import process from 'node:process';

import {
  FIX_HINT,
  checkWidgetFonts,
  describeResult,
} from './lib/widget-fonts.mjs';

const builds = process.argv.slice(2);
if (builds.length === 0 || builds.some(arg => arg.startsWith('-'))) {
  console.error(
    'usage: node scripts/check-widget-fonts.mjs <apk|aab|xcarchive>...',
  );
  process.exit(2);
}

let failed = false;
let broken = false;
for (const build of builds) {
  try {
    const result = checkWidgetFonts(build);
    const lines = describeResult(result);
    (result.ok ? console.log : console.error)(lines.join('\n'));
    if (!result.ok) failed = true;
  } catch (error) {
    console.error(`ERROR ${build}: ${error.message}`);
    broken = true;
  }
}
if (failed) console.error(FIX_HINT);
process.exit(broken ? 2 : failed ? 1 : 0);
