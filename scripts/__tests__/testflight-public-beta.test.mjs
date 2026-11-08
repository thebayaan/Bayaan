#!/usr/bin/env node
// @ai
//
// scripts/__tests__/testflight-public-beta.test.mjs
// -------------------------------------------------
// The TestFlight group lookup of scripts/testflight-public-beta.mjs. On
// 2026-11-08 (public beta 4419) App Store Connect refused
// `/v1/apps/{id}/betaGroups?filter[name]=...` with HTTP 400, so `--apply` set
// the What to Test text and then stopped before the group and Beta App Review.
//
// Run:  node --test scripts/__tests__/testflight-public-beta.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {betaGroupPath, trainClosed} from '../testflight-public-beta.mjs';

describe('betaGroupPath', () => {
  it('uses the top-level betaGroups endpoint with an app filter', () => {
    const p = betaGroupPath('1234567890', 'Public Beta');
    assert.ok(p.startsWith('/v1/betaGroups?'), p);
    assert.match(p, /filter\[app\]=1234567890/);
    assert.match(p, /filter\[name\]=Public%20Beta/);
  });
  it('never uses the app relationship path that answers HTTP 400', () => {
    assert.doesNotMatch(betaGroupPath('1', 'Public Beta'), /\/v1\/apps\//);
  });
});

describe('trainClosed', () => {
  it('reads an approved version as closed and a version in review as open', () => {
    assert.equal(trainClosed('READY_FOR_SALE'), true);
    assert.equal(trainClosed('WAITING_FOR_REVIEW'), false);
    assert.equal(trainClosed(undefined), false);
  });
});
