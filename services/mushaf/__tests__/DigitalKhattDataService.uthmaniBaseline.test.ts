// @ai-generated
/**
 * dk_v1, dk_v2 and qcf_v2, the renderers there were besides dk_indopak,
 * serve what they served before the IndoPak text came in (commit 262616e1).
 * On the real DigitalKhattDataService over the bundled DBs (bundledDkSqlite:
 * node:sqlite, Node >= 22.13; skipped without it), for Hafs and Warsh: the
 * layout identity key, and every line of the 604 pages and the text of every
 * verse, byte for byte. BASELINE holds what this file found at 262616e1, run
 * there with BASELINE_PRINT=1 (the lines and the verses as SHA-256 of their
 * JSON). dk_1441 (Madani 1441) came after, on lines of its own, and Warsh
 * under dk_indopak is served the Uthmani text: their three rows are what
 * this file found at 782a61bd, before IndoPak's own pages were a line
 * layout. Every case serves the Madani pages, numbered 1-604.
 * dk_v2 (Madani 1421) later took lines of its own, the 1421H lines with
 * one word moved on page 254 ('1421r'): its rows are those lines and their
 * identity (MADANI_1421_LINES_SHA8), the same verses; the lineLayout test
 * checks that only 254:6 and 254:7 differ.
 */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('expo-sqlite', () =>
  jest
    .requireActual('@/services/mushaf/__fixtures__/bundledDkSqlite')
    .bundledDkSqliteModule(),
);
jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///data/user/0/app.test/files/',
  readDirectoryAsync: async () => [],
  getInfoAsync: async () => ({exists: false}),
}));

import {createHash} from 'crypto';
import {
  useMushafSettingsStore,
  type MushafRenderer,
  type RewayahId,
} from '@/store/mushafSettingsStore';
import {DigitalKhattDataService} from '../DigitalKhattDataService';
import {bundledDkFile, hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';

interface Served {
  identity: string | null;
  lineCount: number;
  lines: string;
  verses: string;
}

/** What each rewayah served at 262616e1, under each of the three renderers. */
const HAFS: Served = {
  identity: 'hafs@d6f5ffbd.b332b2c8',
  lineCount: 9046,
  lines: '2e099f38cd3f33d57141463080fb5846a02a7337cbe7453f97f3acc6b92fd7c3',
  verses: '12abe6ccb11245250b6af27ed008538ac7965d0eff7583e127f88c677c79707a',
};
const WARSH: Served = {
  identity: 'warsh@de226764.b332b2c8.0971c088',
  lineCount: 9046,
  lines: '1cd27daae00bb82f351d56a36c36831a61a39f673f5aae8796cfff7160a94d91',
  verses: '3117c4fd24830123f41e7865d1b1e052a14794e9f537e2a2964a24a3f89dc6e6',
};
/** dk_v2 on Madani 1421's own lines ('1421r'). */
const HAFS_1421R: Served = {
  ...HAFS,
  identity: 'hafs@d6f5ffbd.b9ea832a',
  lines: '6a2edf65e7bf851ab96e34ce6398ceeb01147bc4e21cce11583ee372953f7632',
};
const WARSH_1421R: Served = {
  ...WARSH,
  identity: 'warsh@de226764.b9ea832a.0971c088',
  lines: 'a18757a45a7ec2c4bd676113945bb28cc7f2e2eec1ed8f2dbd6af879fdf1726d',
};
const BASELINE: Record<string, Served> = {
  'hafs dk_v1': HAFS,
  'hafs dk_v2': HAFS_1421R,
  'hafs qcf_v2': HAFS,
  'warsh dk_v1': WARSH,
  'warsh dk_v2': WARSH_1421R,
  'warsh qcf_v2': WARSH,
  // As at 782a61bd: the 1441H print's lines (Madani 1441). Warsh under
  // dk_indopak is served as dk_v2 serves it: the store moves to that font.
  'hafs dk_1441': {
    identity: 'hafs@d6f5ffbd.9774529d',
    lineCount: 9046,
    lines: 'd2ac5daeba6bed31b3f02da992cfeb6b08fec59429638f4a8a841e78ff809b77',
    verses: HAFS.verses,
  },
  'warsh dk_1441': {
    identity: 'warsh@de226764.9774529d.0971c088',
    lineCount: 9046,
    lines: '937d3927bd49749164834532d0ecd730b42f44fa17ce095301e2764059c26cda',
    verses: WARSH.verses,
  },
  'warsh dk_indopak': WARSH_1421R,
};

const CASES: [RewayahId, MushafRenderer][] = [
  ['hafs', 'dk_v1'],
  ['hafs', 'dk_v2'],
  ['hafs', 'qcf_v2'],
  ['warsh', 'dk_v1'],
  ['warsh', 'dk_v2'],
  ['warsh', 'qcf_v2'],
  ['hafs', 'dk_1441'],
  ['warsh', 'dk_1441'],
  ['warsh', 'dk_indopak'],
];

const sha256 = (value: unknown) =>
  createHash('sha256').update(JSON.stringify(value)).digest('hex');

/** Every Hafs verse key, in order. */
function verseKeys(): string[] {
  const {DatabaseSync} = require('node:sqlite');
  const db = new DatabaseSync(bundledDkFile('dk_words'), {readOnly: true});
  try {
    return db
      .prepare(
        "SELECT DISTINCT surah || ':' || ayah AS verse FROM words ORDER BY id",
      )
      .all()
      .map((row: {verse: string}) => row.verse);
  } finally {
    db.close();
  }
}

async function served(
  rewayah: RewayahId,
  mushafRenderer: MushafRenderer,
  verses: readonly string[],
): Promise<Served> {
  useMushafSettingsStore.setState({rewayah, mushafRenderer});
  const dk = new DigitalKhattDataService();
  await dk.initialize();
  // The Madani pages, numbered 1-604, and no page after them.
  expect({
    rewayah,
    mushafRenderer,
    edition: dk.servedPageEdition,
    pages: dk.getPageCount(),
    after: dk.getPageLines(605),
  }).toEqual({
    rewayah,
    mushafRenderer,
    edition: 'madani',
    pages: 604,
    after: [],
  });
  const lines: string[] = [];
  for (let page = 1; page <= 604; page++) {
    for (const line of dk.getPageLines(page)) lines.push(dk.getLineText(line));
  }
  return {
    identity: dk.getLayoutIdentityKey(),
    lineCount: lines.length,
    lines: sha256(lines),
    verses: sha256(verses.map(verse => dk.getVerseText(verse))),
  };
}

(hasNodeSqlite() ? describe : describe.skip)(
  'the Uthmani words of dk_v1, dk_v2 and qcf_v2, as at 262616e1, and of dk_1441 as at 782a61bd, and of Warsh under dk_indopak as under dk_v2',
  () => {
    let spies: jest.SpyInstance[] = [];
    beforeAll(() => {
      spies = [
        jest.spyOn(console, 'log').mockImplementation(() => undefined),
        jest.spyOn(console, 'warn').mockImplementation(() => undefined),
      ];
    });
    afterAll(() => {
      for (const spy of spies) spy.mockRestore();
      useMushafSettingsStore.setState({
        rewayah: 'hafs',
        mushafRenderer: 'dk_v2',
      });
    });

    it('serves every line and verse, and names its data, as before', async () => {
      const verses = verseKeys();
      expect(verses).toHaveLength(6236);
      const found: Record<string, Served> = {};
      for (const [rewayah, renderer] of CASES) {
        found[`${rewayah} ${renderer}`] = await served(
          rewayah,
          renderer,
          verses,
        );
      }
      if (process.env.BASELINE_PRINT) {
        process.stdout.write(`${JSON.stringify(found, null, 2)}\n`);
        return;
      }
      expect(found).toEqual(BASELINE);
    }, 300_000);
  },
);
