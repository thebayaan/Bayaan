// @ai-generated
// Qariah (#920, TECH_DEBT #402, option B): split a qariah display name into the
// name, a trailing Arabic honorific, and an optional "(…)" era note.
//
// The catalog writes a deceased qariah as "Anwar Mansour رحمها الله (~2010s)"
// (Arabic: "<name> رحمها الله (<era>)"). A card that cuts the whole string on
// one line showed a part of the honorific in the wrong order. A card now draws
// the name and the honorific as two texts: only the name cuts. Approved mock:
// planning/ux/920-honorific-name/decision.md.

export interface QariahNameParts {
  /** The name without the honorific and the era note. The full name when there is no honorific. */
  base: string;
  /** The Arabic honorific (for example "رحمها الله"), or '' when there is none. */
  honorific: string;
  /** The era note without its parentheses (for example "~2010s"), or ''. */
  era: string;
}

// Arabic script: the Arabic block, the supplement, and the presentation forms.
const AR = '\\u0600-\\u06FF\\u0750-\\u077F\\uFB50-\\uFDFF\\uFE70-\\uFEFF';

/** A trailing "(…)" note. */
const ERA = /\s*\(([^()]*)\)\s*$/u;

/**
 * An Arabic prayer for the dead at the end of an Arabic name: the root
 * "رحم" with its suffix, then "الله" ("رحمه الله", "رحمها الله"). Written
 * as escapes: the code holds no typed Arabic.
 */
const ARABIC_NAME_HONORIFIC = new RegExp(
  `^(.*\\S)\\s+(\\u0631\\u062D\\u0645[${AR}]*\\s+\\u0627\\u0644\\u0644\\u0647)$`,
  'u',
);

/** A Latin name followed by a run of Arabic script (the honorific). */
const LATIN_NAME_HONORIFIC = new RegExp(
  `^([^${AR}]*[A-Za-z][^${AR}]*?)\\s+([${AR}][${AR}\\s]*)$`,
  'u',
);

const NO_HONORIFIC = (name: string): QariahNameParts => ({
  base: name,
  honorific: '',
  era: '',
});

/**
 * Splits `name`. A name with no honorific comes back whole in `base`, with no
 * era note, so a card draws it exactly as before.
 */
export function splitQariahName(name: string): QariahNameParts {
  if (typeof name !== 'string') return NO_HONORIFIC(name);
  const trimmed = name.trim();
  const eraMatch = ERA.exec(trimmed);
  const era = eraMatch ? eraMatch[1].trim() : '';
  const rest = eraMatch ? trimmed.slice(0, eraMatch.index).trim() : trimmed;

  const match =
    LATIN_NAME_HONORIFIC.exec(rest) ?? ARABIC_NAME_HONORIFIC.exec(rest);
  if (!match) return NO_HONORIFIC(name);
  const base = match[1].trim();
  const honorific = match[2].trim().replace(/\s+/gu, ' ');
  if (!base || !honorific) return NO_HONORIFIC(name);
  return {base, honorific, era};
}
