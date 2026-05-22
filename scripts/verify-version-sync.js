#!/usr/bin/env node
/**
 * Pre-archive sanity check: assert that the version+build values in
 * `app.config.ts` (via generate-version.js), the iOS `Info.plist`,
 * `android/app/build.gradle`, and `package.json` all agree.
 *
 * Why: version drift between source-of-truth (`app.config.ts`) and the
 * committed native files happens silently — `expo prebuild` regenerates
 * native dirs from the config, but if you bump the config and forget to
 * re-prebuild (or commit the prebuild output to a separate branch), the
 * archive will ship with stale version metadata. Apple rejects uploads
 * whose `CFBundleShortVersionString` is below a previously-shipped value,
 * and Play Store rejects builds with stale `versionCode`. Catching this
 * at archive time costs an extra build cycle.
 *
 * Run as the FIRST step in the iOS archive helper. Default is check-only
 * (no mutation). On drift, exits non-zero with a clear report; consumer
 * decides whether to invoke --fix.
 *
 * Usage:
 *   node scripts/verify-version-sync.js                    # check both platforms; exit 1 on drift
 *   node scripts/verify-version-sync.js --fix              # auto-patch both platforms
 *   node scripts/verify-version-sync.js --platform=ios     # check iOS only
 *   node scripts/verify-version-sync.js --platform=android # check Android only
 *   node scripts/verify-version-sync.js --platform=ios --fix
 *
 * `--platform` (default: both) lets a single-platform archive (e.g. iOS-only
 * release) skip the other platform's drift check. Without it a legitimate
 * Android-only build number bump would block an iOS archive.
 *
 * In scripts/ios-archive.sh, --fix is gated behind `VERIFY_FIX=1` so
 * archive runs don't silently mutate native files, and `--platform=ios`
 * is set so iOS archives don't fail on Android drift. See PR #251 review.
 *
 * Exit codes:
 *   0 — all 4 in sync (after --fix, this means the patch succeeded)
 *   1 — mismatch (without --fix; with --fix, only if patch failed)
 *   2 — parse error in one of the inputs
 *
 * Fork-agnostic: scans `ios/*\/Info.plist` rather than hardcoding the app name.
 *
 * Standing rule: sync the WORKING TREE (sed-patch Info.plist + build.gradle),
 * archive, THEN commit. Committing the sync first bumps the git-rev-list
 * commit count by 1, leaving native files 1 behind the new source-of-truth
 * at archive time. The `--fix` flag here makes the working-tree patch
 * idempotent and one-shot.
 */

const fs = require('fs');
const path = require('path');

const REPO = path.join(__dirname, '..');
const args = process.argv.slice(2);
const FIX = args.includes('--fix');

// `--platform=<ios|android|both>` (default: both). Skip the platform that
// isn't being archived this run. Common case: the iOS App Store and Play
// Store ship on different cadences, so a legitimate Android-only build
// number bump shouldn't block an iOS archive.
//
// Supported forms: --platform=ios, --platform ios, --platform=android, etc.
const PLATFORM = (() => {
  const eq = args.find(a => a.startsWith('--platform='));
  if (eq) return eq.slice('--platform='.length);
  const idx = args.indexOf('--platform');
  if (idx !== -1 && idx + 1 < args.length) return args[idx + 1];
  return 'both';
})();
if (!['ios', 'android', 'both'].includes(PLATFORM)) {
  console.error(
    `--platform must be one of: ios, android, both (got: ${PLATFORM})`,
  );
  process.exit(2);
}
const CHECK_IOS = PLATFORM === 'ios' || PLATFORM === 'both';
const CHECK_ANDROID = PLATFORM === 'android' || PLATFORM === 'both';

function readVersionFromGenerator() {
  const {execFileSync} = require('child_process');
  // `--json-only` makes generate-version.js write only the JSON document,
  // no header. Avoids regex-extracting `{...}` from interleaved log output,
  // which would silently parse the wrong object if the generator ever logs
  // a JSON-shaped line before the result. See PR #251 review.
  const out = execFileSync(
    'node',
    [path.join(__dirname, 'generate-version.js'), '--json-only'],
    {encoding: 'utf8'},
  );
  const json = JSON.parse(out);
  return {
    semanticVersion: json.semanticVersion,
    buildNumber: String(json.buildNumber),
  };
}

// Directory names under `ios/` that are NEVER the app target. Filter
// these out of findInfoPlistPath() — they often contain their own
// Info.plist files (test targets in particular) and could be picked up
// by readdirSync's filesystem-order traversal before the app target.
// See PR #251 review.
const IOS_NON_APP_DIRS = new Set(['Pods', 'build', 'DerivedData']);

// Suffixes that mark a directory as an Xcode test/extension target rather
// than the app target. Test target plists track the test bundle's version,
// which is unrelated to the app's CFBundleShortVersionString — patching
// them silently corrupts the test bundle metadata. Extensions (`*Extension`,
// `*Widget`) are similarly out of scope for this script's intent.
const IOS_NON_APP_SUFFIXES = ['Tests', 'UITests', 'Extension', 'Widget'];

function findInfoPlistPath(repoRoot = REPO) {
  const iosDir = path.join(repoRoot, 'ios');
  if (!fs.existsSync(iosDir)) return null;
  // Scan ios/<AppName>/Info.plist, filtering known non-app entries
  // (Pods, build artifacts) and entries whose name marks them as a test
  // target or extension. If multiple candidates remain after filtering,
  // surface the ambiguity loudly rather than picking one — better to
  // refuse than to silently patch the wrong file.
  const candidates = [];
  for (const entry of fs.readdirSync(iosDir, {withFileTypes: true})) {
    if (!entry.isDirectory()) continue;
    if (entry.name.startsWith('.')) continue;
    if (IOS_NON_APP_DIRS.has(entry.name)) continue;
    if (IOS_NON_APP_SUFFIXES.some(suffix => entry.name.endsWith(suffix))) {
      continue;
    }
    // Skip Xcode project/workspace bundle directories.
    if (
      entry.name.endsWith('.xcodeproj') ||
      entry.name.endsWith('.xcworkspace')
    ) {
      continue;
    }
    const candidate = path.join(iosDir, entry.name, 'Info.plist');
    if (fs.existsSync(candidate)) candidates.push(candidate);
  }
  if (candidates.length === 0) return null;
  if (candidates.length > 1) {
    throw new Error(
      `Ambiguous app target: found multiple ios/<App>/Info.plist candidates ` +
        `after filtering test targets and extensions:\n  ${candidates.join(
          '\n  ',
        )}\n` +
        `Add the non-app directory name to IOS_NON_APP_DIRS or IOS_NON_APP_SUFFIXES ` +
        `in scripts/verify-version-sync.js.`,
    );
  }
  return candidates[0];
}

function readVersionFromInfoPlist(repoRoot = REPO) {
  const p = findInfoPlistPath(repoRoot);
  if (!p) {
    throw new Error(
      'Could not find ios/<App>/Info.plist — has `expo prebuild` run yet?',
    );
  }
  const text = fs.readFileSync(p, 'utf8');
  const semantic =
    /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]+)<\/string>/.exec(
      text,
    );
  const build = /<key>CFBundleVersion<\/key>\s*<string>([^<]+)<\/string>/.exec(
    text,
  );
  if (!semantic || !build) {
    throw new Error(`Could not parse version from ${p}`);
  }
  return {semanticVersion: semantic[1], buildNumber: build[1], path: p};
}

function readVersionFromAndroidGradle(repoRoot = REPO) {
  const p = path.join(repoRoot, 'android/app/build.gradle');
  if (!fs.existsSync(p)) {
    throw new Error(`Could not find ${p} — has \`expo prebuild\` run yet?`);
  }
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

// `package.json` carries only a semantic-version field (no build number) —
// it's read by `scripts/ios-archive.sh` for the archive filename and by
// any tooling that consumes `require('./package.json').version`. We keep
// it in sync with the git-tag source-of-truth so a stale value can't drift
// past archive time. Added Sprint 21 after a beta archive's filename
// read `3.1.2` while Info.plist + build.gradle correctly read `3.1.5`
// (the upload itself was fine; only the artifact filename was misleading).
function readVersionFromPackageJson(repoRoot = REPO) {
  const p = path.join(repoRoot, 'package.json');
  if (!fs.existsSync(p)) {
    throw new Error(`Could not find ${p}`);
  }
  const json = JSON.parse(fs.readFileSync(p, 'utf8'));
  if (typeof json.version !== 'string') {
    throw new Error(`No "version" field in ${p}`);
  }
  return {
    semanticVersion: json.version,
    path: p,
  };
}

function patchInfoPlist(p, current, target) {
  let text = fs.readFileSync(p, 'utf8');
  if (current.semanticVersion !== target.semanticVersion) {
    text = text.replace(
      /<key>CFBundleShortVersionString<\/key>\s*<string>[^<]+<\/string>/,
      `<key>CFBundleShortVersionString</key>\n\t<string>${target.semanticVersion}</string>`,
    );
  }
  if (current.buildNumber !== target.buildNumber) {
    text = text.replace(
      /<key>CFBundleVersion<\/key>\s*<string>[^<]+<\/string>/,
      `<key>CFBundleVersion</key>\n\t<string>${target.buildNumber}</string>`,
    );
  }
  fs.writeFileSync(p, text, 'utf8');
}

function patchAndroidGradle(p, current, target) {
  let text = fs.readFileSync(p, 'utf8');
  if (current.semanticVersion !== target.semanticVersion) {
    text = text.replace(
      /versionName\s+"[^"]+"/,
      `versionName "${target.semanticVersion}"`,
    );
  }
  if (current.buildNumber !== target.buildNumber) {
    text = text.replace(
      /versionCode\s+\d+/,
      `versionCode ${target.buildNumber}`,
    );
  }
  fs.writeFileSync(p, text, 'utf8');
}

// Patch only the top-level "version" string. We deliberately do NOT use
// `JSON.parse → mutate → JSON.stringify` because npm tooling (npm itself,
// yarn, pnpm) is sensitive to formatting/key-ordering in package.json,
// and round-tripping through JSON.stringify would re-format the entire
// file on every drift patch. The regex is anchored on the "version" key
// at the top level (first match — the field appears before "dependencies"
// so no collision with semver strings inside nested ranges).
function patchPackageJson(p, current, target) {
  if (current.semanticVersion === target.semanticVersion) return;
  let text = fs.readFileSync(p, 'utf8');
  text = text.replace(
    /"version":\s*"[^"]+"/,
    `"version": "${target.semanticVersion}"`,
  );
  fs.writeFileSync(p, text, 'utf8');
}

function main() {
  let truth;
  try {
    truth = readVersionFromGenerator();
  } catch (e) {
    console.error('FATAL: generate-version.js failed:', e.message);
    process.exit(2);
  }

  let ios = null;
  if (CHECK_IOS) {
    try {
      ios = readVersionFromInfoPlist(REPO);
    } catch (e) {
      console.error('FATAL:', e.message);
      process.exit(2);
    }
  }

  let android = null;
  if (CHECK_ANDROID) {
    try {
      android = readVersionFromAndroidGradle(REPO);
    } catch (e) {
      console.error('FATAL:', e.message);
      process.exit(2);
    }
  }

  // package.json is platform-agnostic — checked on every run regardless
  // of --platform. It only carries semanticVersion (no build number) so
  // we compare against just truth.semanticVersion.
  let pkg = null;
  try {
    pkg = readVersionFromPackageJson(REPO);
  } catch (e) {
    console.error('FATAL:', e.message);
    process.exit(2);
  }

  const truthPair = `${truth.semanticVersion}/${truth.buildNumber}`;
  const iosPair = ios ? `${ios.semanticVersion}/${ios.buildNumber}` : null;
  const androidPair = android
    ? `${android.semanticVersion}/${android.buildNumber}`
    : null;
  const iosMatch = !CHECK_IOS || iosPair === truthPair;
  const androidMatch = !CHECK_ANDROID || androidPair === truthPair;
  const pkgMatch = pkg.semanticVersion === truth.semanticVersion;
  const allMatch = iosMatch && androidMatch && pkgMatch;

  console.log(`Version sync check (platform=${PLATFORM}):`);
  console.log(
    `  Source of truth (app.config.ts via generate-version.js): ${truthPair}`,
  );
  if (CHECK_IOS) console.log(`  iOS ${ios.path}: ${iosPair}`);
  else console.log('  iOS: skipped (--platform=android)');
  if (CHECK_ANDROID) console.log(`  Android ${android.path}: ${androidPair}`);
  else console.log('  Android: skipped (--platform=ios)');
  console.log(
    `  package.json ${pkg.path}: ${pkg.semanticVersion} (semver only)`,
  );

  if (allMatch) {
    console.log('\n✓ All checked sources agree.');
    process.exit(0);
  }

  if (FIX) {
    console.log('\n--fix: patching working tree to match source-of-truth…');
    if (CHECK_IOS && iosPair !== truthPair) {
      patchInfoPlist(ios.path, ios, truth);
      console.log(`  ✓ ${ios.path} → ${truthPair}`);
    }
    if (CHECK_ANDROID && androidPair !== truthPair) {
      patchAndroidGradle(android.path, android, truth);
      console.log(`  ✓ ${android.path} → ${truthPair}`);
    }
    if (!pkgMatch) {
      patchPackageJson(pkg.path, pkg, truth);
      console.log(`  ✓ ${pkg.path} → ${truth.semanticVersion}`);
    }
    // Re-verify so we report the post-fix state authoritatively.
    const iosAfterPair = CHECK_IOS
      ? (() => {
          const a = readVersionFromInfoPlist(REPO);
          return `${a.semanticVersion}/${a.buildNumber}`;
        })()
      : null;
    const androidAfterPair = CHECK_ANDROID
      ? (() => {
          const a = readVersionFromAndroidGradle(REPO);
          return `${a.semanticVersion}/${a.buildNumber}`;
        })()
      : null;
    const pkgAfter = readVersionFromPackageJson(REPO);
    const iosOk = !CHECK_IOS || iosAfterPair === truthPair;
    const androidOk = !CHECK_ANDROID || androidAfterPair === truthPair;
    const pkgOk = pkgAfter.semanticVersion === truth.semanticVersion;
    if (iosOk && androidOk && pkgOk) {
      console.log('\n✓ Working tree now in sync.');
      console.log(
        'Standing rule: archive BEFORE committing the version sync. ' +
          'Committing first bumps the build count and re-introduces drift.',
      );
      process.exit(0);
    }
    console.error('\n✗ Patch failed — manual fix needed.');
    if (CHECK_IOS) console.error(`  iOS now: ${iosAfterPair}`);
    if (CHECK_ANDROID) console.error(`  Android now: ${androidAfterPair}`);
    console.error(`  package.json now: ${pkgAfter.semanticVersion}`);
    process.exit(1);
  }

  console.error('\n✗ MISMATCH detected. Checked sources disagree.');
  if (CHECK_IOS && iosPair !== truthPair) {
    console.error(
      `  ${ios.path}\n    has    CFBundleShortVersionString=${ios.semanticVersion}, CFBundleVersion=${ios.buildNumber}` +
        `\n    needs  CFBundleShortVersionString=${truth.semanticVersion}, CFBundleVersion=${truth.buildNumber}`,
    );
  }
  if (CHECK_ANDROID && androidPair !== truthPair) {
    console.error(
      `  ${android.path}\n    has    versionName "${android.semanticVersion}", versionCode ${android.buildNumber}` +
        `\n    needs  versionName "${truth.semanticVersion}", versionCode ${truth.buildNumber}`,
    );
  }
  if (!pkgMatch) {
    console.error(
      `  ${pkg.path}\n    has    "version": "${pkg.semanticVersion}"` +
        `\n    needs  "version": "${truth.semanticVersion}"`,
    );
  }
  // Don't suggest manual sed commands — naive `sed s|<string>X</string>|...|`
  // patterns match every <string>X</string> in the plist, not just the
  // CFBundleShortVersionString/CFBundleVersion entries. The auto-patcher
  // (--fix) uses a regex anchored on the CFBundle key to avoid that
  // collision. See PR #251 review.
  console.error(
    '\nResolve by re-running with --fix (auto-patches the working tree):',
  );
  console.error('  node scripts/verify-version-sync.js --fix');
  console.error(
    '\nThen archive. Do NOT commit the patch first — committing bumps the\n' +
      'git-rev-list commit count, re-introducing drift before archive.',
  );
  process.exit(1);
}

// Pure functions exported for unit testing — see scripts/__tests__/.
// `main()` and CLI argv parsing remain script-only.
module.exports = {
  findInfoPlistPath,
  readVersionFromInfoPlist,
  readVersionFromAndroidGradle,
  readVersionFromPackageJson,
  patchInfoPlist,
  patchAndroidGradle,
  patchPackageJson,
  IOS_NON_APP_DIRS,
  IOS_NON_APP_SUFFIXES,
};

if (require.main === module) {
  main();
}
