// @ai-generated
import {createFinishedSearch} from '../finishedSearch';

function setup() {
  const send = jest.fn();
  return {send, search: createFinishedSearch(send)};
}

it('sends nothing while the person types', () => {
  const {send, search} = setup();
  search.update('a', 9);
  search.update('ay', 4);
  search.update('ayat', 2);
  expect(send).not.toHaveBeenCalled();
});

it('sends the final search, trimmed, once it is left', () => {
  const {send, search} = setup();
  search.update('ay', 4);
  search.update(' ayat al kursi ', 2);
  search.left();
  expect(send).toHaveBeenCalledTimes(1);
  expect(send).toHaveBeenCalledWith({query: 'ayat al kursi', results_count: 2});
});

it('sends a search once for several results opened from it', () => {
  const {send, search} = setup();
  search.update('yasin', 1);
  search.opened();
  search.opened();
  search.left();
  expect(send).toHaveBeenCalledTimes(1);
});

it('sends the next search after a result of the last one was opened', () => {
  const {send, search} = setup();
  search.update('yasin', 1);
  search.opened();
  search.update('rahman', 2);
  search.opened();
  expect(send.mock.calls).toEqual([
    [{query: 'yasin', results_count: 1}],
    [{query: 'rahman', results_count: 2}],
  ]);
});

it('sends the same text again once the person left and searched it anew', () => {
  const {send, search} = setup();
  search.update('yasin', 1);
  search.left();
  search.update('yasin', 1);
  search.left();
  expect(send).toHaveBeenCalledTimes(2);
});

it('sends nothing when no search is on screen', () => {
  const {send, search} = setup();
  search.update('yasin', 1);
  search.update(null, 0);
  search.left();
  search.update('   ', 0);
  search.opened();
  expect(send).not.toHaveBeenCalled();
});

it('sends the search on screen when the app goes to the background, once', () => {
  const {send, search} = setup();
  search.update('yasin', 1);
  search.backgrounded();
  // Back in the app: the same search on screen is not sent again.
  search.update('yasin', 1);
  search.opened();
  search.left();
  expect(send).toHaveBeenCalledTimes(1);
  expect(send).toHaveBeenCalledWith({query: 'yasin', results_count: 1});
});
