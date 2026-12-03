// @ai-generated
/**
 * Renderer dk_indopak on the real DigitalKhattDataService, over the bundled
 * DBs (bundledDkSqlite: node:sqlite, Node >= 22.13; skipped without it). The
 * page lines draw DigitalKhatt's IndoPak text (dk_words_indopak.db) while the
 * reader shows Hafs under that renderer, and the Uthmani words otherwise:
 *  - the lines of pages 1, 2, 3, 50 and 604 are the IndoPak words of their
 *    slots, a basmala line the IndoPak basmala, and slot 72:16:1 holds the
 *    two words the IndoPak text writes there;
 *  - every overlay's spans (getLineWordSpans) index that same text;
 *  - the layout identity key and the cache version change with the
 *    renderer, and change back;
 *  - until IndoPak's own pages are served, its words are set on the 1421H
 *    lines, numbered 1-604; while they load, those lines keep the Uthmani
 *    words and their tajweed, and nothing is announced (no placeholder);
 *  - a switch from IndoPak to Madani 1441 sets the pages on the 1441H
 *    print's lines and the Uthmani words in one update: no subscriber sees
 *    the IndoPak text on those lines;
 *  - tajweed paints nothing on it;
 *  - the words DB is what build-indopak-words.mjs builds from the vendored
 *    text.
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

import {spawnSync} from 'child_process';
import * as path from 'path';
import {isTajweedEnabled} from '@/components/mushaf/skia/pageOverlays';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import {
  digitalKhattDataService as dk,
  getIndoPakTextIdentityKey,
  getRewayahDataIdentityKey,
  type DKLine,
} from '../DigitalKhattDataService';
import {bundledDkFile, hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';
import {getLineWordSpans} from '../lineWordSpans';
import {getLineTajweedMap} from '../TajweedMappingService';

const ROOT = path.resolve(__dirname, '../../..');
const PAGES = [1, 2, 3, 50, 604];

function readAll(base: string, sql: string): Record<string, unknown>[] {
  const {DatabaseSync} = require('node:sqlite');
  const db = new DatabaseSync(bundledDkFile(base), {readOnly: true});
  try {
    return db.prepare(sql).all();
  } finally {
    db.close();
  }
}

/** Slot texts by id, and the id of each location. */
function wordsOf(base: string) {
  const texts = new Map<number, string>();
  const ids = new Map<string, number>();
  for (const row of readAll(base, 'SELECT id, location, text FROM words')) {
    texts.set(Number(row.id), String(row.text ?? ''));
    ids.set(String(row.location), Number(row.id));
  }
  return {texts, ids};
}

/** A line as the slots give it: their words, blank ones left out. */
function joined(
  texts: Map<number, string>,
  first: number,
  last: number,
): string {
  const parts: string[] = [];
  for (let id = first; id <= last; id++) {
    const text = texts.get(id) ?? '';
    if (text) parts.push(text);
  }
  return parts.join(' ');
}

async function until(condition: () => boolean, what: string): Promise<void> {
  for (let tries = 0; tries < 2000 && !condition(); tries++) {
    await new Promise(resolve => setTimeout(resolve, 1));
  }
  if (!condition()) throw new Error(`Timed out waiting for ${what}`);
}

const setRenderer = (
  mushafRenderer: 'dk_v1' | 'dk_v2' | 'dk_1441' | 'dk_indopak' | 'qcf_v2',
) => useMushafSettingsStore.setState({mushafRenderer});

const linesOf = (page: number): DKLine[] => dk.getPageLines(page);

(hasNodeSqlite() ? describe : describe.skip)(
  'the IndoPak text of renderer dk_indopak',
  () => {
    const indopak = hasNodeSqlite()
      ? wordsOf('dk_words_indopak')
      : {texts: new Map<number, string>(), ids: new Map<string, number>()};
    const uthmani = hasNodeSqlite()
      ? wordsOf('dk_words')
      : {texts: new Map<number, string>(), ids: new Map<string, number>()};
    const indopakBasmala = joined(indopak.texts, 1, 5);
    let spies: jest.SpyInstance[] = [];

    beforeAll(async () => {
      spies = [
        jest.spyOn(console, 'log').mockImplementation(() => undefined),
        jest.spyOn(console, 'warn').mockImplementation(() => undefined),
      ];
      useMushafSettingsStore.setState({
        rewayah: 'hafs',
        mushafRenderer: 'dk_v2',
      });
      await dk.initialize();
    });
    afterAll(() => {
      for (const spy of spies) spy.mockRestore();
    });

    it('draws the Uthmani words under dk_v2, then the IndoPak words under dk_indopak, and back', async () => {
      const uthmaniKey = getRewayahDataIdentityKey('hafs');
      expect(dk.pageText).toBe('uthmani');
      expect(dk.getLayoutIdentityKey()).toBe(uthmaniKey);
      const firstVersion = dk.getCacheVersion();
      const changes: string[] = [];
      const unsubscribe = dk.subscribeCacheChanges(() =>
        changes.push(dk.pageText),
      );

      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words');
      const indopakKey = dk.getLayoutIdentityKey();
      expect(indopakKey).toBe(getIndoPakTextIdentityKey());
      expect(indopakKey).toBe(`${uthmaniKey}.${indopakKey?.split('.').pop()}`);
      expect(indopakKey).toMatch(/\.indopak-[0-9a-f]{8}$/);
      const indopakVersion = dk.getCacheVersion();
      expect(indopakVersion).toBeGreaterThan(firstVersion);

      setRenderer('dk_v2');
      expect(dk.pageText).toBe('uthmani');
      expect(dk.getLayoutIdentityKey()).toBe(uthmaniKey);
      expect(dk.getCacheVersion()).toBeGreaterThan(indopakVersion);
      expect(changes).toEqual(['indopak', 'uthmani']);

      // The other renderers draw the Uthmani words too.
      for (const renderer of ['dk_v1', 'qcf_v2'] as const) {
        setRenderer(renderer);
        expect(dk.pageText).toBe('uthmani');
        expect(dk.getLayoutIdentityKey()).toBe(uthmaniKey);
      }
      expect(changes).toEqual(['indopak', 'uthmani']);

      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words again');
      expect(dk.getLayoutIdentityKey()).toBe(indopakKey);
      expect(changes).toEqual(['indopak', 'uthmani', 'indopak']);
      unsubscribe();
    });

    it('serves the IndoPak words on pages 1, 2, 3, 50 and 604, and the IndoPak basmala', () => {
      expect(dk.pageText).toBe('indopak');
      let basmalaLines = 0;
      for (const page of PAGES) {
        const lines = linesOf(page);
        expect(lines.length).toBeGreaterThan(0);
        for (const line of lines) {
          const text = dk.getLineText(line);
          if (line.line_type === 'ayah') {
            expect([page, line.line_number, text]).toEqual([
              page,
              line.line_number,
              joined(indopak.texts, line.first_word_id, line.last_word_id),
            ]);
            expect(text).not.toBe(
              joined(uthmani.texts, line.first_word_id, line.last_word_id),
            );
          } else if (line.line_type === 'basmallah') {
            basmalaLines += 1;
            expect(text).toBe(indopakBasmala);
          } else {
            expect(text).toBe('');
          }
        }
      }
      // Page 2 opens al-Baqarah with a basmala line; page 1's is verse 1:1.
      expect(basmalaLines).toBeGreaterThan(0);
      expect(dk.getLineText(linesOf(1)[1])).toBe(indopakBasmala);
      expect(indopakBasmala).toBe('بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِيْمِ ۝');
    });

    it('keeps the 1421H lines, numbered 1-604, before the 610 switch', async () => {
      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words');
      // IndoPak's own pages are not served yet (INDOPAK_OWN_PAGES): its
      // words are set on the Madani pages, and named on their lines.
      expect(dk.servedLineLayout).toBe('1421');
      expect(dk.servedPageEdition).toBe('madani');
      expect(dk.getPageCount()).toBe(604);
      expect(linesOf(605)).toEqual([]);
      expect(getIndoPakTextIdentityKey()).toBe(
        'hafs@d6f5ffbd.b332b2c8.indopak-3f7a2170',
      );
    });

    it("keeps HEAD's look on the 1421H lines while the IndoPak words load", async () => {
      // Madani 1421 closes the IndoPak words: IndoPak opens them again.
      setRenderer('dk_v2');
      expect(dk.pageText).toBe('uthmani');
      const internals = dk as unknown as {
        openIndoPakStore(): Promise<unknown>;
      };
      const open = internals.openIndoPakStore.bind(dk);
      let release: () => void = () => undefined;
      const spy = jest
        .spyOn(internals, 'openIndoPakStore')
        .mockImplementationOnce(
          () =>
            new Promise((resolve, reject) => {
              release = () => {
                open().then(resolve, reject);
              };
            }),
        );
      let notified = 0;
      const unsubscribe = dk.subscribeCacheChanges(() => {
        notified += 1;
      });
      try {
        setRenderer('dk_indopak');
        expect(spy).toHaveBeenCalledTimes(1);
        // The Uthmani words on the 1421H lines, with their tajweed, as
        // before IndoPak's own pages: nothing to announce, no placeholder.
        expect(notified).toBe(0);
        expect(dk.isPageTextPending).toBe(false);
        expect(dk.servedLineLayout).toBe('1421');
        expect(dk.pageText).toBe('uthmani');
        expect(isTajweedEnabled(true, 'hafs')).toBe(true);

        release();
        await until(() => dk.pageText === 'indopak', 'the IndoPak words');
        expect(notified).toBe(1);
        expect(dk.isPageTextPending).toBe(false);
      } finally {
        unsubscribe();
        spy.mockRestore();
      }
    });

    it('serves slot 72:16:1 as the two words the IndoPak text writes there', () => {
      const id = indopak.ids.get('72:16:1') as number;
      const slot = 'وَّاَنْ لَّوِ';
      expect(indopak.texts.get(id)).toBe(slot);
      expect(dk.getWordText(id)).toBe(slot);
      expect(dk.getWordInfo(id)).toEqual({
        text: slot,
        verseKey: '72:16',
        wordPositionInVerse: 1,
      });
      const page = dk.getPageForVerse('72:16') as number;
      const line = linesOf(page).find(
        each => each.first_word_id <= id && each.last_word_id >= id,
      ) as DKLine;
      const span = getLineWordSpans(line, dk).find(each => each.wordId === id);
      // One slot: one word for highlights and taps, both tokens in it.
      expect(span?.text).toBe(slot);
      expect(
        dk.getLineText(line).slice(span?.start, (span?.end ?? 0) + 1),
      ).toBe(slot);
    });

    it('gives every overlay spans of the text it draws', () => {
      for (const page of PAGES) {
        for (const line of linesOf(page)) {
          if (line.line_type !== 'ayah') continue;
          const text = dk.getLineText(line);
          const spans = getLineWordSpans(line, dk);
          expect(spans.map(span => span.text).join(' ')).toBe(text);
          for (const span of spans) {
            expect(text.slice(span.start, span.end + 1)).toBe(span.text);
            expect(span.info).toEqual(dk.getWordInfo(span.wordId));
            expect(span.info.verseKey).toBe(
              dk.getWordInfo(span.wordId)?.verseKey,
            );
          }
        }
      }
      // The verse getters keep the Uthmani words, which every other surface
      // draws.
      expect(dk.getVerseText('1:2')).toBe(joined(uthmani.texts, 6, 10));
    });

    it('paints no tajweed on the IndoPak text, and paints it again on the Uthmani words', () => {
      expect(dk.pageText).toBe('indopak');
      // Tajweed data for each verse of page 2's first line of text, with no
      // word of the line in it: each word takes the rules its letters give.
      const data = Object.fromEntries(
        getLineWordSpans(linesOf(2)[2], dk).map(span => [
          span.info.verseKey,
          [{location: `${span.info.verseKey}:99`, segments: []}],
        ]),
      ) as unknown as IndexedTajweedData;
      expect(Object.keys(data).length).toBeGreaterThan(0);

      expect(isTajweedEnabled(true, 'hafs')).toBe(false);
      expect(getLineTajweedMap(2, 2, data)).toBeNull();

      setRenderer('dk_v2');
      expect(isTajweedEnabled(true, 'hafs')).toBe(true);
      expect(getLineTajweedMap(2, 2, data)?.size).toBeGreaterThan(0);
    });

    it('sets the 1441H lines and the Uthmani words in one update when IndoPak gives way to Madani 1441, and back', async () => {
      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words');
      const indopakKey = getIndoPakTextIdentityKey();
      const madani1421Key = getRewayahDataIdentityKey('hafs', '1421');
      const madani1441Key = getRewayahDataIdentityKey('hafs', '1441');
      expect(dk.servedLineLayout).toBe('1421');
      expect(dk.getLayoutIdentityKey()).toBe(indopakKey);
      const events: string[] = [];
      const offs = [
        dk.onLineLayoutChange(layout => events.push(`lines ${layout}`)),
        dk.onRewayahChange(rewayah => events.push(`text of ${rewayah}`)),
        dk.subscribeCacheChanges(() =>
          events.push(
            `${dk.pageText} on ${dk.servedLineLayout}: ${dk.getLayoutIdentityKey()}`,
          ),
        ),
      ];
      try {
        setRenderer('dk_1441');
        expect(events).toEqual([
          'lines 1441',
          'text of hafs',
          `uthmani on 1441: ${madani1441Key}`,
        ]);

        // Back on the 1421H lines, the Uthmani words wait there for the
        // IndoPak words, which closed.
        events.length = 0;
        setRenderer('dk_indopak');
        expect(events).toEqual([
          'lines 1421',
          `uthmani on 1421: ${madani1421Key}`,
        ]);
        await until(() => dk.pageText === 'indopak', 'the IndoPak words again');
        expect(events).toEqual([
          'lines 1421',
          `uthmani on 1421: ${madani1421Key}`,
          'text of hafs',
          `indopak on 1421: ${indopakKey}`,
        ]);
      } finally {
        for (const off of offs) off();
        setRenderer('dk_v2');
      }
    });

    it('is the words DB that build-indopak-words.mjs builds from the vendored text', () => {
      const check = spawnSync(
        process.execPath,
        [
          '--no-warnings',
          path.join(ROOT, 'scripts/indopak/build-indopak-words.mjs'),
          '--check',
        ],
        {cwd: ROOT, encoding: 'utf8'},
      );
      expect(check.stderr).toBe('');
      expect(check.status).toBe(0);
      expect(check.stdout).toContain('is up to date');
    }, 120_000);
  },
);
