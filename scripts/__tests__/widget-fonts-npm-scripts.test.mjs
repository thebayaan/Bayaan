#!/usr/bin/env node
// @ai
//
// scripts/__tests__/widget-fonts-npm-scripts.test.mjs
// ---------------------------------------------------
// The widget fonts are git-ignored copies (scripts/sync-widget-fonts.js).
// A build that does not make them has no Quran font in the Home Screen
// widgets (betas 3203, 3490 and 3506). The archive scripts copy them; this
// test checks that the local dev builds and EAS copy them too (TECH_DEBT #363).
//
// Run:  node --test scripts/__tests__/widget-fonts-npm-scripts.test.mjs

import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const pkg = JSON.parse(
  readFileSync(new URL('../../package.json', import.meta.url), 'utf8'),
);

for (const name of ['android', 'ios', 'eas-build-pre-install', 'prebuild']) {
  test(`npm script "${name}" copies the widget fonts first`, () => {
    assert.match(pkg.scripts[name], /^node scripts\/sync-widget-fonts\.js && /);
  });
}
