// @ai-start
import i18n from '@/i18n';
import {tintedRootBackOptions} from '@/components/TintedHeader'; // @ai
import {uiFontFiles} from '@/i18n/fonts';
import {bootstrapDirection} from '@/i18n/language';
import {restartIfDirectionMismatched} from '@/i18n/restart';
import {appDirection, appLayoutDirection, isRTL} from '@/utils/rtl';
// @ai-end
import React, {
  useEffect,
  useState,
  useRef,
  useCallback,
  useMemo,
  useReducer, // @ai
} from 'react';
import {
  Stack,
  useNavigationContainerRef,
  usePathname,
  useRouter,
  useSegments,
} from 'expo-router';
import {GestureHandlerRootView} from 'react-native-gesture-handler';
import {useFonts} from 'expo-font';
import * as SplashScreen from 'expo-splash-screen';
import * as SystemUI from 'expo-system-ui';
import {usePlayerStore} from '@/services/player/store/playerStore';
import ErrorBoundary from '@/components/ErrorBoundary';
// @ai-start
import AppErrorScreen from '@/components/AppErrorScreen';
import {ROOT_COLORS} from '@/constants/rootColors';
// @ai-end
import {SafeAreaProvider} from 'react-native-safe-area-context';
import {AppState, Platform, Appearance, Linking} from 'react-native';
import {runAfterInteractions} from '@/utils/afterInteractions';
import {hideSplash, whenSplashHidden} from '@/utils/splashHidden'; // @ai
import {useTheme} from '@/hooks/useTheme';
// @ai-start
import {LocaleDirContext, ThemeProvider} from 'expo-router/react-navigation';
// @ai-end
import {PlayerHost} from '@/components/player/v2/PlayerHost';
// @ai-start
import {
  openFromTabs,
  registerNavigationContainer,
  unregisterNavigationContainer,
  type NavContainer,
} from '@/services/navigation/openFromTabs';
// @ai-end
import {
  WhatsNewModal,
  WhatsNewModalRef,
} from '@/components/modals/WhatsNewOnboarding';
import {DevMenu} from '@/components/DevMenu';
import {SheetProvider} from 'react-native-actions-sheet';
import {recordTouch} from '@/utils/lastTouch'; // @ai
import {useResponsive} from '@/hooks/useResponsive'; // @ai
// @ai-start
import {AppKeyCommands} from '@/components/keyboard/AppKeyCommands';
import {keyCommandsSupported} from '@/services/keyboard/keyCommands';
// @ai-end
import '@/components/sheets/sheets'; // Register action sheets
import {
  configureReanimatedLogger,
  ReanimatedLogLevel,
} from 'react-native-reanimated';
import {preloadTajweedData} from '@/utils/tajweedLoader';
import {bootApp} from '@/services/appBoot';
import {NetworkStatusMonitor} from '@/components/NetworkStatusMonitor';
import {PlaybackFailureNotice} from '@/components/PlaybackFailureNotice'; // @ai
import {QuickIdentifyCard} from '@/components/recitation/QuickIdentifyCard'; // @ai
import {useNetworkMonitor} from '@/hooks/useNetworkMonitor';
import {PostHogProvider, usePostHog} from 'posthog-react-native';
import {startWidgetSync} from '@/services/widgets/syncWidgets';
import {startContentWidgetSync} from '@/services/widgets/syncContentWidgets';
import {startConfiguredWidgetSync} from '@/services/widgets/syncConfiguredWidgets';
import {startLiveActivitySync} from '@/services/widgets/live-activity/syncLiveActivity';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {qfAnalytics} from '@/services/analytics/qf';
import {createAnalyticsDependencies} from '@/services/analytics/qf/appDependencies';
import {routeFromSegments} from '@/services/analytics/qf/qfRoutes'; // @ai
import {ExpoAudioProvider} from '@/services/audio';
import {useShareIntent} from 'expo-share-intent';
import {useUploadsStore} from '@/store/uploadsStore';
import {showToast} from '@/utils/toastUtils';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService'; // @ai
import {sweepOrphanedDownloads} from '@/services/downloadService'; // @ai
import {editionParams} from '@/utils/pageEditionParams'; // @ai
// @ai-start
import {
  HomeHeldContext,
  PHASE_TIMERS,
  ReaderRestoreContext,
  holdsHome,
  holdsSplash,
  readerRestoreReducer,
  type ReaderRestorePhase,
} from '@/hooks/readerRestoreState';
// @ai-end
import {useAccountScopeSettled} from '@/hooks/useAccountScopeSettled';
import {USE_GLASS} from '@/hooks/useGlassProps';
import Constants from 'expo-constants';
import * as Sentry from '@sentry/react-native';
import {BayaanAuthProvider} from '@/providers/BayaanAuthProvider';
import {QfSyncLifecycleBridge} from '@/components/auth/QfSyncLifecycleBridge';
import {ReminderNotificationsBridge} from '@/components/notifications/ReminderNotificationsBridge';

import {usePhoneOrientation} from '@/hooks/usePhoneOrientation'; // @ai
import {ConfirmationDialogHost} from '@/components/native/ConfirmationDialogHost'; // @ai
import {readVersionInfo} from '@/utils/appVersion'; // @ai
import {NativeSheetHost} from '@/components/native/NativeSheetHost'; // @ai
import {showSheet} from '@/components/sheets/sheetControl'; // @ai

// Configure Reanimated logger
configureReanimatedLogger({
  level: ReanimatedLogLevel.warn,
  strict: false,
});

// Cache for expo-navigation-bar module (Android only)
let NavigationBarModule:
  | typeof import('expo-navigation-bar').NavigationBar
  | null = null;

// Prevent the splash screen from auto-hiding
SplashScreen.preventAutoHideAsync().catch(() => {
  /* reloading the app might trigger some race conditions, ignore them */
});

// Set native root view background immediately (before any component renders)
// This prevents the white flash between splash screen and first frame
// @ai-start
// On Android the call rejects with "The current activity is no longer
// available" when the OS destroyed the Activity. The color does not matter
// then, so drop the rejection instead of an unhandled promise error.
SystemUI.setBackgroundColorAsync(
  Appearance.getColorScheme() === 'dark'
    ? ROOT_COLORS.dark.background
    : ROOT_COLORS.light.background,
).catch(() => {
  /* the Activity is gone; nothing to color */
});
// @ai-end

const analyticsEnabled = process.env.EXPO_PUBLIC_ANALYTICS_ENABLED !== 'false';

if (analyticsEnabled) {
  // Explicit release + dist tagging. Android events were landing with no
  // release (`release: None`), so crashes/ANRs couldn't be tied to a build.
  // Derive both from the build-time version injected into
  // expoConfig.extra.version by scripts/generate-version.js — reliable on both
  // platforms, unlike Sentry's native auto-detection. `undefined` is a safe
  // no-op (Sentry falls back to auto-detect), so a missing manifest can't
  // regress the current behavior.
  const versionInfo = readVersionInfo(); // @ai
  const appId =
    Constants.expoConfig?.ios?.bundleIdentifier ??
    Constants.expoConfig?.android?.package;
  // Require appId too — without it the template literal would stringify
  // `undefined` into the release name (e.g. "undefined@2.2.1+935"). Falling
  // back to an undefined release is the safe no-op (Sentry auto-detects).
  const sentryRelease =
    versionInfo != null && appId != null
      ? `${appId}@${versionInfo.semanticVersion}+${versionInfo.buildNumber}`
      : undefined;
  const sentryDist =
    versionInfo?.buildNumber != null
      ? String(versionInfo.buildNumber)
      : undefined;

  Sentry.init({
    dsn: process.env.EXPO_PUBLIC_SENTRY_DSN ?? '',
    tracesSampleRate: 0.2,
    enableAutoSessionTracking: true,
    release: sentryRelease,
    dist: sentryDist,
  });
}

/** Connects PostHog SDK to our analytics service and tracks app lifecycle. */
function AnalyticsConnector(): null {
  const posthog = usePostHog();

  // Connect PostHog instance to analytics service
  useEffect(() => {
    if (posthog) {
      analyticsService.setPostHogInstance(posthog);
      analyticsService.trackAppOpenedOnMount(); // @ai
    }
  }, [posthog]);

  // Track app foreground/background transitions
  useEffect(() => {
    qfAnalytics.start(createAnalyticsDependencies);
    // @ai-start
    const subscription = AppState.addEventListener('change', state => {
      analyticsService.handleAppStateChange(state);
      qfAnalytics.handleAppStateChange(state);
    });
    // @ai-end
    return () => subscription.remove();
  }, []);

  // @ai-start
  // QF page_view: one per path shown, reported by its route pattern.
  const pathname = usePathname();
  const segments = useSegments();
  const route = routeFromSegments(segments);
  useEffect(() => {
    qfAnalytics.screenViewed(pathname, route);
  }, [pathname, route]);
  // @ai-end

  return null;
}

// How long a launch that has asked Android to relaunch it waits for the kill
// before it boots after all. ProcessPhoenix kills the old process from a
// process of its own, usually within a second or two.
const RELAUNCH_WAIT_MS = 5000;

// @ai-start
function RootLayout() {
  // Set while Android relaunches this process (below). Nothing boots in it
  // meanwhile (audio session, catalogue, databases, session restore), and the
  // splash stays up. If the kill has not come in time, the launch goes on.
  const relaunchingRef = useRef(false);
  // Start reloads after the root has mounted, when native reload listeners are
  // ready, rather than as a side effect of importing translation resources.
  useEffect(() => {
    bootstrapDirection();
    // @ai-start
    // Android: a launch whose native direction disagrees with its language
    // runs half mirrored, so restart once into the right one. This runs
    // before anything below has mounted. Not while audio is going: the car
    // or a widget may have started this process and be playing already.
    const {state} = usePlayerStore.getState().playback;
    const audioGoing =
      state === 'playing' || state === 'buffering' || state === 'loading';
    if (audioGoing || !restartIfDirectionMismatched()) return;
    relaunchingRef.current = true;
    const timer = setTimeout(() => {
      relaunchingRef.current = false;
      // Runs the boot effect below again, this time to the end.
      setBootAttempt(attempt => attempt + 1);
    }, RELAUNCH_WAIT_MS);
    return () => {
      clearTimeout(timer);
      relaunchingRef.current = false;
    };
    // @ai-end
  }, []);
  const [appIsReady, setAppIsReady] = useState(false);
  const [isPlayerReady, setIsPlayerReady] = useState(false);
  // @ai-start
  // The restore of this launch (hooks/readerRestoreState.ts). It
  // reads the reader's flag once, before any route mounts: the reader writes
  // it. Each phase has at most one timer.
  const [restorePhase, dispatchRestore] = useReducer(
    readerRestoreReducer,
    null,
    (): ReaderRestorePhase =>
      mushafSessionStore.getLastScreenWasMushaf() ? 'pushing' : 'none',
  );
  useEffect(() => {
    const timer = PHASE_TIMERS[restorePhase];
    if (!timer) return;
    const id = setTimeout(() => dispatchRestore(timer.event), timer.ms);
    return () => clearTimeout(id);
  }, [restorePhase]);
  // @ai-end
  const [setupError, setSetupError] = useState<Error | null>(null);
  const router = useRouter();
  // @ai-start
  // Lets sheets, the player and link handlers leave the Mushaf (or another
  // root screen) before opening a tab route. Declared before the effects
  // below that navigate.
  const navigationContainer = useNavigationContainerRef();
  useEffect(() => {
    const container = navigationContainer as NavContainer;
    registerNavigationContainer(container);
    return () => unregisterNavigationContainer(container);
  }, [navigationContainer]);
  // @ai-end
  const initializationRef = useRef(false);
  const whatsNewModalRef = useRef<WhatsNewModalRef>(null);
  const {theme, isDarkMode} = useTheme();
  const {isTablet} = useResponsive(); // @ai
  useNetworkMonitor();

  // Build React Navigation theme so card/background colors match during transitions
  const navigationTheme = useMemo(
    () => ({
      dark: isDarkMode,
      colors: {
        primary: theme.colors.text,
        background: theme.colors.background,
        card: theme.colors.background,
        text: theme.colors.text,
        border: theme.colors.border,
        notification: theme.colors.error,
      },
      fonts: {
        regular: {fontFamily: 'Manrope-Regular', fontWeight: '400' as const},
        medium: {fontFamily: 'Manrope-Medium', fontWeight: '500' as const},
        bold: {fontFamily: 'Manrope-Bold', fontWeight: '700' as const},
        heavy: {fontFamily: 'Manrope-ExtraBold', fontWeight: '800' as const},
      },
    }),
    [isDarkMode, theme.colors],
  );

  // Critical fonts — block splash screen on these only
  const [fontsLoaded, fontError] = useFonts({
    ...uiFontFiles,
    SurahNames: require('@/assets/fonts/surah_names.ttf'),
    SurahNames2: require('@/assets/fonts/surah_names_2.ttf'),
  });

  // Handle share intents from other apps
  const {hasShareIntent, shareIntent, resetShareIntent} = useShareIntent({
    debug: __DEV__,
    resetOnBackground: true,
  });

  // Phones are portrait (mushaf.tsx allows landscape there); iPads turn
  // freely. @ai
  usePhoneOrientation('portrait'); // @ai

  // Start after init so the first snapshot sees the restored session and
  // stores instead of overwriting the widgets with an empty state.
  useEffect(() => {
    if (!appIsReady) return;
    const stopLiveActivity = startLiveActivitySync();
    const stopSnapshot = startWidgetSync();
    const stopConfigured = startConfiguredWidgetSync();
    const stopContent = startContentWidgetSync();
    return () => {
      stopSnapshot();
      stopConfigured();
      stopContent();
      stopLiveActivity();
    };
  }, [appIsReady]);

  // @ai-start
  // The Mushaf load does not hold the splash. A screen that needs it sooner (a
  // restored reader, a link) starts it itself.
  useEffect(() => {
    whenSplashHidden().then(() => mushafPreloadService.startIfIdle());
  }, []);
  // iOS: free the files of downloads that a killed launch left behind (see
  // downloadService). A download that starts sooner waits for this sweep.
  useEffect(() => {
    whenSplashHidden().then(() => sweepOrphanedDownloads());
  }, []);
  // @ai-end

  // Tajweed data — defer until after first frame + interactions complete
  useEffect(() => {
    runAfterInteractions(() => {
      if (__DEV__) console.log('[App] Preloading tajweed data...');
      preloadTajweedData();
    });
  }, []);

  // @ai-start
  // "Try again" on the setup error screen. bootApp() starts over after a
  // failure, so running the effect below once more is a full retry.
  const [bootAttempt, setBootAttempt] = useState(0);
  const retryBoot = useCallback(() => {
    setSetupError(null);
    usePlayerStore.getState().setError('system', null);
    setBootAttempt(attempt => attempt + 1);
  }, []);
  // @ai-end

  // Initialize app with expo-audio
  useEffect(() => {
    if (initializationRef.current) {
      return;
    }
    // This process is being relaunched (see the direction check above).
    if (relaunchingRef.current) return;

    async function prepare() {
      try {
        await bootApp();

        // Mark app as ready
        setIsPlayerReady(true);
        setAppIsReady(true);
        initializationRef.current = true;
        if (__DEV__) console.log('[App] Initialization complete');
      } catch (error) {
        console.error('[App] Preparation error:', error);

        setSetupError(
          error instanceof Error ? error : new Error('Setup failed'),
        );
        usePlayerStore
          .getState()
          .setError(
            'system',
            error instanceof Error ? error : new Error('Setup failed'),
          );

        setIsPlayerReady(false);
        setAppIsReady(false);
        initializationRef.current = false;
      }
    }

    prepare();
  }, [bootAttempt]); // @ai

  // Set native root view background + configure Android navigation bar to match theme
  useEffect(() => {
    // @ai-start
    // The Activity can be gone (see the module-scope call above).
    SystemUI.setBackgroundColorAsync(theme.colors.background).catch(() => {
      /* the Activity is gone; nothing to color */
    });
    // @ai-end

    // Edge-to-edge: the app draws behind the navigation bar, so only the
    // button style follows the theme.
    async function setupNavigationBar() {
      if (Platform.OS === 'android') {
        try {
          if (!NavigationBarModule) {
            NavigationBarModule = (await import('expo-navigation-bar'))
              .NavigationBar;
          }
          NavigationBarModule?.setStyle(isDarkMode ? 'dark' : 'light');
        } catch (error) {
          if (__DEV__)
            console.warn(
              '[NavBar Debug] Failed to configure navigation bar:',
              error,
            );
        }
      }
    }

    setupNavigationBar();
  }, [theme.colors.background, isDarkMode]);

  // Handle share intent (uploads from other apps)
  // @ai-start
  // One import per share. This effect re-runs on every render while a share
  // is pending (resetShareIntent is a new function each render, and iOS
  // re-sends the share when the app becomes active), and each run started
  // another import of the same file: two uploads and two toasts.
  const shareImportRunningRef = useRef(false);
  // @ai-end
  useEffect(() => {
    if (!hasShareIntent || !appIsReady || !isPlayerReady) return;
    // @ai-start
    if (shareImportRunningRef.current) return;
    shareImportRunningRef.current = true;
    // @ai-end

    const handleShareIntent = async () => {
      try {
        const files = shareIntent.files;
        if (!files || files.length === 0) {
          resetShareIntent();
          await hideSplash();
          return;
        }

        const audioFiles = files.filter(f => f.mimeType?.startsWith('audio/'));

        if (audioFiles.length === 0) {
          resetShareIntent();
          await hideSplash();
          return;
        }

        const {importFile, importFiles} = useUploadsStore.getState();

        if (audioFiles.length === 1) {
          const file = audioFiles[0];
          const recitation = await importFile(
            file.path,
            file.fileName || i18n.t('app.sharedAudio'),
          );
          resetShareIntent();
          await hideSplash();
          showToast(i18n.t('app.fileImported'));
          showSheet('organize-recitation', {
            payload: {recitation},
          });
        } else {
          const mapped = audioFiles.map(f => ({
            uri: f.path,
            name: f.fileName || i18n.t('app.sharedAudio'),
          }));
          await importFiles(mapped);
          resetShareIntent();
          await hideSplash();
          showToast(i18n.t('app.filesImported', {count: audioFiles.length}));
          // The Mushaf may be open: pushed over it, Uploads would land in a
          // second copy of the tabs with no way back. openFromTabs also
          // passes withAnchor so a lazy Collection tab gets its home under
          // Uploads and shows its back arrow. @ai
          openFromTabs('/collection/uploads');
        }
      } catch (error) {
        console.error('[ShareIntent] Import failed:', error);
        resetShareIntent();
        await hideSplash();
      } finally {
        shareImportRunningRef.current = false; // @ai
      }
    };

    handleShareIntent();
  }, [
    hasShareIntent,
    appIsReady,
    isPlayerReady,
    shareIntent,
    resetShareIntent,
  ]);

  // Restore mushaf screen if it was open when the app was killed.
  // MMKV reads are synchronous — no hydration wait needed.
  // The last-read page is per account: read it once the signed-in account's
  // scope is installed, never the guest's during startup.
  const accountScopeSettled = useAccountScopeSettled();
  useEffect(() => {
    if (!appIsReady || !isPlayerReady || hasShareIntent) return;
    if (restorePhase !== 'pushing') return; // @ai
    if (!accountScopeSettled) return;

    let cancelled = false;
    // A launch from a deep link (widget tap, notification) already routed
    // to its target; pushing the mushaf on top would hide it.
    Linking.getInitialURL()
      .catch(() => null)
      .then(initialUrl => {
        if (cancelled) return;
        // @ai-start
        if (initialUrl) {
          dispatchRestore('linkOpened');
          return;
        }
        // @ai-end
        const lastReadPage = mushafSessionStore.getLastReadPage();
        router.push({
          pathname: '/mushaf',
          // @ai-start
          // With its page edition: an IndoPak page names it, and a Madani
          // page goes as it always did.
          params: lastReadPage
            ? {
                page: String(lastReadPage),
                ...editionParams(mushafSessionStore.getLastReadEdition()),
              }
            : undefined,
          // @ai-end
        });
        dispatchRestore('pushed'); // @ai
      });
    return () => {
      cancelled = true;
    };
  }, [
    appIsReady,
    isPlayerReady,
    hasShareIntent,
    restorePhase,
    accountScopeSettled,
  ]);

  // @ai-start
  // The one hide of the splash: the boot, the fonts and a share have ended,
  // and the restore lets it go (at the reader's first content or at the
  // deadline). The report comes from a layout effect, so React runs this
  // render and this effect in the same task as the commit of the content.
  const splashCanHide =
    appIsReady &&
    fontsLoaded &&
    isPlayerReady &&
    !hasShareIntent &&
    !holdsSplash(restorePhase);
  useEffect(() => {
    if (splashCanHide) hideSplash().catch(() => undefined);
  }, [splashCanHide]);
  // @ai-end

  if (fontError) {
    hideSplash();
    return <AppErrorScreen message={i18n.t('app.fontError')} />; // @ai
  }

  if (setupError) {
    hideSplash();
    // @ai-start
    return (
      <AppErrorScreen
        message={i18n.t('app.initError', {message: setupError.message})}
        onRetry={retryBoot}
      />
    );
    // @ai-end
  }

  if (!fontsLoaded || !isPlayerReady || !appIsReady) {
    return null;
  }

  return (
    <ErrorBoundary>
      <PostHogProvider
        apiKey={
          process.env.EXPO_PUBLIC_POSTHOG_API_KEY || 'phc_disabled_placeholder'
        }
        options={{
          host: 'https://us.i.posthog.com',
          flushAt: 20,
          flushInterval: 30000,
          disabled: !process.env.EXPO_PUBLIC_POSTHOG_API_KEY,
        }}
        autocapture={{
          captureScreens: true,
        }}>
        <AnalyticsConnector />
        <LocaleDirContext.Provider value={appDirection}>
          <ThemeProvider value={navigationTheme}>
            <SafeAreaProvider>
              <BayaanAuthProvider>
                <ExpoAudioProvider>
                  <GestureHandlerRootView
                    style={[
                      {flex: 1, backgroundColor: theme.colors.background},
                      appLayoutDirection,
                    ]}
                    // @ts-expect-error - RN supports this on iOS to override system theme for native UI (keyboard, menus, alerts)
                    overrideUserInterfaceStyle={isDarkMode ? 'dark' : 'light'}
                    onTouchStart={recordTouch} // @ai
                  >
                    <NetworkStatusMonitor />
                    <PlaybackFailureNotice />
                    <ConfirmationDialogHost /* @ai: iPad confirmations */ />
                    <NativeSheetHost /* @ai: native sheets (iPhone) */ />
                    <SheetProvider>
                      <QfSyncLifecycleBridge />
                      <ReminderNotificationsBridge />
                      {/* @ai-start */}
                      <ReaderRestoreContext.Provider value={dispatchRestore}>
                        <HomeHeldContext.Provider
                          value={holdsHome(restorePhase)}>
                          {/* @ai-end */}
                          <Stack
                            screenOptions={{
                              headerShown: false,
                              contentStyle: {
                                direction: appDirection,
                                paddingTop: 0,
                                backgroundColor: theme.colors.background,
                              },
                              animation: 'fade',
                            }}>
                            <Stack.Screen
                              name="(tabs)"
                              options={{headerShown: false}}
                            />
                            <Stack.Screen
                              name="adhkar-playing"
                              options={{headerShown: false, animation: 'none'}}
                            />
                            {/* @ai A link route that only opens a sheet. */}
                            <Stack.Screen
                              name="which-ayah"
                              options={{headerShown: false, animation: 'none'}}
                            />
                            {/* @ai The hifz coach: its own stack, with headers. */}
                            <Stack.Screen
                              name="hifz"
                              options={{
                                headerShown: false,
                                animation:
                                  isRTL && Platform.OS === 'android'
                                    ? 'slide_from_left'
                                    : 'slide_from_right',
                              }}
                            />
                            <Stack.Screen
                              name="mushaf"
                              options={{
                                headerShown: USE_GLASS,
                                headerTransparent: true,
                                headerStyle: {backgroundColor: 'transparent'},
                                headerShadowVisible: false,
                                headerTitle: '',
                                headerTitleAlign: 'center',
                                headerBackButtonDisplayMode: 'minimal',
                                // @ai-start
                                // iOS mirrors the push by itself in a
                                // right-to-left app, so asking for
                                // slide_from_left there mirrored it twice: the
                                // Mushaf came in from the right, as in English.
                                // Android has no mirrored variant.
                                animation:
                                  isRTL && Platform.OS === 'android'
                                    ? 'slide_from_left'
                                    : 'slide_from_right',
                                // @ai-end
                                fullScreenGestureEnabled: false,
                              }}
                            />
                            {/* @ai-start */}
                            <Stack.Screen
                              name="translations"
                              options={
                                isTablet
                                  ? {
                                      // iPad: a centered card over the reader
                                      // (TabletDialog), not a full page.
                                      presentation: 'transparentModal',
                                      animation: 'fade',
                                      headerShown: false,
                                      contentStyle: {
                                        direction: appDirection,
                                        backgroundColor: 'transparent',
                                      },
                                    }
                                  : {
                                      title: i18n.t('home:translations.title'),
                                      headerShown: true,
                                      headerTintColor: theme.colors.text,
                                      ...(USE_GLASS
                                        ? {
                                            headerTransparent: true,
                                            headerStyle: {
                                              backgroundColor: 'transparent',
                                            },
                                          }
                                        : {
                                            headerStyle: {
                                              backgroundColor:
                                                theme.colors.background,
                                            },
                                          }),
                                      headerShadowVisible: false,
                                      headerBackButtonDisplayMode: 'minimal',
                                      // @ai: may open first (from a link)
                                      ...tintedRootBackOptions(),
                                    }
                              }
                            />
                            {/* @ai-end */}
                          </Stack>
                          {/* @ai-start */}
                        </HomeHeldContext.Provider>
                      </ReaderRestoreContext.Provider>
                      {/* @ai-end */}
                      <PlayerHost />
                      <QuickIdentifyCard /* @ai: quick Which ayah? */ />
                      {keyCommandsSupported() && <AppKeyCommands />}
                      <WhatsNewModal ref={whatsNewModalRef} />
                      <DevMenu whatsNewModalRef={whatsNewModalRef} />
                    </SheetProvider>
                  </GestureHandlerRootView>
                </ExpoAudioProvider>
              </BayaanAuthProvider>
            </SafeAreaProvider>
          </ThemeProvider>
        </LocaleDirContext.Provider>
      </PostHogProvider>
    </ErrorBoundary>
  );
}
// @ai-end

// A deep link (widget, Live Activity, App Link) that opens a screen in this
// stack lands on top of its first screen, so back always has a target.
export const unstable_settings = {initialRouteName: '(tabs)'};

export default Sentry.wrap(RootLayout);
