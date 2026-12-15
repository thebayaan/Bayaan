// @ai-generated
/**
 * Renderer dk_indopak on the real DigitalKhattDataService, over the bundled
 * DBs (bundledDkSqlite: node:sqlite, Node >= 22.13; skipped without it). The
 * page lines draw DigitalKhatt's IndoPak text (dk_words_indopak.db) while the
 * reader shows Hafs under that renderer, and the Uthmani words otherwise:
 *  - the lines of pages 1, 2, 3, 50, 604, 605, 609 and 610 of IndoPak's own
 *    pages are the IndoPak words of their slots, a basmala line the IndoPak
 *    basmala, and slot 72:16:1 holds the two words the IndoPak text writes
 *    there;
 *  - every overlay's spans (getLineWordSpans) index that same text;
 *  - the layout identity key and the cache version change with the
 *    renderer, and change back;
 *  - a switch to IndoPak serves its own 610 pages at once, and every other
 *    font the 604 Madani pages; the 9,131 lines of IndoPak's pages are
 *    pinned;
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
import {createHash} from 'crypto';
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
const PAGES = [1, 2, 3, 50, 604, 605, 609, 610];

// Every line text of IndoPak's 610 pages under dk_indopak, once the IndoPak
// words have loaded: how many, and the SHA-256 of their JSON (printed with
// BASELINE_PRINT=1 once IndoPak's own pages were served, with INDOPAK_OWN_PAGES
// true; printed again when the basmala lines lost verse 1:1's end mark, the
// one change: 0a394ad3 before).
const PINNED_LINES = {
  lineCount: 9131,
  lines: '23ccaae2d5e702c7c9ccd6de628880caafb47a81769c9ebe9384b1d88f8644cc',
};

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
    const verse11 = joined(indopak.texts, 1, 5);
    // A basmala line draws verse 1:1 without its end mark.
    const indopakBasmala = joined(indopak.texts, 1, 4);
    let spies: jest.SpyInstance[] = [];

    beforeAll(async () => {
      spies = [
        jest.spyOn(console, 'log').mockImplementation(() => undefined),
        jest.spyOn(console, 'warn').mockImplementation(() => undefined),
      ];
      useMushafSettingsStore.setState({
        rewayah: 'hafs',
        mushafRenderer: 'dk_v1',
      });
      await dk.initialize();
    });
    afterAll(() => {
      for (const spy of spies) spy.mockRestore();
    });

    it('draws the Uthmani words under dk_v1, then the IndoPak words under dk_indopak, and back', async () => {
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
      expect(indopakKey).toBe(
        `${getRewayahDataIdentityKey('hafs', 'indopak')}.${indopakKey
          ?.split('.')
          .pop()}`,
      );
      expect(indopakKey).toMatch(/\.indopak-[0-9a-f]{8}$/);
      const indopakVersion = dk.getCacheVersion();
      expect(indopakVersion).toBeGreaterThan(firstVersion);

      setRenderer('dk_v1');
      expect(dk.pageText).toBe('uthmani');
      expect(dk.getLayoutIdentityKey()).toBe(uthmaniKey);
      expect(dk.getCacheVersion()).toBeGreaterThan(indopakVersion);
      expect(changes).toEqual(['uthmani', 'indopak', 'uthmani']);

      // The other renderer on the 1421H lines draws the Uthmani words too.
      for (const renderer of ['qcf_v2'] as const) {
        setRenderer(renderer);
        expect(dk.pageText).toBe('uthmani');
        expect(dk.getLayoutIdentityKey()).toBe(uthmaniKey);
      }
      expect(changes).toEqual(['uthmani', 'indopak', 'uthmani']);

      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words again');
      expect(dk.getLayoutIdentityKey()).toBe(indopakKey);
      expect(changes).toEqual([
        'uthmani',
        'indopak',
        'uthmani',
        'uthmani',
        'indopak',
      ]);
      unsubscribe();
    });

    it('serves the IndoPak words on pages 1, 2, 3, 50, 604, 605, 609 and 610, and the IndoPak basmala', () => {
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
      // Page 2 opens al-Baqarah with a basmala line, drawn without the end
      // mark; page 1's is verse 1:1, which keeps it.
      expect(basmalaLines).toBeGreaterThan(0);
      expect(dk.getLineText(linesOf(1)[1])).toBe(verse11);
      expect(verse11).toBe('بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِيْمِ ۝');
      expect(indopakBasmala).toBe('بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِيْمِ');
    });

    it("serves IndoPak's own 610 pages, and the 604 Madani pages under every other font", async () => {
      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words');
      expect(dk.servedLineLayout).toBe('indopak');
      expect(dk.servedPageEdition).toBe('indopak');
      expect(dk.getPageCount()).toBe(610);
      expect(linesOf(611)).toEqual([]);
      const last = linesOf(610);
      expect(last).toHaveLength(10);
      const ayah = last.filter(line => line.line_type === 'ayah');
      expect(dk.getWordInfo(ayah[0].first_word_id)?.verseKey).toBe('113:1');
      expect(dk.getWordInfo(ayah[ayah.length - 1].last_word_id)?.verseKey).toBe(
        '114:6',
      );
      for (const renderer of ['dk_v1', 'dk_v2', 'dk_1441', 'qcf_v2'] as const) {
        setRenderer(renderer);
        expect([
          renderer,
          dk.servedPageEdition,
          dk.getPageCount(),
          linesOf(605),
        ]).toEqual([renderer, 'madani', 604, []]);
      }
      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words again');
    });

    it("serves the 9,131 lines of IndoPak's own pages, as pinned", () => {
      expect(dk.pageText).toBe('indopak');
      expect(dk.getPageCount()).toBe(610);
      const lines: string[] = [];
      for (let page = 1; page <= dk.getPageCount(); page++) {
        for (const line of linesOf(page)) lines.push(dk.getLineText(line));
      }
      const found = {
        lineCount: lines.length,
        lines: createHash('sha256').update(JSON.stringify(lines)).digest('hex'),
      };
      // Run with BASELINE_PRINT=1 to print what is served now.
      if (process.env.BASELINE_PRINT) {
        process.stdout.write(`${JSON.stringify(found, null, 2)}\n`);
        return;
      }
      expect(found).toEqual(PINNED_LINES);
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

    it('sets Madani 1421 lines and the Uthmani words in one update when IndoPak gives way to Madani 1421, and back', async () => {
      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words');
      const indopakKey = getIndoPakTextIdentityKey();
      const linesKey = getRewayahDataIdentityKey('hafs', 'indopak');
      const madani1421Key = getRewayahDataIdentityKey('hafs', '1421r');
      expect(dk.servedLineLayout).toBe('indopak');
      expect(dk.getLayoutIdentityKey()).toBe(indopakKey);
      const events: string[] = [];
      const offs = [
        dk.onLineLayoutChange(layout => events.push(`lines ${layout}`)),
        dk.onRewayahChange(rewayah => events.push(`text of ${rewayah}`)),
        dk.subscribeCacheChanges(() =>
          events.push(
            `${dk.pageText} on ${
              dk.servedLineLayout
            }: ${dk.getLayoutIdentityKey()}`,
          ),
        ),
      ];
      try {
        // IndoPak's fallback font: its own lines, set with the Uthmani words.
        setRenderer('dk_v2');
        expect(events).toEqual([
          'lines 1421r',
          'text of hafs',
          `uthmani on 1421r: ${madani1421Key}`,
        ]);

        events.length = 0;
        setRenderer('dk_indopak');
        await until(() => dk.pageText === 'indopak', 'the IndoPak words again');
        expect(events).toEqual([
          'lines indopak',
          `uthmani on indopak: ${linesKey}`,
          'text of hafs',
          `indopak on indopak: ${indopakKey}`,
        ]);
      } finally {
        for (const off of offs) off();
        setRenderer('dk_v1');
      }
    });

    it('sets the 1441H lines and the Uthmani words in one update when IndoPak gives way to Madani 1441, and back', async () => {
      setRenderer('dk_indopak');
      await until(() => dk.pageText === 'indopak', 'the IndoPak words');
      const indopakKey = getIndoPakTextIdentityKey();
      const indopakLinesKey = getRewayahDataIdentityKey('hafs', 'indopak');
      const madani1441Key = getRewayahDataIdentityKey('hafs', '1441');
      expect(dk.servedLineLayout).toBe('indopak');
      expect(dk.getLayoutIdentityKey()).toBe(indopakKey);
      const events: string[] = [];
      const offs = [
        dk.onLineLayoutChange(layout => events.push(`lines ${layout}`)),
        dk.onRewayahChange(rewayah => events.push(`text of ${rewayah}`)),
        dk.subscribeCacheChanges(() =>
          events.push(
            `${dk.pageText} on ${
              dk.servedLineLayout
            }: ${dk.getLayoutIdentityKey()}`,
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

        // Back on IndoPak's own lines, the pages wait for the IndoPak words
        // (pending), which closed.
        events.length = 0;
        setRenderer('dk_indopak');
        expect(events).toEqual([
          'lines indopak',
          `uthmani on indopak: ${indopakLinesKey}`,
        ]);
        await until(() => dk.pageText === 'indopak', 'the IndoPak words again');
        expect(events).toEqual([
          'lines indopak',
          `uthmani on indopak: ${indopakLinesKey}`,
          'text of hafs',
          `indopak on indopak: ${indopakKey}`,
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
