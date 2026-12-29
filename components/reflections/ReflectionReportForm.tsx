// @ai-generated
/**
 * Reports a reflection to QuranReflect with one of the reasons its API
 * accepts. "Something else" needs a note of at least 6 characters, as
 * QuranReflect requires; the other reasons take an optional one. A report
 * is sent once per press (sending one again is harmless: the backend counts
 * an existing report as done). While the session is still being restored,
 * it cannot be sent yet.
 */
import React, {useCallback, useMemo, useRef, useState} from 'react';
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
  onDone: () => void;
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
  onDone,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('sheets');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const [reason, setReason] = useState<ReportReason | null>(null);
  const [note, setNote] = useState('');
  const [sending, setSending] = useState(false);
  // Blocks a second press before `sending` renders.
  const inFlight = useRef(false);
  const restoring = useBayaanAuthStore(
    state => state.status === 'initializing',
  );
  const complete = reportIsComplete(reason, note) && !restoring;

  const submit = useCallback(async () => {
    if (!reason || !complete || sending || inFlight.current) return;
    inFlight.current = true;
    setSending(true);
    try {
      await reflectionInteractions.reportReflection(postId, reason, note);
      showToast(t('reflectionActions.reportSent'));
      onDone();
    } catch (error) {
      showReflectActionFailure(error, t('reflectionActions.reportFailed'));
    } finally {
      inFlight.current = false;
      setSending(false);
    }
  }, [complete, note, onDone, postId, reason, sending, t]);

  return (
    <View style={styles.container}>
      <Text style={styles.title}>{t('reflectionActions.reportTitle')}</Text>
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
    pressed: {
      opacity: 0.7,
    },
  });
