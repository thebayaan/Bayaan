/**
 * Stage 2 — Playwright + Sharp Localized Store Screenshot Compositor.
 *
 * Uses headless Chromium (HarfBuzz shaping for Arabic, Urdu Nastaliq, Bengali
 * conjuncts, Turkish diacritics, and RTL/BiDi) + Sharp (opaque RGB PNG
 * flattening + exact dimension guarantee for Apple ASC & Google Play).
 *
 * Supported sizes (--sizes):
 *   iphone-69    1320x2868  (iOS APP_IPHONE_69, scales to 6.7"/6.5")
 *   ipad-13      2064x2752  (iOS APP_IPAD_PRO_3GEN_129)
 *   play-phone   1080x1920  (Google Play Phone)
 *   play-tablet  1600x2560  (Google Play 10" Tablet)
 *   feature      1024x500   (Google Play Feature Graphic)
 *
 * Usage:
 *   npx tsx scripts/store/render-screenshots.ts --locales en,ar,ur,bn --sizes feature
 *   npx tsx scripts/store/render-screenshots.ts --locales en,ar,id,ur,tr,fr,bn,ms --sizes iphone-69,ipad-13,play-phone,feature
 */

import * as fs from 'fs';
import * as path from 'path';
import {chromium} from 'playwright';
import sharp from 'sharp';
import {
  getAppStoreDir,
  getArgValue,
  getRepoRoot,
  listStringLocales,
  loadLocaleScreenshots,
  loadLocalesMap,
  parseCsvArg,
} from './lib';
import type {
  LocaleMapEntry,
  ScreenshotSlide,
  SlideTheme,
  StoreLocaleScreenshots,
} from './lib';

export type RenderSizeId =
  | 'iphone-69'
  | 'ipad-13'
  | 'play-phone'
  | 'play-tablet'
  | 'feature';

export interface SizeSpec {
  id: RenderSizeId;
  label: string;
  width: number;
  height: number;
  kind: 'slide' | 'feature';
  hasDynamicIsland: boolean;
  scale: number;
  deviceWidthRatio: number;
  deviceAspectRatio: number;
}

export const RENDER_SIZES: Readonly<Record<RenderSizeId, SizeSpec>> = {
  'iphone-69': {
    id: 'iphone-69',
    label: 'iPhone 6.9" (1320×2868)',
    width: 1320,
    height: 2868,
    kind: 'slide',
    hasDynamicIsland: true,
    scale: 1,
    deviceWidthRatio: 0.78,
    deviceAspectRatio: 2.15,
  },
  'ipad-13': {
    id: 'ipad-13',
    label: 'iPad 13" (2064×2752)',
    width: 2064,
    height: 2752,
    kind: 'slide',
    hasDynamicIsland: false,
    scale: 1.18,
    deviceWidthRatio: 0.76,
    deviceAspectRatio: 1.33,
  },
  'play-phone': {
    id: 'play-phone',
    label: 'Google Play Phone (1080×1920)',
    width: 1080,
    height: 1920,
    kind: 'slide',
    hasDynamicIsland: false,
    scale: 0.74,
    deviceWidthRatio: 0.74,
    deviceAspectRatio: 1.92,
  },
  'play-tablet': {
    id: 'play-tablet',
    label: 'Google Play Tablet (1600×2560)',
    width: 1600,
    height: 2560,
    kind: 'slide',
    hasDynamicIsland: false,
    scale: 1.0,
    deviceWidthRatio: 0.76,
    deviceAspectRatio: 1.56,
  },
  feature: {
    id: 'feature',
    label: 'Google Play Feature Graphic (1024×500)',
    width: 1024,
    height: 500,
    kind: 'feature',
    hasDynamicIsland: false,
    scale: 1,
    deviceWidthRatio: 0,
    deviceAspectRatio: 0,
  },
};

interface ThemePalette {
  bgBase: string;
  palette: [string, string, string];
  accent: string;
  accentSoft: string;
  accentBorder: string;
  accentGlow: string;
  accentHighlight: string;
  mockupTint: string;
}

const THEME_PALETTES: Readonly<Record<SlideTheme, ThemePalette>> = {
  emerald: {
    bgBase: '#071914',
    palette: ['#10B981', '#38BDF8', '#34D399'],
    accent: '#34D399',
    accentSoft: '#A7F3D0',
    accentBorder: 'rgba(52, 211, 153, 0.42)',
    accentGlow: 'rgba(16, 185, 129, 0.25)',
    accentHighlight: 'rgba(52, 211, 153, 0.22)',
    mockupTint: 'rgba(16, 185, 129, 0.24)',
  },
  sapphire: {
    bgBase: '#081326',
    palette: ['#38BDF8', '#818CF8', '#2DD4BF'],
    accent: '#38BDF8',
    accentSoft: '#BAE6FD',
    accentBorder: 'rgba(56, 189, 248, 0.42)',
    accentGlow: 'rgba(56, 189, 248, 0.24)',
    accentHighlight: 'rgba(56, 189, 248, 0.22)',
    mockupTint: 'rgba(56, 189, 248, 0.22)',
  },
  gold: {
    bgBase: '#191309',
    palette: ['#FBBF24', '#FB923C', '#F59E0B'],
    accent: '#FBBF24',
    accentSoft: '#FDE68A',
    accentBorder: 'rgba(251, 191, 36, 0.44)',
    accentGlow: 'rgba(251, 191, 36, 0.22)',
    accentHighlight: 'rgba(251, 191, 36, 0.22)',
    mockupTint: 'rgba(251, 191, 36, 0.22)',
  },
  violet: {
    bgBase: '#140E24',
    palette: ['#A78BFA', '#E879F9', '#38BDF8'],
    accent: '#C4B5FD',
    accentSoft: '#DDD6FE',
    accentBorder: 'rgba(167, 139, 250, 0.44)',
    accentGlow: 'rgba(167, 139, 250, 0.24)',
    accentHighlight: 'rgba(167, 139, 250, 0.24)',
    mockupTint: 'rgba(167, 139, 250, 0.24)',
  },
  teal: {
    bgBase: '#071B1E',
    palette: ['#2DD4BF', '#38BDF8', '#34D399'],
    accent: '#2DD4BF',
    accentSoft: '#99F6E4',
    accentBorder: 'rgba(45, 212, 191, 0.42)',
    accentGlow: 'rgba(45, 212, 191, 0.24)',
    accentHighlight: 'rgba(45, 212, 191, 0.22)',
    mockupTint: 'rgba(45, 212, 191, 0.24)',
  },
  slate: {
    bgBase: '#0D131F',
    palette: ['#60A5FA', '#34D399', '#A78BFA'],
    accent: '#60A5FA',
    accentSoft: '#BFDBFE',
    accentBorder: 'rgba(96, 165, 250, 0.42)',
    accentGlow: 'rgba(96, 165, 250, 0.22)',
    accentHighlight: 'rgba(96, 165, 250, 0.22)',
    mockupTint: 'rgba(96, 165, 250, 0.22)',
  },
};

const STARBURST_PATH =
  'M1023 480.093H671.123L996.615 346.416L972.669 288.1L641.861 423.97L892.693 169.029L847.815 124.853L604.737 371.902L739.646 52.616L681.644 28.0892L543.008 356.172V0H479.992V351.951L346.343 26.3902L288.039 50.314L423.88 381.219L168.993 130.307L124.827 175.222L371.823 418.352L52.6049 283.414L28.0833 341.428L356.096 480.093H0V543.123H436.346L381.139 599.247L238.064 748.133L282.943 792.309L418.263 651.314L418.291 651.287L479.992 588.531V667.044V872H543.008V586.778L599.12 641.997L747.975 785.101L792.141 740.213L651.177 604.864L651.149 604.837L588.407 543.123H666.903H1023V480.093Z';

export interface RenderedImageRecord {
  locale: string;
  size: RenderSizeId;
  id: string;
  relativePath: string;
  width: number;
  height: number;
  bytes: number;
  source: 'raw' | 'mockup' | 'feature';
}

export interface RenderOptions {
  appStoreDir?: string;
  repoRoot?: string;
  outDir?: string;
  locales?: string[];
  sizes?: RenderSizeId[];
  slideIndices?: number[];
}

export interface RenderSummary {
  outDir: string;
  qaGalleryPath: string;
  images: RenderedImageRecord[];
}

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function renderTemplate(
  template: string,
  vars: Record<string, string | number>,
): string {
  return template.replace(/\{\{([A-Z0-9_]+)\}\}/g, (_, key: string) =>
    key in vars ? String(vars[key]) : '',
  );
}

function loadEmbeddedFontFaces(repoRoot: string): string {
  const fontsDir = path.join(repoRoot, 'assets', 'fonts');
  const specs: Array<{
    family: string;
    weight: number;
    file: string;
  }> = [
    {family: 'Manrope', weight: 500, file: 'Manrope-Medium.ttf'},
    {family: 'Manrope', weight: 600, file: 'Manrope-SemiBold.ttf'},
    {family: 'Manrope', weight: 700, file: 'Manrope-Bold.ttf'},
    {family: 'Manrope', weight: 800, file: 'Manrope-ExtraBold.ttf'},
    {
      family: 'IBMPlexSansArabic',
      weight: 500,
      file: 'IBMPlexSansArabic-Medium.ttf',
    },
    {
      family: 'IBMPlexSansArabic',
      weight: 600,
      file: 'IBMPlexSansArabic-SemiBold.ttf',
    },
    {
      family: 'IBMPlexSansArabic',
      weight: 700,
      file: 'IBMPlexSansArabic-Bold.ttf',
    },
    {
      family: 'ScheherazadeNew',
      weight: 400,
      file: 'ScheherazadeNew-Regular.ttf',
    },
    {
      family: 'UthmanicHafs',
      weight: 400,
      file: 'UthmanicHafs1Ver18.ttf',
    },
  ];

  const rules: string[] = [];
  for (const spec of specs) {
    const filePath = path.join(fontsDir, spec.file);
    if (!fs.existsSync(filePath)) {
      continue;
    }
    const b64 = fs.readFileSync(filePath).toString('base64');
    rules.push(
      `@font-face { font-family: '${spec.family}'; font-weight: ${spec.weight}; src: url(data:font/truetype;base64,${b64}) format('truetype'); }`,
    );
  }
  return rules.join('\n  ');
}

function getTypographyProfile(localeEntry: LocaleMapEntry): {
  fontStack: string;
  headlineLineHeight: number;
  subheadlineLineHeight: number;
  badgeLineHeight: number;
  badgeTracking: string;
  headlineScale: number;
  fgHeadlineSize: number;
  fgHeadlineLineHeight: number;
  fgSubSize: number;
  fgSubLineHeight: number;
} {
  if (localeEntry.appCode === 'ur') {
    // Nastaliq has tall ascenders/descenders and needs generous line-height
    return {
      fontStack:
        "'Noto Nastaliq Urdu', 'IBMPlexSansArabic', 'Geeza Pro', serif",
      headlineLineHeight: 1.9,
      subheadlineLineHeight: 1.95,
      badgeLineHeight: 1.8,
      badgeTracking: '0',
      headlineScale: 0.72,
      fgHeadlineSize: 34,
      fgHeadlineLineHeight: 1.9,
      fgSubSize: 17,
      fgSubLineHeight: 1.95,
    };
  }
  if (localeEntry.script === 'Arab') {
    return {
      fontStack: "'IBMPlexSansArabic', 'ScheherazadeNew', sans-serif",
      headlineLineHeight: 1.32,
      subheadlineLineHeight: 1.48,
      badgeLineHeight: 1.3,
      badgeTracking: '0',
      headlineScale: 0.92,
      fgHeadlineSize: 42,
      fgHeadlineLineHeight: 1.32,
      fgSubSize: 20,
      fgSubLineHeight: 1.5,
    };
  }
  if (localeEntry.script === 'Beng') {
    return {
      fontStack:
        "'Noto Sans Bengali', 'Kohinoor Bangla', 'Bangla Sangam MN', sans-serif",
      headlineLineHeight: 1.36,
      subheadlineLineHeight: 1.5,
      badgeLineHeight: 1.35,
      badgeTracking: '0',
      headlineScale: 0.86,
      fgHeadlineSize: 38,
      fgHeadlineLineHeight: 1.36,
      fgSubSize: 19,
      fgSubLineHeight: 1.52,
    };
  }
  return {
    fontStack: "'Manrope', -apple-system, BlinkMacSystemFont, sans-serif",
    headlineLineHeight: 1.12,
    subheadlineLineHeight: 1.36,
    badgeLineHeight: 1.2,
    badgeTracking: '0.07em',
    headlineScale: 1.0,
    fgHeadlineSize: 44,
    fgHeadlineLineHeight: 1.12,
    fgSubSize: 20,
    fgSubLineHeight: 1.4,
  };
}

function findRawScreenshot(
  appStoreDir: string,
  locale: string,
  sizeId: RenderSizeId,
  rawName: string,
): string | undefined {
  const candidates = [
    path.join(appStoreDir, 'screenshots', 'raw', locale, sizeId, rawName),
    path.join(appStoreDir, 'screenshots', 'raw', locale, 'default', rawName),
  ];
  return candidates.find(candidate => fs.existsSync(candidate));
}

function imageToDataUri(filePath: string): string {
  const ext = path.extname(filePath).toLowerCase();
  const mime =
    ext === '.jpg' || ext === '.jpeg'
      ? 'image/jpeg'
      : ext === '.webp'
        ? 'image/webp'
        : 'image/png';
  const b64 = fs.readFileSync(filePath).toString('base64');
  return `data:${mime};base64,${b64}`;
}

function buildMockupScreenHtml(
  slide: ScreenshotSlide,
  localeEntry: LocaleMapEntry,
  repoRoot: string,
): string {
  const {mockup} = slide;
  const brandName = localeEntry.appCode === 'ar' ? 'بيان' : 'Bayaan';
  const title = escapeHtml(mockup.title);
  const subtitle = escapeHtml(mockup.subtitle);
  const highlight = escapeHtml(mockup.highlight);
  const meta = escapeHtml(mockup.meta);

  let bodyHtml = '';

  if (mockup.screen === 'mushaf') {
    bodyHtml = `
      <div class="mockup-card">
        <div class="mockup-app-row">
          <div>
            <div class="mockup-title">${title}</div>
            <div class="mockup-subtitle">${subtitle}</div>
          </div>
        </div>
      </div>
      <div class="mockup-arabic-box">
        <div class="arabic-verse">
          <span class="arabic-highlight">${highlight}</span><br/>
          ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَـٰلَمِينَ ۝ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ ۝ مَـٰلِكِ يَوْمِ ٱلدِّينِ ۝ إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ ۝ ٱهْدِنَا ٱلصِّرَٰطَ ٱلْمُسْتَقِيمَ ۝ صِرَٰطَ ٱلَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ ٱلْمَغْضُوبِ عَلَيْهِمْ وَلَا ٱلضَّآلِّينَ
        </div>
      </div>`;
  } else if (mockup.screen === 'reciters') {
    let avatarHtml = '';
    if (mockup.reciterImage) {
      const reciterPath = path.join(
        repoRoot,
        'assets',
        'reciter-images',
        mockup.reciterImage,
      );
      if (fs.existsSync(reciterPath)) {
        avatarHtml = `<img class="reciter-avatar" src="${imageToDataUri(reciterPath)}" alt=""/>`;
      }
    }
    bodyHtml = `
      <div class="mockup-card">
        <div class="reciter-hero">
          ${avatarHtml}
          <div>
            <div class="mockup-title">${title}</div>
            <div class="mockup-subtitle">${subtitle}</div>
          </div>
        </div>
        <div class="waveform">
          <div class="wave-bar" style="height:28%"></div>
          <div class="wave-bar" style="height:64%"></div>
          <div class="wave-bar" style="height:44%"></div>
          <div class="wave-bar" style="height:88%"></div>
          <div class="wave-bar" style="height:56%"></div>
          <div class="wave-bar" style="height:96%"></div>
          <div class="wave-bar" style="height:48%"></div>
          <div class="wave-bar" style="height:72%"></div>
          <div class="wave-bar" style="height:36%"></div>
        </div>
      </div>
      <div class="mockup-card">
        <div class="mockup-highlight-text">${highlight}</div>
      </div>`;
  } else if (mockup.screen === 'rewayat') {
    const chips = mockup.highlight
      .split('·')
      .map(part => part.trim())
      .filter(Boolean)
      .map(
        (label, idx) =>
          `<span class="chip${idx < 2 ? ' active' : ''}">${escapeHtml(label)}</span>`,
      )
      .join('');
    bodyHtml = `
      <div class="mockup-card">
        <div class="mockup-title">${title}</div>
        <div class="mockup-subtitle">${subtitle}</div>
        <div class="chip-row">${chips}</div>
      </div>
      <div class="mockup-arabic-box">
        <div class="arabic-verse">
          <span class="arabic-highlight">وَٱلضُّحَىٰ ۝ وَٱلَّيْلِ إِذَا سَجَىٰ</span>
        </div>
      </div>`;
  } else if (mockup.screen === 'adhkar') {
    bodyHtml = `
      <div class="mockup-card">
        <div class="mockup-title">${title}</div>
        <div class="mockup-subtitle">${subtitle}</div>
      </div>
      <div class="mockup-arabic-box">
        <div class="arabic-verse">${highlight}</div>
      </div>
      <div class="tasbeeh-ring">33</div>`;
  } else if (mockup.screen === 'recitation') {
    bodyHtml = `
      <div class="mockup-card">
        <div class="mockup-title">${title}</div>
        <div class="mockup-subtitle">${subtitle}</div>
        <div class="waveform">
          <div class="wave-bar" style="height:35%"></div>
          <div class="wave-bar" style="height:75%"></div>
          <div class="wave-bar" style="height:95%"></div>
          <div class="wave-bar" style="height:52%"></div>
          <div class="wave-bar" style="height:84%"></div>
          <div class="wave-bar" style="height:44%"></div>
          <div class="wave-bar" style="height:68%"></div>
        </div>
      </div>
      <div class="mockup-card">
        <div class="mockup-highlight-text">${highlight}</div>
      </div>`;
  } else {
    bodyHtml = `
      <div class="mockup-card">
        <div class="mockup-title">${title}</div>
        <div class="mockup-subtitle">${subtitle}</div>
      </div>
      <div class="mockup-arabic-box">
        <div class="arabic-verse">تَبَارَكَ ٱلَّذِى بِيَدِهِ ٱلْمُلْكُ</div>
      </div>
      <div class="mockup-card">
        <div class="mockup-highlight-text">${highlight}</div>
      </div>`;
  }

  return `
    <div class="mockup">
      <div class="status-bar">
        <span>9:41</span>
        <span class="status-dots">
          <span class="status-dot"></span>
          <span class="status-dot"></span>
          <span class="status-dot"></span>
        </span>
      </div>
      ${bodyHtml}
      <div class="mockup-footer">
        <span>${meta}</span>
        <span class="footer-brand">${escapeHtml(brandName)}</span>
      </div>
    </div>`;
}

export function buildSlideHtml(params: {
  template: string;
  fontFaces: string;
  size: SizeSpec;
  localeEntry: LocaleMapEntry;
  slide: ScreenshotSlide;
  rawScreenshotPath?: string;
  repoRoot: string;
}): string {
  const {template, fontFaces, size, localeEntry, slide, rawScreenshotPath} =
    params;
  const theme = THEME_PALETTES[slide.theme] ?? THEME_PALETTES.emerald;
  const typo = getTypographyProfile(localeEntry);
  const s = size.scale;

  const deviceWidth = Math.round(size.width * size.deviceWidthRatio);
  const deviceHeight = Math.round(deviceWidth * size.deviceAspectRatio);

  const screenContent = rawScreenshotPath
    ? `<img class="raw-screenshot" src="${imageToDataUri(rawScreenshotPath)}" alt=""/>`
    : buildMockupScreenHtml(slide, localeEntry, params.repoRoot);

  return renderTemplate(template, {
    LANG: localeEntry.appCode,
    DIR: localeEntry.dir,
    FONT_FACES: fontFaces,
    WIDTH: size.width,
    HEIGHT: size.height,
    BG_BASE: theme.bgBase,
    FONT_STACK: typo.fontStack,
    PALETTE_0: theme.palette[0],
    PALETTE_1: theme.palette[1],
    PALETTE_2: theme.palette[2],
    ACCENT: theme.accent,
    ACCENT_SOFT: theme.accentSoft,
    ACCENT_BORDER: theme.accentBorder,
    ACCENT_GLOW: theme.accentGlow,
    ACCENT_HIGHLIGHT: theme.accentHighlight,
    MOCKUP_TINT: theme.mockupTint,
    STARBURST_PATH,
    TOP_PAD: Math.round(120 * s),
    SIDE_PAD: Math.round(72 * s),
    HEADER_GAP: Math.round(28 * s),
    DEVICE_GAP: Math.round(68 * s),
    BADGE_ICON_GAP: Math.round(14 * s),
    BADGE_PAD_Y: Math.round(14 * s),
    BADGE_PAD_X: Math.round(30 * s),
    BADGE_SIZE: Math.round(28 * s),
    BADGE_ICON_SIZE: Math.round(28 * s),
    BADGE_TRACKING: typo.badgeTracking,
    BADGE_LINE_HEIGHT: typo.badgeLineHeight,
    HEADLINE_SIZE: Math.round(92 * s * typo.headlineScale),
    HEADLINE_LINE_HEIGHT: typo.headlineLineHeight,
    SUBHEADLINE_SIZE: Math.round(
      42 * s * Math.min(1, typo.headlineScale + 0.08),
    ),
    SUBHEADLINE_LINE_HEIGHT: typo.subheadlineLineHeight,
    DEVICE_WIDTH: deviceWidth,
    DEVICE_HEIGHT: deviceHeight,
    DEVICE_RADIUS: Math.round(92 * s),
    BEZEL_SIZE: Math.round(22 * s),
    SCREEN_RADIUS: Math.round(72 * s),
    ISLAND_DISPLAY: size.hasDynamicIsland ? 'block' : 'none',
    ISLAND_TOP: Math.round(24 * s),
    ISLAND_WIDTH: Math.round(220 * s),
    ISLAND_HEIGHT: Math.round(54 * s),
    MOCKUP_TOP_PAD: Math.round((size.hasDynamicIsland ? 102 : 52) * s),
    MOCKUP_SIDE_PAD: Math.round(46 * s),
    MOCKUP_GAP: Math.round(32 * s),
    STATUS_SIZE: Math.round(30 * s),
    CARD_RADIUS: Math.round(32 * s),
    CARD_PAD: Math.round(38 * s),
    CARD_GAP: Math.round(22 * s),
    MOCKUP_TITLE_SIZE: Math.round(
      40 * s * Math.min(1, typo.headlineScale + 0.1),
    ),
    MOCKUP_SUB_SIZE: Math.round(28 * s),
    MOCKUP_HIGHLIGHT_SIZE: Math.round(32 * s),
    MOCKUP_LINE_HEIGHT: Math.max(1.35, typo.subheadlineLineHeight),
    ARABIC_SIZE: Math.round(52 * s),
    AVATAR_SIZE: Math.round(132 * s),
    CHIP_SIZE: Math.round(26 * s),
    WAVE_HEIGHT: Math.round(110 * s),
    RING_SIZE: Math.round(220 * s),
    RING_TEXT_SIZE: Math.round(64 * s),
    META_SIZE: Math.round(24 * s),
    BADGE: escapeHtml(slide.badge),
    HEADLINE: escapeHtml(slide.headline),
    SUBHEADLINE: escapeHtml(slide.subheadline),
    SCREEN_CONTENT: screenContent,
  });
}

export function buildFeatureGraphicHtml(params: {
  template: string;
  fontFaces: string;
  localeEntry: LocaleMapEntry;
  screenshots: StoreLocaleScreenshots;
}): string {
  const {template, fontFaces, localeEntry, screenshots} = params;
  const typo = getTypographyProfile(localeEntry);
  const fg = screenshots.featureGraphic;
  const firstSlide = screenshots.slides[0];

  return renderTemplate(template, {
    LANG: localeEntry.appCode,
    DIR: localeEntry.dir,
    FONT_FACES: fontFaces,
    FONT_STACK: typo.fontStack,
    STARBURST_PATH,
    BRAND_NAME: escapeHtml(localeEntry.appCode === 'ar' ? 'بيان' : 'Bayaan'),
    BRAND_TRACKING: localeEntry.script === 'Latn' ? '0.02em' : '0',
    BADGE_LINE_HEIGHT: typo.badgeLineHeight,
    FG_HEADLINE_SIZE: typo.fgHeadlineSize,
    FG_HEADLINE_LINE_HEIGHT: typo.fgHeadlineLineHeight,
    FG_SUB_SIZE: typo.fgSubSize,
    FG_SUB_LINE_HEIGHT: typo.fgSubLineHeight,
    PHONE_TILT: localeEntry.dir === 'rtl' ? 4 : -4,
    BADGE: escapeHtml(fg.badge),
    HEADLINE: escapeHtml(fg.headline),
    SUBHEADLINE: escapeHtml(fg.subheadline),
    PREVIEW_TITLE: escapeHtml(firstSlide?.mockup.title ?? 'Al-Fatihah'),
    PREVIEW_META: escapeHtml(firstSlide?.mockup.subtitle ?? 'Juz 1'),
  });
}

function buildQaGalleryHtml(
  template: string,
  records: RenderedImageRecord[],
  localesByCode: Map<string, LocaleMapEntry>,
): string {
  const groupedByLocale = new Map<string, RenderedImageRecord[]>();
  for (const record of records) {
    const list = groupedByLocale.get(record.locale) ?? [];
    list.push(record);
    groupedByLocale.set(record.locale, list);
  }

  const sections: string[] = [];
  for (const [locale, items] of groupedByLocale.entries()) {
    const info = localesByCode.get(locale);
    const bySize = new Map<RenderSizeId, RenderedImageRecord[]>();
    for (const item of items) {
      const list = bySize.get(item.size) ?? [];
      list.push(item);
      bySize.set(item.size, list);
    }

    const sizeBlocks: string[] = [];
    for (const [sizeId, sizeItems] of bySize.entries()) {
      const spec = RENDER_SIZES[sizeId];
      const figures = sizeItems
        .map(
          item => `
          <figure>
            <img src="${escapeHtml(item.relativePath)}" alt="${escapeHtml(item.locale)} ${escapeHtml(item.id)}" loading="lazy"/>
            <figcaption>
              <span>${escapeHtml(item.id)}</span>
              <span>${item.width}×${item.height} · ${item.source}</span>
            </figcaption>
          </figure>`,
        )
        .join('');

      sizeBlocks.push(`
        <div class="size-group">
          <div class="size-label">${escapeHtml(spec.label)}</div>
          <div class="grid${sizeId === 'feature' ? ' feature' : ''}">${figures}</div>
        </div>`);
    }

    sections.push(`
      <section class="locale-section">
        <div class="locale-header">
          <h2 class="locale-title">${escapeHtml(info?.englishName ?? locale)} (${escapeHtml(info?.endonym ?? locale)})</h2>
          <span class="pill">${escapeHtml(locale)}</span>
          <span class="pill muted">${escapeHtml((info?.dir ?? 'ltr').toUpperCase())}</span>
          <span class="pill muted">ASC: ${escapeHtml(info?.asc ?? 'n/a')}</span>
          <span class="pill muted">Play: ${escapeHtml(info?.play ?? 'n/a')}</span>
        </div>
        ${sizeBlocks.join('')}
      </section>`);
  }

  return renderTemplate(template, {
    GENERATED_AT: new Date().toISOString(),
    TOTAL_IMAGES: records.length,
    LOCALE_COUNT: groupedByLocale.size,
    SECTIONS: sections.join('\n'),
  });
}

async function optimizeOpaquePng(
  pngBuffer: Buffer,
  width: number,
  height: number,
  backgroundHex: string,
): Promise<Buffer> {
  return sharp(pngBuffer)
    .resize(width, height, {fit: 'cover'})
    .flatten({background: backgroundHex})
    .png({compressionLevel: 9, palette: false})
    .toBuffer();
}

async function launchChromium() {
  if (process.env.PLAYWRIGHT_CHROME_PATH) {
    return chromium.launch({
      executablePath: process.env.PLAYWRIGHT_CHROME_PATH,
    });
  }
  try {
    return await chromium.launch();
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    if (!message.includes("Executable doesn't exist")) {
      throw err;
    }
    // Fall back to system Chrome when Playwright's bundled browser isn't installed locally
    return chromium.launch({channel: 'chrome'});
  }
}

export async function renderStoreScreenshots(
  options: RenderOptions = {},
): Promise<RenderSummary> {
  const repoRoot = options.repoRoot ?? getRepoRoot();
  const appStoreDir = options.appStoreDir ?? getAppStoreDir(repoRoot);
  const outDir =
    options.outDir ?? path.join(appStoreDir, 'screenshots', 'dist');

  const templatesDir = path.join(appStoreDir, 'screenshots', 'templates');
  const slideTemplate = fs.readFileSync(
    path.join(templatesDir, 'slide.html'),
    'utf8',
  );
  const featureTemplate = fs.readFileSync(
    path.join(templatesDir, 'feature-graphic.html'),
    'utf8',
  );
  const qaTemplate = fs.readFileSync(
    path.join(templatesDir, 'qa-gallery.html'),
    'utf8',
  );

  const localesMap = loadLocalesMap(appStoreDir);
  const localesByCode = new Map(
    localesMap.locales.map(entry => [entry.appCode, entry]),
  );

  const availableLocales = listStringLocales(appStoreDir).filter(locale =>
    fs.existsSync(
      path.join(appStoreDir, 'strings', locale, 'screenshots.json'),
    ),
  );
  const requestedLocales = options.locales;
  const selectedLocales = requestedLocales
    ? availableLocales.filter(l => requestedLocales.includes(l))
    : availableLocales;

  if (selectedLocales.length === 0) {
    throw new Error('No matching locales found for screenshot rendering.');
  }

  const selectedSizes: RenderSizeId[] = options.sizes ?? [
    'iphone-69',
    'ipad-13',
    'play-phone',
    'feature',
  ];

  const fontFaces = loadEmbeddedFontFaces(repoRoot);
  const records: RenderedImageRecord[] = [];
  fs.mkdirSync(outDir, {recursive: true});

  const browser = await launchChromium();
  try {
    for (const sizeId of selectedSizes) {
      const sizeSpec = RENDER_SIZES[sizeId];
      if (!sizeSpec) {
        throw new Error(
          `Unknown render size "${sizeId}". Valid sizes: ${Object.keys(RENDER_SIZES).join(', ')}`,
        );
      }

      const context = await browser.newContext({
        viewport: {width: sizeSpec.width, height: sizeSpec.height},
        deviceScaleFactor: 1,
      });
      const page = await context.newPage();

      try {
        for (const locale of selectedLocales) {
          const localeEntry = localesByCode.get(locale);
          if (!localeEntry) {
            throw new Error(
              `Locale "${locale}" is missing from locales.map.json.`,
            );
          }
          const screenshots = loadLocaleScreenshots(locale, appStoreDir);

          if (sizeSpec.kind === 'feature') {
            const html = buildFeatureGraphicHtml({
              template: featureTemplate,
              fontFaces,
              localeEntry,
              screenshots,
            });
            await page.setContent(html, {waitUntil: 'load'});
            await page.evaluate(async () => {
              await document.fonts.ready;
            });

            const rawPng = await page.screenshot({
              type: 'png',
              clip: {
                x: 0,
                y: 0,
                width: sizeSpec.width,
                height: sizeSpec.height,
              },
            });
            const optimized = await optimizeOpaquePng(
              Buffer.from(rawPng),
              sizeSpec.width,
              sizeSpec.height,
              '#071914',
            );

            const relPath = path.join(locale, 'feature', 'feature-graphic.png');
            const absPath = path.join(outDir, relPath);
            fs.mkdirSync(path.dirname(absPath), {recursive: true});
            fs.writeFileSync(absPath, optimized);

            records.push({
              locale,
              size: sizeId,
              id: 'feature-graphic',
              relativePath: relPath.split(path.sep).join('/'),
              width: sizeSpec.width,
              height: sizeSpec.height,
              bytes: optimized.byteLength,
              source: 'feature',
            });
            continue;
          }

          const slideIndices = options.slideIndices;
          const slidesToRender = slideIndices
            ? screenshots.slides.filter((_, idx) =>
                slideIndices.includes(idx + 1),
              )
            : screenshots.slides;

          for (const slide of slidesToRender) {
            const rawPath = findRawScreenshot(
              appStoreDir,
              locale,
              sizeId,
              slide.rawName,
            );
            const theme = THEME_PALETTES[slide.theme] ?? THEME_PALETTES.emerald;

            const html = buildSlideHtml({
              template: slideTemplate,
              fontFaces,
              size: sizeSpec,
              localeEntry,
              slide,
              rawScreenshotPath: rawPath,
              repoRoot,
            });

            await page.setContent(html, {waitUntil: 'load'});
            await page.evaluate(async () => {
              await document.fonts.ready;
            });

            const rawPng = await page.screenshot({
              type: 'png',
              clip: {
                x: 0,
                y: 0,
                width: sizeSpec.width,
                height: sizeSpec.height,
              },
            });
            const optimized = await optimizeOpaquePng(
              Buffer.from(rawPng),
              sizeSpec.width,
              sizeSpec.height,
              theme.bgBase,
            );

            const relPath = path.join(locale, sizeId, `${slide.id}.png`);
            const absPath = path.join(outDir, relPath);
            fs.mkdirSync(path.dirname(absPath), {recursive: true});
            fs.writeFileSync(absPath, optimized);

            records.push({
              locale,
              size: sizeId,
              id: slide.id,
              relativePath: relPath.split(path.sep).join('/'),
              width: sizeSpec.width,
              height: sizeSpec.height,
              bytes: optimized.byteLength,
              source: rawPath ? 'raw' : 'mockup',
            });
          }
        }
      } finally {
        await page.close();
        await context.close();
      }
    }
  } finally {
    await browser.close();
  }

  const qaGalleryPath = path.join(outDir, 'qa-gallery.html');
  fs.writeFileSync(
    qaGalleryPath,
    buildQaGalleryHtml(qaTemplate, records, localesByCode),
    'utf8',
  );

  fs.writeFileSync(
    path.join(outDir, 'render-manifest.json'),
    `${JSON.stringify(
      {
        generatedAt: new Date().toISOString(),
        totalImages: records.length,
        images: records,
      },
      null,
      2,
    )}\n`,
    'utf8',
  );

  return {
    outDir,
    qaGalleryPath,
    images: records,
  };
}

async function main(): Promise<void> {
  const argv = process.argv.slice(2);
  const locales = parseCsvArg(argv, '--locales');
  const rawSizes = parseCsvArg(argv, '--sizes');
  const rawSlides = parseCsvArg(argv, '--slides');
  const outArg = getArgValue(argv, '--out');

  const sizes = rawSizes as RenderSizeId[] | undefined;
  const slideIndices = rawSlides
    ?.map(n => Number.parseInt(n, 10))
    .filter(n => !Number.isNaN(n));

  const startedAt = Date.now();
  const summary = await renderStoreScreenshots({
    locales,
    sizes,
    slideIndices,
    outDir: outArg ? path.resolve(outArg) : undefined,
  });

  const elapsedSec = ((Date.now() - startedAt) / 1000).toFixed(2);
  console.log(
    `Rendered ${summary.images.length} image(s) in ${elapsedSec}s -> ${summary.outDir}`,
  );
  for (const img of summary.images) {
    console.log(
      `  • ${img.relativePath} (${img.width}×${img.height}, ${(img.bytes / 1024).toFixed(1)} KB, ${img.source})`,
    );
  }
  console.log(`QA Gallery: ${summary.qaGalleryPath}`);
}

if (require.main === module) {
  main().catch(err => {
    console.error(err instanceof Error ? err.message : err);
    process.exit(1);
  });
}
