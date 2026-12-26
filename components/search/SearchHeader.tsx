// @ai-generated
/**
 * Search mode's top row: the search capsule takes the place of the whole
 * header row (back button, title and header buttons). It is never a second
 * row under the header. Only the Search tab keeps its native iOS bar.
 *
 * A screen with header search renders `<SearchHeader>` above its content
 * while searching and calls `useHideHeaderWhileSearching(searching)` so the
 * native header row steps aside. Leaving search mode brings it back.
 */
import React, {forwardRef, useLayoutEffect} from 'react';
import {StyleProp, View, ViewStyle, type TextInputInstance} from 'react-native';
import {useNavigation} from 'expo-router';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {moderateScale} from '@/utils/scale';
import {SearchField, type SearchFieldProps} from './SearchField';

/** Height of the header row the capsule replaces (UINavigationBar). */
export const SEARCH_HEADER_ROW_HEIGHT = 44;

export interface SearchHeaderProps extends SearchFieldProps {
  /** Leaves search mode: shows the round ✕ on iOS 26, "Cancel" elsewhere. */
  onCancel: () => void;
  /** Horizontal inset of the row. Defaults to 16. */
  horizontalInset?: number;
  /** Outer container style (rare). */
  containerStyle?: StyleProp<ViewStyle>;
}

/**
 * The top row in search mode, drawn at the safe-area top with the height of
 * the header row it replaces. Results start right under it.
 */
export const SearchHeader = forwardRef<TextInputInstance, SearchHeaderProps>(
  ({horizontalInset, containerStyle, ...fieldProps}, ref) => {
    const insets = useSafeAreaInsets();
    const capsule = moderateScale(SEARCH_HEADER_ROW_HEIGHT);
    const rowHeight = Math.max(SEARCH_HEADER_ROW_HEIGHT, capsule);
    return (
      <View
        testID="search-header"
        style={[
          {
            paddingTop: insets.top + (rowHeight - capsule) / 2,
            paddingHorizontal: horizontalInset ?? moderateScale(16),
            paddingBottom: moderateScale(8),
          },
          containerStyle,
        ]}>
        <SearchField ref={ref} {...fieldProps} />
      </View>
    );
  },
);

SearchHeader.displayName = 'SearchHeader';

/**
 * Hides the screen's native header row while searching and brings it back
 * after. `hasNativeHeader` says whether the screen shows one when not
 * searching (on glass it does; elsewhere most screens draw their own).
 */
export function useHideHeaderWhileSearching(
  searching: boolean,
  hasNativeHeader: boolean = USE_GLASS,
): void {
  const navigation = useNavigation();
  useLayoutEffect(() => {
    if (!hasNativeHeader) return;
    navigation.setOptions({headerShown: !searching});
  }, [navigation, searching, hasNativeHeader]);
}
