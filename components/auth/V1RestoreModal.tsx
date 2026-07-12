/**
 * Sprint 11 — Modal that offers to restore a signed-in user's Qariah v1
 * favorites from the pre-extracted R2 migration JSON.
 *
 * Lifecycle:
 *   - Mounted by AppLayout (via AppRootGate or the post-sign-in branch in
 *     UserStateContext). Controlled by `isVisible`.
 *   - When `candidate` has counts > 0, body copy renders the count summary +
 *     a "Restore favorites" + "Skip for now" pair.
 *   - When all counts are zero (empty-state — should be filtered before this
 *     modal opens, but the variant is here defensively), shows "found your
 *     account but no saved favorites" + single Continue button.
 *
 * Tap "Restore favorites" → calls `mergeV1IntoLocalStores(candidate.state)`,
 * shows inline ActivityIndicator while merging, fires success toast on
 * completion, calls `onDone()` which closes the modal.
 *
 * No api-v2 server-side sync in Sprint 11 (D1). D2 will add it.
 *
 * Sprint 11 (S11.3).
 */

import React, {useState, useCallback} from 'react';
import {
  View,
  Text,
  Pressable,
  ActivityIndicator,
  StyleSheet,
} from 'react-native';
import {moderateScale} from 'react-native-size-matters';
import BottomSheetModal from '@/components/BottomSheetModal';
import {useTheme} from '@/hooks/useTheme';
import {showToast} from '@/utils/toastUtils';
import {
  mergeV1IntoLocalStores,
  skipV1Restore,
  type RestoreCandidate,
} from '@/services/userState/v1Restore';
import {
  restoreQfNotesOnce,
  getLastNotesRestoreCount,
} from '@/services/userState/notesRestore';
import * as Sentry from '@sentry/react-native';

interface V1RestoreModalProps {
  isVisible: boolean;
  candidate: RestoreCandidate | null;
  onDone: () => void;
}

export function V1RestoreModal({
  isVisible,
  candidate,
  onDone,
}: V1RestoreModalProps) {
  const {theme} = useTheme();
  const [merging, setMerging] = useState(false);

  const handleRestore = useCallback(async () => {
    if (!candidate) return;
    setMerging(true);
    try {
      const result = await mergeV1IntoLocalStores(candidate.state);
      // Sprint 27 close (2026-05-29) — also pull QF Notes count for the
      // toast. `restoreQfNotesOnce` is idempotent + singleton-promised, so
      // calling it here is safe even though UserStateContext also fires it
      // in parallel after the auth transition. Whichever caller lands first
      // does the work + writes the count to the flag; the other awaits
      // the same promise OR reads the cached count.
      let notesCount: number | null = null;
      try {
        const notesResult = await restoreQfNotesOnce();
        if (notesResult.kind === 'restored') {
          notesCount = notesResult.count;
        } else if (notesResult.kind === 'already-done') {
          notesCount = notesResult.count; // may be null (pre-upgrade install)
        } else if (notesResult.kind === 'empty') {
          notesCount = 0;
        }
        // For 'error' / 'no-auth' kinds: leave null → notes line omitted
        // from the toast (the merge itself still succeeded).
        if (notesCount === null) {
          notesCount = await getLastNotesRestoreCount();
        }
      } catch {
        // Defensive — never let the notes branch break the favorites toast.
      }
      const restored =
        result.recitersAdded + result.recitationsAdded + result.surahsAdded;
      const restoredAnyNotes = notesCount !== null && notesCount > 0;
      if (restored > 0 || restoredAnyNotes) {
        const parts = [
          `${result.recitersAdded} reciter${result.recitersAdded === 1 ? '' : 's'}`,
          `${result.recitationsAdded} recitation${result.recitationsAdded === 1 ? '' : 's'}`,
          `${result.surahsAdded} surah${result.surahsAdded === 1 ? '' : 's'}`,
        ];
        if (restoredAnyNotes) {
          parts.push(
            `${notesCount} personal note${notesCount === 1 ? '' : 's'}`,
          );
        }
        showToast(
          restored > 0 ? 'Favorites restored' : 'Personal notes restored',
          parts.join(', '),
          'done',
        );
      } else {
        // Everything filtered out — most likely a slug-only mismatch set.
        showToast(
          'Restore complete',
          'Your account had no items that match the new app yet',
          'done',
        );
      }
    } catch (e) {
      Sentry.captureException(e, {tags: {scope: 'v1-restore-merge'}});
      showToast(
        "Couldn't restore favorites",
        'Try again from Settings → Your Data',
        'error',
      );
    } finally {
      setMerging(false);
      onDone();
    }
  }, [candidate, onDone]);

  const handleSkip = useCallback(async () => {
    await skipV1Restore();
    onDone();
  }, [onDone]);

  if (!candidate) {
    return null;
  }

  const {counts} = candidate;
  const isEmpty =
    counts.reciters === 0 && counts.surahs === 0 && counts.recitations === 0;

  return (
    <BottomSheetModal
      isVisible={isVisible}
      onClose={handleSkip}
      snapPoints={['55%']}>
      <View style={styles.container}>
        <Text style={[styles.title, {color: theme.colors.text}]}>
          {isEmpty ? 'Welcome back!' : 'Found your Qariah history'}
        </Text>

        <Text style={[styles.body, {color: theme.colors.textSecondary}]}>
          {isEmpty
            ? "We found your account but no saved favorites from the original Qariah app. You're starting fresh — explore freely."
            : describeCounts(counts)}
        </Text>

        {!isEmpty && counts.recitationsWithoutSlug > 0 && (
          <Text style={[styles.note, {color: theme.colors.textSecondary}]}>
            Note: {counts.recitationsWithoutSlug} recitation
            {counts.recitationsWithoutSlug === 1 ? '' : 's'} reference a reciter
            that isn't available in the new app yet — these will be skipped.
          </Text>
        )}

        <View style={styles.actions}>
          {merging ? (
            <View
              style={[
                styles.button,
                styles.primaryButton,
                {backgroundColor: theme.colors.primary},
              ]}>
              <ActivityIndicator color={theme.colors.background} />
              <Text
                style={[
                  styles.primaryButtonText,
                  {color: theme.colors.background, marginLeft: 8},
                ]}>
                Restoring…
              </Text>
            </View>
          ) : isEmpty ? (
            <Pressable
              style={[
                styles.button,
                styles.primaryButton,
                {backgroundColor: theme.colors.primary},
              ]}
              onPress={handleSkip}>
              <Text
                style={[
                  styles.primaryButtonText,
                  {color: theme.colors.background},
                ]}>
                Continue
              </Text>
            </Pressable>
          ) : (
            <>
              <Pressable
                style={[
                  styles.button,
                  styles.primaryButton,
                  {backgroundColor: theme.colors.primary},
                ]}
                onPress={handleRestore}>
                <Text
                  style={[
                    styles.primaryButtonText,
                    {color: theme.colors.background},
                  ]}>
                  Restore favorites
                </Text>
              </Pressable>
              <Pressable style={styles.skipLink} onPress={handleSkip}>
                <Text
                  style={[
                    styles.skipLinkText,
                    {color: theme.colors.textSecondary},
                  ]}>
                  Skip for now
                </Text>
              </Pressable>
            </>
          )}
        </View>
      </View>
    </BottomSheetModal>
  );
}

function describeCounts(counts: RestoreCandidate['counts']): string {
  const parts: string[] = [];
  if (counts.reciters > 0)
    parts.push(
      `${counts.reciters} reciter favorite${counts.reciters === 1 ? '' : 's'}`,
    );
  if (counts.recitations > 0)
    parts.push(
      `${counts.recitations} recitation favorite${counts.recitations === 1 ? '' : 's'}`,
    );
  if (counts.surahs > 0)
    parts.push(
      `${counts.surahs} surah favorite${counts.surahs === 1 ? '' : 's'}`,
    );
  const list =
    parts.length === 1
      ? parts[0]
      : parts.length === 2
        ? parts.join(' and ')
        : `${parts.slice(0, -1).join(', ')}, and ${parts.slice(-1)[0]}`;
  return `We found ${list} from your original Qariah account. Restore them now?`;
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    paddingHorizontal: moderateScale(4),
  },
  title: {
    fontSize: moderateScale(22),
    fontFamily: 'Manrope-SemiBold',
    marginBottom: moderateScale(12),
  },
  body: {
    fontSize: moderateScale(15),
    fontFamily: 'Manrope-Regular',
    lineHeight: moderateScale(22),
    marginBottom: moderateScale(8),
  },
  note: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-Regular',
    lineHeight: moderateScale(18),
    marginTop: moderateScale(8),
    fontStyle: 'italic',
  },
  actions: {
    marginTop: 'auto',
    paddingBottom: moderateScale(12),
    gap: moderateScale(8),
  },
  button: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    paddingVertical: moderateScale(14),
    paddingHorizontal: moderateScale(20),
    borderRadius: moderateScale(12),
  },
  primaryButton: {},
  primaryButtonText: {
    fontSize: moderateScale(16),
    fontFamily: 'Manrope-SemiBold',
  },
  skipLink: {
    paddingVertical: moderateScale(10),
    alignItems: 'center',
  },
  skipLinkText: {
    fontSize: moderateScale(14),
    fontFamily: 'Manrope-Regular',
  },
});
