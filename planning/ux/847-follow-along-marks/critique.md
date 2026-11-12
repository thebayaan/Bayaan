# Critique — #847 follow-along marks

The critic is a fresh subagent that read `docs/design/design-rules.md`, `docs/design/ux-critique-checklist.md`, `brief.md`, the mock files and every PNG. It did not see the issue thread or the mock maker's plan. Each finding is in the checklist's form; the mock maker wrote the `fixed:` or `kept:` line under it.

## Round 1 (2026-11-11) — FIX 7

The critic did not count, and named as shipped: the sort-row controls are 28–32 pt with no `hitSlop` (T1); the range line "ayahs 1–141" on the Newly Added cards is 3.88:1 (C1); the unfocused tab labels are 3.37:1 (section 4 sets 50 %). The 8 pt chip label beside the 9 pt "Makkah" label follows the Badge row of the rules (not H3).

1. A-light-a10s · A3 · The icon mark is the second item in the row, directly after "36. Ya-Sin", but the row label reads "Follow Along" fourth, after "Makkah" (`screens.js`, `surahRow`); the same in all five A cells · Put "Follow Along" second in the row label of option A.
   - fixed: option A's row label is "36. Ya-Sin, Follow Along, Ya Sin, Makkah"; B and C keep "Follow Along" last, after the place chip, as the chip sits there.
2. A-light-a10s-listen · C1 · The rewayah caption "Hafs" (9 pt) on each Follow Along card is textSecondary at 50 %: 2.96:1 (3.02:1 dark) · Draw it at full alpha and name the card change.
   - kept: `qariah-uxd` step 3, "A mock shows a screen that exists, with the change in it. It does not show a redesign of the rest of the screen." Options A and B turn on the upstream row with `BrowseReciterCard.tsx` unchanged; the caption is the same on every Listen card and in Browse All today. The A and B notes now state the 2.96:1 as a shipped fact for the owner.
3. B-light-a10s-listen · C1 · The same as 2.
   - kept: as 2.
4. C-light-a10s · H4 · The qariah line on each Follow Along card (9.5 pt) is text at 70 %, a smaller size of the primary color; the same in the other four C cells · Draw it in textSecondary.
   - kept: `qariah-uxd` step 3, as 2. Option C reuses `RecitationCard.tsx` as "Newly Added Recitations" ships it; a change to the card changes that row too, which is not this decision. The C notes state it as a shipped fact.
5. A-light-a10s-listen · S4 · The longest name in A is 24 characters; the longest Arabic name in A-rtl-a10s is 15; the check asks for 40 and 30 · Put "Wadouda AlManialawia رحمها الله (~1920s)" on a Follow Along card and her Arabic name in the mini player of A-rtl-a10s.
   - fixed, with another name: the two 40-character names (both Wadoudas) have one range file each (Yusuf 12:4–15) and no full surah, so they cannot have follow-along at launch (range files are a later step). The longest name that can is "Anwar Mansour رحمها الله (~2010s)" (33; Arabic "أنوار منصور رحمها الله (العقد الثاني من القرن الحادي والعشرين)", 62): Hafs, full surahs 1 and 50, both in the review queue. She is the second card of the row, the first card of Continue Listening and the mini player (Qaf) in every cell; A-rtl-a10s shows her 62-character Arabic name in the mini player, cut with an ellipsis (C5). Photo from the A10s.
6. B-light-a10s-listen · S4 · The same as 5.
   - fixed: as 5.
7. C-light-a10s · S4 · The longest name on the row is 20 characters (RTL: 19) · Put the 40-character name on one Follow Along card, and its Arabic name in C-rtl-a10s.
   - fixed: as 5; the second card is Qaf · Anwar Mansour رحمها الله (~2010s), in English and in Arabic.

## Round 2 (2026-11-11) — FIX 4, then fixed or kept

A second fresh critic, after the round-1 fixes. It did not read this file. It found no finding in option C, and did not count the shipped sort chips (28 pt) or the 34 pt "Clear" button (`qariah-uxd` step 3).

1. A (the notes; all five profile cells) · A1 · The notes say "the labels exist" for six icon-only controls, but 5 of 6 have no `accessibilityLabel` on the A10s and 4 of 6 on the iPhone: Back, Share, Search on Android (`NavigationButtons/index.tsx`), Share and Search on iOS (`ReciterProfile.tsx`), the loved-only heart and the grid toggle on both; no string "Loved only" or "Grid view" exists · Correct the note; add the labels in this change, or name the TECH_DEBT row that adds them.
   - fixed: the notes of A, B and C list those controls as unlabelled as shipped and name a proposed TECH_DEBT row that labels them (`common:actions.back`, `share`, `search`, and two new strings for that row, not for this change: "Show loved surahs only", "Grid view"; the Arabic in the mock is a draft). Only the row's ••• (`surahItem.moreOptions`, "More options" / "خيارات إضافية") has its label today; the mock now uses that Arabic string.
2. B (the notes; all five profile cells) · A1 · The same as 1.
   - fixed: as 1.
3. A-light-a10s-listen · C1 · The caption "Hafs" on each Follow Along card is 9 pt textSecondary at 50 %: 2.96:1 light, about 3.0:1 dark; the row is this option's change · Draw it at 70 % or more and name the `BrowseReciterCard.tsx` change as an upstream PR task.
   - kept: `qariah-uxd` step 3 ("It does not show a redesign of the rest of the screen") and hard rule 1 (`BrowseReciterCard.tsx` is an upstream file; a contrast fix there is a multi-tenant change for upstream, not a Qariah divergence in this task). Options A and B turn on the upstream row unchanged; the same caption is on every qariah card in the app today. The notes and the review page name it as a shipped fact and as a separate follow-up (an upstream PR), so the owner sees it.
4. B-light-a10s-listen · C1 · The same as 3.
   - kept: as 3.

## Verdict

Round 1: 7 findings, 4 fixed, 3 kept with the rule named. Round 2: 4 findings, 2 fixed, 2 kept with the rule named. No third round (the skill forbids one). Option C had no open finding in round 2.
