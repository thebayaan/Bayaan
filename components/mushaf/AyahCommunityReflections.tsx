/**
 * RFC-018 — inline community-reflections slot.
 *
 * This upstream component is the mount-site wrapper for the
 * `branding.ayahCommunityReflectionsComponent` render slot. `VerseItem`
 * mounts it unconditionally under the Arabic line. Bayaan wires its
 * QuranReflect card; a fork wires its own or none.
 *
 * It honors the three hot-path requirements from the RFC review:
 *
 *  1. Provider<->component coupling: this wrapper does NOT fetch. The slot
 *     component owns the provider call (`branding.communityReflectionsProvider`)
 *     and its caching, so there's no double-fetch — the wrapper only decides
 *     whether to mount and passes `{surahNumber, ayahNumber, isVisible}`.
 *  2. Toggle gate: renders nothing unless the user's
 *     `MushafSettingsStore.showCommunityReflections` is on AND a provider is
 *     wired. With the toggle off (the default) a verse row pays one store
 *     subscription and nothing else: the visibility subscription lives in a
 *     child that mounts only while the toggle is on. Subscribing here keeps
 *     `VerseItem`'s memo deps lean.
 *  3. Recycling safety: the fork's slot does per-ayah I/O on a recycling
 *     FlashList, so it's wrapped in a SILENT error boundary — a provider/render
 *     throw renders nothing instead of crashing the row or showing an error
 *     card per ayah.
 *
 * See docs/rfcs/018-community-reflections-provider.md.
 */

import React, {Component, type ErrorInfo, type ReactNode} from 'react';
import branding from '@/config/branding';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useRowVisible} from './reflectionsVisibility'; // @ai

interface AyahCommunityReflectionsProps {
  surahNumber: number;
  ayahNumber: number;
  // @ai-start
  /**
   * The list row holding this ayah (`verse.verse_key`), for the list's
   * visibility (see reflectionsVisibility.ts). Defaults to "S:A".
   */
  rowKey?: string;
  // @ai-end
}

interface SilentBoundaryState {
  hasError: boolean;
}

/**
 * Per-ayah silent error boundary. Unlike the app-level `ErrorBoundary`
 * (which renders a visible "there was an error" view), a failure inside a
 * recycling verse row must render NOTHING — a visible error card on a single
 * ayah would be worse than the bug it guards. Resets `hasError` when the
 * ayah it wraps changes so a recycled cell isn't stuck in the error state.
 */
class SilentReflectionsBoundary extends Component<
  {verseKey: string; children: ReactNode},
  SilentBoundaryState
> {
  public state: SilentBoundaryState = {hasError: false};

  public static getDerivedStateFromError(): SilentBoundaryState {
    return {hasError: true};
  }

  public componentDidUpdate(prevProps: {verseKey: string}) {
    if (prevProps.verseKey !== this.props.verseKey && this.state.hasError) {
      this.setState({hasError: false});
    }
  }

  public componentDidCatch(error: Error, info: ErrorInfo) {
    if (__DEV__) {
      console.warn(
        '[AyahCommunityReflections] slot threw, rendering nothing:',
        error,
        info,
      );
    }
  }

  public render() {
    if (this.state.hasError) return null;
    return this.props.children;
  }
}

export function AyahCommunityReflections({
  surahNumber,
  ayahNumber,
  rowKey, // @ai
}: AyahCommunityReflectionsProps) {
  // Plain values (config/branding.js resolves them on first read), and NO
  // hook: without both the render slot and the provider this returns before
  // any Zustand subscription, so a fork that ships neither pays nothing per
  // render. Rules-of-hooks forbids the toggle hook after this gate in-place,
  // so it lives in the inner component below.
  if (!branding.ayahCommunityReflectionsComponent) return null;
  if (!branding.communityReflectionsProvider) return null;

  return (
    <AyahCommunityReflectionsToggleGate
      surahNumber={surahNumber}
      ayahNumber={ayahNumber}
      rowKey={rowKey} // @ai
    />
  );
}

AyahCommunityReflections.displayName = 'AyahCommunityReflections';

/**
 * Reached only when the render slot and the provider are both wired: it
 * subscribes to the toggle alone, and mounts the slot (and its visibility
 * subscription) only while the toggle is on.
 */
function AyahCommunityReflectionsToggleGate(
  props: AyahCommunityReflectionsProps,
) {
  const showCommunityReflections = useMushafSettingsStore(
    s => s.showCommunityReflections,
  );
  if (!showCommunityReflections) return null;
  return <AyahCommunityReflectionsSlot {...props} />;
}

/** The toggle is on: follow the row's visibility and render the slot. */
function AyahCommunityReflectionsSlot({
  surahNumber,
  ayahNumber,
  rowKey, // @ai
}: AyahCommunityReflectionsProps) {
  const isVisible = useRowVisible(rowKey ?? `${surahNumber}:${ayahNumber}`); // @ai

  // The outer guard already proved this is defined; re-read for the typed
  // render and narrow.
  const SlotComponent = branding.ayahCommunityReflectionsComponent;
  if (!SlotComponent) return null;

  return (
    <SilentReflectionsBoundary verseKey={`${surahNumber}:${ayahNumber}`}>
      <SlotComponent
        surahNumber={surahNumber}
        ayahNumber={ayahNumber}
        isVisible={isVisible} // @ai
      />
    </SilentReflectionsBoundary>
  );
}
