// @ai-generated
/**
 * Edits one of the reader's own comments, in place of the comments like the
 * report form. It starts with the comment exactly as QuranReflect has it. A
 * failed save keeps the text, and Save can be pressed again (editFailure).
 * The view that opens it keeps the draft too: when the session ends, the
 * sign-in card takes the form's place until the reader is back.
 */
import React, {useCallback, useEffect, useRef, useState} from 'react';
import {useTranslation} from 'react-i18next';
import {
  MAX_COMMENT_LENGTH,
  reflectionInteractions,
  type ReflectionComment,
} from '@/services/reflections/reflectionInteractions';
import {sameAccountSince} from '@/services/reflections/accountSwitch';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showEditFailure} from './editFailure';
import {TextEditForm} from './TextEditForm';

interface EditCommentFormProps {
  comment: ReflectionComment;
  /** What the reader had written before the form was replaced, if anything. */
  initialDraft: string | null;
  onDraftChange: (draft: string) => void;
  /** The saved comment, or null when it must be reloaded. */
  onSaved: (saved: ReflectionComment | null) => void;
  /** Leaves the form: once saved, or by Cancel. */
  onDone: () => void;
  onCancel: () => void;
  /** Whether it holds changes that leaving would throw away. */
  onDirtyChange?: (dirty: boolean) => void;
}

export const EditCommentForm: React.FC<EditCommentFormProps> = ({
  comment,
  initialDraft,
  onDraftChange,
  onSaved,
  onDone,
  onCancel,
  onDirtyChange,
}) => {
  const {t} = useTranslation('sheets');
  const [draft, setDraft] = useState(initialDraft ?? comment.body);
  const [saving, setSaving] = useState(false);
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
  const restoring = useBayaanAuthStore(
    state => state.status === 'initializing',
  );

  const save = useCallback(
    async (text: string) => {
      if (inFlight.current) return;
      const request = {};
      inFlight.current = request;
      const sameAccount = sameAccountSince();
      setSaving(true);
      try {
        const saved = await reflectionInteractions.updateComment(
          comment.id,
          text,
        );
        if (!sameAccount()) return;
        // Saved is saved, even when the form was left meanwhile.
        onSaved(saved);
        if (inFlight.current === request) onDone();
      } catch (error) {
        if (sameAccount() && inFlight.current === request) {
          showEditFailure(error);
        }
      } finally {
        if (inFlight.current === request) {
          inFlight.current = null;
          setSaving(false);
        }
      }
    },
    [comment.id, onDone, onSaved],
  );

  return (
    <TextEditForm
      title={t('reflectionActions.editCommentTitle')}
      placeholder={t('reflectionActions.commentPlaceholder')}
      original={comment.body}
      draft={draft}
      onDraftChange={text => {
        setDraft(text);
        onDraftChange(text);
      }}
      minLength={1}
      maxLength={MAX_COMMENT_LENGTH}
      saving={saving}
      disabled={restoring}
      onSave={save}
      onCancel={onCancel}
      onDirtyChange={onDirtyChange}
    />
  );
};
