// @ai-generated
/**
 * Edits one of the reader's own comments, in place of the comments like the
 * report form. It starts with the comment exactly as QuranReflect has it. A
 * failed save keeps the text, and Save can be pressed again (editFailure).
 * The view that opens it keeps the draft too: when the session ends, the
 * sign-in card takes the form's place until the reader is back.
 */
import React, {useState} from 'react';
import {useTranslation} from 'react-i18next';
import {
  MAX_COMMENT_LENGTH,
  reflectionInteractions,
  type ReflectionComment,
} from '@/services/reflections/reflectionInteractions';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showEditFailure} from './editFailure';
import {TextEditForm} from './TextEditForm';
import {useGuardedWrite} from './useGuardedWrite';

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
  const write = useGuardedWrite<ReflectionComment | null>({
    send: text => reflectionInteractions.updateComment(comment.id, text),
    // Saved is saved, even when the form was left meanwhile.
    onSent: (saved, {open}) => {
      onSaved(saved);
      if (open) onDone();
    },
    onFailed: (error, {open}) => {
      if (open) showEditFailure(error);
    },
  });
  const restoring = useBayaanAuthStore(
    state => state.status === 'initializing',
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
      saving={write.sending}
      disabled={restoring}
      onSave={write.send}
      onCancel={onCancel}
      onDirtyChange={onDirtyChange}
    />
  );
};
