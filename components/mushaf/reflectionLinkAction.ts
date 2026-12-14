// @ai-generated
/**
 * RFC-018 — the inline reflection's link, offered by its verse row.
 *
 * The reflection card renders inside the verse row's Pressable, and on iOS
 * VoiceOver reads an accessible Pressable as one element, so the card's own
 * "Read on QuranReflect" link cannot be reached by itself. The row provides
 * this context; the card registers its link, and the row offers it as a
 * custom accessibility action next to its tap and long-press.
 */
import {createContext} from 'react';

export interface ReflectionLink {
  /** Spoken name of the action, e.g. "Open A Siddiqui's reflection …". */
  label: string;
  open: () => void;
}

/** Registers a link; returns the function that takes it back. */
export type RegisterReflectionLink = (link: ReflectionLink) => () => void;

export const ReflectionLinkContext =
  createContext<RegisterReflectionLink | null>(null);

/** The accessibility action name the row uses for the link. */
export const OPEN_REFLECTION_ACTION = 'openReflection';
