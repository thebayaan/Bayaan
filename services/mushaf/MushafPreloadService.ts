import {
  Skia,
  type SkTypefaceFontProvider,
  type SkTypeface,
} from '@shopify/react-native-skia';
import {Image} from 'react-native';
import {digitalKhattDataService} from './DigitalKhattDataService';
import {quranTextService} from './QuranTextService';
import {rewayahDiffService} from './RewayahDiffService';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {migratePersistedId} from '@/services/rewayah/RewayahIdentity';

const FONT_ASSETS: Record<string, number> = {
  DigitalKhattV1: require('@/data/mushaf/legacy/DigitalKhattQuranicV1.otf'),
  DigitalKhattV2: require('@/data/mushaf/digitalkhatt/DigitalKhattFont.otf'),
  DigitalKhattIndoPak: require('@/data/mushaf/indopak/DigitalKhattIndoPak.otf'),
  QuranCommon: require('@/data/mushaf/quran-common.ttf'),
  SurahNameV4: require('@/data/mushaf/surah-name-v4.ttf'),
  SurahNameQCF: require('@/data/mushaf/surah-name-qcf.ttf'),
  ManropeSemiBold: require('@/assets/fonts/Manrope-SemiBold.ttf'),
  ManropeRegular: require('@/assets/fonts/Manrope-Regular.ttf'),
};

/**
 * Preloads everything the Mushaf screen needs at app startup (AppInitializer
 * priority 5). By the time the user navigates to the Mushaf tab, fonts and
 * DK data are available synchronously; no loading spinners.
 *
 * - DigitalKhatt SQLite data (word + layout databases)
 * - Skia TypefaceFontProvider with DK + ornamental fonts (for SkiaPage rendering)
 */
class MushafPreloadService {
  private _fontMgr: SkTypefaceFontProvider | null = null;
  private _quranCommonTypeface: SkTypeface | null = null;
  private _surahNameTypeface: SkTypeface | null = null;
  private _initialized = false;
  private _initPromise: Promise<void> | null = null;
  // Sprint 17 (S17.11 / TECH_DEBT #43) — `useSyncExternalStore` subscribers
  // so mushaf components can read fontMgr synchronously without needing a
  // useFonts fallback that races at first-mount.
  private _listeners = new Set<() => void>();

  /** Subscribe to font-preload completion. Returns an unsubscribe fn. */
  subscribe(listener: () => void): () => void {
    this._listeners.add(listener);
    return () => this._listeners.delete(listener);
  }

  private _notify(): void {
    for (const fn of this._listeners) fn();
  }

  get initialized(): boolean {
    return this._initialized;
  }

  get fontMgr(): SkTypefaceFontProvider | null {
    return this._fontMgr;
  }

  get quranCommonTypeface(): SkTypeface | null {
    return this._quranCommonTypeface;
  }

  get surahNameTypeface(): SkTypeface | null {
    return this._surahNameTypeface;
  }

  async initialize(): Promise<void> {
    if (this._initialized) return;
    if (this._initPromise) return this._initPromise;

    this._initPromise = this._doInit();
    return this._initPromise;
  }

  private async _doInit(): Promise<void> {
    // Wait for Zustand persist hydration so DK service reads the user's
    // saved rewayah rather than the default (otherwise a reloaded app with
    // Shu'bah persisted would briefly init against Hafs and never catch up).
    await waitForSettingsHydration();

    // Defensive normalization at the earliest hydration-complete point.
    // If a stale pre-canonical slug ("qaloon", "shouba", etc.) slipped
    // past the v12→v13 migration (e.g. an intermediate build that bumped
    // the version without running the slug migrator), rewrite the store
    // to the canonical slug before any reader pulls it. Keeps every
    // downstream consumer; not just the DK service; on safe values.
    const store = useMushafSettingsStore.getState();
    const normalized = migratePersistedId(store.rewayah as unknown as string);
    if (normalized !== store.rewayah) {
      store.setRewayah(normalized);
    }

    // DK data must be ready first; page lines are needed for layout computation
    await digitalKhattDataService.initialize();

    // Load rewayah diff ranges for the current rewayah, then keep in sync.
    // On switch the line-text caches and diff cache must be cleared before
    // SkiaPage re-renders so line text and highlight offsets are recomputed.
    rewayahDiffService.loadForRewayah(digitalKhattDataService.rewayah);
    digitalKhattDataService.onRewayahChange(rewayah => {
      quranTextService.clearCaches();
      rewayahDiffService.loadForRewayah(rewayah);
    });

    await this.loadSkiaFonts();

    this._initialized = true;
    this._notify();
    console.log('[MushafPreload] Initialization complete');
  }

  private async loadSkiaFonts(): Promise<void> {
    try {
      const fontMgr = Skia.TypefaceFontProvider.Make();

      for (const [family, asset] of Object.entries(FONT_ASSETS)) {
        const uri = Image.resolveAssetSource(asset).uri;
        const data = await Skia.Data.fromURI(uri);
        const typeface = Skia.Typeface.MakeFreeTypeFaceFromData(data);
        if (!typeface) {
          console.warn(
            `[MushafPreload] Failed to create typeface for ${family}`,
          );
          continue;
        }
        if (family === 'QuranCommon') this._quranCommonTypeface = typeface;
        if (family === 'SurahNameV4') this._surahNameTypeface = typeface;
        fontMgr.registerFont(typeface, family);
        console.log(
          `[MushafPreload] Registered ${family}, typeface null? ${!typeface}`,
        );
      }

      this._fontMgr = fontMgr;
    } catch (error) {
      console.warn('[MushafPreload] Failed to load Skia fonts:', error);
    }
  }
}

export const mushafPreloadService = new MushafPreloadService();

function waitForSettingsHydration(): Promise<void> {
  const persist = useMushafSettingsStore.persist;
  if (persist.hasHydrated()) return Promise.resolve();
  return new Promise<void>(resolve => {
    const unsub = persist.onFinishHydration(() => {
      unsub();
      resolve();
    });
  });
}
