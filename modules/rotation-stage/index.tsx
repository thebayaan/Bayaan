// @ai — rotation-stage public API.
//
// iOS: a native container that keeps its content in step with the UIKit
// rotation morph (see ios/RotationStageModule.swift). Android and web:
// a plain View, because the Android window manager already freezes the
// screen during a rotation and shows the first frame of the new layout.
import React, {forwardRef, useImperativeHandle, useRef} from 'react';
import {Platform, View, type ColorValue, type ViewProps} from 'react-native';
import {requireNativeView, requireOptionalNativeModule} from 'expo';

/**
 * Where the page text sits in the old layout (`from*`) and in the new layout
 * (`to*`), in the coordinates of the stage. The stage animates the old frame
 * from `from` to `to`, and the new content from `from` to its own place.
 */
export type RotationStageMapping = {
  /** Increases with each turn, so that the native view never applies an old mapping. */
  token: number;
  /** The orientation that the turn goes to. */
  orientation: 'portrait' | 'landscape';
  fromX: number;
  fromY: number;
  fromWidth: number;
  toX: number;
  toY: number;
  toWidth: number;
};

export type RotationStageProps = ViewProps & {
  mapping?: RotationStageMapping | null;
  /** The colour behind the old frame while it moves. */
  backdropColor?: ColorValue;
};

export type RotationStageHandle = {
  /**
   * The new layout of the turn `token` (towards `orientation`) has painted.
   * The stage removes its cover two frames later, or at the end of the morph
   * for a turn to landscape.
   */
  markPainted: (token: number, orientation: 'portrait' | 'landscape') => void;
};

type NativeHandle = {
  markPainted: (token: number, orientation: string) => Promise<void>;
};

let NativeStage: React.ComponentType<
  RotationStageProps & {ref?: React.Ref<NativeHandle>}
> | null = null;
if (Platform.OS === 'ios') {
  try {
    if (requireOptionalNativeModule('RotationStage')) {
      NativeStage = requireNativeView('RotationStage');
    }
  } catch {
    NativeStage = null;
  }
}

/** True when the native stage is linked (iOS builds). */
export const isRotationStageAvailable = NativeStage !== null;

export const RotationStage = forwardRef<
  RotationStageHandle,
  RotationStageProps
>(function RotationStage({mapping, backdropColor, ...rest}, ref) {
  const nativeRef = useRef<NativeHandle>(null);
  useImperativeHandle(
    ref,
    () => ({
      markPainted: (token, orientation) => {
        nativeRef.current?.markPainted(token, orientation)?.catch(() => {
          // The view left the screen; there is nothing to uncover.
        });
      },
    }),
    [],
  );
  if (NativeStage) {
    return (
      <NativeStage
        ref={nativeRef}
        mapping={mapping ?? null}
        backdropColor={backdropColor}
        {...rest}
      />
    );
  }
  return <View {...rest} />;
});
