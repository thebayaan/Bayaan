// @ai-generated
/**
 * Edits one of the reader's own reflections, starting from its text as
 * QuranReflect has it. QuranReflect reviews an edited reflection again,
 * which the form says before Save. An edit sets the whole new text, so
 * nothing locks and it needs no key: after any failure the text stays and
 * Save can be pressed again (editFailure).
 *
 * Signed out, or with a session that lacks the QuranReflect scopes, the
 * Quran ID sign-in card takes its place and the draft waits; while the
 * session is still being restored, so does the form. Another account
 * signing in closes it, and the answer to the previous one's save is
 * dropped.
 */
import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {ActivityIndicator, Text, View} from 'react-native';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {formatNumber} from '@/i18n/format';
import type {QfReflectEditSurface} from '@/services/analytics/qf/qfEventCatalog';
import {qfReflectUpdated} from '@/services/analytics/qf/qfReflectEvents';
import {
  sameAccountSince,
  useAccountSwitch,
} from '@/services/reflections/accountSwitch';
import {
  MAX_REFLECTION_LENGTH,
  MIN_REFLECTION_LENGTH,
  ReflectActionError,
  reflectionInteractions,
  type MyReflection,
} from '@/services/reflections/reflectionInteractions';
import type {SignInReason} from '@/services/reflections/reflectSignIn';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {showEditFailure} from './editFailure';
import {ReflectionSignInCard} from './ReflectionSignInCard';
import {TextEditForm} from './TextEditForm';

interface EditReflectionFormProps {
  reflection: MyReflection;
  /** Where the form is, for the Quran Foundation event. */
  surface: QfReflectEditSurface;
  /** The saved reflection, or null when it must be reloaded. */
  onSaved: (saved: MyReflection | null) => void;
  /** Leaves the form: once saved, or for another account. */
  onDone: () => void;
  /** Whether it holds changes that leaving would throw away. */
  onDirtyChange?: (dirty: boolean) => void;
}

export const EditReflectionForm: React.FC<EditReflectionFormProps> = ({
  reflection,
  surface,
  onSaved,
  onDone,
  onDirtyChange,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('sheets');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const status = useBayaanAuthStore(state => state.status);
  const [draft, setDraft] = useState(reflection.body);
  const [saving, setSaving] = useState(false);
  const [signIn, setSignIn] = useState<SignInReason | null>(null);
  // The save running: blocks a second press before `saving` renders.
  const inFlight = useRef<object | null>(null);
  // Leaving the form ends it for this view: its answer must not close
  // whatever opened since.
  useEffect(
    () => () => {
      inFlight.current = null;
    },
    [],
  );
  useAccountSwitch(() => {
    inFlight.current = null;
    onDone();
  });

  const save = useCallback(
    async (text: string) => {
      if (inFlight.current) return;
      const request = {};
      inFlight.current = request;
      const sameAccount = sameAccountSince();
      setSaving(true);
      try {
        const saved = await reflectionInteractions.updateReflection(
          reflection.id,
          text,
        );
        if (!sameAccount()) return;
        // Saved is saved, even when the form was left meanwhile.
        qfReflectUpdated(saved ?? reflection, surface);
        onSaved(saved);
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
          setSaving(false);
        }
      }
    },
    [onDone, onSaved, reflection, surface],
  );

  if (status === 'initializing') {
    return <ActivityIndicator size="small" color={theme.colors.text} />;
  }

  const reason = status === 'authenticated' ? signIn : 'signed_out';
  if (reason) {
    return (
      <ReflectionSignInCard
        reason={reason}
        messages={{
          signed_out: t('reflectionActions.writeSignIn'),
          scope_required: t('reflectionActions.writeSignInAgain'),
        }}
        onSignedIn={() => setSignIn(null)}
      />
    );
  }

  const {length} = draft.trim();
  return (
    <TextEditForm
      title={t('reflectionActions.editTitle')}
      placeholder={t('reflectionActions.writePlaceholder')}
      original={reflection.body}
      draft={draft}
      onDraftChange={setDraft}
      minLength={MIN_REFLECTION_LENGTH}
      maxLength={MAX_REFLECTION_LENGTH}
      saving={saving}
      onSave={save}
      onDirtyChange={onDirtyChange}
      tall>
      <View style={styles.meta}>
        <Text style={styles.hint}>
          {length < MIN_REFLECTION_LENGTH
            ? t('reflectionActions.writeTooShort')
            : ''}
        </Text>
        <Text style={styles.hint}>
          {t('reflectionActions.characters', {
            current: formatNumber(length),
            max: formatNumber(MAX_REFLECTION_LENGTH),
          })}
        </Text>
      </View>
      <Text style={styles.notice}>{t('reflectionActions.editNotice')}</Text>
    </TextEditForm>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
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
  });
