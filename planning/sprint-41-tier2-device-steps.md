# Sprint 41 — queued Tier-2 device steps (run at close on the release build)

These are the Bucket-B (RN render / native / device behavior) checks that can't be proven per-task in jest. Run them as part of the `qariah-post-sprint` Tier-2 RELEASE boot-gate (Pixel 3 device if attached, else `qariah_pixel_7` emulator).

## From S41.2 (PR #208 freeze fix — `b1e3b3f2`)
1. **Play-tap does not re-render the whole list.** Open a reciter with many recitations (a full-Quran / large-catalog reciter, ideally 100+ rows). Tap play on a mid-list row. Expect: audio starts, THAT row shows the now-playing indicator, no multi-second UI freeze, other rows unchanged. (Pre-fix: 20 s+ block on 114-row reciters.)
2. **Indicator moves correctly between rows.** With audio playing on row N, tap play on row M. Expect: N's indicator clears, M's lights, no full-list stutter.
3. **Full player still opens + mushaf mounts.** Expand the sheet to full. Expect: PlayerContent → QuranView mushaf renders (it now mounts on-open); backdrop appears; scrolls to the playing ayah.
4. **Close transition** (from stage-2 review, sub-threshold): tap the header **X** to close the full player (programmatic close, not swipe). Watch the transition — content now unmounts on the `sheetMode` flip rather than sliding away. Confirm it reads as an acceptable dismiss (consistent with the backdrop, which already disappears instantly on the same trigger). If it visibly "pops," note it — but it is NOT a blocker (matches the established `renderBackdrop`/`sheetUntouchable` pattern in the same file).
5. **Mini-player unaffected.** After collapsing, confirm the mini-player still shows the track + pause/resume works (it's a separate component; the mount gate must not have touched it).

## From S41.1 (RFC-019 timestamps adoption)
6. **Zaynab Talha follow-along surfaces.** Mushaf Player Settings → reciter dropdown shows Zaynab Talha (local timestamp coverage via the new `branding.timestampLocalProvider` seam). Follow-Along badge/flow reachable for her (the registry fast-follow `e2086ce8`).

## From S41.5 (manifest share-intent collapse)
7. **Share filters intact + deduped.** After release install: `adb shell dumpsys package com.qariah.app | grep -A2 SEND` shows exactly one SEND + one SEND_MULTIPLE audio filter; the app still appears as a target when sharing an audio file.

## Standard boot-gate (hard-rule #5)
8. Launch past splash → Listen tab + catalog → single-rewaya reciter #114 surah rows render (not skeleton) → audio media-session posts → no FATAL/ANR. (The `.maestro` smoke suite covers 1–4 of the standard flow.)
