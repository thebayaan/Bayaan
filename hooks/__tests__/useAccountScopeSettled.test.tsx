import React from 'react';
import renderer, {act} from 'react-test-renderer';
import {
  ACCOUNT_SCOPE_WAIT_MS,
  useAccountScopeSettled,
} from '../useAccountScopeSettled';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useQfSyncStore} from '@/store/qfSyncStore';

let settled: boolean[] = [];
function Harness() {
  settled.push(useAccountScopeSettled());
  return null;
}

beforeEach(() => {
  settled = [];
  useBayaanAuthStore.getState().resetForTesting();
  useQfSyncStore.getState().resetForTesting();
});

test('waits for cold-start auth and then the account scope', async () => {
  let screen!: renderer.ReactTestRenderer;
  await act(async () => {
    screen = renderer.create(<Harness />);
  });
  expect(settled.at(-1)).toBe(false);
  await act(async () =>
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-a'}),
  );
  expect(settled.at(-1)).toBe(false);
  await act(async () =>
    useQfSyncStore.setState({activeAccountId: 'account-a'}),
  );
  expect(settled.at(-1)).toBe(true);
  await act(async () => screen.unmount());
});

test('settles for a guest once signed-out restoration ends', async () => {
  let screen!: renderer.ReactTestRenderer;
  await act(async () => {
    screen = renderer.create(<Harness />);
  });
  expect(settled.at(-1)).toBe(false);
  await act(async () => useBayaanAuthStore.getState().setSignedOut());
  expect(settled.at(-1)).toBe(true);
  await act(async () => screen.unmount());
});

test('stops waiting when auth stays initializing', async () => {
  jest.useFakeTimers();
  try {
    let screen!: renderer.ReactTestRenderer;
    await act(async () => {
      screen = renderer.create(<Harness />);
    });
    expect(settled.at(-1)).toBe(false);
    await act(async () => {
      jest.advanceTimersByTime(ACCOUNT_SCOPE_WAIT_MS);
    });
    expect(settled.at(-1)).toBe(true);
    await act(async () => screen.unmount());
  } finally {
    jest.useRealTimers();
  }
});

test('annotation request effect never invokes settings sync', () => {
  const source = require('fs').readFileSync(
    `${process.cwd()}/components/auth/QfSyncLifecycleBridge.tsx`,
    'utf8',
  );
  const effect = source.slice(
    source.indexOf('if (syncRequestId > 0)'),
    source.indexOf('}, [syncRequestId]'),
  );
  expect(effect).toContain('qfSyncLifecycle.requestSync()');
  expect(effect).not.toContain('qfSettingsSyncLifecycle.requestSync()');
});
