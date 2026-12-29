// @ai-generated
/**
 * Reports a reflection, or one of its comments, to QuranReflect with one of
 * the reasons its API accepts. "Something else" needs a note of at least 6
 * characters, as QuranReflect requires; the other reasons take an optional
 * one, which QuranReflect holds to the same minimum. A note that is too
 * short says so under the field. A report is sent once per press (sending
 * one again is harmless: the backend counts an existing report as done).
 * While the session is still being restored, it cannot be sent yet. When
 * another account signs in, the form starts empty for it, and the answer to
 * a report the previous account sent is dropped.
 */
import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {
  ActivityIndicator,
  Pressable,
  Text,
  TextInput,
  View,
} from 'react-native';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {
  MAX_REPORT_NOTE_LENGTH,
  MIN_REPORT_NOTE_LENGTH,
  reflectionInteractions,
  type ReportReason,
} from '@/services/reflections/reflectionInteractions';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {
  sameAccountSince,
  useAccountSwitch,
  useCurrentAccount,
} from '@/services/reflections/accountSwitch';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

const REASONS: readonly ReportReason[] = [
  'offensive',
  'inappropriate',
  'other',
];
const REASON_LABEL_KEYS = {
  offensive: 'reflectionActions.reasons.offensive',
  inappropriate: 'reflectionActions.reasons.inappropriate',
  other: 'reflectionActions.reasons.other',
} as const;

interface ReflectionReportFormProps {
  postId: string;
  /** Reports this comment of the reflection instead of the reflection. */
  commentId?: string;
  onDone: () => void;
  /** Shows a Cancel button that calls it. */
  onCancel?: () => void;
  /** Whether it holds a note that leaving would throw away. */
  onDirtyChange?: (dirty: boolean) => void;
}

/** Whether a report with this reason and note can be sent. */
export function reportIsComplete(reason: ReportReason | null, note: string) {
  if (!reason) return false;
  const length = note.trim().length;
  if (reason === 'other' || length > 0) {
    return length >= MIN_REPORT_NOTE_LENGTH && length <= MAX_REPORT_NOTE_LENGTH;
  }
  return true;
}

export const ReflectionReportForm: React.FC<ReflectionReportFormProps> = ({
  postId,
  commentId,
  onDone,
  onCancel,
  onDirtyChange,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const [reason, setReason] = useState<ReportReason | null>(null);
  const [note, setNote] = useState('');
  const [sending, setSending] = useState(false);
  // The send running: blocks a second press before `sending` renders.
  const inFlight = useRef<object | null>(null);
  // Leaving the form ends it for this view: its answer must not close
  // whatever opened since.
  useEffect(
    () => () => {
      inFlight.current = null;
    },
    [],
  );
  const account = useCurrentAccount();
  const empty = reason === null && note === '';
  // Whose the filled-in form is: the account signed in while it had content,
  // or null while nobody has been.
  const filledInBy = useRef<string | null>(null);
  useEffect(() => {
    if (empty) filledInBy.current = null;
    else if (account !== null) filledInBy.current = account;
  }, [account, empty]);
  useAccountSwitch(() => {
    inFlight.current = null;
    setSending(false);
    // Filled in while signed out, to be sent once signed in: it stays, and
    // is this account's from now on.
    if (filledInBy.current === null) return;
    filledInBy.current = null;
    setReason(null);
    setNote('');
  });
  const restoring = useBayaanAuthStore(
    state => state.status === 'initializing',
  );
  const complete = reportIsComplete(reason, note) && !restoring;
  const noteLength = note.trim().length;
  // A note is optional, but one that is there must be long enough.
  const noteTooShort = noteLength > 0 && noteLength < MIN_REPORT_NOTE_LENGTH;
  const dirty = noteLength > 0;
  useEffect(() => {
    onDirtyChange?.(dirty);
  }, [dirty, onDirtyChange]);

  const submit = useCallback(async () => {
    if (!reason || !complete || sending || inFlight.current) return;
    const request = {};
    inFlight.current = request;
    const sameAccount = sameAccountSince();
    setSending(true);
    try {
      if (commentId) {
        await reflectionInteractions.reportComment(commentId, reason, note);
      } else {
        await reflectionInteractions.reportReflection(postId, reason, note);
      }
      if (!sameAccount()) return;
      showToast(t('reflectionActions.reportSent'));
      if (inFlight.current === request) onDone();
    } catch (error) {
      if (!sameAccount()) return;
      showReflectActionFailure(error, t('reflectionActions.reportFailed'));
    } finally {
      if (inFlight.current === request) {
        inFlight.current = null;
        setSending(false);
      }
    }
  }, [commentId, complete, note, onDone, postId, reason, sending, t]);

  return (
    <View style={styles.container}>
      <Text style={styles.title}>
        {t(
          commentId
            ? 'reflectionActions.reportCommentTitle'
            : 'reflectionActions.reportTitle',
        )}
      </Text>
      <Text style={styles.intro}>{t('reflectionActions.reportIntro')}</Text>
      <View style={styles.reasons} accessibilityRole="radiogroup">
        {REASONS.map(item => {
          const selected = item === reason;
          return (
            <Pressable
              key={item}
              accessibilityRole="radio"
              accessibilityState={{checked: selected}}
              onPress={() => setReason(item)}
              style={({pressed}) => [
                styles.reason,
                selected && styles.reasonSelected,
                pressed && styles.pressed,
              ]}>
              <Text style={styles.reasonText}>
                {t(REASON_LABEL_KEYS[item])}
              </Text>
              {selected && (
                <Feather
                  name="check"
                  size={moderateScale(16)}
                  color={theme.colors.text}
                />
              )}
            </Pressable>
          );
        })}
      </View>
      <TextInput
        style={styles.input}
        value={note}
        onChangeText={setNote}
        placeholder={
          reason === 'other'
            ? t('reflectionActions.reportNoteRequired')
            : t('reflectionActions.reportNotePlaceholder')
        }
        placeholderTextColor={theme.colors.textSecondary}
        multiline
        maxLength={MAX_REPORT_NOTE_LENGTH}
        textAlignVertical="top"
        editable={!sending}
      />
      {noteTooShort && (
        <Text style={styles.hint} accessibilityLiveRegion="polite">
          {t(
            reason === 'other'
              ? 'reflectionActions.writeTooShort'
              : 'reflectionActions.reportNoteTooShort',
          )}
        </Text>
      )}
      <Pressable
        accessibilityRole="button"
        accessibilityState={{disabled: !complete || sending}}
        disabled={!complete || sending}
        onPress={submit}
        style={({pressed}) => [
          styles.submit,
          (!complete || sending) && styles.submitDisabled,
          pressed && styles.pressed,
        ]}>
        {sending ? (
          <ActivityIndicator size="small" color={theme.colors.background} />
        ) : (
          <Text style={styles.submitText}>
            {t('reflectionActions.submitReport')}
          </Text>
        )}
      </Pressable>
      {onCancel && (
        <Pressable
          accessibilityRole="button"
          disabled={sending}
          onPress={onCancel}
          hitSlop={moderateScale(8)}
          style={({pressed}) => [styles.cancel, pressed && styles.pressed]}>
          <Text style={styles.cancelText}>{t('common:actions.cancel')}</Text>
        </Pressable>
      )}
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      gap: verticalScale(12),
    },
    title: {
      fontSize: moderateScale(16),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    intro: {
      fontSize: moderateScale(13),
      lineHeight: moderateScale(19),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    reasons: {
      borderRadius: moderateScale(14),
      overflow: 'hidden',
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    reason: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(12),
    },
    reasonSelected: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    reasonText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },
    input: {
      minHeight: verticalScale(80),
      padding: moderateScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
    },
    hint: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      marginTop: verticalScale(-4),
    },
    submit: {
      alignItems: 'center',
      paddingVertical: verticalScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: theme.colors.text,
    },
    submitDisabled: {
      opacity: 0.35,
    },
    submitText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    cancel: {
      alignSelf: 'center',
      paddingVertical: verticalScale(6),
    },
    cancelText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
    pressed: {
      opacity: 0.7,
    },
  });
