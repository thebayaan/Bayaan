// @ai-generated
import {
  drillCounts,
  drillHeld,
  drillOrder,
  lookAlikePairs,
  recordDrill,
  type LookAlikePair,
} from '../mutashabihat';
import {DEFAULT_HIFZ_PROFILE} from '../types';

const profile = {...DEFAULT_HIFZ_PROFILE, memorizedSurahs: [2, 7]};

describe('lookAlikePairs', () => {
  it('pairs are kept only when both ayat are memorised', () => {
    const pairs = lookAlikePairs(
      [
        {
          verseKey: '7:10',
          similar: [
            {matchedVerseKey: '2:35', score: 80},
            {matchedVerseKey: '3:5', score: 90},
            {matchedVerseKey: '2:40', score: 30},
          ],
        },
        {verseKey: '2:35', similar: [{matchedVerseKey: '7:10', score: 80}]},
      ],
      profile,
    );
    expect(pairs).toEqual([{id: '2:35|7:10', a: '2:35', b: '7:10', score: 80}]);
  });
});

describe('drillOrder', () => {
  const pair = (id: string, score: number): LookAlikePair => {
    const [a, b] = id.split('|');
    return {id, a, b, score};
  };
  const pairs = [
    pair('2:1|2:9', 0.9),
    pair('2:2|2:8', 0.7),
    pair('2:3|2:7', 0.65),
  ];

  it('missed pairs come back first', () => {
    let results = recordDrill({}, '2:3|2:7', false, 100);
    results = recordDrill(results, '2:1|2:9', true, 200);
    expect(drillOrder(pairs, results).map(p => p.id)).toEqual([
      '2:3|2:7',
      '2:2|2:8',
      '2:1|2:9',
    ]);
  });

  it('keeps counts of held and missed drills', () => {
    let results = recordDrill({}, 'x', false, 1);
    results = recordDrill(results, 'x', true, 2);
    expect(results.x).toEqual({lastAt: 2, lastHeld: true, held: 1, missed: 1});
  });
});

describe('drillHeld', () => {
  const heard = (...keys: string[]) =>
    keys.map(k => {
      const [surah, ayah] = k.split(':').map(Number);
      return {surah, ayah};
    });

  it('reciting the target alone holds', () => {
    expect(
      drillHeld('2:35', '7:19', {
        outcome: 'clean',
        flags: [],
        recited: heard('2:35'),
      }),
    ).toBe(true);
  });

  it('going into the look-alike does not', () => {
    expect(
      drillHeld('2:35', '7:19', {
        outcome: 'other',
        flags: [],
        recited: heard('7:19'),
      }),
    ).toBe(false);
    expect(
      drillHeld('2:35', '7:19', {
        outcome: 'flagged',
        flags: [{kind: 'similarAyah'}],
        recited: heard('2:35'),
      }),
    ).toBe(false);
  });
});

describe('drillCounts', () => {
  it('ignores a take that heard nothing', () => {
    expect(drillCounts({outcome: 'nothing', stopReason: 'completed'})).toBe(
      false,
    );
  });

  it('ignores a take the phone cut short', () => {
    for (const stopReason of [
      'background',
      'interruption',
      'mic_silent',
    ] as const) {
      expect(drillCounts({outcome: 'partial', stopReason})).toBe(false);
    }
  });

  it('counts a take that ran its course', () => {
    expect(drillCounts({outcome: 'other', stopReason: 'completed'})).toBe(true);
    expect(drillCounts({outcome: 'clean', stopReason: 'user'})).toBe(true);
  });
});
