# Critique — #531 "Memorize with me" mock set

The critic is a fresh subagent that read `docs/design/design-rules.md`, `docs/design/ux-critique-checklist.md`, `brief.md`, the mock files and every PNG. It did not see the issue thread or the mock maker's plan. Each finding is in the checklist's form; the mock maker wrote the `fixed:` or `kept:` line under it.

## Round 1 (2026-11-06) — FIX 20

1. All Listen cells · H1 · The eye lands on the "Newly Added Recitations" title at the top and on the 140 px placeholder silhouettes (10.9:1 light, 7.2:1 dark), not on the "Memorize with me" row or the 9 px chip. · Scroll so that "Memorize with me" is the first title; draw the placeholder glyph at `text` 15 %.
   - fixed: the Listen cells start at the "Memorize with me" title; the placeholder glyph is `text` at 15 % (`--glyph`).
2. A and B Listen cells · H3 · Four content sizes (22, 14, 12 and a 9 px badge label with a 10 px icon); 9 is not in the scale and not the badge's size (label 8, icon 9; §4 Badge). · Use the `FollowAlongBadge` sizes.
   - fixed: the default badge is label 8 Medium + icon 9; the small badge is the 18 pt icon-only circle.
3. A and B Listen cells · C2 · The Zaynab Talha card has four lines; the two badges wrap, so her card is 20 px taller and the other photos sit 10 px lower. · Put the badges on the subtitle line as `ReciterItem.tsx` and `BrowseReciterCard.tsx` do; small icon-only when narrow; top-align the cards.
   - fixed: the small badges sit on the subtitle line after the count and rewayah; the row is `align-items: flex-start`.
4. A and B cells · A1 · The card `aria-label` is only the name, so VoiceOver never reads the badges; the brief's a11y string does not appear. · Label the card with the name, the subtitle and the tags.
   - fixed: `cardLabel()` gives "Zaynab Talha, 114 surahs, Hafs, Follow Along, Memorize with me: a qariah to learn from"; the string is `new string` in the notes (`qariah:a11y.memorize`).
5. A notes · A2 · The note says `accessible={false}` on the row card and that the card stays one element: a contradiction. · Write one statement.
   - fixed: the card is one accessibility element with the label above; nothing gets `accessible={false}`.
6. All dark cells · C4 · The dark tokens (chip 8 %, card 5 %, border 8 %) do not match P4 (6 %, 4 %, 6 %). · Set the dark values to the P4 values.
   - fixed: 6 %, 4 %, 6 % in both themes.
7. All a10s cells · F2 · The Android mini player is 46 px (the iOS accessory height); the Android floating player is 50 + 8 (S4). · Make it 50 px on the a10s width.
   - fixed: `html[data-w='a10s'] .mini { height: 50px }`.
8. Grid cells · T1 · The rewayah chips are 32 px tall with no hit-area note. · Note `hitSlop` 8 (A5).
   - fixed: the notes say "32 pt with hitSlop 8".
9. RTL cells · R3 · The counts use Western digits. · Arabic-Indic digits through `i18n/format.ts` (R5).
   - fixed: `nd()` converts the digits in the RTL cell, and the count uses the `qariah:counts.surahs_*` plural forms.
10. Grid, RTL, profile · S4 · The longest name shown is 24 characters; the catalog has 40-character names and a 52-character Arabic name; C shows no long name. · Use a long catalog name in the grid, a Listen row and the profile; the long Arabic name in RTL.
    - fixed: "Wadouda Badr رحمها الله (~1920s)" (32 characters; Arabic 44) is in the Memorize row, the grid and the list of A and B, and in the RTL cells. kept for the profile: the profile name wraps in the shipped app (§11), so a long name there changes nothing about the tag line, which is the decision.
11. All · F3 · Not checked: no cell renders at 130 % font scale. · Render one cell per option at 130 %.
    - kept: the mocks use px sizes, so a scaled cell would not show what the phone shows. F3 is "not checked" (the checklist allows it); the Auditor's Gate 10 compares the device at its font scale.
12. A · D1 · No `ReciterItem` row cell; the grid has no dark, iPhone or RTL cell. · Add them.
    - fixed in part: a reciter-list cell (`A-light-a10s-list.png`). kept for the dark, iPhone and RTL grid cells: the skill's set shape is five cells of the decisive screen plus one cell per extra screen (`qariah-uxd` step 3).
13. B · D1 · The same as 12. · The same.
    - fixed in part: `B-light-a10s-list.png`; kept as in 12.
14. C · D1 · The profile is the only screen that shows C's decision and exists only as one light a10s cell; C's RTL cell shows the Listen tab, which has no tag. · Add the profile in dark, at the iPhone width and in RTL.
    - fixed: the profile is C's decisive screen (five cells); the Listen tab is C's extra cell.
15. C profile · T3 · The share and search buttons are 44 px with 4 px between them. · Gap 8 px.
    - fixed: `.header .right { gap: 8px }`.
16. C profile · F1 · The "Download" chip runs 12 px into the right gutter. · Shrink the chips.
    - fixed: the action chips are 13 px with 8 px padding and `min-width: 0`.
17. C profile · F1 · The share and search icons have no size and fill their 44 px pills. · Size them 22–24 px.
    - fixed: `.header svg { width: 24px; height: 24px }`.
18. C profile · H3 · The tag line is 14 px, a size between the 13 px chip and the 15 px bio; its icons are 18 and 16 px. · One size from the screen, one icon size.
    - fixed: 13 px (the chip size), icons 16 px.
19. C profile · A1 · The tag line is one `role="img"` with the label "Memorize with me", so VoiceOver never reads "Follow Along". · Two labelled elements.
    - fixed: each tag is its own labelled element.
20. C profile · S3 · About 180 px of blank space under the "Hafs · Murattal" tab. · Show the first surah rows.
    - fixed: the "JUZ 1" header and the first two surah rows (Al-Fatihah, Al-Baqarah) as shipped.

Also fixed on the way: "1 surahs" → "1 surah" (V1: a plural follows `_one`/`_other`).

## Round 2 (2026-11-06) — FIX 14, then fixed

A second fresh critic, after the round-1 fixes. All 14 findings were valid. The session reached its usage limit after this round; the next session (the same branch) fixed them.

1. A/B grid and list cells · H1 · The badges are icon-only (10 px in an 18 pt circle); `ReciterItem.tsx` and `BrowseReciterCard.tsx` ship `FollowAlongBadge` at its default size (icon 9 + label 8) on the secondary row. · Draw both badges at the default size with labels.
   - fixed: `badgesOf(r, false)` in the grid and the list. A fact for the owner that this shows: in the list row, "Hafs · 114 surahs" truncates to "Hafs · …" when a qariah has both badges; in the 3-column grid two labelled badges do not fit beside the 9 pt subtitle, so (proposed) they get their own line under it (`.gbadges`). The Listen card (140 pt) keeps the small icon-only badge.
2. A/B grid cells · H3 · The card name is 13 px and the subtitle 11 px; `BrowseReciterCard.tsx` draws 11 SemiBold and 9 at `textSecondary` 50 %. · Use 11/9 and the 50 % color.
   - fixed: 11 SemiBold, 9 at `--text2-50`. Note for the owner: the shipped 9 pt subtitle at 50 % is about 2.96:1 on the card (C1), an existing fact, not a change of this set.
3. A/B list cells · H3 · The row name is 15 px; `ReciterItem.tsx` draws 14. · 14 px, line height 18.
   - fixed.
4. A/B list cells · T3 · The row button and the 44 pt options button are 4 px apart. · Gap 8 px.
   - fixed: `.ritem { gap: 8px }`.
5. A/B grid cells · F2 · The third grid row sits under the floating player; Zaynab Talha's badges are hidden. · Add the bottom inset, or move her to the first row.
   - fixed: Zaynab Talha is the first card; the cut third row is the scroll edge of the list, as the phone shows it.
6. A Listen cells · S3 · About 135–170 px blank under "Listen with me" where "Browse by Rewaya" comes next. · Draw the next row.
   - fixed: "Browse by Rewaya" (Hafs, Warsh, Qalon) follows, down to the mini player.
7. B Listen cells · S3 · About 200–238 px blank under "Browse by Rewaya"; the third rewayah card has no name. · Draw "Browse by Country"; name the card.
   - fixed: Qalon; "Browse by Country" (Algeria, Morocco, Indonesia) follows.
8. C Listen cell · S3 · The same as 7. · The same.
   - fixed, as 7.
9. A/B notes · V2 · The card label pattern is a new string built by concatenation (V8, R5). · One interpolated key with `{{tags}}` from `formatList`, with an Arabic line.
   - fixed: the notes name `qariah:a11y.reciterCard` "{{name}}, {{count}}, {{rewayah}}, {{tags}}" / "{{name}}، {{count}}، {{rewayah}}، {{tags}}", tags from `formatList`.
10. C profile cells · H1 · The tag line is 13 px Medium in `textSecondary`, the bio's color, so it reads as bio. · `text` at 13 px SemiBold (T2).
    - fixed.
11. C cells · S4 · No C cell shows a long name. · The profile of a long-name qariah in one profile cell; the long Arabic name in the RTL cell.
    - fixed: the RTL profile cell is Wadouda Badr رحمها الله (~1920s): the 44-character Arabic name wraps to two lines at 30 pt; one tag (no Follow Along), Egypt, `bio_ar` "رحمها الله", "سورة واحدة · رواية واحدة".
12. C RTL · R2 · "Murattal" is hard-coded Latin in the Arabic screen. · The Arabic style label from the i18n strings.
    - fixed: `common:murattal` "مرتل".
13. C RTL · V3 · The bio drops "حاصلة على" from the catalog's `bio_ar`. · Use `bio_ar` word for word.
    - fixed: "حافظة، شيخة، حاصلة على إجازات، معلّمة قرآن، دكتوراه" (the light and dark cells); the RTL cell shows Wadouda's `bio_ar`.
14. C RTL · F1 · The Shuffle chip label fills the chip and the icon shrinks to about 4 px. · `flex-shrink: 0` on the icon; the label truncates (C5).
    - fixed: the icon keeps 14 px; "تشغيل عشوائي" truncates to "تشغيل عش…" at 360 px, as the chip would on the A10s.

## Verdict

Round 1: 20 findings, 17 fixed, 3 kept with the rule named. Round 2: 14 findings, 14 fixed. No third round (the skill forbids one); the set goes to the owner with every round-2 fix applied and the two `kept` lines of round 1 visible in the review page's notes.
