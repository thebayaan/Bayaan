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
export interface CommunityReflectionsRequestOptions {
  /**
   * The reader asked for these reflections (opened the popup, pressed
   * Retry): skip any backoff the provider applies after failures to the
   * passive inline fetches, and ask again.
   */
  refresh?: boolean;
}

/**
 * Optional hints a provider may put on the error it rejects with. Callers
 * read both defensively: a provider that sets neither behaves as before.
 */
export interface CommunityReflectionsFailure extends Error {
  /** Asking again this session will not help (e.g. the service refused us). */
  final?: boolean;
  /** Milliseconds until asking again (without `refresh`) can succeed. */
  retryInMs?: number;
}

/** The hints on a provider's rejection, if it set any. */
export function reflectionsFailureHints(cause: unknown): {
  final: boolean;
  retryInMs: number | null;
} {
  const failure =
    typeof cause === 'object' && cause !== null
      ? (cause as Partial<CommunityReflectionsFailure>)
      : {};
  return {
    final: failure.final === true,
    retryInMs:
      typeof failure.retryInMs === 'number' && failure.retryInMs >= 0
        ? failure.retryInMs
        : null,
  };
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
export type CommunityReflectionsProvider = (
  surahNumber: number,
  ayahNumber: number,
  locale?: string,
  options?: CommunityReflectionsRequestOptions, // @ai
) => Promise<CommunityReflection[]>;
