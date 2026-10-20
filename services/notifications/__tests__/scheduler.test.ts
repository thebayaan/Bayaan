// @ai-generated
// Qariah (Sprint 48, S48.6): the candidates and the daily pick of the
// notification engine.
import type {Reciter, Rewayat, SurahMetadata} from '@/data/reciterData';
import {whatsNewCandidate} from '../announcement';
import {recitationKeysOf} from '../catalogDiff';
import {DEFAULT_NOTIFICATION_TYPE_PREFS} from '../prefsStore';
import {
  KAHF_FRIDAY_TRIGGER,
  NOTIFICATION_PRIORITY,
  RECITATION_SUMMARY_THRESHOLD,
  buildRecitationCandidates,
  continueListeningCandidate,
  continueListeningTrigger,
  kahfFridayCandidate,
  localDay,
  pickNotification,
  type PickNotificationInput,
} from '../scheduler';
import {
  NOTIFICATION_TEXT_KEYS,
  NOTIFICATION_TYPES,
  type NotificationCandidate,
  type NotificationText,
  type NotificationType,
} from '../types';

// The prefs store reaches AsyncStorage and Sentry; neither matters here.
jest.mock('@sentry/react-native', () => ({
  captureMessage: jest.fn(),
  addBreadcrumb: jest.fn(),
}));

function rewayah(
  id: string,
  surahs: {surah: number; addedAt?: string; range?: [number, number]}[],
): Rewayat {
  const metadata: SurahMetadata[] = surahs.map(s => ({
    surah: s.surah,
    is_full: !s.range,
    ...(s.range ? {range: {from: s.range[0], to: s.range[1]}} : {}),
    ...(s.addedAt ? {added_at: s.addedAt} : {}),
  }));
  return {
    id,
    reciter_id: 'unused',
    name: "Hafs A'n Assem",
    style: 'murattal',
    server: 'https://example.invalid/audio',
    surah_total: surahs.length,
    surah_list: surahs.map(s => s.surah),
    source_type: 'qariah',
    created_at: '2026-01-01T00:00:00Z',
    surah_metadata: metadata,
  };
}

function reciter(
  id: string,
  name: string,
  rewayat: Rewayat[],
  slug: string | null = `${id}-slug`,
): Reciter {
  return {id, name, slug, date: null, image_url: null, rewayat};
}

/** Every key of a catalog: "everything is new". */
function allKeys(reciters: Reciter[]): string[] {
  return [...recitationKeysOf(reciters)];
}

function textKey(text: NotificationText | undefined): string | undefined {
  return text && 'key' in text ? text.key : undefined;
}

function textParams(text: NotificationText | undefined) {
  return text && 'key' in text ? text.params : undefined;
}

describe('buildRecitationCandidates', () => {
  const zaynab = reciter('r-zaynab', 'Zaynab Talha', [
    rewayah('w-z', [{surah: 18, addedAt: '2026-10-19'}]),
  ]);
  const amina = reciter('r-amina', 'Amina Ali', [
    rewayah('w-a', [{surah: 36, addedAt: '2026-10-18', range: [1, 40]}]),
  ]);

  it('gives nothing for no new keys', () => {
    expect(
      buildRecitationCandidates({
        newKeys: [],
        reciters: [zaynab],
        favoriteReciterIds: [],
      }),
    ).toEqual([]);
  });

  it('a favorite reciter gives followed_recitation only; another gives new_recitation', () => {
    const candidates = buildRecitationCandidates({
      newKeys: allKeys([zaynab, amina]),
      reciters: [zaynab, amina],
      favoriteReciterIds: ['r-zaynab'],
    });
    expect(candidates.map(c => [c.type, c.dedupeKey])).toEqual([
      ['followed_recitation', 'followed_recitation:r-zaynab|w-z|18||'],
      ['new_recitation', 'new_recitation:r-amina|w-a|36|1|40'],
    ]);
  });

  it('builds the text keys, the params and the tap target of one recitation', () => {
    const [followed, other] = buildRecitationCandidates({
      newKeys: allKeys([zaynab, amina]),
      reciters: [zaynab, amina],
      favoriteReciterIds: ['r-zaynab'],
      formatReciterName: r => `name:${r.id}`,
      formatSurahName: surah => `surah:${surah}`,
    });
    expect(followed.title).toEqual({
      key: 'qariah:notifications.followedRecitation.title',
      params: {reciterName: 'name:r-zaynab'},
    });
    expect(followed.body).toEqual({
      key: 'qariah:notifications.followedRecitation.body',
      params: {surahName: 'surah:18'},
    });
    expect(followed.target).toEqual({
      kind: 'recitation',
      reciterId: 'r-zaynab',
      reciterSlug: 'r-zaynab-slug',
      rewayahId: 'w-z',
      surah: 18,
    });
    // A partial recording names its range.
    expect(other.title).toEqual({
      key: 'qariah:notifications.newRecitation.title',
      params: {reciterName: 'name:r-amina'},
    });
    expect(other.body).toEqual({
      key: 'qariah:notifications.newRecitation.bodyRange',
      params: {surahName: 'surah:36', from: 1, to: 40},
    });
  });

  it('defaults to the catalog name and the surah number; a missing slug is null', () => {
    const noSlug = reciter(
      'r-x',
      'Reciter X',
      [rewayah('w-x', [{surah: 1}])],
      null,
    );
    const [candidate] = buildRecitationCandidates({
      newKeys: allKeys([noSlug]),
      reciters: [noSlug],
      favoriteReciterIds: [],
    });
    expect(textParams(candidate.title)).toEqual({reciterName: 'Reciter X'});
    expect(textParams(candidate.body)).toEqual({surahName: '1'});
    expect(candidate.target).toMatchObject({reciterSlug: null});
  });

  it('only builds the new keys, newest first', () => {
    const many = reciter('r-m', 'Maryam', [
      rewayah('w-m', [
        {surah: 1, addedAt: '2026-10-01'},
        {surah: 2, addedAt: '2026-10-03'},
        {surah: 3},
        {surah: 4, addedAt: '2026-10-02'},
      ]),
    ]);
    const candidates = buildRecitationCandidates({
      newKeys: ['r-m|w-m|1||', 'r-m|w-m|2||', 'r-m|w-m|3||'],
      reciters: [many],
      favoriteReciterIds: [],
    });
    // 4 is not new; 3 has no date, so it comes last.
    expect(candidates.map(c => c.dedupeKey)).toEqual([
      'new_recitation:r-m|w-m|2||',
      'new_recitation:r-m|w-m|1||',
      'new_recitation:r-m|w-m|3||',
    ]);
  });

  it('skips a key that is not in the catalog', () => {
    expect(
      buildRecitationCandidates({
        newKeys: ['gone|w|1||'],
        reciters: [zaynab],
        favoriteReciterIds: [],
      }),
    ).toEqual([]);
  });

  it(`keeps ${RECITATION_SUMMARY_THRESHOLD} recitations of one type as single candidates`, () => {
    const three = reciter('r-3', 'Three', [
      rewayah('w-3', [{surah: 1}, {surah: 2}, {surah: 3}]),
    ]);
    const candidates = buildRecitationCandidates({
      newKeys: allKeys([three]),
      reciters: [three],
      favoriteReciterIds: [],
    });
    expect(candidates).toHaveLength(3);
    expect(candidates.every(c => c.target.kind === 'recitation')).toBe(true);
  });

  it('more than 3 new recitations of one type give ONE summary (count + the newest reciter)', () => {
    const older = reciter('r-old', 'Older Reciter', [
      rewayah('w-o', [
        {surah: 1, addedAt: '2026-10-01'},
        {surah: 2, addedAt: '2026-10-02'},
        {surah: 3, addedAt: '2026-10-03'},
      ]),
    ]);
    const newest = reciter('r-new', 'Newest Reciter', [
      rewayah('w-n', [{surah: 67, addedAt: '2026-10-19'}]),
    ]);
    const candidates = buildRecitationCandidates({
      newKeys: allKeys([older, newest]),
      reciters: [older, newest],
      favoriteReciterIds: [],
    });
    expect(candidates).toHaveLength(1);
    const [summary] = candidates;
    expect(summary.type).toBe('new_recitation');
    expect(summary.title).toEqual({
      key: 'qariah:notifications.newRecitationSummary.title',
      params: {count: 4},
    });
    expect(summary.body).toEqual({
      key: 'qariah:notifications.newRecitationSummary.body',
      params: {reciterName: 'Newest Reciter'},
    });
    expect(summary.target).toEqual({kind: 'listen'});
    expect(summary.dedupeKey).toBe('new_recitation:summary:4:r-new|w-n|67||');
  });

  it('summarises each type on its own', () => {
    const fav = reciter('r-fav', 'Favorite', [
      rewayah('w-f', [
        {surah: 1, addedAt: '2026-10-10'},
        {surah: 2, addedAt: '2026-10-11'},
        {surah: 3, addedAt: '2026-10-12'},
        {surah: 4, addedAt: '2026-10-13'},
        {surah: 5, addedAt: '2026-10-09'},
      ]),
    ]);
    const candidates = buildRecitationCandidates({
      newKeys: allKeys([fav, zaynab]),
      reciters: [fav, zaynab],
      favoriteReciterIds: ['r-fav'],
    });
    expect(candidates.map(c => c.type)).toEqual([
      'followed_recitation',
      'new_recitation',
    ]);
    const [followedSummary, single] = candidates;
    expect(followedSummary.title).toEqual({
      key: 'qariah:notifications.followedRecitationSummary.title',
    });
    expect(followedSummary.body).toEqual({
      key: 'qariah:notifications.followedRecitationSummary.body',
      params: {count: 5, reciterName: 'Favorite'},
    });
    expect(single.target.kind).toBe('recitation');
  });
});

describe('pickNotification', () => {
  const followed: NotificationCandidate = {
    type: 'followed_recitation',
    title: {text: 'followed'},
    target: {kind: 'listen'},
    dedupeKey: 'followed',
  };
  const recitation: NotificationCandidate = {
    type: 'new_recitation',
    title: {text: 'new'},
    target: {kind: 'listen'},
    dedupeKey: 'new',
  };
  const all: NotificationCandidate[] = [
    continueListeningCandidate(),
    kahfFridayCandidate(),
    recitation,
    whatsNewCandidate('2026-10-sprint48'),
    followed,
  ];

  function input(
    overrides: Partial<PickNotificationInput> = {},
  ): PickNotificationInput {
    return {
      candidates: all,
      prefs: {...DEFAULT_NOTIFICATION_TYPE_PREFS},
      permissionGranted: true,
      holdout: false,
      todayLocal: '2026-10-23',
      lastNotifiedDay: '2026-10-22',
      ...overrides,
    };
  }

  it('the priority is type 1, 5, 2, 3, 4', () => {
    expect(NOTIFICATION_PRIORITY).toEqual([
      'followed_recitation',
      'whats_new',
      'new_recitation',
      'kahf_friday',
      'continue_listening',
    ]);
    expect([...NOTIFICATION_PRIORITY].sort()).toEqual(
      [...NOTIFICATION_TYPES].sort(),
    );
  });

  it('picks by the priority, whatever the order of the candidates', () => {
    const order: NotificationType[] = [];
    let candidates = [...all];
    for (let i = 0; i < all.length; i++) {
      const picked = pickNotification(input({candidates}));
      if (!picked) throw new Error(`nothing picked after ${order.join(', ')}`);
      order.push(picked.type);
      candidates = candidates.filter(c => c !== picked);
    }
    expect(order).toEqual([...NOTIFICATION_PRIORITY]);
  });

  it('within one type, the first candidate wins', () => {
    const second = {...recitation, dedupeKey: 'new-2'};
    expect(
      pickNotification(input({candidates: [recitation, second]}))?.dedupeKey,
    ).toBe('new');
  });

  it('daily limit: nothing when a notice already went out today', () => {
    expect(pickNotification(input({lastNotifiedDay: '2026-10-23'}))).toBeNull();
    expect(pickNotification(input({lastNotifiedDay: null}))?.type).toBe(
      'followed_recitation',
    );
  });

  it.each(NOTIFICATION_TYPES.map(type => [type]))(
    'a toggle that is off stops %s',
    type => {
      const only = all.filter(c => c.type === type);
      expect(only).toHaveLength(1);
      expect(
        pickNotification(
          input({
            candidates: only,
            prefs: {...DEFAULT_NOTIFICATION_TYPE_PREFS, [type]: false},
          }),
        ),
      ).toBeNull();
      // The next type in the priority takes its place.
      const next = NOTIFICATION_PRIORITY.find(
        t => t !== type && all.some(c => c.type === t),
      );
      expect(
        pickNotification(
          input({prefs: {...DEFAULT_NOTIFICATION_TYPE_PREFS, [type]: false}}),
        )?.type,
      ).toBe(next);
    },
  );

  it('a missing toggle value is off', () => {
    const prefs = {...DEFAULT_NOTIFICATION_TYPE_PREFS} as Record<
      string,
      boolean
    >;
    delete prefs.followed_recitation;
    expect(
      pickNotification(
        input({
          candidates: [followed],
          prefs: prefs as typeof DEFAULT_NOTIFICATION_TYPE_PREFS,
        }),
      ),
    ).toBeNull();
  });

  it('a holdout user gets nothing', () => {
    expect(pickNotification(input({holdout: true}))).toBeNull();
  });

  it('nothing without the permission', () => {
    expect(pickNotification(input({permissionGranted: false}))).toBeNull();
  });

  it('nothing when there is no candidate', () => {
    expect(pickNotification(input({candidates: []}))).toBeNull();
  });
});

describe('the scheduled types', () => {
  it('the Al-Kahf reminder opens surah 18, each Friday at 09:00', () => {
    expect(kahfFridayCandidate()).toMatchObject({
      type: 'kahf_friday',
      target: {kind: 'surah', surah: 18},
    });
    expect(KAHF_FRIDAY_TRIGGER).toEqual({
      kind: 'weekly',
      weekday: 6,
      hour: 9,
      minute: 0,
    });
  });

  it('"continue listening" restores the session, 3 calendar days after the last play', () => {
    expect(continueListeningCandidate().target).toEqual({
      kind: 'continue_listening',
    });
    const lastPlay = new Date(2026, 9, 20, 21, 15);
    const trigger = continueListeningTrigger(lastPlay);
    expect(trigger.kind).toBe('date');
    const at = new Date((trigger as {at: number}).at);
    expect([at.getFullYear(), at.getMonth(), at.getDate()]).toEqual([
      2026, 9, 23,
    ]);
    expect([at.getHours(), at.getMinutes()]).toEqual([21, 15]);
  });
});

describe('localDay', () => {
  it('formats the local calendar day', () => {
    expect(localDay(new Date(2026, 0, 5, 23, 59))).toBe('2026-01-05');
    expect(localDay(new Date(2026, 11, 31, 0, 0))).toBe('2026-12-31');
  });
});

describe('the text keys', () => {
  it('are unique and in the qariah:notifications namespace', () => {
    expect(new Set(NOTIFICATION_TEXT_KEYS).size).toBe(
      NOTIFICATION_TEXT_KEYS.length,
    );
    for (const key of NOTIFICATION_TEXT_KEYS) {
      expect(key.startsWith('qariah:notifications.')).toBe(true);
    }
  });

  it('every key that a builder uses is in the list', () => {
    const singles = reciter('r-s', 'S', [
      rewayah('w-s', [{surah: 1}, {surah: 2, range: [1, 5]}]),
    ]);
    const many = reciter('r-many', 'Many', [
      rewayah('w-many', [{surah: 1}, {surah: 2}, {surah: 3}, {surah: 4}]),
    ]);
    const candidates = [
      ...buildRecitationCandidates({
        newKeys: allKeys([singles]),
        reciters: [singles],
        favoriteReciterIds: ['r-s'],
      }),
      ...buildRecitationCandidates({
        newKeys: allKeys([singles]),
        reciters: [singles],
        favoriteReciterIds: [],
      }),
      ...buildRecitationCandidates({
        newKeys: allKeys([many]),
        reciters: [many],
        favoriteReciterIds: ['r-many'],
      }),
      ...buildRecitationCandidates({
        newKeys: allKeys([many]),
        reciters: [many],
        favoriteReciterIds: [],
      }),
      kahfFridayCandidate(),
      continueListeningCandidate(),
    ];
    const used = new Set(
      candidates.flatMap(c => [textKey(c.title), textKey(c.body)]),
    );
    used.delete(undefined);
    expect([...used].sort()).toEqual([...NOTIFICATION_TEXT_KEYS].sort());
  });
});
