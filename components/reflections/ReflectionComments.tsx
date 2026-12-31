// @ai-generated
/**
 * A reflection's comments, read and written as the signed-in reader: the
 * reply box on top (clear of the keyboard), then the comments, newest pages
 * on "Show more". Comments by authors the reader blocked are left out.
 * The reader's own comments can be edited and deleted; anyone else's can be
 * reported and its author blocked. The report and edit forms take the place
 * of the list until they are sent or cancelled.
 *
 * Edit is offered only for a comment QuranReflect holds as plain text: one
 * with HTML in it would lose its formatting in a plain text box.
 *
 * Signed out, or with a session that lacks the QuranReflect scopes, it
 * shows the Quran ID sign-in card instead; while the session is still being
 * restored, it waits.
 *
 * A comment is sent through useGuardedWrite: one whose outcome is unknown
 * locks, with "Send again" and "Edit anyway". "Reload comments" shows
 * whether it was posted, and a reload that newly lists it clears the draft.
 * Once its outcome can no longer be told, only the last two are offered.
 *
 * A comment the reader posted stays listed when a page loaded meanwhile
 * does not have it yet. Back steps out of a form first (sheetBack).
 *
 * When another account signs in, the view starts over for it, and answers to
 * what the previous account started are dropped (accountSwitch).
 */
import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {
  ActivityIndicator,
  Alert,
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
  MAX_COMMENT_LENGTH,
  ReflectActionError,
  reflectionInteractions,
  writeMayHaveLanded,
  type ReflectionComment,
} from '@/services/reflections/reflectionInteractions';
import {
  showReflectActionFailure,
  type SignInReason,
} from '@/services/reflections/reflectSignIn';
import {
  sameAccountSince,
  useAccountSwitch,
} from '@/services/reflections/accountSwitch';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useLatestRequest} from '@/hooks/useLatestRequest';
import {qfReflectCommentCreated} from '@/services/analytics/qf/qfReflectEvents';
import {commentText} from './commentText';
import {
  canBlockAuthor,
  isAuthorBlocked,
  useReflectionBlocksStore,
} from '@/store/reflectionBlocksStore';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {confirmBlockAuthor} from './blockAuthor';
import {confirmDelete} from './confirmDelete';
import {confirmDiscardDraft} from './draftGuards';
import {useGuardedWrite} from './useGuardedWrite';
import {useSheetBack} from '@/components/sheets/sheetBack';
import {EditCommentForm} from './EditCommentForm';
import {ReflectionReportForm} from './ReflectionReportForm';
import {ReflectionSignInCard} from './ReflectionSignInCard';

interface ReflectionCommentsProps {
  postId: string;
  /** Whether it holds a draft (a comment, an edit, a report) to lose. */
  onDirtyChange?: (dirty: boolean) => void;
}

type LoadState =
  | {kind: 'loading'}
  | {kind: 'signIn'; reason: SignInReason}
  | {kind: 'error'}
  | {
      kind: 'ready';
      comments: ReflectionComment[];
      page: number;
      pages: number;
    };

/** Where a comment on `postId` is posted, for its Idempotency-Key. */
function commentScope(postId: string): string {
  return `comment:${postId}`;
}

function mergeComments(
  current: ReflectionComment[],
  next: ReflectionComment[],
): ReflectionComment[] {
  const seen = new Set(current.map(comment => comment.id));
  return [...current, ...next.filter(comment => !seen.has(comment.id))];
}

export const ReflectionComments: React.FC<ReflectionCommentsProps> = ({
  postId,
  onDirtyChange,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const status = useBayaanAuthStore(state => state.status);
  const signedIn = status === 'authenticated';
  const restoring = status === 'initializing';
  const accountId = useBayaanAuthStore(state =>
    state.status === 'authenticated'
      ? (state.profile?.accountId ?? null)
      : null,
  );
  const blocked = useReflectionBlocksStore(state => state.blocked);
  const [state, setState] = useState<LoadState>({kind: 'loading'});
  const [attempt, setAttempt] = useState(0);
  const [loadingMore, setLoadingMore] = useState(false);
  const moreRequest = useLatestRequest();
  const [draft, setDraft] = useState('');
  // The comments listed when the text was sent; null when the list had not
  // loaded. Then, or when the sent one was listed by a later send, a reload
  // cannot tell it from an older one with the same text, and the text stays
  // locked on purpose: unlocking it wrongly could post it twice.
  const listedBefore = useRef<ReadonlySet<string> | null>(null);
  /** The text last sent here, unless it was refused or went through. */
  const unsettled = useRef<string | null>(null);
  /**
   * Comments the reader posted here, newest first: a page loaded meanwhile
   * may not have them yet.
   */
  const postedHere = useRef<ReflectionComment[]>([]);
  const stateRef = useRef(state);
  stateRef.current = state;
  const reload = useCallback(() => setAttempt(value => value + 1), []);
  const write = useGuardedWrite<ReflectionComment | null>({
    scope: commentScope(postId),
    messages: {
      title: t('reflectionActions.commentUnconfirmed'),
      maybeSent: t('reflectionActions.commentMaybeSent'),
      stillChecking: t('reflectionActions.commentStillChecking'),
      outcomeUnknown: t('reflectionActions.commentOutcomeUnknown'),
    },
    send: (text, key) => reflectionInteractions.addComment(postId, text, key),
    onSent: (comment, {open}) => {
      // Not when a reload found it posted meanwhile: that cleared the box,
      // and what is in it now is a new text.
      if (open) setDraft('');
      unsettled.current = null;
      if (!comment) {
        reload();
        return;
      }
      qfReflectCommentCreated(comment.id, postId);
      postedHere.current = mergeComments([comment], postedHere.current);
      if (stateRef.current.kind === 'ready') {
        setState(previous =>
          previous.kind === 'ready'
            ? {
                ...previous,
                comments: mergeComments([comment], previous.comments),
              }
            : previous,
        );
      } else if (stateRef.current.kind === 'error') {
        // The list failed to load: load it again, with this comment on top
        // (postedHere), instead of a list of just this one.
        reload();
      }
      // While loading, the page on its way adds it (postedHere).
    },
    onFailed: error => {
      // Refused, and no earlier try may have been posted.
      if (unconfirmedText.current === null) unsettled.current = null;
      showReflectActionFailure(error, t('reflectionActions.commentFailed'));
    },
  });
  const {sending, unconfirmed, confirmPosted, forgetPosted} = write;
  const locked = unconfirmed !== null;
  const unconfirmedText = useRef<string | null>(null);
  unconfirmedText.current = unconfirmed?.text ?? null;
  /** The form open in place of the comments, and the comment it is about. */
  const [form, setForm] = useState<{
    kind: 'report' | 'edit';
    comment: ReflectionComment;
  } | null>(null);
  const [formDirty, setFormDirty] = useState(false);
  /** The text of the edit form, kept while the sign-in card replaces it. */
  const editDraft = useRef<string | null>(null);
  const closeForm = useCallback(() => {
    editDraft.current = null;
    setForm(null);
    setFormDirty(false);
  }, []);
  // Asks first when it would throw away what the reader wrote in it.
  const leaveForm = useCallback(() => {
    if (formDirty) confirmDiscardDraft(closeForm);
    else closeForm();
  }, [closeForm, formDirty]);
  // Another account signing in here: what the previous one posted is not
  // this reader's own, and what it wrote is not theirs to send. Signing in
  // again as the same account keeps both.
  useAccountSwitch(() => {
    moreRequest.drop();
    setLoadingMore(false);
    postedHere.current = [];
    setDraft('');
    closeForm();
  });
  // The sign-in card replaces the form. Only an edit with changes waits
  // behind it (editDraft): a report's note is gone with its form.
  const needsSignIn = state.kind === 'signIn';
  const formWaits = form?.kind === 'edit' && formDirty;
  useEffect(() => {
    if (needsSignIn && !formWaits) closeForm();
  }, [closeForm, formWaits, needsSignIn]);
  // Back from a form returns to the comments.
  useSheetBack(() => {
    if (!form) return false;
    leaveForm();
    return true;
  });
  const dirty = draft.trim().length > 0 || (form !== null && formDirty);
  useEffect(() => {
    onDirtyChange?.(dirty);
  }, [dirty, onDirtyChange]);

  const signInMessages = useMemo(
    () => ({
      signed_out: t('reflectionActions.commentsSignIn'),
      scope_required: t('reflectionActions.commentsSignInAgain'),
    }),
    [t],
  );

  const failure = useCallback((error: unknown): LoadState => {
    if (error instanceof ReflectActionError && error.needsSignIn) {
      return {kind: 'signIn', reason: error.code as SignInReason};
    }
    return {kind: 'error'};
  }, []);

  useEffect(() => {
    setLoadingMore(false); // The cleanup below dropped its request.
    if (restoring) {
      setState({kind: 'loading'});
      return;
    }
    if (!signedIn) {
      setState({kind: 'signIn', reason: 'signed_out'});
      return;
    }
    let current = true;
    setState({kind: 'loading'});
    reflectionInteractions.listComments(postId, 1).then(
      result => {
        if (!current) return;
        setState({
          kind: 'ready',
          ...result,
          comments: mergeComments(postedHere.current, result.comments),
        });
        // The comment whose outcome was unknown is there, and was not when it
        // was sent: it was posted.
        const pending = unconfirmedText.current;
        const before = listedBefore.current;
        if (
          pending !== null &&
          before !== null &&
          result.comments.some(
            item =>
              item.isOwn &&
              item.body.trim() === pending &&
              !before.has(item.id),
          )
        ) {
          confirmPosted();
          unsettled.current = null;
          setDraft('');
        }
      },
      error => {
        if (current) setState(failure(error));
      },
    );
    return () => {
      current = false;
      // A page asked for before this reload is not the next one of the list
      // it loads, and one that fails after the view closed tells nobody.
      moreRequest.drop();
    };
  }, [
    postId,
    signedIn,
    restoring,
    accountId,
    attempt,
    failure,
    confirmPosted,
    moreRequest,
  ]);

  const loadMore = useCallback(() => {
    if (state.kind !== 'ready' || loadingMore) return;
    const isLatest = moreRequest.start();
    setLoadingMore(true);
    reflectionInteractions
      .listComments(postId, state.page + 1)
      .then(
        result => {
          if (!isLatest()) return;
          setState(previous =>
            previous.kind === 'ready'
              ? {
                  kind: 'ready',
                  comments: mergeComments(previous.comments, result.comments),
                  page: result.page,
                  pages: result.pages,
                }
              : previous,
          );
        },
        error => {
          if (!isLatest()) return;
          showReflectActionFailure(
            error,
            t('reflectionActions.commentsLoadFailed'),
          );
        },
      )
      .finally(() => {
        if (!isLatest()) return;
        moreRequest.drop();
        setLoadingMore(false);
      });
  }, [loadingMore, moreRequest, postId, state, t]);

  const body = draft.trim();
  const canSend =
    body.length > 0 &&
    body.length <= MAX_COMMENT_LENGTH &&
    !sending &&
    !restoring &&
    // A reload may be about to show that the text was posted.
    !(unconfirmed && (unconfirmed.final || state.kind === 'loading'));

  const send = () => {
    if (!canSend) return undefined;
    if (!locked) {
      // Sent before and not settled: that send may be in the list by now.
      if (unsettled.current !== body) {
        listedBefore.current =
          state.kind === 'ready'
            ? new Set(state.comments.map(item => item.id))
            : null;
      }
      unsettled.current = body;
    }
    return write.send(body);
  };

  /** The text of a comment deleted or rewritten here can be posted anew. */
  const forgetPostedComment = useCallback(
    ({id, body: text}: ReflectionComment) =>
      forgetPosted(text.trim(), listedBefore.current?.has(id) ?? false),
    [forgetPosted],
  );

  const remove = useCallback(
    (comment: ReflectionComment) =>
      confirmDelete({
        title: t('reflectionActions.deleteCommentTitle'),
        failedTitle: t('reflectionActions.deleteFailed'),
        send: () => reflectionInteractions.deleteComment(comment.id),
        onDeleted: sameReader => {
          if (sameReader) forgetPostedComment(comment);
          postedHere.current = postedHere.current.filter(
            item => item.id !== comment.id,
          );
          setState(previous =>
            previous.kind === 'ready'
              ? {
                  ...previous,
                  comments: previous.comments.filter(
                    item => item.id !== comment.id,
                  ),
                }
              : previous,
          );
        },
      }),
    [forgetPostedComment, t],
  );

  /** `saved` is what QuranReflect holds now, or null when unread. */
  const showEdited = useCallback(
    (before: ReflectionComment, saved: ReflectionComment | null) => {
      // No comment has the old text any more: it can be posted anew.
      forgetPostedComment(before);
      if (!saved) {
        postedHere.current = postedHere.current.filter(
          item => item.id !== before.id,
        );
        reload();
        return;
      }
      const replace = (items: ReflectionComment[]) =>
        items.map(item => (item.id === before.id ? saved : item));
      postedHere.current = replace(postedHere.current);
      setState(previous =>
        previous.kind === 'ready'
          ? {...previous, comments: replace(previous.comments)}
          : previous,
      );
    },
    [forgetPostedComment, reload],
  );

  const openCommentMenu = useCallback(
    (comment: ReflectionComment) => {
      if (comment.isOwn) {
        remove(comment);
        return;
      }
      const author = {
        key: comment.author.key,
        handle: comment.author.handle,
        name: comment.author.name,
      };
      // At most three buttons, as Android shows no more.
      const buttons: Parameters<typeof Alert.alert>[2] = [
        {
          text: t('reflectionActions.report'),
          onPress: () => setForm({kind: 'report', comment}),
        },
      ];
      if (canBlockAuthor(author)) {
        buttons.push({
          text: t('reflectionActions.block', {name: author.name}),
          style: 'destructive',
          onPress: () => {
            confirmBlockAuthor(author).catch(() => undefined);
          },
        });
      }
      buttons.push({text: t('common:actions.cancel'), style: 'cancel'});
      Alert.alert(author.name, undefined, buttons, {cancelable: true});
    },
    [remove, t],
  );

  if (state.kind === 'signIn') {
    return (
      <ReflectionSignInCard
        reason={state.reason}
        messages={signInMessages}
        onSignedIn={reload}
      />
    );
  }

  if (form?.kind === 'report') {
    return (
      <ReflectionReportForm
        postId={postId}
        commentId={form.comment.id}
        onDone={closeForm}
        onCancel={closeForm}
        onDirtyChange={setFormDirty}
      />
    );
  }

  if (form) {
    return (
      <EditCommentForm
        comment={form.comment}
        initialDraft={editDraft.current}
        onDraftChange={text => {
          editDraft.current = text;
        }}
        onSaved={saved => showEdited(form.comment, saved)}
        onDone={closeForm}
        onCancel={leaveForm}
        onDirtyChange={setFormDirty}
      />
    );
  }

  const visible =
    state.kind === 'ready'
      ? state.comments.filter(
          comment => comment.isOwn || !isAuthorBlocked(blocked, comment.author),
        )
      : [];

  return (
    <View style={styles.container}>
      <View style={styles.composer}>
        <TextInput
          style={styles.input}
          value={draft}
          onChangeText={setDraft}
          placeholder={t('reflectionActions.commentPlaceholder')}
          placeholderTextColor={theme.colors.textSecondary}
          multiline
          maxLength={MAX_COMMENT_LENGTH}
          textAlignVertical="top"
          editable={!sending && !locked}
        />
        {!unconfirmed?.final && (
          <Pressable
            accessibilityRole="button"
            accessibilityState={{disabled: !canSend}}
            disabled={!canSend}
            onPress={send}
            style={({pressed}) => [
              styles.sendButton,
              !canSend && styles.sendButtonDisabled,
              pressed && styles.pressed,
            ]}>
            {sending ? (
              <ActivityIndicator size="small" color={theme.colors.background} />
            ) : (
              <Text style={styles.sendText}>
                {t(
                  locked
                    ? 'reflectionActions.sendAgain'
                    : 'reflectionActions.send',
                )}
              </Text>
            )}
          </Pressable>
        )}
        {unconfirmed && (
          <>
            <Text style={styles.muted} accessibilityLiveRegion="polite">
              {t(
                unconfirmed.final
                  ? 'reflectionActions.commentOutcomeUnknown'
                  : 'reflectionActions.commentMaybeSent',
              )}
            </Text>
            <View style={styles.lockedActions}>
              <Pressable
                accessibilityRole="button"
                disabled={sending}
                onPress={reload}
                hitSlop={moderateScale(8)}
                style={({pressed}) => pressed && styles.pressed}>
                <Text style={styles.retryText}>
                  {t('reflectionActions.reloadComments')}
                </Text>
              </Pressable>
              <Pressable
                accessibilityRole="button"
                disabled={sending}
                onPress={write.editAnyway}
                hitSlop={moderateScale(8)}
                style={({pressed}) => pressed && styles.pressed}>
                <Text style={styles.retryText}>
                  {t('reflectionActions.editAnyway')}
                </Text>
              </Pressable>
            </View>
          </>
        )}
      </View>

      {state.kind === 'loading' ? (
        <View style={styles.centered}>
          <ActivityIndicator size="small" color={theme.colors.text} />
        </View>
      ) : state.kind === 'error' ? (
        <View style={styles.centered}>
          <Text style={styles.muted}>
            {t('reflectionActions.commentsLoadFailed')}
          </Text>
          <Pressable
            accessibilityRole="button"
            onPress={reload}
            hitSlop={8}
            style={({pressed}) => [styles.retry, pressed && styles.pressed]}>
            <Text style={styles.retryText}>{t('common:actions.tryAgain')}</Text>
          </Pressable>
        </View>
      ) : visible.length === 0 &&
        // Blocked authors can fill a whole page: offer the next one.
        (state.kind !== 'ready' || state.page >= state.pages) ? (
        <View style={styles.centered}>
          <Text style={styles.muted}>
            {t('reflectionActions.commentsEmpty')}
          </Text>
        </View>
      ) : (
        <View style={styles.list}>
          {visible.map(comment => (
            <View key={comment.id} style={styles.comment}>
              <View style={styles.commentHeader}>
                <Text style={styles.author} numberOfLines={1}>
                  {comment.author.name}
                </Text>
                {comment.author.verified && (
                  <Feather
                    name="check-circle"
                    size={moderateScale(11)}
                    color={Color(theme.colors.text).alpha(0.6).toString()}
                  />
                )}
                <View style={styles.commentMenu}>
                  {comment.isOwn && comment.formatted === false && (
                    <Pressable
                      accessibilityRole="button"
                      accessibilityLabel={t('common:actions.edit')}
                      hitSlop={moderateScale(8)}
                      onPress={() => setForm({kind: 'edit', comment})}
                      style={({pressed}) => pressed && styles.pressed}>
                      <Feather
                        name="edit-2"
                        size={moderateScale(13)}
                        color={Color(theme.colors.text).alpha(0.5).toString()}
                      />
                    </Pressable>
                  )}
                  <Pressable
                    accessibilityRole="button"
                    accessibilityLabel={
                      comment.isOwn
                        ? t('common:actions.delete')
                        : t('reflectionActions.commentActions')
                    }
                    hitSlop={moderateScale(8)}
                    onPress={() => openCommentMenu(comment)}
                    style={({pressed}) => pressed && styles.pressed}>
                    <Feather
                      name={comment.isOwn ? 'trash-2' : 'more-horizontal'}
                      size={moderateScale(13)}
                      color={Color(theme.colors.text).alpha(0.5).toString()}
                    />
                  </Pressable>
                </View>
              </View>
              <Text style={styles.commentBody}>{commentText(comment)}</Text>
            </View>
          ))}
          {state.kind === 'ready' && state.page < state.pages && (
            <Pressable
              accessibilityRole="button"
              onPress={loadMore}
              disabled={loadingMore}
              style={({pressed}) => [styles.retry, pressed && styles.pressed]}>
              {loadingMore ? (
                <ActivityIndicator size="small" color={theme.colors.text} />
              ) : (
                <Text style={styles.retryText}>
                  {t('reflectionActions.loadMore')}
                </Text>
              )}
            </Pressable>
          )}
        </View>
      )}
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      gap: verticalScale(14),
    },
    composer: {
      gap: verticalScale(8),
    },
    input: {
      minHeight: verticalScale(64),
      maxHeight: verticalScale(160),
      padding: moderateScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
    },
    sendButton: {
      alignSelf: 'flex-end',
      minWidth: moderateScale(72),
      alignItems: 'center',
      paddingHorizontal: moderateScale(16),
      paddingVertical: verticalScale(8),
      borderRadius: moderateScale(10),
      backgroundColor: theme.colors.text,
    },
    sendButtonDisabled: {
      opacity: 0.35,
    },
    sendText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    pressed: {
      opacity: 0.7,
    },
    centered: {
      paddingVertical: verticalScale(24),
      alignItems: 'center',
      gap: verticalScale(10),
    },
    muted: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    retry: {
      alignSelf: 'center',
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(6),
      borderRadius: moderateScale(8),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    retryText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    list: {
      gap: moderateScale(8),
    },
    comment: {
      paddingVertical: moderateScale(10),
      paddingHorizontal: moderateScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    commentHeader: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(5),
      marginBottom: verticalScale(4),
    },
    author: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      flexShrink: 1,
    },
    commentMenu: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(18),
      marginStart: 'auto',
    },
    lockedActions: {
      flexDirection: 'row',
      justifyContent: 'flex-end',
      gap: moderateScale(18),
      paddingVertical: verticalScale(4),
    },
    commentBody: {
      fontSize: moderateScale(13.5),
      lineHeight: moderateScale(20),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
    },
  });
