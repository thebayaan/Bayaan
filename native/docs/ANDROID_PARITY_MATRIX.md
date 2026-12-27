# Bayaan 4.0 — Android Full Feature Parity Matrix, Production APIs & Asset Manifest

> **Source-of-truth audit** comparing production React Native Bayaan against the Rust + Kotlin/Compose rewrite in `thebayaan/bayaan-native`.
> Every URL, JSON schema, SQLite table, asset path, SHA-256/MD5 checksum, and byte size below is extracted **verbatim** from source — zero guessing.

> **The status columns are a snapshot** of the baseline commit `975090b` below, taken before most of the
> app was built. They were not updated since: read `[MISSING]` and `[PARTIAL]` as "missing at the start".
> The IndoPak mushaf has 604 pages today, not the 610 named below.

## Audited Repository Baseline

| Repository / Ref | Branch | Commit | Role in Audit |
|---|---|---|---|
| `Bayaan-hifz` (git worktree of `Bayaan`) | `preview/full-bayaan-2026` | `da3e1b8f` | **Primary production superset (Dec 2026):** Bayaan Now Home, IndoPak 610p, Digital Khatt 1405/1421/1441H, 8 Rewayat, Word Study (`irab-v2.db`, `gharib-v1.db`, `rasm-v1.db`, `quran-search-v1.db`), 12 Android Widgets, Android Auto, Hifz Studio & Live Recitation Tracking |
| `Bayaan` (main checkout) | `hotfix/rewayat-db-data-integrity` | `33c71b66` | Legacy May 2026 checkout; verified for legacy bundled `timestamps.db` (42.06 MB) and pre-Hifz route diff (`app/(tabs)/(a.home)/translations.tsx`) |
| `Bayaan` (`origin/feat/global-localization-engine`) | remote branch | `be55b66e` | **20-language localization registry:** `i18n/languages.ts`, `i18n/recommendedContent.ts`, and 20 locale folders × 9 JSON namespaces (`en, ar, id, ur, tr, fr, bn, ms, fa, es, de, ru, hi, sw, ha, uz, bs, nl, ml, ta`) |
| `bayaan-native` | `main` | `975090b` | Current Rust + Android Jetpack Compose target baseline |

### Architecture Rule ("Thick Rust Core, Thin Native UI")

All domain logic, parsing, Tajweed/HarfBuzz shaping, search, catalog filtering, state machines, Khatmah/streak math, download-queue planning, Hifz alignment, and SQLite persistence belong in **Rust** (`crates/bayaan-*`, exposed via `bayaan-ffi`). Kotlin (`android/app`) stays a thin Jetpack Compose UI + Android OS bridge (Canvas draw calls, Media3 `ExoPlayer`/`MediaLibraryService`, `WorkManager` download executor, Glance/AppWidget hosts, `AudioRecord`, and RN v2→v4 storage migration reader).

### Executive Parity Scorecard (`bayaan-native` @ `975090b`)

| Subsystem | Done | Partial | Missing | Notes |
|---|---:|---:|---:|---|
| 1. Mushaf Reader | 2 | 6 | 17 | Basic `MushafScreen`/`MushafCanvas` & Rust page reader exist; missing HarfBuzz/DK shaping, 8-Rewayah runtime switching, IndoPak 610p, QCF V4 on-demand, Tajweed/Allah/Diff colors, dual spreads, auto-scroll, book edge decoration, Juz/Hizb/Sajdah |
| 2. Word Study | 1 | 5 | 6 | Rust DB adapters for `irab-v2.db`, `gharib-v1.db`, `rasm-v1.db`, `wbw-en.db`, `matching-ayah.db`, `mutashabihat.db` exist; missing WBW audio playback, cross-rewayah `dk_readings.db` word readings, root/lemma search UI, `ayah-themes.db` UI, multi-translation/tafseer downloaders |
| 3. Audio & Reciters | 0 | 5 | 17 | Media3 service, ambient mixer skeleton, queue/mini/full player exist with preview stubs; missing live Bayaan API reciters, rewayah filter, reciter detail, offline downloads, A-B repeat, playlists, loved tracks, uploads, Android Auto |
| 4. Daily & Spiritual | 0 | 1 | 9 | Stub `AdhkarScreen` exists; missing 27 super-category Bento UI, 412 dhikr DB + 425 audio files + evening overrides, Tasbih counter, Bayaan Now contextual scenes/Hijri calendar, Daily Verse, Revision Goals/Khatmah, Streaks |
| 5. Hifz & Live Recitation | 0 | 0 | 14 | Entire Hifz Studio + Tilawa v2.1 ONNX ASR + second-look judge + 604p heatmap + spot testing + weak-word heat + local self-audio unimplemented |
| 6. System & Polish | 1 | 2 | 12 | 20-language `bayaan-i18n` crate exists; missing 19 locale JSON bundles staged, Share Card 1080px renderer, 12 Android Widgets, Android Auto, Onboarding/What's New, Storage manager, Notifications, full deep-link routing, RN v2→v4 migration |

---

## 1. Complete Screen, Modal, Action Sheet & Native Module Inventory

### 1.1 Application Routes (`Bayaan-hifz/app/**` & `Bayaan/app/**`)

| Production Route (`Bayaan-hifz`) | Purpose | `bayaan-native` Counterpart | Status |
|---|---|---|---|
| `app/_layout.tsx` | Root bootstrap: fonts, DB preload, theme, player sheet host, `ActionSheetProvider`, deep links, toast, What's New modal | `MainActivity.kt` + `BayaanApplication.kt` + `BayaanNavHost.kt` | `[PARTIAL]` |
| `app/+native-intent.tsx` | Universal link & custom-scheme router (`bayaan://`, `https://app.thebayaan.com/**`, share intents) | `MainActivity.kt` (`DeepLinkTarget` for mushaf/quran only) | `[PARTIAL]` |
| `app/+not-found.tsx` | Deep-link fallback screen | None | `[MISSING]` |
| `app/(tabs)/_layout.tsx` | Floating pill `BottomTabBar` (phones) / `TabletSidebar` + `TabletDockedPlayer` (tablets >= 768dp) | `BayaanNavHost.kt` (uses flush Material3 `NavigationBar`) | `[PARTIAL]` |
| `app/(tabs)/(a.home)/index.tsx` | **Home (Bayaan Now):** Contextual scene cover + Hijri date + Jump Back In (Continue Listening + Continue Reading) + Your Reciters + Find Something New (All Reciters, Surprise Me, Reciter of the Day) + Adhkar Shelf + Explore by Rewayah + Collections Panel + Your Playlists | `ui/home/HomeScreen.kt` (minimal preview cards) | `[PARTIAL]` |
| `app/(tabs)/(a.home)/browse-all.tsx` | Browse all 224+ reciters with search, sort, Rewayah/style/source/timestamp filters (`ReciterFiltersSheet`) | None | `[MISSING]` |
| `app/(tabs)/(a.home)/browse-all-surahs.tsx` | Full Surah browser from Home | None (only `SurahsScreen` tab) | `[MISSING]` |
| `app/(tabs)/(a.home)/reciter/[id].tsx` | **Reciter Profile:** Editorial hero image, favorite toggle, Rewayah selector pill (`RewayatInfoSheet`), play/shuffle, 114-surah list with download indicators & context menus | None | `[MISSING]` |
| `app/(tabs)/(a.home)/reciter/browse.tsx` | Browse reciters filtered by specific Qira'ah/Rewayah (`teacher`, `student`, `rewayatName`) | None | `[MISSING]` |
| `app/(tabs)/(a.home)/reciters/[collection].tsx` | Curated reciter collection detail (Follow-Along, Featured, Spotlight, Rewayah collections) | None | `[MISSING]` |
| `app/(tabs)/(a.home)/playlist/[id].tsx` | User playlist detail (reorder, play all, shuffle, edit/delete, item options) | None | `[MISSING]` |
| `app/(tabs)/(a.home)/system-playlist/[id].tsx` | Curated/system playlist detail (e.g., Sleep, Ruqyah, Friday Kahf, Short Surahs) | None | `[MISSING]` |
| `app/(tabs)/(a.home)/adhkar/index.tsx` | **Adhkar Home:** 2-column Bento grid (Main 13 + Other 14 super-categories), search bar, Saved Duas button, Active Session card | `ui/adhkar/AdhkarScreen.kt` (stub list) | `[PARTIAL]` |
| `app/(tabs)/(a.home)/adhkar/[superId]/index.tsx` | Super-category dhikr list + Play All audio session | None | `[MISSING]` |
| `app/(tabs)/(a.home)/adhkar/[superId]/[dhikrId].tsx` | **DhikrReader:** Full-screen reader with Arabic/transliteration/translation, tap-anywhere Tasbih progress ring, audio playback, bookmark, copy/layout sheets | None | `[MISSING]` |
| `app/(tabs)/(a.home)/adhkar/saved/index.tsx` | Saved/favorited adhkar list | None | `[MISSING]` |
| `app/(tabs)/(a.home)/adhkar/saved/[dhikrId].tsx` | Saved dhikr reader | None | `[MISSING]` |
| `app/adhkar-playing.tsx` | Full-screen Adhkar Now-Playing audio session screen | None | `[MISSING]` |
| `app/(tabs)/(b.surahs)/index.tsx` | **Surahs Tab:** Continue Reading hero card, Juz/Surah/Hizb/Page jump, Card & List view modes, Mushaf vs Listen mode | `ui/surahs/SurahsScreen.kt` (basic list) | `[PARTIAL]` |
| `app/(tabs)/(b.surahs)/reciter/browse.tsx` | Rewayah reciter browse pushed from Surahs tab | None | `[MISSING]` |
| `app/(tabs)/(b.search)/index.tsx` | **Search & Explore:** Unified search across Surahs, Reciters, Ayah text (`quran-search-v1.db`), Roots/Lemmas, Translations, Themes, Adhkar + Explore Bento when empty + Recent Searches | `ui/search/SearchScreen.kt` (basic verse/surah search) | `[PARTIAL]` |
| `app/(tabs)/(b.search)/browse-all.tsx`, `browse-all-surahs.tsx`, `reciter/[id].tsx`, `reciter/browse.tsx`, `system-playlist/[id].tsx` | Search-tab nested navigation duplicates (in Compose single-stack `NavHost`, share canonical destinations) | None | `[MISSING]` |
| `app/(tabs)/(c.hifz)/index.tsx` (+ `collection/hifz.tsx`) | **Hifz Studio:** Monochrome studio dashboard, activity heatmap, streak, memorization ring, 4 suggested test cards (`warm_up`, `weakest_link`, `due_for_review`, `recent_focus`), active revision goals, quick actions | None | `[MISSING]` |
| `app/(tabs)/(c.hifz)/memorization.tsx` (+ `collection/hifz-memorization.tsx`) | Memorization Tracker: 604-page interactive strength heatmap + Surah/Juz/Page/Custom memorized range editor | None | `[MISSING]` |
| `app/(tabs)/(c.hifz)/goals.tsx` (+ `collection/hifz-goals.tsx`) | Revision Goals & Khatmah presets (daily/weekly/custom cadence, flexible vs portion mode, reverse order, deadlines) | None | `[MISSING]` |
| `app/(tabs)/(c.hifz)/mistakes.tsx` (+ `collection/hifz-mistakes.tsx`) | Weak-word & mistake history across takes, filterable by surah/juz, with dismiss/practice/Qari audio/self-audio replay | None | `[MISSING]` |
| `app/(tabs)/(c.hifz)/sessions.tsx` (+ `collection/hifz-sessions.tsx`) | Recitation takes & off-platform session history log | None | `[MISSING]` |
| `app/(tabs)/(c.hifz)/test-setup.tsx` (+ `collection/hifz-test-setup.tsx`) | Spot Test configuration (range picker, question count, hide mode, audio prompts) | None | `[MISSING]` |
| `app/hifz-test.tsx` | Live interactive Hifz Spot Test runner (prompt → recite/reveal → score/streak summary) | None | `[MISSING]` |
| `app/recitation-spike.tsx` | Dev/QA live ASR diagnostic harness (non-user-facing) | N/A (dev only) | `[MISSING]` |
| `app/(tabs)/(c.collection)/index.tsx` | **Collection Hub:** 3 grouped cards — Reading (Bookmarks, Highlights, Notes, Hifz), Listening (Loved, Favorite Reciters, Playlists, Downloads, Uploads), Recent Activity | `ui/collection/CollectionScreen.kt` (basic bookmarks/notes/highlights) | `[PARTIAL]` |
| `app/(tabs)/(c.collection)/collection/bookmarks.tsx` | Saved verse bookmarks (rewayah-aware jump, filter, delete) | Inline in `CollectionScreen.kt` | `[PARTIAL]` |
| `app/(tabs)/(c.collection)/collection/notes.tsx` | Verse notes (single & multi-verse range notes, search, edit) | Inline in `CollectionScreen.kt` | `[PARTIAL]` |
| `app/(tabs)/(c.collection)/collection/loved.tsx` | Loved recitations (reciter + surah + rewayah) | None | `[MISSING]` |
| `app/(tabs)/(c.collection)/collection/favorite-reciters.tsx` | Favorite reciters list & reorder/manage | None | `[MISSING]` |
| `app/(tabs)/(c.collection)/collection/playlists.tsx` | User playlists directory + create playlist | None | `[MISSING]` |
| `app/(tabs)/(c.collection)/collection/downloads.tsx` | Offline downloads grouped by reciter + storage total + delete | None | `[MISSING]` |
| `app/(tabs)/(c.collection)/collection/reciter-downloads/[reciterId].tsx` | Per-reciter downloaded surahs management | None | `[MISSING]` |
| `app/(tabs)/(c.collection)/collection/uploads.tsx` | User audio uploads (local MP3/M4A import, tag surah/verses/reciter/custom reciter, organize & play) | None | `[MISSING]` |
| `app/(tabs)/(d.settings)/index.tsx` | **Settings Hub:** Grouped 24dp cards (AppearancePicker, Reading Theme, Mushaf Settings, Translations & Tafaseer, Default Reciter, Language, Storage, Analytics/Privacy, What's New, About, Credits, Support) | `ui/settings/SettingsScreen.kt` (flat prototype controls) | `[PARTIAL]` |
| `app/(tabs)/(d.settings)/reading-theme.tsx` | 14 Reading Themes picker (7 Light ↔ 7 Dark pairs) + System toggle | None (only 4 themes in `SettingsScreen`) | `[MISSING]` |
| `app/(tabs)/(d.settings)/mushaf-settings.tsx` | Mushaf script/edition, 8 Rewayat selector, Tajweed, Allah-name highlight, Rewayah diffs, Page/Verse mode, Keep Awake, Hifz heat overlays | None | `[MISSING]` |
| `app/(tabs)/(d.settings)/translations.tsx` (+ `app/translations.tsx`, `Bayaan/app/(tabs)/(a.home)/translations.tsx`) | Translations (117 editions) & Tafaseer (20 editions) browser, download manager, language-recommended pinning, active selection | None | `[MISSING]` |
| `app/(tabs)/(d.settings)/default-reciter.tsx` & `reciter-choice.tsx` | Default reciter & rewayah preference for instant playback / widgets | None | `[MISSING]` |
| `app/(tabs)/(d.settings)/language.tsx` | 20-language UI picker with endonyms, restart/re-layout handling, recommended content prompt | Inline picker in `SettingsScreen.kt` | `[PARTIAL]` |
| `app/(tabs)/(d.settings)/storage.tsx` | Storage breakdown & cleanup (downloads, QCF fonts, timestamps cache, translations, tafaseer, ASR models, self-audio takes) | None | `[MISSING]` |
| `app/(tabs)/(d.settings)/whats-new.tsx` | Changelog / What's New (`data/changelog.json`) | None | `[MISSING]` |
| `app/(tabs)/(d.settings)/about.tsx` & `credits.tsx` | App version, licenses, QUL/Digital Khatt/AlQuran.cloud/Quran.com/Tilawa attributions, GitHub/Support/Terms/Privacy links | None | `[MISSING]` |
| `app/mushaf.tsx` & `app/mushaf/[page].tsx` | **Mushaf Reader:** Digital Khatt (1405/1421/1441H), IndoPak 610p, QCF V4, Vertical Scroll, Verse-by-Verse (`QuranView`), Dual-page Tablet Spreads, Top header pill + `MushafSearchView`, Bottom `MushafPlayerBar`, Live Recitation Mic & Hide/Peek mode | `ui/mushaf/MushafScreen.kt` + `MushafCanvas.kt` | `[PARTIAL]` |
| `app/player.tsx` | **Full Audio Player:** Fullscreen `QuranView` (or `QueueList`) on active reading theme + floating 38dp frosted Top Header (`SurahNameQCF`) & Bottom Controls (`TrackInfo`, scrubber, play/prev/next, 7 control buttons), tap toggles Immersive Mode | `ui/player/FullPlayerSheet.kt` (standard M3 sheet, no fullscreen QuranView/immersive) | `[PARTIAL]` |
| `app/quran/[surah].tsx`, `app/quran/[surah]/[ayah].tsx`, `app/reciter/[slug]/[surah].tsx` | Deep-link landing routes opening Mushaf/Player at specific Surah, Ayah, or Reciter+Surah | Partial (`quran/{surah}/{ayah}` in `MainActivity.kt`) | `[PARTIAL]` |

### 1.2 Complete Action Sheets & Modals Inventory (All 36 Registered Sheets in `components/sheets/sheets.tsx`)

| # | Sheet ID (`sheets.tsx`) | Component | Purpose | `bayaan-native` Status |
|---|---|---|---|---|
| 1 | `verse-actions` | `VerseActionsSheet` | 4-group stacked card menu (**LISTEN / STUDY / EXPLORE / SHARE**) + 12 in-sheet drill-in sub-screens (`highlight`, `note`, `share`, `similar`, `phrases`, `translation`, `tafseer`, `theme`, `wbw`, `words` [Word Study], `root` [Root Search], `community-reflections`) | `[PARTIAL]` (M3 horizontal tabs, missing Listen/Repeat/Share/Theme/Root/Phrases/Multi-verse) |
| 2 | `verse-note` | `VerseNoteSheet` | Create/edit/delete standalone note for single or multi-verse selection (rewayah-stamped) | `[PARTIAL]` (single-verse tab only) |
| 3 | `mushaf-layout` | `MushafLayoutSheet` | Live reader options: Rewayah (8), Script/Edition (DK 1405/1421/1441, IndoPak, QCF V4), Reading Mode (Page/Vertical/Verse-by-Verse), Theme (14), Tajweed, Allah-name highlight, Rewayah diffs, Font sizes, Translation/Transliteration toggles, Weak-word heat | `[MISSING]` |
| 4 | `mushaf-player-options` | `MushafPlayerOptionsSheet` | Full-height playback form: reciter/rewayah picker, verse range (start/end surah:ayah), verse repeat count, range repeat count, playback speed, delay between verses | `[MISSING]` |
| 5 | `mushaf-reciter-picker` | `MushafReciterPickerSheet` | Filterable list of timestamp-capable reciters compatible with active Mushaf rewayah | `[MISSING]` |
| 6 | `mushaf-repeat-options` | `MushafRepeatOptionsSheet` | Quick A–B repeat count picker triggered from `verse-actions` Repeat row | `[MISSING]` |
| 7 | `follow-along` | `FollowAlongSheet` | Explains / switches reciter when active reciter lacks ayah follow-along timestamps | `[MISSING]` |
| 8 | `player-options` | `PlayerOptionsSheet` | Full-player `•••` menu: Love track, Add to Playlist, Download, Open in Mushaf, View Reciter, Share link | `[MISSING]` |
| 9 | `playback-speed` | `PlaybackSpeedSheet` | Playback speed selector (`0.5x` – `2.0x`, fine increments) | `[PARTIAL]` (inline in `FullPlayerSheet`) |
| 10 | `sleep-timer` | `SleepTimerSheet` | Sleep timer presets (5/10/15/30/45/60 min, end of surah, custom) + live countdown & cancel | `[PARTIAL]` (inline in `FullPlayerSheet`) |
| 11 | `ambient-sounds` | `AmbientSoundsSheet` | 7 ambient tracks (Rain, Ocean, Forest, Stream, Wind, Thunder, Fireplace) + master toggle + per-track volume sliders | `[PARTIAL]` (basic controls in `FullPlayerSheet`) |
| 12 | `surah-options` | `SurahOptionsSheet` | Surah row `•••` menu: Play, Play Next, Add to Queue, Read in Mushaf, Love, Download, Add to Playlist, Share | `[MISSING]` |
| 13 | `rewayat-info` | `RewayatInfoSheet` | Reciter's available Rewayat & styles (`murattal`/`mojawwad`/`molim`) + follow-along badge + surah count | `[MISSING]` |
| 14 | `reciter-filters` | `ReciterFiltersSheet` | Browse Reciters filter form (Rewayah, style, follow-along available, complete 114 surahs, favorites) | `[MISSING]` |
| 15 | `favorite-reciters` | `FavoriteRecitersSheet` | Quick favorite reciters switcher | `[MISSING]` |
| 16 | `select-reciter` | `SelectReciterSheet` | Pick a reciter to play a chosen surah (from Search/Home/Surahs) | `[MISSING]` |
| 17 | `select-playlist` | `SelectPlaylistSheet` | Add surah/upload to existing playlist or create new | `[MISSING]` |
| 18 | `create-playlist` | `CreatePlaylistSheet` | Create or edit playlist name & accent color | `[MISSING]` |
| 19 | `playlist-context` | `PlaylistContextSheet` | Playlist `•••` menu: Play, Shuffle, Edit, Delete | `[MISSING]` |
| 20 | `collection-options` | `CollectionOptionsSheet` | Context options for Collection items | `[MISSING]` |
| 21 | `download-options` | `DownloadOptionsSheet` | Downloaded track/reciter actions (Play, Delete download, View Reciter) | `[MISSING]` |
| 22 | `upload-options` | `UploadOptionsSheet` | User upload actions (Play, Organize/Edit metadata, Add to Playlist, Delete) | `[MISSING]` |
| 23 | `organize-recitation` | `OrganizeRecitationSheet` | Tag user-uploaded audio with Surah, start/end ayah, title, category, reciter/custom reciter, rewayah, style | `[MISSING]` |
| 24 | `add-to-collection` | `AddToCollectionSheet` | Import local audio file or create playlist from Collection header `+` | `[MISSING]` |
| 25 | `home-card-options` | `HomeCardOptionsSheet` | Context menu on Home Continue Listening / Moment cards | `[MISSING]` |
| 26 | `adhkar-layout` | `AdhkarLayoutSheet` | Adhkar reader typography & visibility toggles (Arabic size, translation, transliteration, haptic/tap-anywhere, auto-advance) | `[MISSING]` |
| 27 | `adhkar-copy-options` | `AdhkarCopyOptionsSheet` | Copy dhikr (Arabic only, Translation only, Full with reference) | `[MISSING]` |
| 28 | `adhkar-session-options` | `AdhkarSessionOptionsSheet` | Adhkar audio session options (stop, loop, repeat count) | `[MISSING]` |
| 29 | `recitation-intro` | `RecitationIntroSheet` | First-time on-device ASR explanation + model download prompt (~76 MB) + microphone permission | `[MISSING]` |
| 30 | `which-ayah` | `WhichAyahSheet` | Disambiguation prompt when live recitation starts on a repeated/ambiguous phrase | `[MISSING]` |
| 31 | `recitation-summary` | `RecitationSummarySheet` | Post-take summary (ayat recited, accuracy, flags, peeks, stalls, duration, review mistakes CTA) | `[MISSING]` |
| 32 | `recitation-practice` | `RecitationPracticeSheet` | Focused retry loop for a flagged/weak word or ayah | `[MISSING]` |
| 33 | `recitation-mistake` | `RecitationMistakeSheet` | Single mistake word detail (expected vs heard, Qari audio prompt, self-audio replay, dismiss) | `[MISSING]` |
| 34 | `live-recitation-mistakes` | `LiveRecitationMistakesSheet` | Mid-session review of flagged words in active take | `[MISSING]` |
| 35 | `session-detail` | `SessionDetailSheet` | Full breakdown of a past recitation take or off-platform session | `[MISSING]` |
| 36 | `weak-word-detail` | `WeakWordDetailSheet` | Word mistake history, weakness tier, self-audio clips, Qari pronunciation, dismiss/practice | `[MISSING]` |
| 37* | `test-range-picker` | `TestRangePickerSheet` | Select Surah / Juz / Page / Saved Range for Hifz Spot Test (total 37 registered sheets including `home-card-options` & `adhkar-session-options` at lines 205–206!) | `[MISSING]` |
| 38* | `revision-goal` | `RevisionGoalSheet` | Create/edit Revision Goal or Khatmah preset | `[MISSING]` |
| 39* | `off-platform-session` | `OffPlatformSessionSheet` | Log manual physical-mushaf / teacher / audio-only Hifz session | `[MISSING]` |

*(Note: `sheets.tsx` registers 39 total sheets: lines 66–108 register 37 sheets and lines 205–206 register `home-card-options` and `adhkar-session-options`; `MushafSearchView` and `WhatsNewModal` are standalone overlays/modals.)*

### 1.3 Native Android Modules, Widgets & Car (`Bayaan-hifz/modules/**`)

| Native Module | Android Components (Verbatim from `AndroidManifest.xml`) | `bayaan-native` Status |
|---|---|---|
| `bayaan-widgets` (**12 Home Screen Widgets** + 2 Clock Receivers + 5 Config Activities) | `ContinueListeningReceiver`, `QuickSurahReceiver` (+ `QuickSurahConfigActivity`), `PinnedReciterReceiver` (+ `PinnedReciterConfigActivity`), `AyahOfTheDayReceiver` (+ `MidnightReceiver`), `ContinueReadingReceiver`, `TasbeehReceiver` (+ `TasbeehConfigActivity`), `RecentlyPlayedReceiver`, `LibraryShelfReceiver` (+ `LibraryShelfConfigActivity`), `BedtimeReceiver` (+ `BedtimeConfigActivity`), `ReciterSpotlightReceiver`, `AdhkarReceiver`, `BayaanNowReceiver`, `ContextClockReceiver`, `WidgetCommandActivity` | `[MISSING]` |
| `bayaan-car` (**Android Auto**) | `BayaanLibraryService` (`android.media.browse.MediaBrowserService`, `foregroundServiceType="mediaPlayback"`), `CarArtworkProvider` (`${applicationId}.bayaancar.artwork`), `automotive_app_desc.xml` | `[MISSING]` (Note: `BayaanMediaService` exists as Media3 `MediaSessionService`, needs `MediaLibraryService` browse tree + artwork provider) |
| `bayaan-restart` | `BayaanRestartModule` (cold restart after RTL/language switch) | `[PARTIAL]` (`AppCompatDelegate.setApplicationLocales` + Activity recreate in `MainActivity.kt`) |
| `bayaan-recitation` | On-device microphone + ONNX ASR runner (`RECITATION_AVAILABLE = Platform.OS === 'ios'` in RN; Android `AudioRecord` + ONNX Runtime needed for full parity) | `[MISSING]` |

---

## 2. Exact Production API Base URLs, CDNs, Audio Patterns & Verbatim JSON Schemas

> **Security note:** Secret values are never copied; only environment variable names from `.env.example` and hardcoded public URLs from source are listed.

### 2.1 Bayaan Reciters API (`services/dataService.ts`, `.env.example`)

- **Base URL:** `EXPO_PUBLIC_BAYAAN_API_URL` = `https://api.thebayaan.com`
- **Headers:**
  ```http
  Authorization: Bearer ${EXPO_PUBLIC_BAYAAN_API_KEY}
  Content-Type: application/json
  ```
- **Endpoint (paginated):**
  ```text
  GET https://api.thebayaan.com/v1/reciters?page={page}&limit=200
  ```
  Loops `page = 1..meta.total_pages`. Cache key version: `DATA_VERSION = '4'`.
- **Killswitch (optional):** `EXPO_PUBLIC_KILLSWITCH_URL` (3s timeout, fail-open). Schema: `{ "useBackendApi": boolean }`. When `false` or offline with no cache, falls back to bundled `data/reciters-fallback.json` (224 reciters).
- **Optional Fork Catalog Poll (`services/catalogVersionPoll.ts`):** `branding.catalogVersionEndpoint` (1.5s timeout, 5-min debounce) → `{ "version": number, "updated_at"?: string, "url"?: string }`.
- **Verbatim Response JSON Schema (`types/reciter.ts`, `services/dataService.ts`):**
  ```json
  {
    "data": [
      {
        "id": "string",
        "name": "string",
        "slug": "string (optional)",
        "date": "string (ISO or date)",
        "image_url": "string | null",
        "rewayat": [
          {
            "id": "string",
            "reciter_id": "string",
            "name": "string (e.g. 'Hafs An Asim')",
            "style": "murattal | mojawwad | molim",
            "server": "string (base audio URL, e.g. R2 CDN or https://server8.mp3quran.net/afs/)",
            "surah_total": 114,
            "surah_list": [1, 2, 3],
            "source_type": "string",
            "created_at": "string",
            "mp3quran_read_id": 0,
            "qdc_reciter_id": 0,
            "has_timestamps": true,
            "timestamps_surah_list": [1, 2, 3]
          }
        ]
      }
    ],
    "meta": {
      "total_pages": 2
    }
  }
  ```

### 2.2 Surah Recitation Audio Streaming & Offline Downloads (`utils/audioFileUrl.ts`, `services/downloadService.ts`)

- **Streaming URL Pattern:**
  ```text
  ${rewayat.server.replace(/\/+$/, '')}/${String(surahId).padStart(3, '0')}.mp3
  ```
  - Appends `?v=${version}` when `(rewayatId, surahId)` appears in `AUDIO_FILE_VERSIONS` (`utils/audioFileUrl.ts` — 42 specific re-encoded surah overrides across `qalun`, `warsh`, `duri`, `hafs` rewayat to bust Cloudflare R2 / HTTP caches).
  - Fallback hosts present in `data/reciters-fallback.json`: `server{6,7,8,9,10,11,12,13,14,16}.mp3quran.net` and `download.quranicaudio.com` (live API serves Cloudflare R2 CDN URLs).
- **Offline File Naming & Atomic Write (`services/downloadService.ts`):**
  - Sanitize IDs (`[^a-zA-Z0-9_-]` → `_`).
  - Filename: `${padded3}_${sanitizedReciterId}_${sanitizedRewayatId}.mp3` (legacy fallback without rewayat: `${padded3}_${sanitizedReciterId}.mp3`).
  - Download ID: `${reciterId}-${surahId}-${rewayatId}` (or `${reciterId}-${surahId}`).
  - Atomic write protocol: download to `*.part`, verify `Content-Length` match and non-zero size, then atomically rename to `.mp3`.

### 2.3 Ayah Follow-Along Timestamps CDN (`services/timestamps/TimestampFetchService.ts`, `config/branding.d.ts`)

- **Base URL:** `https://cdn.thebayaan.com/timestamps` (overrideable via `branding.timestampCdnBase`)
- **Endpoint:**
  ```text
  GET https://cdn.thebayaan.com/timestamps/${rewayatId}/${String(surahNumber).padStart(3, '0')}.json?v=2
  ```
  (`TIMESTAMP_DATA_VERSION = 2`; local cache DB is `timestamps_v5.db` — rows with `data_version < 2` are refreshed when online.)
- **Verbatim Response JSON Schema:**
  ```json
  [
    {
      "surahNumber": 1,
      "ayahNumber": 1,
      "timestampFrom": 0,
      "timestampTo": 6080,
      "durationMs": 6080
    }
  ]
  ```

### 2.4 Android Auto / Car Surah Artwork CDN (`utils/surahArtworkBase.ts`, `CarArtworkKeys.kt`)

- **Base URL:** `https://cdn.thebayaan.com/assets/car/surah/`
- **Pattern:** `https://cdn.thebayaan.com/assets/car/surah/${surahId}.png` (`surahId` 1..114, unpadded).

### 2.5 Translations API — AlQuran.cloud (`services/translation/AlQuranCloudTranslationProvider.ts`)

- **Base URL:** `https://api.alquran.cloud/v1`
- **Catalog Endpoint:**
  ```text
  GET https://api.alquran.cloud/v1/edition?format=text&type=translation
  ```
  *(117 curated editions are also shipped offline in `data/availableTranslations.ts`.)*
- **Full Edition Download Endpoint:**
  ```text
  GET https://api.alquran.cloud/v1/quran/${editionId}
  ```
- **Verbatim Response JSON Schema (`/quran/{editionId}`):**
  ```json
  {
    "code": 200,
    "status": "OK",
    "data": {
      "surahs": [
        {
          "number": 1,
          "ayahs": [
            {
              "number": 1,
              "text": "In the name of Allah, the Entirely Merciful, the Especially Merciful.",
              "numberInSurah": 1
            }
          ]
        }
      ],
      "edition": {
        "identifier": "en.sahih",
        "language": "en",
        "name": "Saheeh International",
        "englishName": "Saheeh International",
        "format": "text",
        "type": "translation"
      }
    }
  }
  ```
- **RTL Caveat:** `/quran/{id}` omits `direction`; derive `direction = 'rtl'` when `language` is in `{'ar', 'fa', 'ur', 'he', 'ps', 'sd', 'ku', 'ug', 'dv'}`.
- **Bundled Offline Translations:** `saheeh` (`data/SaheehInternational.translation-with-footnote-tags.json`), `clear-quran` (`data/clear-quran-translation.json`).

### 2.6 Tafseer API — Quran.com v4 (`services/tafseer/QuranComTafsirProvider.ts`)

- **Base URL:** `https://api.quran.com/api/v4`
- **Catalog Endpoint:**
  ```text
  GET https://api.quran.com/api/v4/resources/tafsirs
  ```
  Response: `{ "tafsirs": [{ "id": 169, "name": "...", "author_name": "...", "slug": "...", "language_name": "english" }] }`.
  *(20 curated editions are shipped in `data/availableTafaseer.ts`.)*
- **Chapter Download Endpoint (iterate `chapterNumber = 1..114`, paginated):**
  ```text
  GET https://api.quran.com/api/v4/tafsirs/${tafsirId}/by_chapter/${chapterNumber}?page=${page}
  ```
- **Verbatim Response JSON Schema:**
  ```json
  {
    "tafsirs": [
      {
        "resource_id": 169,
        "verse_key": "1:1",
        "text": "<p>HTML tafsir body...</p>"
      }
    ],
    "pagination": {
      "per_page": 10,
      "current_page": 1,
      "next_page": 2,
      "total_pages": 1,
      "total_records": 7
    }
  }
  ```
- **Grouped-Ayah Inheritance Rule:** When an entry has `text == null` or `text.trim() == ""`, it inherits the immediately preceding non-empty group leader's `text`, `group_verse_key`, `from_ayah`, and `to_ayah` (stored in `tafaseer.db`).
- **Bundled Offline Tafseer:** ID `'169'` (Ibn Kathir Abridged) from `data/ibn-kathir-tafseer-compact.json` (11,134,698 B, 1,895 compact group records `{ "s": number, "f": number, "t": number, "text": string }` expanded into `tafaseer.db` on first launch).

### 2.7 Word-by-Word Audio CDN (`services/wbw/wordAudio.ts`, `WBWDataService.ts`)

- **URL Pattern:**
  ```text
  https://audio.qurancdn.com/wbw/${String(surah).padStart(3, '0')}_${String(ayah).padStart(3, '0')}_${String(position).padStart(3, '0')}.mp3
  ```
- **Critical Bug Guardrail:** ALWAYS construct from 1-based WBW word-only `position`, **NOT** from `wbw-en.db`'s `audio_url` column (which counts waqf stop marks and shifts subsequent word audio!).
- **Known Transliteration Patches (`WBWDataService.ts`):** Override corrupted DB entries at read time:
  - `2:57:10` → `'ṭayyibāti'`
  - `5:2:20` → `'faḍlan'`
  - `24:18:6` → `'ʿalīmun'`

### 2.8 QCF V4 Tajweed Per-Page Fonts CDN (`services/mushaf/QCFFontLoader.ts`, `QCFColorPalette.ts`)

- **Base URL:** `https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf`
- **Pattern:** `https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p${page}.ttf` (`page` 1..604 unpadded, ~250 KB/page)
- **Local Cache Path:** `qcf-fonts/p${page}-v4.ttf`
- **COLR/CPAL Palette Rewriting (`QCFColorPalette.ts`):** Single downloaded TTF supports 3 modes via in-memory OpenType table patching: `'v4'` (CPAL palette 0, day Tajweed), `'v4-dark'` (CPAL palette 1, night Tajweed), `'v4-mono'` (COLR/CPAL stripped/hidden for plain ink).

### 2.9 On-Device Hifz / Recitation ASR Models (`services/recitation/recitationAssets.ts`, `v1/assets.ts`)

| Artifact | Engine | Exact URL | Exact Size (Bytes) | SHA-256 |
|---|---|---|---|---|
| Tilawa v2.1 ASR Model (default `v1`) | Tilawa v2.1 | `https://github.com/yazinsai/tilawa/releases/download/models-v2/tilawa-v2-full-c16-l128-int8-1.onnx` | `67,805,289` | `755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a` |
| Tilawa v2.1 Reference Corpus | Tilawa v2.1 | `https://raw.githubusercontent.com/yazinsai/tilawa/v2.1.0/packages/tilawa-core/assets/ref-v3.json` | `8,517,218` | `e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37` |
| Legacy Zipformer Model (`v0`) | Tilawa v0.4 | `https://github.com/yazinsai/tilawa/releases/download/zipformer-a0w-ep1-a0.5/zipformer_a0w_ep1_a05.int8.onnx` | `69,246,033` | (verify on download) |
| Legacy Zipformer Corpus (`v0`) | Tilawa v0.4 | `https://github.com/yazinsai/tilawa/releases/download/v0.3.0/zipformer_quran.json` | `5,453,439` | (verify on download) |
| Second-Look Judge (`quran-asr-small`, MIT) | Judge | `https://huggingface.co/Abdou/quran-asr-small/resolve/004f898639f3127a74eac1b898a2cb3ef0b5268d/model.int8.onnx` | `36,081,762` | (pinned HF commit `004f8986...`) |

### 2.10 Deep Links, Universal Links, Support & Analytics (`config/branding.js`, `app.config.js`, `utils/shareUtils.ts`)

- **Android Package ID / iOS Bundle ID:** `com.bayaan.app` (App Store ID `6648769980`)
- **Custom Scheme:** `bayaan://`
- **Universal Link / Share Base:** `https://app.thebayaan.com`
  - `/reciter/{slug}`
  - `/reciter/{slug}/{surah}`
  - `/quran/{surah}`
  - `/quran/{surah}/{ayah}`
  - `/mushaf/{page}`
  - `/adhkar/{superId}`
  - `/adhkar/{superId}/{dhikrId}`
- **Static Links:** `https://thebayaan.com/support`, `https://thebayaan.com/terms`, `https://thebayaan.com/privacy`, `https://github.com/thebayaan/Bayaan`
- **Telemetry (opt-in via `analyticsConsentStore`):** PostHog host `https://us.i.posthog.com` (`EXPO_PUBLIC_POSTHOG_API_KEY`) + Sentry (`EXPO_PUBLIC_SENTRY_DSN`).

### 2.11 20-Language `RECOMMENDED_CONTENT_BY_LANGUAGE` (`origin/feat/global-localization-engine:i18n/recommendedContent.ts`)

| Lang | Default Translation ID | Default Tafseer ID | Lang | Default Translation ID | Default Tafseer ID |
|---|---|---|---|---|---|
| `en` | `saheeh` (bundled) | `169` (bundled) | `de` | `de.bubenheim` | `null` |
| `ar` | `null` | `16` | `ru` | `ru.kuliev` | `170` |
| `id` | `id.indonesian` | `null` | `hi` | `hi.hindi` | `null` |
| `ur` | `ur.jalandhry` | `160` | `sw` | `sw.barwani` | `null` |
| `tr` | `tr.diyanet` | `null` | `ha` | `ha.gumi` | `null` |
| `fr` | `fr.hamidullah` | `null` | `uz` | `uz.sodik` | `null` |
| `bn` | `bn.bengali` | `164` | `bs` | `bs.korkut` | `null` |
| `ms` | `ms.basmeih` | `null` | `nl` | `nl.siregar` | `null` |
| `fa` | `fa.fooladvand` | `null` | `ml` | `ml.abdulhameed` | `null` |
| `es` | `es.garcia` | `null` | `ta` | `ta.tamil` | `null` |

---

## 3. Exact Bundled vs On-Demand Asset Manifest

### 3.1 Bundled SQLite Databases (All Required in `bayaan-native` Android APK/AAB)

#### Study, Search & WBW Databases (`Bayaan-hifz`)

| File Path in `Bayaan-hifz` | Exact Size (Bytes) | Role & Tables | Staging Target (`bayaan-native`) |
|---|---:|---|---|
| `assets/data/ayah-themes.db` | `126,976` | Ayah thematic passages | Bundle in APK `assets/db/` |
| `assets/data/gharib-v1.db` | `647,168` | Gharib al-Quran (`meta`, `sources`, `texts`, `gharib`) | Bundle in APK `assets/db/` |
| `assets/data/irab-v2.db` | `20,242,432` *(12,656,640 w/ deflate-raw PR #522)* | Per-word I'rab + 12 classical books (`meta`, `texts`, `word_irab`, `books`, `passages`, `verse_passages`) | Bundle in APK `assets/db/` |
| `assets/data/matching-ayah.db` | `126,976` | Similar/matching verses | Bundle in APK `assets/db/` |
| `assets/data/mutashabihat.db` | `294,912` | Shared phrase mutashabihat | Bundle in APK `assets/db/` |
| `assets/data/quran-search-v1.db` | `1,732,608` | Normalized form, root & lemma inverted index (`meta`, `forms`, `roots`, `lemmas`) | Bundle in APK `assets/db/` |
| `assets/data/rasm-v1.db` | `479,232` | Rasm Uthmani vs Imlaei notes (`meta`, `rasm`) | Bundle in APK `assets/db/` |
| `data/wbw/wbw-en.db` | `8,531,968` | Word-by-word English glosses, transliteration, Uthmani/IndoPak tokens | Bundle in APK `assets/db/` |
| *(Legacy only in `Bayaan`)* `assets/data/timestamps.db` | `42,057,728` | **DO NOT BUNDLE:** Superseded in `Bayaan-hifz` by on-demand R2 CDN (`cdn.thebayaan.com/timestamps`) + local `timestamps_v5.db` cache | On-demand CDN |

#### Digital Khatt 8-Rewayat & IndoPak SQLite Databases (`data/mushaf/digitalkhatt/`, verified via `rewayahDataManifest.ts`)

| File Basename | Exact Size (Bytes) | SHA-256 (Verbatim) | MD5 (Verbatim) |
|---|---:|---|---|
| `digital-khatt-v2.db` (Hafs) | `3,297,280` | `d6f5ffbd13ed208d735a8cf569b8b889993f8f086e55f7354533ae4f784d3798` | `53c536a769d8a05eebb1f5229d01f966` |
| `dk_readings.db` (Cross-rewayah word variants) | `1,556,480` | `eeea3fdbc3b2976c8d9d3c75747511a396cd5878091c5bdb9ccfe990c106e720` | `bd5626863acf0061f62359c5cc15e6c5` |
| `dk_words_bazzi.db` | `3,305,472` | `4cd66022127aef9c059d0197548e65ef93c28e19021de4476f846cedcf138099` | `634ac32cd1e70a891c13f76d4f856290` |
| `dk_words_doori.db` | `3,346,432` | `2b6a35a3dc0c385a99b08901df399a2c7c50e5268c022f0a2ad352accb48d829` | `891a18a77bd74f035ca257b8d2ee19c6` |
| `dk_words_indopak.db` | `3,301,376` | `3f7a2170fa784e06e1418f85fd265d9907c1c8244e4432857f391e7dccc0bbd4` | `545a71b4ffb8001b9a26058486467bb8` |
| `dk_words_qaloon.db` | `3,321,856` | `ecf5cf88a3379bb35b0e54bab91c20a1b4900715e03749d371fc455e3b6358e5` | `9fb3d2ab3094ae0a947fc995348726d3` |
| `dk_words_qumbul.db` | `3,305,472` | `25d64ef5f443f78d7187dc6c3bb5fcdc83bbd475d445e84606461c4eeed45f3c` | `1c0f4806a36c27044eba587f85e5db9f` |
| `dk_words_shouba.db` | `3,297,280` | `25f3c178e4b7018e2f3adde10442576a05cac816b5bcb2ee1a1dc667e1319a70` | `b4bbcba3cf3f9be8be94da09f0b9ec02` |
| `dk_words_soosi.db` | `3,334,144` | `ece4016e2b5c3a5f21dc8f50b411641872761594d910e5a185dd627d517bed43` | `228b8865b110667fdaf5262232335fe0` |
| `dk_words_warsh.db` | `3,317,760` | `de226764cf3c2eaa708b8e409ab583e101b53cb1de079dafe15fd3bd8c30cc83` | `b7ad41282b8b303c269d8d05e50610a0` |

> **Page layout tables:** `digital-khatt-15-lines.db` (241,664 B) is superseded at runtime in `Bayaan-hifz` by compiled tables `mushafTables.generated.ts` (SHA-256 `b332b2c8...`), `mushafTables1441.generated.ts` (1441H print), and IndoPak 610-page table. In `bayaan-native`, compile these page/line tables directly into `crates/bayaan-mushaf` (zero SQLite overhead on page turns!).
> **Unbundled Legacy DBs in RN repo (DO NOT bundle):** `data/mushaf/legacy/{qpc-mushaf-layout.db, qpc-quran-script.db, qudratullah-indopak-15-lines.db, indopak-nastaleeq.db, mushaf_layout.db}` and 0-byte placeholders (`dk_words.db`, `digitalkhatt-words.db`, `words.db`).

### 3.2 Bundled Fonts (`assets/fonts/` + `data/mushaf/`)

#### UI & General Arabic Fonts (`Bayaan-hifz/assets/fonts/` — 21 files, `5,107,264` B total)

| Font Files | Count | Approx Size | Registered Role |
|---|---:|---:|---|
| `Manrope-{ExtraLight,Light,Regular,Medium,SemiBold,Bold,ExtraBold}.ttf` | 7 | ~97 KB each | Primary Latin/Cyrillic UI font |
| `IBMPlexSansArabic-{ExtraLight,Light,Regular,Medium,SemiBold,Bold}.ttf` | 6 | ~240 KB each | Primary Arabic / Urdu / Persian UI font |
| `ScheherazadeNew-{Regular,Medium,SemiBold,Bold}.ttf` | 4 | 305–566 KB | Arabic prose / Adhkar / I'rab / Tafseer |
| `Uthmani.otf`, `UthmanicHafs1Ver18.ttf` | 2 | 246 KB / 242 KB | Verse-by-Verse (`QuranView`), Search snippets, Widgets |
| `surah_names.ttf`, `surah_names_2.ttf` | 2 | 149 KB / 352 KB | `SurahNames` calligraphy glyphs in `SurahItem` (`surahGlyphMap`) |

#### Mushaf Canvas & Ornamental Fonts (`MushafPreloadService.ts` `FONT_ASSETS` — Verbatim)

| `MushafPreloadService` Family Key | File Path (`Bayaan-hifz`) | Exact Size (Bytes) | Required? |
|---|---|---:|---|
| `DigitalKhattV1` | `data/mushaf/legacy/DigitalKhattQuranicV1.otf` | `2,612,420` | **Required** (1405H Madani Mushaf) |
| `DigitalKhattV2` | `data/mushaf/digitalkhatt/DigitalKhattFont.otf` | `2,396,336` *(2,592,120 in `Bayaan`)* | **Required** (1421H / 1441H + 7 non-Hafs Rewayat) |
| `DigitalKhattIndoPak` | `data/mushaf/indopak/DigitalKhattIndoPak.otf` | `2,569,560` | **Required** (610-page IndoPak Mushaf) |
| `QuranCommon` | `data/mushaf/quran-common.ttf` | `125,444` | **Required** (Surah header ornamental divider, Juz/Hizb/Sajdah marks) |
| `SurahNameV4` | `data/mushaf/surah-name-v4.ttf` | `215,592` | Optional (Mushaf `SkiaSurahHeader`) |
| `SurahNameQCF` | `data/mushaf/surah-name-qcf.ttf` | `1,125,252` | Optional (Full Player Header + Share Card) |
| *(Also in repo)* | `data/mushaf/surah-name-v2.ttf` | `580,388` | Legacy V2 header fallback |
| *(Legacy UNBUNDLED)* | `data/mushaf/legacy/QPCv1/p1..604.ttf` (604 files, 95 MB), `QPC-original/`, `QPCTajweed/` | ~285 MB | **DO NOT BUNDLE** — QCF V4 pages download on demand from `static-cdn.tarteel.ai` |

### 3.3 Bundled Audio Assets

| Directory (`Bayaan-hifz`) | File Count | Exact Total Size | Details |
|---|---:|---:|---|
| `assets/audio/ambient/` | `7` | `8,142,270` B (~8.14 MB) | `fireplace.mp3` (1,256,505 B), `forest.mp3` (1,100,405 B), `ocean.mp3` (1,113,216 B), `rain.mp3` (1,119,800 B), `stream.mp3` (1,210,097 B), `thunder.mp3` (1,272,212 B), `wind.mp3` (1,070,035 B) |
| `assets/audio/adhkar/` | `425` *(406 in `Bayaan`)* | `43,260,353` B (~43.26 MB) | Mapped via `utils/adhkarAudio.ts`; includes `adhkar_evening_*.mp3` overrides for Evening Adhkar. **Staging option:** Bundle in Play Asset Delivery install-time / fast-follow pack or APK assets to keep base APK lean while preserving 100% offline Adhkar audio. |

### 3.4 Bundled JSON Data & Image Assets

| File / Folder (`Bayaan-hifz`) | Exact Size / Count | Purpose |
|---|---:|---|
| `data/adhkar.json` | `429,164` B | 134 categories, 412 adhkar items (Arabic, translation, transliteration, instructions, repeat count, audio filename) |
| `data/reciters-fallback.json` | `510,516` B | Offline fallback catalog (224 reciters) |
| `data/reciterNamesAr.json` | `15,981` B | Arabic localized reciter names |
| `data/rewayat-slugs.json` | `1,621` B | Canonical slug ↔ rewayah mappings |
| `data/surahData.json` | `30,286` B | 114 surah metadata (name, Arabic, English meaning, revelation place, verse counts) |
| `data/surahInfo.json` | `950,035` B | Extended surah historical/editorial info |
| `data/quran.json` | `1,883,986` B | Plain Arabic text for Verse-by-Verse (`QuranView`) & fallback |
| `data/transliteration.json` | `1,187,986` B | Verse-level Latin transliteration |
| `data/SaheehInternational.translation-with-footnote-tags.json` | `1,248,313` B | Bundled English translation (`saheeh`) with footnote tags |
| `data/clear-quran-translation.json` | `1,247,345` B | Bundled English translation (`clear-quran`), the one a new install reads |
| `data/ibn-kathir-tafseer-compact.json` | `11,134,698` B | Bundled English Tafseer (`169`, 1,895 compact group records) |
| `data/QPC Hafs Tajweed 2.json` | `8,736,702` B | Per-word/character Tajweed rule markup for Hafs |
| `data/quran-themes.json` + `quran-themes.ar.json` | `325,950` B + `112,481` B | Bilingual thematic passage titles & descriptions |
| `data/changelog.json` | `22,799` B | What's New release history |
| `data/mushaf/qcf/qcf-pages.json` | `2,236,921` B | QCF V4 glyph codes per page/line/word |
| `data/mushaf/digitalkhatt/{bazzi,doori,qaloon,qumbul,shouba,soosi,warsh}-{basmala,diff,versemap}.json` | 21 JSONs | Rewayah-specific verse numbering map, basmala rules, and whole-word/silah diff overlays |
| `modules/bayaan-widgets/android/src/main/assets/widgets/{adhkar-periods,ayat,surahs}.json` | 3 JSONs | Offline Android widget data (Ayah of the Day corpus, Adhkar time windows, Surah titles) |
| `assets/reciter-images/` | 241 files (`17.23` MB) | Bundled offline reciter portraits |
| `assets/images/adhkar/` | 58 files (`7,358,994` B) | Bento card photography for Adhkar super-categories |
| `assets/images/bayaan-now/` | 18 files (`1,720,174` B) | Contextual Home scene covers (Fajr, Morning, Midday, Asr, Evening, Night, Friday/Kahf, Ramadan, Eid) |
| `assets/images/tab-icons/` | 30 files (`26,885` B) | Tab/UI vector/PNG assets |
| `origin/feat/global-localization-engine:i18n/locales/{20 langs}/*.json` | 20 × 9 = 180 JSONs | Full 20-language UI translation bundles (`common, home, reader, player, sheets, settings, collection, adhkar, content`) |

---

## 4. Exhaustive Feature Checklist by Subsystem

> **Ownership key:** `Rust` = logic/state/DB/shaping in `crates/bayaan-*` via UniFFI; `Kotlin` = thin Compose UI + Android OS bridge.

### 4.1 Mushaf Reader

| Feature | Production Source (`Bayaan-hifz`) | Status | Target Layer |
|---|---|---:|---|
| 8 Rewayat (`hafs`, `warsh`, `qalun`, `shubah`, `bazzi`, `qunbul`, `duri`, `susi`) + canonical slug migration | `services/rewayah/RewayahIdentity.ts`, `DigitalKhattDataService.ts` | `[PARTIAL]` | `Rust` (`bayaan-quran`, `bayaan-mushaf`) + `Kotlin` picker |
| Digital Khatt 1405H (`DigitalKhattV1`), 1421H (`DigitalKhattV2`), 1441H (`mushafTables1441`) with exact HarfBuzz justification & Kashida/spacing line-fit cache | `services/mushaf/dkStockLayout.ts`, `lineFitCache.ts`, `components/mushaf/skia/SkiaPage.tsx` | `[PARTIAL]` | `Rust` (`bayaan-mushaf` rustybuzz + cache) + `Kotlin` Canvas draw |
| IndoPak 15-line 610-page Mushaf (`DigitalKhattIndoPak.otf`, page 610 centered) | `services/mushaf/mushafLineLayout.ts`, `components/mushaf/constants.ts` | `[MISSING]` | `Rust` (`bayaan-mushaf`) + `Kotlin` Canvas |
| QCF V4 Tajweed on-demand per-page font downloader (`p{1..604}.ttf`) + CPAL day/night/mono palette patcher | `services/mushaf/QCFFontLoader.ts`, `QCFColorPalette.ts`, `QCFPage.tsx` | `[MISSING]` | `Rust` (CPAL patcher + page layout) + `Kotlin` OkHttp downloader + Typeface cache |
| Tajweed coloring (21 rules + dark mode `+30% L / +10% S` transform) | `constants/tajweedColors.ts`, `QPC Hafs Tajweed 2.json` | `[MISSING]` | `Rust` (char-span rule mapper) + `Kotlin` draw |
| Allah-name highlighting (4 palettes: `gold`, `emerald`, `blue`, `rose`, light/dark hex) | `constants/mushafAllahHighlight.ts` | `[MISSING]` | `Rust` (word/span matcher) + `Kotlin` draw |
| Non-Hafs Rewayah diff highlights (whole-word `rgba(255,107,53,0.3)` + foreground `silah` `#8A4FFF`) | `services/mushaf/RewayahDiffService.ts`, `tajweedColors.ts` | `[MISSING]` | `Rust` (`bayaan-mushaf`) + `Kotlin` draw |
| Reading modes: Horizontal RTL Pager, Vertical Continuous Scroll, Verse-by-Verse (`QuranView`) | `components/mushaf/main.tsx`, `QuranView.tsx` | `[PARTIAL]` | `Kotlin` (`HorizontalPager` / `LazyColumn`) + `Rust` data |
| Dual-page tablet spreads (landscape >= tablet, `facingGap: 12`, max width `640` landscape / `720` portrait) + phone landscape zoomed vertical scroll | `components/mushaf/constants.ts` (`getMushafLayout`) | `[MISSING]` | `Rust` (layout geometry) + `Kotlin` adaptive Compose |
| Book page-edge decoration (`PageEdgeDecoration`, alternating inner 2dp / outer 14dp margins, symmetric on tablet portrait) | `components/mushaf/PageEdgeDecoration.tsx` | `[MISSING]` | `Kotlin` Canvas |
| Ornamental Surah header (`SkiaSurahHeader`: `quran-common.ttf` divider `scaleY=0.85` + `SurahNameV4`/`SurahNameQCF`) + Basmalah line + Ayah medallions | `components/mushaf/skia/SkiaSurahHeader.tsx` | `[PARTIAL]` | `Rust` (header metrics) + `Kotlin` Canvas |
| Page metadata overlays: Surah name, Juz (1–30), Hizb/Rub' (1–240), Sajdah markers, Page number (localized digits) | `components/mushaf/constants.ts`, `PageHeaderLabels` | `[PARTIAL]` | `Rust` (`bayaan-quran` metadata) + `Kotlin` overlay |
| Multi-verse tap/drag selection + rewayah-accurate `unitKeys` + Hafs mapping | `store/mushafVerseSelectionStore.ts`, `rewayahVerseSelection.ts` | `[PARTIAL]` (single tap only) | `Rust` (verse-unit mapping) + `Kotlin` pointer hit-test |
| Persistent verse bookmarks (teal tint `rgba(64,190,190,0.34)`), 5 highlight colors, single & multi-verse notes (all rewayah-stamped) | `services/database/VerseAnnotationDatabaseService.ts`, `types/verse-annotations.ts` | `[PARTIAL]` | `Rust` (`bayaan-db` user DB) + `Kotlin` draw/UI |
| Follow-along audio playback inside Mushaf (`MushafPlayerBar` idle/active/error/reciting states, auto page-turn, verse highlight, prev/next ayah, A–B range & verse repeat) | `components/mushaf/MushafPlayerBar.tsx`, `store/mushafPlayerStore.ts`, `MushafAudioService.ts` | `[PARTIAL]` | `Rust` (`bayaan-audio` state + timestamp lookup) + `Kotlin` Media3 + Bar UI |
| `MushafSearchView` jump sheet (Surah, Page, Juz, Hizb, Verse `S:A` jump from centered top header pill) | `components/mushaf/MushafSearchView.tsx` | `[MISSING]` | `Rust` (parser/resolver) + `Kotlin` modal |
| 14 Reading Themes (7 Light ↔ 7 Dark pairs) + Keep Screen Awake toggle | `constants/readingThemes.ts`, `mushafSettingsStore.ts` | `[PARTIAL]` (4 themes only) | `Rust` (theme prefs) + `Kotlin` `FLAG_KEEP_SCREEN_ON` & palette |

### 4.2 Word Study & Verse Intelligence

| Feature | Production Source (`Bayaan-hifz`) | Status | Target Layer |
|---|---|---:|---|
| 4-group stacked card `VerseActionsSheet` (LISTEN / STUDY / EXPLORE / SHARE) drilling into 12 in-sheet sub-screens at 85% height | `components/sheets/VerseActionsSheet.tsx` | `[PARTIAL]` | `Kotlin` Compose sheet + `Rust` bundle queries |
| Multi-Translation viewer + 117-edition AlQuran.cloud downloader + footnote tag parsing/display + bundled `saheeh` & `clear-quran` | `services/translation/*`, `TranslationContent.tsx` | `[PARTIAL]` | `Rust` (`bayaan-db` + footnote parser) + `Kotlin` downloader/UI |
| Multi-Tafseer viewer + 20-edition Quran.com v4 chapter downloader + grouped-ayah inheritance + bundled Ibn Kathir (`169`) | `services/tafseer/*`, `TafseerContent.tsx` | `[PARTIAL]` | `Rust` (`bayaan-db` + HTML-to-spans parser) + `Kotlin` downloader/UI |
| Word-by-Word breakdown (`wbw-en.db`, 3 transliteration patches) + tap-to-play word audio (`audio.qurancdn.com/wbw/{S}_{A}_{P}.mp3`) + long-press word → Word Study | `services/wbw/WBWDataService.ts`, `wordAudio.ts`, `WBWContent.tsx` | `[PARTIAL]` (no WBW audio or word long-press) | `Rust` (`bayaan-db`) + `Kotlin` short-clip player/UI |
| Word Study unified screen: Per-word I'rab (`irab-v2.db` + morphological facts + 12 classical books), Gharib (`gharib-v1.db`), Rasm Uthmani (`rasm-v1.db`, reviewed filter) | `services/irab/IrabDataService.ts`, `WordStudyContent.tsx` | `[PARTIAL]` (Rust adapters exist; UI differs) | `Rust` (`bayaan-db`) + `Kotlin` UI |
| Cross-Rewayah Word Readings (`dk_readings.db`: compares how the 8 canonical rewayat read the selected word) | `services/mushaf/DigitalKhattDataService.ts` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| Root & Lemma Search drill-in (`quran-search-v1.db` → all Quranic occurrences of word's root/lemma with jump to Mushaf) | `services/search/QuranSearchDataService.ts`, `RootSearchContent.tsx` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| Similar Verses (`matching-ayah.db`) & Shared Phrases (`mutashabihat.db`) — separate rows in EXPLORE card | `SimilarVersesContent.tsx`, `QulDataService.ts` | `[PARTIAL]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| Ayah Themes (`ayah-themes.db` + bilingual `quran-themes.{,ar.}json`) | `ThemeContent.tsx` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| Copy verse(s) with rewayah-accurate Arabic, optional translation, localized citation | `components/share/rewayahVerseText.ts` | `[MISSING]` | `Rust` (formatter) + `Kotlin` Clipboard |

### 4.3 Audio & Reciters

| Feature | Production Source (`Bayaan-hifz`) | Status | Target Layer |
|---|---|---:|---|
| Live Reciter Catalog (`api.thebayaan.com/v1/reciters`, pagination, killswitch, bundled 224-reciter fallback, Arabic names, local reciter portraits) | `services/dataService.ts`, `data/reciters-fallback.json` | `[MISSING]` | `Rust` (catalog cache, parser, filter/search, Arabic names) + `Kotlin` OkHttp fetch |
| Explore by Rewayah + Filterable Browse Reciters (`ReciterFiltersSheet`: rewayah, murattal/mojawwad/molim, follow-along, full 114) | `data/rewayatCollections.ts`, `ReciterFiltersSheet.tsx` | `[MISSING]` | `Rust` (catalog filter engine) + `Kotlin` UI |
| Reciter Profile screen (editorial hero, favorite toggle, rewayah switcher, 114 surahs, download badges, play/shuffle) | `app/(tabs)/(a.home)/reciter/[id].tsx` | `[MISSING]` | `Rust` (reciter state) + `Kotlin` UI |
| Surah audio streaming with `AUDIO_FILE_VERSIONS` cache-buster + Media3 lock-screen / notification / Bluetooth controls | `utils/audioFileUrl.ts`, `services/player/*` | `[PARTIAL]` | `Rust` (`bayaan-audio` URL builder + queue) + `Kotlin` `BayaanMediaService` |
| Full Player: Fullscreen `QuranView` + floating 38dp frosted Header (`SurahNameQCF`) & Controls + Immersive mode tap toggle + Follow-Along sync | `components/player/v2/PlayerContent/*` | `[PARTIAL]` | `Rust` (`bayaan-audio` + timestamp tracker) + `Kotlin` Compose + Media3 |
| Floating Capsule Mini-Player (`50dp` height, `36dp` concentric avatar, pill elevation 6dp, swipe/tap expand) | `components/player/v2/FloatingPlayer/index.tsx` | `[PARTIAL]` (needs visual match) | `Kotlin` Compose |
| Queue management (Play Next, Add to Queue, Reorder, Remove, Clear, Repeat `none`/`queue`/`track`) | `services/player/store/playerStore.ts`, `QueueList.tsx` | `[PARTIAL]` | `Rust` (`bayaan-audio` queue) + `Kotlin` UI |
| Playback Speed (`0.5x`–`2.0x`) & Sleep Timer (presets + end-of-surah + live countdown) | `PlaybackSpeedSheet.tsx`, `SleepTimerSheet.tsx` | `[PARTIAL]` | `Rust` (timer/rate state) + `Kotlin` Media3 + UI |
| Ambient Sound Mixer (7 bundled loops, dual-player seamless crossfade: `PRE_BUFFER_TIME=6s`, `CROSSFADE_WINDOW=3s`, `CROSSFADE_DURATION=2500ms`, default vol `0.3`) | `services/audio/AmbientAudioService.ts`, `store/ambientStore.ts` | `[PARTIAL]` | `Rust` (mix state) + `Kotlin` dual-player `AmbientAudioMixer` |
| Offline Surah Downloads (atomic `.part` download, `Content-Length` verify, concurrent queue, pause/resume/cancel, per-reciter grouping, offline auto-fallback) | `services/downloadService.ts`, `store/downloadsStore.ts` | `[MISSING]` | `Rust` (download planner + manifest DB) + `Kotlin` `WorkManager` + OkHttp |
| Recently Played / Listening History (continue-listening progress bar, reciter+surah+rewayah+upload resume chain) | `services/player/store/recentlyPlayedStore.ts` | `[MISSING]` | `Rust` (`bayaan-db` user DB) + `Kotlin` UI |
| Loved Tracks & Favorite Reciters (with favorited timestamps, sorting) | `lovedTracksStore.ts`, `favoriteRecitersStore.ts` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| User Playlists (`playlists.db`: `user_playlists`, `playlist_items`, color picker, reorder, play/shuffle) + System Playlists | `services/database/DatabaseService.ts`, `data/systemPlaylists.ts` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| User Audio Uploads (`uploads.db`: `uploaded_recitations`, `custom_reciters`, local audio picker, tag metadata, playback with `UploadPlaceholder`) | `services/uploads/UploadsDatabaseService.ts`, `OrganizeRecitationSheet.tsx` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` SAF file picker + Media3 |
| Surprise Me random recitation queue (15 random reciter/surah picks) + Play-count analytics | `utils/randomRecitation.ts`, `store/playCountStore.ts` | `[MISSING]` | `Rust` (weighted random selector) + `Kotlin` trigger |
| Android Auto (`MediaLibraryService` browse tree: Continue Listening, Favorites, Playlists, Downloads, Surahs, Adhkar + `CarArtworkProvider` + voice search) | `modules/bayaan-car/android/**` | `[MISSING]` | `Rust` (snapshot/tree builder) + `Kotlin` `MediaLibraryService` |

### 4.4 Daily & Spiritual

| Feature | Production Source (`Bayaan-hifz`) | Status | Target Layer |
|---|---|---:|---|
| **Adhkar Database & 27 Super-Categories** (13 Main + 14 Other; 134 categories; 412 adhkar items in `adhkar.json` → `adhkar.db`) | `services/database/AdhkarDatabaseService.ts`, `data/adhkar.json` | `[PARTIAL]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| Adhkar 2-column Bento grid (`AdhkarBentoCard` with photo/color gradient) + Search + Saved/Favorites | `app/(tabs)/(a.home)/adhkar/index.tsx` | `[MISSING]` | `Rust` (search/filter/favorites) + `Kotlin` Compose |
| **DhikrReader & Tasbih Counter:** Tap-anywhere increment, circular progress ring, haptic feedback on tap & target completion, persisted `dhikr_counts`, auto-advance | `app/(tabs)/(a.home)/adhkar/[superId]/[dhikrId].tsx` | `[MISSING]` | `Rust` (`bayaan-db` counts/state) + `Kotlin` UI + Haptics |
| **Adhkar Audio Player** (425 bundled MP3s, evening overrides `audio_overrides`, Play-All continuous session, `AdhkarNowPlayingCard` tile, `adhkar-playing.tsx`) | `utils/adhkarAudio.ts`, `services/audio/AdhkarAudioService.ts` | `[MISSING]` | `Rust` (session state + audio resolver) + `Kotlin` Media3 |
| **Bayaan Now (Contextual Home Hero):** Time-of-day (Fajr, Morning, Midday, Asr, Evening, Night), Friday Surah Al-Kahf, Ramadan/Eid Hijri calendar detection, 18 scene images, 1-tap `playMoment` | `services/bayaanNow/*`, `assets/images/bayaan-now/` | `[MISSING]` | `Rust` (Hijri/scene rule engine) + `Kotlin` UI |
| **Daily Verse / Ayah of the Day** (deterministic `ayahOfTheDayIndex`, shared across Home/Widgets, Arabic + translation + jump to Mushaf) | `modules/bayaan-widgets/src/dayMath.ts`, `assets/widgets/ayat.json` | `[MISSING]` | `Rust` (shared dayMath + lookup) + `Kotlin` UI & Widget |
| **Reciter of the Day** (deterministic daily spotlight + longer surah quick-play pill, synced with Spotlight Widget) | `services/bayaanNow/reciterOfTheDay.ts`, `DiscoverSections.tsx` | `[MISSING]` | `Rust` (deterministic selector) + `Kotlin` UI & Widget |
| **Revision Goals / Khatmah Presets** (Daily/Weekly/Custom cadence, pages/ayat/minutes/surahs units, flexible vs portion, reverse order, deadline pacing) | `services/recitation/RecitationLogDatabase.ts` (`revision_goals`), `RevisionGoalSheet.tsx` | `[MISSING]` | `Rust` (goal math + SQLite) + `Kotlin` UI |
| **Streaks & Activity Heatmap** (daily streak, 5-level activity heatmap, pages/ayat/minutes totals) | `services/hifz/*` | `[MISSING]` | `Rust` (aggregation engine) + `Kotlin` UI |

### 4.5 Hifz & Live Recitation Tracking (`Bayaan-hifz` — Full 2026 Feature Set)

| Feature | Production Source (`Bayaan-hifz`) | Status | Target Layer |
|---|---|---:|---|
| On-device Live Recitation ASR (Tilawa v2.1 INT8 ONNX `67.8 MB` + `ref-v3.json` `8.5 MB`, streaming audio frames, word-level alignment, Hafs gating) | `services/recitation/v1/*`, `RecitationTrackingService.ts` | `[MISSING]` | `Rust` (`ort`/ONNX + streaming decoder + word aligner) + `Kotlin` `AudioRecord` 16kHz PCM |
| Second-Look Mistake Judge (`quran-asr-small` INT8 ONNX `36.1 MB`, verifies flagged words to cut false positives) | `services/recitation/secondLook/*` | `[MISSING]` | `Rust` (`ort` judge runner) |
| Hide & Reveal Memorization Mode in Mushaf (`eye`/`eye-off`, peek next word `chevron-left`, peek next ayah `chevrons-left`, live word reveal as recited) | `components/mushaf/MushafPlayerBar.tsx`, `RecitationMicButton.tsx` | `[MISSING]` | `Rust` (reveal state machine) + `Kotlin` Canvas mask |
| Temporary / Unlogged Practice Mode toggle (`clock` icon in `MushafPlayerBar`) | `store/recitationTrackingStore.ts` | `[MISSING]` | `Rust` (session flag) + `Kotlin` toggle |
| Live Mistake Marks, Weak-Word Heat Overlays on Mushaf Canvas (4 tiers: `red`, `orange`, `yellow`, `green`, alpha bands preserving Tajweed ink) | `constants/hifzColors.ts`, `services/recitation/wordMarks.ts` | `[MISSING]` | `Rust` (weak-word scoring) + `Kotlin` Canvas |
| Hifz Studio Dashboard (`(c.hifz)/index.tsx`: monochrome studio palette, streak, activity heatmap, 4 suggested test cards, active goals) | `app/(tabs)/(c.hifz)/index.tsx`, `constants/hifzStudioColors.ts` | `[MISSING]` | `Rust` (studio analytics + recommender) + `Kotlin` UI |
| Memorization Tracker & 604-Page Interactive Strength Heatmap (`memorized_ranges`: `surah`/`juz`/`page`/`custom`) | `app/(tabs)/(c.hifz)/memorization.tsx` | `[MISSING]` | `Rust` (604p strength calculator) + `Kotlin` Canvas/Grid |
| Interactive Hifz Spot Testing (`test-setup.tsx` + `app/hifz-test.tsx` + `saved_test_ranges` + `test_sessions`: score, streak, peeks, mistakes) | `app/hifz-test.tsx`, `TestRangePickerSheet.tsx` | `[MISSING]` | `Rust` (question generator & scorer) + `Kotlin` UI |
| Mistake History & Weak-Word Drill (`mistakes.tsx`, `WeakWordDetailSheet`, `RecitationPracticeSheet`, `dismissed_flags`, `weak_word_dismissals`) | `RecitationLogDatabase.ts` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` UI |
| Local Self-Audio Recording & Word Clip Slicing (`local_audio_takes`, `local_audio_clips`, 16kHz WAV storage + LRU pruning) + Qari Audio Prompt | `RecitationLogDatabase.ts`, `services/recitation/localAudio/*` | `[MISSING]` | `Rust` (clip index + WAV slicer + LRU) + `Kotlin` `AudioRecord`/Media3 |
| Off-Platform Session Logging (`off_platform_sessions`: `physical_mushaf`, `teacher`, `audio_only`, `other`) | `OffPlatformSessionSheet.tsx` | `[MISSING]` | `Rust` (`bayaan-db`) + `Kotlin` UI |

### 4.6 System, Localization, Widgets & RN v2 → v4 Migration

| Feature | Production Source (`Bayaan-hifz` / `global-localization-engine`) | Status | Target Layer |
|---|---|---:|---|
| 20-Language Localization (`en, ar, id, ur, tr, fr, bn, ms, fa, es, de, ru, hi, sw, ha, uz, bs, nl, ml, ta`), 9 namespaces, CLDR digits (`latn`/`arab`/`arabext`/`beng`), RTL mirroring, zero letter-spacing guardrail on `Arab/Beng/Deva/Taml/Mlym/Thaa`, `recommendedContent` | `origin/feat/global-localization-engine:i18n/*` | `[PARTIAL]` (`bayaan-i18n` crate exists; stage all 180 JSONs) | `Rust` (`bayaan-i18n`) + `Kotlin` `LocalLayoutDirection` |
| **Verse Share Card Generator** (`1080px` width canvas, `SkiaSurahHeader`, `Basmallah`, multi-verse & cross-surah layout, optional translation, Bayaan starburst SVG watermark, Light `#f4f3ec` & Dark `#050b10` themes, PNG export via Android ShareSheet) | `components/share/shareCardConstants.ts`, `ShareContent.tsx` | `[MISSING]` | `Rust` (card text/metrics layout) + `Kotlin` `Bitmap`/`Canvas` + `FileProvider` Share |
| **12 Android Home Screen Widgets** (Continue Listening, Quick Surah, Pinned Reciter, Ayah of the Day, Continue Reading, Interactive Tasbeeh, Recently Played, Library Shelf, Bedtime, Reciter Spotlight, Adhkar, Bayaan Now + 5 Config Activities + midnight/boot/clock receivers) | `modules/bayaan-widgets/android/**` | `[MISSING]` | `Rust` (widget snapshot generator) + `Kotlin` Glance/AppWidget receivers (can port existing Kotlin code cleanly!) |
| Onboarding & What's New (`changelog.json`, version-gated modal, language-recommended download prompt) | `app/(tabs)/(d.settings)/whats-new.tsx`, `WhatsNewModal` | `[MISSING]` | `Rust` (changelog parser) + `Kotlin` modal |
| Notifications & Reminders (Daily Adhkar / Morning-Evening / Friday Kahf / Revision Goal reminders via `AlarmManager`/`WorkManager`) | Notification channel + `notification_icon.png` | `[MISSING]` | `Rust` (schedule calculator) + `Kotlin` `WorkManager` / `NotificationManager` |
| Deep Links & Android App Links (`bayaan://**`, `https://app.thebayaan.com/**` for all 7 path families + Android Share Intent receiver for audio uploads) | `app/+native-intent.tsx`, `app.config.js` | `[PARTIAL]` | `Rust` (URL parser) + `Kotlin` `IntentFilter` + NavHost |
| Hardware Keyboard Shortcuts (tablet/Chromebook: Space play/pause, arrows seek/page-turn, Escape dismiss sheet) | `services/keyboard/keyCommands.ts` | `[MISSING]` | `Kotlin` `onPreviewKeyEvent` |
| Storage Management Screen (per-category byte breakdown & one-tap cache purge) | `app/(tabs)/(d.settings)/storage.tsx` | `[MISSING]` | `Rust` (manifest accounting) + `Kotlin` filesystem stats |
| **RN v2 → v4 In-Place Upgrade Migration** (read legacy React Native AsyncStorage `RKStorage` SQLite, MMKV files, and Expo SQLite DBs on first 4.0 launch, import atomically into Rust `bayaan_user.db`, mark migrated) | See §4.6.1 complete inventory below | `[MISSING]` | `Rust` (migration importer reading SQLite/JSON) + `Kotlin` legacy path locator |

#### 4.6.1 Complete RN v2 → v4 On-Device Data Migration Inventory (Verbatim Keys & SQLite Tables)

Because `bayaan-native` keeps the same Android application ID (`com.bayaan.app`), existing Play Store users upgrading from React Native will have the following persisted stores on disk inside `context.filesDir` and `context.getDatabasePath(...)`:

1. **React Native AsyncStorage** (`databases/RKStorage`, table `catalystLocalStorage(key TEXT PRIMARY KEY, value TEXT)`):
   - **Settings & Preferences:** `theme-storage`, `mushaf-settings`, `adhkar-settings`, `ambient-store`, `analytics-consent-store`, `dev-settings-store`, `tafseer-store`
   - **Audio / Player State & Favorites:** `player-store`, `mushaf-player-store`, `follow-along-store`, `downloads-store`, `loved-tracks-store`, `player-favorite-reciters-storage`, `player-recently-played-storage`, `play-count-storage`, `reciter-storage`, `favoriteReciters`, `favoriteRecitersTimestamps`, `recentSearches`, `@bayaan/last_track`, `@bayaan/last_position`, `bayaan_reciters`, `bayaan_reciter_servers`
2. **MMKV Stores** (`files/mmkv/`):
   - `mushaf-session` (last read page & surah), `i18n` (selected UI language), `collection-view`, `tablet-sidebar`, rewayah memory
3. **Expo SQLite Databases** (`files/SQLite/`):
   - `verse-annotations.db`: `bookmarks(id, verse_key UNIQUE, surah_number, ayah_number, created_at, rewayah_id?)`, `notes(id, verse_key, surah_number, ayah_number, content, verse_keys?, created_at, updated_at, rewayah_id?)`, `highlights(id, verse_key UNIQUE, surah_number, ayah_number, color, created_at, rewayah_id?)`
   - `playlists.db`: `user_playlists(id, name, description, color, created_at, updated_at)`, `playlist_items(id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at)`
   - `uploads.db`: `uploaded_recitations(id, file_path, original_filename, duration, date_added, type, surah_number, start_verse, end_verse, title, category, reciter_id, custom_reciter_id, is_personal, rewayah, style, recording_type)`, `custom_reciters(id, name, image_uri, created_at)`
   - `adhkar.db`: `dhikr_favorites(dhikr_id, created_at)`, `dhikr_counts(dhikr_id, count, last_updated)`
   - `translations.db`: `translation_metadata`, `translations` (can reuse downloaded editions directly!)
   - `tafaseer.db`: `tafseer_metadata`, `tafaseer` (can reuse downloaded editions directly!)
   - `timestamps_v5.db`: `ayah_timestamps`, `cached_surahs`
   - `recitation-log.db` (if upgrading from Hifz preview): `takes`, `take_ayat`, `word_results`, `dismissed_flags`, `weak_word_dismissals`, `memorized_ranges`, `revision_goals`, `off_platform_sessions`, `saved_test_ranges`, `test_sessions`, `local_audio_takes`, `local_audio_clips`
4. **Offline Downloaded Audio & QCF Fonts:**
   - Downloaded MP3s (`${padded3}_${reciterId}_${rewayatId}.mp3`) and `qcf-fonts/p${page}-v4.ttf` under app document/cache dirs — preserve paths so users do not re-download gigabytes of offline audio on upgrade.
