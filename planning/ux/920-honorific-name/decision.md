# Decision — 920-honorific-name

Artifact: https://claude.ai/artifact/C8EB6Bpz5j38NSN8N2Aert (published 2026-11-14)
Reply: "ux 920: B" (the owner, in chat, 2026-11-14)
Chosen: B — the honorific stays whole on the name line and only the name before it cuts; the era note moves to the caption line of the Listen-row card, after the rewayah, only when the whole caption fits.
Changes asked: none.
Approved cells: mocks/B-light-a10s.png, mocks/B-dark-a10s.png, mocks/B-light-iphone.png, mocks/B-dark-iphone.png, mocks/B-rtl-a10s.png (the Listen tab), mocks/B-light-a10s-recent.png (Continue Listening)
Implementation task: not yet scheduled. #920 (bundle `ui-a11y-build`, order 26) carries `**Mock:** planning/ux/920-honorific-name/decision.md (option B)`.

## What B means for the code

- **Name line, every card that shows a qariah name on one line:** two texts in one row. The name has `numberOfLines={1}` and `flexShrink: 1`; the honorific ("رحمها الله") does not shrink and does not cut. The honorific Text uses IBM Plex Sans Arabic SemiBold at the name size, with `letterSpacing: 0` (design rule T4).
- **Caption line, `components/browse/BrowseReciterCard.tsx` only:** the rewayah label, " · ", then the era note without its parentheses ("Hafs · ~2010s"). Show it only when the whole caption fits on its line (measure with `onTextLayout`). When it does not fit, the caption is the rewayah alone, as today.
  - English: the era note shows on 7 of 8 Paradise cards. Zahiyya Sharkas keeps "4 rewayat available" ("4 rewayat available · ~2010s" needs 115 pt of a 103 pt line).
  - Arabic: the era note shows on 0 of 8 cards (the shortest Arabic caption needs 108 pt of 103.5 pt).
- **Cards with no qariah caption** (`components/cards/RecentReciterCard.tsx`, `components/cards/CircularReciterCard.tsx`, `components/cards/RecitationCard.tsx`, `components/hero/ContinueListeningHero.tsx`): the name line only; they do not show the era note. A and B look the same there.
- **Accessibility:** the linked `Pressable` of `BrowseReciterCard` gets `accessibilityRole="button"` and `accessibilityLabel` = the full catalog name and the caption (it has neither today). In `RecentReciterCard` the name row is one element with the full name.
- **Same-name cards:** "Wadouda AlManialawia" and "Wadouda Badr" both show "Wadouda… رحمها الله" and "Hafs · ~1920s" at 120 pt. The photo and the label tell them apart.

Strings for the implementation (the `qariah` namespace; the Arabic line comes from the review pack, CLAUDE.md always-on rule): `qariah:reciterCard.rewayahWithEra`, en "{{rewayah}} · {{era}}", ar "{{rewayah}} · {{era}}". Do not use `formatList`: it joins two items with "and".

Settled before this set (from #920): option A of D2 on the backlog plan page (2026-11-13): keep the honorific whole on the name line, and cut only the Latin part.
