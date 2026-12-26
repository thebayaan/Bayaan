// @ai-generated
import {
  createQfContentTime,
  reflectionsContent,
  type QfContent,
} from '../qfContentTime';
import {createQfSegmentTime} from '../qfSegmentTime';
import {LISTENING_FLUSH_MS} from '../qfListening';

beforeEach(() => jest.useFakeTimers());
afterEach(() => jest.useRealTimers());

const TAFSIR: QfContent = {
  name: 'tafsir_reading_time',
  props: {
    ayah_key: '2:255',
    tafsir_resource_id: 169,
    tafsir_language: 'english',
  },
};
const WBW: QfContent = {
  name: 'wbw_reading_time',
  props: {ayah_key: '2:255'},
};

function content() {
  const sent: {name: string; props: Record<string, unknown>}[] = [];
  const time = createQfContentTime({
    track: (name, props) => sent.push({name, props: props as never}),
  });
  const seconds = (name?: string) =>
    sent
      .filter(e => !name || e.name === name)
      .reduce((sum, e) => sum + (e.props.duration_seconds as number), 0);
  return {time, sent, seconds};
}

describe('study screen reading time', () => {
  it('sends every 5 counted seconds with the content parameters', () => {
    const {time, sent} = content();
    time.show(TAFSIR, () => true);
    jest.advanceTimersByTime(10_000);
    expect(sent).toEqual([
      {
        name: 'tafsir_reading_time',
        props: {...TAFSIR.props, duration_seconds: 5},
      },
      {
        name: 'tafsir_reading_time',
        props: {...TAFSIR.props, duration_seconds: 5},
      },
    ]);
  });

  it('counts nothing while loading and sends what was counted when the screen closes', () => {
    const {time, sent, seconds} = content();
    const handle = time.show(null, () => true);
    jest.advanceTimersByTime(3_000);
    expect(sent).toEqual([]);
    time.update(handle, TAFSIR);
    jest.advanceTimersByTime(3_000);
    time.hide(handle);
    expect(seconds()).toBe(3);
    jest.advanceTimersByTime(10_000);
    expect(seconds()).toBe(3);
  });

  it('stops counting while covered and in the background', () => {
    const {time, seconds} = content();
    let front = true;
    time.show(TAFSIR, () => front);
    jest.advanceTimersByTime(2_000);
    front = false;
    jest.advanceTimersByTime(4_000);
    expect(seconds()).toBe(2);
    front = true;
    time.setAppActive(false);
    jest.advanceTimersByTime(4_000);
    expect(seconds()).toBe(2);
    time.setAppActive(true);
    jest.advanceTimersByTime(1_000);
    time.flush();
    expect(seconds()).toBe(3);
  });

  it('credits each second to one screen: the last shown that is in front', () => {
    const {time, seconds} = content();
    time.show(TAFSIR, () => true);
    const wbw = time.show(WBW, () => true);
    jest.advanceTimersByTime(2_000);
    time.hide(wbw);
    jest.advanceTimersByTime(1_000);
    time.flush();
    expect(seconds('wbw_reading_time')).toBe(2);
    expect(seconds('tafsir_reading_time')).toBe(1);
  });

  it('sends the old verse when the content changes', () => {
    const {time, sent} = content();
    const handle = time.show(TAFSIR, () => true);
    jest.advanceTimersByTime(2_000);
    time.update(handle, {
      ...TAFSIR,
      props: {...TAFSIR.props, ayah_key: '2:256'},
    } as QfContent);
    jest.advanceTimersByTime(1_000);
    time.flush();
    expect(sent.map(e => [e.props.ayah_key, e.props.duration_seconds])).toEqual(
      [
        ['2:255', 2],
        ['2:256', 1],
      ],
    );
  });

  it('forgets the seconds counted before a reset', () => {
    const {time, seconds} = content();
    time.show(TAFSIR, () => true);
    jest.advanceTimersByTime(3_000);
    time.reset();
    jest.advanceTimersByTime(1_000);
    time.flush();
    expect(seconds()).toBe(1);
  });
});

describe('segment time (adhkar audio, recitation practice)', () => {
  function segment() {
    let now = 0;
    const sent: Record<string, unknown>[] = [];
    const flush = jest.fn();
    const time = createQfSegmentTime('adhkar_listening_time', {
      track: (_name, props) => sent.push(props as never),
      now: () => now,
      flush,
    });
    const advance = (ms: number) => {
      now += ms;
      jest.advanceTimersByTime(ms);
    };
    return {time, sent, flush, advance};
  }
  const PROPS = () => ({
    dhikr_id: 'morning-1',
    category: 'morning',
    playback_speed: '1x',
  });

  it('sends at stop, rounded to whole seconds', () => {
    const {time, sent, flush, advance} = segment();
    time.start(PROPS, 'a');
    advance(12_600);
    time.stop();
    expect(sent).toEqual([{...PROPS(), duration_seconds: 13}]);
    expect(flush).toHaveBeenCalled();
    advance(60_000);
    expect(sent.length).toBe(1);
  });

  it('sends every 60 seconds while it runs, from progress or its timer', () => {
    const {time, sent, advance} = segment();
    time.start(PROPS, 'a');
    advance(LISTENING_FLUSH_MS + 5_000);
    expect(sent).toEqual([{...PROPS(), duration_seconds: expect.any(Number)}]);
    time.stop();
    const total = sent.reduce((s, e) => s + (e.duration_seconds as number), 0);
    expect(total).toBe((LISTENING_FLUSH_MS + 5_000) / 1000);
  });

  it('keeps one record for the same key and starts a new one for another', () => {
    const {time, sent, advance} = segment();
    time.start(PROPS, 'a');
    advance(2_000);
    time.start(PROPS, 'a');
    advance(2_000);
    time.start(() => ({...PROPS(), dhikr_id: 'morning-2'}), 'b');
    advance(1_000);
    time.stop();
    expect(sent.map(e => [e.dhikr_id, e.duration_seconds])).toEqual([
      ['morning-1', 4],
      ['morning-2', 1],
    ]);
  });

  it('forgets what was counted before a reset', () => {
    const {time, sent, advance} = segment();
    time.start(PROPS, 'a');
    advance(5_000);
    time.reset();
    advance(2_000);
    time.stop();
    expect(sent).toEqual([{...PROPS(), duration_seconds: 2}]);
  });
});

// @ai-start
describe('reflections reading time', () => {
  it('names only the language codes the relay takes', () => {
    expect(
      reflectionsContent('2:255', [
        {type: 'reflection', language: 'en'},
        {type: 'reflection', language: ''},
        {type: 'lesson', language: 'pt-BR'},
        {type: 'reflection', language: 'en'},
      ]),
    ).toEqual({
      name: 'reflections_reading_time',
      props: {ayah_key: '2:255', languages: ['en', 'pt-br']},
    });
  });

  it('counts lesson time when every post is a lesson', () => {
    expect(
      reflectionsContent('1:1', [{type: 'lesson', language: 'ar'}]),
    ).toEqual({
      name: 'lessons_reading_time',
      props: {ayah_key: '1:1', languages: ['ar']},
    });
  });

  it('counts nothing without a valid language or without posts', () => {
    expect(
      reflectionsContent('2:255', [{type: 'reflection', language: ''}]),
    ).toBeNull();
    expect(reflectionsContent('2:255', [])).toBeNull();
  });
});
// @ai-end
