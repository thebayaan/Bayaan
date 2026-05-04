/**
 * Qariah v2 — Branding type declarations.
 *
 * Mirrors the runtime values in `branding.js` with full literal-narrow types
 * (matching the original `as const` shape). Values are sourced from `branding.js`
 * at runtime; this file only provides types to TypeScript callers.
 */

export declare const branding: {
  readonly appName: 'Qariah';
  readonly slug: 'qariah';
  readonly scheme: 'qariah';
  readonly bundleId: {
    readonly ios: 'com.qariah.app';
    readonly android: 'com.qariah.app';
  };
  readonly associatedDomain: string | undefined;
  readonly urls: {
    readonly home: string;
    readonly support: string;
    readonly privacy: string;
    readonly terms: string;
    readonly github: string;
    readonly shareBase: string;
  };
  readonly shareWatermark: string;
  readonly storageKeyPrefix: string;
  readonly theme: {
    readonly defaultPrimaryColor: string;
  };
  readonly assets: {
    readonly appIcon: {
      readonly iosLegacy: string;
      readonly ios: {
        readonly dark: string;
        readonly light: string;
        readonly tinted: string;
      };
      readonly androidAdaptive: {
        readonly foregroundImage: string;
        readonly backgroundColor: string;
      };
      readonly androidNotification: string;
    };
    readonly splash: {
      readonly image: string;
      readonly imageDark: string;
      readonly backgroundColor: string;
      readonly backgroundColorDark: string;
    };
  };
  readonly catalog: {
    readonly liveUrl: string;
    readonly bundledFallback: string;
  };
  readonly analytics: {
    readonly posthogApiKeyEnvVar: string;
  };
  readonly auth: {
    readonly enabled: boolean;
    readonly provider: 'qf';
    readonly qfOAuthBaseUrl: string;
    readonly qfApiBaseUrl: string;
    readonly qfClientIdEnvVar: string;
    readonly qfClientSecretEnvVar: string;
    readonly scopes: readonly string[];
  };
};

export type Branding = typeof branding;
