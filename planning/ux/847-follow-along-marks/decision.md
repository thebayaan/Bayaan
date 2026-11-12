# Decision — 847-follow-along-marks

Artifact: https://claude.ai/artifact/Suuw5TXTEnmmuMJ5pnRLMa (published 2026-11-11; one page that also holds the decision of `planning/ux/mushaf-word-highlight/`)
Reply: waiting. The reply form: `ux 847: <letter>[, <change>] · word: <letter>[, <change>]`.
Recommended: C — the "Follow Along" chip on the chip line of each surah with follow-along, and a Listen row of recitations (the card of "Newly Added Recitations").
Chosen: —
Changes asked: —
Approved cells: — (after the reply: keep only the chosen option's PNGs, `git rm` the others; the HTML files stay)
Implementation task: not yet scheduled

Found on the way (not part of this decision; each is a proposed TECH_DEBT row):

- Reciter profile: Back, Share, Search (Android, `NavigationButtons/index.tsx`), Share and Search (iOS, `ReciterProfile.tsx`), the loved-only heart and the grid toggle have no `accessibilityLabel`.
- `BrowseReciterCard.tsx` (upstream): the 9 pt rewayah caption at textSecondary 50 % is 2.96:1 (C1); an upstream PR.
