/**
 * Bayaan app identity config.
 *
 * CJS (not ESM), so a fork's app.config.js can require() it before Expo CLI
 * transpiles (Bayaan's app.config.js does not). Config plugins must not load
 * it: forks may supply runtime values (components, providers) that Node
 * cannot run. Forks override by replacing this file; the shape is typed in
 * branding.d.ts.
 *
 * See docs/rfcs/007-app-layer-multi-tenancy.md for the design rationale.
 */
// @ai-start
/** Replaces a lazy getter on `target` with its resolved, plain value. */
function resolveOnce(target, name, value) {
  Object.defineProperty(target, name, {
    value,
    enumerable: true,
    configurable: true,
    writable: false,
  });
  return value;
}
// @ai-end

module.exports = {
  appName: 'Bayaan',
  appSlug: 'Bayaan',
  urlScheme: 'bayaan',
  bundleId: {
    ios: 'com.bayaan.app',
    android: 'com.bayaan.app',
  },
  supportUrl: 'https://thebayaan.com/support',
  termsUrl: 'https://thebayaan.com/terms',
  privacyUrl: 'https://thebayaan.com/privacy',
  shareBaseUrl: 'https://app.thebayaan.com',
  // @ai-start
  // Optional: a fork that leaves one out gets no link, not Bayaan's.
  appStoreId: '6648769980',
  githubUrl: 'https://github.com/thebayaan/Bayaan',
  // @ai-end
  emailProductName: 'Bayaan',
  catalog: {
    source: 'bundled',
    fallbackPath: undefined,
  },
  /**
   * Order + visibility of Listen-tab home rows. Bayaan's default mirrors
   * the historical hardcoded order in RecitersView.tsx for parity. Forks
   * override this to reorder, hide, or omit rows entirely.
   */
  homeRowConfig: [
    {id: 'continue-listening', enabled: true},
    {id: 'new-to-quran', enabled: true},
    {id: 'favorites', enabled: true},
    {id: 'featured', enabled: true},
    {id: 'adhkar', enabled: true},
    {id: 'follow-along', enabled: true},
    {id: 'playlists', enabled: true},
    {id: 'exclusives', enabled: true},
    {id: 'tajweed', enabled: true},
    {id: 'memorization', enabled: true},
    {id: 'hifz', enabled: true}, // @ai: the hifz coach (iOS while recitation is)
    {id: 'rewayat', enabled: true},
    {id: 'collection', enabled: true},
  ],
  // RFC-018 — community reflections. Bayaan reads reviewed QuranReflect
  // reflections through its backend (`GET /v1/qf/reflections`), so the
  // Mushaf-settings toggle (off by default), the inline card under an ayah
  // and the action-sheet row are on. A fork replaces both with its own
  // provider and component, or deletes both to turn the surface off (see
  // docs/rfcs/018-community-reflections-provider.md).
  //
  // Getters, so the modules load on first use and not while this file is
  // being evaluated: they import modules that import this file. The first
  // read replaces each getter with its plain value, so every verse row that
  // reads them later pays no require() or URL check.
  // @ai-start
  // Off (no toggle, card or action-sheet row) when no backend is configured.
  get communityReflectionsProvider() {
    const provider = require('../services/reflections/quranReflectProvider');
    return resolveOnce(
      this,
      'communityReflectionsProvider',
      provider.isQuranReflectConfigured()
        ? provider.quranReflectProvider
        : undefined,
    );
  },
  get ayahCommunityReflectionsComponent() {
    const provider = require('../services/reflections/quranReflectProvider');
    return resolveOnce(
      this,
      'ayahCommunityReflectionsComponent',
      provider.isQuranReflectConfigured()
        ? require('../components/mushaf/QuranReflectAyahReflection')
            .QuranReflectAyahReflection
        : undefined,
    );
  },
  // @ai-end
};
