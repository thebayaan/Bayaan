// @ai-generated
/**
 * RFC-018 row visibility: lists publish which rows are on screen, and the
 * reflections slot receives it as `isVisible`.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

const mockSlotProps: Array<Record<string, unknown>> = [];

jest.mock('@/config/branding', () => ({
  __esModule: true,
  default: {
    communityReflectionsProvider: jest.fn(),
    ayahCommunityReflectionsComponent: (props: Record<string, unknown>) => {
      mockSlotProps.push(props);
      return null;
    },
  },
}));
let mockToggle = true;
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: (
    select: (state: {showCommunityReflections: boolean}) => unknown,
  ) => select({showCommunityReflections: mockToggle}),
}));

import {AyahCommunityReflections} from '../AyahCommunityReflections';
import {
  NO_ROWS_VISIBLE,
  RowVisibilityContext,
  RowVisibilityStore,
  useListRowVisibility,
  type ListRowVisibility,
  type RowVisibility,
} from '../reflectionsVisibility';

function lastIsVisible() {
  return mockSlotProps[mockSlotProps.length - 1]?.isVisible;
}

function slot(visibility: RowVisibility | null, rowKey?: string) {
  const row = (
    <AyahCommunityReflections
      surahNumber={2}
      ayahNumber={255}
      rowKey={rowKey}
    />
  );
  return visibility ? (
    <RowVisibilityContext.Provider value={visibility}>
      {row}
    </RowVisibilityContext.Provider>
  ) : (
    row
  );
}

beforeEach(() => {
  mockSlotProps.length = 0;
  mockToggle = true;
});

it('subscribes to nothing but the toggle while it is off', () => {
  mockToggle = false;
  const store = new RowVisibilityStore();
  const subscribe = jest.spyOn(store, 'subscribe');
  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(slot(store, '2:255'));
  });
  expect(subscribe).not.toHaveBeenCalled();
  expect(mockSlotProps).toHaveLength(0);
  expect(tree.toJSON()).toBeNull();
});

it('counts a row as visible where no list publishes visibility', () => {
  act(() => {
    TestRenderer.create(slot(null));
  });
  expect(lastIsVisible()).toBe(true);
});

it('hides every row of a page that is not the current one', () => {
  act(() => {
    TestRenderer.create(slot(NO_ROWS_VISIBLE, '2:255'));
  });
  expect(lastIsVisible()).toBe(false);
});

it("follows the list's viewable rows by row key", () => {
  const store = new RowVisibilityStore();
  act(() => {
    TestRenderer.create(slot(store, '2:255'));
  });
  expect(lastIsVisible()).toBe(false);

  act(() => store.setVisibleRows(['2:254', '2:255']));
  expect(lastIsVisible()).toBe(true);

  act(() => store.setVisibleRows(['2:256']));
  expect(lastIsVisible()).toBe(false);
});

it('notifies only when the visible rows change', () => {
  const store = new RowVisibilityStore();
  const listener = jest.fn();
  const unsubscribe = store.subscribe(listener);
  store.setVisibleRows(['1:1', '1:2']);
  store.setVisibleRows(['1:2', '1:1']);
  expect(listener).toHaveBeenCalledTimes(1);
  store.setVisibleRows(['1:2']);
  expect(listener).toHaveBeenCalledTimes(2);
  unsubscribe();
  store.setVisibleRows([]);
  expect(listener).toHaveBeenCalledTimes(2);
  expect(store.isVisible('1:2')).toBe(false);
});

describe('useListRowVisibility', () => {
  function Probe({
    active,
    onValue,
  }: {
    active?: boolean;
    onValue: (value: ListRowVisibility) => void;
  }) {
    onValue(useListRowVisibility(active));
    return null;
  }

  it("publishes the list's viewable rows by key, and none while inactive", () => {
    let value!: ListRowVisibility;
    let tree!: TestRenderer.ReactTestRenderer;
    act(() => {
      tree = TestRenderer.create(<Probe onValue={v => (value = v)} />);
    });
    const {visibility, onViewableItemsChanged} = value;
    act(() => onViewableItemsChanged({viewableItems: [{key: '1:1'}]}));
    expect(value.visibility.isVisible('1:1')).toBe(true);
    expect(value.visibility).toBe(visibility);
    expect(value.onViewableItemsChanged).toBe(onViewableItemsChanged);

    act(() => {
      tree.update(<Probe active={false} onValue={v => (value = v)} />);
    });
    expect(value.visibility).toBe(NO_ROWS_VISIBLE);
    act(() => {
      tree.update(<Probe active onValue={v => (value = v)} />);
    });
    expect(value.visibility.isVisible('1:1')).toBe(true);
  });
});
