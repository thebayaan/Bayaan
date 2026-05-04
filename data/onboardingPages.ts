/**
 * What's-New / first-launch onboarding pages.
 *
 * Filtered + rewritten for Qariah v2: dropped pages for features hidden by
 * `config/featureFlags.ts` (adhkar, user uploads, word-by-word, colored
 * highlights, per-verse notes), and rewrote copy to lead with Qariah's
 * mission — the first Quran app celebrating contemporary female reciters.
 *
 * Upstream keeps the full page list; this is a Qariah-only edit.
 * Tracked in DIVERGENCE_LEDGER.md row "data/onboardingPages.ts".
 */

export interface OnboardingPage {
  id: string;
  icon: string;
  isCustomIcon?: boolean;
  gradientColors?: [string, string];
  title: string;
  subtitle?: string;
  description: string;
  /** The minimum app version where this page was introduced (e.g. "2.0") */
  minVersion: string;
}

export const ONBOARDING_PAGES: OnboardingPage[] = [
  {
    id: 'welcome',
    icon: 'app-icon',
    title: 'Welcome to Qariah',
    subtitle: 'Hear the Qurʾan in her voice',
    description:
      'The first Qurʾan app celebrating contemporary female reciters — bringing voices long unheard to a global audience.',
    minVersion: '2.0',
  },
  {
    id: 'reciters',
    icon: 'people-outline',
    gradientColors: ['#EC4899', '#BE185D'],
    title: 'A Curated Catalog',
    description:
      'Launching with four reciters across multiple narrations: Zaynab Talha, Muna Abdifatar, Hajar Boussaq, and Safa Ghoulem. More on the way.',
    minVersion: '2.0',
  },
  {
    id: 'mushaf',
    icon: 'book-outline',
    isCustomIcon: true,
    gradientColors: ['#3B82F6', '#1D4ED8'],
    title: 'The Mushaf',
    description:
      'A dedicated reading screen with the full Uthmani script, beautiful tajweed coloring, and an immersive reading mode.',
    minVersion: '2.0',
  },
  {
    id: 'highlighting',
    icon: 'locate-outline',
    gradientColors: ['#8B5CF6', '#6D28D9'],
    title: 'Follow Along',
    description:
      'Each ayah highlights in sync with the recitation so you never lose your place. Available for select reciters at launch, expanding soon.',
    minVersion: '2.0',
  },
  {
    id: 'memorize',
    icon: 'repeat-outline',
    isCustomIcon: true,
    gradientColors: ['#6366F1', '#4338CA'],
    title: 'Listen to Memorize',
    description:
      'Repeat a single ayah, play a range of verses, or loop an entire page. Built for hifdh and review.',
    minVersion: '2.0',
  },
  {
    id: 'ambient',
    icon: 'leaf-outline',
    isCustomIcon: true,
    gradientColors: ['#10B981', '#059669'],
    title: 'Ambient Sounds',
    description:
      'Layer calming nature soundscapes — rain, ocean, forest — over your recitation for a focused listening experience.',
    minVersion: '2.0',
  },
  {
    id: 'translations',
    icon: 'language-outline',
    isCustomIcon: true,
    gradientColors: ['#A855F7', '#7C3AED'],
    title: 'Translations & Tafseer',
    description:
      'Browse dozens of translations and scholarly commentaries in multiple languages, all downloadable for offline use.',
    minVersion: '2.0',
  },
  {
    id: 'themes',
    icon: 'color-palette-outline',
    isCustomIcon: true,
    gradientColors: ['#F43F5E', '#E11D48'],
    title: 'Thematic Highlighting',
    description:
      'Verses are color-coded by theme so you can see the structure and topics of each surah at a glance.',
    minVersion: '2.0',
  },
  {
    id: 'indopak',
    icon: 'globe-outline',
    gradientColors: ['#22D3EE', '#06B6D4'],
    title: 'IndoPak Script',
    description:
      'Switch to the IndoPak Nastaliq script in the mushaf for the style used across South Asia.',
    minVersion: '2.0',
  },
  {
    id: 'downloads',
    icon: 'download-outline',
    isCustomIcon: true,
    gradientColors: ['#14B8A6', '#0D9488'],
    title: 'Offline Downloads',
    description:
      'Download individual surahs or entire playlists so you can listen without an internet connection.',
    minVersion: '2.0',
  },
  {
    id: 'playlists',
    icon: 'list-outline',
    isCustomIcon: true,
    gradientColors: ['#F97316', '#EA580C'],
    title: 'Playlists',
    description:
      'Create custom playlists, reorder tracks, and build your own listening routines.',
    minVersion: '2.0',
  },
];
