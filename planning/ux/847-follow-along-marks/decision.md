# Decision — 847-follow-along-marks

Artifact: https://claude.ai/artifact/Suuw5TXTEnmmuMJ5pnRLMa (published 2026-11-11; one page that also holds the decision of `planning/ux/mushaf-word-highlight/`)
Reply: "847: C word highlight B" (owner, in the coordinator session, 2026-11-12).
Recommended: C — the "Follow Along" chip on the chip line of each surah with follow-along, and a Listen row of recitations (the card of "Newly Added Recitations").
Chosen: C (the recommendation).
Changes asked: none. The owner also asked for fixes of the "Found on the way" items below ("Include fixes for all the issues you found along the way"), so they are fixed in their own PR, not filed as TECH_DEBT rows.
Approved cells: `mocks/C-*.png` (the A and B PNGs are removed; the HTML files stay).
Implementation task: issue #847, branch `qariah/follow-along-listen-847` (coordinator session, 2026-11-12).

Found on the way (not part of this decision; each is a proposed TECH_DEBT row):

- Reciter profile: Back, Share, Search (Android, `NavigationButtons/index.tsx`), Share and Search (iOS, `ReciterProfile.tsx`), the loved-only heart and the grid toggle have no `accessibilityLabel`.
- `BrowseReciterCard.tsx` (upstream): the 9 pt rewayah caption at textSecondary 50 % is 2.96:1 (C1); an upstream PR.
