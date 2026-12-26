// @ai-generated
// Bayaan Now on Home: what fits this moment, open on the page with no card
// or label. Its title, one line under it, who recites it, Play and Read,
// and beside them a cover in one of the widgets' tints with the surah's
// name. The moment comes from the same rules as the widget and CarPlay
// (services/bayaanNow), and the backend can set its words.
import React, {useId} from 'react';
import {StyleSheet, Text, View} from 'react-native';
import Animated, {FadeIn, FadeOut} from 'react-native-reanimated';
import Svg, {Defs, RadialGradient, Rect, Stop} from 'react-native-svg';
import {useTranslation} from 'react-i18next';
import {moderateScale} from '@/utils/scale';
import {isRTL, latinLetterSpacing} from '@/utils/rtl';
import {ReciterImage} from '@/components/ReciterImage';
import {getReciterDisplayName} from '@/i18n/format';
import type {NowMoment} from '@/services/bayaanNow/moments';
import {fromHijri} from '@/services/bayaanNow/calendar';
import {useBayaanNow, setBayaanNowPreviewTime} from '@/hooks/useBayaanNow';
import {HOME_MARGIN, HomeSymbol, PressScale, useHomeColors} from './homeKit';
import {useMomentView} from './useMomentView';
import {
  TINTS,
  momentArt,
  momentTint,
  type MomentArt,
  type TintName,
} from './heroArt';

/** The cover's side; the words take the rest of the row. */
const COVER = moderateScale(162);
const BUTTON = moderateScale(45);
const PHOTO = moderateScale(21);

/** Times the developer preview steps through, to see each moment's words. */
function previewTimes(): Date[] {
  const on = (y: number, m: number, d: number, h: number) =>
    new Date(y, m - 1, d, h, 30);
  const hijri = (y: number, m: number, d: number, h: number) => {
    const date = fromHijri(y, m, d);
    date.setHours(h, 30);
    return date;
  };
  return [
    on(2026, 12, 4, 9), // Friday: Al-Kahf
    on(2026, 12, 4, 16), // the last hour of Friday
    on(2026, 12, 2, 3), // the last third of the night
    on(2026, 12, 2, 9), // morning adhkar
    on(2026, 12, 2, 13), // the afternoon
    on(2026, 12, 2, 17), // evening adhkar
    on(2026, 12, 2, 22), // before sleep
    hijri(1448, 9, 26, 22), // Laylat al-Qadr
    hijri(1448, 12, 9, 10), // the Day of Arafah
    hijri(1449, 1, 10, 13), // Ashura
  ];
}

let previewIndex = -1;

/** Developer preview: each long press shows the next time, then now again. */
function previewNextTime() {
  const times = previewTimes();
  previewIndex += 1;
  if (previewIndex >= times.length) {
    previewIndex = -1;
    setBayaanNowPreviewTime(null);
    return;
  }
  setBayaanNowPreviewTime(times[previewIndex]);
}

/** The tint's base colour glowing from the top corner into its deep one. */
function TintFill({tint}: {tint: TintName}) {
  const id = `bayaan-tint-${useId()}`;
  const {base, deep} = TINTS[tint];
  return (
    <Svg style={StyleSheet.absoluteFill} viewBox="0 0 100 100">
      <Defs>
        <RadialGradient
          id={id}
          cx={isRTL ? '0' : '1'}
          cy="0"
          rx="1.2"
          ry="1.1"
          fx={isRTL ? '0' : '1'}
          fy="0"
          gradientUnits="objectBoundingBox">
          <Stop offset="0" stopColor={base} stopOpacity={1} />
          <Stop offset="0.7" stopColor={base} stopOpacity={0} />
        </RadialGradient>
      </Defs>
      <Rect x="0" y="0" width="100" height="100" fill={deep} />
      <Rect x="0" y="0" width="100" height="100" fill={`url(#${id})`} />
    </Svg>
  );
}

function Art({art}: {art: MomentArt}) {
  if (art.kind === 'glyph') {
    return (
      <Text
        style={styles.glyph}
        numberOfLines={1}
        adjustsFontSizeToFit
        minimumFontScale={0.5}>
        {art.glyph}
      </Text>
    );
  }
  return (
    <HomeSymbol name={art.name} size={moderateScale(46)} color="#FFFFFF" />
  );
}

function Moment({moment}: {moment: NowMoment}) {
  const {t} = useTranslation('home');
  const colors = useHomeColors();
  const view = useMomentView(moment);
  const playing = view.status === 'playing';
  return (
    <View style={styles.row}>
      <View style={styles.words}>
        <Text
          accessibilityRole="header"
          style={[styles.title, {color: colors.text}]}
          numberOfLines={2}
          adjustsFontSizeToFit
          minimumFontScale={0.8}>
          {view.title}
        </Text>
        {view.subtitle ? (
          <Text
            style={[styles.subtitle, {color: colors.secondary}]}
            numberOfLines={3}>
            {view.subtitle}
          </Text>
        ) : null}
        {view.reciter ? (
          <View style={styles.reciter}>
            <View style={[styles.photo, {backgroundColor: colors.chip}]}>
              <ReciterImage
                imageUrl={view.reciter.image_url ?? undefined}
                reciterName={view.reciter.name}
                style={styles.photoFill}
                profileIconSize={PHOTO * 0.5}
              />
            </View>
            <Text
              style={[styles.reciterName, {color: colors.text}]}
              numberOfLines={1}>
              {getReciterDisplayName(view.reciter)}
            </Text>
          </View>
        ) : null}
        <View style={styles.buttons}>
          <PressScale
            onPress={view.onPlay}
            accessibilityRole="button"
            accessibilityLabel={`${view.playLabel} ${view.title}`}
            style={[styles.play, {backgroundColor: colors.text}]}>
            {/* Media symbols keep their direction in Arabic. */}
            <HomeSymbol
              name={playing ? 'pause' : 'play'}
              size={moderateScale(14)}
              color={colors.background}
              weight="bold"
            />
            <Text
              style={[styles.playText, {color: colors.background}]}
              numberOfLines={1}>
              {view.playLabel}
            </Text>
          </PressScale>
          {view.onRead ? (
            <PressScale
              onPress={view.onRead}
              scaleTo={0.92}
              accessibilityRole="button"
              accessibilityLabel={view.readLabel}
              style={[styles.read, {backgroundColor: colors.circle}]}>
              <HomeSymbol
                name="read"
                size={moderateScale(18)}
                color={colors.text}
              />
            </PressScale>
          ) : null}
        </View>
      </View>
      <PressScale
        onPress={view.onOpen}
        onLongPress={__DEV__ ? previewNextTime : undefined}
        scaleTo={0.97}
        accessibilityRole="button"
        accessibilityLabel={view.accessibilityLabel}
        accessibilityHint={view.onRead ? t('now.openHint') : undefined}
        style={styles.cover}>
        <TintFill tint={momentTint(moment)} />
        <Art art={momentArt(moment)} />
      </PressScale>
    </View>
  );
}

/** What fits this moment. A fork's own top region takes its place. */
export function BayaanNowHero() {
  const {moments} = useBayaanNow();
  const main = moments[0];
  if (!main) return null;
  return (
    <Animated.View
      key={main.id}
      entering={FadeIn.duration(400)}
      exiting={FadeOut.duration(150)}>
      <Moment moment={main} />
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(15),
    marginHorizontal: HOME_MARGIN,
  },
  words: {
    flex: 1,
    minWidth: 0,
    alignItems: 'flex-start',
  },
  title: {
    fontFamily: 'Manrope-ExtraBold',
    fontSize: moderateScale(30),
    lineHeight: moderateScale(33),
    letterSpacing: latinLetterSpacing(-0.6),
    textAlign: 'left',
  },
  subtitle: {
    marginTop: moderateScale(6),
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(13.5),
    lineHeight: moderateScale(18.5),
    textAlign: 'left',
  },
  reciter: {
    marginTop: moderateScale(11),
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(7.5),
    maxWidth: '100%',
  },
  photo: {
    width: PHOTO,
    height: PHOTO,
    borderRadius: PHOTO / 2,
    overflow: 'hidden',
  },
  photoFill: {
    width: '100%',
    height: '100%',
  },
  reciterName: {
    flexShrink: 1,
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(12.5),
    textAlign: 'left',
  },
  buttons: {
    marginTop: moderateScale(15),
    alignSelf: 'stretch',
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(13),
  },
  play: {
    flex: 1,
    minWidth: 0,
    height: BUTTON,
    borderRadius: BUTTON / 2,
    borderCurve: 'continuous',
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: moderateScale(6),
    paddingHorizontal: moderateScale(10),
  },
  playText: {
    flexShrink: 1,
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(16),
  },
  read: {
    width: BUTTON,
    height: BUTTON,
    borderRadius: BUTTON / 2,
    alignItems: 'center',
    justifyContent: 'center',
  },
  cover: {
    width: COVER,
    height: COVER,
    borderRadius: COVER * 0.24,
    borderCurve: 'continuous',
    overflow: 'hidden',
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: COVER * 0.1,
  },
  glyph: {
    fontFamily: 'SurahNames',
    fontSize: moderateScale(50),
    color: '#FFFFFF',
    textAlign: 'center',
  },
});
