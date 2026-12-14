// @ai-generated
import fs from 'fs';
import path from 'path';
import {parseWbwSnapshot} from '../wbwSnapshot';
import type {QfSnapshot} from '@/types/content';

function contractSnapshot(): QfSnapshot {
  const file = path.join(
    __dirname,
    '../../../contracts/content/v1/envelope-wbw-translation.json',
  );
  return JSON.parse(fs.readFileSync(file, 'utf8')).snapshot;
}

function snapshot(records: Array<Record<string, unknown>>): QfSnapshot {
  return {
    resource_group: 'word_by_word_translations',
    resource_id: 104,
    schema_version: 1,
    records,
  };
}

const word = (
  verse_key: string | null,
  position: number | null,
  text: string | null,
  char_type_name: string | null = 'word',
) => ({word_id: 1, verse_key, position, char_type_name, text});

describe('parseWbwSnapshot', () => {
  it('places the backend envelope words by verse key and position', () => {
    const words = parseWbwSnapshot(contractSnapshot());
    expect(words).toHaveLength(8);
    expect(words.slice(0, 4)).toEqual(
      [1, 2, 3, 4].map(position => ({
        verseKey: '1:1',
        position,
        text: `1:1 word ${position}`,
      })),
    );
    expect(words[4]).toEqual({
      verseKey: '103:2',
      position: 1,
      text: '103:2 word 1',
    });
  });

  it('places rows by their keys whatever order and word ids they come in', () => {
    const words = parseWbwSnapshot(
      snapshot([
        {...word('2:255', 3, 'third'), word_id: 900},
        {...word('2:255', 1, 'first'), word_id: 5},
      ]),
    );
    expect(words).toEqual([
      {verseKey: '2:255', position: 3, text: 'third'},
      {verseKey: '2:255', position: 1, text: 'first'},
    ]);
  });

  it('drops rows for no Quran word, ayah-number rows and empty texts', () => {
    const words = parseWbwSnapshot(
      snapshot([
        word(null, null, null, null),
        word(null, null, 'orphan text', null),
        word('1:1', 5, '(1)', 'end'),
        word('1:1', 2, '   '),
        word('1:1', 3, null),
        word('1:1', 1, ' In (the) name '),
      ]),
    );
    expect(words).toEqual([
      {verseKey: '1:1', position: 1, text: 'In (the) name'},
    ]);
  });

  it.each([
    ['a half-null row', word('1:1', null, 'x', null)],
    ['a verse that does not exist', word('1:8', 1, 'x')],
    ['position 0', word('1:1', 0, 'x')],
    ['a fractional position', word('1:1', 1.5, 'x')],
    ['an unknown char type', word('1:1', 1, 'x', 'pause')],
    ['a non-string text', {...word('1:1', 1, 'x'), text: 7}],
    ['missing keys (QF before word keys)', {word_id: 1, text: 'x'}],
  ])('rejects the envelope on %s', (_label, row) => {
    expect(() =>
      parseWbwSnapshot(snapshot([word('1:1', 2, 'ok'), row])),
    ).toThrow();
  });

  it('rejects a repeated slot, also against an ayah-number row', () => {
    expect(() =>
      parseWbwSnapshot(snapshot([word('1:1', 1, 'a'), word('1:1', 1, 'b')])),
    ).toThrow('wbw_duplicate_word');
    expect(() =>
      parseWbwSnapshot(
        snapshot([word('1:1', 5, '(1)', 'end'), word('1:1', 5, 'b')]),
      ),
    ).toThrow('wbw_duplicate_word');
  });

  it('rejects an envelope with no word to show', () => {
    expect(() =>
      parseWbwSnapshot(snapshot([word('1:1', 5, '(1)', 'end')])),
    ).toThrow('wbw_empty');
  });
});
