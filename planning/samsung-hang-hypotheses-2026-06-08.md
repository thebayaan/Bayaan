# Samsung "unable to use the app" — ranked root-cause hypotheses (2026-06-08)

> **⚠️ SUPERSEDED (2026-06-30).** The pressure / cold-render-race diagnosis in this doc **did not pan out.** The real freeze cause was an invisible UI layer — the gorhom `BottomSheetBackdrop` eating touches on a slow CPU (the Redmi-freeze **H3** fix, PR #214/#227). **Do NOT act on the "add cold-pressure to the boot-gate" recommendation below** — it was removed from `qariah-boot-gate-verify` for exactly this reason. F-A (reciter skeleton) is the #114 `neighborsReady` *dropped-fix* class (find it in the diff), now monitored in the field via `useContentReadyWatchdog` → `screen-content-stalled`. Kept as the investigation record only.

**Two distinct failures on one Samsung (One UI, Android 14/15-era), both reproducing across reinstalls:**

- **F-A: Reciter-profile surah list stuck on grey skeleton forever.** Header renders (photo, name, "N recitations", country, single rewaya tab e.g. "Hafs · Murattal"); audio can be playing; the surah list below never resolves.
- **F-B: Sometimes stuck on the green splash logo** (never reaches the app).

These are almost certainly **two separate bugs** with different mechanisms. F-A is a `neighborsReady`-gate render race in `ReciterProfile.tsx`; F-B is an unbounded-`await` cold-start hang in `_layout.tsx prepare()`. Ranked separately below.

---

## The decisive new evidence from the media (read this first)

The owner's framing was "Zaynab worked / Chaymae+Maria hang → reciter-specific." **The frames falsify that.**

| Frame | Session | Reciter | Surah list |
|---|---|---|---|
| `v0522/f023` | 5/22 fresh install, warm Continue-Listening item | **Zaynab Talha** (Hafs · Murattal, single tab) | ✅ **renders** — "JUZ 1 / 1. Al-Fatihah / 2. Al-Baqarah" |
| `v0530b/f012` | 5/30 reinstall, cold | **Zaynab Talha** (Hafs · Murattal, single tab) | ❌ **skeleton hang** — same reciter, same single tab |
| (pasted screenshot) | 5/30 | Chaymae Belhadri (Warsh) / Hajjah Maria Ulfah (Hafs) | ❌ skeleton hang |

**Zaynab herself hangs in the 5/30 reinstall session.** So the differentiator is **NOT the reciter** (timestamps / surah_metadata / warm-item). It is **session/cold-start render timing**. Whatever makes the profile resolve is present in a warm 5/22 session and absent (or loses a race) in a fresh 5/30 reinstall on this slower device. This is the single most important constraint and it reshapes the ranking: any "per-reciter data dependency" hypothesis is downgraded; any "single-tab `neighborsReady` race that loses under slow render" hypothesis is upgraded.

Supporting context from the frames:
- v0530b reaches Listen, Browse-by-Rewaya, the Warsh grid, and **Shuffle plays fine** (Al-A'raf / Ruweyda) — so catalog data IS loaded and `RECITERS` is populated. The profile header rendering "21 reciters", "114 recitations", the rewaya tab, and country all confirm `reciter` + `reciter.rewayat` are non-null. **The data is there; only the surah-list gate is stuck.**
- v0530a is the user opening Samsung App-info then **uninstalling**; v0530b is the **reinstall** → onboarding (`The Mushaf` card) → the hang. So F-A reproduces on a clean install, not just an upgraded one.
- Samsung App-info showed **Notifications: Blocked, Permissions: No permissions allowed**; device on WiFi at 18% battery.

---

# FAILURE A — Reciter-profile skeleton hang

The skeleton (`ReciterProfile.tsx:1143`, `{!neighborsReady && <SurahListSkeleton/>}`) is shown until `neighborsReady` flips true. `neighborsReady` is set by exactly two paths:
1. `handlePagerContentSizeChange` (line 811) — fires on the horizontal pager's `onContentSizeChange`.
2. The single-tab fallback `useEffect` (lines 847–853) — `if (tabs.length <= 1 && !pagerScrolledRef.current) { pagerScrolledRef.current = true; pagerOpacity.setValue(1); setNeighborsReady(true); }`.

For a Qariah single-rewaya reciter (`userUploads:false` → `tabs.length === 1`), path 1 is **known dead on Android** (the documented `onContentSizeChange` skip), so the whole feature hangs on path 2 firing. The PR #48 fix (path 2) **is present in current `qariah-main`** (verified at lines 847–853, last touched by `cae7bb0`; Sprint 30 `9dc108a` did not disturb it). So this is **not a simple regression of the fix being dropped again** — the fix is there but is **insufficient on this device**.

---

## A1 — `pagerScrolledRef` initialized `false` for single-tab reciters → the fallback effect can be pre-empted into a stuck state (HIGHEST CONFIDENCE)

**One-liner.** For a single-rewaya reciter, `pagerScrolledRef` starts `false` and the only thing that flips it + `neighborsReady` is a `useEffect` that runs *after* first paint; on a slow Samsung a competing path (or an early bail) can leave `pagerScrolledRef === true` while `neighborsReady` stays `false`, and nothing ever retries.

**Mechanism.**
- `pagerScrolledRef` init (line 331): `useRef(initialReciter != null && initialReciter.rewayat.length === 0)`. For a reciter **with** rewayat (every real reciter), this is `false`. So a single-tab reciter mounts with `pagerScrolledRef=false`, `neighborsReady=false`, `pagerOpacity=0`, skeleton shown.
- The dismissal depends entirely on the `tabs.length <= 1` effect (847). Effects run after commit. If anything sets `pagerScrolledRef.current = true` *without* also flipping `neighborsReady` — or if the effect's guard `!pagerScrolledRef.current` is already `false` by the time it runs — the effect's body is skipped and `neighborsReady` is never set. There is **no retry, no watchdog, no timeout** on this gate. One missed window = permanent skeleton.
- The warm/cold differential fits: in a warm session the component tree is hot, the single effect fires cleanly on the first commit; in a cold reinstall on a slow device, the extra GC/jank/extra re-renders during catalog upgrade (`bundleFirstCatalog` swaps `RECITERS` in the background and calls `useReciterStore.setState({isInitialized:true})`, re-rendering subscribers) widen the window for a re-render to land between "`pagerScrolledRef` set true" and "`neighborsReady` set true."

**Evidence FOR.**
- Zaynab hangs in 5/30 but renders in 5/22 — a *timing* race, exactly what a "fires-once-after-commit, no retry" gate produces under load. A per-reciter cause cannot explain the same reciter doing both.
- The gate has zero redundancy: no timeout fallback (unlike the `ReciterProfile` wrapper's `InteractionManager` race at line 1263 which *does* have a 300ms timeout). The pattern "guard a one-shot ref, no timeout" is the same shape that caused the original 2026-06-04 hang.
- `handlePagerContentSizeChange` is genuinely dead for single-tab on Android (documented at length lines 833–846), so there is no second line of defense.

**Evidence AGAINST / falsifier.**
- If the `tabs.length <= 1` effect always ran exactly once with `pagerScrolledRef` still `false`, `neighborsReady` would flip deterministically and this could never hang. To falsify: add a log in the effect's `else`/skip branch and on every render print `{tabsLength, pagerScrolled, neighborsReady}`; if on a hung Samsung the effect's body runs but the skeleton stays, the bug is downstream (see A2). If the effect body never runs, this hypothesis holds.

**Proposed fix (specific).** Make the gate self-healing and remove the one-shot dependency for single-tab. In `ReciterProfile.tsx`:
1. Derive single-tab dismissal from render, not an effect. Replace the lazy `neighborsReady` skeleton condition so that when `tabs.length <= 1` the skeleton is never shown:
   ```ts
   const showSkeleton = !neighborsReady && tabs.length > 1;
   // ...
   {showSkeleton && (<RNAnimated.View ...><SurahListSkeleton/></RNAnimated.View>)}
   ```
   and initialize `pagerOpacity` to 1 and `neighborsReady` defaulting true when `tabs.length <= 1` at first render (compute in `useState` initializer, not an effect). This eliminates the after-commit race entirely for the single-tab case (the dominant Qariah case).
2. Belt-and-suspenders: add a one-time timeout in the gate (mirror the wrapper's pattern) — `setTimeout(() => setNeighborsReady(true), 400)` cleared on the contentSize path — so even a multi-tab Android edge can never hang forever.

**Validate on release/device.** Build a release APK (`scripts/android-archive.sh`), install on a Samsung A-series (or the Pixel 3), cold-launch (force-stop first), open ≥3 single-rewaya profiles (Chaymae Belhadri / Hajjah Maria Ulfah / Zaynab) immediately after splash while the catalog background-upgrade is still in flight, and confirm surah rows render every time. Repeat 5× with force-stop between. The pre-fix repro is "open a profile within the first ~2s of a cold reinstall on a slow device."

---

## A2 — `renderedTabsRef` / lazy-tab population races the skeleton dismissal; tab content never mounts even after `neighborsReady` (HIGH)

**One-liner.** Even when `neighborsReady` flips, the actual `<SurahList>` only mounts if `renderedTabsRef.current.has(tab.id)`; that Set is filled by a non-reactive `for` loop keyed on `activeTab`/`activeIndex`, and if `activeIndex === -1` (active tab not yet in `tabs`) the loop adds nothing and the page renders `null` under a now-hidden skeleton — a blank or stuck view.

**Mechanism.**
- Lazy render (lines 873–882): `activeIndex = tabs.findIndex(t => t.id === activeTab)`. `activeTab` is seeded from `initialRewayatId ?? ''` (line 325). On the very first renders, if `tabs` hasn't been built with the rewaya yet (or `activeTab` is `''`), `activeIndex` is `-1`, `lazyStart=0`/`lazyEnd=min(.., -1)` → loop body may not run → `renderedTabsRef` stays empty → the pager child renders `null` (line 1101 `renderedTabsRef.current.has(tab.id) ? ... : null`).
- This loop is plain render-body mutation of a ref, not state — it does not by itself trigger a re-render. If the render that would have added the tab to the Set never recurs (because no state changed), the tab can stay unmounted. Combined with A1 (skeleton stuck), the user sees skeleton; combined with skeleton-hidden, the user would see blank rows.

**Evidence FOR.**
- The frames show pure skeleton (so A1 dominates), but A2 is the failure mode that would persist if A1 alone were fixed — worth fixing together.
- `activeTab` default `''` (line 325) when `initialRewayatId` is undefined for a heartbeat; `initialRewayatId` is `initialReciter?.rewayat[0]?.id` (line 217), which is defined synchronously, so usually fine — but the `''` seed is a latent landmine on any path where rewayat resolve a tick late.

**Evidence AGAINST / falsifier.** If logs show `renderedTabsRef` contains the tab id on the hung frame, A2 is not active and the stall is purely A1 (skeleton overlay). To falsify: log `renderedTabsRef` contents + `activeIndex` each render on a hung device.

**Proposed fix.** Guarantee the active (and, for single-tab, the only) tab is always in `renderedTabsRef`: after computing `activeIndex`, if `activeIndex < 0 && tabs.length > 0` fall back to index 0; and unconditionally `renderedTabsRef.current.add(tabs[0].id)` when `tabs.length > 0`. Also default `activeTab` to `initialRewayatId ?? tabs[0]?.id ?? ''`.

**Validate.** Same device protocol as A1; additionally verify rows are tappable (not just visible) and that switching the (single) tab is a no-op rather than a re-blank.

---

## A3 — Single-tab `neighborsReady` race is the *same class* as the 2026-06-04 hang, recurring under slow render rather than via code deletion (HIGH — this is the umbrella diagnosis for A1/A2)

**One-liner.** PR #48 closed the deterministic single-tab hang (the `useEffect` was missing); the *probabilistic* version of the same gate survives because the fix is still an after-commit one-shot with no timeout.

**Mechanism.** Identical to A1. The 2026-06-04 root cause was "path 1 dead on Android single-tab + path 2 missing." Today path 2 exists but is fragile. The class — "skeleton gated behind a one-shot, no-timeout signal that Android can skip" — is unchanged.

**Evidence FOR.** TECH_DEBT #114/#115 explicitly call `ReciterProfile.tsx` a recurrence site. The boot-gate (S31.D) now opens *a* single-rewaya profile — but in a warm emulator session, which is exactly the condition under which the bug does **not** reproduce (per the Zaynab differential). So the boot-gate can pass while real cold-slow-device installs hang.

**Evidence AGAINST.** If the device protocol in A1 cannot reproduce on any available Android device, the race window may require a specific One UI scheduler behavior we can't reproduce locally — in which case ship A1's render-derived fix (which removes the race by construction) regardless.

**Proposed fix.** A1's "derive single-tab dismissal from render, not effect" is the durable cure for the whole class — it makes single-tab structurally incapable of hanging, not just less likely. **This is the highest-leverage single change in this document.**

**Validate.** In addition to device repro: update the Android boot-gate (`.claude/skills/qariah-boot-gate-verify/SKILL.md`) to open a single-rewaya profile **on a release build on a cold launch with WiFi throttled / under a background catalog upgrade**, not a warm emulator, so the gate actually exercises the failing condition.

---

## A4 — Per-reciter data dependency (timestamps / surah_metadata / surah_list) gates the surah list (LOW — largely falsified)

**One-liner.** The list waits on timestamp or surah_metadata data that resolves for Zaynab but not Chaymae/Maria.

**Mechanism (hypothetical).** `getSurahsForTab` → `getFilteredSurahsForRewayat` filters `SURAHS` by `rewayat.surah_list`; if `surah_list` were empty/unresolved the list would be empty.

**Evidence FOR.** Zaynab is the one reciter with bundled timestamps; the original framing leaned on this.

**Evidence AGAINST / falsifier (strong).**
- **Zaynab hangs too** in v0530b/f012 — so timestamps cannot be the differentiator.
- The skeleton is shown by `!neighborsReady`, which is **independent of surah data** — `getSurahsForTab` isn't even consulted for the skeleton. An empty `surah_list` would render the `"No surahs available"` empty-state (SurahList lines 299/319), **not** an infinite skeleton. The media shows skeleton, not the empty state.
- `getFilteredSurahsForRewayat` defaults `available = surahs` (all 114) when `surah_list` is absent; it cannot hang.

**Disposition.** Reject as the cause of F-A. (Timestamps/surah_metadata remain relevant to *other* reported bugs — the can't-scroll-Mushaf and follow-along gaps — but not this hang.)

---

## A5 — `ReciterProfile` wrapper `InteractionManager` race leaves the screen on the blank pre-mount view (LOW)

**One-liner.** The wrapper (lines 1251–1278) defers mounting content until `InteractionManager.runAfterInteractions` OR a 300ms timeout; if neither fires the screen stays blank.

**Evidence AGAINST.** The frames show the **header + rewaya tab + Asc/Desc/Rev controls rendered** — i.e. `ReciterProfileContent` *did* mount. So the wrapper resolved. This blank-screen variant is not what the media shows. The 300ms timeout also makes an indefinite hang here near-impossible. **Reject for F-A** (header is visible).

---

# FAILURE B — Stuck on the green splash logo

The splash hides only when **all** of `appIsReady && fontsLoaded && isPlayerReady && !hasShareIntent && mushafRestoreHandled` are true (`_layout.tsx:316`, dup'd at 616). `appIsReady` is set at the very end of `prepare()` (line 443), after a long serialized chain.

---

## B1 — Unbounded `await` in cold-start `prepare()` chain hangs the splash with no overall timeout (HIGHEST CONFIDENCE for F-B)

**One-liner.** `prepare()` awaits expo-audio → `getAllReciters()` → `appInitializer.initialize()` → `restoreSession()` in series, and **none of these has an overall timeout**; any one stall (SQLite open, a never-resolving font, a hung native audio init) keeps `appIsReady=false` forever → infinite splash.

**Mechanism.**
- `appInitializer.initialize()` runs **critical** services sequentially with a bare `await service.initialize()` and **no per-service timeout** (`AppInitializer.ts:111–119`). `databaseService` (SQLite) and `playlistService` are `critical:true`. If a critical SQLite `initialize()` blocks (locked/half-written DB after a reinstall, OEM storage stall, encryption-at-rest contention on One UI), the loop never advances. There is no `Promise.race` / timeout anywhere in the critical path.
- `getAllReciters()` on first launch with `bundleFirstCatalog:true` populates from the bundled catalog immediately and returns (good — non-blocking). But the **blocking** first-launch branch (line 261) is still reachable if the bundled seed is empty, and `fetchCatalogFromLiveUrl` carries a ~10s ceiling — a throttled Samsung on weak WiFi could sit there.
- `fontsLoaded` comes from `Font.useFonts` (line 285) with **no timeout**; a font asset that never resolves on a particular device keeps the splash up (the `fontError` branch handles *errors*, not *hangs*).
- `restoreSession()` (line 434) is awaited inside `prepare()`; if it touches a stalled store/DB it blocks the final `setAppIsReady(true)`.

**Evidence FOR.**
- The triage doc already names this: heavy cold-start (catalog fetch + Mushaf preload + DB imports) hanging on slower Samsungs; the one captured ANR (`QARIAHV2-F`) is main-thread in `Choreographer.scheduleTraversals` — consistent with a blocked JS/render thread during boot.
- Reproduces across reinstalls and "10+ min stuck" reports (#8) — an unbounded await, not a transient.
- A reinstall is exactly when SQLite/file state is freshly created and most likely to contend on a slow OEM filesystem.

**Evidence AGAINST / falsifier.**
- If the new Sprint-32 boot breadcrumbs + `slow-cold-start` watchdog (lines 344–366) land an event from a tester's device, the `boot_step` tag names the exact stall phase and either confirms (e.g. stuck at `catalog-fetch-start` or `app-initializer-ready` never reached) or redirects this hypothesis. **No tagged event yet** (TECH_DEBT #127) because Android release tagging was broken and no tester has run a post-telemetry build — that's the missing signal.
- If it always stalls at the *same* phase, the fix narrows to that service; if it varies, the systemic "add timeouts everywhere" fix applies.

**Proposed fix (specific).**
1. **Bound the critical init.** In `AppInitializer.initialize()`, wrap each critical `service.initialize()` in `Promise.race([init(), timeout(ms)])` and on timeout log + continue (downgrade to best-effort) rather than blocking boot. SQLite open especially should never be able to hang the splash.
2. **Add an overall `prepare()` watchdog that force-reveals the app.** Today the `slowBootWatchdog` only fires a Sentry message (line 355) — it does **not** unblock the UI. Add: on watchdog fire (or a second longer deadline, ~12s), call `setIsPlayerReady(true); setAppIsReady(true); setMushafRestoreHandled(true)` so the app reveals in a degraded-but-usable state instead of an infinite splash. (Mirror the existing `setupError`/`fontError` early-reveal pattern at lines 634–650.)
3. **Timeout `Font.useFonts`** by racing it with a deadline that flips a `fontsTimedOut` flag treated like `fontsLoaded` for splash-hide (fallback glyphs are acceptable; an infinite splash is not).
4. Confirm `bundleFirstCatalog` seed is non-empty in the shipped bundle so the blocking catalog branch (line 261) is never reached on first launch.

**Validate on release/device.** Build release APK; on a Samsung A-series, fresh-install, toggle: (a) WiFi throttled to ~64kbps, (b) airplane mode, (c) normal. In all three the app must reach onboarding/Listen within the watchdog deadline (degraded if needed), never hang. Verify the boot breadcrumb trail + (if it stalls) the `slow-cold-start` event's `boot_step` tag. Also test fresh-install-after-uninstall specifically (the reported repro), and a force-stop + relaunch loop ×5.

---

## B2 — Android release events untagged → F-B is invisible in Sentry, so it persists undiagnosed (HIGH, contributing — observability, not the bug itself)

**One-liner.** The boot hang happens before/around JS init and Android events land with `release: None`, so the #1 tester theme has essentially no Sentry signal to act on.

**Evidence FOR.** Triage doc headline #1/#2; the lone `QARIAHV2-F` ANR has `release: None`. Telemetry (release tagging + boot breadcrumbs + slow-boot watchdog) is noted as *shipped* in TECH_DEBT #127 but **no post-telemetry tester event exists yet**.

**Evidence AGAINST.** Not a code-path bug — won't fix the hang, only make it diagnosable.

**Proposed fix.** Confirm `dist`/`release` are actually injected on Android (gradle Sentry plugin or `Sentry.init`), confirm the `environment==='development'` drop isn't also dropping prod, and confirm the watchdog event flushes immediately on Android (the `DIAGNOSTIC_BUILD_FLAG` flush at line 363 should be on for the next tester build). Then chase testers #4/#5/#8/#9 for a build-number/device/time triple (TECH_DEBT #127).

**Validate.** Force a slow boot on a device with a tagged release build and confirm the `slow-cold-start` event appears with a correct `release` + `boot_step` in Sentry EU.

---

## B3 — Blocked notifications/permissions cause the hang (LOW — reject as cause; symptom only)

**One-liner.** "Permissions: No permissions allowed / Notifications: Blocked" on the Samsung App-info screen is the boot/profile hang's cause.

**Evidence AGAINST (decisive).**
- The only permission request is the Sprint-24 POST_NOTIFICATIONS call in `ExpoAudioProvider.tsx:142–164`, which is **fire-and-forget** (`import().then().catch()`, never awaited) — it cannot block init, the audio path, or the profile.
- "No permissions allowed" is the expected state after a fresh reinstall where the user dismissed/denied the one-shot prompt; it's a **consequence** of the reinstall, not a cause of the hang.

**Where it DOES matter.** This is the real driver of the **audio-stops-mid-ayah** Samsung bug (`QARIAHV2-C`, TECH_DEBT #54/#126): without POST_NOTIFICATIONS granted, the foreground-service media notification can't post and One UI kills playback. That's a separate, already-tracked issue — not F-A or F-B. Keep it distinct.

---

# Why Zaynab worked but Chaymae/Maria "hang" — resolved

They don't differ. **Zaynab also hangs in the cold 5/30 reinstall session** (`v0530b/f012`). The 5/22 "Zaynab worked" data point was a **warm** session (she was the Continue-Listening item, the tree was hot, the single-tab effect won its race on the first clean commit). The 5/30 sessions are **cold reinstalls on a slow device under a background catalog upgrade**, where the after-commit one-shot gate loses the race for *whatever* profile is opened first. The reciter identity is incidental; the **session warmth + device speed** is causal. This is the central reason A1/A3 outrank A4.

---

# Top fixes worth shipping (highest confidence, highest leverage)

1. **A1/A3 — Make single-tab profile dismissal render-derived, not effect-derived (+ a timeout backstop).** `ReciterProfile.tsx`: when `tabs.length <= 1`, never show the skeleton and initialize `neighborsReady`/`pagerOpacity` to ready in the `useState`/`useRef` initializers (not a post-commit effect); add a `setTimeout` backstop on the multi-tab path. This structurally eliminates the entire single-tab skeleton-hang class (the dominant Qariah case) instead of narrowing its probability. **This is the single most valuable change here.** Pair with A2 (always seed `renderedTabsRef`/`activeTab` with `tabs[0].id`).

2. **B1 — Bound the cold-start path and force-reveal on watchdog.** `AppInitializer.initialize()`: per-critical-service `Promise.race` timeout → continue degraded. `_layout.tsx`: on the boot watchdog (and a hard ~12s deadline) set `appIsReady/isPlayerReady/mushafRestoreHandled` true to reveal a usable app instead of an infinite splash; timeout `Font.useFonts`. Removes the "stuck on logo forever" failure mode by construction, independent of which service stalls.

3. **B2 — Land + verify Android release tagging and push a tester build with the boot watchdog flushing immediately.** Turns the invisible #1 theme into a `boot_step`-tagged Sentry signal so the *next* tester hang names its stall phase — closing TECH_DEBT #127's missing-signal gap and letting B1 be confirmed against real device data.

**Lower-priority but cheap:** update the Android boot-gate to exercise a single-rewaya profile **on a cold release launch under network/CPU pressure** (not a warm emulator), since the current S31.D gate passes under exactly the condition where the bug doesn't reproduce.

---

## Evidence map (code references)

- Skeleton gate + dual dismissal paths: `components/reciter-profile/ReciterProfile.tsx:326` (`neighborsReady` state), `:811` (`handlePagerContentSizeChange`), `:847–853` (single-tab `useEffect`, the PR-#48 fix — **present**), `:1143–1158` (skeleton render).
- `pagerScrolledRef` init false for real reciters: `:331`. Lazy-tab `renderedTabsRef` loop: `:873–882`. Tab content gated on the Set: `:1101`.
- Wrapper `InteractionManager` + 300ms timeout (has a backstop; the inner gate does not): `:1263–1265`.
- Cold-start serialized awaits, no overall timeout: `app/_layout.tsx:344–468` (`prepare()`), splash-hide gate `:316–336` + `:616–632`.
- Critical services sequential, no per-service timeout: `services/AppInitializer.ts:110–119`.
- `Font.useFonts` (no timeout) `:285`; `fontError` handled but not `fontHang` `:634`.
- Boot breadcrumbs + `slow-cold-start` watchdog (fires Sentry only, does NOT reveal UI): `app/_layout.tsx:344–366` + `:464`.
- Fire-and-forget POST_NOTIFICATIONS (cannot block): `services/audio/ExpoAudioProvider.tsx:142–164`.
- `bundleFirstCatalog:true` / `deferMushafPreload:true` / `userUploads:false`: `config/featureFlags.ts:191/178/31`.
- Catalog populate sets `RECITERS` + `isInitialized`: `services/dataService.ts:105–110`, bundle-first path `:251–259`.
- Frames: `/tmp/qf/v0522/f023.png` (Zaynab renders), `/tmp/qf/v0530b/f012.png` (Zaynab hangs), `/tmp/qf/v0530a/f007.png` (uninstall), `/tmp/qf/v0530b/f009.png` (reinstall onboarding).
