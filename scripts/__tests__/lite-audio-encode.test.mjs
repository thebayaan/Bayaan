#!/usr/bin/env node
// @ai
//
// scripts/__tests__/lite-audio-encode.test.mjs
// --------------------------------------------
// The lite copy of a file has the key `lite/` + the key of the original
// (TECH_DEBT #197). The key list uses the URL rule of
// utils/recitationAudioUrl.ts, so the script encodes the files that the app
// asks for.
//
// Run:  node --test scripts/__tests__/lite-audio-encode.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

import {buildKeyList, keyOfUrl, liteKeyFor} from '../lite-audio-encode.mjs';

const HOST = 'https://new.qariah-storage.xyz';

const catalog = [
  {
    slug: 'reciter-a',
    rewayat: [
      {
        server: `${HOST}/reciters/reciter-a/hafs`,
        surah_list: [1, 2, 18, 114, null],
        surah_metadata: [
          {surah: 1, is_full: true},
          // A legacy partial: a range, but no audio_path. Unsuffixed path.
          {surah: 18, is_full: false, range: {from: 1, to: 10}},
          // A suffixed partial.
          {
            surah: 2,
            is_full: false,
            range: {from: 1, to: 141},
            audio_path: 'suffixed',
          },
        ],
      },
      {
        server: `${HOST}/reciters/reciter-a/warsh`,
        surah_list: [36],
        // A bad range gives the legacy path.
        surah_metadata: [
          {
            surah: 36,
            is_full: false,
            range: {from: 9, to: 2},
            audio_path: 'suffixed',
          },
        ],
      },
    ],
  },
  {
    slug: 'reciter-b',
    rewayat: [{server: `${HOST}/reciters/reciter-b/hafs`, surah_list: [5]}],
  },
];

describe('lite-audio-encode key list', () => {
  it('lists one entry for each listed surah, with padding and range suffixes', () => {
    const keys = buildKeyList(catalog).map(f => f.originalKey);
    assert.deepEqual(keys, [
      'reciters/reciter-a/hafs/001.mp3',
      'reciters/reciter-a/hafs/002-1-141.mp3',
      'reciters/reciter-a/hafs/018.mp3',
      'reciters/reciter-a/hafs/114.mp3',
      'reciters/reciter-a/warsh/036.mp3',
      'reciters/reciter-b/hafs/005.mp3',
    ]);
  });

  it('puts every lite key under lite/ + the original key', () => {
    for (const f of buildKeyList(catalog)) {
      assert.equal(f.liteKey, `lite/${f.originalKey}`);
    }
    assert.equal(
      liteKeyFor('reciters/maryam-amir/hafs/018.mp3'),
      'lite/reciters/maryam-amir/hafs/018.mp3',
    );
    assert.throws(() => liteKeyFor('lite/reciters/x/hafs/001.mp3'));
  });

  it('limits the list to one reciter and names the rewayah', () => {
    const list = buildKeyList(catalog, {reciter: 'reciter-b'});
    assert.equal(list.length, 1);
    assert.equal(list[0].rewayah, 'hafs');
    assert.equal(list[0].reciter, 'reciter-b');
  });

  it('takes the key from the URL path', () => {
    assert.equal(
      keyOfUrl(`${HOST}/reciters/a/hafs/001.mp3`),
      'reciters/a/hafs/001.mp3',
    );
  });

  it('keeps the port the same as utils/recitationAudioUrl.ts', () => {
    const here = fileURLToPath(new URL('.', import.meta.url));
    const ts = readFileSync(
      join(here, '..', '..', 'utils', 'recitationAudioUrl.ts'),
      'utf8',
    );
    // The rule that the port copies. A change here means: change the port too.
    assert.match(
      ts,
      /entry\.audio_path !== 'suffixed' \|\| entry\.is_full !== false/,
    );
    assert.match(
      ts,
      /\$\{rewayat\.server\}\/\$\{padded\}-\$\{range\.from\}-\$\{range\.to\}\.mp3/,
    );
    assert.match(ts, /String\(surahId\)\.padStart\(3, '0'\)/);
  });
});
