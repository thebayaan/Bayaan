import type {TafseerEdition} from '@/types/tafseer';

/**
 * Boot-time tafsir editions list, hand-curated and shipped in-bundle.
 *
 * RFC-009 — this static list intentionally coexists with the dynamic
 * `TafsirProvider.fetchAvailableEditions()` runtime path. The static
 * list is the no-network UI surface used by Settings → Tafsir to render
 * the picker on first launch and offline; the provider's dynamic
 * fetcher is for forks that want a server-driven editions catalog
 * (e.g. surfacing new tafaseer without an app update). Forks may
 * either: (a) keep this static list and treat `fetchAvailableEditions`
 * as a future hook, (b) replace it with a `useEffect` that calls
 * `fetchAvailableEditions`, or (c) merge both.
 *
 * Provider coverage note: Bayaan's default `QuranComTafsirProvider`
 * fetches `https://api.quran.com/api/v4/tafsirs/{id}/by_chapter/{ch}`,
 * which currently hosts exactly these 20 editions across 6 languages
 * (Arabic, Bengali, English, Kurdish, Russian, Urdu). Shipped UI
 * languages without a Quran.com v4 tafsir (id, tr, fr, ms, fa, es, de,
 * hi, sw, ha, uz, bs, nl, ml, ta) cannot be fetched via this provider
 * (`id.jalalayn` returns 404 on Quran.com v4 and is instead served by
 * alQuran.cloud as a translation edition). Supporting native tafaseer
 * for those languages will require either a multi-source `TafsirProvider`
 * or prebuilt R2-hosted compact tafseer packs (e.g.
 * `cdn.thebayaan.com/tafaseer/{id}.json.gz`) plus `home:tafseerNames`
 * locale entries.
 */
export const AVAILABLE_TAFASEER: TafseerEdition[] = [
  {
    identifier: '169',
    language: 'English',
    name: 'Ibn Kathir (Abridged)',
    englishName: 'Ibn Kathir (Abridged)',
    authorName: 'Hafiz Ibn Kathir',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '381',
    language: 'Bengali',
    name: 'Tafsir Fathul Majid',
    englishName: 'Tafsir Fathul Majid',
    authorName: 'AbdulRahman Bin Hasan Al-Alshaikh',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '16',
    language: 'Arabic',
    name: 'Tafsir Muyassar',
    englishName: 'Tafsir Muyassar',
    authorName: 'المیسر',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '165',
    language: 'Bengali',
    name: 'Tafsir Ahsanul Bayaan',
    englishName: 'Tafsir Ahsanul Bayaan',
    authorName: 'Bayaan Foundation',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '166',
    language: 'Bengali',
    name: 'Tafsir Abu Bakr Zakaria',
    englishName: 'Tafsir Abu Bakr Zakaria',
    authorName: 'King Fahd Quran Printing Complex',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '93',
    language: 'Arabic',
    name: 'Al-Tafsir al-Wasit (Tantawi)',
    englishName: 'Al-Tafsir al-Wasit (Tantawi)',
    authorName: 'Waseet',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '14',
    language: 'Arabic',
    name: 'Tafsir Ibn Kathir',
    englishName: 'Tafsir Ibn Kathir',
    authorName: 'Hafiz Ibn Kathir',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '15',
    language: 'Arabic',
    name: 'Tafsir al-Tabari',
    englishName: 'Tafsir al-Tabari',
    authorName: 'Tabari',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '164',
    language: 'Bengali',
    name: 'Tafseer ibn Kathir',
    englishName: 'Tafseer ibn Kathir',
    authorName: 'Tawheed Publication',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '90',
    language: 'Arabic',
    name: 'Al-Qurtubi',
    englishName: 'Al-Qurtubi',
    authorName: 'Qurtubi',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '168',
    language: 'English',
    name: "Ma'arif al-Qur'an",
    englishName: "Ma'arif al-Qur'an",
    authorName: 'Mufti Muhammad Shafi',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '91',
    language: 'Arabic',
    name: "السعدي Al-Sa'di",
    englishName: "السعدي Al-Sa'di",
    authorName: 'Saddi',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '170',
    language: 'Russian',
    name: "Al-Sa'di",
    englishName: "Al-Sa'di",
    authorName: 'Saddi',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '94',
    language: 'Arabic',
    name: 'Tafseer Al-Baghawi',
    englishName: 'Tafseer Al-Baghawi',
    authorName: 'Baghawy',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '157',
    language: 'Urdu',
    name: 'Fi Zilal al-Quran',
    englishName: 'Fi Zilal al-Quran',
    authorName: 'Sayyid Ibrahim Qutb',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '804',
    language: 'Kurdish',
    name: 'Rebar Kurdish Tafsir',
    englishName: 'Rebar Kurdish Tafsir',
    authorName: 'Rebar Kurdish Tafsir',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '817',
    language: 'English',
    name: 'Tazkirul Quran(Maulana Wahiduddin Khan)',
    englishName: 'Tazkirul Quran(Maulana Wahiduddin Khan)',
    authorName: 'Maulana Wahid Uddin Khan',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  },
  {
    identifier: '160',
    language: 'Urdu',
    name: 'Tafsir Ibn Kathir',
    englishName: 'Tafsir Ibn Kathir',
    authorName: 'Hafiz Ibn Kathir',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '818',
    language: 'Urdu',
    name: 'Tazkir ul Quran',
    englishName: 'Tazkir ul Quran',
    authorName: 'Maulana Wahid Uddin Khan',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
  {
    identifier: '159',
    language: 'Urdu',
    name: 'Bayan ul Quran',
    englishName: 'Bayan ul Quran',
    authorName: 'Dr. Israr Ahmad',
    format: 'text',
    type: 'tafsir',
    direction: 'rtl',
  },
];
