// @ai-generated
import type {ReflectionComment} from '@/services/reflections/reflectionInteractions';

const ENTITIES: Record<string, string> = {
  '&amp;': '&',
  '&lt;': '<',
  '&gt;': '>',
  '&quot;': '"',
  '&#39;': "'",
  '&#039;': "'",
  '&nbsp;': ' ',
};

/** The tags the backend looks for (COMMENT_MARKUP); `<name>` is just text. */
const TAGS =
  /<\/?(?:a|b|blockquote|br|code|del|div|em|font|h[1-6]|hr|i|img|li|mark|ol|p|pre|s|small|span|strong|sub|sup|u|ul)(?:\s[^<>]*)?\/?>/gi;

/**
 * A comment as the reader should see it. QuranReflect stores one string and
 * some apps write HTML into it (`<br>`, `&amp;`), which the backend marks as
 * `formatted`: line breaks are kept, other tags dropped, and entities decoded
 * once. Any other comment is shown as it was typed, `<` and `&` included.
 */
export function commentText({
  body,
  formatted,
}: Pick<ReflectionComment, 'body' | 'formatted'>): string {
  if (!formatted) return body;
  return body
    .replace(/<br\s*\/?>(\r?\n)?/gi, '\n')
    .replace(/<\/(?:p|div|li)>/gi, '\n')
    .replace(TAGS, '')
    .replace(
      /&(?:amp|lt|gt|quot|#0?39|nbsp);/g,
      entity => ENTITIES[entity] ?? entity,
    )
    .trim();
}
