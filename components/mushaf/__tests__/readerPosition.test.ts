// @ai-generated
/**
 * The reader's position across page editions, on the real page editions (the
 * generated tables; no DB): the switch rule of page-edition decision 2
 * (stock-layout.md) without rendering a reader. A converted position keeps its
 * anchor, so switching back lands on the page the reader left where the page
 * that holds most of the words would not; a live verse (selected, or playing on
 * the page) wins over both.
 */
import {
  convertPosition,
  liveAnchorOn,
  openPosition,
  type LiveVerses,
  type ReaderPosition,
} from '../readerPosition';

const NOTHING_LIVE: LiveVerses = {
  selectedPage: null,
  selectedHafsKey: null,
  playingKey: null,
};

describe('openPosition', () => {
  it('opens a Madani page on the IndoPak page that holds most of it', () => {
    expect(openPosition(604, 'madani', null, 'indopak')).toEqual({
      page: 610,
      edition: 'indopak',
      anchor: '113:1',
    });
  });

  it('opens on the page of the anchor when there is one', () => {
    expect(openPosition(23, 'madani', '2:146', 'indopak')).toEqual({
      page: 22,
      edition: 'indopak',
      anchor: '2:146',
    });
  });

  it('keeps page, edition and anchor in the same edition', () => {
    expect(openPosition(23, 'madani', '2:146', 'madani')).toEqual({
      page: 23,
      edition: 'madani',
      anchor: '2:146',
    });
    expect(openPosition(609, 'indopak', null, 'indopak')).toEqual({
      page: 609,
      edition: 'indopak',
      anchor: null,
    });
  });
});

describe('convertPosition', () => {
  // [Madani page, IndoPak page, anchor kept, Madani page back without it]
  it.each<[number, number, string, number]>([
    [28, 27, '2:182', 27],
    [290, 290, '17:81', 291],
    [500, 500, '45:18', 501],
  ])(
    'Madani %i -> IndoPak %i (anchor %s) -> Madani back exactly (without the anchor: %i)',
    (madani, indopak, anchor, withoutAnchor) => {
      const start: ReaderPosition = {
        page: madani,
        edition: 'madani',
        anchor: null,
      };
      const there = convertPosition(start, 'indopak', null);
      expect(there).toEqual({page: indopak, edition: 'indopak', anchor});
      expect(convertPosition(there, 'madani', null)).toEqual({
        page: madani,
        edition: 'madani',
        anchor,
      });
      expect(
        convertPosition({...there, anchor: null}, 'madani', null).page,
      ).toBe(withoutAnchor);
    },
  );

  it('converts by the verse playing on the page', () => {
    const pos: ReaderPosition = {page: 293, edition: 'madani', anchor: null};
    expect(convertPosition(pos, 'indopak', null).page).toBe(292);
    const live = liveAnchorOn(pos, {...NOTHING_LIVE, playingKey: '18:1'});
    expect(live).toBe('18:1');
    expect(convertPosition(pos, 'indopak', live)).toEqual({
      page: 293,
      edition: 'indopak',
      anchor: '18:1',
    });
  });

  it('converts by the selected verse on the page', () => {
    const pos: ReaderPosition = {page: 23, edition: 'madani', anchor: null};
    const live = liveAnchorOn(pos, {
      ...NOTHING_LIVE,
      selectedPage: 23,
      selectedHafsKey: '2:146',
    });
    expect(live).toBe('2:146');
    expect(convertPosition(pos, 'indopak', live)).toEqual({
      page: 22,
      edition: 'indopak',
      anchor: '2:146',
    });
  });

  it('prefers the live verse to the kept anchor', () => {
    const pos: ReaderPosition = {page: 27, edition: 'indopak', anchor: '2:182'};
    expect(convertPosition(pos, 'madani', '2:178').page).toBe(27);
    expect(convertPosition(pos, 'madani', null).page).toBe(28);
  });
});

describe('liveAnchorOn', () => {
  const pos: ReaderPosition = {page: 23, edition: 'madani', anchor: null};

  it('prefers the selection to the verse playing', () => {
    expect(
      liveAnchorOn(pos, {
        selectedPage: 23,
        selectedHafsKey: '2:146',
        playingKey: '2:150',
      }),
    ).toBe('2:146');
  });

  it('ignores a selection on another page', () => {
    expect(
      liveAnchorOn(pos, {
        ...NOTHING_LIVE,
        selectedPage: 22,
        selectedHafsKey: '2:142',
      }),
    ).toBeNull();
  });

  it('ignores a verse playing on another page', () => {
    expect(
      liveAnchorOn(pos, {...NOTHING_LIVE, playingKey: '2:182'}),
    ).toBeNull();
  });

  it('takes a verse playing on the page when nothing on it is selected', () => {
    expect(
      liveAnchorOn(pos, {
        selectedPage: 22,
        selectedHafsKey: '2:142',
        playingKey: '2:150',
      }),
    ).toBe('2:150');
  });

  it('is null with neither', () => {
    expect(liveAnchorOn(pos, NOTHING_LIVE)).toBeNull();
  });

  it('with spreads, takes the selection or the verse playing on the facing page (23 faces 24)', () => {
    const facing: LiveVerses = {
      ...NOTHING_LIVE,
      selectedPage: 24,
      selectedHafsKey: '2:154',
    };
    expect(liveAnchorOn(pos, facing, true)).toBe('2:154');
    expect(liveAnchorOn(pos, facing)).toBeNull();
    const playing: LiveVerses = {...NOTHING_LIVE, playingKey: '2:154'};
    expect(liveAnchorOn(pos, playing, true)).toBe('2:154');
    expect(liveAnchorOn(pos, playing)).toBeNull();
  });

  it('with spreads, ignores the pages of another spread (22 faces 21)', () => {
    expect(
      liveAnchorOn(
        pos,
        {...NOTHING_LIVE, selectedPage: 22, selectedHafsKey: '2:142'},
        true,
      ),
    ).toBeNull();
    expect(
      liveAnchorOn(pos, {...NOTHING_LIVE, playingKey: '2:142'}, true),
    ).toBeNull();
  });
});
