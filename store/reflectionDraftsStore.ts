// @ai-generated
/**
 * Reflections the reader started and has not posted, saved on this device so
 * a killed app keeps them (device-only in docs/architecture/sync-registry.md).
 * One draft per account and verse: another account on the same phone never
 * sees it, and the same account finds it again, also after signing out and
 * in. It goes once the reflection is posted or the reader discards it. The
 * text is the reader's own and unpublished: it is only ever sent to
 * QuranReflect when they post it, never to analytics or logs.
 *
 * `sent` marks a text that is on its way or whose answer never came. It is
 * saved before the text is sent, so when the app is killed in between, the
 * draft opens as one that may be posted already, with the Idempotency-Key
 * it was sent with, and cannot be posted twice. When the reader edits such a
 * text anyway, `earlier` keeps it with its key: typed the same again, it
 * still goes with that key, also when the draft was emptied or another text
 * was posted meanwhile.
 */
import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {persistStorage} from '@/utils/storage';

/** Older drafts of an account go first. A draft is at most 10,000 letters. */
export const MAX_DRAFTS_PER_ACCOUNT = 20;

export interface SentDraft {
  /** The Idempotency-Key it was first sent with. */
  key: string;
  /** When it was first sent, epoch ms. */
  at: number;
  /** The backend can no longer tell whether it was posted. */
  final?: boolean;
}

export interface ReflectionDraft {
  text: string;
  /** Epoch ms. */
  updatedAt: number;
  sent?: SentDraft;
  /** The text last sent that may be posted, from before it was edited. */
  earlier?: EarlierText;
}

export interface EarlierText {
  text: string;
  key: string;
  at: number;
  /** Its key can no longer tell: the reader is asked before it goes again. */
  doubt?: boolean;
}

type DraftsByVerse = Record<string, ReflectionDraft>;

interface ReflectionDraftsState {
  /** By account id, then by Hafs verse key ("2:255"). */
  drafts: Record<string, DraftsByVerse>;
  /**
   * What the reader typed; an empty text removes the draft, except for what
   * is known about a text sent earlier. A text that was
   * sent is not typed over: `unlock` it first.
   */
  write: (accountId: string, verseKey: string, text: string) => void;
  /**
   * The reader edits a text that may be posted. `final`: even the same text
   * is a new post from now on.
   */
  unlock: (
    accountId: string,
    verseKey: string,
    sent: {text: string; final: boolean},
  ) => void;
  /** `sent`: null once it is known not to be posted. */
  markSent: (
    accountId: string,
    verseKey: string,
    sent: SentDraft | null,
  ) => void;
  remove: (accountId: string, verseKey: string) => void;
  /** The reader is asked before the text sent earlier goes out again. */
  doubtEarlier: (accountId: string, verseKey: string) => void;
  /** The text sent before the draft was edited is a new one again. */
  forgetEarlier: (accountId: string, verseKey: string) => void;
  /** The draft was posted. Another text sent earlier is still remembered. */
  removePosted: (accountId: string, verseKey: string) => void;
}

function without(drafts: DraftsByVerse, verseKey: string): DraftsByVerse {
  const {[verseKey]: _removed, ...rest} = drafts;
  return rest;
}

/**
 * What was typed before the saved draft was read replaces it, but not what is
 * known about a text of it that may be posted.
 */
function withSaved(
  typed: ReflectionDraft,
  saved: ReflectionDraft | undefined,
): ReflectionDraft {
  if (!saved || typed.earlier) return typed;
  const {sent} = saved;
  const earlier: EarlierText | undefined = sent
    ? {
        text: saved.text.trim(),
        key: sent.key,
        at: sent.at,
        ...(sent.final ? {doubt: true} : {}),
      }
    : saved.earlier;
  return earlier ? {...typed, earlier} : typed;
}

/**
 * The newest drafts, up to the limit. Those without a text only remember one
 * sent earlier and are counted apart, so neither kind costs the other.
 */
function capped(drafts: DraftsByVerse): DraftsByVerse {
  const entries = Object.entries(drafts);
  if (entries.length <= MAX_DRAFTS_PER_ACCOUNT) return drafts;
  entries.sort(([, a], [, b]) => b.updatedAt - a.updatedAt);
  const newest = (withText: boolean) =>
    entries
      .filter(([, draft]) => (draft.text !== '') === withText)
      .slice(0, MAX_DRAFTS_PER_ACCOUNT);
  return Object.fromEntries([...newest(true), ...newest(false)]);
}

export const useReflectionDraftsStore = create<ReflectionDraftsState>()(
  persist(
    set => {
      const update = (
        accountId: string,
        change: (drafts: DraftsByVerse) => DraftsByVerse,
      ) =>
        set(state => {
          const current = state.drafts[accountId] ?? {};
          const next = change(current);
          if (next === current) return state;
          const {[accountId]: _replaced, ...others} = state.drafts;
          return {
            drafts:
              Object.keys(next).length > 0
                ? {...others, [accountId]: next}
                : others,
          };
        });
      return {
        drafts: {},
        write: (accountId, verseKey, text) =>
          update(accountId, drafts => {
            const draft = drafts[verseKey];
            // A keyboard can still commit a word after Post was pressed.
            if (draft?.sent) return drafts;
            return text === '' && !draft?.earlier
              ? without(drafts, verseKey)
              : capped({
                  ...drafts,
                  [verseKey]: {...draft, text, updatedAt: Date.now()},
                });
          }),
        unlock: (accountId, verseKey, {text, final}) =>
          update(accountId, drafts => {
            const sent = drafts[verseKey]?.sent;
            return capped({
              ...drafts,
              [verseKey]: {
                text,
                updatedAt: Date.now(),
                ...(sent && !final
                  ? {earlier: {text, key: sent.key, at: sent.at}}
                  : {}),
              },
            });
          }),
        markSent: (accountId, verseKey, sent) =>
          update(accountId, drafts => {
            const draft = drafts[verseKey];
            if (!draft) return drafts;
            const {sent: _replaced, ...unsent} = draft;
            return {...drafts, [verseKey]: sent ? {...unsent, sent} : unsent};
          }),
        doubtEarlier: (accountId, verseKey) =>
          update(accountId, drafts => {
            const draft = drafts[verseKey];
            if (!draft?.earlier) return drafts;
            const earlier = {...draft.earlier, doubt: true};
            return {...drafts, [verseKey]: {...draft, earlier}};
          }),
        forgetEarlier: (accountId, verseKey) =>
          update(accountId, drafts => {
            const draft = drafts[verseKey];
            if (!draft?.earlier) return drafts;
            const {earlier: _forgotten, ...rest} = draft;
            return rest.text === ''
              ? without(drafts, verseKey)
              : {...drafts, [verseKey]: rest};
          }),
        removePosted: (accountId, verseKey) =>
          update(accountId, drafts => {
            const draft = drafts[verseKey];
            if (!draft) return drafts;
            const {earlier, updatedAt} = draft;
            return earlier && earlier.text !== draft.text.trim()
              ? {...drafts, [verseKey]: {text: '', updatedAt, earlier}}
              : without(drafts, verseKey);
          }),
        remove: (accountId, verseKey) =>
          update(accountId, drafts =>
            verseKey in drafts ? without(drafts, verseKey) : drafts,
          ),
      };
    },
    {
      name: 'reflection-drafts-store',
      version: 1,
      storage: persistStorage(),
      partialize: state => ({drafts: state.drafts}),
      // The saved drafts can be read late (services/rehydrateOnForeground):
      // what was typed meanwhile is newer than the saved draft of its verse.
      merge: (persisted, current) => {
        const saved =
          (persisted as Partial<ReflectionDraftsState> | undefined)?.drafts ??
          {};
        const drafts = {...saved};
        for (const [accountId, typed] of Object.entries(current.drafts)) {
          const own = {...saved[accountId]};
          for (const [verseKey, draft] of Object.entries(typed)) {
            own[verseKey] = withSaved(draft, own[verseKey]);
          }
          drafts[accountId] = capped(own);
        }
        return {...current, drafts};
      },
    },
  ),
);
