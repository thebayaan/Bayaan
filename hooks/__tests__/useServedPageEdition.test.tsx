// @ai-generated
/**
 * What the data service serves (hooks/useServedPageEdition.ts), read through
 * stand-ins of it: a module that exports no service, a service without the
 * members, one without subscribeCacheChanges, and one that notifies. Every
 * stand-in short of the real thing reads as Madani 1421.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

import {
  getServedLineLayout,
  getServedPageEdition,
  subscribeToServing,
  useServedLineLayout,
  useServedPageEdition,
} from '../useServedPageEdition';

type Listener = () => void;

interface MockService {
  servedLineLayout?: string;
  servedPageEdition?: string;
  subscribeCacheChanges?: (listener: Listener) => () => void;
}

const mockModule: {service: MockService | undefined} = {service: undefined};

// A getter: the hook module reads the service at each call.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  get digitalKhattDataService() {
    return mockModule.service;
  },
}));

/** A service that serves `served` and notifies its subscribers on notify(). */
function notifyingService(served: {
  servedLineLayout?: string;
  servedPageEdition?: string;
}) {
  const listeners = new Set<Listener>();
  return {
    ...served,
    listeners,
    subscriptions: 0,
    subscribeCacheChanges(listener: Listener) {
      this.subscriptions += 1;
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
    notify() {
      for (const listener of [...listeners]) listener();
    },
  };
}

/** Renders a component that calls `useValue`, keeping each render's value. */
function mount<T>(useValue: () => T) {
  const rendered: T[] = [];
  function Probe(): null {
    rendered.push(useValue());
    return null;
  }
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(<Probe />);
  });
  return {
    rendered,
    unmount: () =>
      act(() => {
        renderer.unmount();
      }),
  };
}

describe('the served page edition and line layout', () => {
  afterEach(() => {
    mockModule.service = undefined;
  });

  it('read as Madani 1421 when the module exports no service', () => {
    jest.isolateModules(() => {
      jest.doMock('@/services/mushaf/DigitalKhattDataService', () => ({}));
      const served =
        require('../useServedPageEdition') as typeof import('../useServedPageEdition');
      expect(served.getServedPageEdition()).toBe('madani');
      expect(served.getServedLineLayout()).toBe('1421');
      const unsubscribe = served.subscribeToServing(() => undefined);
      expect(() => unsubscribe()).not.toThrow();
    });
  });

  it('read as Madani 1421 when the service has neither member, and as the service says otherwise', () => {
    mockModule.service = {};
    expect(getServedPageEdition()).toBe('madani');
    expect(getServedLineLayout()).toBe('1421');
    mockModule.service = {
      servedLineLayout: 'indopak',
      servedPageEdition: 'indopak',
    };
    expect(getServedPageEdition()).toBe('indopak');
    expect(getServedLineLayout()).toBe('indopak');
  });

  it('render Madani with a service that cannot be subscribed to, and do not throw', () => {
    mockModule.service = {};
    const edition = mount(useServedPageEdition);
    const layout = mount(useServedLineLayout);
    expect(edition.rendered).toEqual(['madani']);
    expect(layout.rendered).toEqual(['1421']);
    const unsubscribe = subscribeToServing(() => undefined);
    expect(() => unsubscribe()).not.toThrow();
    edition.unmount();
    layout.unmount();
  });

  it('render the new edition once when a notify changes it, and nothing when it does not', () => {
    const service = notifyingService({servedPageEdition: 'madani'});
    mockModule.service = service;
    const {rendered, unmount} = mount(useServedPageEdition);
    expect(rendered).toEqual(['madani']);

    act(() => service.notify());
    expect(rendered).toEqual(['madani']);

    act(() => {
      service.servedPageEdition = 'indopak';
      service.notify();
    });
    expect(rendered).toEqual(['madani', 'indopak']);

    act(() => service.notify());
    expect(rendered).toEqual(['madani', 'indopak']);
    // One subscription for every render: subscribeToServing is stable.
    expect(service.subscriptions).toBe(1);
    unmount();
    expect(service.listeners.size).toBe(0);
  });

  it('follow the line layout from 1421 to 1441 on a notify', () => {
    const service = notifyingService({servedLineLayout: '1421'});
    mockModule.service = service;
    const {rendered, unmount} = mount(useServedLineLayout);
    expect(rendered).toEqual(['1421']);
    act(() => {
      service.servedLineLayout = '1441';
      service.notify();
    });
    expect(rendered).toEqual(['1421', '1441']);
    unmount();
  });
});
