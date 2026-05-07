import React, {useMemo} from 'react';
import {View, StyleSheet, ViewStyle, StyleProp} from 'react-native';
import {Image} from 'expo-image';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale} from 'react-native-size-matters';
import {ProfileIcon} from '@/components/Icons';
import {reciterImages} from '@/utils/reciterImages';

interface ReciterImageProps {
  imageUrl?: string;
  reciterName: string;
  style?: StyleProp<ViewStyle>;
  profileIconSize?: number;
  blurRadius?: number;
}

export const ReciterImage: React.FC<ReciterImageProps> = React.memo(
  ({imageUrl, reciterName = '', style, profileIconSize, blurRadius}) => {
    const {theme} = useTheme();

    const styles = useMemo(
      () =>
        StyleSheet.create({
          container: {
            borderColor: theme.colors.border,
            backgroundColor: theme.colors.card,
            justifyContent: 'center',
            alignItems: 'center',
            overflow: 'hidden',
          },
          image: {
            width: '100%',
            height: '100%',
          },
          squircleMask: {
            position: 'absolute',
            top: 0,
            left: 0,
            right: 0,
            bottom: 0,
            backgroundColor: theme.colors.card,
            borderRadius: moderateScale(12),
          },
        }),
      [theme],
    );

    const formattedName = useMemo(() => {
      if (!reciterName) return '';
      return reciterName.toLowerCase().replace(/\s+/g, '-').replace(/-+/g, '-');
    }, [reciterName]);

    const localImageSource = useMemo(() => {
      if (!formattedName) return null;
      return reciterImages[formattedName];
    }, [formattedName]);

    // @ai Sprint 7 fix: prefer remote `imageUrl` (Qariah R2) over the bundled
    // `localImageSource`. The component previously dropped imageUrl entirely,
    // which meant the new R2 photos migrated in Sprint 6 (S6.1) were never
    // shown — users saw legacy bundled headshots instead. Local stays as a
    // fallback for reciters whose catalog entry has no image_url (defensive
    // for any catalog-snapshot drift).
    const imageSource = imageUrl
      ? {uri: imageUrl}
      : (localImageSource ?? null);

    return (
      <View style={[styles.container, style]}>
        <View style={styles.squircleMask} />
        {imageSource ? (
          <Image
            source={imageSource}
            style={styles.image}
            contentFit="cover"
            recyclingKey={imageUrl || formattedName}
            transition={100}
            {...(blurRadius ? {blurRadius} : {})}
          />
        ) : (
          <ProfileIcon
            color={theme.colors.light}
            size={profileIconSize || moderateScale(20)}
          />
        )}
      </View>
    );
  },
);

ReciterImage.displayName = 'ReciterImage';
