# Decision — mushaf-word-highlight

Artifact: https://claude.ai/artifact/Suuw5TXTEnmmuMJ5pnRLMa (published 2026-11-11; one page with the #847 decision, `planning/ux/847-follow-along-marks/`)
Reply: waiting. The reply form: `ux 847: <letter>[, <change>] · word: <letter>[, <change>]`.
Recommended: A — the ayah keeps today's tint; the current word gets a second, stronger tint over it (`text` 20 % over the 12 % / 10 % band).
Chosen: —
Changes asked: —
Approved cells: — (after the reply: keep only the chosen option's PNGs, `git rm` the others; the HTML files stay)
Implementation task: not yet scheduled. It needs the word times in the published timing files first.

Questions for the build (not part of this decision): the redraw rate on the Galaxy A10s (2–4 mark changes a second; measure on a release build, hard rule 15; Lite mode keeps the ayah tint only if it drops frames), and how often the app reads the audio position.

Found on the way (not part of this decision; each is a proposed TECH_DEBT row):

- Mushaf, Android: Stop and Playback options 36 pt, Pause and the skip chevrons 38 pt, the header settings icon 34 pt, with no `hitSlop` (`MushafPlayerBar.tsx`, `main.tsx`).
- Mushaf, iOS 26 toolbar (`app/mushaf.tsx`): the skip buttons have no label; the pause button's label is the verse text, not "Pause".
