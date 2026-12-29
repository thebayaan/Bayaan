// @ai-generated
/**
 * "Write a reflection" on one ayah: posted publicly on QuranReflect as the
 * signed-in reader. QuranReflect detects the reflection's language itself
 * (its API takes none) and reviews every new reflection before it appears,
 * so the form ends with that notice instead of showing the post.
 *
 * A reflection is sent once per press, with an Idempotency-Key. When its
 * outcome is unknown (no answer, the backend failed upstream, or the first
 * attempt is still being checked), it may already be posted: the text
 * locks, and "Send again" sends it with the same key, which can only replay
 * the first attempt. "Edit anyway" asks first, then unlocks it; the same
 * text keeps its key even then (useIdempotencyKey). Once the backend says
 * the first attempt's outcome can no longer be told (`outcome_unknown`),
 * sending it again cannot tell more: only "Edit anyway" is offered, and the
 * text then gets a new key. While the session is still being restored, the
 * form waits. When another account signs in, the form starts empty for it,
 * and the answer to a post the previous account sent is dropped.
 *
 * With `editing`, it edits one of the reader's own reflections instead,
 * starting from its text as QuranReflect has it. QuranReflect reviews an
 * edited reflection again, which the form says before Save. An edit sets
 * the whole new text, so nothing locks and it needs no key: after any
 * failure the text stays and Save can be pressed again (editFailure).
 * Another account signing in closes it.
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
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {formatNumber} from '@/i18n/format';
import {
  MAX_REFLECTION_LENGTH,
  MIN_REFLECTION_LENGTH,
  ReflectActionError,
  reflectionInteractions,
  writeMayHaveLanded,
  type MyReflection,
} from '@/services/reflections/reflectionInteractions';
import {confirmEditUnconfirmed, writeOutcomeUnknown} from './draftGuards';
import {showEditFailure} from './editFailure';
import {
  showReflectActionFailure,
  type SignInReason,
} from '@/services/reflections/reflectSignIn';
import {
  sameAccountSince,
  useAccountSwitch,
} from '@/services/reflections/accountSwitch';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {
  QfReflectEditSurface,
  QfReflectSurface,
} from '@/services/analytics/qf/qfEventCatalog';
import {
  qfReflectCreated,
  qfReflectUpdated,
} from '@/services/analytics/qf/qfReflectEvents';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {showToast} from '@/utils/toastUtils';
import {ReflectionSignInCard} from './ReflectionSignInCard';
import {reflectionScope, useIdempotencyKey} from './useIdempotencyKey';

interface CommonProps {
  onDone: () => void;
  /** Whether the form holds a draft that leaving would throw away. */
  onDirtyChange?: (dirty: boolean) => void;
}

interface NewReflectionProps extends CommonProps {
  editing?: undefined;
  /** The Hafs verse the reflection is about, e.g. "2:255". */
  verseKey: string;
  /** The verse as the reader sees it named. */
  label: string;
  /** Where the form is, for the Quran Foundation event. */
  surface: QfReflectSurface;
}

interface EditReflectionProps extends CommonProps {
  /** The reader's own reflection to edit. */
  editing: MyReflection;
  surface: QfReflectEditSurface;
  /** The saved reflection, or null when it must be reloaded. */
  onSaved: (saved: MyReflection | null) => void;
}

type WriteReflectionFormProps = NewReflectionProps | EditReflectionProps;

export const WriteReflectionForm: React.FC<
  WriteReflectionFormProps
> = props => {
  const {editing, onDone, onDirtyChange} = props;
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const status = useBayaanAuthStore(state => state.status);
  const signedIn = status === 'authenticated';
  const [draft, setDraft] = useState(editing?.body ?? '');
  const [sending, setSending] = useState(false);
  const [sent, setSent] = useState(false);
  const [signIn, setSignIn] = useState<SignInReason | null>(null);
  /** The text whose outcome is unknown: it may be on QuranReflect already. */
  const [unconfirmed, setUnconfirmed] = useState<string | null>(null);
  const locked = unconfirmed !== null;
  /** Its outcome can no longer be told: sending it again cannot help. */
  const [unknownForGood, setUnknownForGood] = useState(false);
  // The send running: blocks a second press before `sending` renders.
  const inFlight = useRef<object | null>(null);
  // Leaving an edit ends it for this view: its answer must not close
  // whatever opened since.
  useEffect(
    () => () => {
      inFlight.current = null;
    },
    [],
  );
  const writeKey = useIdempotencyKey(
    reflectionScope(props.editing ? props.editing.id : props.verseKey),
  );
  // Another account signing in here: the previous one's text is not theirs
  // to send, least of all one that may already be posted.
  useAccountSwitch(() => {
    inFlight.current = null;
    setSending(false);
    setSent(false);
    setSignIn(null);
    setUnconfirmed(null);
    setUnknownForGood(false);
    setDraft('');
    if (editing) onDone();
  });
  const length = draft.trim().length;
  const changed = draft.trim() !== (editing?.body.trim() ?? '');
  const tooShort = length < MIN_REFLECTION_LENGTH;
  const canSend =
    changed &&
    !tooShort &&
    length <= MAX_REFLECTION_LENGTH &&
    !sending &&
    !(locked && unknownForGood);
  const dirty = changed && !sent;
  useEffect(() => {
    onDirtyChange?.(dirty);
  }, [dirty, onDirtyChange]);

  const signInMessages = useMemo(
    () => ({
      signed_out: t('reflectionActions.writeSignIn'),
      scope_required: t('reflectionActions.writeSignInAgain'),
    }),
    [t],
  );

  const save = async (edit: EditReflectionProps) => {
    if (!canSend || inFlight.current) return;
    const request = {};
    inFlight.current = request;
    const sameAccount = sameAccountSince();
    setSending(true);
    try {
      const saved = await reflectionInteractions.updateReflection(
        edit.editing.id,
        draft.trim(),
      );
      if (!sameAccount()) return;
      // Saved is saved, even when the form was left meanwhile.
      qfReflectUpdated(saved ?? edit.editing, edit.surface);
      edit.onSaved(saved);
      if (inFlight.current === request) onDone();
    } catch (error) {
      if (!sameAccount() || inFlight.current !== request) return;
      if (error instanceof ReflectActionError && error.needsSignIn) {
        setSignIn(error.code as SignInReason);
        return;
      }
      showEditFailure(error);
    } finally {
      if (inFlight.current === request) {
        inFlight.current = null;
        setSending(false);
      }
    }
  };

  const post = async ({verseKey, surface}: NewReflectionProps) => {
    if (!canSend || inFlight.current) return;
    const request = {};
    inFlight.current = request;
    const sameAccount = sameAccountSince();
    setSending(true);
    const text = draft.trim();
    try {
      const created = await reflectionInteractions.createReflection(
        verseKey,
        text,
        writeKey.keyFor(text),
      );
      if (!sameAccount()) return;
      writeKey.posted();
      setUnconfirmed(null);
      setUnknownForGood(false);
      setSent(true);
      // Only once QuranReflect accepted the post, and only with its id.
      if (created.id) qfReflectCreated(created.id, verseKey, text, surface);
    } catch (error) {
      if (!sameAccount()) return;
      if (error instanceof ReflectActionError && error.needsSignIn) {
        setSignIn(error.code as SignInReason);
        return;
      }
      if (!writeMayHaveLanded(error)) {
        showReflectActionFailure(error, t('reflectionActions.writeFailed'));
        return;
      }
      // It may be posted: the text locks, and sending it again keeps its
      // key, so it can only replay the first attempt.
      setUnconfirmed(text);
      const forGood = writeOutcomeUnknown(error);
      setUnknownForGood(forGood);
      if (forGood) {
        showToast(
          t('reflectionActions.writeUnconfirmed'),
          t('reflectionActions.writeOutcomeUnknown'),
          'error',
        );
      } else if (
        error instanceof ReflectActionError &&
        error.code === 'in_progress'
      ) {
        showToast(
          t('reflectionActions.stillSendingTitle'),
          t('reflectionActions.writeStillChecking'),
          'none',
        );
      } else {
        showToast(
          t('reflectionActions.writeUnconfirmed'),
          t('reflectionActions.writeMaybeSent'),
          'error',
        );
      }
    } finally {
      if (inFlight.current === request) {
        inFlight.current = null;
        setSending(false);
      }
    }
  };

  const editAnyway = useCallback(() => {
    // The same text keeps its key: only an edited one is new. Once the
    // outcome can no longer be told, the key is dropped: the reader chose
    // to write it again.
    confirmEditUnconfirmed(() => {
      if (unknownForGood) writeKey.release();
      setUnknownForGood(false);
      setUnconfirmed(null);
    }, unknownForGood);
  }, [unknownForGood, writeKey]);

  if (status === 'initializing') {
    return (
      <View style={styles.container}>
        <ActivityIndicator size="small" color={theme.colors.text} />
      </View>
    );
  }

  const reason: SignInReason | null = !signedIn ? 'signed_out' : signIn;
  if (reason) {
    return (
      <ReflectionSignInCard
        reason={reason}
        messages={signInMessages}
        onSignedIn={() => setSignIn(null)}
      />
    );
  }

  if (sent) {
    return (
      <View style={styles.container}>
        <Text style={styles.sent}>{t('reflectionActions.writeSent')}</Text>
        <Pressable
          accessibilityRole="button"
          onPress={onDone}
          style={({pressed}) => [styles.button, pressed && styles.pressed]}>
          <Text style={styles.buttonText}>{t('common:actions.done')}</Text>
        </Pressable>
      </View>
    );
  }

  return (
    <View style={styles.container}>
      <Text style={styles.title}>
        {props.editing
          ? t('reflectionActions.editTitle')
          : t('reflectionActions.writeTitle', {verse: props.label})}
      </Text>
      <TextInput
        style={styles.input}
        value={draft}
        onChangeText={setDraft}
        placeholder={t('reflectionActions.writePlaceholder')}
        placeholderTextColor={theme.colors.textSecondary}
        multiline
        // Not for an edit: it would cut a longer reflection short.
        maxLength={editing ? undefined : MAX_REFLECTION_LENGTH}
        textAlignVertical="top"
        editable={!sending && !locked}
        autoFocus={!editing}
      />
      <View style={styles.meta}>
        <Text style={styles.hint}>
          {tooShort ? t('reflectionActions.writeTooShort') : ''}
        </Text>
        <Text style={styles.hint}>
          {t('reflectionActions.characters', {
            current: formatNumber(length),
            max: formatNumber(MAX_REFLECTION_LENGTH),
          })}
        </Text>
      </View>
      <Text style={styles.notice}>
        {t(
          editing
            ? 'reflectionActions.editNotice'
            : 'reflectionActions.writeNotice',
        )}
      </Text>
      {locked && (
        <Text style={styles.notice} accessibilityLiveRegion="polite">
          {t(
            unknownForGood
              ? 'reflectionActions.writeOutcomeUnknown'
              : 'reflectionActions.writeMaybeSent',
          )}
        </Text>
      )}
      {!(locked && unknownForGood) && (
        <Pressable
          accessibilityRole="button"
          accessibilityState={{disabled: !canSend}}
          disabled={!canSend}
          onPress={() => (props.editing ? save(props) : post(props))}
          style={({pressed}) => [
            styles.button,
            !canSend && styles.buttonDisabled,
            pressed && styles.pressed,
          ]}>
          {sending ? (
            <ActivityIndicator size="small" color={theme.colors.background} />
          ) : (
            <Text style={styles.buttonText}>
              {editing
                ? t('common:actions.save')
                : t(
                    locked
                      ? 'reflectionActions.sendAgain'
                      : 'reflectionActions.post',
                  )}
            </Text>
          )}
        </Pressable>
      )}
      {locked && (
        <Pressable
          accessibilityRole="button"
          disabled={sending}
          onPress={editAnyway}
          hitSlop={moderateScale(8)}
          style={({pressed}) => [styles.secondary, pressed && styles.pressed]}>
          <Text style={styles.secondaryText}>
            {t('reflectionActions.editAnyway')}
          </Text>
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
    input: {
      minHeight: verticalScale(140),
      maxHeight: verticalScale(280),
      padding: moderateScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      fontSize: moderateScale(14),
      lineHeight: moderateScale(20),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
    },
    meta: {
      flexDirection: 'row',
      justifyContent: 'space-between',
    },
    hint: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    notice: {
      fontSize: moderateScale(12.5),
      lineHeight: moderateScale(18),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    sent: {
      fontSize: moderateScale(14),
      lineHeight: moderateScale(21),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },
    button: {
      alignItems: 'center',
      paddingVertical: verticalScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: theme.colors.text,
    },
    buttonDisabled: {
      opacity: 0.35,
    },
    buttonText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    pressed: {
      opacity: 0.7,
    },
    secondary: {
      alignSelf: 'center',
      paddingVertical: verticalScale(6),
    },
    secondaryText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
  });
