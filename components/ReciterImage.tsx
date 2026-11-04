import React, {useMemo} from 'react';
import {View, StyleSheet, ViewStyle, StyleProp} from 'react-native';
import {Image} from 'expo-image';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale} from 'react-native-size-matters';
import {ProfileIcon} from '@/components/Icons';
import {reciterImages} from '@/utils/reciterImages';
import {liteImageProps} from '@/services/lite/liteMode'; // @ai Qariah (Lite mode)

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

    // Prefer the catalog-supplied `imageUrl` over the bundled local headshot.
    // Catalog entries with `image_url` should win so reciters without a bundled
    // asset still render their photo. Local stays as a fallback for reciters
    // whose catalog entry has no image_url.
    const imageSource = imageUrl ? {uri: imageUrl} : localImageSource ?? null;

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
            // @ai Qariah (Lite mode): no fade, 16-bit colour on Android.
            {...liteImageProps()}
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
