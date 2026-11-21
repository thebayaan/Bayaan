# Decision — mushaf-word-highlight

Artifact: https://claude.ai/artifact/Suuw5TXTEnmmuMJ5pnRLMa (published 2026-11-11; one page with the #847 decision, `planning/ux/847-follow-along-marks/`)
Reply: "847: C word highlight B" (owner, in the coordinator session, 2026-11-12).
Recommended: A — the ayah keeps today's tint; the current word gets a second, stronger tint over it (`text` 20 % over the 12 % / 10 % band).
Chosen: B — the word only. No ayah tint while a timed word is lit; only the current word has a tint (`text` at 30 % light and 28 % dark: `--word-alone` in `mocks/base.css`). This is not the recommendation (A).
Changes asked: none. An ayah with no word times keeps today's ayah tint. The owner also asked for fixes of the "Found on the way" items below, so they are fixed in their own PR, not filed as TECH_DEBT rows.
Approved cells: `mocks/B-*.png` and the `today-*.png` reference (the A and C PNGs are removed; the HTML files stay).
Implementation task: branch `qariah/mushaf-word-highlight` (coordinator session, 2026-11-12). It needs the word times in the published timing files.

Questions for the build (not part of this decision): the redraw rate on the Galaxy A10s (2–4 mark changes a second; measure on a release build, hard rule 15; Lite mode keeps the ayah tint only if it drops frames), and how often the app reads the audio position.

Found on the way (not part of this decision; each is a proposed TECH_DEBT row):

- Mushaf, Android: Stop and Playback options 36 pt, Pause and the skip chevrons 38 pt, the header settings icon 34 pt, with no `hitSlop` (`MushafPlayerBar.tsx`, `main.tsx`).
- Mushaf, iOS 26 toolbar (`app/mushaf.tsx`): the skip buttons have no label; the pause button's label is the verse text, not "Pause".
