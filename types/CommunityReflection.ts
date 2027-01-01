/**
 * RFC-018 — community-reflections provider contract.
 *
 * A `CommunityReflectionsProvider` resolves community-authored reflections
 * for one ayah. Bayaan supplies a QuranReflect provider
 * (`services/reflections/quranReflectProvider.ts`); a fork supplies its own,
 * or none, which turns the whole community-reflections surface off, without
 * forking the hot verse-render path.
 *
 * The provider owns filtering/sorting (verified-only, popular-sorted, top-N,
 * language-filtered) and its own caching — the consuming component may call it
 * freely. It throws/rejects on network or auth/scope errors; the consumer
 * renders an empty/error state silently.
 *
 * See docs/rfcs/018-community-reflections-provider.md.
 */
export interface CommunityReflection {
  /** Stable id of the reflection on the source platform. */
  id: string;
  author: {
    // @ai-start
    /**
     * An opaque, stable string per author, when the provider sends one (not
     * the platform's user id). Blocking matches on it first, since a
     * username can change.
     */
    key?: string;
    // @ai-end
    name: string;
    handle: string;
    verified: boolean;
  };
  body: string;
  likesCount: number;
  commentsCount: number;
  /** ISO-8601 publish timestamp. */
  publishedAt: string;
  /** Canonical permalink to the reflection on the source platform. */
  url: string;
  /** BCP-47-ish language tag of the reflection body, e.g. 'en', 'ar'. */
  language: string;
  // @ai-start
  /**
   * What kind of post it is. A lesson is shown with a "Lesson" label.
   * Absent means a reflection, so providers that do not set it are
   * unaffected.
   */
  type?: CommunityReflectionType;
  // @ai-end
}

export type CommunityReflectionType = 'reflection' | 'lesson'; // @ai

// @ai-start
/** One page of an ayah's posts of one type. */
export interface CommunityReflectionsPage {
  reflections: CommunityReflection[];
  /** Whether a later page can hold more. */
  more: boolean;
  /** The language the posts are in: later pages are asked for in it. */
  language?: string;
}

export interface CommunityReflectionsRequestOptions {
  /**
   * The reader asked for these reflections (opened the popup, pressed
   * Retry): skip any pause the provider applies after failures to the
   * passive inline fetches, and ask again.
   */
  refresh?: boolean;
  /**
   * A passive caller (the inline card) aborts this when it no longer needs
   * the answer (it unmounted or left the screen). A provider may then drop
   * the request if it has not started; the call may reject.
   */
  signal?: AbortSignal;
}

/**
 * An optional hint a provider may put on the error it rejects with. Callers
 * read it defensively: a provider that does not set it behaves as before.
 */
export interface CommunityReflectionsFailure extends Error {
  /** Asking again this session will not help (e.g. the service refused us). */
  final?: boolean;
  /**
   * The provider is pausing requests after a failure: this resolves when
   * the pause ends, and a caller still showing the ayah may ask again then.
   */
  resumed?: Promise<void>;
}

/** Whether a provider's rejection says asking again cannot help. */
export function isFinalReflectionsFailure(cause: unknown): boolean {
  return (
    typeof cause === 'object' &&
    cause !== null &&
    (cause as Partial<CommunityReflectionsFailure>).final === true
  );
}

/** When a rejected caller may ask again, if the provider said. */
export function reflectionsResumeSignal(cause: unknown): Promise<void> | null {
  if (typeof cause !== 'object' || cause === null) return null;
  const {resumed} = cause as Partial<CommunityReflectionsFailure>;
  return resumed instanceof Promise ? resumed : null;
}
// @ai-end

/**
 * Fetches reflections for a single ayah.
 *
 * @param surahNumber 1-based surah number.
 * @param ayahNumber  1-based ayah number within the surah.
 * @param locale      User's translation preference (e.g. 'en', 'ar'); the
 *                    provider may combine `${locale},en` to surface English
 *                    fallbacks. Undefined → provider's own default.
 * @param options     See `CommunityReflectionsRequestOptions`.
 * @returns Possibly-empty array of reflections. Rejects on network/scope error.
 */
export type CommunityReflectionsProvider = ((
  surahNumber: number,
  ayahNumber: number,
  locale?: string,
  options?: CommunityReflectionsRequestOptions, // @ai
) => Promise<CommunityReflection[]>) & {
  // @ai-start
  /**
   * The reflections are QuranReflect posts that Bayaan's backend can like,
   * comment on, report and write as the signed-in reader. Only Bayaan's
   * QuranReflect provider sets it; a fork's provider leaves it unset, and
   * its reflections are shown without those actions.
   */
  readonly quranReflectActions?: boolean;
  /**
   * An ayah's posts of one type, page by page (from 1). With it the popup
   * shows reflections and lessons in two tabs; without it (a fork's
   * provider), it shows the one list the provider returns.
   */
  readonly listByType?: (
    surahNumber: number,
    ayahNumber: number,
    type: CommunityReflectionType,
    page: number,
    locale?: string,
    options?: CommunityReflectionsRequestOptions,
  ) => Promise<CommunityReflectionsPage>;
  // @ai-end
};
