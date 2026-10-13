import React, {useEffect, useState, useRef, useCallback, useMemo} from 'react';
import {Stack, useRouter} from 'expo-router';
import {GestureHandlerRootView} from 'react-native-gesture-handler';
import {useFonts} from 'expo-font';
// Qariah (ANR WS-C): same API as expo-splash-screen; hideAsync() also removes
// the Android non-blocking boot overlay. See utils/bootSplash.ts.
import * as SplashScreen from '@/utils/bootSplash';
import * as SystemUI from 'expo-system-ui';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useDownloadStore} from '@/services/player/store/downloadStore';
import ErrorBoundary from '@/components/ErrorBoundary';
import {SafeAreaProvider} from 'react-native-safe-area-context';
import {
  AppState,
  View,
  Text,
  Platform,
  StatusBar as RNStatusBar,
  Appearance,
  InteractionManager,
  type AppStateStatus,
} from 'react-native';
import {useTheme} from '@/hooks/useTheme';
import {ThemeProvider} from 'expo-router';
import {PlayerSheet} from '@/components/player/v2/PlayerSheet';
import {
  WhatsNewModal,
  WhatsNewModalRef,
} from '@/components/modals/WhatsNewOnboarding';
import {DevMenu} from '@/components/DevMenu';
import {SheetProvider} from 'react-native-actions-sheet';
import '@/components/sheets/sheets'; // Register action sheets
import {
  configureReanimatedLogger,
  ReanimatedLogLevel,
} from 'react-native-reanimated';
import {preloadTajweedData} from '@/utils/tajweedLoader';
import {appInitializer} from '@/services/AppInitializer';
import {NetworkStatusMonitor} from '@/components/NetworkStatusMonitor';
import {useNetworkMonitor} from '@/hooks/useNetworkMonitor';
import {PostHogProvider, usePostHog} from 'posthog-react-native';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {ExpoAudioProvider} from '@/services/audio';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
import {restoreSession} from '@/services/player/utils/restoreSession';
import {getAllReciters} from '@/services/dataService';
import {useShareIntent} from 'expo-share-intent';
import {useUploadsStore} from '@/store/uploadsStore';
import {SheetManager} from 'react-native-actions-sheet';
import {showToast} from '@/utils/toastUtils';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {USE_GLASS} from '@/hooks/useGlassProps';
import Constants from 'expo-constants';
import * as Sentry from '@sentry/react-native';
import * as ScreenOrientation from 'expo-screen-orientation';
// Qariah: the Qariah-only imports sit in this one block (TECH_DEBT #243).
import * as Font from 'expo-font';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {isFeatureEnabled} from '@/config/featureFlags';
import {refetchCatalogToVersion} from '@/services/dataService';
import {initCatalogVersionPolling} from '@/services/catalogVersionPoll';
import {AuthTelemetry} from '@/services/analytics/AuthTelemetry';
import {createQariahPostHogClient} from '@/services/analytics/qariahPostHogClient';
import {DIAGNOSTIC_BUILD_FLAG} from '@/services/diagnostics/diagnostics';
import {
  qariahSentryOptions,
  initQariahSentryScope,
} from '@/services/diagnostics/qariahSentryOptions';
import {
  markBootStarted,
  markBootStep,
  markBootCompleted,
} from '@/services/diagnostics/bootSentinel';
import {hasColdStartDeepLink} from '@/services/diagnostics/deepLinkColdStartReplay';
import {QariahRootEffects} from '@/components/QariahRootEffects';
import {useSplashRevealWatchdog} from '@/hooks/useSplashRevealWatchdog';
import {AuthProvider} from '@/services/auth';
import {UserStateProvider} from '@/services/userState';
import {isOnboarded} from '@/services/onboarding/onboardingState';

// Configure Reanimated logger
configureReanimatedLogger({
  level: ReanimatedLogLevel.warn,
  strict: false,
});

// Cache for expo-navigation-bar module (Android only)
let NavigationBarModule: any = null;

// Cold-start budget: if prepare() blows past this, fire a one-shot
// 'slow-cold-start' Sentry message naming the phase it stalled in. prepare()
// is gated by initializationRef, so this fires at most once per process.
const SLOW_BOOT_THRESHOLD_MS = 8000;

// Prevent the splash screen from auto-hiding
SplashScreen.preventAutoHideAsync().catch(() => {
  /* reloading the app might trigger some race conditions, ignore them */
});

// Set native root view background immediately (before any component renders)
// This prevents the white flash between splash screen and first frame.
// QARIAHV2-C — guard the rejection: on OEM-killed Activities (Samsung/OnePlus/
// Xiaomi) ExpoSystemUI.setBackgroundColorAsync rejects with "current activity
// is no longer available"; it's benign cosmetic cleanup, not a real failure.
void SystemUI.setBackgroundColorAsync(
  Appearance.getColorScheme() === 'dark' ? '#07121a' : '#f4f3ec',
).catch(() => {
  /* Activity may be gone (OEM-killed); benign cleanup, swallow it. */
});

const analyticsEnabled = process.env.EXPO_PUBLIC_ANALYTICS_ENABLED !== 'false';

// Narrows the `any`-typed expoConfig.extra.version without an `as` cast.
function isVersionInfo(
  value: unknown,
): value is {semanticVersion: string; buildNumber: string | number} {
  if (value == null || typeof value !== 'object') return false;
  const v = value as Record<string, unknown>;
  return (
    typeof v.semanticVersion === 'string' &&
    (typeof v.buildNumber === 'string' || typeof v.buildNumber === 'number')
  );
}

if (analyticsEnabled) {
  // Explicit release + dist tagging. Android events were landing with no
  // release (`release: None`), so crashes/ANRs couldn't be tied to a build.
  // Derive both from the build-time version injected into
  // expoConfig.extra.version by scripts/generate-version.js — reliable on both
  // platforms, unlike Sentry's native auto-detection. `undefined` is a safe
  // no-op (Sentry falls back to auto-detect), so a missing manifest can't
  // regress the current behavior.
  const rawVersion: unknown = Constants.expoConfig?.extra?.version;
  const versionInfo = isVersionInfo(rawVersion) ? rawVersion : undefined;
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
    // Qariah: the Qariah options win (services/diagnostics/qariahSentryOptions.ts).
    ...qariahSentryOptions(),
  });
  // Qariah: debug_id tag, diagnostics build flag, memory watch.
  initQariahSentryScope();
}

// Qariah (ANR hotfix v2): the PostHog client is created at module scope, before
// React mounts (services/analytics/qariahPostHogClient.ts).
const posthogClient = createQariahPostHogClient(analyticsEnabled);

/** Connects PostHog SDK to our analytics service and tracks app lifecycle. */
function AnalyticsConnector(): null {
  const posthog = usePostHog();

  // Connect PostHog instance to analytics service
  useEffect(() => {
    if (posthog) {
      analyticsService.setPostHogInstance(posthog);
      analyticsService.trackAppOpened();
    }
  }, [posthog]);

  // Track app foreground/background transitions
  useEffect(() => {
    function handleAppStateChange(nextState: AppStateStatus): void {
      if (nextState === 'background' || nextState === 'inactive') {
        analyticsService.trackAppBackgrounded();
      } else if (nextState === 'active') {
        analyticsService.trackAppOpened();
      }
    }
    const subscription = AppState.addEventListener(
      'change',
      handleAppStateChange,
    );
    return () => subscription.remove();
  }, []);

  return null;
}

function RootLayout() {
  const [appIsReady, setAppIsReady] = useState(false);
  const [isPlayerReady, setIsPlayerReady] = useState(false);
  const [mushafRestoreHandled, setMushafRestoreHandled] = useState(false);
  const [setupError, setSetupError] = useState<Error | null>(null);
  const router = useRouter();
  const initializationRef = useRef(false);
  const whatsNewModalRef = useRef<WhatsNewModalRef>(null);
  const {theme, isDarkMode} = useTheme();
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
    'Manrope-Regular': require('@/assets/fonts/Manrope-Regular.ttf'),
    'Manrope-Bold': require('@/assets/fonts/Manrope-Bold.ttf'),
    'Manrope-Medium': require('@/assets/fonts/Manrope-Medium.ttf'),
    'Manrope-SemiBold': require('@/assets/fonts/Manrope-SemiBold.ttf'),
    'Manrope-Light': require('@/assets/fonts/Manrope-Light.ttf'),
    'Manrope-ExtraLight': require('@/assets/fonts/Manrope-ExtraLight.ttf'),
    'Manrope-ExtraBold': require('@/assets/fonts/Manrope-ExtraBold.ttf'),
    SurahNames: require('@/assets/fonts/surah_names.ttf'),
    SurahNames2: require('@/assets/fonts/surah_names_2.ttf'),
  });

  // Handle share intents from other apps
  const {hasShareIntent, shareIntent, resetShareIntent} = useShareIntent({
    debug: __DEV__,
    resetOnBackground: true,
  });

  // Lock to portrait by default; mushaf.tsx unlocks when that screen is active.
  // QARIAHV2-C (#54) — guard the rejection: when the OEM kills the Activity
  // (Samsung/OnePlus/Xiaomi during playback), in-flight ExpoScreenOrientation
  // calls reject with "current activity is no longer available". Same benign
  // class as the existing SystemUI/KeepAwake guards; orientation is
  // meaningless on a dead Activity.
  useEffect(() => {
    ScreenOrientation.lockAsync(
      ScreenOrientation.OrientationLock.PORTRAIT_UP,
    ).catch(() => {
      /* Activity may be gone (OEM-killed); benign, swallow it. */
    });
  }, []);

  // Tajweed data — defer until after first frame + interactions complete
  useEffect(() => {
    InteractionManager.runAfterInteractions(() => {
      if (__DEV__) console.log('[App] Preloading tajweed data...');
      preloadTajweedData();
    });
  }, []);

  // Qariah: splash TTI watchdog + the #53 force-reveal (useSplashRevealWatchdog).
  const {forceReveal, recordSplashHidden} = useSplashRevealWatchdog({
    appIsReady,
    fontsLoaded,
    isPlayerReady,
    mushafRestoreHandled,
    hasShareIntent,
  });

  const onLayoutRootView = useCallback(async () => {
    try {
      if (
        (appIsReady &&
          fontsLoaded &&
          isPlayerReady &&
          !hasShareIntent &&
          mushafRestoreHandled) ||
        forceReveal
      ) {
        await SplashScreen.hideAsync();
        // @ai REPORT-ONLY — splash actually hidden; record TTI success (§3).
        recordSplashHidden();
      }
    } catch (e) {
      if (__DEV__) console.warn('Error hiding splash screen:', e);
    }
  }, [
    appIsReady,
    fontsLoaded,
    isPlayerReady,
    hasShareIntent,
    mushafRestoreHandled,
    forceReveal,
    recordSplashHidden,
  ]);

  // Initialize app with expo-audio
  useEffect(() => {
    if (initializationRef.current) {
      return;
    }

    async function prepare() {
      // @ai REPORT-ONLY boot-not-completed sentinel (§2). Write the sentinel as
      // the FIRST thing, before any await — a synchronous MMKV write that
      // survives even a hard native freeze of everything after it. Cleared once
      // boot reaches 'ready' (markBootCompleted, below). On the NEXT launch, an
      // uncleared sentinel means THIS launch hung. Observe only — no boot change.
      const rawBootVersion: unknown = Constants.expoConfig?.extra?.version;
      const bootVersion = isVersionInfo(rawBootVersion)
        ? rawBootVersion
        : undefined;
      const bootVer = bootVersion?.semanticVersion;
      const bootBuild = bootVersion?.buildNumber;
      markBootStarted(bootVer ?? 'unknown', String(bootBuild ?? 'unknown'));

      // Cold-start observability. Breadcrumb each boot phase so any later
      // crash/ANR carries the boot trail (e.g. the QARIAHV2-F "stuck on logo"
      // ANR), and fire a one-shot 'slow-cold-start' Sentry message if we blow
      // past the budget — turning the otherwise-invisible boot hang into a
      // queryable signal that names the phase it stalled in.
      let lastBootStep = 'start';
      const markBoot = (step: string): void => {
        lastBootStep = step;
        // Persist the furthest milestone synchronously so a hard wedge HERE is
        // named in the NEXT launch's boot-not-completed report (cheap MMKV set).
        markBootStep(step);
        Sentry.addBreadcrumb({category: 'boot', message: step, level: 'info'});
      };
      const slowBootWatchdog = setTimeout(
        () => {
          // Sprint 34 (S34.1) — REPORT-ONLY. 95% of field slow-cold-start
          // events stall at boot_step='catalog-ready' = inside
          // appInitializer.initialize(), but the 10s batch timeout only ever
          // named 'non-critical-batch'. Read the per-service snapshot here so
          // the event names the slow service: `slow_init_service` (a queryable
          // tag) = the first still-in-flight service at the 8s mark; the full
          // completed/in-flight lists ride in extra. Lets a future sprint build
          // the right cold-start lever with data instead of guessing.
          const initSnap = appInitializer.getInitSnapshot();
          Sentry.captureMessage('slow-cold-start', {
            level: 'warning',
            tags: {
              scope: 'cold-start',
              boot_step: lastBootStep,
              slow_init_service: initSnap.inFlight[0] ?? 'none',
            },
            extra: {
              init_in_flight: initSnap.inFlight,
              init_completed: initSnap.completed,
            },
          });
          // Diagnostic build: a stuck-on-logo hang may have the OS kill us
          // before the next natural flush, so push the event out immediately.
          if (DIAGNOSTIC_BUILD_FLAG) void Sentry.flush();
        },
        // Upstream (#303 review) names the default budget SLOW_BOOT_THRESHOLD_MS;
        // diagnostic builds tighten it to 5s so a wedged boot reports sooner.
        DIAGNOSTIC_BUILD_FLAG ? 5000 : SLOW_BOOT_THRESHOLD_MS,
      );
      try {
        markBoot('start');
        if (__DEV__)
          console.log('[App] Starting initialization with expo-audio...');

        // Initialize expo-audio service
        await expoAudioService.initialize();
        markBoot('expo-audio-ready');
        if (__DEV__) console.log('[App] expo-audio service initialized');

        // Sprint 30 (B1/B7) — defer the Mushaf font stack OFF the splash-blocking
        // path. Fire the Skia/SQLite preload AND the RN-side DigitalKhatt OTFs
        // non-awaited so the Listen landing tab (which never touches the Mushaf
        // font stack) is interactive ~2s sooner. Mushaf surfaces subscribe via
        // useMushafFontMgr and re-render when ready; worst case is a brief
        // fallback-glyph flash if the Mushaf tab is opened within ~2s of cold
        // launch (no crash — null fontMgr is guarded; initialize() is idempotent).
        // When the flag is off, the preload stays a blocking AppInitializer step
        // and the OTFs load in its 'Arabic Fonts' service (legacy behavior).
        if (isFeatureEnabled('deferMushafPreload')) {
          void (async () => {
            try {
              await Promise.all([
                mushafPreloadService.initialize(),
                Font.loadAsync({
                  DigitalKhattV1: require('@/data/mushaf/legacy/DigitalKhattQuranicV1.otf'),
                  DigitalKhattV2: require('@/data/mushaf/digitalkhatt/DigitalKhattFont.otf'),
                }),
              ]);
              if (__DEV__)
                console.log('[App] Deferred Mushaf preload complete');
            } catch (err) {
              if (__DEV__)
                console.warn('[App] Deferred Mushaf preload failed:', err);
            }
          })();
        }

        // Fetch reciter data from backend API (or fallback if killswitch active)
        markBoot('catalog-fetch-start');
        await getAllReciters();
        markBoot('catalog-ready');
        if (__DEV__) console.log('[App] Reciter data loaded');

        // Sprint 17 (S17.6) — RFC-010 catalog-version polling. No-ops when
        // branding.catalogVersionEndpoint is unset (e.g. on Bayaan upstream).
        initCatalogVersionPolling(refetchCatalogToVersion);

        // Initialize all SQLite services, adhkar, playlists, mushaf, fonts, stores, etc.
        // This blocks splash screen so everything is ready when the user sees the app
        await appInitializer.initialize();
        markBoot('app-initializer-ready');
        if (__DEV__) console.log('[App] AppInitializer complete');

        // PRE-WARM: Initialize stores BEFORE first play to prevent cold start lag
        try {
          useDownloadStore.getState();
          if (__DEV__) console.log('[App] Download store pre-warmed');

          usePlayerStore.getState();
          if (__DEV__) console.log('[App] Player store pre-warmed');
        } catch (error) {
          console.debug('[App] Failed to pre-warm stores:', error);
        }

        // Restore last session so floating player + lock screen show last track
        try {
          await restoreSession();
          markBoot('session-restored');
          if (__DEV__) console.log('[App] Session restored');
        } catch (error) {
          console.debug('[App] Failed to restore session:', error);
        }

        // Mark app as ready
        setIsPlayerReady(true);
        setAppIsReady(true);
        initializationRef.current = true;
        markBoot('ready');
        // @ai REPORT-ONLY — boot reached interactive-ready; clear the sentinel so
        // it isn't reported as incomplete on the next launch (§2).
        markBootCompleted();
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
      } finally {
        clearTimeout(slowBootWatchdog);
      }
    }

    prepare();
  }, []);

  // Set native root view background + configure Android navigation bar to match theme
  useEffect(() => {
    // QARIAHV2-C — guard against the "current activity is no longer available"
    // rejection when the OS has killed the Activity (see module-scope call above).
    void SystemUI.setBackgroundColorAsync(theme.colors.background).catch(() => {
      /* Activity may be gone (OEM-killed); benign cleanup, swallow it. */
    });

    async function setupNavigationBar() {
      if (Platform.OS === 'android') {
        try {
          if (!NavigationBarModule) {
            NavigationBarModule = await import('expo-navigation-bar').then(
              module => module.default,
            );
            RNStatusBar.setTranslucent(true);
          }

          if (NavigationBarModule) {
            await NavigationBarModule.setBackgroundColorAsync(
              theme.colors.background,
            );
            await NavigationBarModule.setButtonStyleAsync(
              isDarkMode ? 'light' : 'dark',
            );
          }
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
  useEffect(() => {
    if (!hasShareIntent || !appIsReady || !isPlayerReady) return;

    const handleShareIntent = async () => {
      try {
        const files = shareIntent.files;
        if (!files || files.length === 0) {
          resetShareIntent();
          await SplashScreen.hideAsync();
          return;
        }

        const audioFiles = files.filter(f => f.mimeType?.startsWith('audio/'));

        if (audioFiles.length === 0) {
          resetShareIntent();
          await SplashScreen.hideAsync();
          return;
        }

        const {importFile, importFiles} = useUploadsStore.getState();

        if (audioFiles.length === 1) {
          const file = audioFiles[0];
          const recitation = await importFile(
            file.path,
            file.fileName || 'Shared Audio',
          );
          resetShareIntent();
          await SplashScreen.hideAsync();
          showToast('File imported');
          SheetManager.show('organize-recitation', {
            payload: {recitation},
          });
        } else {
          const mapped = audioFiles.map(f => ({
            uri: f.path,
            name: f.fileName || 'Shared Audio',
          }));
          await importFiles(mapped);
          resetShareIntent();
          await SplashScreen.hideAsync();
          showToast(`${audioFiles.length} files imported`);
          router.push('/collection/uploads');
        }
      } catch (error) {
        console.error('[ShareIntent] Import failed:', error);
        resetShareIntent();
        await SplashScreen.hideAsync();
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

  // First-launch onboarding redirect, OR mushaf-screen restore if last open.
  // Onboarding wins over mushaf restore: a fresh-install user shouldn't be
  // dropped into a restored mushaf state. AsyncStorage read is async; gate
  // mushafRestoreHandled until both checks complete.
  // Qariah-only: upstream has no first-launch flow.
  useEffect(() => {
    if (!appIsReady || !isPlayerReady || hasShareIntent) return;

    let cancelled = false;
    // Qariah (#53/#71): this flag gates the splash, so flipping it must NEVER
    // depend solely on unbounded steps. Two such steps live in this effect:
    // the AsyncStorage `isOnboarded()` read, and the
    // `InteractionManager.runAfterInteractions` defer — the latter is starved
    // for as long as any interaction handle is held (nav transitions,
    // JS-driven animations), which a Sentry `splash-hide-timeout` event from a
    // Samsung A35 caught doing exactly that (gate still false at 17s with
    // every other gate true). The deadline bounds the WHOLE effect: the
    // redirect logic still completes whenever its async steps land, but the
    // splash gate flips by the deadline no matter what.
    const gateDeadline = setTimeout(() => {
      if (!cancelled) setMushafRestoreHandled(true);
    }, 4000);
    (async () => {
      const onboarded = await isOnboarded();
      if (cancelled) return;
      if (!onboarded) {
        router.replace('/onboarding');
        InteractionManager.runAfterInteractions(() => {
          if (!cancelled) setMushafRestoreHandled(true);
        });
        return;
      }

      const lastScreenWasMushaf = mushafSessionStore.getLastScreenWasMushaf();
      const lastReadPage = mushafSessionStore.getLastReadPage();

      // #105: a cold-start deep link wins over last-session mushaf restore. If
      // the app was launched from a share link, the user wants the link target,
      // not their previous mushaf page — pushing /mushaf here would land on top
      // of the replayed route and eject them from it. Skip the restore push and
      // let the deep-link replay own navigation; still settle the splash gate.
      if (lastScreenWasMushaf && !hasColdStartDeepLink()) {
        router.push({
          pathname: '/mushaf',
          // restored:'1' marks this as the cold-start restore destination so the
          // content-stall watchdog tags a hang here as the "won't open" variant.
          params: lastReadPage
            ? {page: String(lastReadPage), restored: '1'}
            : {restored: '1'},
        });
        InteractionManager.runAfterInteractions(() => {
          if (!cancelled) setMushafRestoreHandled(true);
        });
      } else {
        setMushafRestoreHandled(true);
      }
    })();

    return () => {
      cancelled = true;
      clearTimeout(gateDeadline);
    };
  }, [appIsReady, isPlayerReady, hasShareIntent]);

  // Hide splash once mushaf restore (if any) has settled.
  // onLayout only fires once, so this effect covers the case where
  // mushafRestoreHandled flips after the initial layout.
  useEffect(() => {
    if (
      (appIsReady &&
        fontsLoaded &&
        isPlayerReady &&
        !hasShareIntent &&
        mushafRestoreHandled) ||
      forceReveal
    ) {
      SplashScreen.hideAsync().catch(() => {});
      // @ai REPORT-ONLY — splash hidden via the late-settle path; record TTI
      // success once (guarded by splashHiddenRef) so the watchdog's denominator
      // is correct regardless of which gate completed last (§3).
      recordSplashHidden();
    }
  }, [
    appIsReady,
    fontsLoaded,
    isPlayerReady,
    hasShareIntent,
    mushafRestoreHandled,
    forceReveal,
    recordSplashHidden,
  ]);

  if (fontError) {
    SplashScreen.hideAsync();
    return (
      <View style={{flex: 1, alignItems: 'center', justifyContent: 'center'}}>
        <Text>Error loading fonts</Text>
      </View>
    );
  }

  if (setupError) {
    SplashScreen.hideAsync();
    return (
      <View style={{flex: 1, alignItems: 'center', justifyContent: 'center'}}>
        <Text>Error initializing player: {setupError.message}</Text>
      </View>
    );
  }

  // Qariah (#53): forceReveal must bypass this guard too — hiding the splash
  // while still returning null would swap an infinite splash for an infinite
  // blank window (caught in PR review). Revealing with these flags false is
  // the intended degraded state: system fonts fall back, screens render empty
  // states, and services that finish late still hydrate their stores (SQLite
  // calls against an uninitialized service throw catchable JS errors, not
  // native crashes — the accepted #53 tradeoff).
  if (!forceReveal && (!fontsLoaded || !isPlayerReady || !appIsReady)) {
    return null;
  }

  return (
    <ErrorBoundary>
      <PostHogProvider
        client={posthogClient}
        autocapture={{
          captureScreens: true,
        }}>
        {/* Qariah: the Qariah root effects run around AnalyticsConnector. */}
        <QariahRootEffects>
          <AnalyticsConnector />
        </QariahRootEffects>
        <AuthProvider>
          {/* Observes AuthContext state to emit the sign-in funnel. Renders
              null and swallows its own errors — see AuthTelemetry's header for
              why this is an observer rather than a call inside signIn(). */}
          <AuthTelemetry />
          <ThemeProvider value={navigationTheme}>
            <SafeAreaProvider>
              <ExpoAudioProvider>
                <GestureHandlerRootView
                  style={{flex: 1, backgroundColor: theme.colors.background}}
                  // @ts-ignore - RN supports this on iOS to override system theme for native UI (keyboard, menus, alerts)
                  overrideUserInterfaceStyle={isDarkMode ? 'dark' : 'light'}
                  onLayout={onLayoutRootView}>
                  {/* UserStateProvider must live inside GestureHandlerRootView */}
                  {/* because the V1RestoreModal it renders post-sign-in uses */}
                  {/* gorhom BottomSheet's GestureDetector internally. Pre-S17 */}
                  {/* this provider was a sibling of GHR; the bug only surfaced */}
                  {/* when a fresh QF sign-in produced a v1 candidate match.    */}
                  <UserStateProvider>
                    <NetworkStatusMonitor />
                    <SheetProvider>
                      <Stack
                        screenOptions={{
                          headerShown: false,
                          contentStyle: {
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
                          name="onboarding"
                          options={{headerShown: false, animation: 'fade'}}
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
                            animation: 'slide_from_right',
                            fullScreenGestureEnabled: false,
                          }}
                        />
                      </Stack>
                      <PlayerSheet />
                      <WhatsNewModal ref={whatsNewModalRef} />
                      <DevMenu whatsNewModalRef={whatsNewModalRef} />
                    </SheetProvider>
                  </UserStateProvider>
                </GestureHandlerRootView>
              </ExpoAudioProvider>
            </SafeAreaProvider>
          </ThemeProvider>
        </AuthProvider>
      </PostHogProvider>
    </ErrorBoundary>
  );
}

export default Sentry.wrap(RootLayout);
