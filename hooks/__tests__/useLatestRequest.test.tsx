// @ai-generated
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';
import {useLatestRequest, type LatestRequest} from '../useLatestRequest';

function renderHook() {
  const result: {current?: LatestRequest} = {};
  const View = ({n}: {n: number}) => {
    result.current = useLatestRequest();
    return <>{n}</>;
  };
  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(<View n={1} />);
  });
  return {
    get request() {
      return result.current!;
    },
    rerender: () => act(() => tree.update(<View n={2} />)),
    unmount: () => act(() => tree.unmount()),
  };
}

describe('useLatestRequest', () => {
  it('counts only the answer to the newest request', () => {
    const {request} = renderHook();
    const first = request.start();
    expect(first()).toBe(true);
    const second = request.start();
    expect(first()).toBe(false);
    expect(second()).toBe(true);
  });

  it('counts no answer once the request was dropped', () => {
    const {request} = renderHook();
    expect(request.isRunning()).toBe(false);
    const isLatest = request.start();
    expect(request.isRunning()).toBe(true);
    request.drop();
    expect(request.isRunning()).toBe(false);
    expect(isLatest()).toBe(false);
    // Nor does the next one bring it back.
    request.start();
    expect(isLatest()).toBe(false);
  });

  it('is the same object on every render, and lives on when unmounted', () => {
    const view = renderHook();
    const {request} = view;
    const isLatest = request.start();
    view.rerender();
    expect(view.request).toBe(request);
    view.unmount();
    expect(isLatest()).toBe(true);
  });
});
