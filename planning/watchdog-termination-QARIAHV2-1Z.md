# QARIAHV2-1Z — WatchdogTermination on iOS

Investigation date: 2026-08-26. Branch: `qariah-main`. Status: analysis only. No application code changed.

---

## 1. Summary

**The label is wrong. This is a memory kill, not a main-thread hang.**

Sentry names this issue `WatchdogTermination`. The name suggests the iOS watchdog killed the app
because the main thread blocked. The evidence does not support that reading.

The one event on real hardware shows:

- The operating system sent 21 low-memory warnings in the last 42 seconds.
- The application answered touch events through that whole period, up to 660 ms before it died.
- Sentry recorded no application hang, although hang detection was active at a 3-second threshold.

An application that answers touches is not blocked. The correct reading is a jetsam
(memory) termination that Sentry classifies as `WatchdogTermination`, because Sentry
classifies by elimination. Sentry's own title admits this: "possibly because it overused RAM".

**There is no evidence that connects this issue to the AVPlayer stall.** Neither event contains a
single audio or player breadcrumb.

**The two events do not share a cause.** One is real hardware under memory pressure. The other is a
virtualized device that died idle. The issue count of "2 events / 2 users" is one real failure.

---

## 2. What the events actually contain

### 2.1 Event A — real hardware (the only real-user event)

| Field | Value |
|---|---|
| Event id | `4966c30d66174dca9fee1cbddbd75044` |
| Time | 2026-08-24T09:50:46Z |
| Release | `com.qariah.app@3.2.1+1718` (iOS) |
| Device | `iPhone13,2` / `D53gAP` — iPhone 12, real hardware |
| OS | iOS 26.2.1 |
| Foreground | `in_foreground = True` |
| Stack trace | **None.** The event carries no frames at all. |
| `app_memory` | `app_used_mb 348`, `device_total_mb 3685`, `app_pct_of_device 9`, `reason appstate:active` |

The session ran about 5 minutes. The breadcrumb buffer holds 150 entries.

Timeline of the console and device breadcrumbs:

```
09:45:41  [QulDataService] All 3 databases initialized
09:47:12  [usePlaylists] Playlists not preloaded, loading as fallback...
09:47:12  [TranslationDbService] Initialized
09:47:12  [TafseerDbService] Initialized
09:49:51  [MushafSettingsContent] Transliteration data pre-cached
09:50:04  Low memory   <-- first warning
          ... 21 Low memory warnings in total, in bursts of 2 to 4 ...
09:50:46.350  [WBWDataService] Initialized
09:50:46.526  Low memory
09:50:46.529  Low memory   <-- last breadcrumb; the app dies here
```

Touch breadcrumbs continue through the whole low-memory window. The last one is at
`09:50:45.869`, which is 660 ms before the final breadcrumb. A `ui.lifecycle` breadcrumb at
09:50:08 records `RCTFabricModalHostViewController`, which is a presented modal sheet.

The user opened Mushaf settings and turned features on. Each toggle opened another data set:
translation, tafseer, transliteration, and last of all word-by-word.

### 2.2 Event B — virtualized device (not a real user)

| Field | Value |
|---|---|
| Event id | `bfbca2b18b1e4d74a4c67e4b48639159` |
| Time | 2026-08-05T11:45:18Z |
| Release | `com.qariah.app@3.2.0+1713` (iOS) |
| Device | `iPhone99,7` / `VPHONE300AP` — a virtual machine |
| `app_memory` | `app_used_mb 168`, `app_pct_of_device 4` |
| Low-memory breadcrumbs | **Zero** |

The last breadcrumb is a periodic connectivity request. Those requests occur at 11:42:18,
11:43:18, 11:44:18, and 11:45:18 — exactly 60 seconds apart. The application was idle. It did
not run out of memory. A virtual machine that suspends or is torn down produces exactly this
shape, and it defeats the elimination logic in section 4.

`docs/operations/active-rollout.json` already records this device as virtualized.

---

## 3. What the two events have in common

Very little. This table is the important part of the report.

| Property | Event A (real) | Event B (virtual) | Shared? |
|---|---|---|---|
| Low-memory warnings | 21 | 0 | No |
| User activity before death | Continuous touches | Idle for 40 s | No |
| Last action | Word-by-word database opened | Periodic network poll | No |
| Screen | Mushaf settings modal | Unknown | No |
| Reported memory | 348 MB / 9 % | 168 MB / 4 % | No |
| Device | Real iPhone 12 | Virtual machine | No |
| Release | 3.2.1+1718 | 3.2.0+1713 | No |
| Audio or player breadcrumb | None | None | Yes (both absent) |
| Foreground at death | Yes | Yes | Yes |
| Stack trace | None | None | Yes |

The only shared properties are the ones that Sentry's classifier requires by definition. They
carry no diagnostic weight.

**Conclusion: treat this as n=1, not n=2.** Do not average the two events into one cause.

---

## 4. Why the "main-thread hang" reading fails

Four independent pieces of evidence point away from a blocked main thread.

**4.1 The classifier proves nothing.** `ios/Pods/Sentry/Sources/Sentry/SentryWatchdogTerminationLogic.m`
decides by elimination. It returns `YES` when the previous run was foreground-active, the SDK ran,
the app did not crash, the app did not exit normally, the device did not reboot, and the app was
not upgraded. A memory kill satisfies every one of those conditions. The classifier cannot tell a
memory kill from a hang.

**4.2 There is no stack trace.** The event carries zero frames. This removes the usual false-lead
risk for this event class, but it also means no code path is implicated by the event itself.

**4.3 The main thread was alive.** Sentry records touch breadcrumbs from the main thread. Touches
appear at 09:50:32, :35, :38, :41, :44, and :45. The application processed user input until
660 ms before it died. A hang long enough for a watchdog kill would leave a long, silent gap.
There is no gap.

**4.4 Hang detection was on and stayed silent.** `app/_layout.tsx` sets
`appHangTimeoutInterval: 3`. A search of the project returns **zero "App Hanging" issues, for all
time**. iOS has never recorded a 3-second main-thread hang in production. The classifier also
returns `NO` when a hang is in progress; it returned `YES` here.

One further point of iOS behaviour: the watchdog terminates an application at lifecycle
transitions, such as launch, resume, and suspend. It does not terminate a foreground application
for ordinary slowness. Event A occurred in steady-state foreground use, not at a transition.

---

## 5. The instrumentation is blind on iOS

This is a confirmed defect and it explains why nobody saw the problem earlier.

`services/diagnostics/memoryWatch.ts` writes the `app_memory` context. It has three faults on iOS.

**5.1 It reads the wrong counter.** `DeviceInfo.getUsedMemory()` on iOS returns
`task_basic_info.resident_size` — see `node_modules/react-native-device-info/ios/RNDeviceInfo/RNDeviceInfo.m`
line 940. iOS jetsam decides by `phys_footprint` from `TASK_VM_INFO`. `phys_footprint` counts
dirty, compressed, and IOSurface or graphics memory. `resident_size` does not track the same
bytes, and Apple treats it as the wrong measure for this purpose.

**5.2 It divides by the wrong denominator.** `app_pct_of_device` divides by total device RAM
(3685 MB). The limit that matters is the per-application jetsam limit, which on a 4 GB iPhone is
roughly 1.4 to 2.0 GB. The ratio is therefore about half of the true distance to the limit.

**5.3 The warning threshold can effectively never fire.** The code emits a breadcrumb only when
`pctOfDevice >= 85`. An application at its jetsam limit would read about 49 %. In event A it read
9 % while the operating system sent 21 warnings.

**5.4 The native probe is an explicit iOS stub.** `modules/qariah-memory/ios/QariahMemoryModule.swift`
returns an empty map from `getHeapStats` and emits no events. `pollHeap()` in `memoryWatch.ts`
returns early when `javaMaxMb <= 0`, which is always true on iOS. The whole S35.2 pressure
detector is inert on iOS.

This is the same class of error that Sprint 35 standing rule 1 records for Android, where a
dalvik-only ratio missed graphics memory. The iOS half was never corrected.

**5.5 Nothing frees memory under pressure.** A project-wide search for `memoryWarning`,
`didReceiveMemory`, and equivalent terms returns no handler. `clearCacheDirectory()` is a disk
cache and the user starts it from Settings. `quranTextService.clearCaches()` runs on a rewayah
change, not on pressure. The Android `onTrimMemory` path is report-only; it captures a Sentry
message and frees nothing.

The operating system asked the application 21 times to release memory. The application released
nothing, because no code listens.

---

## 6. Ranked candidate causes

### H1 — Unbounded caches in the Mushaf reader exhaust the jetsam budget (most likely)

The session opened data set after data set and never released any of them. Several caches in the
reader have no eviction at all.

| Location | Problem |
|---|---|
| `services/mushaf/JustificationService.ts:992` | `pageLayoutsCache` is an unbounded `Map`, keyed by `fontFamily::rewayah::fontSizeLineWidthRatio`. Each entry holds every page laid out under that key. A font-size change creates a whole new partition. |
| `services/mushaf/QCFFontLoader.ts` | Registers a Skia typeface per page on a shared provider. `registered` is a `Set` that is never cleared. The file's own comment states the full 604-font payload is about 200 MB. `prefetch()` also loads neighbour pages. |
| `components/MushafSettingsContent.tsx:76` | A module-level `require('@/data/transliteration.json')` loads a 1.19 MB file with 6236 keys into a module variable that is never released. |
| `services/mushaf/*` | `QCFDataService`, `QuranTextService`, `MushafVerseMapService`, `RewayahDiffService`, `QCFLayoutCacheService`, and `DigitalKhattVerseTajweedService` each hold unbounded `Map` caches. |

Skia typefaces and rendered surfaces live in native and GPU memory. `resident_size` under-reports
them, which is consistent with the 348 MB reading during real pressure.

**Confirms H1:** a device session that walks many Mushaf pages and changes font size, with
`phys_footprint` sampled, shows footprint that climbs and never falls.
**Refutes H1:** footprint stays flat while pages accumulate, which would move the cause to the
data sets in H2.

### H2 — Progressive feature-database loading raises the floor (contributing, not sufficient alone)

The breadcrumbs show Qul (3 databases), translation, tafseer, transliteration, and word-by-word
all opening in one session. `lazyOpenFeatureDbs` defers the open but nothing closes a database
again. Word-by-word initialised 179 ms before death.

Note that `services/wbw/WBWDataService.ts` uses the 8.1 MB SQLite file, not the 14 MB
`data/wbw/wbw-en.json`. So the final step is a moderate cost, not a catastrophic one. It was the
last straw, not the load.

**Confirms H2:** footprint steps up at each `Initialized` line and never steps down.
**Refutes H2:** the steps are small against total footprint.

### H3 — System-wide memory pressure; the application is a victim (possible, cannot be excluded)

iOS sends memory warnings to foreground applications when the whole system needs memory. Another
application could have caused the pressure.

Against H3: jetsam prefers the largest consumer, and the system killed this foreground
application rather than a background one.

**Confirms H3:** field footprint stays modest during heavy Mushaf use across several devices.
**Refutes H3:** footprint approaches the per-application limit on its own.

### H4 — A genuine main-thread hang (very unlikely)

Refuted by section 4. Keep it only because the classifier cannot fully exclude it.

**Confirms H4:** an "App Hanging" event appears alongside a future termination.
**Refutes H4:** already refuted — zero such events for all time, with detection active at 3 s.

### H5 — Related to the AVPlayer stall (no supporting evidence)

`docs/operations/active-rollout.json` proposes this issue as corroboration of the no-audio
reports. **The breadcrumbs do not support it.** Neither event contains an audio, player, or
playback breadcrumb. Event A is a Mushaf reading and settings session. The `usePlaylists` line is
playlist metadata, not playback.

That rollout note also directs the reader to "pull the 1718 event's stack and check whether it
terminates in the audio path". **The event has no stack.** That check cannot be performed, and the
note should be corrected.

---

## 7. Is this new in 1713 and later?

**The data cannot answer this. Do not claim it is a regression.**

`QARIAHV2-1Z` is the only watchdog issue in the project, first seen 2026-08-05, which is when the
3.2.0 iOS rollout began. That looks like a new problem. It is a sampling artefact.

Before 3.2.0 there was almost no iOS production population. Sessions in the last 90 days:

| Release | Platform | Sessions | Watchdog events |
|---|---|---|---|
| `3.2.1+1718` | iOS | 2390 | 1 (real hardware) |
| `3.2.0+1713` | iOS | 2957 | 1 (virtualized) |
| `3.2.0+1705` | iOS | 1214 | 0 |
| `3.2.0+1712` | iOS | 795 | 0 |
| `3.1.8+1508` | iOS | 671 | 0 |
| `3.2.0+1717` | Android | 4641 | 0 |

At the observed rate of about 0.04 % of sessions, 671 sessions on the 3.1.8+1508 baseline predict
about 0.3 events. **Zero events on that baseline is the expected result whether the defect is new
or years old.** Absence of evidence is not evidence of absence here.

The unbounded caches in section 6 are long-standing code. `pageLayoutsCache` is the cache that
upstream pull request 301 proposed to bound during Sprint 31; that fix never reached this tree.

---

## 8. Rate assessment

**The rate is very low, it is flat, and it is far below any gate. It is not an emergency.**

- iOS 3.2.x total: about 7350 sessions, 2 events, of which 1 is real hardware.
- Real-hardware rate: 1 event in 2390 sessions on 1718, which is **0.042 % of sessions**.
- Crash-free sessions, 14 days: 1718 reads **99.96 %**, 1713 reads 99.83 %. Both pass any gate.
- On 1718 this termination is the only crash in 2394 sessions.

On the rollout question: iOS phased release sits at about 10 %. A per-session rate does not change
with the rollout percentage. Growth to 100 % raises the expected count to roughly 10 events per
month while sessions also grow tenfold. The rate stays near 0.04 %.

Trend: two events, 19 days apart, on different builds and different device classes. **This is too
sparse to support a trend. Report it as flat.**

Two caveats keep this from being dismissed:

1. Sentry under-reports this class. The classifier returns `NO` on reboot, upgrade, and several
   other conditions, so real memory kills are missed.
2. Section 5 shows iOS has no working memory instrumentation. The 2-event count measures how often
   a session ends in a kill. It does not measure how often sessions approach the limit. That
   number is unknown and may be much larger.

---

## 9. Recommended next step

**Instrument first. Do not ship a cache fix yet.**

The evidence identifies unbounded caches as the most likely cause, but no measurement of iOS
footprint exists. A cache change shipped now would be unverifiable. Sprint 39 standing rule 2
applies: verify a proposed fix against real behaviour before you implement it.

Recommended order:

1. **Correct the iOS memory probe.** Read `phys_footprint` from `TASK_VM_INFO` in a small native
   function, and add it to the `app_memory` context. Compare it against the per-application
   jetsam limit, not total device RAM. This is a report-only change and it is low risk.
2. **Record the operating-system memory warning as a signal.** Subscribe to
   `UIApplicationDidReceiveMemoryWarningNotification` and capture footprint at that moment. Event A
   shows the operating system gives about 42 seconds of warning. That window is enough to report,
   and later enough to react.
3. **Measure a real Mushaf session on a device.** Walk many pages, change font size, and turn on
   translation, tafseer, transliteration, and word-by-word. Watch footprint. This directly
   separates H1, H2, and H3.
4. **Then bound the caches**, guided by the measurement. Bound `pageLayoutsCache`, and unregister
   Skia typefaces for distant pages in `QCFFontLoader`. Upstream pull request 301 already proposes
   the first of these, so Bayaan is the correct home for it.
5. **Add a memory-warning handler that frees the caches.** This is the missing behaviour from
   section 5.5. It is worth doing on its own merit, whatever the measurement shows.

**Do not resume the iOS rollout ladder on this issue's account, and do not hold it on this
issue's account either.** At 0.042 % of sessions the rate does not justify either move. Decide the
ladder on the audio question, which is a separate investigation.

**Correct `docs/operations/active-rollout.json`.** The current entry states this issue is candidate
corroboration of the audio stall and directs the reader to pull the event stack. There is no stack,
and there is no audio breadcrumb. Leaving that text in place will send the next reader down a false
path.

---

## 10. Confirmed against inferred

**Confirmed — read directly from the event payloads, the Sentry API, or the source tree:**

- Event A has no stack trace, 21 low-memory breadcrumbs, and touch breadcrumbs until 660 ms before death.
- Event B is a virtualized device with zero low-memory breadcrumbs and an idle final minute.
- Neither event contains an audio or player breadcrumb.
- The Sentry classifier decides by elimination (`SentryWatchdogTerminationLogic.m`).
- `appHangTimeoutInterval: 3` is set, and the project has zero "App Hanging" issues for all time.
- `getUsedMemory()` on iOS returns `task_basic_info.resident_size`.
- `QariahMemoryModule.swift` is an iOS no-op stub.
- No memory-warning handler exists anywhere in the project.
- `pageLayoutsCache` and `QCFFontLoader.registered` have no eviction.
- Session and crash-free numbers in sections 7 and 8.

**Inferred — reasoned from the above, not directly observed:**

- That the termination was a jetsam memory kill. No jetsam report was captured. The inference rests
  on the memory warnings, the live main thread, and the absent hang event.
- That the Mushaf caches were the dominant consumer. No footprint measurement exists yet. This is
  precisely what step 3 of section 9 would settle.
- That the defect is long-standing. The population before 3.2.0 was too small to prove either way.
