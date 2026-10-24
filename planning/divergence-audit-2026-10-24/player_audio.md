# Divergence audit — area `player_audio` (PLY)

- **Files covered:** 70 of 70 (44 M, 26 A, 0 D, 0 R).
- **Diverged lines in M files:** 2,944 (+2,598 / −346). Test files hold 731 of them
  (`ExpoAudioService.test.ts` 543, the two `loadRace` tests 130, five widget tests 53, `CarRoot.test.tsx` 5).
  Source files hold 2,213.
- Base: `upstream/develop` = `5a813e23`, HEAD = `11f77f38`. All proofs read `git show upstream/develop:<path>`.
- Read-only. No test, build or merge ran. Upstream PR #389 diff was read with `gh pr diff`.

## Lead results (short)

| Lead | Result |
|---|---|
| QP-07 (5 s wait on the first play after a launch) | **Upstream does not have it.** Upstream `waitForLoaded()` polls `player.isLoaded`: on a first source `isLoaded` is false, so phase 1 exits at once and phase 2 returns at the first `true` (≤50 ms). QP-07 is a regression of Qariah's own event-driven rewrite (`e7643ad1`, 2026-06-19), fixed by `189a8fe8`. The QP-07 rule must travel with the rewrite (PLY-U9), never alone. |
| Ghost playback / `playOpId` (#266, upstream #315) | Upstream now has the same `playOpId`, `invalidatePlayOps()`, `currentPlayOpId()` and the `restoreSession` op checks (merged from Qariah #315). Qariah carries more: the op check after `play()` in `loadTrackAtIndex`, `LoadOutcome`, `settledAfterAutoPlay`, the op check in `play()`, `pauseForEmptyQueue()` (PLY-U1, U2, U9, U11). |
| Mini-player ✕ (#227) and `playerStore.stop()` | Gone. No `mini-player-close` testID and no `stop()` in `components/player` or `services/player`. Same as upstream on that point. |
| restoreSession load race, playlist restore (#271), boot order | All generic. Upstream still rebuilds from `recentTracks[0]` (PLY-U3), still throws `Player not set` (PLY-U11), and has a new hang of its own (PLY-U4). |
| Widget Play keeps the saved position (#285) | Generic (PLY-U8). |
| Queue clears the overlays (#295), ✕ on screen (#258) | Generic (PLY-U7). |
| `accessible={false}` on `PlayerSheet` | Bayaan has the same gap: gorhom 5.x `DEFAULT_ACCESSIBLE = true`, label "Bottom Sheet" (`node_modules/@gorhom/bottom-sheet/src/components/bottomSheet/constants.ts:29`); upstream `PlayerSheet.tsx:363` passes no `accessible` (PLY-U6). |
| Playback telemetry and analytics in player code | QARIAH-ONLY. The provider part (≈130 lines) can move out now (PLY-S6). The service and store parts need a small seam (PLY-U23, S7). |
| Upstream fixes since July | Upstream added `waitForPlayer()` for the car (`97ca22be`), the widget/restore wait (`ed098d01`) and the car guards in `restoreSession` (`be22167f`, `cce4fd40`). The car guard added the PLY-U4 hang. Upstream fixed none of the Qariah bugs below. |

## A. Upstream candidates

| id | class | title | files | Qariah commits / PRs / ids | proof upstream is still broken | impact for Bayaan | size | deps on Qariah code | conf |
|---|---|---|---|---|---|---|---|---|---|
| PLY-U1 | GENERIC-FIX | Clear cache pauses the audio, keeps the player, clears the lock screen | `ExpoAudioService.ts` (`cleanup`, `reset`), `playerStore.ts` (`cleanup`, `pauseForEmptyQueue`), `LockScreenService.ts` (queue-empty and Mushaf-override clear) | `0daa40d1`, `4a2f2a9d`, `8c13a7a2`; TECH_DEBT #235, #218 part 2; draft B `upstream-draft/s45-235` | `playerStore.ts:866` calls `expoAudioService.cleanup()`, which sets `this.player = null` (`ExpoAudioService.ts:465`); the provider injects the player only on mount (`ExpoAudioProvider.tsx:180`); nothing pauses | After Settings → Clear cache the audio plays with no player UI, and every later play fails until a restart | ≈40 src lines + tests `clearPlayerCache.test.ts` (206), `LockScreenService.queueEmpty.test.ts` (239) | None after the draft dropped the diag mocks. Draft B needs a rebase: upstream changed `LockScreenService.ts` 6 times after its base `6dd37983` (adhkar lock screen, 2026-10-13..15). Needs U2 first | high |
| PLY-U2 | GENERIC-FIX | `removeFromQueue` settles the loading state; autoplay intent read before the reload; pause when the queue empties | `playerStore.ts` | `ef9c53ff`, `8c13a7a2`; TECH_DEBT #237 (Osman's follow-up note on Bayaan #315); draft A `upstream-draft/s45-237` | `playerStore.ts:631` reads `state.playback.state === 'playing'` (a superseded skip is `'loading'`); `:649` clears only `queueLoading`, so `trackLoading` stays true | Remove the current track while a skip loads: the full-player controls stay dead | ≈75 src + `playerStore.removeFromQueue.test.ts` (405) | None. Draft A base is still current for `playerStore.ts` | high |
| PLY-U3 | GENERIC-FIX | Restore the persisted queue as the session; refresh the current track's URL and labels | `restoreSession.ts` (`restorePersistedQueue`, `withPlayableUrl`, `withCurrentContainer`, `withCurrentLabels`, hydration timer clear) | `735d5112`, merge `1f666fd7`; TECH_DEBT #271 | `restoreSession.ts:78` uses the persisted queue only for an upload; `:104` rebuilds from `recentTracks[0]` and returns when it is empty. Upstream persists the queue (`partialize`) | A playlist or downloads session comes back as another track or a 114-surah list; with no recent track, nothing loads and Play gives no audio (Qariah proved it on prod vc2027, same code) | ≈190 src + `restoreSession.persistedQueue.test.ts` (1,343; the U3 subset) | None: `resolveFilePath`, `getReciterByIdSync`, `generateSmartAudioUrl` are upstream | high |
| PLY-U4 | GENERIC-FIX | `pendingRestoreLoad()` settles when a car took the queue first | `restoreSession.ts` (move the car check into the `try`) | part of `33634c36` / `be22167f` follow-up | `restoreSession.ts:242`: `if (hasCarReplacedQueue()) return;` runs before the `try`, so `finally { settle() }` never runs; `handleWidgetCommand.ts:112` awaits it | After a car cold start, every widget Play/Pause hangs until a restart | 3 lines + 1 test | None | high |
| PLY-U5 | GENERIC-FIX | Defer Skia paragraph dispose behind a UI-queue barrier | `SkiaVerseText.tsx`, `WBWVerseView.tsx` (+ `utils/skiaDeferredDispose.ts`, `SkiaLine.tsx`) | `62335a37`; issue #458, Sentry QARIAHV2-3X | `SkiaVerseText.tsx:275-276`, `WBWVerseView.tsx:600-601` call `dispose()` in the effect cleanup | Fatal iOS abort ("disposed object") on a re-layout. Qariah's own merged #300 added these disposes, so Qariah owes the fix | ≈24 lines here | None | high — **same PR as MSH-U1; do not count twice** |
| PLY-U6 | GENERIC-FIX | `accessible={false}` on the player `BottomSheet` | `PlayerSheet.tsx` | `b965c25b` (Sprint 50) | gorhom default `accessible: true` + label "Bottom Sheet"; upstream `<BottomSheet>` at `PlayerSheet.tsx:363` passes none | VoiceOver and TalkBack users reach no full-player control | 4 lines | None | high. **Conflicts with #389** (see E) |
| PLY-U7 | GENERIC-FIX | Queue rows keep the ✕ on screen; the list clears the top bar and the controls | `QueueList.tsx`, `PlayerContent/index.tsx` | `84e8bdbf` (#258), `436745a0` (#295) | `QueueList.tsx:273` puts `<TrackItem>` (outer view, no flex, RN `flexShrink: 0`) next to the ✕; `:362` pads only 8/20 under absolute overlays | The ✕ is past the screen edge on every row (cannot remove from queue); the first and last rows sit under the overlays | ≈80 src + `QueueList.removeButton.test.tsx` (289), `PlayerContent.queueInsets.test.tsx` (356) | The remove label uses `qariah:a11y.removeFromQueue`: move it to upstream `player:a11y` | high |
| PLY-U8 | GENERIC-FIX | The restore's seek position is not overwritten by the source's 0; widget Play plays the held source | `restoreSession.ts` (`isRestoreSeekPending`), `ExpoAudioProvider.tsx` (2 guards), `handleWidgetCommand.ts` | `33634c36`, `911c44c9`; TECH_DEBT #285 | Provider writes `position: status.currentTime` (`ExpoAudioProvider.tsx:237`) and saves progress (`:120`) while the seek is in flight; `handleWidgetCommand.ts:114` reloads when `getIsLoaded()` is false (Android buffers after a seek) | Widget Play and the next cold start resume at 0:00, not at the saved place | ≈45 src + `handleWidgetCommand.coldRestore.test.ts` (104), `ExpoAudioProvider.restoreSeek.test.tsx` (176), test edits | The widget part needs `holdsSource()` (U9). The provider part stands alone | med-high |
| PLY-U9 | GENERIC-FIX | A failed load is not reported `ready`; `play()` waits for / loads the shown track; a late error shows Play; event-driven load wait with the QP-07 first-source rule | `ExpoAudioService.ts` (`waitForLoaded`, `holdsSource`, `runningLoad`, `setSourceLostHandler`, `sourcedPlayers`), `playerStore.ts` (`play()` load-first block, `settledAfterAutoPlay`, source-lost handler) | `5a9f8bd9`, `815b28af`, `189a8fe8` (QP-07), `e7643ad1`; TECH_DEBT #271, QP-07 | `ExpoAudioService.ts:155-157`: after a 5 s timeout with no error check it sets `currentUrl = url` and `'ready'`; upstream `play()` then calls `player.play()` on no source | Offline or a CDN error: Play shows Pause and plays nothing | ≈290 src + tests L1–L4, B6, B7 in `ExpoAudioService.test.ts`, `restoreSession.persistedQueue.test.ts` (rest) | Strip `notePlayback*`. Do not repeat the in-code claim that the `isLoaded` poll caused the Redmi freeze (see E) | med |
| PLY-U10 | GENERIC-FIX | Roles and labels on the full-player and mini-player controls; iOS slider as one adjustable element | `Controls.tsx`, `ControlButtons/index.tsx`, `Header.tsx`, `ProgressBar.tsx`, `TrackInfo.tsx` (love), `QueueList.tsx` (✕), `MiniPlayer`/`FloatingPlayer` (`accessibilityState.busy`) | `ee603a22`, `3eddfed3`, `21117617`, `67690145` | Upstream `Controls.tsx:87,112,124` and the `ControlButtons`/`Header` `Pressable`s have no `accessibilityLabel` | Screen readers say "button" or "15" for every icon control | ≈180 src + `playerControlsA11y.test.tsx` (429), `miniPlayerA11y.test.tsx` (162) | Keys are in `qariah:a11y.player.*`: move them to upstream `player:a11y` (en + ar; upstream keeps `a11y.openPlayer` there). testIDs optional | med-high |
| PLY-U11 | GENERIC-FIX | Boot order: `loadTrack()` and `play()` wait for `setPlayer()`; stale-load generation; restore checks it still owns the player; `initialize()` failure does not block `setPlayer()`; optimistic toggle re-syncs | `ExpoAudioService.ts`, `playerStore.ts`, `restoreSession.ts` (`restoreStillOwnsPlayer`), `ExpoAudioProvider.tsx`, `Controls.tsx`, `TabletPlayer.tsx`, `TabletPlayerControlsColumn.tsx` | `4ea6b899`, `d16b73bb`, `74188fc8`, `3885b659`; TECH_DEBT #218 parts 1–5; draft C `upstream-draft/s45-218` (part 5 only) | `ExpoAudioService.ts` `loadTrack()` throws `Player not set`; `play()` returns with no audio; `restoreSession` has no generation check | Rare (12 of 12 Pixel 3 cold starts were safe): a tap shows Pause and no audio | ≈140 src + `restoreSession.test.ts` (330), `playerStore.earlyPlay.test.ts` (329), `playerStore.playWait.test.ts` (164), `controlsOptimistic.test.tsx` (104), `ExpoAudioProvider.init.test.tsx` (151) | Draft C needs a rebase over 2 upstream `ExpoAudioProvider.tsx` commits. Use upstream's public `waitForPlayer()` (S2) | med (low impact) |
| PLY-U12 | GENERIC-FIX | Lock screen and car show names in the UI language | `LockScreenService.ts` (`mainMetadata`, Mushaf artist), `CarPlaybackBridge.ts` | `e786ef7c`, `c3c69e22`; TECH_DEBT #311 | `LockScreenService.ts:282` uses `track.title`, `:413` `reciterName`; `CarPlaybackBridge.ts:98,110` use `track.artist`; upstream players already use `getTrackDisplayTitle`/`getTrackArtistDisplay` | Arabic UI: the app shows Arabic names, the lock screen and CarPlay show English | ≈40 src | The Mushaf part uses `getReciterIdForRewayat` (Qariah): upstream uses `getReciterDisplayName({name})` (name-key match). Upstream should also localise the car `title` (Qariah did not) | med-high |
| PLY-U13 | SEAM-CANDIDATE | Upstream reads the flags it already declares: `adhkar`, `ambientAudioOverlay`, `userUploads` | `ExpoAudioProvider.tsx` (adhkar engine start), `PlayerSheet.tsx` (3 sites), `ControlButtons`, `TabletPlayer`, `TabletPlayerControlsColumn`, `PlayerContent` (optional `onAmbientPress`), `CarSnapshotService.ts` (`ensureUploadsLoaded`) | `1daf3302`, `d2c0f1f2`, Pass B review M1 | `config/featureFlags.ts:13-15` declares the flags; `git grep "isFeatureEnabled('adhkar'\|'ambientAudioOverlay'"` on upstream finds no reader; `CarSnapshotService.ts:205` loads uploads with no flag check | None for Bayaan (defaults true). Retires the override | ≈85 lines here (more in sheets / RecitersView / routes for adhkar) | None. Seam shape: existing flags, default true | high |
| PLY-U14 | SEAM-CANDIDATE | Follow-Along registry uses `timestampFetchService.hasSource()` (completes RFC-019) | `store/timestampStore.ts` | `e2086ce8` | `timestampStore.ts:173` reads `rewayat.has_timestamps` and ignores `branding.timestampLocalSurahList`, which `hasSource()` (`TimestampFetchService.ts:75`) consults | None for Bayaan. A fork's bundled timings stay hidden from the badge and sheets | ≈19 | None | high |
| PLY-U15 | GENERIC-FIX | iOS: native sliders stay left to right when UIKit runs RTL | `ProgressBar.tsx`, `TabletPlayer.tsx`, `TabletPlayerControlsColumn.tsx`, `AdhkarAudioControls.tsx` (+ other areas) | `d63d6ae7` | Upstream sliders sit in `forceLTR` (Yoga only); a UISlider under an RTL iOS localization (device in Arabic) still mirrors | Arabic iPhone users: the progress bar fills from the right | ≈15 here | Move `launchLocalizationIsRTL` + `invertLtrNativeSlider` from `i18n/qariahIosLanguage.ts` to `utils/rtl.ts`; the `AppleLanguages` writer stays Qariah | med (not checked on an upstream build) |
| PLY-U16 | SEAM-CANDIDATE | Upstream widget suites pin their own flag and widget-list values | 5 widget test files | Sprint 46/47 | Upstream suites read the real `config/featureFlags` and `nativeWidgets.config`; RFC-007 tells forks to replace those files, so a fork must mock them back | None for users; a fork can run upstream suites unchanged | ≈53 test lines | `test-utils/upstreamFeatureFlags.ts` pattern, or `jest.mock` with the defaults in each suite | med |
| PLY-U17 | SEAM-CANDIDATE | `initialScrollIndex` memo re-runs when the catalog loads (RFC-013 seam reactivity) | `QuranView/index.tsx` | `6f64a6f8` | The memo at upstream `QuranView` calls `branding.initialPlayerVerseKey` and has no catalog dependency | None for Bayaan (it sets no `initialPlayerVerseKey`) | ≈16 | None (`useReciterStore.isInitialized` is upstream) | low-med |
| PLY-U18 | GENERIC-FIX | Car snapshot's first write waits for the session restore | `CarSnapshotService.ts` | Pass B review (Sprint 46) | `CarSnapshotService.ts:276` builds the full snapshot JSON at once on every cold start, with no car | Cold-start work competes with the restore and the first render | ≈12 + `CarSnapshotService.uploadsGate.test.ts` (129, shared with U13) | None (`waitForSessionRestored` is upstream) | low-med (not measured) |
| PLY-U19 | GENERIC-FIX | `rewayah_id` on `playback_completed` | `ExpoAudioProvider.tsx` (+ `services/analytics/events.ts` 1 line) | `1a396914`; TECH_DEBT #296 | `ExpoAudioProvider.tsx:290` sends `rewayah_id` on start; `:429` omits it on completion | Bayaan's dashboard gets a finish rate per riwayah (precedent: upstream merged Qariah #255) | 4 + `ExpoAudioProvider.playbackCompleted.test.tsx` part | None | med |
| PLY-U20 | GENERIC-FIX | Narrow `useRecentlyPlayedStore` selector | `TabletPlayerReciterColumn.tsx` | `9dc108a8` (Sprint 30 B3) | `TabletPlayerReciterColumn.tsx:79` subscribes to the whole store | Re-render on every recent-progress write (precedent: upstream merged #316) | 1 | None | med |
| PLY-U21 | GENERIC-FIX | Mini players and queue rows use the track artwork URL | `MiniPlayer`, `FloatingPlayer`, `TabletDockedPlayer`, `QueueList` (+ `components/TrackItem.tsx`, `utils/trackArtworkUrl.ts`) | `0198540b`, `fbaa2552`; TECH_DEBT #262 | Upstream mini players pass only `reciterName` to `ReciterImage` | Low: Bayaan's fallback catalog has `image_url: null` for every reciter and relies on bundled photos | ≈12 + helper 26 + `miniPlayerArtwork.test.tsx` (147) | None | low |
| PLY-U22 | GENERIC-FIX | Android 13+: request `POST_NOTIFICATIONS` at audio init | `ExpoAudioProvider.tsx` (+ manifest, native area) | `73c93b26` (Sprint 24) | Upstream manifest has no `POST_NOTIFICATIONS`; nothing requests it for playback | Claimed: OEMs kill background playback. Android docs exempt media-session notifications; evidence is one tester report | ≈25 generic lines (the denial bookkeeping is Qariah, S6) | `useBackgroundPlaybackStore` lines must stay out | low |
| PLY-U23 | SEAM-CANDIDATE | `ExpoAudioServiceState` carries the source URL; listeners survive `cleanup()` | `ExpoAudioService.ts` | — | `notifyListeners()` sends no URL; `cleanup()` clears `stateListeners` | None. Lets telemetry subscribe instead of inline calls (S7) | ≈6 upstream; retires ≈18 Qariah lines | None | low |

## B. Simplify downstream

| id | class | what to do | files | lines retired | risk | conf |
|---|---|---|---|---|---|---|
| PLY-S1 | ADOPT-UPSTREAM | When upstream #380 merges, switch the 7 stores to its `createGuardedJSONStorage` (`utils/guardedJSONStorage.ts`) and feed Qariah's storage-write notice through its `setPersistStorageErrorHandler` | `playerStore.ts`, `downloadStore.ts`, `favoriteRecitersStore.ts`, `lovedStore.ts`, `recentlyPlayedStore.ts`, `ambientStore.ts`, `playCountStore.ts` (+ `services/storage/*`, other area) | ≈55 here (+397 helper elsewhere) | Qariah's helper has extras (write notice; 17 stores). Check parity before the swap; `hydration-failure-destructive.test.ts` must pass on upstream's helper | med (waits for #380) |
| PLY-S2 | ADOPT-UPSTREAM | Use upstream's array `waitForPlayer()`/`playerWaiters`; `reset()` releases the array | `ExpoAudioService.ts` | ≈15 | None: same contract (Qariah's own comment says so); draft C already uses upstream's | high |
| PLY-S3 | REVERT | Restore upstream comment text: `PlayerSheet` backdrop and `sheetUntouchable` comments (upstream has its own from Qariah #308), `MiniPlayer`/`FloatingPlayer` a11y comments (upstream has its own from #315), `QuranView` RFC-014 comments (they narrate Qariah's branding), `playerStore.loadRace.test.ts` header | 5 files | ≈87 | None. Also cuts conflicts with #389 | high |
| PLY-S4 | REVERT | Drop the #270 spacing (14→16, gap 10→12, 8/20→12/12) and its #421 `flex: 1` follow-up | `MiniPlayer/index.tsx`, `FloatingPlayer/index.tsx` | ≈30 | Visual. #270 was for the play/close cluster, and the ✕ is gone (#227); #421 only fixed clipping that #270's 12/12 caused. With upstream 8/20 the iOS 26.5 accessory content sits ≈3 pt low (not clipped). Owner decision | low-med |
| PLY-S5 | REVERT | Remove the Redmi `play:*` phase breadcrumbs (investigation closed 2026-06-20) | `playerStore.ts` (≈10 calls), `PlayerContent/index.tsx` (first-render block) | ≈30 | Lose phase timing for a future play-path freeze in the diagnostics cohort | med |
| PLY-S6 | MOVE-OUT | Move the playback-kill sentinel, `notePlaybackProgress`, `notePlaybackCompleted` and the notification-denial bookkeeping into a Qariah `PlaybackObservers` module that attaches its own `playbackStatusUpdate` listener to `expoAudioService.getPlayer()` after `waitForPlayer()`, plus its own `AppState` listener | `ExpoAudioProvider.tsx` | ≈130 | A second native status listener; re-implement the throttle; keep "armed on playing, disarmed on first non-playing non-buffering" semantics | med |
| PLY-S7 | MOVE-OUT | Feed `playbackHealth` and the 5 `playback` action breadcrumbs from `addStateListener` (needs U23) or a `playerStore.subscribe`, not inline calls | `ExpoAudioService.ts`, `playerStore.ts` | ≈30 | `notePlaybackPlayRequested` marks the request before `player.play()`; a state event comes after it resolves (a few ms) | low-med |
| PLY-S8 | MOVE-OUT | Move the QF sync side effects to `services/userState` store subscriptions; move `addFavoriteRecitersBatch` into `v1Restore.ts` as one `setState` | `favoriteRecitersStore.ts`, `recentlyPlayedStore.ts` | ≈70 | Skip the hydration change; avoid an echo when a QF pull writes the store; `startNewChain` must stay distinct from progress writes (compare the head key) | med-low |
| PLY-S9 | REVERT | Drop the `sheetMode !== 'full' ? null` lazy mount of the player content | `PlayerSheet.tsx` | ≈11 | Commit `b1e3b3f2` names the `SurahItem` subscription as the QARIAHV2-J root cause; this gate is a "companion" with no own measurement. #389 keeps the content "always mounted" by design, so upstream will not take the gate and it conflicts | low-med |
| PLY-S10 | REVERT | Drop `key={currentSurah}` on the `QuranView` `FlashList` after one device check of a fast surah switch on a partial recitation | `QuranView/index.tsx` | ≈9 | Stale-list scroll can land on the wrong ayah. No repro on record since May; Qariah's own comment calls it orthogonal | low |
| PLY-S11 | MOVE-OUT | Replace `markCarRootBoot()` in `CarRoot` with a boot-source argument read by the existing `qariahBootStarted` hook in `appBoot.ts` | `CarRoot.tsx`, `CarRoot.test.tsx` | ≈7 | Needs a 1-line `bootApp(source)` change in `appBoot.ts` (already Qariah-hooked) | low |
| PLY-S12 | REVERT | (Do not do.) `((await …) ?? 0)` paren in `handleWidgetCommand.ts` | `handleWidgetCommand.ts` | 1 | Prettier 3.8.1 (upstream's own lockfile) writes Qariah's form; a revert fails `prettier --check` | — |

## C. Keep (justified)

- **QARIAH-ONLY — ayah range in `TrackInfo.tsx`** (≈30 lines): partial recitations use `surah_metadata`, which upstream `data/reciterData.ts` does not have.
- **QARIAH-ONLY — `recitationAudioUrl()` in `utils/audioUtils.ts`** (3 lines; TECH_DEBT #70): suffixed partial files. A `branding` URL-builder seam could retire it with the same lines in `mushafAudioUtils.ts` and `dataService.ts`; low value while upstream has no partials.
- **QARIAH-ONLY — queue subtitle (B2) in `QueueList.tsx` + `PlayerContent`** (≈30 lines): May 2026 user-feedback feature. Weak keep (see E).
- **QARIAH-ONLY — Mushaf lock-screen id lookup** (`getReciterIdForRewayat`, ≈5 lines left after U12): Qariah catalog names.
- **QARIAH-ONLY — testIDs** on the player controls (≈25 lines): the iPhone driver and `.maestro` flows use them. They can ride with U10.
- **QARIAH-ONLY — `playRecitation.ts`** (A, 42 lines): Sprint 48 Listen and notification features.
- **QARIAH-ONLY tests** for Qariah code: `downloadAudioUrl.test.ts`, `recitationAudioUrl*.test.ts`, `playRecitation.test.ts`, the playback-health test in `playerStore.loadRace.test.ts`, the telemetry mocks in `ExpoAudioService.test.ts`.
- **SEAM-CONSUMER — `QuranView` RFC-014 `'native'` and RFC-013 `initialPlayerVerseKey`**: no code divergence beyond U17, S3 and S10.

## D. Coverage (every file)

| file | numstat (+/−) | class(es) |
|---|---|---|
| components/adhkar/AdhkarAudioControls.tsx | 3/0 | U15 |
| components/player/v2/FloatingPlayer/index.tsx | 29/14 | S3, S4, U10, U21, QARIAH-ONLY (testIDs) |
| components/player/v2/MiniPlayer/index.tsx | 40/14 | S3, S4, U10, U21, QARIAH-ONLY (testIDs) |
| components/player/v2/PlayerContent/ControlButtons/index.tsx | 58/14 | U10, U13 |
| components/player/v2/PlayerContent/Header.tsx | 14/2 | U10 |
| components/player/v2/PlayerContent/PlaybackControls/Controls.tsx | 30/0 | U10, U11 |
| components/player/v2/PlayerContent/PlaybackControls/ProgressBar.tsx | 58/0 | U10, U15 |
| components/player/v2/PlayerContent/QueueList.tsx | 101/24 | U7, U10, U21, QARIAH-ONLY (B2) |
| components/player/v2/PlayerContent/QuranView/SkiaVerseText.tsx | 6/2 | U5 (= MSH-U1) |
| components/player/v2/PlayerContent/QuranView/WBWVerseView.tsx | 12/4 | U5 (= MSH-U1) |
| components/player/v2/PlayerContent/QuranView/index.tsx | 41/12 | U17, S3, S10 |
| components/player/v2/PlayerContent/TrackInfo.tsx | 54/3 | U10, QARIAH-ONLY (ayah range) |
| components/player/v2/PlayerContent/index.tsx | 26/2 | U7, U13, S5, QARIAH-ONLY (B2) |
| components/player/v2/PlayerSheet.tsx | 57/21 | U6, U13, S3, S9 |
| components/player/v2/TabletPlayer.tsx | 23/10 | U11, U13, U15 |
| components/tablet/TabletDockedPlayer.tsx | 3/0 | U21 |
| components/tablet/TabletPlayerControlsColumn.tsx | 23/13 | U11, U13, U15 |
| components/tablet/TabletPlayerReciterColumn.tsx | 1/1 | U20 |
| services/audio/ExpoAudioProvider.tsx | 221/6 | S6, U8, U11, U13, U19, U22 |
| services/audio/ExpoAudioService.ts | 357/54 | U1, U9, U11, S2, S7 |
| services/audio/LockScreenService.ts | 60/16 | U1, U12, QARIAH-ONLY (id lookup) |
| services/audio/__tests__/ExpoAudioService.test.ts | 528/15 | tests of U1, U9, U11; S7 mocks |
| services/car/CarPlaybackBridge.ts | 6/2 | U12 |
| services/car/CarRoot.tsx | 2/0 | S11 |
| services/car/CarSnapshotService.ts | 21/1 | U13, U18 |
| services/car/__tests__/CarRoot.test.tsx | 5/0 | S11 |
| services/player/store/__tests__/playerStore.loadRace.test.ts | 33/2 | U9 mocks, S7, S3 |
| services/player/store/downloadStore.ts | 3/3 | S1 |
| services/player/store/favoriteRecitersStore.ts | 62/23 | S1, S8 |
| services/player/store/lovedStore.ts | 3/3 | S1 |
| services/player/store/playerStore.ts | 299/20 | U1, U2, U9, U11, S1, S5, S7 |
| services/player/store/recentlyPlayedStore.ts | 17/15 | S1, S8 |
| services/player/utils/__tests__/restoreSession.loadRace.test.ts | 92/3 | U8, U11 |
| services/player/utils/restoreSession.ts | 226/32 | U3, U4, U8, U11 |
| services/widgets/__tests__/defaultDeps.test.ts | 7/2 | U8 |
| services/widgets/__tests__/enabledWidgets.test.ts | 10/1 | U16 |
| services/widgets/__tests__/syncConfiguredWidgets.test.ts | 13/0 | U16 |
| services/widgets/__tests__/syncContentWidgets.test.ts | 13/0 | U16 |
| services/widgets/__tests__/syncWidgets.test.ts | 7/0 | U16 |
| services/widgets/handleWidgetCommand.ts | 7/2 | U8, S12 |
| store/ambientStore.ts | 3/3 | S1 |
| store/playCountStore.ts | 2/3 | S1 |
| store/timestampStore.ts | 19/1 | U14 |
| utils/audioUtils.ts | 3/3 | QARIAH-ONLY (partial URL) |
| A: PlaybackControls/__tests__/controlsOptimistic.test.tsx | 104 | U11 |
| A: PlayerContent/__tests__/PlayerContent.queueInsets.test.tsx | 356 | U7 |
| A: PlayerContent/__tests__/QueueList.removeButton.test.tsx | 289 | U7, U10 |
| A: PlayerContent/__tests__/playerControlsA11y.test.tsx | 429 | U10 |
| A: v2/__tests__/miniPlayerA11y.test.tsx | 162 | U10 |
| A: v2/__tests__/miniPlayerArtwork.test.tsx | 147 | U21 |
| A: services/__tests__/downloadAudioUrl.test.ts | 142 | QARIAH-ONLY |
| A: services/audio/__tests__/ExpoAudioProvider.adhkarGate.test.tsx | 170 | U13 |
| A: services/audio/__tests__/ExpoAudioProvider.init.test.tsx | 151 | U11 |
| A: services/audio/__tests__/ExpoAudioProvider.playbackCompleted.test.tsx | 169 | U19, S6 (notification part) |
| A: services/audio/__tests__/ExpoAudioProvider.restoreSeek.test.tsx | 176 | U8 |
| A: services/audio/__tests__/LockScreenService.queueEmpty.test.ts | 239 | U1 |
| A: services/car/__tests__/CarSnapshotService.uploadsGate.test.ts | 129 | U13, U18 |
| A: services/player/store/__tests__/hydration-failure-destructive.test.ts | 373 | S1 |
| A: services/player/store/__tests__/playerStore.earlyPlay.test.ts | 329 | U11 |
| A: services/player/store/__tests__/playerStore.playWait.test.ts | 164 | U11 |
| A: services/player/store/__tests__/playerStore.removeFromQueue.test.ts | 405 | U2 |
| A: services/player/utils/__tests__/clearPlayerCache.test.ts | 206 | U1 |
| A: services/player/utils/__tests__/playRecitation.test.ts | 92 | QARIAH-ONLY |
| A: services/player/utils/__tests__/restoreSession.persistedQueue.test.ts | 1,343 | U3, U9 |
| A: services/player/utils/__tests__/restoreSession.test.ts | 330 | U11 |
| A: services/player/utils/playRecitation.ts | 42 | QARIAH-ONLY |
| A: services/widgets/__tests__/handleWidgetCommand.coldRestore.test.ts | 104 | U8 |
| A: utils/__tests__/recitationAudioUrl.catalog.test.ts | 96 | QARIAH-ONLY |
| A: utils/__tests__/recitationAudioUrl.test.ts | 237 | QARIAH-ONLY |
| A: utils/recitationAudioUrl.ts | 69 | QARIAH-ONLY |

Class counts (intents): GENERIC-FIX 18 (U1–U12, U15, U18–U22), SEAM-CANDIDATE 5 (U13, U14, U16, U17, U23), REVERT 6 (S3, S4, S5, S9, S10, S12), ADOPT-UPSTREAM 2 (S1, S2), MOVE-OUT 4 (S6, S7, S8, S11), QARIAH-ONLY keep 6, SEAM-CONSUMER 1.

## E. Notes for the adversarial reviewer

**Upstream PR #389 (morphing player, Osman, open, updated 2026-10-23).** It touches 9 of my files.
- `PlayerSheet.tsx` (−357): the body moves to a new `PlayerBody.tsx`; the gorhom container stays the default. All 6 Qariah hunks conflict (3 ambient gates, `accessible={false}`, the lazy mount, 2 comments). Plan: revert the comments now (S3); drop the lazy mount (S9: #389 states the content is "always mounted" by design); ask on #389 for `accessible={false}` on the gorhom `<BottomSheet>` and the `ambientAudioOverlay` read in `PlayerBody`. Then Qariah carries 0 lines in these two files. A post on #389 is an owner action.
- `MiniPlayer` and `FloatingPlayer`: #389 wraps the JSX in `GestureDetector` and re-indents it, so every Qariah JSX hunk conflicts (testIDs, `busy`, `trackArtworkUrl`, comments). Send the mini-player parts of U10 and U21 after #389 merges, rebased on it. S3 and S4 shrink the conflict.
- `TrackInfo`, `TabletDockedPlayer`, `PlayerContent`, `TabletPlayer`, `TabletPlayerControlsColumn`: the #389 hunks do not overlap Qariah's hunks (unchanged lines between them). Expected clean; not verified by a merge (read-only rule).
- Effect on the plan: the store and service fixes (U1–U4, U8, U9, U11) and most of U10 touch no #389 hunk. Send them now. Only the gorhom-container and mini-player items wait for #389.
- Upstream #357 (translations) touches `QuranView/index.tsx` imports near Qariah's `useReciterStore` import: a small conflict is possible.

**Weak or uncertain verdicts.**
- PLY-U9: the code comment in `ExpoAudioService.ts` says the `isLoaded` poll caused the Redmi JS hard-lock. `planning/redmi-play-freeze-investigation.md` line 3 says the event-driven wait was kept "as a strictly-safer pattern, not as the freeze fix" (H3 was the fix). The rewrite also caused QP-07, which upstream's poll does not have. So the upstream case for U9 is the #271 error path only. If upstream declines it, weigh a REVERT to the poll (lose the `error` detection) against keeping ≈290 lines.
- PLY-S9 (lazy mount): no own measurement exists.
- PLY-S4 (spacing): a visual owner decision.
- B2 queue subtitle (keep): product only; a minimum-divergence reviewer can call it REVERT or offer it upstream.
- PLY-S10 (`key={currentSurah}`): no recorded repro.
- PLY-U22 (`POST_NOTIFICATIONS`): Android docs exempt media-session notifications; evidence is one tester report (`planning/retro-sprint-24.md`).
- PLY-U15: the RTL slider claim is from Qariah's code comment; I did not see it on an upstream build.
- PLY-U18 and U20: perf claims with no measurement.

**Drafts.** `upstream-draft/s45-237` (A) base is current for `playerStore.ts`. `s45-235` (B) needs a rebase over 6 upstream `LockScreenService.ts` commits; `s45-218` (C) over 2 `ExpoAudioProvider.tsx` commits. TECH_DEBT #218 still says upstream has no `playOpId`; that is out of date.

**Cross-area.** U5 = MSH-U1 (one PR). U13's adhkar gate also lives in `components/sheets/sheets.tsx`, `RecitersView.tsx` and the adhkar routes. S1's helper lives in `services/storage/`. U10 and U7 need upstream `player:a11y` keys (en + ar).

**Transparency.** One `git show 0198540b` output included `DIVERGENCE_LEDGER.md` rows for #262 (that commit edits the ledger). I did not use them; the U21 verdict comes from `ReciterImage.tsx`, `artworkUtils.ts` and `data/reciters-fallback.json` upstream.
