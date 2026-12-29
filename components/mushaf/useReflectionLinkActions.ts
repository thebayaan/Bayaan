// @ai-generated
/**
 * RFC-018 — the verse row's side of reflectionLinkAction.ts.
 *
 * VoiceOver reads a verse row as one element, so the inline reflection's
 * link and its like, comments and more buttons cannot be reached inside it;
 * the row offers them as custom actions instead, for each ayah card (a
 * merged rewayah row holds a card for each Hafs verse it owns). The row
 * passes `register` to
 * `ReflectionLinkContext.Provider` and spreads the actions onto its
 * Pressable.
 */
import {useCallback, useMemo, useState} from 'react';
import type {AccessibilityActionEvent} from 'react-native';
import {localizeDigits} from '@/i18n/format';
import {
  reflectionActionName,
  type ReflectionLink,
  type RegisterReflectionLink,
} from './reflectionLinkAction';

export interface ReflectionLinkActions {
  register: RegisterReflectionLink;
  /** Undefined while no card offers a link. */
  accessibilityActions: Array<{name: string; label: string}> | undefined;
  onAccessibilityAction: (event: AccessibilityActionEvent) => void;
}

export function useReflectionLinkActions(): ReflectionLinkActions {
  const [links, setLinks] = useState<ReadonlyMap<string, ReflectionLink>>(
    () => new Map(),
  );
  const register = useCallback<RegisterReflectionLink>(link => {
    const name = reflectionActionName(link.kind ?? 'open', link.verseKey);
    setLinks(current => new Map(current).set(name, link));
    return () =>
      setLinks(current => {
        if (current.get(name) !== link) return current;
        const next = new Map(current);
        next.delete(name);
        return next;
      });
  }, []);
  const accessibilityActions = useMemo(() => {
    if (links.size === 0) return undefined;
    // Several cards: name the ayah, so the actions can be told apart.
    const several =
      new Set([...links.values()].map(link => link.verseKey)).size > 1;
    return [...links].map(([name, link]) => ({
      name,
      label: several
        ? `${link.label} (${link.verseKey
            .split(':')
            .map(part => localizeDigits(part))
            .join(':')})`
        : link.label,
    }));
  }, [links]);
  const onAccessibilityAction = useCallback(
    (event: AccessibilityActionEvent) => {
      links.get(event.nativeEvent.actionName)?.open();
    },
    [links],
  );
  return {register, accessibilityActions, onAccessibilityAction};
}
