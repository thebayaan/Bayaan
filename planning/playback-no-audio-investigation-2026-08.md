# "Recitations won't play" — investigation record

**Date:** 2026-08-25
**Status:** OPEN. The cause is not identified. This document records evidence only.
**Scope:** This document records what we know. It contains no plan and no proposed fix.
A later agent appends the plan to the empty section at the end.

**How to read this document.** Each statement carries one of three labels:

- **CONFIRMED** — a person or a tool measured it. The measurement method is stated.
- **INFERENCE** — a conclusion drawn from confirmed facts. It is not measured.
- **REFUTED** — a hypothesis that the evidence contradicts.

---

## 1. Summary

Users report that recitations do not play. The screen shows the pause glyph and a
track duration. The position stays at `0:00`. The app shows no error and no
explanation. The app does not crash.

The audio infrastructure is healthy. The catalog endpoint answers. The audio CDN
answers every probe. No audio file is missing.

We reproduced the exact screen on real hardware. We reproduced it with an
artificial network throttle, not with a real user network. During the
reproduction the app's own state store reported `ready` for 77 continuous
seconds while the media session sat in `BUFFERING` with the position frozen.
**The app does not know that it is stuck.**

We tested two content hypotheses. Both are REFUTED as causes:

1. Large audio files cause the failure. Correlation is weak (r = -0.382).
2. Partial recitations cause the failure. Correlation is weak (r = -0.456).

The largest problem in this investigation is the measurement itself. The only
success signal we have is the `meaningful_listen` event. That event cannot tell
a broken player from a user who samples a recitation and moves on. Every
failure number in this document is an inference from the **absence** of that
event.

The app now carries three fixes. The fixes make the failure visible to the user.
The fixes do not make the failure less frequent. No shipping build carries them.

---

## 2. User reports

### 2.1 Reports that probably belong to this bug

| # | Reporter | Device | Report |
|---|---|---|---|
| 1 | Sumaya Hussein | iPhone | No playback. No further detail. |
| 2 | Alaa Itani | iPhone | No playback. No further detail. |

**CONFIRMED:** Both users reported the failure. Both use an iPhone.
**Not known:** the build, the iOS version, the reciter, the surah, the network.

### 2.2 Report 3 — a SEPARATE probable-v1 track

**Reporter:** Fara Liravi. **Date:** 2026-08-24. **Channel:** info@qariah.org.
**Location:** USA.

Verbatim text: "The app I use is not downloading and I can't hear any قارية".

The reporter used an iPhone 14 Plus **and** an iPad. She used two different
iCloud accounts. The failure was the same on both devices.

**This report probably describes the old v1 app, not v2.** The reasons follow.

**CONFIRMED — the v1 backend is dead.** The host `api.qariah.app` resolves to
`174.138.45.147`. Port 80 and port 443 both answer `Connection refused`.
Verified 2026-08-24, and verified again independently on 2026-08-25:

```
* Trying 174.138.45.147:443...
* connect to 174.138.45.147 port 443 from 192.168.4.27 port 59262 failed: Connection refused
```

v1 is the old Flutter app, version 3.0.1, build 35. v1 loads its whole catalog
from that dead host. A v1 user therefore sees an empty app.

**CONFIRMED — v2 cannot show an empty app.** v2 ships a bundled catalog. The
file is `assets/data/catalog.json`, 226390 bytes, 67 reciters, 78 rewayat, 1513
recitations. The feature flag `bundleFirstCatalog` is `true` in
`config/featureFlags.ts:191`. `services/dataService.ts:251` reads the flag and
seeds from the bundled file first. v2 therefore renders its full reciter list
with no network at all.

**CONFIRMED — many iOS users still run v1.** The iOS phased release of 3.2.1
build 1718 is PAUSED at day 4, near 10%. Source:
`docs/operations/active-rollout.json`.

**INFERENCE:** "Nothing is downloading" is a v1 signature, not a v2 signature.
Two devices and two iCloud accounts failing the same way fits a dead server. It
does not fit a per-device playback fault.

**Open action:** the owner must ask Fara Liravi which app version she runs.
Until she answers, treat report 3 as a separate track. Do not merge it into the
v2 evidence.

---

## 3. Confirmed infrastructure facts

All probes below ran on 2026-08-24.

| Check | Result |
|---|---|
| v2 catalog endpoint | HTTP 200 in 0.21 s |
| v2 audio CDN, range requests | 4/4 HTTP 206 in about 0.15 s |
| 40 audio URLs across the 10 worst reciters (full and partial recitations) | 40/40 HTTP 206. No 404. No dead file. |
| All 1513 catalog URLs (earlier session) | All pass, including a magic-byte check |
| CDN over IPv4 and over IPv6 | Healthy, about 55 ms |
| Sentry crash events that correlate with the symptom | Zero |

**CONFIRMED — this is not a regression.** The reports span builds 1712, 1713,
1717 and 1718. They span iOS 16.0 through iOS 26.6.1. They span both platforms.

**INFERENCE:** the server side is not the cause. The failure is on the client,
on the network path to the client, or in the measurement.

---

## 4. Metrics analysis

Source: PostHog. Window: 30 days. Run date: 2026-08-24. The exact queries are in
the appendix.

### 4.1 The "19 confirmed users" figure — treat it as unreliable

The first estimate was 33 users (5.8%). Those users fired
`playback_paused`, `playback_skipped` or `playback_seeked` at position exactly
`0`. The reading was: the transport moved but the audio never did.

The figure was then reduced. The reason is the `meaningful_listen` threshold.
`services/analytics/MeaningfulListenTracker.ts:23` sets:

```ts
this.thresholdMs = Math.min(30000, track.totalDurationMs * 0.1);
```

A short recitation therefore needs very little listen time to count as a
success. A user who samples a short recitation for two seconds can still count
as a failure at position 0. The refined split is:

| Class | Users |
|---|---|
| Confirmed failure | 19 |
| Ambiguous | 7 |
| Genuine sampler | 13 |

**Do not use 19 as a population size.** The classifier separates the three
classes by heuristics, not by a signal from the player. Section 4.5 explains why
no such signal exists today.

### 4.2 Success rate by reciter

"Success rate" means: of the users who fired `playback_started` for a reciter,
the percentage who also fired `meaningful_listen`.

Worst 10 reciters, minimum 15 users:

| Reciter | Users | Success | Recitations | Partial | % partial | Al-Fatihah size |
|---|---:|---:|---:|---:|---:|---:|
| Wadouda AlManialawia رحمها الله (~1920s) | 27 | 14.8% | 1 | 1 | 100.0% | not measured |
| Nor Azrah Ayub | 17 | 17.6% | 5 | 5 | 100.0% | not measured |
| Umi Kalthoom Binti Md Zin | 18 | 27.8% | 9 | 8 | 88.9% | not measured |
| Wadouda Badr رحمها الله (~1920s) | 24 | 33.3% | 1 | 1 | 100.0% | not measured |
| Faridah Mat Saman | 28 | 39.3% | 8 | 8 | 100.0% | not measured |
| Layla Hasan رحمها الله (~1980s) | 55 | 40.0% | 33 | 29 | 87.9% | 2.99 MB |
| Ruwaida Shabaan Khamis | 60 | 40.0% | 5 | 0 | 0.0% | not measured |
| Sabaha Salik | 19 | 42.1% | 7 | 2 | 28.6% | not measured |
| Sakina Hassan رحمها الله (~1920s) | 56 | 42.9% | 3 | 3 | 100.0% | not measured |
| Zainab Tanimu Zailani | 25 | 44.0% | 8 | 2 | 25.0% | 1.50 MB |

Best 5 reciters:

| Reciter | Users | Success | Recitations | Partial | % partial | Al-Fatihah size |
|---|---:|---:|---:|---:|---:|---:|
| Rawan Dwaik | 68 | 97.1% | 13 | 0 | 0.0% | 0.86 MB |
| Zaynab Talha | 579 | 92.6% | 114 | 0 | 0.0% | 2.14 MB |
| Sondos Abu Jaish | not recorded | 89.8% | 2 | 0 | 0.0% | 1.68 MB |
| Ameera Al-Mutawakil | not recorded | 89.0% | 56 | 0 | 0.0% | 1.11 MB |
| Umm Jamaal Ud-Din | not recorded | 87.6% | 47 | 1 | 2.1% | 1.29 MB |

The full range across the catalog is 14.8% to 97.1%.

**INFERENCE — a pattern in the worst group.** Eight of the worst 10 reciters
have 9 or fewer recitations. Four of the worst 10 carry the marker
"رحمها الله" and a date near the 1920s. These are small historical archives.
A user who opens such a reciter finds one or two short fragments. This is a
plausible behaviour explanation. It is not measured.

**Counterexample inside the same pattern:** Ruwaida Shabaan Khamis has 5
recitations, 0 partial, and 60 users. Her success rate is 40.0%. A small catalog
alone does not explain her rate.

### 4.3 Success rate by surah

Per-surah success rate, minimum 5 attempts, shows:

- Short surahs: about 93% to 97%.
- Long surahs: about 52% to 69%.

**This comparison is confounded.** The `meaningful_listen` threshold changes at
the 5-minute boundary. A recitation shorter than 5 minutes needs
`duration * 0.1` seconds of listen time. A recitation of 5 minutes or longer
needs a flat 30 seconds. The two groups therefore measure different things.

Inside the same threshold group the relationship is **not** monotonic with
length:

| Surah | Success |
|---|---:|
| Al-Baqarah (2) — the longest surah | 80.6% |
| Yusuf (12) | 52.1% |

**INFERENCE:** length alone does not predict the success rate.

The full per-surah table was not saved to disk. Re-run query `q2.mjs` to
reproduce it.

### 4.4 Two content hypotheses, both weak

See section 5 for the full statement of each hypothesis.

| Hypothesis | Sample | Pearson r | Variance explained |
|---|---:|---:|---:|
| Larger audio file → lower success | n = 28 | -0.382 | about 15% |
| Higher partial share → lower success | n = 65 | -0.456 | about 21% |

### 4.5 The measurement problem — the most important section

`meaningful_listen` is the only success signal. That event **cannot** separate
three different outcomes:

1. The player broke.
2. The user sampled the recitation and moved on.
3. A partial recitation ended before the threshold.

Every failure number above is inferred from the **absence** of that event.

Neither file size (15%) nor partial share (21%) explains most of the variance.
That residual is what ordinary browse behaviour looks like.

**CONFIRMED — there is no telemetry on the stall path.** We read the code.
`hooks/useStalledPlaybackNotice.ts` and `services/player/utils/stallNotice.ts`
render a user-facing notice. Neither file emits an analytics event. Neither file
emits a Sentry event. The stall is therefore invisible in every dashboard.

**CONFIRMED — a second measurement fault.** `MeaningfulListenTracker` computes
`thresholdMs = Math.min(30000, totalDurationMs * 0.1)`. When `totalDurationMs`
is `0`, the threshold is `0`. `updateProgress(0)` then satisfies
`positionMs >= this.thresholdMs` and fires `meaningful_listen` immediately.
**A stalled track with an unknown duration can therefore report a success.**
This inflates the success rate by an unknown amount.

---

## 5. Hypotheses tested

### H1 — Dead or missing audio files — REFUTED

**Statement:** some audio objects are missing or corrupt.

**Evidence against:** 40 URLs across the 10 worst reciters returned HTTP 206.
All 1513 catalog URLs passed an earlier check, including a magic-byte check.

**Verdict: REFUTED.**

### H2 — Server or CDN outage — REFUTED

**Statement:** the catalog service or the audio CDN fails for some users.

**Evidence against:** the catalog answered in 0.21 s. Range requests answered in
about 0.15 s. IPv4 and IPv6 both answered in about 55 ms.

**Verdict: REFUTED for the observed window.** A per-user network path is not
covered by this test. See H6.

### H3 — A build regression — REFUTED

**Statement:** a recent build introduced the failure.

**Evidence against:** reports span builds 1712, 1713, 1717 and 1718. Reports
span iOS 16.0 through iOS 26.6.1. Reports span both platforms.

**Verdict: REFUTED.**

### H4 — File size or bitrate — REFUTED

**Statement:** the audio is encoded too large. Large files therefore fail to
start.

**Background facts (CONFIRMED):** the catalog is encoded near 320 kbps stereo
for a single voice. Al-Baqarah is 195 MB. Surah 3 is 213 MB.

Al-Fatihah has the same text for every reciter. Its file size still ranges from
0.42 MB to 2.99 MB across 28 reciters. That is a 7x spread.

| Reciter | Al-Fatihah size |
|---|---:|
| Fatima Zahrae Elmrabet | 0.42 MB |
| Anwar Mansour رحمها الله (~2010s) | 0.45 MB |
| Maryam from Elgo Academy | 0.55 MB |
| Hajjah Maria Ulfah | 0.61 MB |
| Farah El Bakkali | 0.67 MB |
| Hayrunnisa Yengilmes | 0.82 MB |
| Rawan Dwaik | 0.86 MB |
| Iman Saeed | 0.99 MB |
| Ameera Al-Mutawakil | 1.11 MB |
| Mariama Bah | 1.20 MB |
| Zeina Chewaf | 1.23 MB |
| Umm Jamaal Ud-Din | 1.29 MB |
| Farah Amchichou | 1.40 MB |
| Safa Ghoulem | 1.41 MB |
| Meriem Ahmed | 1.47 MB |
| Zainab Tanimu Zailani | 1.50 MB |
| Saima Yaqoob | 1.55 MB |
| Chaimae Zaroual | 1.60 MB |
| Soumia Almir | 1.60 MB |
| Wardatun Nisa' Hasan | 1.60 MB |
| Khadija Azdad | 1.67 MB |
| Sondos Abu Jaish | 1.68 MB |
| Hibatullah Abdirashid | 1.71 MB |
| Nawal Rifai | 2.04 MB |
| Hajar Hniti | 2.12 MB |
| Zaynab Talha | 2.14 MB |
| Chaymae Yousfi | 2.39 MB |
| Layla Hasan رحمها الله (~1980s) | 2.99 MB |

**Caveat on this table (INFERENCE):** surah 1 has the same text for every
reciter, but each reciter reads at a different speed. The size therefore mixes
two variables: the encode settings and the recitation duration. The spread is
real. Its cause is not only bitrate.

**Correlation:** n = 28, Pearson r = **-0.382**. Size explains about 15% of the
variance in the success rate.

**Decisive counterexample:** Zaynab Talha has a 2.14 MB Al-Fatihah. She has the
largest sample in the catalog, n = 579. Her success rate is 92.6%. That is the
best rate on a large file.

**Counterexample in the other direction:** Fatima Zahrae Elmrabet has the
smallest file, 0.42 MB. Her success rate is 69.0%.

**Verdict: REFUTED.** A re-encode of the catalog would not fix this failure.
This is a significant negative result. It avoids a large and irreversible
migration of external state.

### H5 — Partial recitations — CORRELATES, BUT DOES NOT DETERMINE

**Statement:** partial recitations cause the failure.

**Background facts (CONFIRMED):** 326 of 1513 recitations (21.5%) are partial. A
partial recitation covers an ayah range, for example ayahs 38 to 49. It does not
cover the whole surah. The catalog stores this in `surah_metadata` as
`{"surah":2,"is_full":false,"range":{"from":38,"to":49}}`.

**Correlation:** n = 65, Pearson r = **-0.456**. Partial share explains about
21% of the variance.

**Group means:**

| Group | Reciters | Mean success |
|---|---:|---:|
| All-full reciters (0% partial) | 13 | 77.8% |
| Reciters at 50% partial or more | 25 | 58.3% |

**Counterexamples in both directions:**

| Reciter | % partial | Success | Reading |
|---|---:|---:|---|
| Zahiyya Sharkas رحمها الله (~2010s) | 100.0% | 87.7% | All partial, high success |
| Munira Abduh رحمها الله (~1920s) | 100.0% | 83.7% | All partial, high success |
| Meriem Guerroumi | 100.0% | 83.3% | All partial, high success |
| Wadouda AlManialawia رحمها الله (~1920s) | 100.0% | 14.8% | All partial, worst success |
| Ruwaida Shabaan Khamis | 0.0% | 40.0% | No partial, low success |

**Verdict: CORRELATES, BUT DOES NOT DETERMINE.** Partial share is not the cause.

**INFERENCE — a product reading, not a fault reading.** A user taps
"Al-Baqarah". The app plays only ayahs 38 to 49. The recitation ends. The user
stops. This produces the same telemetry as a broken player. If this reading is
correct, the problem is a product and UX problem. It is not a playback fault.

### H6 — Insufficient network throughput — OPEN

**Statement:** the user's real download throughput is too low to fill the buffer
of a 320 kbps file. The player therefore waits forever.

**Evidence for:** the symptom reproduces exactly under an artificial throttle.
See section 6.

**Evidence missing:** we have no measurement of any affected user's real
throughput. We have no field telemetry on the stall path.

**Verdict: OPEN. This is the leading hypothesis and it is UNTESTED against real
users.**

### H7 — A crash or a native fault — REFUTED

**Statement:** the player crashes or the native layer throws.

**Evidence against:** zero Sentry crash events correlate with the symptom. The
app does not crash. The user sees a live transport.

**Verdict: REFUTED.**

### H8 — The app misreports its own state — CONFIRMED

**Statement:** the app's playback state does not follow the real player state.

**Evidence:** see section 6.3. On the device the store reported `ready` for 77
continuous seconds while the media session sat in `BUFFERING`.

**Verdict: CONFIRMED.** This is not the root cause of the stall. It is the
reason the stall is silent, and it is the reason any diagnosis keyed on the
store is blind.

---

## 6. On-device reproduction

**Device:** Pixel 3. **Build:** release. **Date:** 2026-08-21.

### 6.1 Method

We ran a Node HTTPS `CONNECT` proxy. The proxy throttles the download
direction only. We first validated the proxy against the real CDN at about
190 kbps. We then dropped the rate to 4.8 kbps. The device reached the proxy
over `adb reverse tcp:8888`.

### 6.2 Result — the symptom reproduces

Under the throttle the device showed:

- The media session reported `state=3` (PLAYING).
- The position stayed pinned at 0.
- The transport showed the pause glyph.
- Nothing on screen indicated a problem.

That is the exact screen the users describe.

### 6.3 Result — the app does not know it is stuck

We read the app's own store live on the device. The readout showed:

- `playbackState = 'ready'` for **77 continuous seconds**.
- `trackLoading = false`.
- The media session meanwhile sat in `BUFFERING` with a frozen position.

No `playbackStatusUpdate` ever arrived. The store therefore never left its
initial value.

**This is a critical finding.** Any diagnosis that reads the store's
`playbackState` is blind to this failure. Any fix that keys on the store's
`playbackState` is blind to it as well.

The code comment in `services/player/utils/stallNotice.ts` records the same
measurement:

```
   * Measured on a Pixel 3 against a throttled CDN:
   * for 77 seconds the store reported 'ready' and trackLoading false while
   * the media session sat in BUFFERING with position frozen.
```

### 6.4 Caveat — state this plainly

This reproduction uses an **artificial** throttle. It proves that low throughput
produces the reported screen. It does **not** prove that real users have
insufficient throughput. Bandwidth remains UNTESTED as a cause of the field
reports.

### 6.5 An earlier invalid attempt — do not repeat it

An earlier attempt used an Android emulator and `adb emu network speed`. That
attempt was **invalid**. The command shapes only the emulated cellular
interface. The `EDGE` setting and the `HSDPA` setting produced identical results
near 2 kbps. The control therefore never varied. Discard any conclusion from
that run.

---

## 7. What is already fixed

Three changes are on `qariah-main` and on `release/3.2.0-pre-sdk56`.

**No shipping build carries them.** See section 8.4.

### 7.1 `waitForLoaded` no longer reports a false `ready`

**File:** `services/audio/ExpoAudioService.ts`.

`waitForLoaded` now returns a boolean. On timeout the state stays `loading`.
The service sets a marker. `ExpoAudioService.getLoadTimedOut()` exposes it.

Before this change `loadTrack` set the state to `ready` after the timeout. The
app then presented a track that looked playable and never advanced.

The code records the reason:

```
        // The window expired without the player confirming the source loaded.
        // It is almost certainly STILL loading — a 195 MB surah over a weak
        // link needs far longer than 5s — so this is NOT an error and must not
        // be reported as one.
```

### 7.2 A user-visible stall notice

**Files:** `services/player/utils/stallNotice.ts` (a pure reducer, 23 unit
tests) and `hooks/useStalledPlaybackNotice.ts` (a 1-second tick).

The notice appears in three places:

| Surface | File |
|---|---|
| Full player progress bar | `components/player/v2/PlayerContent/PlaybackControls/ProgressBar.tsx` |
| Mini player (iOS) | `components/player/v2/MiniPlayer/index.tsx` |
| Floating player (Android) | `components/player/v2/FloatingPlayer/index.tsx` |

Behaviour:

- At 8 seconds without progress the app shows "Still loading…".
- At 25 seconds without progress the app shows "Still loading — connection may
  be slow". The full player shows a longer version of that text.
- Any position movement clears the notice.

Trigger states: `buffering`, `loading` and `playing`. The notice also triggers
on the `loadTimedOut` marker. The notice stays silent in `paused`, `stopped`,
`ended` and `error`.

`playing` is in the trigger set on purpose. Section 6.2 explains why: the media
session claimed `PLAYING` while nothing arrived.

The hook ticks on an interval instead of reacting to the store. The hook records
the reason:

```
 * the failure mode being reported is one where
 * NOTHING changes — no new status, no error, no position movement — so a
 * render-driven hook would never fire.
```

### 7.3 A leaked readiness window on failure

**File:** `services/audio/ExpoAudioService.ts`.

The readiness wait arms **before** `player.replace()`. A rejection from
`replace()` therefore left the 5-second timer and the `playbackStatusUpdate`
listener alive. Each failed load leaked one listener. Each failed load also
logged a misleading line 5 seconds after the real network error:

```
[ExpoAudioService] Timeout waiting for track to load
```

A `cancelLoadWait` teardown now runs in the failure path and in `cleanup()`.
Test `H8` in `services/audio/__tests__/ExpoAudioService.test.ts` covers it:

```
  it('H8: a failed replace() tears down the readiness window it armed', async () => {
```

### 7.4 What these fixes do and do not do

These fixes make the failure **legible**. The user now learns that the app is
waiting. The state no longer lies about readiness.

**These fixes do not make the failure less frequent.** They do not increase
throughput. They do not change the encode. They do not add telemetry.

---

## 8. Open questions

### 8.1 Is the failure a network failure?

H6 is the leading hypothesis and it is untested. We need the real throughput of
an affected user. We have no measurement.

### 8.2 How large is the real population?

The "19 confirmed users" figure is unreliable. Section 4.1 and section 4.5
explain why. We cannot size the problem from `meaningful_listen` alone.

### 8.3 How much of the low success rate is normal browse behaviour?

Size explains about 15% of the variance. Partial share explains about 21%. The
remaining variance is unexplained. Ordinary browse behaviour is a plausible
explanation. It is not measured.

### 8.4 Which build do the reporters run?

The three fixes in section 7 are on `qariah-main` and on
`release/3.2.0-pre-sdk56`. Android production runs vc1717 at 50%. iOS 3.2.1
build 1718 is PAUSED at day 4, near 10%. iOS 3.2.0 build 1713 holds near 50%.
**Neither shipping build carries the fixes.**

### 8.5 Does report 3 belong to v1?

See section 2.2. The owner must ask Fara Liravi for her app version.

### 8.6 Does the zero-duration path inflate the success rate?

Section 4.5 records a confirmed code path. When `totalDurationMs` is `0` the
`meaningful_listen` threshold is `0` and the event fires at position `0`. The
size of this effect is unknown.

### 8.7 Why do small historical archives perform worst?

Eight of the worst 10 reciters have 9 or fewer recitations. Ruwaida Shabaan
Khamis contradicts a pure catalog-size reading. The cause is unknown.

### 8.8 Are the two iPhone reports the same failure?

Reports 1 and 2 carry no build, no reciter, no surah and no network detail. We
assume they are the same failure. We have not verified it.

---

## 9. Appendix

### 9.1 Data files

The evidence files are in this scratchpad directory:

```
/private/tmp/claude-501/-Users-omarzarka-claude-qariah-v2--claude-worktrees-loving-chatelet-dbeb8c/97aece1a-2162-461b-9b13-b802e67838e9/scratchpad/evidence/
```

| File | Content |
|---|---|
| `alfatihah-sizes-by-reciter.tsv` | reciter → Content-Length in bytes for surah 1. 28 rows. |
| `partial-share-by-reciter.tsv` | reciter → total recitations, partial count, % partial. 67 rows. |
| `live-catalog.json` | The live production catalog. 226389 bytes. |
| `q.mjs` | The shared PostHog HogQL client. |
| `q1.mjs` | Zero-position transport events, grouped by surah. |
| `q2.mjs` | Success rate by surah. |
| `q3.mjs` | Success rate by reciter. |
| `q4.mjs` | File size against success rate. Prints the Pearson r. |
| `q5.mjs` | Partial share against success rate. Prints the Pearson r. |

**Warning — the scratchpad directory is volatile.** Copy the files before you
rely on them.

### 9.2 How to re-run the queries

Set three environment variables:

```
POSTHOG_HOST                 (default https://us.posthog.com)
POSTHOG_PROJECT_ID
POSTHOG_PERSONAL_API_TOKEN
```

Then run each query with Node:

```
node q3.mjs
```

**Two path notes.** `q1.mjs` through `q5.mjs` import the client from
`/tmp/q.mjs`. `q4.mjs` reads `/tmp/sizes.tsv`. `q5.mjs` reads
`/tmp/partialpct.tsv`. Copy the files to those paths first, or edit the paths:

| Script expects | Evidence file |
|---|---|
| `/tmp/q.mjs` | `q.mjs` |
| `/tmp/sizes.tsv` | `alfatihah-sizes-by-reciter.tsv` |
| `/tmp/partialpct.tsv` | `partial-share-by-reciter.tsv` |

### 9.3 Query filters — read these before you compare numbers

The scripts use different minimum sample sizes. Do not compare their outputs
directly.

| Script | Filter |
|---|---|
| `q2.mjs` | `users_attempted >= 5`, grouped by surah |
| `q3.mjs` | `attempted >= 15`, grouped by reciter |
| `q4.mjs` | `att >= 10`, then matched against the size file |
| `q5.mjs` | `att >= 15`, then matched against the partial file |

All queries use the window `now() - INTERVAL 30 DAY`.

### 9.4 How to recount the catalog

Run this from the evidence directory. `surah_metadata` is an **array** of
`{surah, is_full, range}` objects. It is not a map keyed by surah number. A
lookup by key returns the wrong count.

```
node -e '
const c=JSON.parse(require("fs").readFileSync("live-catalog.json","utf8"));
const arr=Array.isArray(c)?c:(c.reciters||[]);
let rec=0, meta=0, partial=0;
for (const r of arr) for (const w of (r.rewayat||[])) {
  rec += (w.surah_list||[]).length;
  for (const m of (w.surah_metadata||[])) { meta++; if (m.is_full===false) partial++; }
}
console.log({reciters:arr.length, recitations:rec, metadataEntries:meta, partial:partial});
'
```

Expected output: 67 reciters, 1513 recitations, 1454 metadata entries, 326
partial. 59 recitations carry no metadata entry. The app treats those as full.

### 9.5 Relevant source files

| File | Role |
|---|---|
| `services/audio/ExpoAudioService.ts` | Load path, readiness wait, `getLoadTimedOut()` |
| `services/player/utils/stallNotice.ts` | The stall reducer |
| `services/player/utils/__tests__/stallNotice.test.ts` | 23 unit tests |
| `services/audio/__tests__/ExpoAudioService.test.ts` | Test `H8` |
| `hooks/useStalledPlaybackNotice.ts` | The 1-second tick |
| `services/analytics/MeaningfulListenTracker.ts` | The success threshold |
| `services/analytics/events.ts` | Event names and property names |
| `config/featureFlags.ts` | `bundleFirstCatalog` |
| `services/dataService.ts` | Bundled-catalog-first load |
| `docs/operations/active-rollout.json` | Live rollout state |

### 9.6 Related earlier investigations

These documents cover **different** failures. Do not merge their conclusions
into this one.

| Document | Failure |
|---|---|
| `planning/redmi-play-freeze-investigation.md` | A JS-thread hard-lock at play. The UI froze and the audio kept playing. Resolved. |
| `planning/playback-freeze-investigation-2026-06-11.md` | A UI freeze during playback on a Samsung A55. No repro. |
| `planning/background-audio-kill-diagnosis-2026-06-10.md` | An OEM battery restriction killed background audio. Fixed. |

In the present bug the audio never starts. In all three earlier cases the audio
plays. The symptom is the opposite.

### 9.7 Masking

Storage-origin hostnames appear in this document as `<storage-host>`. The repo
runs a URL-leak guard, `scripts/check-url-leaks.sh`. Keep real storage hostnames
out of this file.

---

## 10. Debugging and fix plan

**Author:** mobile-audio review, 2026-08-25. **Status of this section:** a plan.
It proposes no code change and it changes no code.

This section uses the same three labels as the rest of the document.
**CONFIRMED** means a person or a tool measured it. **INFERENCE** means a
conclusion drawn from confirmed facts. **REFUTED** means the evidence
contradicts it. A fourth label appears here: **CODE-CONFIRMED** means the
statement is read directly from the source in this repository or from
`node_modules/expo-audio` at version 56.0.11. A code read is stronger than an
inference and weaker than a device measurement.

---

### 10.1 The mechanism — how the store can report `ready` for 77 seconds

The 77-second observation is fully explained. Three separate code paths combine.
Each one is correct on its own. Together they guarantee the reported screen.

#### 10.1.1 The store write is unconditional

**CODE-CONFIRMED.** `services/player/store/playerStore.ts`, `updateQueue`. The
function awaits the load, then writes the store with no condition:

```
            await loadTrackAtIndex(tracks, currentIndex, startPosition, true);
          }

          set(state => ({
            loading: {
              ...state.loading,
              queueLoading: false,
              stateRestoring: false,
              trackLoading: false,
            },
            playback: {
              ...state.playback,
              state: 'ready' as StorePlaybackState,
              position: startPosition,
              duration: expoAudioService.getDuration() || 0,
              buffering: false,
            },
          }));
```

This write does not read `expoAudioService.getLoadTimedOut()`. It does not read
`expoAudioService.getPlaybackState()`. It sets `state: 'ready'`,
`trackLoading: false`, `buffering: false` and `position: startPosition` whenever
`loadTrackAtIndex` returns without throwing.

`loadTrackAtIndex` does not throw when the load times out. Section 7.1 changed
`loadTrack` to stay in `loading` on timeout. `loadTrack` still returns normally.
Therefore the caller still writes `ready`.

The same shape appears in `skipToNext` and in `skipToPrevious`, which write
`state: 'playing'` unconditionally after the await. `play()` writes
`state: 'playing'` unconditionally after `expoAudioService.play()` resolves.

**This single fact reproduces the exact confirmed readout:** `playbackState`
`ready`, `trackLoading` `false`, position `0`.

#### 10.1.2 The provider bridge cannot correct it

**CODE-CONFIRMED.** `services/audio/ExpoAudioProvider.tsx`, the merged progress
and state effect, first line of the body:

```
    if (!status.isLoaded) return;
```

The whole state mapping sits behind this guard. While the player has not reached
a loaded state, the effect returns at once. It writes nothing. The store keeps
whatever `updateQueue` last wrote.

The state mapping itself, further down the same effect, would map a buffering
player to `buffering`:

```
    let state: 'playing' | 'paused' | 'buffering' | 'ready' = 'ready';
    if (status.isBuffering) {
      state = 'buffering';
    } else if (status.playing) {
```

That code is unreachable during the failure. `isBuffering` and `isLoaded` are
mutually exclusive on both platforms. See 10.1.3 and 10.1.4. So the one branch
that would tell the truth about buffering can never run while the player is
buffering.

**INFERENCE:** the guard is the wrong shape. A player that is *not* loaded is
exactly the state the user needs reported. The guard suppresses it.

#### 10.1.3 Android — the status event stops arriving

**CODE-CONFIRMED**, `node_modules/expo-audio/android/.../BaseAudioPlayer.kt`.

`isLoaded` is defined in `AudioPlayer.kt` as
`ref.playbackState == Player.STATE_READY`. `isBuffering` is
`ref.playbackState == Player.STATE_BUFFERING`. The two cannot both be true.

The periodic status timer is gated on `playing`:

```
      .onEach {
        if (playing) {
          sendStatusUpdate()
        }
      }
```

`playing` is assigned in `onIsPlayingChanged`. In ExoPlayer `isPlaying` is true
only when the state is `STATE_READY`, `playWhenReady` is true, and playback is
not suppressed. **In `STATE_BUFFERING`, `isPlaying` is false.** The periodic
timer therefore emits nothing at all while the player buffers.

The event-driven path also stays silent. `onIsPlayingChanged` swallows the
transition into buffering on purpose:

```
        val isTransient = !isPlaying &&
          (ref.playbackState == Player.STATE_ENDED || ref.playbackState == Player.STATE_BUFFERING)
...
        if (isTransient) {
          return
        }
        sendStatusUpdate(mapOf("playing" to isPlaying))
```

`onPlaybackStateChanged` does emit one update per state change. So a normal load
emits a small burst — a media-item transition, a loading change, and the
`IDLE` to `BUFFERING` transition — and then **nothing until the player reaches
`STATE_READY`**. Every event in that burst carries `isLoaded: false`.

The JS side is purely event-driven. `useAudioPlayerStatus` is
`useEvent(player, PLAYBACK_STATUS_UPDATE, currentStatus)`. The seed value is
memoised on `player.id`. The provider creates the player once with
`useAudioPlayer(null)` and never recreates it. So when the events stop, `status`
freezes, the effect's dependency array never changes, and the effect never
re-runs.

**This is the complete Android chain.** The burst of `isLoaded: false` events is
discarded by the guard in 10.1.2. Then the events stop. Then `updateQueue`
writes `ready`. Nothing can move the store again until the player reaches
`STATE_READY`, which under a hard throughput limit may take minutes.

**CODE-CONFIRMED, and it matters for how long the wait is.** The provider passes
no options to `useAudioPlayer`, so `preferredForwardBufferDuration` defaults to
`0`. In `AudioPlayer.kt` the custom `DefaultLoadControl` is installed only
`if (bufferDurationMs > 0)`. Qariah therefore runs ExoPlayer's stock
`DefaultLoadControl`. The player leaves `STATE_BUFFERING` only after it holds
`DEFAULT_BUFFER_FOR_PLAYBACK_MS` of media, which is 2500 ms. At the catalog's
encode near 320 kbps that is about 100 kB. Under the 4.8 kbps throttle used in
section 6 that takes about 170 seconds. The 77-second observation is consistent
with this and is not yet the end of the wait.

#### 10.1.4 iOS — a stronger and more silent version of the same fault

**CODE-CONFIRMED**, `node_modules/expo-audio/ios/AudioPlayer.swift`. iOS is
worse than Android in two distinct ways. Both field reporters use an iPhone.

**First, `replace()` emits no status update at all.** `replaceCurrentSource`
pauses the player, builds an `AVPlayerItem` and installs it. It calls
`updateStatus` nowhere. The only status observer for item readiness is a
Combine sink that acts on two values only:

```
    ref.publisher(for: \.currentItem?.status)
      .sink { [weak self] status in
...
        if status == .readyToPlay {
          self.updateStatus(with: [
            "isLoaded": true
          ])
...
        if status == .failed {
```

A new item begins at `.unknown`. The sink ignores `.unknown`. **No
`isLoaded: false` event is ever emitted on iOS for a new source.**

This breaks `waitForLoaded` directly. Its anti-stale latch,
`seenUnloaded`, can never be set on iOS by a `replace()`. The wait therefore
depends entirely on the grace window:

```
        if (seenUnloaded || Date.now() - armedAt >= acceptStaleAfterMs) {
          finish(true);
        }
```

with `acceptStaleAfterMs = 500`. Two outcomes follow, and both are wrong:

- The item reaches `.readyToPlay` in under 500 ms. The single `isLoaded: true`
  event arrives, `seenUnloaded` is false, the elapsed time is under 500 ms, so
  the event is **discarded**. No further status update follows until the
  playhead moves. `waitForLoaded` then times out at 5 s on a load that in fact
  succeeded. This sets `loadTimedOut` on a healthy track.
- The item reaches `.readyToPlay` after 500 ms. The event is accepted.
  `loadTimedOut` stays false and the service reports `ready`.

**Second, `.readyToPlay` does not mean "playable without stalling".** It means
AVFoundation has parsed enough of the asset to describe it. For a progressive
HTTP MP3 that happens after a small prefix. The player can be `.readyToPlay`
and still sit in `timeControlStatus == .waitingToPlayAtSpecifiedRate` with
`reasonForWaitingToPlay == .toMinimizeStalls`. In that state the position does
not move.

**And in that state iOS emits nothing.** Position updates come only from
`addPeriodicTimeObserver`, registered inside `play(at:)`. Apple's periodic time
observer fires as the playhead advances. A frozen playhead produces no
callbacks.

**INFERENCE, and this is the important one.** On iOS there is a reachable state
in which `isLoaded` is true, `loadTimedOut` is **false**, the store says
`ready`, the position is pinned at 0, and no further event of any kind arrives.
In that state **none of the three fixes in section 7 produces any signal**. The
stall notice is keyed on the store state, which says `ready`, or on
`loadTimedOut`, which is false. Section 10.2 records this as a correction.

#### 10.1.5 Summary answer to "why does no status update fire"

The player is not stuck in the sense of being broken. It is buffering, and both
native implementations are **deliberately quiet while buffering**: Android gates
its periodic emitter on `playing`, which is false during `STATE_BUFFERING`; iOS
gates its periodic emitter on playhead movement, which is zero. The app then
compounds the silence by discarding the few events that do arrive
(`if (!status.isLoaded) return;`) and by writing an optimistic `ready` into the
store that nothing later corrects.

**The user-visible bug is therefore two independent problems wearing one
symptom.** Problem A is a genuine slow-start. Problem B is that the app reports
success while A is happening. Section 7 attacked B and only partly succeeded.
Nothing yet attacks A.

---

### 10.2 Corrections to this document

Six items. Three are material.

**C1 — MATERIAL. There is no expo-audio patch in this repository.**
`patches/` contains `expo-modules-autolinking+56.0.13.patch` and
`react-native-mmkv+4.2.0.patch` only. The `launchOnMain` patch was reverted in
`e19b6408` and `577c11f1`, with the message
"drop the H1 launchOnMain expo-audio patch (A/B proved it unnecessary)".
`player.replace()`, `player.play()` and `player.pause()` therefore run stock
expo-audio, which means `runOnMain` and `runBlocking(appContext.mainQueue)` on
the JS thread. Any plan that assumes the patch is present is wrong. Section 9.5
should list the patch state explicitly, because a reader coming to this bug will
otherwise assume the Redmi-era protection is still in force.

**C2 — MATERIAL. The section 7.1 fix does not fix the reported symptom.**
It corrects the service's private `playbackState`. The store's `playback.state`,
which the UI and the stall notice read, is overwritten to `ready` immediately
afterwards by `updateQueue`, unconditionally. See 10.1.1. The 77-second `ready`
reading was taken on a build that already carried this fix, which is consistent.

**C3 — MATERIAL. The section 7.2 notice has a silent hole on iOS.**
It fires only when the store state is in `buffering`, `loading` or `playing`, or
when `loadTimedOut` is true. Section 10.1.4 describes a reachable iOS state in
which the store says `ready` and `loadTimedOut` is false. In that state the
notice never appears. Both field reporters use an iPhone. Section 7.4 should say
that the fix is not yet proven to cover the platform the reports come from.

**C4 — The section 4.5 zero-duration fault is real in the class but not
reachable.** `MeaningfulListenTracker.startTracking` is called from exactly one
place, `AnalyticsService.setTrackDuration`, which is called from exactly one
place, `services/audio/ExpoAudioProvider.tsx`. That call sits behind
`status.duration > 0`. So `totalDurationMs` cannot be `0` at `startTracking`
today. **Open question 8.6 should be closed: the zero-duration path does not
inflate the success rate.** The guard is one edit away from being removed, so
the defect is worth fixing, but it is not evidence.

**C5 — Sections 6.2 and 6.3 contradict each other.** 6.2 records the media
session at `state=3`, which is `PLAYING`. 6.3 records it in `BUFFERING`. media3
maps `STATE_BUFFERING` to the compat state `BUFFERING`, which is `6`, not `3`.
The two readings cannot both describe the same moment. This matters: if the
session truly reported `3`, then ExoPlayer was in `STATE_READY` and
`isPlaying` was true, and the Android periodic emitter in 10.1.3 **would** have
been firing — which would refute part of the mechanism above. Resolve this
before building on either reading. Step 1 of the plan below does exactly that.

**C6 — Section 7.3 overstates the teardown.** It states that `cancelLoadWait`
runs "in the failure path and in `cleanup()`". It runs in the failure path of
`loadTrack` and in `clearLoadTimedOut()`. `cleanup()` sets `player`,
`currentUrl`, `playbackState`, `lastError` and `loadTimedOut`, and does not call
`cancelLoadWait`. A teardown during an in-flight load still leaks that window.
This is minor and is not the reported bug.

---

### 10.3 Ranked hypotheses for the root cause

Each hypothesis states its mechanism, the discriminating experiment, and the
evidence for and against. Every experiment can return a negative result.

The list separates two questions that section 6 merged. **R** hypotheses explain
why the audio does not start. **S** hypotheses explain why the app stays silent
about it. H8 in section 5 is the S problem, and 10.1 has already resolved it at
code level.

#### R1 — iOS AVPlayer waits to minimise stalls, and reports nothing while it waits. RANK 1.

**Mechanism.** `replace()` installs the item. The item reaches `.readyToPlay`
and emits the single `isLoaded: true` event. `waitForLoaded` accepts it if it
lands after 500 ms. `loadTimedOut` stays false. The store is written `ready`.
The user taps play. AVPlayer enters
`.waitingToPlayAtSpecifiedRate` with `reasonForWaitingToPlay == .toMinimizeStalls`
because its throughput estimate says it cannot play through. The playhead never
moves, so `addPeriodicTimeObserver` never fires, so no status update is ever
emitted. The app shows a duration, a pause glyph, and `0:00` forever, with no
notice.

**Discriminating experiment.** Drive an iOS build through the throttle proxy and
sample the native player state directly, over Metro, without touch injection:
read `timeControlStatus`, `reasonForWaitingToPlay`,
`currentItem.status`, and `currentItem.loadedTimeRanges`, plus the JS values
`expoAudioService.getLoadTimedOut()` and
`usePlayerStore.getState().playback.state`.

**Positive result:** `timeControlStatus == waitingToPlayAtSpecifiedRate`,
`currentItem.status == readyToPlay`, `getLoadTimedOut() === false`, store state
`ready`. That is R1 and it also proves C3.
**Negative result:** `currentItem.status` stays `unknown` for the whole window.
Then iOS is blocked before readiness, R1 is refuted, and R4 takes rank 1.

**Evidence for.** Both field reporters use an iPhone. The code path is
CODE-CONFIRMED end to end. The reports span iOS 16.0 to iOS 26.6.1, which fits a
long-standing AVFoundation behaviour and not a build regression, and section 5
already REFUTED H3 on that ground.
**Evidence against.** The only on-device reproduction to date is on Android. R1
is untested.

#### R2 — Stock ExoPlayer needs 2500 ms of media before it leaves BUFFERING, and the app claims `ready` long before that. RANK 2.

**Mechanism.** As 10.1.3. `preferredForwardBufferDuration` is `0`, so the custom
`DefaultLoadControl` is never installed and
`DEFAULT_BUFFER_FOR_PLAYBACK_MS` of 2500 ms applies. At about 320 kbps that is
about 100 kB before the first sound. The 5-second `waitForLoaded` window is
shorter than that wait on any link slower than about 160 kbps. `loadTimedOut`
becomes true, and the store is still written `ready`.

**Discriminating experiment.** On the Pixel 3, through the proxy, at a rate
swept across 4.8, 32, 96 and 320 kbps, record time to `STATE_READY` from
`dumpsys media_session` and from the ExoPlayer state, together with the proxy's
byte accounting. **Positive result:** the time to first sound tracks
`100 kB / rate` within about 30 percent across the sweep. **Negative result:**
the time to first sound is flat, or scales with total file size rather than with
a fixed prefix. A flat result refutes R2 and points at R5.

**Evidence for.** The section 6 reproduction is on Android and matches. H4 in
section 5 REFUTED file size as a predictor, and R2 explains why: what matters is
a fixed byte prefix and the link rate, not the total size. R2 is therefore
consistent with H4's negative result rather than contradicted by it.
**Evidence against.** No field throughput measurement exists. This is
open question 8.1.

#### R3 — The `acceptStaleAfterMs` grace window accepts the previous track's status. RANK 3.

**Mechanism.** The user plays track A. It reaches `STATE_READY`, so the Android
periodic emitter runs at 500 ms with `isLoaded: true`. The user selects track B.
`waitForLoaded` arms. If the main thread is saturated, the ExoPlayer listener
callback that sets `playing = false` is delayed past 500 ms. A stale periodic
tick then satisfies `Date.now() - armedAt >= acceptStaleAfterMs` and resolves
the wait `true` on the **previous** track's state. The service reports `ready`,
`loadTimedOut` is false, and the stall notice is dead.

**Discriminating experiment.** Add a temporary counter, on a debug build only,
that records which branch resolved `waitForLoaded`: `seenUnloaded`, grace
window, or timeout. Then run the track-A-to-track-B transition on the Pixel 3
under throttle and under main-thread load. **Positive result:** the grace-window
branch resolves a transition whose new source was not yet loaded.
**Negative result:** every transition resolves through `seenUnloaded` or through
the timeout. That refutes R3 on Android. Note that on **iOS** the grace branch is
the *only* branch that can ever resolve `true`, per 10.1.4, so on iOS R3 is not a
race but the normal path.

**Evidence for.** The comment at the grace window states the risk it is
accepting. C1 removed the `launchOnMain` patch, so `replace()` again blocks the
JS thread on the main queue, which makes main-thread saturation more likely.
**Evidence against.** On Android `onIsPlayingChanged` sets `playing = false`
before the transient check, so the emitter usually goes quiet within one main
loop iteration. The window is genuinely narrow on Android.

#### R4 — The CDN or the path stalls a specific byte range for a specific user. RANK 4.

**Mechanism.** The range request for the first bytes of a large object is served
slowly, or a middlebox on the user's path buffers it, or the response lacks a
usable `Content-Type` or `Content-Length` so the player cannot plan. Playback
never begins even though a probe from a healthy network returns HTTP 206.

**Discriminating experiment.** Ask an affected user, or a tester on the same
carrier and region, to fetch one known URL and report the transfer curve, using
`curl -o /dev/null -w` with the timing fields and a byte-limited range. Compare
the response headers against the healthy probe already recorded in section 3.
**Positive result:** first-byte latency or transfer rate on the user's path is
an order of magnitude worse than the reference, or a header differs.
**Negative result:** the user's path returns the same headers at a comparable
rate. That refutes R4 for that user and strengthens R1.

**Evidence for.** Section 3 tested only from one healthy network, and H2 was
REFUTED only "for the observed window". Fara Liravi is in the USA and the origin
is not.
**Evidence against.** 40 of 40 URLs returned 206. All 1513 catalog URLs passed
an earlier check. Report 3 is probably v1, per 2.2.

#### R5 — The failure is not a playback fault. RANK 5, and it must stay on the list.

**Mechanism.** The user taps a surah, hears a partial recitation that ends
early, or samples and leaves. The telemetry is identical to a broken player,
because the only success signal is `meaningful_listen`.

**Discriminating experiment.** This is the same experiment as D1 in section
10.5. Ship a real stall event and a real start-latency event. **Positive
result:** after one build with the new events reaches a comparable population,
the stall event count is near zero while the low success rates persist. That
confirms R5 and refutes R1, R2 and R4 as population-scale causes.
**Negative result:** the stall event fires at a rate comparable to the inferred
failure population.

**Evidence for.** Section 4.5 is unambiguous that the measurement cannot
separate this from a fault. Section 5's H5 reading is a product reading. Neither
size nor partial share explains most of the variance.
**Evidence against.** Two users reported the failure in words. Section 6
reproduced the exact screen. R5 cannot explain those two reports.

**INFERENCE on the ranking.** R1 and R2 are the same fault on two platforms and
they are not mutually exclusive. R5 is not exclusive with any of them. The
plausible end state is that R1 and R2 explain the two reports and a small
genuine population, and R5 explains most of the metric spread. The plan is
therefore built to measure the split, not to pick a winner.

---

### 10.4 Execution plan

The steps are ordered. Each step names its command or change, its artifact, and
its decision rule. Steps 1 to 4 change no application code. Steps 5 and 6 are
implementation, gated on what steps 1 to 4 return.

`adb` is at `~/Library/Android/sdk/platform-tools/adb` and is not on `PATH`. The
Pixel 3 is `8BNX1CU9Z`. Take the device lock before every device command:
`scripts/with-device-lock.sh`. iOS-simulator touch injection is blocked in this
environment, so every iOS step below uses a forced-state probe over Metro and
`simctl` screenshots, per the CLAUDE.md rules of 2026-07-03.

#### Step 1 — Resolve the C5 contradiction. Android, 30 minutes.

Re-run the section 6 reproduction on the Pixel 3 with the proxy at 4.8 kbps.
While the position is pinned at 0, capture all three readings in the same
sampling loop, once per second for 120 seconds:

```
adb shell dumpsys media_session | grep -i 'state=PlaybackState'
adb shell dumpsys activity service AudioPlaybackService
```

and, over Metro on a debug build, a repeated read of
`expoAudioService.getIsBuffering()`, `expoAudioService.getIsLoaded()`,
`expoAudioService.getLoadTimedOut()` and
`usePlayerStore.getState().playback.state`.

**Artifact:** a single time-aligned table, saved to `planning/` as evidence.

**Decision rule.** If the compat state is `6` (`BUFFERING`), 10.1.3 stands and
section 6.2's `state=3` was a different moment. Go to step 2. If the compat
state is genuinely `3` (`PLAYING`) while the position is pinned, then ExoPlayer
is in `STATE_READY` and the periodic emitter must be firing — 10.1.3 is refuted,
R2 is refuted, and the fault is downstream of the decoder. In that case go
directly to step 4 and treat the audio-focus and output-route path as the prime
suspect instead.

**Warning.** Do not read `player.isLoaded` or `player.isBuffering` in a loop
from the JS thread on a release build. Those getters round-trip through
`runOnMain` and `runBlocking(mainQueue)`. The Redmi freeze of 2026-06-19 was
caused by exactly that pattern. Sample at 1 Hz on a debug build only, and read
the values through the existing service getters, not in a tight loop.

#### Step 2 — Measure the byte prefix ExoPlayer needs. Android, 1 hour.

Sweep the proxy rate across 4.8, 32, 96 and 320 kbps. For each rate, on a clean
app start, play one known track and record two numbers: the wall time from the
play tap to the first `STATE_READY`, and the bytes the proxy delivered for the
audio host in that interval. Use the proxy's existing per-host byte accounting.
Repeat each rate three times.

**Artifact:** a table of rate against time-to-first-sound and bytes-to-first-
sound.

**Decision rule.** If bytes-to-first-sound is roughly constant near 100 kB
across the sweep, **R2 is CONFIRMED**. Go to step 5 and change the buffer
configuration. If bytes-to-first-sound rises with the rate, the player is not
prefix-bound and **R2 is REFUTED**. Go to step 3.

#### Step 3 — Determine which branch resolves `waitForLoaded`. Android, 45 minutes.

On a **debug build only**, add a temporary `console.log` inside `finish()` in
`waitForLoaded` that records the branch — `seenUnloaded`, `grace`, or `timeout`
— and the elapsed time since `armedAt`. Do not commit this. Run three
transitions: a cold first play, a track-A-to-track-B change while A is playing,
and the same change under throttle.

**Artifact:** a logcat capture of the branch taken for each of the three
transitions.

**Decision rule.** If the grace branch resolves a transition to a source that
had not loaded, **R3 is CONFIRMED** and the latch needs a source-identity check
rather than a time window. If every transition resolves through `seenUnloaded`
or `timeout`, **R3 is REFUTED on Android**. Either way go to step 4, because R3
on iOS is settled by code read and needs no experiment.

#### Step 4 — Probe the iOS player state under throttle. iOS, 2 hours. Highest value.

This is the single highest-value experiment in the plan, because the two field
reports are both from an iPhone and no iOS measurement exists at all.

Run the app in the iOS Simulator against Metro. Point the simulator at the
throttle proxy by setting the **host Mac's** network proxy, since the simulator
shares the host network stack; the `adb reverse` route does not apply. Start
playback with a forced-state probe over Metro rather than a touch — call the
store action directly, exactly as the gorhom bisect of 2026-07-03 did:

```
usePlayerStore.getState().updateQueue([<one track>], 0, 0)
```

Then sample, once per second for 180 seconds, from JS:

```
usePlayerStore.getState().playback.state
expoAudioService.getLoadTimedOut()
expoAudioService.getIsLoaded()
expoAudioService.getIsBuffering()
expoAudioService.getCurrentTime()
```

and from the native side, read the raw status object that expo-audio emits, by
attaching a temporary listener over Metro:

```
expoAudioService.getPlayer().addListener('playbackStatusUpdate', s => console.log(JSON.stringify(s)))
```

The emitted status includes `timeControlStatus`, `isLoaded`, `isBuffering` and
`reasonForWaitingToPlay` where AVFoundation supplies it. Count how many status
events arrive in the 180 seconds.

**Artifact:** the per-second JS table, the full list of emitted status events
with timestamps, and `simctl` screenshots at 10 s, 60 s and 180 s showing
whether a stall notice appeared.

**Decision rule.**
- Zero or one status events, `getLoadTimedOut() === false`, store `ready`, and
  **no stall notice in the screenshots** — **R1 is CONFIRMED and C3 is
  CONFIRMED.** This is the field bug. Go to step 5 and step 6.
- `getLoadTimedOut() === true` and a stall notice appears — the shipped fix
  covers iOS after all. C3 is refuted. R1 is weakened. Go to step 6 and treat
  the problem as reach, not detection: the fixes exist and no shipping build
  carries them, per 8.4.
- `currentItem.status` never leaves `unknown` — R1 refuted, R4 promoted. Go to
  step 7.

#### Step 5 — Implement, gated on steps 2 and 4. Half a day.

Only build what the steps confirmed. Four candidate changes, in priority order.
Each is small and each is independently revertable.

1. **Make the store write conditional.** In `updateQueue`, `skipToNext`,
   `skipToPrevious` and `play`, choose the written state from
   `expoAudioService.getPlaybackState()` and `getLoadTimedOut()` rather than
   writing a literal. This is the direct fix for the 77-second reading and it is
   worth doing whatever steps 1 to 4 return. It is the fix that section 7.1
   intended and did not reach.
2. **Narrow the provider guard.** Replace `if (!status.isLoaded) return;` with a
   guard that still maps state and still writes `buffering` when the player is
   not loaded, and skips only the progress and analytics work that genuinely
   needs a duration. The unreachable `isBuffering` branch then becomes
   reachable.
3. **Set `preferredForwardBufferDuration`,** if and only if step 2 confirmed
   R2. Pass an explicit value in `useAudioPlayer` so the custom
   `DefaultLoadControl` is installed. Note the asymmetry in the expo-audio API:
   on Android the value sets the **maximum** buffer, not the start threshold, so
   it alone will not lower the 2500 ms start gate. Lowering the start gate needs
   a `DefaultLoadControl` with a smaller `bufferForPlaybackMs`, which expo-audio
   does not expose. **That is an upstream change to `expo/expo`, and it is also
   an upstream candidate for Bayaan.** Do not patch `node_modules` for it
   without an A/B on the Pixel 3; C1 records that the last such patch was
   reverted as unnecessary.
4. **Fix the iOS latch,** if step 4 confirmed R1. `seenUnloaded` cannot work on
   iOS. Replace the time-based grace window with a source-identity check: record
   the URI at arm time and accept an `isLoaded: true` only when the status
   describes the requested source. Where expo-audio does not expose the current
   source in the status, an explicit `isLoaded: false` emission on
   `replaceCurrentSource` is the correct upstream fix and should go to
   `expo/expo` as a focused pull request.

**Do not re-encode the catalog.** H4 is REFUTED and R2 explains why a re-encode
would not help: the start gate is a fixed byte prefix against the link rate.

#### Step 6 — Ship the detection, whatever the cause. Half a day.

Implement section 10.5. This is not gated on any result above. Section 8.4
records that no shipping build carries even the section 7 fixes, so the field
population currently has neither the notice nor any telemetry.

#### Step 7 — Only if steps 1 to 4 all return negative.

Ask the owner to obtain from one affected user: the app version, the reciter and
surah, whether the failure repeats on a different network, and one `curl` timing
run against a supplied URL. This is R4's experiment and it needs a person.
Section 8.5's open action on Fara Liravi belongs here too, and should be
answered before her report is merged into the v2 evidence.

---

### 10.5 The instrumentation fallback

Design rule: **each event must separate the hypotheses in 10.3, not count
failures.** A single "playback stalled" counter would confirm that the bug
exists and would not say which of R1, R2, R4 or R5 caused it. The events below
carry the discriminating field in their properties.

The repository already has the pattern. `services/analytics/events.ts` defines
`SPLASH_STALLED`, `RECITER_PROFILE_SURAHS_STALLED` and
`SCREEN_CONTENT_STALLED`, each with a companion success event that supplies a
rate denominator. `scripts/posthog-triage.mjs` files an issue on **any**
occurrence of a `FAULT_EVENTS` member on the newest build, with no volume floor.
Adding a new event to that array makes it a zero-floor tripwire. Follow that
shape exactly.

#### E1 — `playback_start_stalled` — the fault event

**Attach at:** `hooks/useStalledPlaybackNotice.ts`, on the tick where the
tracker first returns a non-null notice for a track. Fire once per track load.
Also mirror it to Sentry with `captureMessage` and
`fingerprint: ['playback-start-stalled']`, following the rule of 2026-06-17 that
`captureMessage` otherwise groups by call site.

**Properties, and the question each one answers:**

| Property | Question it answers |
|---|---|
| `platform` | Is this the iOS-only R1 path or the Android R2 path? |
| `elapsed_ms` | Is this a slow start or a permanent stall? |
| `store_state` | Does the store say `ready` while stalled? Confirms C2 directly in the field. |
| `load_timed_out` | Separates R1 from R2. **False with a `ready` store state is R1's unique signature.** |
| `is_buffering` | Distinguishes a buffering player from a waiting-to-minimise-stalls player. |
| `is_loaded` | On iOS, `true` here means `.readyToPlay` was reached, so the fault is downstream of readiness. |
| `duration_sec` | A known duration proves the header was fetched, which weakens R4. |
| `bytes_hint` | Reserved; see E4. |
| `surah_id`, `reciter_id`, `rewayah_id` | Tests whether the fault concentrates on the worst-10 reciters of section 4.2. Concentration supports R4. A flat spread supports R1 and R2. |
| `is_partial` | Separates R5 from a real fault at the same call site. |
| `network_type` | The only field measurement of H6 that we can take without a user. Cellular against wifi is the first cut. |

**Discriminating power.** `platform` plus `load_timed_out` plus `store_state`
alone separates R1 from R2 on every single event, with no aggregation.

#### E2 — `playback_first_audio` — the companion success event

**Attach at:** the first tick on which the position exceeds the stall
epsilon for a track. Carries `platform`, `latency_ms` from the play call to the
first movement, `surah_id`, `reciter_id`, `is_partial` and `network_type`.

**Question it answers.** It supplies the rate denominator, so the dashboard can
report `stalled / (stalled + first_audio)` per build and per platform. It also
gives the **start-latency distribution**, which is the field version of step 2.
A long tail on cellular is R2 or R6 field evidence. A bimodal distribution with
a cluster beyond 30 s is R1.

**This event, not `meaningful_listen`, becomes the success signal for the
playback funnel.** Section 4.5 is right that `meaningful_listen` cannot separate
a broken player from a sampler. `playback_first_audio` can: it fires when audio
actually moves, regardless of how long the user then listens. **Adding it
retires the central measurement problem in this investigation.** Open questions
8.2 and 8.3 both become answerable once one build with E1 and E2 has soaked.

#### E3 — `playback_status_silence` — the mechanism probe

**Attach at:** `services/audio/ExpoAudioService.ts`, in the `waitForLoaded`
teardown. Report which branch settled the wait — `seen_unloaded`, `grace` or
`timeout` — with `elapsed_ms` and `platform`.

**Question it answers.** This is the field version of step 3, and it is the only
way to observe R3 at population scale. On iOS a high `grace` share confirms
10.1.4's code read in the field. A non-zero `grace` share on Android confirms
R3. Sample this event, at 10 percent for example, because it fires on every
load.

#### E4 — Deferred: a first-byte timing probe

If E1 shows the fault concentrating on particular reciters or regions, add a
lightweight `HEAD` timing against the track URL at the moment the stall notice
fires, and attach the result to E1 as `bytes_hint` and `ttfb_ms`. This
distinguishes R4 from R1 and R2 without needing a user to run `curl`. Do not
build it first: it adds a network request on a path that is already starved, and
it is only worth the cost once E1 says where to look.

#### Wiring

Add `playback_start_stalled` to the `FAULT_EVENTS` array in
`scripts/posthog-triage.mjs`, with severity `high` and a hint that names the
`load_timed_out` and `store_state` split and points at this document. The
zero-volume floor is correct here: one occurrence on the newest build is worth
an issue, because today the event count is definitionally zero.

---

### 10.6 The fix-verification protocol

The failure is intermittent and environment-dependent, so a single successful
play proves nothing. Verification runs in four gates. A candidate fix must clear
all four.

#### Gate 1 — The reducer and the store, in unit tests. Deterministic.

`services/player/utils/stallNotice.ts` already has 23 unit tests. Extend the
table with the states that 10.1 identified and that no test covers today:

- store state `ready`, `loadTimedOut` **false**, position frozen — the R1 state.
  Today the reducer returns `null`. State the intended behaviour explicitly in
  the test, whichever way the fix decides it.
- store state `loading`, `loadTimedOut` true, position frozen.
- a store write that arrives after a load timeout, asserting that the state is
  **not** `ready`. This is the direct regression test for C2 and it belongs in
  `services/player/store/__tests__`.

A test that fails before the fix and passes after it is the only part of this
protocol that is fully repeatable. Write it first.

#### Gate 2 — The throttle harness, as an A/B on one commit. Android.

The harness of section 6 is validated and it is the closest thing to a
deterministic reproduction. Use it as an **A/B on the same build**, following
the Sprint 30 rule: build one commit, put the fix behind a flag, and flip the
flag between arms. Do not compare against a previously installed build; the
Sprint 29 and Sprint 30 records both show that a cross-build comparison
introduces an environment confound.

Run 10 plays per arm at each of 4.8, 32 and 96 kbps. Record, per play:
time to first audio, whether a notice appeared and when, and the store state at
10 s and at 60 s.

**Pass condition.** In the fix arm, every play either produces audio or shows a
notice within 10 s. **Zero plays sit silent with a `ready` store state.** That
is the specific defect, and it is a binary condition, not a rate.

#### Gate 3 — iOS, by forced-state probe. No touch injection.

Repeat step 4 with the fix in place, over Metro, with `simctl` screenshots at
10 s, 60 s and 180 s. The pass condition is the same binary: no silent `ready`.
Then verify the compile and archive path, which is the iOS boot gate for a
JavaScript-level change under hard rule 5.

**State plainly what this gate cannot cover.** It cannot exercise a real
iPhone's cellular stack, and the two field reports came from real iPhones on
unknown networks. Gate 3 proves the mechanism. It does not prove the field fix.

#### Gate 4 — The field, on the telemetry from 10.5. This is the real gate.

The fix is not verified until the numbers move. Publish an internal beta that
carries the section 7 fixes, the step 5 changes and the 10.5 events together.
Then wait for a comparable population.

**Pass conditions, in order of strength:**

1. **The silent case goes to zero.** `playback_start_stalled` events with
   `store_state = 'ready'` and `load_timed_out = false` fall to zero. This is the
   R1 and C3 signature and it is the sharpest available signal.
2. **The start-latency tail shortens.** The 95th percentile of
   `playback_first_audio.latency_ms` falls, on cellular in particular. This is
   the R2 signal.
3. **The success-rate spread narrows.** The 14.8 to 97.1 percent range of
   section 4.2 compresses. Expect this one to move least. If R5 is the larger
   share, it will barely move at all, and that is itself the answer to open
   question 8.3.
4. **The two reporters confirm.** Sumaya Hussein and Alaa Itani should be asked
   to retest. Section 8.8 notes that we have not verified their two reports are
   the same failure; a retest on a build that carries E1 will settle it, because
   a stall now leaves a trace.

**Do not measure the fix with `meaningful_listen`.** Section 4.5 established
that it cannot separate a broken player from a sampler, so it cannot show that a
player stopped being broken. Once E2 ships, `playback_first_audio` replaces it
for this purpose. Until E2 ships, **there is no valid field verification signal
at all**, and any claim that a fix worked would be unfalsifiable.

#### An honest statement of what remains uncertain

The mechanism in 10.1 is CODE-CONFIRMED and it explains the reproduction
completely. **It does not prove that the two field reports have the same
cause.** Those reports carry no build, no reciter, no surah and no network
detail. The reproduction is Android; the reports are iOS. The strongest claim
the evidence supports today is this: **the app cannot currently distinguish a
slow start from a broken player, on either platform, and until it can, the
population size in 8.2 is not knowable and no fix is verifiable.** Step 6 and
section 10.5 are therefore the load-bearing work. The rest is a hypothesis about
a bug whose size we cannot yet measure.

---

## 11. Experiment log — Android steps 1 to 3

**Date:** 2026-08-25/26. **Author:** experiment run against section 10.4.
**Device:** Pixel 3, `8BNX1CU9Z`, Android 12, physical, USB.
**Builds:** release APK `versionCode 1594` built from `qariah-main` for steps 1
and 2; debug build over Metro for step 3. Both builds carry the section 7 fixes.
**Harness:** the section 6 Node `CONNECT` proxy at `/tmp/throttle-proxy.js`, plus
a copy with per-connection byte accounting at `/tmp/throttle-proxy2.js`. The
throttle logic in the copy is unchanged; only logging was added.

Storage hostnames appear as `<storage-host>`.

**No application code changed.** The step-3 diagnostic was temporary and is
reverted. `git status` is clean.

---

### 11.0 Harness facts a later reader needs

Four harness facts cost time. Record them.

1. **The app reads the system proxy at PROCESS START.** A `settings put global
   http_proxy` while the app runs sometimes applies and sometimes does not. The
   reliable order is: start the proxy, set the device setting, then cold-start
   the app.
2. **The throttle leaks an initial burst.** The proxy pauses the upstream socket
   after each chunk, but the kernel receive buffer has already accepted data.
   Measured leak is about 2 to 4 times the cap over the first few hundred kB.
   Byte counts are therefore trustworthy; instantaneous rate is not.
3. **The app resumes a track at its saved position.** After `updateQueue` the
   media session reports that saved position at once. "Position greater than
   zero" is therefore NOT a first-audio signal. First audio means the position
   moved PAST the position the load seeked to.
4. **A surah row loses its `N. ` prefix when it is the loaded track, and the
   floating player covers rows below about y=1700.** Both break naive UI taps.

---

### 11.1 Step 1 — the C5 contradiction, resolved

**Method.** Release build. The app was launched and navigated to the Zaynab
Talha profile with no throttle. The proxy was then armed at 4.8 kbps
(600 bytes/s) and the device was pointed at it. Surah 1 was tapped. The media
session was sampled once per second for 142 seconds.

**Proof that the throttle reached the audio host.** The proxy's per-host line
during the run:

```
[proxy] 113 KiB total (cap 5 kbps) | <storage-host>=113K
[proxy] 114 KiB total (cap 5 kbps) | <storage-host>=114K
[proxy] 121 KiB total (cap 5 kbps) | <storage-host>=121K
```

The host label in those three lines is masked per section 9.7. Nothing else in
the output is altered.

**Raw record format** (`adb shell dumpsys media_session`, the Qariah session):

```
    androidx.media3.session.id. com.qariah.app/androidx.media3.session.id. (userId=0)
      package=com.qariah.app
      active=true
      state=PlaybackState {state=2, position=0, buffered position=0, speed=0.0, ...}
```

**Result.** 142 samples. The state histogram is:

| compat state | meaning | samples |
|---|---|---:|
| 0 | NONE | 31 |
| 3 | PLAYING | 6 |
| 6 | BUFFERING | 105 |

The transitions, with position in milliseconds:

```
t_s	state	position	speed
0-31	0	0	0.0
32	3	1854	1.0
33	3	1854	1.0
34-85	6	1854	0.0
86	3	3944	1.0
87	3	3944	1.0
88-127	6	3944	0.0
128	3	6504	1.0
129	3	6504	1.0
130	3	6504	1.0
131-142	6	6504	0.0
```

**Verdict on C5: BOTH readings are real. They are different moments of one
stutter cycle.** The session sits in `state=6` (BUFFERING) for 105 of 142
samples. It reaches `state=3` (PLAYING) three times, for 2 to 3 seconds each,
and each burst advances the position by about 2 seconds of media before the
player starves and returns to BUFFERING.

Section 6.2 and section 6.3 therefore do not contradict each other. Section 6.2
recorded a PLAYING burst. Section 6.3 recorded the BUFFERING stretch between
two bursts.

**Decision rule outcome.** The compat state is 6. Section 10.1.3 stands. **Go to
step 2.**

**One qualification of 10.1.3, and it is real.** During each PLAYING burst
ExoPlayer WAS in `STATE_READY` and `isPlaying` was true, so the periodic status
emitter WAS firing in those windows. 10.1.3's claim must be read as "the emitter
is silent for the great majority of the wait", not "the emitter never fires".
The silence is 74 percent of samples here, not 100 percent.

**A second observation, recorded because it matters more than C5.** A separate
capture on the debug build under the same throttle caught the session in the
exact user-reported shape — PLAYING, speed 1.0, and a position that does not
move:

```
PlaybackState {state=3, position=2775, buffered position=102008, speed=1.0
PlaybackState {state=3, position=2775, buffered position=102008, speed=1.0
PlaybackState {state=3, position=2775, buffered position=102008, speed=1.0
PlaybackState {state=3, position=2775, buffered position=102008, speed=1.0
```

**Hypotheses.** This step supports H8 and R1's and R2's shared premise that the
app cannot tell a slow start from a broken player. It refutes nothing.

---

### 11.2 Step 2 — the byte prefix ExoPlayer needs

**Method.** For each repetition the proxy was armed at 200 kbps, the device was
pointed at it, and the app was cold-started and navigated. That gives a clean
session (position 0, buffered 0) and a fast navigation. The proxy was then
swapped to the target rate, which closes every open tunnel, and one surah row
was tapped. The media session was sampled once per second for up to 150 seconds.

Two moments were recorded per run:

- **t_playing** — the first sample with compat state 3.
- **t_first_audio** — the first sample whose position exceeds the load's seek
  position by more than 800 ms. This, not state 3, is "audio started".

Bytes were counted on the proxy's per-connection meters, restricted to
connections opened at or after the tap.

**Result.**

| rate | run | t_playing (s) | t_first_audio (s) | bytes to first audio (audio connection) | summed over post-tap storage connections |
|---|---|---:|---:|---:|---:|
| 4.8 kbps | r1 | 27 | none in 150 s | — | — |
| 4.8 kbps | r2 | 6 | 106 | 64,648 | 339,074 |
| 4.8 kbps | r3 | 27 | none in 150 s | — | — |
| 32 kbps | r1 | 4 | 51 | 263,504 | 397,953 |
| 32 kbps | r2 | 9 | 126 | 265,108 | 1,195,322 |
| 32 kbps | r3 | 1 | 88 | 266,410 | 659,671 |
| 96 kbps | r1 | 1 | 66 | 805,193 | 1,041,902 |
| 96 kbps | r2 | 1 | 50 | 623,536 | 860,230 |
| 96 kbps | r3 | 1 | 92 | 1,116,261 | 1,352,959 |
| 320 kbps | r1 | 1 | none in 150 s | — | — |
| 320 kbps | r2 | 3 | none in 150 s | — | — |
| 320 kbps | r3 | 2 | none in 150 s | — | — |

**Decision rule outcome. R2 is REFUTED.** Bytes to first audio rises with the
link rate: about 65 kB at 4.8 kbps, about 265 kB at 32 kbps, and 624 kB to
1116 kB at 96 kbps. It is not roughly constant near 100 kB. The summed measure
gives the same direction. The player is not prefix-bound. **Go to step 3**, which
is what the plan directs and what section 11.3 does.

**Read the 320 kbps row carefully — it is the strongest single number here.**
The throttle cap at 320 kbps equals the catalog's encode rate. At that rate the
player never produced audio inside 150 seconds in any of three runs, while the
media session reported PLAYING within 1 to 3 seconds. A link that exactly matches
the bitrate leaves no headroom to fill a buffer, so the player waits forever.
**A user whose real throughput merely equals the bitrate sees the reported
screen and never hears anything.**

**The most important number in this step is the gap, not the bytes.** In every
run that produced audio, the media session reported PLAYING between 1 and 9
seconds after the tap and audio began 50 to 126 seconds later. In the six runs
that never produced audio it reported PLAYING within 1 to 27 seconds and then
never advanced. **The transport claims to be playing for 40 to 120 seconds, or
forever, while nothing is heard.** That is the user report, reproduced.

**Caveats, stated plainly.**

1. HTTPS hides the request path, so a connection is attributed to audio by its
   growth shape, not by its URL. The audio connection grows in 64 KiB steps with
   pauses between them; fixed assets stop growing. In the 96 kbps runs one
   connection sat at 236,694 to 236,709 bytes in all three runs, which is a fixed
   asset, and the growing connection was taken as the audio. Attribution in the
   32 kbps runs is less certain. Both accounting methods are reported so the
   reader can judge.
2. The saved-position resume drifts across runs (7,139 ms in the first run to
   166,744 ms in the last), so later runs seek deeper into the file. This is a
   real confound on the time axis.
3. The initial burst (11.0 item 2) means the effective early rate exceeds the
   cap. Byte counts are sound; the rate axis is approximate.

**Hypotheses.** REFUTES R2 as stated. Strengthens the shared R1/R2 premise that
the app reports success during a slow start. Does not test R1 (iOS) or R4.

---

### 11.3 Step 3 — which branch resolves `waitForLoaded`

**Method.** Debug build over Metro. A temporary `console.warn` was added inside
`finish()` in `waitForLoaded`, recording the branch and the elapsed time since
`armedAt`. The three settle paths were labelled `seen_unloaded`, `grace`,
`timeout`, plus `cancel` for the teardown path. **The diagnostic is reverted.**
`npx eslint` on the patched file reported the same 12 pre-existing findings as
the pristine file and no new ones; `tsc --noEmit` exited 0.

Transitions were driven by tapping a surah row (first play), by tapping the same
row again (same-source reload), and by the Listen tab's Shuffle control, which
loads a different recitation (a genuine A to B change).

**Result — no throttle.**

```
QDIAG] waitForLoaded branch=seen_unloaded elapsed_ms=6379 loaded=true    (cold first play)
QDIAG] waitForLoaded branch=seen_unloaded elapsed_ms=2406 loaded=true    (cold first play)
QDIAG] waitForLoaded branch=seen_unloaded elapsed_ms=6762 loaded=true    (session-restore load)
QDIAG] waitForLoaded branch=grace         elapsed_ms=3582 loaded=true    (same-source reload)
QDIAG] waitForLoaded branch=seen_unloaded elapsed_ms=1150 loaded=true    (A to B, Shuffle)
```

**Result — 4.8 kbps throttle, ten genuine A to B transitions.**

```
QDIAG] waitForLoaded branch=seen_unloaded elapsed_ms=2123 loaded=true
QDIAG] waitForLoaded branch=grace         elapsed_ms=1736 loaded=true
QDIAG] waitForLoaded branch=seen_unloaded elapsed_ms=1631 loaded=true
QDIAG] waitForLoaded branch=seen_unloaded elapsed_ms=754  loaded=true
QDIAG] waitForLoaded branch=grace         elapsed_ms=848  loaded=true
run1 | branch=seen_unloaded elapsed_ms=1491 | bytes_delta=22053  | state=3, position=8326
run2 | branch=seen_unloaded elapsed_ms=1436 | bytes_delta=0      | state=3, position=11676
run3 | branch=grace         elapsed_ms=865  | bytes_delta=65056  | state=3, position=8668
run4 | branch=grace         elapsed_ms=807  | bytes_delta=35099  | state=3, position=8676
run5 | branch=seen_unloaded elapsed_ms=1038 | bytes_delta=0      | state=3, position=11612
run6 | branch=seen_unloaded elapsed_ms=991  | bytes_delta=109921 | state=3, position=11726
```

`bytes_delta` is the total the proxy delivered during the whole 12-second window
that contained the transition.

**Decision rule outcome. R3 is CONFIRMED on Android.** Four of ten throttled
A to B transitions settled through the `grace` branch, at 807, 848, 865 and
1736 ms. Take run 4: the branch resolved `true` at 807 ms, and the proxy
delivered 35,099 bytes across the entire following 12 seconds. At the 600 byte/s
cap fewer than 500 bytes could have arrived by 807 ms. **The new source cannot
have been loaded.** `seenUnloaded` was false, so no `isLoaded:false` for the new
source ever arrived; the wait accepted an `isLoaded:true` that described the
PREVIOUS track. The service then reports `ready`, `loadTimedOut` stays false, and
the stall notice is dead, exactly as R3 predicts.

Note also runs 2 and 5: zero bytes crossed the proxy for 12 seconds while the
media session reported `state=3`.

**Two qualifications. Read them before quoting the 4-in-10 rate.**

1. **This is a debug build.** Per the CLAUDE.md rule of 2026-05-31, a debug build
   runs the dev bundle over Metro and its JS thread is far slower. R3's mechanism
   is a race that a saturated main thread makes more likely, so a debug build
   biases the rate UPWARD. **The mechanism is proven reachable. The field
   frequency on a release build is NOT established by this experiment.**
2. **The 5-second timeout fired late.** One cold play resolved through
   `seen_unloaded` at 6,379 ms, past the 5,000 ms timer, which means the JS timer
   was starved. That is further debug-build evidence and is itself worth noting:
   the `waitForLoaded` timeout is not a hard bound when the JS thread is busy.

The `grace` branch also fires on a same-source reload (3,582 ms above), where
accepting the previous status is harmless because the source is identical. That
case is not a fault.

**Hypotheses.** CONFIRMS R3 on Android. Consistent with 10.1.4's code read that
`grace` is the only branch that can resolve on iOS, which makes the iOS exposure
structural rather than a race.

---

### 11.4 What these three steps change

**Confirmed by measurement.**

- C5 is resolved: the session shows BUFFERING for most of the wait and PLAYING
  in short bursts. Both earlier readings were correct.
- The session can report PLAYING with speed 1.0 and a frozen position. The user
  report is reproduced on real hardware.
- The app reports PLAYING 40 to 120 seconds before audio starts, and reports
  PLAYING forever when the link rate equals the encode rate.
- `waitForLoaded` resolves `true` on the previous track's status in a measurable
  share of track changes under load.

**Refuted by measurement.**

- **R2 as stated.** Bytes to first audio is not a fixed prefix near 100 kB. It
  rises with the link rate.

**Unchanged.**

- R1 is untested. No iOS measurement exists. Step 4 remains the highest-value
  experiment, and both field reporters use an iPhone.
- R4 is untested. It needs a person on the affected path.
- R5 is untested. It needs the section 10.5 events.

**A ranking note.** R2 fell, but the thing R2 was trying to explain did not. The
320 kbps result shows the start gate is real and severe: a link at the encode
rate never starts. That points at the **absence of any headroom in the encode**,
not at a fixed byte threshold in the load control. Combined with H4's REFUTED
verdict on file size, the honest reading is that the catalog's near-320 kbps
encode leaves no margin on a slow link, and the player waits without saying so.
**Step 5 item 1 (make the store write conditional) and step 6 (ship the
detection) are unaffected by any of this and remain the load-bearing work.**

**Reproduction assets.** The scripts used are throwaway and live in `/tmp`:
`throttle-proxy2.js` (logging copy of the section 6 harness), `acct.js` and
`acct2.js` (byte accounting), `rep2.sh` and `sweep2.sh` (the step 2 sweep),
`tap.sh` and `pickrow.sh` (UI helpers). Rebuild them from this section if
needed; do not rely on `/tmp` persisting.

---

## 12. Experiment log — standalone AVPlayer, iOS mechanism (R1)

**Date:** 2026-08-25. **Method:** a standalone Swift binary that drives a real
`AVPlayer` and prints `timeControlStatus`, `reasonForWaitingToPlay`, the item
status, the playhead and `loadedTimeRanges` once per second. No React Native
app is involved. Two throttles feed it: a reverse proxy to the live CDN, and a
local file server with Range support. Sources are in the session scratchpad
(`probe.swift`, `revproxy.js`, `fileserve.js`).

This tests R1 at the AVFoundation level. It does not need a simulator, a build,
or touch injection.

### 12.1 Control — live CDN, no throttle

Zaynab Talha surah 2. 195.1 MB, 8524 s, about 192 kbps.
`timeControlStatus=playing` for 20 of 20 samples. The playhead advances 1.00 s
each second. The whole 8524 s range buffers within 3 s.

### 12.2 Same file, link capped at 64 kbps — **R1 CONFIRMED**

The item reaches `readyToPlay`. Playback runs for about 3 s. Then:

```
10  waitingToPlayAtSpecifiedRate   toMinimizeStalls   readyToPlay   3.16   0.0-3.3
...
40  waitingToPlayAtSpecifiedRate   toMinimizeStalls   readyToPlay   3.16   0.0-13.6
```

The playhead freezes at 3.16 s for 31 consecutive seconds. The buffer keeps
growing to 13.6 s. AVPlayer will not resume, because its own throughput
estimate says it would stall again.

**The item status stays `readyToPlay` for the whole stall.** Therefore
`isLoaded` is true, `waitForLoaded` resolves with success, `loadTimedOut` stays
false, and the store holds `ready`. Every load-based detector in this app is
blind to this failure by construction. This includes the notice in section 7.2.

### 12.3 Counterfactual — `automaticallyWaitsToMinimizeStalling = false`

Same 64 kbps link. Result: `timeControlStatus=paused`, playhead frozen at
3.00 s, `reasonForWaitingToPlay=nil`.

**This is not a fix.** It still freezes, and it removes the one field that
identifies the cause. Do not adopt it.

### 12.4 Bitrate A/B on one link speed — the decisive test

File: Zaynab Talha surah 36, duration 1130.396735 s.

| encoding | size | audio delivered in 30 s | stalls |
|---|---|---|---|
| 320 kbps stereo (current) | 43.1 MB | 9.70 s | continuous |
| 64 kbps mono (re-encoded) | 8.6 MB | 29.62 s | none; buffer 20 s ahead |

Both runs used a 96 kbps cap. Only the encoding differs. `ffmpeg -ac 1 -b:a 64k
-ar 44100` preserved the duration exactly: 1130.396735 s in both files. Exact
duration matters, because Zaynab Talha carries ayah timestamps.

### 12.5 Catalog bitrate survey — 66 of 67 reciters

| bitrate | reciters |
|---|---:|
| 192 kbps | 28 |
| 256 kbps | 13 |
| 320 kbps | 6 |
| 47 to 175 kbps | 19 |

62 of 66 files are stereo. The content is one human voice.
47 of 66 reciters (71 percent) sit at 192 kbps or above.

### 12.6 Bitrate against field success rate — **NEGATIVE**

`n=65`, Pearson `r(bitrate, success) = 0.018`.
Reciters at 128 kbps or below (n=15) average 65.5 percent success. Reciters at
192 kbps or above (n=46) average 69.0 percent.

**This does not refute 12.4.** Section 12.4 is a controlled A/B and stands on
its own. An aggregate correlation cannot detect a tail effect. If a small share
of users sit on a weak link, bitrate governs their outcome completely and still
moves each reciter's mean very little.

Note also that no variable correlates with this metric: size `-0.382`,
partial-share `-0.456`, bitrate `0.018`. That is the signature of a metric that
measures ordinary behaviour, not this fault. `meaningful_listen` cannot measure
this bug. This is the same conclusion as section 4.5, reached independently.

### 12.7 Corrections this forces

1. Section 5 refuted "file size" with a size-versus-success correlation. The
   measured variable was TOTAL FILE SIZE. Every file from one reciter shares one
   bitrate, so total size cannot track a throughput limit. The correct variable
   is BITRATE. H4 must be re-stated, not simply kept as REFUTED.
2. Section 10.3 R2 states that a re-encode "would not help". Section 12.4
   measures the opposite under a controlled A/B. R2 itself is refuted by
   section 11 for an unrelated reason.

### 12.8 Standing conclusion after section 12

**PROVEN (laboratory).** A content bitrate above the available throughput parks
AVPlayer at `toMinimizeStalls` with a frozen playhead, while the item stays
`readyToPlay`. Section 11 shows the matching Android shape: at a cap equal to
the encode bitrate, audio never started in 150 s in 3 of 3 runs while the
session reported PLAYING.

**PROVEN (laboratory).** Re-encoding to 64 kbps mono removes the stall at a
link speed that starves the current encoding, and preserves duration exactly.

**NOT PROVEN.** That this is the mechanism the reported users met. No field
measurement of throughput or of `reasonForWaitingToPlay` exists.

**REQUIRED to close the loop.** Emit `reasonForWaitingToPlay` from iOS when a
stall trips. That one field decides it.

---

## 13. Implementation and verification status

**Date:** 2026-08-26.

### 13.1 The platform shapes are DIFFERENT. This governs everything below.

Section 11 and section 12 measured two different failures that produce one
user complaint.

**Android (ExoPlayer).** Plays whatever it holds. Under a throttle the position
advances in bursts and then pauses: a stutter. Section 11 measured the cycle
directly (105 BUFFERING, 31 NONE, 6 PLAYING samples). At a cap equal to the
encode bitrate, audio never started at all in 3 of 3 runs.

**iOS (AVPlayer).** Refuses to play even though it holds buffer, and parks at
`waitingToPlayAtSpecifiedRate` / `toMinimizeStalls` with the playhead frozen.
Section 12.2 measured 31 continuous seconds frozen while the buffer grew.

Both field reporters use an iPhone. The iOS shape is the reported bug.

### 13.2 Three code defects found and fixed

Each has a test that FAILS without the fix.

1. **The store write was unconditional.** `playerStore.updateQueue` wrote
   `state:'ready'`, `trackLoading:false`, `buffering:false` once the await
   returned, consulting neither `getLoadTimedOut()` nor `getPlaybackState()`.
   `skipToNext`, `skipToPrevious` and `play` had the same shape. A new
   `settledPlaybackState()` helper now keeps the store in `loading` when the
   load never confirmed. Without this the notice shipped in section 7.2 is
   INERT: the service reported honestly and the store overwrote it one line
   later.
2. **The readiness grace window was anchored on the arm, not the swap.**
   Section 11 measured 4 of 10 transitions resolving through the grace branch
   at 807 to 1736 ms, accepting the PREVIOUS track's `isLoaded:true`. The
   window now starts when `replace()` resolves, so a status that predates the
   swap can never satisfy it. Test `H9` covers this and fails against the old
   behaviour.
3. **The provider returned silently when the player was not loaded.**
   `if (!status.isLoaded) return;` skipped the whole state mapping, and
   `isBuffering` and `isLoaded` are mutually exclusive, so the branch that
   would report buffering was unreachable while buffering. It now reports the
   wait, but see the limit in 13.4.

### 13.3 Telemetry added — this is the piece that closes the loop

`playback_stalled` and `playback_first_audio`, following the existing
`*_STALLED` fault-tripwire convention, so posthog-triage files on any
occurrence.

`playback_stalled` carries `time_control_status`, `reason_for_waiting` and
`player_is_loaded`, read synchronously from `player.currentStatus`. **iOS
only.** On Android the read is skipped entirely and the fields are null,
because expo-audio's Android binding wraps `currentStatus` in
`runOnMain { }` — that is `runBlocking(mainQueue)` on the JS thread, the exact
Redmi mechanism — and its Kotlin `currentStatus()` hardcodes
`reasonForWaitingToPlay` to null. The read would cost a main-queue park on a
struggling device and return nothing.

A single field decides the whole question in the field:
`reason_for_waiting == "toMinimizeStalls"` means AVPlayer holds a ready item
back because its throughput estimate says playback would stall again.

### 13.4 What is verified, and what is NOT

**Verified.** `tsc` 0 errors. Jest 211 of 211. eslint below the pre-existing
baseline on every touched file. URL-leak clean. Tests H9 and the reducer suite
fail against the old behaviour, so they discriminate.

**NOT verified on a device.** The notice firing during a real stall.

The attempt and why it did not conclude, stated plainly: an Android release
build on the Pixel 3, under 32 kbps and 4.8 kbps throttles, did NOT raise the
notice — correctly. Android stutters, so the position keeps advancing, and the
reducer resets its window on movement by design. A notice there would be wrong.
**Android cannot verify this fix, because Android does not have this failure.**

Defect 3 also has a limit that only the device exposed. The provider's report
lives inside the status effect, and the failure is precisely that no status
arrives. When the player emits nothing, the effect does not run and the branch
cannot help. Detection must be time-driven, which is what
`useStalledPlaybackNotice` already is.

**The remaining gap.** Whether, during a real iOS stall, the store holds a
state the reducer treats as a stall candidate. On iOS the item reaches
`readyToPlay` (section 12.2), so `loadTimedOut` stays false and the store may
hold `ready`, which is NOT a candidate state. If that is what happens, the
notice stays silent on the one platform that reports the bug, and the fix for
it is to consult `getWaitingDiagnostics()` rather than the store state.

**This is decided by step 4 of section 10.4**, which remains the highest-value
experiment and is still not run. It needs an iOS build and a forced-state probe
over Metro; touch injection is blocked in this environment.

### 13.5 The iOS trigger — the gap in 13.4, now closed in code

The gap named above is real and is now addressed. On iOS neither existing
trigger fires: the item reaches `readyToPlay`, so `loadTimedOut` stays false,
and the store can sit at `ready`, which is not a stall-candidate state.

`StallInput` gains `playerWaiting`. The hook sets it from
`getWaitingDiagnostics().timeControlStatus === 'waitingToPlayAtSpecifiedRate'`
— AVPlayer's own account of why it is not playing. The reducer treats it as a
trigger in its own right, and still stays silent in
`paused`/`stopped`/`ended`/`error`.

The read is made ONLY when the position did not move since the previous tick.
In healthy playback the position moves every tick, so the healthy path never
touches the player. On Android `getWaitingDiagnostics()` returns nulls without
touching the player at all, so the branch is inert there by construction.

Three tests cover it, and two of the three fail against the pre-fix reducer.

**Still not device-verified.** This is the correct fix for the mechanism
measured in 12.2, and it is verified against that mechanism in unit tests. It
has not been observed firing on an iOS device, because that needs an iOS build
and a forced-state probe over Metro. Section 10.4 step 4 remains the
outstanding experiment.

---

## 14. iOS device verification — the notice, measured

**Date:** 2026-08-26. **Method:** iOS Simulator (iPhone 17 Pro, iOS 26.5),
Debug build over Metro. A `__DEV__` probe drove `updateQueue` with a track
pointing at a local throttled file server (64 kbps cap, real Ya-Sin file at
320 kbps stereo). No touch injection was needed. Section 10.4 step 4, run.

### 14.1 R1 CONFIRMED in the real app, not only in a standalone probe

```
t   timeControlStatus              reason              pos    storeState
11  waitingToPlayAtSpecifiedRate   toMinimizeStalls    4.50   loading
...
16  waitingToPlayAtSpecifiedRate   toMinimizeStalls    4.50   loading
```

Across 115 samples: **72 percent** sat at `toMinimizeStalls`, `isLoaded` was
true throughout, and `loadTimedOut` was never true. The run delivered **25.5 s
of audio in 115 s of wall time — 22 percent of real time.** No listener would
call that playing.

### 14.2 The detector did NOT fire, and the reason is exact

The longest CONTINUOUS freeze was **7 s**. The `slowMs` threshold is **8 s**.
The stutter advanced the position just often enough to reset a zero-progress
window, every time, so the notice never once tripped while the app was 78
percent stalled.

**Detecting a frozen position is the wrong test.** The failure is not zero
progress. It is insufficient progress.

### 14.3 The fix — judge the RATE

The reducer now scores progress against real time:

- **Trigger** on the CUMULATIVE rate across the window. The stutter cannot
  defeat this, because resetting requires real throughput, not one advancing
  tick.
- **Clear** only after a RUN of healthy ticks (`HEALTHY_STREAK_TO_CLEAR = 3`),
  judged on the RECENT tick. A single advancing tick is the stutter's own
  signature, so it must not clear. Three consecutive is a few seconds at 1 Hz.
- `minProgressRate = 0.5`. The measured failure ran at 0.20 to 0.22; healthy
  playback runs at 1.0. Nothing observed sits near the boundary.

Asymmetric on purpose: slow to trigger, and quick to clear once audio is
genuinely flowing.

### 14.4 Verified on live iOS data

The probe ran the SHIPPED reducer against the live player each tick, so the
verdict below is the real one and not a re-implementation.

| | before (zero-progress) | after (rate) |
|---|---|---|
| first notice | never | sample 8, `slow` |
| escalation | never | sample 36, `stalled` |
| samples showing a notice | 0 of 104 | **84 of 104 (81 percent)** |

The run it judged delivered 20 percent of real time with 72 percent of samples
at `toMinimizeStalls`.

### 14.5 What this run also settles, and what it does not

**Settles.** Reading `player.currentStatus` off the main thread on iOS is safe
in practice: 115 reads during an active stall, zero errors, no deadlock. That
was INFERENCE in section 10; it is now measured. Note the caveat — this is the
Simulator, and main-thread contention differs on real hardware.

**Does not settle.** The React rendering of the notice was not observed on
iOS, because the probe drives playback without navigating and the onboarding
screen carries no player UI. The rendering path was device-verified on Android
earlier (a screenshot of the mini player showing the message), and it is shared
code. The decision logic — the part that was wrong — is now verified on iOS.

**Unrelated signal found while checking.** Sentry `QARIAHV2-1Z`
`WatchdogTermination`, 2 events, 2 users, `production`, one on 3.2.1+1718 and
one on 3.2.0+1713, devices `iPhone13,2` (iPhone 12) and `iPhone99,7`, last seen
2026-08-24. **This is NOT the stall.** The iOS watchdog kills an app for
blocking the MAIN THREAD; an AVPlayer wait is asynchronous and holds the
playhead, not the main thread, which is why the reported symptom is a live UI
with a frozen 0:00 rather than a freeze or a crash. It needs its own
investigation.

### 14.6 The notice RENDERING, verified on iOS

Section 14.5 recorded the rendering as unverified on iOS, and gave the reason
as "touch injection is blocked in this environment". **That reason was wrong.**
It was carried over from an earlier note and never re-tested.

**Maestro drives the iOS Simulator.** It is version 2.6.1, already installed,
and it is the same tool this repository already uses for the Android flows in
`.maestro/`. `maestro list-devices` shows the simulator, and
`maestro --device <UDID> test <flow>` runs against it.

Two practical notes for the next person:
- Maestro selects the **Android** device when a Pixel is attached over USB.
  Pass `--device <SIMULATOR-UDID>` to target iOS.
- Maestro's text matcher does not always see React Native text as tappable on
  iOS, because the elements carry no accessibility label. Coordinate taps work:
  `tapOn: { point: "50%,92%" }`.

**Result.** With the probe supplying a throttled load and Maestro navigating
through onboarding to the Listen tab, the mini player rendered:

```
QPROBE Ya-Sin
Still loading — connection may be slow
```

at the same moment the probe reported `waitingToPlayAtSpecifiedRate` /
`toMinimizeStalls` with the position frozen at 37.00 s. The hierarchy dump
carries the string, and the screenshot shows it.

The chain is now verified end to end on the platform that reported the bug:
mechanism (12.2, 14.1), decision logic (14.4), and rendering (14.6).
