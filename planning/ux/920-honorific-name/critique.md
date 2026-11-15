# Critique — #920, keep the honorific whole on a card

Critic: a fresh subagent (general-purpose, Opus), 2026-11-14. It read the rules, the checklist, `brief.md` and the `mocks/` folder only. The shipped state (`current.*`) was a comparison, not an option.

## Round 1

A-light-a10s, B-light-a10s · S4 · "Wadouda AlManialawia" and "Wadouda Badr" are both Paradise qariahs with Hafs and "(~1920s)". Both cards show "Wadouda… رحمها الله", because the name gets 58 px and "Wadouda B…" needs 65 px (61 px and 68 px on the iPhone). The A captions are both "Hafs" and the B captions are both "Hafs · ~1920s", and the set does not draw Wadouda Badr · Draw Wadouda Badr next to Wadouda AlManialawia in the Paradise row of A and B, so that the owner sees the two identical cards before the choice.
fixed: the Paradise row is now Wadouda AlManialawia, Wadouda Badr, Zahiyya Sharkas in current, A and B. Both Wadouda cards show "Wadouda… رحمها الله". The notes and the review page say so.

A-light-a10s, B-light-a10s · A1 · The notes say "The card Pressable keeps its label". But the Listen-row BrowseReciterCard Pressable (the `Link` path in `components/browse/BrowseReciterCard.tsx`) has no accessibilityLabel and no role. The notes also make the name row a separate accessible element inside it, so TalkBack gets 2 stops: a name row with no action, and a card button with no name · Put accessibilityLabel (the full catalog name and the caption) and accessibilityRole="button" on the linked Pressable (design rules A3, A4). Keep the name row as one accessible element only in RecentReciterCard, where the name is outside the controls.
fixed: the notes give the linked Pressable accessibilityRole="button" and accessibilityLabel = the full name and the caption (checked in the source: it has neither today). The name row is its own element only in RecentReciterCard. The mock cards carry the same labels.

B-rtl-a10s · S4 · The Arabic era note cuts before its century on all 8 Paradise qariahs. "حفص · العقد الثاني من القرن الحادي والعشرين" needs 158 px of the 103 px caption line, and the cell shows "حفص · العقد الثاني من القر…". The shortest, "حفص · عشرينيات القرن العشرين", needs 111 px · Show the era note only when the full note fits, and show only the rewayah when it does not. Then say on the review page that B shows the era note on 0 of 8 Arabic cards.
fixed: B shows the era note only when the whole caption fits (onTextLayout in RN); else the caption is the rewayah alone. Measured again: the shortest Arabic caption is "حفص · ثمانينيات القرن العشرين", 108 pt of 103.5 (A10s) and 113.5 of 108.4 (iPhone). B shows the era note on 0 of 8 Arabic cards; the review page says so.

A-light-a10s, B-light-a10s (all English cells) · R2 · The mock draws the honorific "رحمها الله" in IBM Plex Sans Arabic (42.5 px), with the name's −0.2 px letter spacing (−0.3 px on the Continue Listening card). The notes give the honorific Text no font and no letter spacing. The phone then draws it in its system Arabic fallback (37–46 px at this size) with Manrope's negative spacing · In the notes, give the honorific Text IBM Plex Sans Arabic SemiBold at the name size and letterSpacing 0 (design rule T4). Set the same style on `.hon` in base.css.
fixed: `.hon` sets IBM Plex Sans Arabic and letter-spacing 0; the notes of A and B give the honorific Text the same style.

B-light-a10s, B-light-iphone · S4 · Zahiyya Sharkas's caption "4 rewayat available · ~2010s" needs 115 px of the 103 px line (121 px of 108 px on the iPhone), so it cuts to "4 rewayat available · ~2…". Her card is the third card, and its caption end is past the screen edge (x 387 of 360, x 406 of 393), so no English B cell shows the cut · Put Zahiyya Sharkas first in the Paradise row of B, and of A so that the rows match.
fixed: the fit rule of the B-rtl fix removes the cut: Zahiyya's caption is "4 rewayat available", as today, and its start shows in the third card. She stays third, because the first two places show the two Wadouda cards (the first finding). The review page says that B leaves out her era note (7 of 8 English cards show it).

B-light-a10s · V2 · The caption "Hafs · ~2010s" needs one new i18n pattern (rewayah, " · ", era). The notes say "New strings: none translated" and suggest formatList. formatList joins two items as "Hafs and ~2010s" / "حفص و…" (`i18n/qariahList.ts`, `list.two`) · Mark the pattern as `new string` in the notes, with an English line and an Arabic line in the `qariah` namespace (design rules V8, R7). Remove the formatList suggestion.
fixed: the B notes mark `new string` qariah:reciterCard.rewayahWithEra, en "{{rewayah}} · {{era}}", ar "{{rewayah}} · {{era}}"; the formatList suggestion is gone.

FIX 6

## Round 2

Did not run. The task brief for this run said "Fix what the critique finds, once." Each fix was checked against a new render of its cell (the PNGs in `mocks/`).
