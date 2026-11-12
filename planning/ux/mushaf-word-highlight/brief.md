# Highlight the recited word in the Mushaf

Source: a one-off ask from the coordinator (2026-11-11), from the follow-along publishing plan: the published timing files will carry word times. Settled: today the reader highlights the whole ayah while a recitation plays; each timing file will give every word of an ayah a start and an end (ms) and a `recited` list in time order that includes repeats (the reciter goes back and recites words again).

## The decision the owner makes

How does the reader show the word being recited?

- **A — Ayah tint and a stronger word tint.** The ayah keeps today's tint; the current word gets a second, stronger tint over it.
- **B — Word only.** No ayah tint; only the current word has a tint.
- **C — Ayah tint and an underline.** The ayah keeps today's tint; a thin line sits under the current word.

Each option differs in one named thing: what marks the word (A: a tint inside the ayah tint; B: a tint with no ayah tint; C: an underline inside the ayah tint).

The same in all three: at a repeat the mark goes back to the earlier word; between two words the last word stays marked; no fade between words; the player bar is unchanged.

## Screens

- The Mushaf reader while a recitation plays: `components/mushaf/main.tsx` (header, `MushafPlayerBar.tsx` on Android), `app/mushaf.tsx` (the iOS 26 toolbar), `components/mushaf/skia/SkiaPage.tsx` and `components/mushaf/skia/verseHighlightLayers.ts` (the playback layer, today `text` at 12 % light and 10 % dark), `components/mushaf/skia/playbackBand.ts`.

## Content

- Page 440 (Ya-Sin 36:1–12 and the end of Fatir), from `data/mushaf/digitalkhatt/digital-khatt-15-lines.db` and `digital-khatt-v2.db`, in the app's DigitalKhatt font.
- The recitation: Zaynab Talha (زينب طلحة), Hafs, Ya-Sin, ayah 36:10, "وَسَوَآءٌ عَلَيْهِمْ ءَأَنذَرْتَهُمْ أَمْ لَمْ تُنذِرْهُمْ لَا يُؤْمِنُونَ". Word times from the catalog run of the timing pipeline (`recitation-timings`, `runs/catalog/ctc-quran-asr-tiny/f543c610-837d-5fc5-825f-0b51752aa3a4-036.json`): she recites words 1–6 (82.7–94.1 s), goes back at 95.16 s to word 3 (ءَأَنذَرْتَهُمْ) and recites 3–6 again, then 7–8 (to 105.5 s). Short words: لَا 240 ms, أَمْ 360 ms.
- The cells: 93.0 s (word 6, تُنذِرْهُمْ, first time); the repeat cell: 96.0 s (word 3 again, second time).
- Today, from the device: the Galaxy A10s (3.2.5, build 4508, 2026-11-11) playing 36:10 with the ayah tint (`mocks/today-light-a10s.png`).
- Existing strings: "Ya-Sin" / "يس", "Page 440 · Juz 22 · Hafs" (`reader:mushaf.headerMeta`), "Ya-Sin 36:10" (the player bar), the button labels of `reader.json` and `common.json`. New strings: none.

## States

- Playing, a word lit (five cells per option).
- A repeat: the mark back on an earlier word (one cell per option, light, A10s).
- A 2× crop of the recited lines (light and dark, both moments) for the owner to judge the marks with the diacritics.
- Not drawn: paused (the mark stays where it is), the basmala intro, an ayah with no word times (today's ayah tint), a page turn in the middle of an ayah.

## Questions for the build (not part of this decision)

- The Galaxy A10s: the word mark changes 2–4 times a second (a 240 ms word). Today the playback layer redraws when the ayah changes. Can the Skia page redraw only the mark at that rate on the A10s without dropped frames? Measure it on a release build (hard rule 15). If it cannot, Lite mode keeps today's ayah tint only.
- The mark follows the audio position; how often the app reads that position sets the lag (a 240 ms word needs a read every 50–100 ms).

## Out of scope

The player's verse list (`QuranView`), the QCF renderer, tajweed colors, the timing file format, a setting to turn the word mark off.
