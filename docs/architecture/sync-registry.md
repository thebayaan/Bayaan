# Sync registry

This is the list of everything Bayaan keeps on a device and whether it follows
the user to their other devices. Every persisted Zustand store and every SQLite
table must appear here, either as **synced** or as **device-only** with a
reason. `services/library/__tests__/syncRegistry.test.ts` fails when a store or
table is missing, so a new one can't ship unclassified.

**The rule:** adding a syncable feature or setting, or changing the shape or
meaning of one that already syncs, always needs a sync or migration update in
the same change. Follow [Adding or changing synced data](#adding-or-changing-synced-data)
below and update this file.

All sync goes through bayaan-backend (the BFF). The app holds only an opaque
Bayaan session, never Quran Foundation (QF) tokens. Sync runs only while a
user is signed in to their QF account and the QF sync flag is on. The
lifecycle in `services/sync/qfSyncLifecycle.ts` runs, in order: `/v1/sync`
push and pull, highlights, library collections, the blocked authors, the
installed content list, then play counts. Settings have their own lifecycle in
`services/settings/qfSettingsSyncLifecycle.ts`.

## Synced

### Settings (QF App State `settings` collection and QF Preferences)

The field-level allowlist is `services/settings/qfSettingsSnapshot.ts`. A field
added to one of these stores does **not** sync until it is added there and to
the BFF allowlist. See [qf-settings-sync.md](qf-settings-sync.md) for the merge
and conflict rules.

| Local source | Synced fields go to | Notes |
| --- | --- | --- |
| `store/themeStore.ts` | `settings/appearance` | `themeMode` |
| `store/mushafSettingsStore.ts` | `settings/mushaf`, Preferences | Reading layout, fonts, themes, rewayah, translation, the Community reflections toggle (`showCommunityReflections`), the memorisation practice choices (`recitationHideText`, `recitationCheckMistakes`, `recitationMistakeHaptics`), and the word-by-word meanings edition (`wbwTranslationId`, a Quran Foundation word-by-word id; a device without that edition shows the bundled English until content sync installs it). A withdrawn edition leaves the choice as it is (the bundled English shows), so it shows again if republished. Quran and translation font scales and Tajweed go to Preferences. |
| `store/tafseerStore.ts` | Preferences | Selected tafsirs. Downloaded tafsirs are listed in `settings/content`. |
| `store/reciterStore.ts` | `settings/audio` | Default reciter |
| `hooks/useSettings.ts` | `settings/audio`, `settings/browsing` | Reciter choice rules and browse view and sort options |
| `store/mushafPlayerStore.ts` | `settings/audio`, Preferences | Mushaf reciter and the repeat choice saved in the play options (`savedVerseRepeatCount` and `savedRangeRepeatCount`, sent as `verseRepeatCount` and `rangeRepeatCount`). The counts of a playback in progress stay on the device. Playback rate goes to Preferences. |
| `services/player/store/playerStore.ts` | `settings/audio` | Only `repeatMode`, `shuffle` and `skipSilence`. The queue, position and sleep timer stay on the device. |
| `store/ambientStore.ts` | `settings/audio` | Ambient sound and volume |
| `store/adhkarSettingsStore.ts` | `settings/adhkar` | Adhkar display and font sizes |
| `store/remindersStore.ts` | `settings/reminders` | Reading reminders: which are on (`dailyEnabled`, `kahfEnabled`) and their local clock times (`dailyMinutes`, `kahfMinutes`, minutes after midnight), so 8 PM stays 8 PM in another time zone. Whether the phone allows notifications, and the notifications already scheduled, stay on each device. A reminder turned on elsewhere is scheduled here only once this phone allows notifications; sync never asks for permission. |

The reading aids (translation and transliteration in the reader, word by
word and the adhkar) are saved per UI language
(`store/readingAidsByLanguage.ts`). Sync carries this session's language's
values only: the document has one value per aid, so a device in Arabic and
one in English write the same field. A per-language shape is a follow-up
(see Not synced yet).

Mushaf 1440 (`qcf_v2`) no longer pins Hafs: a synced renderer leaves the
rewayah alone, and only IndoPak with another rewayah moves to the Madani
fallback renderer, as the reader's settings do.

BFF allowlist: `src/routes/v1/qfSettings.ts` in bayaan-backend.

### Installed translations and tafsirs (`settings/content`)

| Local source | Document | Merge |
| --- | --- | --- |
| `translation_metadata`, `tafseer_metadata` (downloaded editions) | `settings/content`: `{translations: [id], tafsirs: [id]}` | Union. Each device adds what it has; removing an edition on one device doesn't remove it elsewhere. A device offers each missing edition once per account, and only the list syncs, never the text. |

Code: `services/library/qfInstalledContentSync.ts`. BFF allowlist:
`src/routes/v1/qfSettings.ts` (`content` key).

### Blocked QuranReflect authors (`settings/reflections`)

| Local source | Document | Merge |
| --- | --- | --- |
| `store/reflectionBlocksStore.ts` | `settings/reflections`: `{blockedAuthors: {"k:<author key>": [name, blockedAt]}}` | Per author, against the copy last synced: a block on one phone and an unblock on another both survive. The first sync on a device joins the account's list and what the device has for that account. Nobody is asked which to keep. |

The list belongs to the account, and signing in or out switches it:

- **Signed out**, only what was blocked on this device while signed out is
  hidden. Those blocks stay with the signed-out state: they never join an
  account and never sync, and are in force again after a sign-out. Only the
  one list per device that earlier versions kept moves, once, to the first
  account that signs in.
- **Explicit sign-out** removes the blocks QF has a copy of. A block or an
  unblock that did not sync yet stays on the device for the same account,
  unseen until it signs in again. After an expired session the whole list
  stays that way until another account syncs, which removes the synced part.
- **A lost answer:** the list being sent is kept until its answer, so an
  unblock made after a write whose answer never came is not undone.
- **The reader themselves:** a block of their own author key (from the old list
  of the whole device) is dropped once the key is known.
- **An entry the app can't read** (not `[name, blockedAt]`) never removes a
  block on the device, and is written back unchanged.
- **Limits:** 100 authors. A new block is refused when the list is full (the
  reader unblocks someone first), and only a merge of two devices drops the
  oldest. A name (the username when there is none) is cut to 48 bytes of
  JSON, which keeps a full list under 12,000 bytes. It is only for the
  Settings list, which says "QuranReflect author" when it is empty. The
  username stays on the device that blocked.
- **No author key** (a block made from an older answer): it can't be matched
  elsewhere, so it stays on the device until the key is known.
- **An older backend** answers 400 for the document. The list then stays on the
  device and the rest of the sync goes on.

It has a sync of its own beside the settings one, as `settings/content` does,
since a list of people must never go through the "Use cloud settings" or "Keep
this device" question. Code: `services/library/qfBlockedAuthorsSync.ts`. BFF
allowlist: `src/routes/v1/qfSettings.ts` (`reflections` key).

### Library (QF App State `library`, `playlists`, `adhkar` collections)

Each document is three-way merged per item against the copy last synced, the
same model as highlights: a side that didn't change an item takes the other
side's value, and when both changed it this device wins. Code:
`services/library/qfLibrarySync.ts`, adapters in
`services/library/qfLibraryAdapters.ts`, wire shapes in
`services/library/qfLibraryDocuments.ts`. BFF allowlist:
`src/routes/v1/qfLibraryDocuments.ts`.

| Local source | Document | Shape | Notes |
| --- | --- | --- | --- |
| `services/player/store/favoriteRecitersStore.ts` | `library/reciters` | `{v: [[reciterId, favoritedAt]]}` | Up to 500 |
| `services/player/store/lovedStore.ts` | `library/loved-1` … `library/loved-114` | `{v: [[reciterId, rewayatId, lovedAt]]}` | One document per surah, to stay under 16 KB. A reciter's rewayat are told apart by `rewayatId` (`""` when none). Tracks of uploaded recitations stay on the device. |
| `user_playlists`, `playlist_items` | `playlists/<playlistId>` | `{name, color, description, createdAt, items: [[surah, reciterId, rewayatId]]}` | Fields merge one by one; the item list is one field, so the last edit to order or contents wins. An edit wins over a delete. Uploaded items stay on the device and keep their place after synced items. |
| `dhikr_favorites` | `adhkar/saved` | `{v: [[dhikrId, savedAt]]}` | Up to 2,000 |

On explicit sign-out, items that are exactly as last synced are removed from
the device (QF has them), and edited or never-synced items stay. Before a
different account syncs, the previous account's leftover synced items are
removed first so they aren't merged into the new account.

### Play counts (QF App State `progress` collection)

| Local source | Document | Shape | Merge |
| --- | --- | --- | --- |
| Daily listening history (`services/analytics/LocalAggregationStore.ts`, MMKV `analytics-aggregation`) | `progress/listening` | `{d, v: [[surah, mask]]}`: `d` is the newest local day number (days since 1970-01-01), bit `i` of `mask` is day `d - i`, 30 days | Union of days. A day counts once however many devices played the surah, so nothing is double counted and a repeated write changes nothing. At most 114 pairs, about 2 KB. |

This is what "On repeat" in CarPlay and Android Auto counts: the days in the
last 30 each surah got at least a minute of listening. Only those days sync,
never the minutes, reciters or anything else in the daily history. The
account's copy (`qf-listening-sync-v1:<account>`) is joined with this device's
own history for display. Listening history isn't tied to an account, so a
device remembers the sign-in it last synced for (`qf-listening-owner-v1`:
the account and a hash of the sign-in's session token), recorded once at the
start of every account sync round. Every new sign-in, the same account's
included, claims the device again, so nothing has to be cleaned up on
sign-out. A sign-in only gets the days after the day it claimed the device:
earlier history, the claim day itself and anything played under an earlier
sign-in or with no stored session may belong to someone else, so they still
count on this device but never reach the account. A share ends when the
stored session ends (the next sign-in), not at every sign-out the UI shows:
if the session survives in SecureStore (a failed callback, or a session clear
that failed offline), the next launch restores the same sign-in, and
listening in between counts for it. This means existing users' listening from before the
update stays on their devices. The account's copy shows as soon as it signs
in, offline too, and only while it is the signed-in account; explicit
sign-out forgets it. The device's own history stays. Devices merge by absolute day number: the merged
document is dated the later of its date and this device's (it never moves
backward), keeps the days in the 30 days ending then, and is written only when
it adds a day the document lacks. A 412 keeps the cached copy until the next
round. "On repeat" counts this device's days and the account's over the 30
days ending today. A device whose clock is far ahead can push other devices'
days out of the document's window; they still count on their own devices.
Code:
`services/library/qfListeningDays.ts` and
`services/library/qfListeningSync.ts`. BFF allowlist:
`src/routes/v1/qfLibraryDocuments.ts`. The `progress` collection is approved;
until QF enables it for the client, sync skips it.

### Bookmarks, notes and reading progress (QF `/v1/sync`)

| Local source | QF resource |
| --- | --- |
| `bookmarks` | `BOOKMARK`, `COLLECTION_BOOKMARK` |
| `notes` | `NOTE` |
| `qf_reading_locations` | `READING_SESSION` |

Code: `services/sync/qfSyncCoordinator.ts` and
`services/sync/qfSyncResourceMapper.ts`. See
[qf-annotation-sync.md](qf-annotation-sync.md). BFF: `src/routes/v1/qfSync.ts`.

### Highlights (QF App State `highlights` collection)

| Local source | Document |
| --- | --- |
| `highlights` | `highlights/<surah>`: `{v: [[ayah, color, rewayah]]}` |

Code: `services/sync/qfHighlightSync.ts`. BFF: `src/routes/v1/qfSettings.ts`.

## Not synced yet

These are user choices that should follow the user, so each needs the BFF
allowlist (`src/routes/v1/qfSettings.ts`) and then the app snapshot. Until
then they stay on the device.

| Local source | Field | Belongs in |
| --- | --- | --- |
| `store/timestampStore.ts` | `followAlongEnabled` (Follow Along on or off, `follow-along-store`) | `settings/audio` |
| `store/mushafSettingsStore.ts`, `store/adhkarSettingsStore.ts` | Reading aids per UI language (`readingAidsInOtherLanguages`) | A per-language field in `settings/mushaf` and `settings/adhkar` |

`recitationEngine` and `recitationCancelMayCancel` are engine and
calibration state, so they stay on the device.

A whole document added later (`settings/reminders`) works the same way: its
fields are registered with their store defaults, so a device whose account
synced before the document existed doesn't upload its untouched defaults over
reminders another device already saved. A device context saved before it
existed loads with it empty, which restores the defaults.

Newly synced fields (the memorisation practice choices, `showCommunityReflections` and `wbwTranslationId`)
are missing from the baselines older builds saved. After the update, a
device still at the field's default doesn't upload it, so the pull applies the
account's value (`services/settings/qfSettingsNewFields.ts`). A device with a non-default value uploads it, so it wins over
the account's value. Until the account's
document has the field, a non-default value stays out of the baseline after a
pull or upload, so it still uploads. Switching one back to the default before
the first pull, offline after the update, is replaced by the account's value.

## Device-only

| Local source | Why it stays on the device |
| --- | --- |
| `services/player/store/recentlyPlayedStore.ts` | Listening history. "Continue on another device" is planned for later and will get its own document. |
| `store/playCountStore.ts` | Nothing writes it (`incrementPlayCount` has no caller) and nothing shows it. "On repeat" counts days from the daily listening history, which syncs as play counts (above). |
| `services/player/store/downloadStore.ts` | Downloaded audio files exist only on this device |
| `store/analyticsConsentStore.ts` | Deliberately per device, so a new device's default can't override an opt-out made elsewhere |
| MMKV `qf-analytics` (`services/analytics/qf/`) | Quran Foundation analytics device ID, session and unsent events. The device ID must stay per device (Partner Tracking Standard §4.1). |
| `store/devSettingsStore.ts` | Developer controls |
| `store/reflectionDraftsStore.ts` | Reflections started and not posted yet, one per account and verse, up to 20 per account. Unpublished text stays on the phone it was typed on until the reader posts or discards it. Kept on sign-out, as nothing else holds it, and shown only to the account that wrote it. |
| `dhikr_counts` | Daily tasbeeh counts |
| `takes`, `take_ayat`, `word_results`, `dismissed_flags` | Recitation history (`services/recitation/RecitationLogDatabase.ts`): the ayat and words each memorisation take judged, and flags dismissed with "I read it correctly". Settings promises it stays on this phone, so syncing it needs that promise changed first. Audio is never saved. |
| `uploaded_recitations`, `custom_reciters` | Point at audio files on this device |
| `adhkar`, `adhkar_categories`, `adhkar_tags`, `category_tags`, `super_categories`, `adhkar_meta` | Bundled adhkar content |
| `translations`, `translation_footnotes`, `tafaseer`, `translation_metadata`, `tafseer_metadata`, `schema_version` | Downloaded text and its metadata. Only the list of editions syncs (see above). |
| `hafs-text` (MMKV) | Device-only Hafs verse cache (`services/quran/quranText.ts`). With `EXPO_PUBLIC_QPC_HAFS_ENABLED=true`, Content Sync installs `qf:quran_core:1` for the next launch. Disabled, missing or invalid copies use bundled `data/quran.json`. Second Look always scores against the bundled text because its word numbers, alternatives and splits were verified against that edition. No user setting or account state. |
| `chapter_infos` | Device-only introductions in `chapter-info.db`, installed and withdrawn through Content Sync (`services/content/chapterInfoInstaller.ts`). No synced preference or payload. Reads installed editions in preferred language order, then English, then bundled English, crediting the displayed source. |
| `related_verse_groups`, `related_verse_spans` | Device-only related verses by topic in `related-verses.db`, installed, updated and withdrawn through Content Sync (`services/content/relatedVersesInstaller.ts`). Every device installs them by itself; no user setting or account state. |
| `shared_phrases`, `shared_phrase_verses` | Device-only phrases that several verses have word for word (Quran Foundation's mutashabihat) in `mutashabihat.db`, installed, updated and withdrawn through Content Sync (`services/content/mutashabihatInstaller.ts`). Every device installs them by itself; no user setting or account state. |
| `similar_wording` | Device-only pairs of verses with almost the same wording, and the words that differ, in `similar-wording.db`, installed, updated and withdrawn through Content Sync (`services/content/similarWordingInstaller.ts`). Every device installs them by itself; no user setting or account state. |
| `wbw_synced_editions`, `wbw_synced_words` | Word-by-word meanings and transliterations installed by content sync (`services/wbw/WbwContentDbService.ts`, `wbw-content.db`, versioned with `PRAGMA user_version` and migrated there). Only the chosen meanings edition syncs, in `settings/mushaf`; each device installs it itself. |
| `ayah_timestamps`, `cached_surahs` | Audio timing cache |
| `content_local`, `content_state` | Installed content packs and the state of the content manifest check |
| `schema_migrations` | Database bookkeeping |
| `qf_sync_state`, `qf_sync_outbox`, `qf_sync_payload_blocks`, `qf_guest_imports`, `qf_note_conflicts`, `qf_highlight_sync` | Sync bookkeeping |

Sync bookkeeping in AsyncStorage (`qf-library-sync-v1:*`,
`qf-content-offered-v1:*`, `qf-listening-sync-v1:*`, `qf-listening-owner-v1`,
and the settings metadata) is per account or per device and never synced.

## Adding or changing synced data

Do these in the same change as the feature.

1. **Classify it.** Is it something the user would expect on their other
   devices (a preference, a list they built, something they saved)? Then it
   syncs. History, caches, downloads, files, counters, developer controls and
   transient UI state stay on the device. Add it to the right table above.
2. **Pick the home.** A setting goes in an existing `settings/*` document, or a
   QF Preference if QF has a lossless one. A user-built list goes in a library
   collection. Bookmarks, notes and reading progress use `/v1/sync`. Keep each
   document under 16 KB (shard by surah, as loved tracks do) and the account
   under 256 KiB in total.
3. **Ship the BFF allowlist first.** The BFF rejects unknown fields and
   collections, so the backend change must be live before an app version that
   writes the new field. Reads ignore fields the BFF doesn't know.
4. **Get QF approval for a new collection.** QF enables App State collections
   per client. Ask Osman to ask Basit to approve it on pre-live and production.
   Until then the app skips it: the lifecycle checks `app-state:config` and
   reports the collection as unavailable instead of failing.
5. **Changing an existing shape needs a migration.** Never reinterpret an
   existing field. Either add a new optional field that older versions ignore,
   or bump the document's `schemaVersion`. Older apps then see the document as
   read-only and must not write it back. Migrate local data the old app stored
   (a Zustand `version` and `migrate`, or a SQLite migration in
   `services/database/migrations/`) so existing users keep their data. A new
   field on an existing settings document must also be registered, with its
   store default, in `NEWLY_SYNCED_DEFAULTS`
   (`services/settings/qfSettingsNewFields.ts`); older baselines and account
   snapshots lack it. Switching accounts restores it to that default, so only
   the account that made a choice before its first sync keeps it.
   To **retire** a field, take it out of `qfSettingsSnapshot.ts` and the store,
   add it to `RETIRED_FIELDS` (`services/settings/qfSettingsNewFields.ts`) and
   leave it in the BFF allowlist: other versions still send it, and the
   account's value stays in the document, as for `showThemes`. A field that is
   not in that list is removed from the account's document.
6. **Merge, sign-out and accounts.** Decide how two devices' edits merge (per
   field, per item, union) and write it here. Remove synced copies on explicit
   sign-out and keep unsynced ones. Make sure another account's data on the
   same device is not uploaded into this account.
7. **Tests.** Add codec tests, a two-device convergence test like
   `services/library/__tests__/qfLibrarySync.test.ts`, and BFF route tests for
   the allowlist (accept the new shape, reject anything outside it).
8. **Update this file and the BFF docs** (`docs/testing/qf-prelive-settings-sync.md`
   in bayaan-backend), and tick the sync box in the pull request template.
