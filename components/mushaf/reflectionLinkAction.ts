// @ai-generated
/**
 * RFC-018 — the inline reflection's link, offered by its verse row.
 *
 * The reflection card renders inside the verse row's Pressable, and on iOS
 * VoiceOver reads an accessible Pressable as one element, so the card's own
 * "Read on QuranReflect" link cannot be reached by itself. The row provides
 * this context; each card registers its link, and the row offers one custom
 * accessibility action per link next to its tap and long-press (a merged
 * rewayah row, e.g. Warsh 103:1 = Hafs 103:1 + 103:2, holds several cards).
 * The card's like, comments and more buttons are offered the same way.
 */
import {createContext} from 'react';

/** Which of a card's controls an action stands for. */
export type ReflectionActionKind = 'open' | 'like' | 'comments' | 'more';

export interface ReflectionLink {
  /** The card's ayah, e.g. '103:2': one action of a kind per ayah in a row. */
  verseKey: string;
  /** Spoken name of the action, e.g. "Open A Siddiqui's reflection …". */
  label: string;
  open: () => void;
  /** Default 'open': the link to the post. */
  kind?: ReflectionActionKind;
}

/** Registers a link; returns the function that takes it back. */
export type RegisterReflectionLink = (link: ReflectionLink) => () => void;

export const ReflectionLinkContext =
  createContext<RegisterReflectionLink | null>(null);

/** The accessibility action name the row uses for the link of `verseKey`. */
export function openReflectionAction(verseKey: string): string {
  return `openReflection:${verseKey}`;
}

/** The accessibility action name for one control of the card of `verseKey`. */
export function reflectionActionName(
  kind: ReflectionActionKind,
  verseKey: string,
): string {
  return kind === 'open'
    ? openReflectionAction(verseKey)
    : `${kind}Reflection:${verseKey}`;
}
