// @ai-generated
jest.mock('../index', () => ({qfAnalytics: {track: jest.fn()}}));

import type {QfEventProps} from '../qfEventCatalog';
import {
  createQfMushafPageChange,
  PAGE_CHANGE_MARK_MS,
} from '../qfMushafPageChange';

function setup() {
  let now = 0;
  const sent: QfEventProps['mushaf_page_changed'][] = [];
  const pages: Record<string, number> = {'2:5': 2, '2:6': 3, '2:7': 3};
  const tracker = createQfMushafPageChange({
    track: props => sent.push(props),
    surahForPage: () => 2,
    pageForVerse: key => pages[key],
    now: () => now,
  });
  tracker.pageChanged(2);
  return {tracker, sent, advance: (ms: number) => (now += ms)};
}

it('counts the turns made by hand during verse-by-verse playback', () => {
  const {tracker, sent, advance} = setup();
  // The audio scrolls to an ayah on the page shown: no page turn is coming.
  tracker.autoScrollToVerse('2:5');
  advance(500);
  tracker.pageChanged(3);
  expect(sent).toEqual([{page_number: 3, surah_number: 2, method: 'next'}]);
});

it('drops the page turn the audio makes, and only that one', () => {
  const {tracker, sent, advance} = setup();
  tracker.autoScrollToVerse('2:6');
  advance(300);
  tracker.pageChanged(3);
  expect(sent).toEqual([]);
  // The next ayah stays on the page; the person then turns back.
  tracker.autoScrollToVerse('2:7:1');
  advance(500);
  tracker.pageChanged(2);
  expect(sent).toEqual([{page_number: 2, surah_number: 2, method: 'previous'}]);
});

it('marks a jump for the change that follows within the window', () => {
  const {tracker, sent, advance} = setup();
  tracker.mark('jump');
  advance(PAGE_CHANGE_MARK_MS - 1);
  tracker.pageChanged(40);
  tracker.mark('jump');
  advance(PAGE_CHANGE_MARK_MS);
  tracker.pageChanged(41);
  expect(sent.map(e => e.method)).toEqual(['jump', 'next']);
});
