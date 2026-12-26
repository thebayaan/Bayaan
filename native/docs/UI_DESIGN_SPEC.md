# Bayaan 4.0 — 1:1 Production UI Design Specification & Native Deviation Audit

> **Non-negotiable design mandate:** Bayaan 4.0 on Android MUST preserve the **exact** visual identity, color tokens, typography, floating pill chrome, grouped card geometry, and screen layouts of production Bayaan (`Bayaan-hifz` @ `da3e1b8f`, `preview/full-bayaan-2026`). Only the underlying runtime changes (React Native → Rust + Jetpack Compose).
>
> **Do NOT invent Material 3 defaults** (no emerald-green M3 color scheme, no flush edge-to-edge `NavigationBar`, no horizontal-tab `VerseActionsSheet`, no rectangular bordered `MiniPlayerBar`). Every hex color, dimension, corner radius, opacity, and font below is extracted verbatim from production source.

---

## 1. Complete Color Token Reference

### 1.1 Base App Color Schemes (`styles/colorSchemes.ts`, `constants/rootColors.ts`)

| Token | Light Mode (`lightColors`) | Dark Mode (`darkColors`) | Usage |
|---|---|---|---|
| `background` | `#f4f3ec` | `#050b10` | Primary screen canvas (warm cream / deep midnight navy) |
| `backgroundSecondary` | `#edebe3` | `#06151C` | Secondary recessed surfaces |
| `text` | `#06151C` | `#ffffff` | Primary ink, headings, active icons |
| `textSecondary` | `#052c39` | `#B0B0B0` | Subtitles, metadata, inactive captions |
| `textTertiary` | `#48646b` | `#888888` | Subtle labels, verse refs, eyebrows |
| `accent` | `#5645a1` | `#00623a` | Secondary brand accent |
| `tertiary` | `#5645a1` | `#ba5b37` | Tertiary accent |
| `secondary` | `#f0f0f0` | `#1c1a1e` | Neutral fill |
| `light` | `#f4f4f4` | `#242326` | Light neutral tint |
| `card` | `#dcdeda` | `#050b10` | Legacy card / badge tint |
| `border` | `#a4a4a4` | `#332f38` | Legacy border reference |
| `error` | `#DC2626` | `#EF4444` | Destructive rows & errors |
| `shadow` | `#000000` | `#000000` | Elevation shadow color |
| Pre-theme Root (`ROOT_COLORS`) | bg `#f4f3ec` / text `#1c1c1e` / sec `#5a5a5f` | bg `#07121a` / text `#f2f2f7` / sec `#a1a1a6` | Splash / Window background before theme hydration |

### 1.2 18 User-Selectable Primary Accent Colors (`styles/colorSchemes.ts`)

Default primary accent: **`Green` (`#4CAF50`)**.

| Name | Hex | Name | Hex | Name | Hex |
|---|---|---|---|---|---|
| `Blue` | `#2196F3` | `Teal` | `#009688` | `Brown` | `#795548` |
| `Green` *(default)* | `#4CAF50` | `Cyan` | `#00BCD4` | `Pink` | `#FF4081` |
| `Red` | `#F44336` | `Indigo` | `#3F51B5` | `Lime` | `#CDDC39` |
| `Orange` | `#FF9800` | `DeepOrange` | `#FF5722` | `DeepPurple` | `#7E57C2` |
| `Purple` | `#673AB7` | `Rose` | `#E91E63` | `Slate` | `#607D8B` |
| `DeepBlue` | `#1565C0` | `Amber` | `#FFC107` | `Steel` | `#455A64` |

> **WCAG Contrast Rule (`utils/themeUtils.ts` `readableAccent`):** When rendering text (`contrast >= 4.5`) or icons (`contrast >= 3.0`) in `primary`, check WCAG contrast against the opaque background; if insufficient (e.g., `Amber`/`Lime` on light or `Purple`/`Indigo` on dark), mix `primary` toward `theme.colors.text` in steps of `1/20` (`ACCENT_STEPS = 20`) until contrast passes (falling back to `theme.colors.text`).

### 1.3 All 14 Reading Themes — App-Wide Palette (`constants/readingThemes.ts`)

Selecting a reading theme applies its colors **app-wide** (not only inside the Mushaf). Light and Dark lists are paired positionally (`Cream ↔ Navy`, `Parchment ↔ Sepia`, `White ↔ Black`, `Sage ↔ Sage`, `Rose ↔ Charcoal`, `Cool ↔ Indigo`, `Sand ↔ Amber`):

| Pair | Mode | ID | `background` | `backgroundSecondary` | `text` | `textSecondary` | `card` |
|---|---|---|---|---|---|---|---|
| 1 | Light | `default` (Cream) | `#f4f3ec` | `#edebe3` | `#06151C` | `#052c39` | `#dcdeda` |
| 1 | Dark | `dark-default` (Navy) | `#050b10` | `#06151C` | `#ffffff` | `#B0B0B0` | `#050b10` |
| 2 | Light | `parchment` | `#f5e6c8` | `#eddcba` | `#2c1810` | `#5a3a28` | `#e5d4b2` |
| 2 | Dark | `dark-sepia` | `#140f0a` | `#1c1610` | `#d4c4a8` | `#8a7a60` | `#140f0a` |
| 3 | Light | `white` | `#ffffff` | `#f5f5f5` | `#1a1a1a` | `#666666` | `#eeeeee` |
| 3 | Dark | `oled` (Black) | `#000000` | `#0a0a0a` | `#e8e8e8` | `#808080` | `#000000` |
| 4 | Light | `sage` | `#e8ebe4` | `#dfe3db` | `#1c2b1e` | `#4a5c4e` | `#d5d9d0` |
| 4 | Dark | `dark-sage` | `#141a16` | `#1a221c` | `#c0ccc2` | `#6e7e70` | `#141a16` |
| 5 | Light | `rose` | `#f5ece8` | `#ede2dd` | `#241a18` | `#6b4f47` | `#e3d8d3` |
| 5 | Dark | `charcoal` | `#1a1a1a` | `#222222` | `#e0e0e0` | `#888888` | `#1a1a1a` |
| 6 | Light | `cool` | `#eef0f2` | `#e4e7ea` | `#1a1d21` | `#5a5f66` | `#d9dce0` |
| 6 | Dark | `indigo` | `#0e0c18` | `#141120` | `#d8d4e8` | `#7a74a0` | `#0e0c18` |
| 7 | Light | `sand` | `#f0d59a` | `#e8c888` | `#1a0800` | `#5c3418` | `#e0c07a` |
| 7 | Dark | `dark-amber` | `#150e04` | `#1e1508` | `#e8d4a8` | `#8a6e48` | `#150e04` |

### 1.4 Mushaf Semantic Overlays (Tajweed, Rewayah Diffs, Allah Highlight, Verse Annotations)

#### Tajweed Rules & Rewayah Diffs (`constants/tajweedColors.ts`)

- **Dark-mode transform:** Only the colour sample and swatches in Mushaf settings are lightened (HSL `+30%` lightness, `+10%` saturation) in dark themes. Painted Quran text keeps the canonical colours in every theme.
- **Whole-word Rewayah Diff Background:** `REWAYAH_DIFF_BACKGROUND = rgba(255, 107, 53, 0.3)` (background block only — keeps foreground free for `silah` `#8A4FFF`).

| Rule Group | Rule Keys | Light Hex |
|---|---|---|
| Necessary Madd (6) | `madda_necessary` | `#BF0100` |
| Obligatory Madd (4–5) | `madda_obligatory_mottasel`, `madda_obligatory_monfasel` | `#FF3EAE` |
| Permissible Madd (2/4/6) | `madda_permissible` | `#F47215` |
| Normal Madd (2) | `madda_normal`, `custom-alef-maksora` | `#C38A07` |
| Nasalization (Ghunnah) | `ghunnah`, `idgham_ghunnah`, `idgham_shafawi`, `ikhafa`, `ikhafa_shafawi`, `iqlab` | `#0CBF71` |
| Qalqala | `qalaqah` | `#57CFFF` |
| Tafkhim / Idgham w/o Ghunnah | `tafkhim`, `idgham_mutajanisayn`, `idgham_mutaqaribayn`, `idgham_wo_ghunnah` | `#0088C7` |
| Silent letters | `slnt`, `ham_wasl`, `laam_shamsiyah` | `#AAAAAA` |
| Silah (Bazzi/Qumbul) | `silah` | `#8A4FFF` |

#### Allah-Name Highlight (`constants/mushafAllahHighlight.ts`)

| ID | Light Hex | Dark Hex |
|---|---|---|
| `gold` *(default)* | `#A86A00` | `#F6C453` |
| `emerald` | `#1F7A52` | `#68D391` |
| `blue` | `#2B6CB0` | `#63B3ED` |
| `rose` | `#C05669` | `#FC8181` |

#### Verse Highlights & Persistent Bookmark Tint (`types/verse-annotations.ts`)

| Token | Value | Notes |
|---|---|---|
| `yellow` | `rgba(255, 243, 176, 0.3)` | Highlight swatch 1 |
| `green` | `rgba(184, 240, 192, 0.3)` | Highlight swatch 2 |
| `blue` | `rgba(176, 212, 255, 0.3)` | Highlight swatch 3 |
| `orange` | `rgba(255, 212, 176, 0.3)` | Highlight swatch 4 |
| `purple` | `rgba(212, 176, 255, 0.3)` | Highlight swatch 5 |
| `BOOKMARK_HIGHLIGHT_COLOR` | `rgba(64, 190, 190, 0.34)` | **Dedicated teal tint** for bookmarked verses; explicit highlight overrides it |

### 1.5 Adhkar Broad Tag & 27 Super-Category Colors

- **12 Broad Tags (`constants/adhkarColors.ts`):** `daily #4F46E5`, `prayer #059669`, `protection #7C3AED`, `health #10B981`, `travel #F59E0B`, `food #EF4444`, `social #EC4899`, `nature #06B6D4`, `spiritual #8B5CF6`, `home #F97316`, `clothing #6366F1`, `general #6B7280`.
- **27 Super-Categories (`services/database/AdhkarDatabaseService.ts`):**
  - **Main (13):** `morning-adhkar #F59E0B` (L), `evening-adhkar #4F46E5` (R), `salah #059669` (L), `before-sleep #6366F1` (R), `after-salah #10B981` (L), `waking-up #F97316` (R), `salawat #EC4899` (L), `praises-of-allah #8B5CF6` (R), `istighfar #06B6D4` (L), `nightmares #7C3AED` (R), `protection-of-iman #7C3AED` (L), `difficulties-happiness #F59E0B` (R), `quranic-duas #0D9488` (L).
  - **Other (14):** `names-of-allah #8B5CF6` (L), `clothes #6366F1` (L), `lavatory-wudu #6B7280` (R), `adhan-masjid #059669` (L), `home #F97316` (R), `istikharah #8B5CF6` (L), `gatherings #EC4899` (R), `food-drink #EF4444` (L), `travel #F59E0B` (R), `nature #06B6D4` (L), `social-interactions #EC4899` (R), `hajj-umrah #F59E0B` (L), `marriage-children #EC4899` (R), `death #6B7280` (L).

### 1.6 Hifz Heat & Monochrome Studio Colors (`constants/hifzColors.ts`, `constants/hifzStudioColors.ts`)

- **Collection › Reading › Hifz Accent:** `HIFZ_ACCENT_TEAL = #0D9488`
- **4-Tier Heat Palette (WCAG AA >= 4.5:1 across all 14 reading themes):**

| Tier | Light FG | Dark FG | Light Mushaf Ink | Light Band Alpha | Dark Band Alpha |
|---|---|---|---|---:|---:|
| `red` | `#B91C1C` | `#FF6B6B` | `#D32F2F` | `0.20` | `0.26` |
| `orange` | `#9A4407` | `#F59E0B` | `#C2590A` | `0.18` | `0.24` |
| `yellow` | `#785600` | `#EAB308` | `#9A7200` | `0.18` | `0.22` |
| `green` | `#0D6B47` | `#34D399` | `#158056` | `0.14` | `0.18` |

- **Hifz Studio Monochrome Shell (`getHifzStudioColors`):** `canvas = theme.background`, `surface = groupedCardColor(theme)`, `brand/ctaBg = theme.text`, `brandOnFill/ctaFg = theme.background`, `textSecondary = ink(0.62 light / 0.64 dark)`, `textMuted = ink(0.42)`, `activityHeatmap` 5-step ink alphas: Light `[0.06, 0.18, 0.38, 0.65, 0.92]`, Dark `[0.07, 0.20, 0.40, 0.68, 0.95]`.

### 1.7 Verse Share Card Tokens (`components/share/shareCardConstants.ts`)

- **Canvas:** `CARD_WIDTH = 1080px`, `CARD_PADDING = 60px`, `CARD_CONTENT_WIDTH = 960px`, `CARD_TOP_PADDING = 50px`, `CARD_HEADER_BOTTOM_GAP = 40px`, `CARD_VERSE_BOTTOM_GAP = 30px`, `CARD_BOTTOM_PADDING = 40px`, `CARD_SURAH_GAP = 30px`.
- **Typography:** `CARD_VERSE_FONT_SIZE = 48px` (`lineHeight = 1.8`), `CARD_BASMALLAH_FONT_RATIO = 0.85`, `CARD_HEADER_NAME_RATIO = 0.4`, `CARD_WATERMARK_FONT_SIZE = 22px`, `CARD_WATERMARK_ICON_SIZE = 28px`, `CARD_WATERMARK_GAP = 8px`.
- **Light:** `background #f4f3ec`, `text #06151C`, `secondary #052c39`, `divider #052c39`.
- **Dark:** `background #050b10`, `text #e8e8e8`, `secondary #B0B0B0`, `divider #B0B0B0`.
- **Bayaan Starburst Logo SVG `d` (viewBox `0 0 1023 872`):**
  ```text
  M1023 480.093H671.123L996.615 346.416L972.669 288.1L641.861 423.97L892.693 169.029L847.815 124.853L604.737 371.902L739.646 52.616L681.644 28.0892L543.008 356.172V0H479.992V351.951L346.343 26.3902L288.039 50.314L423.88 381.219L168.993 130.307L124.827 175.222L371.823 418.352L52.6049 283.414L28.0833 341.428L356.096 480.093H0V543.123H436.346L381.139 599.247L238.064 748.133L282.943 792.309L418.263 651.314L418.291 651.287L479.992 588.531V667.044V872H543.008V586.778L599.12 641.997L747.975 785.101L792.141 740.213L651.177 604.864L651.149 604.837L588.407 543.123H666.903H1023V480.093Z
  ```

---

## 2. Typography, 20-Language Font Matrix & Script Safety Guardrails

### 2.1 Bundled UI Type Scale (`utils/themeUtils.ts`)

Base scale at 375pt phone width (clamped at `PHONE_SCALE_CAP` so tablets do not inflate fonts):

| Token | Base Size (`sp`) | Font Family (Latin / Cyrillic) | Font Family (`ar`, `ur`, `fa`) | Font Family (`bn`, `hi`, `ha`, `uz`, `ml`, `ta`) |
|---|---:|---|---|---|
| `headingSize` | `30` | `Manrope-Bold` | `IBMPlexSansArabic-Bold` | OS System Sans (`FontFamily.Default`) |
| `subheadingSize` | `18` | `Manrope-Bold` / `SemiBold` | `IBMPlexSansArabic-Bold` / `SemiBold` | OS System Sans |
| `bodySize` | `16` | `Manrope-Regular` | `IBMPlexSansArabic-Regular` | OS System Sans |
| `mediumSize` | `14` | `Manrope-SemiBold` / `Medium` | `IBMPlexSansArabic-SemiBold` / `Medium` | OS System Sans |
| `smallSize` | `12` | `Manrope-Regular` / `SemiBold` | `IBMPlexSansArabic-Regular` / `SemiBold` | OS System Sans |
| `captionSize` | `10` | `Manrope-Medium` / `SemiBold` | `IBMPlexSansArabic-Medium` / `SemiBold` | OS System Sans |
| `arabicSize` | `20` | `UthmanicHafs1Ver18` / `ScheherazadeNew` | `UthmanicHafs1Ver18` / `ScheherazadeNew` | `UthmanicHafs1Ver18` / `ScheherazadeNew` |

> **CRITICAL SCRIPT GUARDRAIL (`i18n/languages.ts` `NO_LETTER_SPACING_SCRIPTS`):**
> Scripts `Arab`, `Beng`, `Deva`, `Taml`, `Mlym`, `Thaa` MUST ALWAYS receive `letterSpacing = 0.sp`. Never apply positive/negative letter spacing to cursive or Indic scripts!

### 2.2 Complete 20-Language Registry (`origin/feat/global-localization-engine:i18n/languages.ts`)

| Code | Endonym | English | Dir | Script | Digits | `uiFont` | Strategy | `allowsLetterSpacing` | `bilingualContent` | `understandsArabic` |
|---|---|---|---|---|---|---|---|---|---|---|
| `en` | English | English | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `ar` | العربية | Arabic | `rtl` | `Arab` | `arab` | `plexSansArabic` | `bundled` | `false` | `ar` | `true` |
| `id` | Bahasa Indonesia | Indonesian | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `ur` | اردو | Urdu | `rtl` | `Arab` | `latn` | `plexSansArabic` | `bundled` | `false` | `en` | `false` |
| `tr` | Türkçe | Turkish | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `fr` | Français | French | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `bn` | বাংলা | Bengali | `ltr` | `Beng` | `beng` | `system` | `systemFallback` | `false` | `en` | `false` |
| `ms` | Bahasa Melayu | Malay | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `fa` | فارسی | Persian | `rtl` | `Arab` | `arabext` | `plexSansArabic` | `bundled` | `false` | `en` | `false` |
| `es` | Español | Spanish | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `de` | Deutsch | German | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `ru` | Русский | Russian | `ltr` | `Cyrl` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `hi` | हिन्दी | Hindi | `ltr` | `Deva` | `latn` | `system` | `systemFallback` | `false` | `en` | `false` |
| `sw` | Kiswahili | Swahili | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `ha` | Hausa | Hausa | `ltr` | `Latn` | `latn` | `system` | `systemFallback` | `true` | `en` | `false` |
| `uz` | O‘zbek | Uzbek | `ltr` | `Latn` | `latn` | `system` | `systemFallback` | `true` | `en` | `false` |
| `bs` | Bosanski | Bosnian | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `nl` | Nederlands | Dutch | `ltr` | `Latn` | `latn` | `manrope` | `bundled` | `true` | `en` | `false` |
| `ml` | മലയാളം | Malayalam | `ltr` | `Mlym` | `latn` | `system` | `systemFallback` | `false` | `en` | `false` |
| `ta` | தமிழ் | Tamil | `ltr` | `Taml` | `latn` | `system` | `systemFallback` | `false` | `en` | `false` |

---

## 3. Core Android Surface, Pill & Card Primitives

### 3.1 Android Floating Pill Surface (`components/FrostedView.tsx`)

Shared by **BottomTabBar** (`components/BottomTabBar.tsx`), **FloatingPlayer (Mini-Player)** (`components/player/v2/FloatingPlayer/index.tsx`), and **Adhkar Floating Player** (`components/adhkar/AdhkarSessionPlayer.tsx`):
- **Shape:** `CircleShape` / `RoundedCornerShape(100.dp)` (`overflow: hidden`)
- **Fill:** `theme.colors.card` (light `#dcdeda`, dark `#050b10`; native follows the reading theme's card)
- **Border:** `1.dp`, `theme.text @ 10%`
- **Elevation:** `shadowElevation = 8.dp`, `shadowColor = #000000`
- **iOS:** blur (`FrostedView`) or system glass instead of the solid fill.

### 3.2 Floating Pill Bottom Tab Bar (`components/BottomTabBar.tsx`, `utils/constants.ts`)

- **Placement:** `Alignment.BottomCenter` floating overlay (`padding(start = 10.dp, end = 10.dp)` + `navigationBarsPadding()`, `bottomMargin = 0.dp`).
- **Height:** `TAB_BAR_HEIGHT = 55.dp` (Android). Inner row `paddingHorizontal = 8.dp`, each tab `paddingVertical = 7.dp`.
- **Tabs:** 5 core tabs (`Home`, `Surahs`, `Search`, `Collection`, `Settings`) — or 6 when Hifz tab is enabled (`Home`, `Surahs`, `Search`, `Hifz`, `Collection`, `Settings`).
- **Icons:** Fixed `22.dp` icon box (`Surahs` `QuranIcon` renders at `22 * 1.2 = 26.4.dp` inside the fixed box so labels stay aligned). Active color = `theme.text` (filled variant); Inactive = `theme.text @ 50%` (outline variant).
- **Labels:** `10.sp`, `marginTop = 3.dp`; Active = `Manrope-SemiBold`, `theme.text @ 85%`; Inactive = `Manrope-Medium`, `theme.text @ 50%`.
- **Scrollable content clearance:** All tab screens add bottom content padding so lists scroll smoothly underneath the floating tab bar + mini-player without clipping.
- **Tablet Adaptation (`width >= 768.dp`):** Replace bottom tab bar & floating mini-player with `TabletSidebar` (icon rail `< 900.dp`, labelled rail `>= 900.dp`) hosting `TabletDockedPlayer` at bottom.

### 3.3 Floating Capsule Mini-Player (`components/player/v2/FloatingPlayer/index.tsx`)

- **Placement:** Floating capsule positioned `8.dp` above the floating tab bar (`bottom = 55.dp + navBarInset + 8.dp`, `left/right = 10.dp`). Hidden on `/mushaf` and on Tablets.
- **Surface:** the floating pill of §3.1 (`height ≈ 50.dp`, full capsule).
- **Layout (concentric geometry):**
  - `paddingStart = 7.dp`, `paddingEnd = 14.dp`, `paddingVertical = 7.dp`, `gap = 10.dp`.
  - **Avatar:** `36.dp × 36.dp` circular (`CircleShape`) reciter portrait — sits `7.dp` from top, bottom, and start edge so it is perfectly concentric with the `50.dp` capsule (`radius = 25`, `25 - 7 = 18 = 36/2`).
  - **Text Column (`gap = 2.dp`):**
    - Title: `13.sp`, `Manrope-SemiBold`, `theme.text @ 85%`, `maxLines = 1`.
    - Subtitle (Reciter): `11.sp`, `Manrope-Medium`, `theme.textSecondary @ 45%`, `maxLines = 1`.
  - **Trailing Control:** Single `34.dp × 34.dp` transparent tap button (NO colored circle background, NO top `LinearProgressIndicator`, NO skip-next button!) showing `20.dp` Play/Pause icon in `theme.text` (or spinner while `loading`/`buffering`).
- **Interaction:** Tap body or swipe up expands smoothly into Full Player.

### 3.4 Grouped 24dp Continuous Card System (`components/settings/SettingsList.tsx`, `CollectionPanel.tsx`)

Used consistently across **Settings**, **Collection**, **Home Collections Panel**, **Home Reading Row**, **Reciter of the Day**, and **Surah Panel Lists**:

- **Card Shape:** `RoundedCornerShape(24.dp)` (continuous/squircle curve), `marginHorizontal = 16.dp`.
- **Card Fill (`groupedCardColor`):**
  - Light mode: `#ffffff`
  - Dark mode: `rgba(255, 255, 255, 0.07)`
- **Section Header:** `12.sp`, `Manrope-SemiBold`, `theme.text @ 55%`, sentence case, `marginStart = 16.dp`, `marginBottom = 8.dp` (`HEADER_GAP`). Gap between sections: `22.dp` (`SECTION_GAP`).
- **Row Metrics:** `minHeight = 56.dp`, `paddingHorizontal = 16.dp` (`SETTINGS_ROW_INSET`), `paddingVertical = 10.dp`, `gap = 16.dp`, leading icon `21.dp`, trailing chevron `18.dp` (`theme.text @ 35%`, mirrored in RTL).
- **Artwork Panel Rows (`CollectionPanel`):** `PANEL_ART_SIZE = 48.dp`, `PANEL_ART_RADIUS = 8.dp` (concentric: `24 - 16 = 8.dp`), `PANEL_ART_GAP = 12.dp`, `PANEL_ROW_VERTICAL = 8.dp` (total 64dp tall), extra `8.dp` top/bottom padding on first/last row.
- **Hairline Divider (`groupedSeparatorColor`):** `1px` / `0.5.dp`, `theme.text @ 14%`, inset past leading icon (`53.dp`) or leading artwork (`76.dp`), ending `16.dp` from trailing edge.

---

## 4. Screen-by-Screen Layout & Component Specifications

### 4.1 Home Screen (`app/(tabs)/(a.home)/index.tsx`, `JumpBackIn.tsx`, `DiscoverSections.tsx`, `HomeShelves.tsx`)

Vertical scroll layout with `16.dp` horizontal margins (`HOME_MARGIN`):
1. **Bayaan Now Hero Cover:** Full-bleed/rounded contextual scene artwork (`assets/images/bayaan-now/`), Hijri date + time-of-day greeting, contextual primary recommendation (e.g., Surah Al-Kahf on Friday, Al-Mulk at night, Morning/Evening Adhkar) with 1-tap play pill.
2. **Jump Back In (`JumpBackIn.tsx`):**
   - Section title + `Clear` action when tracks exist.
   - Horizontal shelf (`paddingHorizontal = 16.dp`, `gap = 8.dp`): `AdhkarNowPlayingCard` tile (when active) + `RecentReciterCard` tiles.
   - Below shelf (`marginTop = 14.dp`): `ReadingRow` inside `PanelRow` (`48.dp` `SurahGradientMesh` `MESH_PALETTES[4]` book art + `Page X` `15sp SemiBold` + `Continue reading {Surah}` `13sp Regular` + `3.dp` progress bar `page / 604` in `theme.text` over `theme.text @ 10%` + chevron).
3. **Your Reciters (`DiscoverSections.tsx`):** Horizontal scroll of `74.dp` round reciter avatars (`cell width = 86.dp`, `12.5sp SemiBold` 2-line centered name) ending with `74.dp` circular `All reciters` chevron button (or `CollectionEmptyPanel` when empty).
4. **Find Something New:**
   - 2 equal side-by-side `DiscoverTile` cards (`height = 124.dp`, `borderRadius = 26.dp`, `gap = 10.dp`, `SurahGradientMesh` palettes 1 & 2, `padding = 14.dp`):
     - Left: 3 overlapping `34.dp` featured reciter faces + **All reciters** (`16sp Bold`) + count subtitle (`12.5sp Medium`).
     - Right: `38×38.dp` `radius = 12.dp` glass shuffle icon + **Surprise me** + subtitle.
   - Below (`marginTop = 10.dp`): **Reciter of the Day** `PanelRow` (`48.dp` round avatar + eyebrow `12sp SemiBold` + name `15sp SemiBold` + `34.dp` height pill `theme.text @ 8%` with `11dp` play icon & surah name `13sp Bold`).
5. **Adhkar Shelf:** Horizontal `AdhkarBentoCard` items (`142.dp × 100.dp`, `gap = 10.dp`) with `See all` action.
6. **Explore by Rewayah:** Horizontal `RewayatCard` items (`132.dp × 110.dp`).
7. **Collections Panel:** Single grouped `PanelRow` card listing curated reciter collections, each row showing 2 overlapping `40.dp` reciter faces (`32%` overlap), title `15sp SemiBold`, reciter count `13sp Regular`, chevron.
8. **Your Playlists Shelf:** Horizontal `PlaylistCard` squares (`118.dp × 118.dp`).

### 4.2 Surahs Tab & `SurahItem` (`components/SurahItem.tsx`)

- **Continue Reading Hero Card** at top + Juz/Surah/Page switcher + Card/List toggle.
- **`SurahItem` Standard List Row:** `paddingVertical = 8.dp`, `paddingStart = 12.dp`:
  - Leading `60.dp × 45.dp` calligraphy glyph box using `SurahNames` (`surah_names.ttf`, `20sp`).
  - Title `{id}. {name}` (`13sp Manrope-Bold`; renders with `GradientText` when active track!) + `14.dp` heart if loved.
  - Secondary row: `12.dp` download badge / `CircularProgress` + English meaning (`11sp Manrope-Medium`, `textSecondary`).
  - Revelation chip: `paddingHorizontal = 5.dp`, `paddingVertical = 1.dp`, `radius = 3.dp`, fill `theme.card @ 80%`, `13.dp` Makkah/Madinah icon + `9sp Medium` label (or Rewayah subtitle when shown inside a reciter/playlist).
  - Trailing `optionsZone` (`50–70.dp`): animated 3-bar `NowPlayingIndicator` when current track, else `18.dp` `more-horizontal`.
- **`SurahItem` Panel Variant (`panel = true`):** Renders inside `CollectionPanel` with `48.dp` `SurahCover` (`8.dp` radius) and single-line `{meaning} · {N verses}`.
- **Tablet Table Variant (`tableColumns = true`):** `SurahTableHeader` + `16sp` title, `13sp` subtitle, `130.dp` Revelation column, `80.dp` Verses column.

### 4.3 Mushaf Reader Chrome & Page Canvas (`components/mushaf/constants.ts`, `main.tsx`, `MushafPlayerBar.tsx`)

- **Top Overlay Chrome (toggles with tap):**
  - Leading `BackButton` | Centered `headerBox` pill (`background: theme.text @ 6%`, `borderRadius: 10.dp`) showing Surah display name + `chevron-down` + subtitle `Page X · Juz Y · Rewayah` (tap opens `MushafSearchView`) | Trailing `ReaderOptionsIcon` (opens `MushafLayoutSheet`).
- **15-Line Mushaf Page Metrics (`getMushafLayout`):**
  - Phone Portrait: `paddingHorizontal = 8.dp` (`4.dp` if height < 700), `paddingTop = 130.dp` (`95.dp` compact), `paddingBottom = 100.dp` (`70.dp` compact), `LINES_PER_PAGE = 15`.
  - Font Size Scaling: `fontSize ≈ contentWidth × 0.053` (Digital Khatt `PAGE_WIDTH = 17000`, `FONTSIZE = 1000`, `× 0.9` render factor).
  - Bottom Diacritic Overflow: extend canvas vertically by `canvasBottomOverflow = ceil(fontSize)` below line 15 so deep tails/low meem/tanween never clip.
  - Short Page Centering: Pages `1`, `2`, and the last page, `604`, center their line block vertically inside `contentHeight` (disabled in phone landscape scroll).
  - Page Edge Decoration (Book Layout): alternating `PAGE_EDGE_INNER_MARGIN = 2.dp` (gutter) and `PAGE_EDGE_OUTER_MARGIN = 14.dp` (outer edge); symmetric on single-page tablet portrait.
  - Page Margin Labels: Top Surah & Juz labels at `paddingTop - 30.dp`; Bottom page number at `paddingBottom - 35.dp` (fullscreen) or centered in bottom book gutter.
  - Phone Landscape: Zoomed-in `ScrollView` where `baseLineHeight = fontSizeEst × 2.1`, horizontal swipe turns pages.
  - Tablet Landscape Dual Spread: `facingPages = true`, `facingGap = 12.dp`, each page capped at `IPAD_MAX_PAGE_WIDTH_LANDSCAPE = 640.dp` (portrait single cap `720.dp`, `paddingHorizontal = 24.dp`, `READING_COLUMN_MAX_WIDTH = 680.dp`).
  - Ornamental Surah Header (`SkiaSurahHeader`): `quran-common.ttf` banner frame squished `scaleY = 0.85` + centered `SurahNameV4` glyph.
- **Bottom `MushafPlayerBar` (`height = 52.dp`, `paddingHorizontal = 8.dp`):**
  - **Idle:** `[Search 36×36]` — `[Play 42×42 r12 (text @ 10%)] [Mic 42×42 r12] [Temp clock 42×42 r12*] [Hifz book 42×42 r12*]` — `[••• 36×36]` *(Hifz buttons shown when recitation available & rewayah == hafs)*.
  - **Active (Audio):** Row 1 `[Stop 36×36]` — `[PrevAyah <<] [Play/Pause 38×38] [NextAyah >>]` — `[••• 36×36]`; Row 2 centered `11sp Manrope-Medium textSecondary` `{Surah} S:A`.
  - **Reciting (Hifz):** `[Stop]` — `[NextAyah << (if hidden)] [NextWord < (if hidden)] [Live Mic]` — `[Eye / Eye-Off]`; Row 2 live status text.
  - **Error:** Single-line message (`text @ 70%`) + `Change reciter` pill (`text @ 8%`, `radius = 10.dp`).

### 4.4 Verse Actions Sheet (`components/sheets/VerseActionsSheet.tsx`)

- **Container:** `background = theme.colors.background`, `borderTopLeft/RightRadius = 20.dp`, hairline top/side border `theme.text @ 8%`, drag handle `40.dp × 2.5.dp` (`theme.text @ 30%`), `paddingHorizontal = 20.dp`.
- **Header (Menu State):** Centered Surah Name (`18sp Manrope-Bold`, `theme.text`) + Verse Ref (`13sp Manrope-Medium`, `theme.textTertiary`, e.g., `2:255` or `2:255–257 · Warsh`).
- **4 Stacked Grouped Cards** (`borderRadius = 24.dp` continuous, `marginBottom = 12.dp`, fill Light `theme.text @ 5%` / Dark `#ffffff @ 7%`, hairline divider `theme.text @ 14%` inset `16.dp`, row `paddingVertical = 12.dp`, `paddingHorizontal = 16.dp`, text `14sp Manrope-SemiBold`, `18–19.dp` leading icon):
  1. **LISTEN:** `Play from here` / `Play selection` · `Repeat`
  2. **STUDY:** `Bookmark` / `Remove bookmark` · `Highlight` / `Remove highlight` · `Add Note`
  3. **EXPLORE:** `Translation` · `Tafseer` *(single verse)* · `Theme` *(single)* · `Word by Word` *(single)* · `Word Study` · `Similar Verses` *(if present)* · `Shared Phrases` *(if present)*
  4. **SHARE:** `Copy` · `Share`
- **Drill-In Sub-Screens (`SHEET_HEIGHT_FRACTION = 0.85`):** Tapping any row animates (`250ms easeInEaseOut`) into a dedicated sub-screen inside the same sheet with a top `< Back` row (`13sp SemiBold`) and optional settings shortcut. **Never a horizontal tab bar.**

### 4.5 Full Audio Player (`components/player/v2/PlayerContent/index.tsx`, `Header.tsx`, `ControlButtons/index.tsx`)

- **Full-Screen Canvas:** Edge-to-edge `QuranView` (verse-by-verse reader synced to follow-along timestamps) or `QueueList` (when Queue toggled) painted on `readingColors.background`. Tapping any verse toggles **Immersive Mode** (300ms opacity fade hiding Top Header & Bottom Controls).
- **Top Floating Frosted Card (`headerOverlay`):**
  - `position: absolute`, `top = statusBarInset + 4.dp`, `left/right = 16.dp`, `minHeight = 54.dp` (`46.dp` tablet).
  - `borderRadius = 38.dp` continuous, hairline border `theme.text @ 10%`, frosted translucent backdrop.
  - Left `44.dp` circular pill (`chevron-down` / `xmark`) · Center `SurahNameQCF` calligraphy (`20sp`, `maxWidth = 200.dp`) · Right `44.dp` circular pill (`more-horizontal` → `PlayerOptionsSheet`).
- **Bottom Floating Frosted Card (`controlsOverlay`):**
  - `position: absolute`, `bottom = 20.dp` (+ nav bar inset), `left/right = 16.dp`, `borderRadius = 38.dp` continuous, hairline border `theme.text @ 10%`, `paddingHorizontal = 14.dp`, `paddingTop = 14.dp`.
  - Stacked inside:
    1. `TrackInfo` (Surah display name, Reciter name, Rewayah badge, Love heart button)
    2. `PlaybackControls` (Seek scrubber with elapsed/remaining localized timestamps + Prev / Play-Pause / Next)
    3. `ControlButtons` row (`justifyContent: space-evenly`, `paddingVertical = 10.dp`) — **exact 7 buttons in order:**
       1. `MushafLayout` (`44.dp` circular frosted button, `ReaderOptionsIcon`)
       2. `Speed` (`44×44.dp`, `radius = 14.dp`, active bg `theme.text @ 8%`, text `13sp Manrope-SemiBold`, localized decimal e.g. `١٫٢٥x`)
       3. `Repeat` (`none` → `queue` → `track`, `RepeatIcon` / `RepeatOneIcon`)
       4. `SleepTimer` (`TimerIcon`, filled when active)
       5. `Ambient` (`AmbientIcon`, filled when active → opens `AmbientSoundsSheet`)
       6. `FollowAlong` (`locate-outline`, `opacity = 0.35` when unavailable, active bg when locked)
       7. `Queue` (`44.dp` circular frosted button, `QueueIcon`, toggles `QueueList` in place of `QuranView`)
    - **Active controls:** phone `theme.text` glyph on `theme.text @ 8%` (`ControlButtons/index.tsx`), tablet `primary` glyph on `primary @ 12%` (`tablet/PlayerParts.tsx`).

---

## 5. Explicit Audit of Current `bayaan-native` UI Deviations to Fix

Every deviation below was verified directly against `bayaan-native/android/app/src/main/java/com/bayaan/nativeapp/ui/**` @ `975090b`:

| Component (`bayaan-native`) | Current Prototype Implementation | Production `Bayaan` Spec (Required 1:1 Fix) | Owner |
|---|---|---|---|
| `ui/theme/BayaanTheme.kt` | Invented Emerald `#0E5A46` + Gold `#B38632` M3 palette; Light bg `#F7F8F6`, Dark bg `#0C1210`; only 4 reading themes; uses `FontFamily.SansSerif` | Exact Light `#f4f3ec`/`#06151C`, Dark `#050b10`/`#ffffff`, all **14 Reading Themes** applied app-wide, 18 Primary Accents with `readableAccent()`, bundled `Manrope` + `IBMPlexSansArabic` + system fallback per §2.2 | `@android-mushaf-ui` / Wave 2 UI |
| `ui/navigation/BayaanNavHost.kt` | Flush edge-to-edge Material 3 `NavigationBar` docked inside `Scaffold.bottomBar` | Floating capsule `BottomTabBar` (`height = 55.dp`, `radius = 100.dp`, `horizontalMargin = 10.dp`, elevation `8.dp`, card fill, `text @ 10%` border) overlaid at bottom; `TabletSidebar` >= `768.dp` | Wave 2 UI |
| `ui/player/MiniPlayerBar.kt` | Rectangular `18.dp` corner M3 card with top `LinearProgressIndicator`, `1.dp` border, `44.dp` rounded-square art, colored circular Play button + SkipNext button | Floating full-capsule pill (`50.dp` tall, `radius = 100.dp`, `8.dp` above tab bar, `10.dp` side margins, NO top progress bar, card fill with `text @ 10%` border (§3.1), NO SkipNext, concentric `36.dp` circular avatar inset `7.dp`, transparent `34.dp` play/pause button) | Wave 2 UI |
| `ui/player/FullPlayerSheet.kt` | Standard Material 3 bottom sheet with album-card audio controls | Fullscreen `QuranView` (or `QueueList`) on active reading theme + floating `38.dp` continuous frosted Top Header (`SurahNameQCF`) and Bottom Controls (`TrackInfo`, scrubber, exact 7 `ControlButtons`) + 300ms Immersive tap toggle | Wave 2 UI |
| `ui/verse/VerseActionsSheet.kt` | `PrimaryScrollableTabRow` horizontal tabs + inline 4 invented hex highlight swatches (`#E6C767`, `#67B89A`, `#72A8D8`, `#DF8B8B`) | Exact **4 stacked `24.dp` grouped cards** (**LISTEN / STUDY / EXPLORE / SHARE**) drilling into 12 full-height (`85%`) in-sheet sub-screens with `< Back` header; exact 5 pastel `rgba(..., 0.3)` highlight swatches + Bookmark Teal `rgba(64,190,190,0.34)` | `@android-mushaf-ui` / Wave 2 UI |
| `ui/mushaf/MushafScreen.kt` & `MushafCanvas.kt` | Generic M3 top app bar + basic canvas without 14 themes, Tajweed, Allah-name highlight, Rewayah diffs, Book edge decoration, dual spreads, or 4-state `MushafPlayerBar` | Exact top overlay (`Back` | centered `headerBox` pill `text @ 6%` r10 opening `MushafSearchView` | `ReaderOptionsIcon`), 15-line `getMushafLayout` metrics, `SkiaSurahHeader`, `PageEdgeDecoration`, Tajweed/Allah/Diff overlays, 4-state `52.dp` `MushafPlayerBar`, tablet spreads | `@android-mushaf-ui` |
| `ui/home/HomeScreen.kt` | Generic prototype M3 cards | Exact Bayaan Now cover + Jump Back In shelf & `ReadingRow` + Your Reciters (`74.dp` circles) + Find Something New (`124.dp` r26 `SurahGradientMesh` tiles + Reciter of the Day) + Adhkar/Rewayah/Collections/Playlists shelves | Wave 2 UI |
| `ui/surahs/SurahsScreen.kt`, `CollectionScreen.kt`, `SettingsScreen.kt`, `AdhkarScreen.kt` | Standard M3 cards/lists | Exact `SurahItem` (`SurahNames` calligraphy / `PanelRow` mode), 24dp continuous grouped cards (`SettingsList` & `CollectionPanel`), 2-column Adhkar Bento grid + `DhikrReader` Tasbih ring | Wave 2 UI |
