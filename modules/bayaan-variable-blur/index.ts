// @ai-generated
import type {ComponentType} from 'react';
import type {ViewProps} from 'react-native';
import {requireNativeView, requireOptionalNativeModule} from 'expo';

export interface VariableBlurViewProps extends ViewProps {
  /** Blur radius at the top edge, in points. */
  maxBlurRadius?: number;
  /** Share of the height (0…1) kept at full blur before the fade starts. */
  startOffset?: number;
}

// A build made before this module existed has no native side: callers fall
// back to another blur when this is null.
export const VariableBlurView: ComponentType<VariableBlurViewProps> | null =
  requireOptionalNativeModule('BayaanVariableBlur')
    ? requireNativeView<VariableBlurViewProps>('BayaanVariableBlur')
    : null;
