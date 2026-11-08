// @ai
// Qariah (Sprint 52 Task 5): the sign-out sheet of the Settings list, for the
// phone screen and the iPad list (`branding.settingsOverlayComponent`). The
// "Sign out" row opens it through `openSignOutPrompt()`. Each Settings screen
// renders it once, as the last child of its root view: it is a gorhom
// BottomSheet (not a modal), so inside the scrolling list it would scroll
// with the rows.
import React, {useCallback} from 'react';
import {useAuth} from '@/services/auth';
import {SignOutConfirmModal} from '@/components/auth/SignOutConfirmModal';
import {useSignOutPromptStore} from '@/components/auth/QariahAccountSection';

export function SignOutPrompt() {
  const open = useSignOutPromptStore(s => s.open);
  const setOpen = useSignOutPromptStore(s => s.setOpen);
  const {signOut} = useAuth();
  const close = useCallback(() => setOpen(false), [setOpen]);
  const confirm = useCallback(async () => {
    setOpen(false);
    await signOut();
  }, [setOpen, signOut]);
  return (
    <SignOutConfirmModal
      isVisible={open}
      onConfirm={confirm}
      onCancel={close}
    />
  );
}
