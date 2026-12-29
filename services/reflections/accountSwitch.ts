// @ai-generated
/**
 * Tells one signed-in reader from the next in the views that act as the
 * reader (comments, writing, reports). What one account typed, posted or is
 * still sending is not the next account's: the view starts over when another
 * account signs in, and an answer to a request the previous account started
 * is dropped.
 *
 * Signing out alone is no switch: a session that ended may be renewed by
 * the same account, which then finds its text and comments as they were.
 */
import {useEffect, useRef} from 'react';
import {create} from 'zustand';
import {
  useBayaanAuthStore,
  type BayaanAuthStatus,
} from '@/store/bayaanAuthStore';

interface AccountSwitchState {
  /** The account signed in now, or last; null before the first. */
  account: string | null;
  /** How often another account than the last one signed in. */
  switches: number;
}

function signedInAccount(state: {
  status: BayaanAuthStatus;
  profile: {accountId: string} | null;
}): string | null {
  return state.status === 'authenticated'
    ? (state.profile?.accountId ?? null)
    : null;
}

const accountSwitchStore = create<AccountSwitchState>(() => ({
  account: signedInAccount(useBayaanAuthStore.getState()),
  switches: 0,
}));

useBayaanAuthStore.subscribe(state => {
  const account = signedInAccount(state);
  const last = accountSwitchStore.getState();
  if (account === null || account === last.account) return;
  accountSwitchStore.setState({
    account,
    switches: last.switches + (last.account === null ? 0 : 1),
  });
});

/** The account signed in now; null while signed out. */
export function currentAccount(): string | null {
  return signedInAccount(useBayaanAuthStore.getState());
}

/** `currentAccount`, for a view that follows it. */
export function useCurrentAccount(): string | null {
  return useBayaanAuthStore(signedInAccount);
}

/** The account signed in now, or the last one while signed out. */
export function lastSignedInAccount(): string | null {
  return accountSwitchStore.getState().account;
}

/**
 * Call when a request starts; the result says whether its answer is still
 * for this reader: false once another account has signed in since.
 */
export function sameAccountSince(): () => boolean {
  const {switches} = accountSwitchStore.getState();
  return () => accountSwitchStore.getState().switches === switches;
}

/** Runs `onSwitch` when another account signs in while mounted. */
export function useAccountSwitch(onSwitch: () => void): void {
  const latest = useRef(onSwitch);
  latest.current = onSwitch;
  useEffect(
    () =>
      accountSwitchStore.subscribe((state, previous) => {
        if (state.switches !== previous.switches) latest.current();
      }),
    [],
  );
}
